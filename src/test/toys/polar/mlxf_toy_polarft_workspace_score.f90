!@descr: the polar workspace's scoring: block validation, the per-tile graph, the draw, copy-out
! Per particle tile and reference tile, every angular bin's complex sums of the particle terms (bt, 2nk) and the
! tile (2nk, rt) are one real product of packed (Re, Im) parts, batched over the bins; the inverse real FFT
! gives the rows, and the tail (the distances and the posterior draw: compiled, or the fused kernel) picks each
! pair's rotation on the device. Tiles are always full (padded), so a pair's entry depends on its tile position
! only, never on the outer batch or slot. A block with a reference list is scored by the same graph on its list
! tiles, gathered from the resident ones. A classic block (a reduction asked for) scores every tile through the pair
! stage of its objective instead of the tail: under the correlation two products and two inverse transforms
! (the rotated reference's power and the cross term), cross / sqrt(power x twice the particle's power); under the
! Euclidean objective the one product and transform, exp(-max(0, d)); then each pair's first maximum over its
! finite rotations. The tiles' entries form the block's table, which the reduction reads on the device.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_score
use, intrinsic :: iso_fortran_env, only: int32, int64
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan
use mlxf,           only: mlx_from, mlx_to, mlx_eval, mlx_async_eval, mlx_slice, mlx_permute, mlx_concatenate, reshape, &
                          matmul, mlx_irfft, merge, minval, minloc, maxloc, sum, max, exp, sqrt, real, aimag, cmplx, &
                          mlx_cumsum, mlx_take_along_dim, mlx_isnan, mlx_compile
use mlxf_test_defs, only: POLAR_DIST_MAX, POLAR_DIST_INVALID, POLAR_DIST_VALID, POLAR_ARG_CUTOFF, POLAR_DRAW_FLOOR, &
                          POLARFT_TAILS, POLAR_SCORE_INVALID, OBJFUN_CC
implicit none

! the inputs of one tile's sums: particle terms (bt, 2nk, pftsz+1) complex, or packed (bt, 4nk, pftsz+1) real;
! the reference tile (2nk, rt, pftsz+1) complex, or packed (4nk, 2rt, pftsz+1) real
type :: tile_inputs
    type(mlx_array) :: pt
    type(mlx_array) :: g
end type tile_inputs

contains

    module subroutine polarft_workspace_submit( self, blk, ft_ptcl_wterms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_block_spec), intent(in)    :: blk
        complex(real32),          intent(in)    :: ft_ptcl_wterms(:,:,:)
        integer,                  intent(out)   :: status
        complex(real32), allocatable :: terms(:,:,:)
        real(real32),    allocatable :: iw(:), temps(:), u(:,:)
        type(mlx_array), allocatable :: dcol(:), icol(:), rcol(:), drow(:), irow(:), rrow(:)
        type(mlx_array)              :: pt, ptj, iwa, ta, ua, dd, ii, rr, prod, tiles
        type(tile_inputs)            :: inp
        type(tail_inputs)            :: tin
        type(tail_outputs)           :: tout
        real(real64)                 :: t0
        integer                      :: nb, n1, nbt, bpad, rpad, j, t, b, b0, b1, r0, ierr, gk, gr, slot, nr, ntl
        status = 1
        if( blk%objfun /= self%objfun .and. self%prepared )then
            self%msg = 'polarft_workspace%submit: refused: the block''s objective is not the one its tiles were made '// &
                &'for (memoize_refs under the calculator''s objective)'
            return
        endif
        if( blk%reduce /= 0 )then
            call polarft_workspace_submit_classic(self, blk, ft_ptcl_wterms, status)
            return
        endif
        if( self%objfun == OBJFUN_CC )then
            self%msg = 'polarft_workspace%submit: refused: the posterior draw scores the Euclidean objective only'
            return
        endif
        if( allocated(blk%pair_ptr) )then
            call polarft_workspace_submit_pairs(self, blk, ft_ptcl_wterms, status)
            return
        endif
        call check_block(self, blk, shape(ft_ptcl_wterms), self%msg)
        if( len(self%msg) > 0 ) return
        ! the tiles scored: the resident ones, or the list tiles of the block's references
        if( allocated(blk%irefs) )then
            call polarft_workspace_list_tiles(self, blk%irefs, ierr)
            if( ierr /= 0 ) return
            tiles = self%list_tiles
            nr    = size(blk%irefs)
        else
            tiles = self%refs
            nr    = self%nrefs
        endif
        ntl  = (nr + self%rt - 1) / self%rt
        slot = blk%slot
        n1   = self%pftsz + 1
        nb   = size(blk%islots)
        nbt  = (nb + self%bt - 1) / self%bt
        bpad = nbt * self%bt
        rpad = ntl * self%rt
        ! the block's particle terms gathered on the host (a seed bank where l_bank), padded to whole tiles:
        ! padded particles score zero sums
        allocate(terms(2 * self%nk, n1, bpad), iw(bpad), temps(bpad), u(rpad, bpad), stat=ierr)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%submit: the host staging of the block could not be allocated'
            return
        endif
        terms = cmplx(0._real32, 0._real32, real32)
        iw    = 0._real32
        temps = 0._real32
        u     = 0._real32
        do b = 1, nb
            terms(:,:, b) = ft_ptcl_wterms(:,:, blk%islots(b))
            if( allocated(blk%l_bank) )then
                if( blk%l_bank(b) ) terms(:,:, b) = blk%banks(:,:, b)
            endif
            iw(b)    = real(1._real64 / (2._real64 * blk%wsq(b)), real32)
            temps(b) = max(0._real32, blk%temps(b))
        end do
        u(1:nr, 1:nb) = blk%u
        t0 = clock_s()
        ! the particle terms of every bin (2nk, pftsz+1, bpad): w_k CTF2 on rows 1..nk, -2 w_k X.CTF on rows
        ! nk+1..2nk, as the calculator made them
        pt  = mlx_from(terms)
        iwa = mlx_from(reshape(iw, [1, 1, bpad]))
        ta  = mlx_from(reshape(temps, [1, 1, bpad]))
        ua  = mlx_from(u)
        if( blk%profile ) call stage_done(self, 1, t0, [pt, iwa, ta, ua])
        ! the reference tile's rows and columns in the resident (packed) layout
        gk = 4 * self%nk
        gr = 2 * self%rt
        allocate(dcol(ntl), icol(ntl), rcol(ntl), drow(nbt), irow(nbt), rrow(nbt))
        do j = 1, nbt
            b0  = (j - 1) * self%bt + 1
            b1  = j * self%bt
            ptj    = mlx_permute(mlx_slice(pt, [1, 1, b0], [2 * self%nk, n1, b1]), [3, 1, 2])
            inp%pt = packed_terms(ptj)
            tin%iw    = mlx_slice(iwa, [1, 1, b0], [1, 1, b1])
            tin%temps = mlx_slice(ta, [1, 1, b0], [1, 1, b1])
            do t = 1, ntl
                r0     = (t - 1) * self%rt + 1
                inp%g  = reshape(mlx_slice(tiles, [1, 1, 1, t], [gk, gr, n1, t]), [gk, gr, n1])
                tin%u  = mlx_slice(ua, [r0, b0], [r0 + self%rt - 1, b1])
                t0     = clock_s()
                prod   = matmul(inp%pt, inp%g)
                if( blk%profile ) call stage_done(self, 2, t0, [prod])
                t0      = clock_s()
                tin%raw = inverse_transform(self, prod)
                if( blk%profile ) call stage_done(self, 3, t0, [tin%raw])
                t0 = clock_s()
                call apply_tail(self, tin, blk%rows, tout, status)
                if( status /= 0 ) return
                if( blk%profile ) call stage_done(self, 4, t0, [tout%dists, tout%irots])
                dcol(t) = tout%dists
                icol(t) = tout%irots
                ! the rows are held only when asked for: every tile's rows would stay alive otherwise
                if( blk%rows ) rcol(t) = tout%rows
                ! each tile is queued as it is built, so that MLX holds one tile's temporaries at a time, not
                ! those of every tile of the block
                if( blk%rows )then
                    call mlx_async_eval([tout%dists, tout%irots, tout%rows])
                else
                    call mlx_async_eval([tout%dists, tout%irots])
                endif
            end do
            drow(j) = mlx_concatenate(dcol, 1)
            irow(j) = mlx_concatenate(icol, 1)
            if( blk%rows ) rrow(j) = mlx_concatenate(rcol, 2)
        end do
        t0 = clock_s()
        dd = mlx_concatenate(drow, 2)
        ii = mlx_concatenate(irow, 2)
        if( blk%rows )then
            rr = mlx_concatenate(rrow, 3)
            call mlx_async_eval([dd, ii, rr])
        else
            call mlx_async_eval([dd, ii])
        endif
        if( blk%profile ) call stage_done(self, 5, t0, [dd, ii])
        self%slots(slot)%dists  = dd
        self%slots(slot)%irots  = ii
        if( blk%rows ) self%slots(slot)%rows = rr
        self%slots(slot)%busy   = .true.
        self%slots(slot)%l_rows = blk%rows
        self%slots(slot)%nrefs  = nr
        self%slots(slot)%nptcls = nb
        self%slots(slot)%nrots  = self%nrots
        self%slots(slot)%rpad   = rpad
        self%slots(slot)%bpad   = bpad
        status = 0
    end subroutine polarft_workspace_submit

    ! seconds of a monotonic clock
    real(real64) function clock_s()
        integer(int64) :: count, rate
        call system_clock(count, rate)
        clock_s = real(count, real64) / real(rate, real64)
    end function clock_s

    ! a profiled stage: its arrays evaluated (a barrier), its seconds added to stage_s(i)
    subroutine stage_done( self, i, t0, arrays )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: i
        real(real64),             intent(in)    :: t0
        type(mlx_array),          intent(in)    :: arrays(:)
        call mlx_eval(arrays)
        self%stage_s(i) = self%stage_s(i) + (clock_s() - t0)
    end subroutine stage_done

    ! the particle terms (bt, 2nk, P) as the real (bt, 4nk, P) of their real and imaginary parts, so that one
    ! real product with the packed tile gives (Re c, Im c)
    function packed_terms( pt ) result(pr)
        type(mlx_array), intent(in) :: pt
        type(mlx_array) :: pr
        type(mlx_array) :: re, im
        re = real(pt)
        im = aimag(pt)
        pr = mlx_concatenate([re, im], 2)
    end function packed_terms

    ! the rows (nrots, rt, bt) of a tile's packed sums (bt, 2rt, P): recombined to complex sums, then the
    ! inverse real FFT
    function inverse_transform( self, prod ) result(raw)
        class(polarft_workspace), intent(in) :: self
        type(mlx_array),          intent(in) :: prod
        type(mlx_array) :: raw
        type(mlx_array) :: c, re, im
        integer         :: shp(3), bt, rt, n1
        shp = prod%shape()
        bt  = shp(1)
        n1  = shp(3)
        rt  = shp(2) / 2
        re  = mlx_slice(prod, [1, 1, 1], [bt, rt, n1])
        im  = mlx_slice(prod, [1, rt + 1, 1], [bt, 2 * rt, n1])
        c   = mlx_permute(cmplx(re, im), [3, 2, 1])
        raw = mlx_irfft(c, 1, n=self%nrots)
    end function inverse_transform

    ! the tail of a tile through the workspace's form: the fused kernel (the rows only when asked for), or the
    ! compiled function
    subroutine apply_tail( self, tin, rows, tout, status )
        class(polarft_workspace), intent(inout) :: self
        type(tail_inputs),        intent(in)    :: tin
        logical,                  intent(in)    :: rows
        type(tail_outputs),       intent(out)   :: tout
        integer,                  intent(out)   :: status
        type(mlx_array), allocatable :: outs(:)
        if( self%tail_form == POLARFT_TAILS%metal )then
            call polarft_workspace_metal_tail(self, tin, rows, tout, status)
            return
        endif
        call self%tail%apply([tin%raw, tin%iw, tin%temps, tin%u], outs, status)
        if( status /= 0 )then
            self%msg = 'polarft_workspace%submit: the compiled distances and draw failed'
            return
        endif
        tout%rows  = outs(1)
        tout%dists = outs(2)
        tout%irots = outs(3)
    end subroutine apply_tail

    ! the compiled tail's callback: inputs (raw, 1/(2 wsq), temperatures, variates), outputs (rows, distances,
    ! rotations); a wrong number of inputs returns a status
    module subroutine polar_tail_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
        type(tail_inputs)  :: tin
        type(tail_outputs) :: tout
        status = 1
        if( size(inputs) /= 4 ) return
        tin%raw   = inputs(1)
        tin%iw    = inputs(2)
        tin%temps = inputs(3)
        tin%u     = inputs(4)
        call tail_graph(tin, tout)
        allocate(outputs(3))
        outputs(1) = tout%rows
        outputs(2) = tout%dists
        outputs(3) = tout%irots
        status = 0
    end subroutine polar_tail_callback

    ! the distances with the invalid marker, and the draw: the first rotation whose cumulative weight reaches
    ! max(u W, tiny), else the minimising rotation; a row without a valid rotation gives (invalid, 1)
    subroutine tail_graph( tin, tout )
        type(tail_inputs),  intent(in)  :: tin
        type(tail_outputs), intent(out) :: tout
        type(mlx_array) :: d, big, zero, one, bad, valid, dv, dmin, arg, keep, wgt, wsum, cum, tgt
        type(mlx_array) :: reach, miss, first, anyr, imin, irot, pick
        integer         :: shp(3), rt, bt
        shp  = tin%raw%shape()
        rt   = shp(2)
        bt   = shp(3)
        d    = tin%raw * tin%iw + 1._real32
        big  = mlx_from(POLAR_DIST_INVALID)
        zero = mlx_from(0._real32)
        one  = mlx_from(1._real32)
        ! above the invalid distance, or not a number (the production draw skips a non-finite distance too)
        bad   = .not. (d <= real(POLAR_DIST_MAX, real32))
        d     = merge(big, d, bad)
        valid = d < POLAR_DIST_VALID
        dv    = merge(d, big, valid)
        dmin  = reshape(minval(dv, 1), [1, rt, bt])
        arg   = (dv - dmin) * tin%temps
        keep  = valid .and. (arg < POLAR_ARG_CUTOFF)
        wgt   = merge(exp(-arg), zero, keep)
        wsum  = sum(wgt, 1)
        cum   = mlx_cumsum(wgt, 1)
        tgt   = reshape(max(tin%u * wsum, POLAR_DRAW_FLOOR), [1, rt, bt])
        reach = cum >= tgt
        miss  = merge(zero, one, reach)
        first = minloc(miss, 1)
        anyr  = minval(miss, 1) < 0.5_real32
        imin  = minloc(dv, 1)
        irot  = merge(first, imin, anyr)
        pick  = mlx_take_along_dim(d, reshape(irot, [1, rt, bt]), 1)
        tout%rows  = d
        tout%dists = reshape(pick, [rt, bt])
        tout%irots = irot
    end subroutine tail_graph

    ! the reason blk cannot be scored, or an empty string: nothing about the block is assumed; shpt is the shape
    ! of the particles' terms
    subroutine check_block( self, blk, shpt, msg )
        class(polarft_workspace),      intent(in)  :: self
        type(polarft_block_spec),      intent(in)  :: blk
        integer,                       intent(in)  :: shpt(3)
        character(len=:), allocatable, intent(out) :: msg
        integer :: n1, nb, nr
        msg = ''
        if( blk%slot < 1 .or. blk%slot > POLARFT_NSLOTS )then
            msg = 'polarft_workspace%submit: no such slot'
            return
        endif
        if( self%slots(blk%slot)%busy )then
            msg = 'polarft_workspace%submit: the slot holds a block not yet collected'
        else if( .not. self%prepared )then
            msg = 'polarft_workspace%submit: refused: no prepared reference tiles'
        else if( .not. allocated(blk%islots) .or. .not. allocated(blk%wsq) .or. .not. allocated(blk%temps) .or. &
            &.not. allocated(blk%u) )then
            msg = 'polarft_workspace%submit: refused: the block lacks an input'
        endif
        if( len(msg) > 0 ) return
        n1 = self%pftsz + 1
        nb = size(blk%islots)
        nr = self%nrefs
        if( allocated(blk%irefs) )then
            nr = size(blk%irefs)
            if( nr < 1 )then
                msg = 'polarft_workspace%submit: refused: an empty reference list'
            else if( any(blk%irefs < 1 .or. blk%irefs > self%nrefs) )then
                msg = 'polarft_workspace%submit: refused: a reference of the list is not prepared'
            endif
            if( len(msg) > 0 ) return
        endif
        if( nb < 1 .or. any(shpt /= [2 * self%nk, n1, shpt(3)]) .or. size(blk%wsq) /= nb .or. &
            &size(blk%temps) /= nb .or. any(shape(blk%u) /= [nr, nb]) )then
            msg = 'polarft_workspace%submit: refused: the block''s shapes do not match the prepared references'
            return
        endif
        if( any(blk%islots < 1 .or. blk%islots > shpt(3)) )then
            msg = 'polarft_workspace%submit: refused: a particle of the block is outside the batch'
            return
        endif
        if( allocated(blk%banks) .neqv. allocated(blk%l_bank) )then
            msg = 'polarft_workspace%submit: refused: banks and l_bank go together'
            return
        endif
        if( allocated(blk%banks) )then
            if( any(shape(blk%banks) /= [2 * self%nk, n1, nb]) .or. size(blk%l_bank) /= nb )then
                msg = 'polarft_workspace%submit: refused: the banks'' shapes do not match the block'
                return
            endif
        endif
        if( any(.not. (blk%wsq > 0._real64)) )then
            msg = 'polarft_workspace%submit: refused: a particle''s weighted square sum is not positive'
        endif
    end subroutine check_block

    module subroutine polarft_workspace_submit_classic( self, blk, terms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_block_spec), intent(in)    :: blk
        complex(real32),          intent(in)    :: terms(:,:,:)
        integer,                  intent(out)   :: status
        complex(real32), allocatable :: tm(:,:,:)
        real(real32),    allocatable :: pw(:), rmask(:)
        type(mlx_array), allocatable :: scol(:), icol(:), srow(:), irow(:), outs(:)
        type(mlx_array)              :: pt, ptj, pwa, rma, pwj, rmt, p1, p2, g1, g2, rp, cr
        type(classic_table)          :: tab
        type(classic_peaks)          :: pk
        type(mlx_function)           :: f
        real(real32)                 :: nan
        integer                      :: nb, n1, nk, nbt, bpad, rpad, j, t, b, b0, b1, r0, ierr, slot, nr, ntl, gk, gr
        status = 1
        call check_classic(self, blk, shape(terms), self%msg)
        if( len(self%msg) > 0 ) return
        nan  = ieee_value(nan, ieee_quiet_nan)
        if( .not. self%l_pair )then
            f            = mlx_function(polar_pair_callback)
            self%pair_fn = mlx_compile(f, shapeless=.false.)
            self%l_pair  = .true.
        endif
        slot = blk%slot
        n1   = self%pftsz + 1
        nk   = self%nk
        nb   = size(blk%islots)
        nr   = self%nrefs
        ntl  = self%ntiles
        nbt  = (nb + self%bt - 1) / self%bt
        bpad = nbt * self%bt
        rpad = ntl * self%rt
        allocate(tm(2 * nk, n1, bpad), pw(bpad), rmask(rpad), stat=ierr)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%submit: the host staging of the classic block could not be allocated'
            return
        endif
        ! the particles' terms of the objective, padded; each particle's factor: under the correlation the cross terms
        ! (rows nk+1..2nk) come divided by the root of twice the particle's power, so that every pair's cross rows have
        ! one scale (the GPU's inverse transform errs relative to the largest rows of its batch), and the factor is 1,
        ! or 0 without a positive power and for padding, which the stage reads as no power; under the Euclidean
        ! objective 1/(2 wsq) (NaN without a positive power and for padding); the references' mask, 0 for padding
        tm = cmplx(0._real32, 0._real32, real32)
        pw = 0._real32
        if( self%objfun /= OBJFUN_CC ) pw = nan
        do b = 1, nb
            tm(:,:, b) = terms(:,:, blk%islots(b))
            if( self%objfun == OBJFUN_CC )then
                if( blk%sqsum(b) > 0._real64 )then
                    tm(nk+1:2*nk, :, b) = cmplx(cmplx(tm(nk+1:2*nk, :, b), kind=real64) / &
                        &sqrt(2._real64 * blk%sqsum(b)), kind=real32)
                    pw(b) = 1._real32
                endif
            else if( blk%wsq(b) > 0._real64 )then
                pw(b) = real(1._real64 / (2._real64 * blk%wsq(b)), real32)
            endif
        end do
        rmask       = 0._real32
        rmask(1:nr) = 1._real32
        pt  = mlx_from(tm)
        pwa = mlx_from(reshape(pw, [1, 1, bpad]))
        rma = mlx_from(reshape(rmask, [1, rpad, 1]))
        gk  = 4 * nk
        gr  = 2 * self%rt
        allocate(scol(ntl), icol(ntl), srow(nbt), irow(nbt))
        do j = 1, nbt
            b0  = (j - 1) * self%bt + 1
            b1  = j * self%bt
            ptj = mlx_permute(mlx_slice(pt, [1, 1, b0], [2 * nk, n1, b1]), [3, 1, 2])
            pwj = mlx_slice(pwa, [1, 1, b0], [1, 1, b1])
            if( self%objfun == OBJFUN_CC )then
                p1 = packed_terms(mlx_slice(ptj, [1, 1, 1], [self%bt, nk, n1]))
                p2 = packed_terms(mlx_slice(ptj, [1, nk + 1, 1], [self%bt, 2 * nk, n1]))
            else
                p1 = packed_terms(ptj)
            endif
            do t = 1, ntl
                r0  = (t - 1) * self%rt + 1
                rmt = mlx_slice(rma, [1, r0, 1], [1, r0 + self%rt - 1, 1])
                if( self%objfun == OBJFUN_CC )then
                    g1 = reshape(mlx_slice(self%refs_pow, [1, 1, 1, t], [2 * nk, gr, n1, t]), [2 * nk, gr, n1])
                    g2 = reshape(mlx_slice(self%refs_cross, [1, 1, 1, t], [2 * nk, gr, n1, t]), [2 * nk, gr, n1])
                    rp = inverse_transform(self, matmul(p1, g1))
                    cr = inverse_transform(self, matmul(p2, g2))
                    call self%pair_fn%apply([rp, cr, pwj, rmt], outs, ierr)
                else
                    g1 = reshape(mlx_slice(self%refs, [1, 1, 1, t], [gk, gr, n1, t]), [gk, gr, n1])
                    rp = inverse_transform(self, matmul(p1, g1))
                    call self%pair_fn%apply([rp, pwj, rmt], outs, ierr)
                endif
                if( ierr /= 0 )then
                    self%msg = 'polarft_workspace%submit: the compiled pair stage failed'
                    return
                endif
                scol(t) = outs(1)
                icol(t) = outs(2)
                call mlx_async_eval([scol(t), icol(t)])
            end do
            srow(j) = mlx_concatenate(scol, 1)
            irow(j) = mlx_concatenate(icol, 1)
        end do
        tab%scores = mlx_concatenate(srow, 2)
        tab%irots  = mlx_concatenate(irow, 2)
        tab%nrefs  = nr
        tab%nptcls = nb
        call reduce_graph(blk, tab, pk, ierr)
        if( ierr /= 0 )then
            self%msg = 'polarft_workspace%submit: the reduction''s graph failed'
            return
        endif
        call mlx_async_eval([tab%scores, tab%irots, pk%refs, pk%inpls, pk%corrs, pk%nevals])
        associate( s => self%slots(slot) )
            s%tab    = tab
            s%pk     = pk
            s%busy   = .true.
            s%l_rows = blk%rows
            s%reduce = blk%reduce
            s%nrefs  = nr
            s%nptcls = nb
            s%nrots  = self%nrots
            s%rpad   = rpad
            s%bpad   = bpad
        end associate
        status = 0
    end subroutine polarft_workspace_submit_classic

    ! the reason a classic block cannot be scored, or an empty string; shpt is the shape of the particles' terms
    subroutine check_classic( self, blk, shpt, msg )
        class(polarft_workspace),      intent(in)  :: self
        type(polarft_block_spec),      intent(in)  :: blk
        integer,                       intent(in)  :: shpt(3)
        character(len=:), allocatable, intent(out) :: msg
        integer :: nb
        msg = ''
        if( blk%slot < 1 .or. blk%slot > POLARFT_NSLOTS )then
            msg = 'polarft_workspace%submit: no such slot'
        else if( self%slots(blk%slot)%busy )then
            msg = 'polarft_workspace%submit: the slot holds a block not yet collected'
        else if( .not. self%prepared )then
            msg = 'polarft_workspace%submit: refused: no prepared reference tiles'
        else if( allocated(blk%irefs) .or. allocated(blk%pair_ptr) .or. allocated(blk%banks) )then
            msg = 'polarft_workspace%submit: refused: a classic block scores every reference in order, unshifted'
        else if( .not. allocated(blk%islots) .or. .not. allocated(blk%wsq) )then
            msg = 'polarft_workspace%submit: refused: the block lacks an input'
        endif
        if( len(msg) > 0 ) return
        nb = size(blk%islots)
        if( nb < 1 .or. any(shpt /= [2 * self%nk, self%pftsz + 1, shpt(3)]) .or. size(blk%wsq) /= nb )then
            msg = 'polarft_workspace%submit: refused: the block''s shapes do not match the prepared references'
        else if( any(blk%islots < 1 .or. blk%islots > shpt(3)) )then
            msg = 'polarft_workspace%submit: refused: a particle of the block is outside the batch'
        else if( self%objfun == OBJFUN_CC .and. .not. allocated(blk%sqsum) )then
            msg = 'polarft_workspace%submit: refused: the correlation needs the particles'' powers'
        endif
        if( len(msg) > 0 ) return
        msg = classic_refusal(blk, self%nrefs, nb)
    end subroutine check_classic

    ! the compiled pair stage: four inputs, the correlation (the cross rows already scaled by the particle's power,
    ! the factor 1 or 0); three, the Euclidean score. A rotation without a
    ! finite score (a power not positive, a padded reference or particle) is below every score; a pair with none
    ! has POLAR_SCORE_INVALID and rotation 0
    module subroutine polar_pair_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
        type(mlx_array) :: inv, zero, izero, ok, sc, d, valid, irot0, best
        integer         :: shp(3), rt, bt
        status = 1
        if( size(inputs) /= 3 .and. size(inputs) /= 4 ) return
        shp   = inputs(1)%shape()
        rt    = shp(2)
        bt    = shp(3)
        inv   = mlx_from(POLAR_SCORE_INVALID)
        zero  = mlx_from(0._real32)
        izero = mlx_from(0_int32)
        if( size(inputs) == 4 )then
            ! cross / sqrt(power x the particle's factor), where both are positive and the reference is real
            ok = ((inputs(1) > 0._real32) .and. (inputs(3) > 0._real32)) .and. (inputs(4) > 0.5_real32)
            sc = merge(inputs(2) / sqrt(merge(inputs(1), mlx_from(1._real32), ok) * inputs(3)), inv, ok)
        else
            ! exp(-max(0, d)) of the distance with the invalid marker's rule; a particle without power is NaN
            d     = inputs(1) * inputs(2) + 1._real32
            valid = d <= real(POLAR_DIST_MAX, real32)
            sc    = merge(exp(-max(d, zero)), zero, valid)
            ok    = (.not. mlx_isnan(d)) .and. (inputs(3) > 0.5_real32)
            sc    = merge(sc, inv, ok)
        endif
        irot0 = maxloc(sc, 1)
        best  = reshape(mlx_take_along_dim(sc, reshape(irot0, [1, rt, bt]), 1), [rt, bt])
        ok    = best > 0.5_real32 * POLAR_SCORE_INVALID
        allocate(outputs(2))
        outputs(1) = best
        outputs(2) = merge(irot0, izero, ok)
        status = 0
    end subroutine polar_pair_callback

    module subroutine polarft_workspace_collect( self, slot, dists, irots, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: slot
        real(real32),             intent(inout) :: dists(:,:)
        integer,                  intent(inout) :: irots(:,:)
        integer,                  intent(out)   :: status
        real(real32), allocatable :: dd(:,:), rr(:,:,:)
        integer,      allocatable :: ii(:,:)
        integer                   :: nr, nb
        status = 1
        if( slot < 1 .or. slot > POLARFT_NSLOTS )then
            self%msg = 'polarft_workspace%collect: no such slot'
            return
        endif
        if( .not. self%slots(slot)%busy )then
            self%msg = 'polarft_workspace%collect: the slot holds no block'
            return
        endif
        if( self%slots(slot)%reduce /= 0 )then
            self%msg = 'polarft_workspace%collect: the slot holds a classic block (collect_peaks)'
            return
        endif
        if( allocated(self%rows_host) ) deallocate(self%rows_host)
        associate( s => self%slots(slot) )
            nr = s%nrefs
            nb = s%nptcls
            if( any(shape(dists) /= [nr, nb]) .or. any(shape(irots) /= [nr, nb]) )then
                self%msg = 'polarft_workspace%collect: the entries'' shapes are not (references, particles of the block)'
            else
                allocate(dd(s%rpad, s%bpad), ii(s%rpad, s%bpad))
                call mlx_to(dd, s%dists, status=status)
                if( status == 0 ) call mlx_to(ii, s%irots, status=status)
                if( status == 0 .and. s%l_rows )then
                    allocate(rr(s%nrots, s%rpad, s%bpad))
                    call mlx_to(rr, s%rows, status=status)
                endif
                if( status == 0 )then
                    dists = dd(1:nr, 1:nb)
                    irots = ii(1:nr, 1:nb)
                    if( s%l_rows ) self%rows_host = rr(:, 1:nr, 1:nb)
                else
                    self%msg = 'polarft_workspace%collect: the block could not be evaluated'
                endif
            endif
            call s%dists%kill()
            call s%irots%kill()
            call s%rows%kill()
            s%busy = .false.
        end associate
    end subroutine polarft_workspace_collect

    module subroutine take_rows( self, rows )
        class(polarft_workspace),  intent(inout) :: self
        real(real32), allocatable, intent(out)   :: rows(:,:,:)
        if( allocated(self%rows_host) ) call move_alloc(self%rows_host, rows)
    end subroutine take_rows

end submodule mlxf_toy_polarft_workspace_score
