!@descr: the toy polar calculator's block scoring: score_block_posterior with SIMPLE's block kernel, and the blocks in flight
! A block is the particles of one half against references of that parity. On the host backend
! score_block_posterior is a miniature of SIMPLE's kernel, in single precision: per tile of PFTC_BLOCK_NR
! references both sums of every angular bin over the 2nk shell terms, each pair's inverse transform (a direct
! sum, or under l_fft FFTW's plan of a particle's tile on the thread's buffers, as SIMPLE's), the distances and the
! draw from the posterior with the pair's keyed variate. It is thread-safe: a thread writes its own work and its
! block's entries, nothing else. On the MLX backend the glue queues the block in the parity's workspace and the
! entries come back at collection.
submodule (mlxf_toy_polarft_calc) mlxf_toy_polarft_block
!$ use omp_lib,     only: omp_get_thread_num, omp_in_parallel
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan, ieee_is_finite
use mlxf_test_defs, only: POLAR_DIST_MAX, POLAR_DIST_INVALID, POLAR_DIST_VALID, POLAR_ARG_CUTOFF, OBJFUN_EUCLID, &
                          FFTW_MISSING, fftw_rows_spec
use mlxf_test_fftw, only: fftw_available, fftw_alloc_cbuf, fftw_alloc_rbuf, fftw_free_cbuf, fftw_free_rbuf
implicit none

! why the host kernel cannot score a block (block_refusal's codes)
character(len=*), parameter :: BLOCK_REFUSALS(15) = [character(len=120) :: &
    &'polarft_calc: refused: no calculator on the host backend (new)', &
    &'polarft_calc: refused: references were set and not memoized (memoize_refs)', &
    &'polarft_calc: refused: the reference tiles are not those of the memoized references and tile plan (memoize_refs)', &
    &'polarft_calc: refused: the particle memos are not those of the particles set (memoize_ptcls)', &
    &'polarft_calc: refused: no shell weights (set_sigma2_weights)', &
    &'polarft_calc: refused: no keys of the draws (set_draw_keys)', &
    &'polarft_calc: refused: the team exceeds the block kernel''s work (the parameters'' nthr)', &
    &'polarft_calc%score_block_posterior: refused: a block holds 1 to PFTC_BLOCK_NB particles', &
    &'polarft_calc%score_block_posterior: refused: a reference is outside 1..nrefs', &
    &'polarft_calc%score_block_posterior: refused: banks and l_bank go together, the banks (2nk, pftsz+1, nb)', &
    &'polarft_calc: refused: a particle index is outside the calculator''s range', &
    &'polarft_calc: refused: a particle index is not in the batch', &
    &'polarft_calc: refused: the block mixes the two halves', &
    &'polarft_calc: refused: an empty reference list', &
    &'polarft_calc: refused: the reference list repeats a reference']

contains

    module subroutine score_block_posterior( self, nb, iptcls, nr, irefs, temps, dists, irots, banks, l_bank )
        class(polarft_calc),       intent(inout) :: self
        integer,                   intent(in)    :: nb, nr
        integer,                   intent(in)    :: iptcls(nb), irefs(nr)
        real(real32),              intent(in)    :: temps(nb)
        real(real32),              intent(out)   :: dists(nr, nb)
        integer,                   intent(out)   :: irots(nr, nb)
        complex(real32), optional, intent(in)    :: banks(:,:,:)
        logical,         optional, intent(in)    :: l_bank(nb)
        complex(real32) :: acc
        real(real64)    :: u
        integer         :: ithr, why, i, i1, ieo, b, j, kk, n1, r0, nt, ir, iref, irot, icol, st
        logical         :: l_serial, l_banks, l_b
        ! SIMPLE's block kernel scores the Euclidean objective only
        if( self%cc_objfun /= OBJFUN_EUCLID )then
            dists = huge(dists)
            irots = 1
            l_serial = .true.
            !$ l_serial = .not. omp_in_parallel()
            if( l_serial ) self%msg = 'polarft_calc%score_block_posterior: refused: the block posterior requires '// &
                &'the Euclidean objective (cc_objfun)'
            return
        endif
        if( self%l_mlx )then
            call score_block_posterior_mlx(self, nb, iptcls, nr, irefs, temps, dists, irots, banks, l_bank)
            return
        endif
        dists    = huge(dists)
        irots    = 1
        ithr     = 1
        l_serial = .true.
        !$ ithr     = omp_get_thread_num() + 1
        !$ l_serial = .not. omp_in_parallel()
        l_banks = present(banks)
        why     = block_refusal(self, iptcls, irefs, ithr)
        if( why == 0 .and. (l_banks .neqv. present(l_bank)) ) why = 10
        if( why == 0 .and. l_banks )then
            if( size(banks, 1) /= 2 * self%nk .or. size(banks, 2) /= self%pftsz + 1 .or. size(banks, 3) < nb ) why = 10
        endif
        ! where SIMPLE stops, the entries stay invalid; the reason is kept when no other thread can be writing it
        if( l_serial )then
            self%msg = ''
            if( why /= 0 ) self%msg = trim(BLOCK_REFUSALS(why))
        endif
        if( why /= 0 ) return
        n1  = self%pftsz + 1
        i1  = self%pinds(iptcls(1))
        ieo = merge(REF_EVEN, REF_ODD, self%iseven(i1))
        associate( bw => self%bwork(ithr) )
            ! the particle terms of every bin, copied from the memo (or the seed bank): rows 1..nk w_k FT(CTF2),
            ! rows nk+1..2nk -2 w_k FT(X.CTF)
            do b = 1, nb
                i           = self%pinds(iptcls(b))
                bw%norms(b) = self%wsqsums_ptcls(i) * real(2 * self%nrots, real64)
                l_b         = .false.
                if( l_banks ) l_b = l_bank(b)
                do j = 1, n1
                    if( l_b )then
                        bw%pterms(:, b, j) = banks(:, j, b)
                    else
                        bw%pterms(:, b, j) = self%ft_ptcl_wterms(:, j, i)
                    endif
                end do
            end do
            do r0 = 1, nr, PFTC_BLOCK_NR
                nt = min(PFTC_BLOCK_NR, nr - r0 + 1)
                ! D(b, ir) = sum_k conj(P(k, b)) G(k, ir) of every bin, the conjugate of the pair's sums; G is the
                ! reference's memo, read in place
                do j = 1, n1
                    do ir = 1, nt
                        iref = irefs(r0 + ir - 1)
                        do b = 1, nb
                            acc = cmplx(0._real32, 0._real32, real32)
                            do kk = 1, 2 * self%nk
                                acc = acc + conjg(bw%pterms(kk, b, j)) * self%ft_ref_terms(kk, j, iref, ieo)
                            end do
                            bw%prods(b, ir, j) = acc
                        end do
                    end do
                end do
                ! under l_fft, SIMPLE's order: each pair's bins contiguous (the conjugate back, zero past the tile's
                ! references), one particle's tile per inverse transform; a refused execution leaves its entries invalid
                if( self%l_fft )then
                    do b = 1, nb
                        do ir = 1, PFTC_BLOCK_NR
                            icol = (b - 1) * PFTC_BLOCK_NR + ir
                            if( ir <= nt )then
                                bw%fct(:, icol) = conjg(bw%prods(b, ir, :))
                            else
                                bw%fct(:, icol) = cmplx(0._real32, 0._real32, real32)
                            endif
                        end do
                        icol = (b - 1) * PFTC_BLOCK_NR + 1
                        call self%plans(PLAN_BLOCK)%rows(bw%fct(:, icol:icol + PFTC_BLOCK_NR - 1), &
                            &bw%fout(:, icol:icol + PFTC_BLOCK_NR - 1), st)
                        if( st /= 0 ) bw%fout(:, icol:icol + PFTC_BLOCK_NR - 1) = ieee_value(1._real32, ieee_quiet_nan)
                    end do
                endif
                ! each pair's bins (the conjugate back), its inverse transform, its distances and its keyed draw
                do b = 1, nb
                    do ir = 1, nt
                        iref  = irefs(r0 + ir - 1)
                        if( self%l_fft )then
                            bw%out = bw%fout(:, (b - 1) * PFTC_BLOCK_NR + ir)
                        else
                            bw%ct = conjg(bw%prods(b, ir, :))
                            call ring_inverse(self%idft_e, bw%ct, bw%out)
                        endif
                        u = keyed_variate(self%rnd_seed, iptcls(b), self%ref_full(iref))
                        call euclid_dists_from_crvec(self%nrots, bw%out, bw%norms(b), bw%rot_dists)
                        ! a row without a valid rotation keeps rotation 1 at the invalid marker
                        call draw_posterior_row(bw%rot_dists, temps(b), bw%rot_cdf, u, irot)
                        if( irot > 0 )then
                            irots(r0 + ir - 1, b) = irot
                            dists(r0 + ir - 1, b) = bw%rot_dists(irot)
                        endif
                        if( self%l_rows ) bw%rows(:, r0 + ir - 1, b) = bw%rot_dists
                        if( self%l_mins .and. allocated(bw%mins) ) bw%mins(r0 + ir - 1, b) = minval(bw%rot_dists)
                    end do
                end do
            end do
            bw%last = [nr, nb]
        end associate
    end subroutine score_block_posterior

    ! the code of the reason a block cannot be scored by the host kernel on thread ithr, 0 when it can
    ! (BLOCK_REFUSALS); it reads the calculator and writes nothing
    pure integer function block_refusal( self, iptcls, irefs, ithr ) result(why)
        class(polarft_calc), intent(in) :: self
        integer,             intent(in) :: iptcls(:), irefs(:), ithr
        integer :: b, i
        why = 0
        if( .not. self%existence .or. .not. allocated(self%bwork) )then
            why = 1
        else if( self%l_refs_pending )then
            why = 2
        else if( self%ref_gen_tiles /= self%ref_gen )then
            why = 3
        else if( self%ptcl_gen_memo /= self%ptcl_gen )then
            why = 4
        else if( .not. self%l_weights )then
            why = 5
        else if( .not. self%l_keys )then
            why = 6
        endif
        if( why /= 0 ) return
        if( ithr > size(self%bwork) )then
            why = 7
        else if( size(iptcls) < 1 .or. size(iptcls) > PFTC_BLOCK_NB )then
            why = 8
        else if( any(irefs < 1 .or. irefs > self%nrefs) )then
            why = 9
        else if( any(iptcls < self%pfromto(1) .or. iptcls > self%pfromto(2)) )then
            why = 11
        else if( size(irefs) < 1 )then
            why = 14
        else if( has_repeat(irefs, self%nrefs) )then
            why = 15
        endif
        if( why /= 0 ) return
        do b = 1, size(iptcls)
            i = self%pinds(iptcls(b))
            if( i < 1 )then
                why = 12
                return
            endif
            if( self%iseven(i) .neqv. self%iseven(self%pinds(iptcls(1))) ) why = 13
        end do
    end function block_refusal

    ! whether a list of references of 1..nrefs holds one twice
    pure logical function has_repeat( irefs, nrefs )
        integer, intent(in) :: irefs(:), nrefs
        logical :: seen(nrefs)
        integer :: r
        has_repeat = .false.
        seen       = .false.
        do r = 1, size(irefs)
            if( seen(irefs(r)) )then
                has_repeat = .true.
                return
            endif
            seen(irefs(r)) = .true.
        end do
    end function has_repeat

    pure module function block_list_refusal( self, irefs ) result(msg)
        class(polarft_calc), intent(in) :: self
        integer,             intent(in) :: irefs(:)
        character(len=:), allocatable :: msg
        msg = ''
        if( size(irefs) < 1 )then
            msg = trim(BLOCK_REFUSALS(14))
        else if( any(irefs < 1 .or. irefs > self%nrefs) )then
            msg = trim(BLOCK_REFUSALS(9))
        else if( has_repeat(irefs, self%nrefs) )then
            msg = trim(BLOCK_REFUSALS(15))
        endif
    end function block_list_refusal

    ! FFTW's plan of one pair on the thread's buffers: the pair's bins into column 1, their samples out of it
    module subroutine ring_inverse_fft( plan, fct, fout, c, r )
        type(fftw_plan),                      intent(in)  :: plan
        complex(real32), pointer, contiguous, intent(in)  :: fct(:,:)
        real(real32),    pointer, contiguous, intent(in)  :: fout(:,:)
        complex(real32),                      intent(in)  :: c(:)
        real(real32),                         intent(out) :: r(:)
        integer :: st
        fct(:, 1) = c
        call plan%rows(fct(:, 1:1), fout(:, 1:1), st)
        if( st == 0 )then
            r = fout(:, 1)
        else
            r = ieee_value(1._real32, ieee_quiet_nan)
        endif
    end subroutine ring_inverse_fft

    ! the direct sum: the first and the last bin once (their imaginary parts are ignored, as an inverse real
    ! transform ignores them), the others twice
    pure module subroutine ring_inverse( e, c, r )
        complex(real32), intent(in)  :: e(:,:), c(:)
        real(real32),    intent(out) :: r(:)
        real(real32) :: acc
        integer      :: n, p, n1
        n1 = size(c)
        do n = 1, size(r)
            acc = real(c(1)) + real(c(n1)) * real(e(n1, n))
            do p = 2, n1 - 1
                acc = acc + 2._real32 * (real(c(p)) * real(e(p, n)) - aimag(c(p)) * aimag(e(p, n)))
            end do
            r(n) = acc
        end do
    end subroutine ring_inverse

    pure module subroutine euclid_dists_from_crvec( n, r, norm, dists )
        integer,      intent(in)  :: n
        real(real32), intent(in)  :: r(n)
        real(real64), intent(in)  :: norm
        real(real32), intent(out) :: dists(n)
        real(real32) :: rnorm, vmax, v
        integer      :: p
        rnorm = real(1._real64 / norm, real32)
        vmax  = real(POLAR_DIST_MAX, real32)
        do p = 1, n
            v        = 1._real32 + r(p) * rnorm
            dists(p) = merge(POLAR_DIST_INVALID, v, v > vmax)
        end do
    end subroutine euclid_dists_from_crvec

    ! SIMPLE's draw_posterior_row: one rotation from the posterior over a row at the inverse temperature temp, p_r
    ! proportional to exp(-temp (dist_r - dist_min)) over the valid distances: float32 weights (posterior_weights),
    ! their compensated total and prefixes, a float32 variate; the first rotation with a weight whose prefix reaches
    ! u times the total, else the minimising one; 0 when no distance is valid. w is the work array
    pure subroutine draw_posterior_row( dists, temp, w, u, which )
        real(real32), intent(in)    :: dists(:), temp
        real(real32), intent(inout) :: w(:)
        real(real64), intent(in)    :: u
        integer,      intent(out)   :: which
        real(real32) :: wsum, tgt, prefix(size(dists)), dmin
        integer      :: r, imin, n
        n     = size(dists)
        which = 0
        imin  = 0
        dmin  = huge(dmin)
        do r = 1, n
            if( ieee_is_finite(dists(r)) .and. dists(r) < POLAR_DIST_VALID )then
                if( dists(r) < dmin )then
                    dmin = dists(r)
                    imin = r
                endif
            endif
        end do
        if( imin == 0 ) return
        ! the mode's weight is exp(0) = 1 whatever temp, so the total is at least 1
        call posterior_weights(dists, temp, dmin, w(1:n))
        wsum = sum_compensated(w(1:n))
        tgt  = real(u, real32) * wsum
        call cumsum_compensated(w(1:n), prefix)
        do r = 1, n
            if( w(r) <= 0._real32 ) cycle
            if( prefix(r) >= tgt )then
                which = r
                exit
            endif
        end do
        ! rounding at the top of the cumulative sum
        if( which == 0 ) which = imin
    end subroutine draw_posterior_row

    ! SIMPLE's posterior_weights: exp(-temp (dist_r - dmin)) in float32 by exp_neg_array, the argument capped at
    ! POLAR_ARG_CUTOFF (exactly zero there) for an invalid distance and beyond the cap
    pure subroutine posterior_weights( dists, temp, dmin, w )
        real(real32), intent(in)  :: dists(:), temp, dmin
        real(real32), intent(out) :: w(:)
        real(real32) :: arg(size(dists)), tpos, lim, dd
        logical      :: lvalid, lcut
        integer      :: r
        tpos = max(0._real32, temp)
        lim  = huge(lim)
        if( tpos > 0._real32 ) lim = real(min(real(POLAR_ARG_CUTOFF, real64) / real(tpos, real64), &
            &real(huge(lim), real64)), real32)
        do r = 1, size(dists)
            lvalid = ieee_is_finite(dists(r)) .and. dists(r) < POLAR_DIST_VALID
            dd     = merge(dists(r) - dmin, 0._real32, lvalid)
            lcut   = dd > lim .or. .not. lvalid
            dd     = merge(lim, dd, dd > lim)
            arg(r) = merge(POLAR_ARG_CUTOFF, tpos * dd, lcut)
        end do
        call exp_neg_array(size(dists), arg, w)
    end subroutine posterior_weights

    ! SIMPLE's float32 compensated total: the correction is lost under reassociation, so the arithmetic is kept as
    ! written
    pure module function sum_compensated( x ) result(total)
        real(real32), intent(in) :: x(:)
        real(real32) :: total
        real(real32) :: correction, y, next
        integer      :: i
        total      = 0._real32
        correction = 0._real32
        do i = 1, size(x)
            y          = x(i) - correction
            next       = total + y
            correction = (next - total) - y
            total      = next
        end do
    end function sum_compensated

    ! SIMPLE's prefixes in sum_compensated's float32 order; the last prefix is exactly its total
    pure subroutine cumsum_compensated( x, prefix )
        real(real32), intent(in)  :: x(:)
        real(real32), intent(out) :: prefix(size(x))
        real(real32) :: total, correction, y, next
        integer      :: i
        total      = 0._real32
        correction = 0._real32
        do i = 1, size(x)
            y          = x(i) - correction
            next       = total + y
            correction = (next - total) - y
            total      = next
            prefix(i)  = total
        end do
    end subroutine cumsum_compensated

    ! SIMPLE's y = exp(-x) element by element for x >= 0 in single precision, exactly 0 from x = 80 on: exp(-x) =
    ! 2^-k exp(t) with t = k ln2 - x in [-ln2/2, ln2/2] exact (ln2 in two parts) and a polynomial in t; selects, no
    ! branches
    pure module subroutine exp_neg_array( n, x, y )
        integer,      intent(in)  :: n
        real(real32), intent(in)  :: x(n)
        real(real32), intent(out) :: y(n)
        real(real32), parameter :: XCUT = 80._real32
        real(real32), parameter :: INVLN2 = 1.44269504088896341_real32, LN2HI = 0.693359375_real32
        real(real32), parameter :: LN2LO = -2.12194440e-4_real32
        real(real32), parameter :: C2 = 4.999999404e-1_real32, C3 = 1.666652113e-1_real32, C4 = 4.166838527e-2_real32
        real(real32), parameter :: C5 = 8.368721232e-3_real32, C6 = 1.381466398e-3_real32
        ! 1.5 2^23: adding and subtracting it rounds to the nearest integer
        real(real32), parameter :: RND = 12582912._real32
        real(real32)            :: xc, kf, t, p, s
        integer                 :: i, k
        do i = 1, n
            xc   = merge(XCUT, x(i), x(i) > XCUT)
            kf   = xc * INVLN2 + RND
            kf   = kf - RND
            k    = int(kf)
            t    = (kf * LN2HI - xc) + kf * LN2LO
            p    = C2 + t * (C3 + t * (C4 + t * (C5 + t * C6)))
            p    = 1._real32 + (t + t * t * p)
            ! from XCUT on the scale's exponent field is 0: the scale, and y, are exactly 0
            k    = merge(127, k, x(i) >= XCUT)
            s    = transfer(ishft(127 - k, 23), s)
            y(i) = p * s
        end do
    end subroutine exp_neg_array

    module subroutine new_block_work( self, nthr_team )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: nthr_team
        character(len=:), allocatable :: msg
        real(real64)                  :: angle
        integer                       :: ithr, n1, p, n, st(2)
        call kill_block_work(self)
        if( self%l_fft .and. .not. fftw_available() )then
            self%msg = 'polarft_calc%new: refused: l_fft: '//FFTW_MISSING
            return
        endif
        n1 = self%pftsz + 1
        allocate(self%bwork(nthr_team))
        do ithr = 1, nthr_team
            allocate(self%bwork(ithr)%pterms(2 * self%nk, PFTC_BLOCK_NB, n1), &
                &self%bwork(ithr)%prods(PFTC_BLOCK_NB, PFTC_BLOCK_NR, n1), self%bwork(ithr)%ct(n1), &
                &self%bwork(ithr)%out(self%nrots), self%bwork(ithr)%norms(PFTC_BLOCK_NB), &
                &self%bwork(ithr)%rot_dists(self%nrots), self%bwork(ithr)%rot_cdf(self%nrots))
            if( self%l_mins ) allocate(self%bwork(ithr)%mins(self%nrefs, PFTC_BLOCK_NB))
        end do
        ! under l_fft SIMPLE's work: each thread's buffers of a block's pairs from FFTW, and the plans of a
        ! particle's tile and of one pair made on the first thread's, serially (the team shares them)
        if( self%l_fft )then
            do ithr = 1, nthr_team
                call fftw_alloc_cbuf(self%bwork(ithr)%fct, n1, PFTC_BLOCK_NB * PFTC_BLOCK_NR, st(1))
                call fftw_alloc_rbuf(self%bwork(ithr)%fout, self%nrots, PFTC_BLOCK_NB * PFTC_BLOCK_NR, st(2))
                if( any(st /= 0) )then
                    self%msg = 'polarft_calc%new: refused: l_fft: FFTW allocated no buffer'
                    return
                endif
            end do
            allocate(self%plans(2))
            call self%plans(PLAN_BLOCK)%new_rows(fftw_rows_spec(n=self%nrots, howmany=PFTC_BLOCK_NR), msg, &
                &cin=self%bwork(1)%fct, rout=self%bwork(1)%fout)
            if( len(msg) == 0 ) call self%plans(PLAN_PAIR)%new_rows(fftw_rows_spec(n=self%nrots, howmany=1), msg, &
                &cin=self%bwork(1)%fct, rout=self%bwork(1)%fout)
            if( len(msg) > 0 ) self%msg = 'polarft_calc%new: refused: l_fft: '//msg
            return
        endif
        ! the inverse transform's factors (positive exponent), computed in double precision and rounded once
        allocate(self%idft_e(n1, self%nrots))
        do n = 1, self%nrots
            do p = 1, n1
                angle = 2._real64 * acos(-1._real64) * real(mod((p - 1) * (n - 1), self%nrots), real64) / &
                    &real(self%nrots, real64)
                self%idft_e(p, n) = cmplx(cos(angle), sin(angle), real32)
            end do
        end do
    end subroutine new_block_work

    module subroutine kill_block_work( self )
        class(polarft_calc), intent(inout) :: self
        integer :: ithr
        if( allocated(self%plans) )then
            do ithr = 1, size(self%plans)
                call self%plans(ithr)%kill()
            end do
            deallocate(self%plans)
        endif
        if( allocated(self%bwork) )then
            do ithr = 1, size(self%bwork)
                call fftw_free_cbuf(self%bwork(ithr)%fct)
                call fftw_free_rbuf(self%bwork(ithr)%fout)
            end do
            deallocate(self%bwork)
        endif
        if( allocated(self%idft_e) ) deallocate(self%idft_e)
    end subroutine kill_block_work

    pure module function keyed_variate( seed, iptcl, iref ) result(u)
        integer, intent(in) :: seed, iptcl, iref
        real(real64)              :: u
        integer(int64), parameter :: M = 2147483647_int64, A = 48271_int64
        integer(int64)            :: x
        integer                   :: i
        x = mod(int(seed, int64) * 1000003_int64 + int(iptcl, int64) * 7919_int64 + int(iref, int64) * 104729_int64, M)
        if( x == 0_int64 ) x = 1_int64
        do i = 1, 4
            x = mod(A * x, M)
        end do
        u = real(x - 1_int64, real64) / real(M - 1_int64, real64)
    end function keyed_variate

    module subroutine set_draw_keys( self, seed, ref_full )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: seed
        integer,             intent(in)    :: ref_full(:)
        if( .not. self%existence )then
            self%msg = 'polarft_calc%set_draw_keys: refused: no calculator (new)'
            return
        endif
        if( size(ref_full) /= self%nrefs )then
            self%msg = 'polarft_calc%set_draw_keys: refused: one full index per reference'
            return
        endif
        self%msg      = ''
        self%rnd_seed = seed
        self%ref_full = ref_full
        self%l_keys   = .true.
    end subroutine set_draw_keys

    module subroutine check_block_work( self, nthr_team )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: nthr_team
        integer :: why
        self%msg = ''
        if( self%l_mlx )then
            self%msg = 'polarft_calc%check_block_work: refused: the calculator is on the MLX backend, whose blocks '// &
                &'one thread submits'
            return
        endif
        why = block_refusal(self, [integer ::], [integer ::], nthr_team)
        ! an empty block tells only whether the calculator and its team's work are ready
        if( why == 8 ) why = 0
        if( why /= 0 ) self%msg = trim(BLOCK_REFUSALS(why))
    end subroutine check_block_work

    module subroutine set_block_variates( self, u )
        class(polarft_calc),       intent(inout) :: self
        real(real32), allocatable, intent(inout) :: u(:,:)
        self%msg = ''
        if( allocated(self%u_next) ) deallocate(self%u_next)
        if( allocated(u) ) call move_alloc(u, self%u_next)
    end subroutine set_block_variates

    module subroutine set_block_refs( self, irefs )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: irefs(:)
        if( allocated(self%refs_next) ) deallocate(self%refs_next)
        self%msg = block_list_refusal(self, irefs)
        if( len(self%msg) == 0 ) self%refs_next = irefs
    end subroutine set_block_refs

    module subroutine set_block_pairs( self, ptr, irefs )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: ptr(:), irefs(:)
        integer :: nb
        if( allocated(self%refs_next) ) deallocate(self%refs_next)
        if( allocated(self%pair_ptr_next) ) deallocate(self%pair_ptr_next)
        self%msg = ''
        nb       = size(ptr) - 1
        if( nb < 1 .or. size(irefs) < 1 )then
            self%msg = 'polarft_calc%set_block_pairs: refused: a pair at least'
        else if( ptr(1) /= 1 .or. ptr(nb + 1) /= size(irefs) + 1 .or. any(ptr(2:) < ptr(:nb)) )then
            self%msg = 'polarft_calc%set_block_pairs: refused: the pointers are not a partition of the references'
        else if( any(irefs < 1 .or. irefs > self%nrefs) )then
            self%msg = trim(BLOCK_REFUSALS(9))
        endif
        if( len(self%msg) > 0 ) return
        self%pair_ptr_next = ptr
        self%refs_next     = irefs
    end subroutine set_block_pairs

    module subroutine set_block_banks( self, banks, l_bank )
        class(polarft_calc), intent(inout) :: self
        complex(real32),     intent(in)    :: banks(:,:,:)
        logical,             intent(in)    :: l_bank(:)
        self%msg         = ''
        self%banks_next  = banks
        self%l_bank_next = l_bank
    end subroutine set_block_banks

    module subroutine shifted_ptcl_terms( self, iptcl, xctf, bank )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: iptcl
        complex(real32),     intent(in)    :: xctf(:,:)
        complex(real32),     intent(out)   :: bank(2 * self%nk, self%pftsz + 1)
        real(real32) :: wk
        integer      :: i, ih, j, kk
        bank = cmplx(0._real32, 0._real32, real32)
        i    = ptcl_slot(self, iptcl)
        if( i == 0 )then
            self%msg = 'polarft_calc%shifted_ptcl_terms: refused: the particle is not in the batch'
            return
        endif
        if( size(xctf, 1) /= self%pftsz + 1 .or. size(xctf, 2) /= self%nk )then
            self%msg = 'polarft_calc%shifted_ptcl_terms: refused: the shifted transform is not (pftsz+1, shells)'
            return
        endif
        self%msg = ''
        ih       = merge(REF_EVEN, REF_ODD, self%iseven(i))
        do j = 1, self%pftsz + 1
            do kk = 1, self%nk
                wk = self%sigma2_wk(self%kfromto(1) + kk - 1, ih)
                bank(kk, j)           = self%ft_ptcl_wterms(kk, j, i)
                bank(self%nk + kk, j) = (-2._real32 * wk) * xctf(j, kk)
            end do
        end do
    end subroutine shifted_ptcl_terms

    module subroutine set_block_options( self, rows, profile )
        class(polarft_calc), intent(inout) :: self
        logical,             intent(in)    :: rows, profile
        integer :: ithr
        self%msg       = ''
        self%l_rows    = rows
        self%l_profile = profile
        ! the host kernel keeps a thread's rows in that thread's work
        if( .not. allocated(self%bwork) ) return
        do ithr = 1, size(self%bwork)
            if( allocated(self%bwork(ithr)%rows) ) deallocate(self%bwork(ithr)%rows)
            if( rows ) allocate(self%bwork(ithr)%rows(self%nrots, self%nrefs, PFTC_BLOCK_NB))
            self%bwork(ithr)%last = 0
        end do
    end subroutine set_block_options

    module subroutine set_block_reduction( self, reduce, npeaks )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: reduce, npeaks
        self%msg = ''
        if( .not. self%l_mlx )then
            self%msg = 'polarft_calc%set_block_reduction: refused: the device''s reductions run on the MLX backend '// &
                &'(the host''s are the strategies'')'
        else if( reduce < 0 .or. reduce > 3 )then
            self%msg = 'polarft_calc%set_block_reduction: refused: the reduction is 0 or a code of STRATEGY3D_REDUCE'
        else if( npeaks < 1 )then
            self%msg = 'polarft_calc%set_block_reduction: refused: npeaks is at least 1'
        endif
        if( len(self%msg) > 0 ) return
        self%block_reduce = reduce
        self%block_npeaks = npeaks
    end subroutine set_block_reduction

    module subroutine set_prev_refs( self, prev_refs, ranks )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: prev_refs(:), ranks(:,:)
        self%msg        = ''
        self%prev_next  = prev_refs
        self%ranks_next = ranks
    end subroutine set_prev_refs

    module subroutine collect_block_peaks( self, slot, peaks )
        class(polarft_calc),     intent(inout) :: self
        integer,                 intent(in)    :: slot
        type(polar_block_peaks), intent(inout) :: peaks
        integer :: ieo
        self%msg = ''
        if( slot < 1 .or. slot > NSLOTS )then
            self%msg = 'polarft_calc%collect_block_peaks: refused: no such slot'
            return
        endif
        ieo = self%slot_ieo(slot)
        if( ieo == 0 .or. .not. self%existence )then
            self%msg = 'polarft_calc%collect_block_peaks: refused: the slot holds no block'
            return
        endif
        self%slot_ieo(slot) = 0
        if( self%l_mlx ) call collect_block_peaks_mlx(self, slot, ieo, peaks)
    end subroutine collect_block_peaks

    module subroutine submit_block( self, slot, nb, iptcls, temps )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: slot, nb
        integer,             intent(in)    :: iptcls(nb)
        real(real32),        intent(in)    :: temps(nb)
        type(polarft_block_spec) :: blk
        self%msg  = ''
        blk%slot  = slot
        blk%temps = temps
        if( self%l_mlx )then
            call submit_block_mlx(self, blk, iptcls)
        else
            self%msg = 'polarft_calc%submit_block: refused: a block is in flight on the MLX backend only'
        endif
    end subroutine submit_block

    module subroutine collect_block( self, slot, dists, irots )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: slot
        real(real32),        intent(inout) :: dists(:,:)
        integer,             intent(inout) :: irots(:,:)
        integer :: ieo
        self%msg = ''
        if( slot < 1 .or. slot > NSLOTS )then
            self%msg = 'polarft_calc%collect_block: refused: no such slot'
            return
        endif
        ieo = self%slot_ieo(slot)
        if( ieo == 0 .or. .not. self%existence )then
            self%msg = 'polarft_calc%collect_block: refused: the slot holds no block'
            return
        endif
        self%slot_ieo(slot) = 0
        if( self%l_mlx ) call collect_block_mlx(self, slot, ieo, dists, irots)
    end subroutine collect_block

    module subroutine block_rows( self, rows )
        class(polarft_calc),       intent(inout) :: self
        real(real32), allocatable, intent(out)   :: rows(:,:,:)
        integer :: ithr
        self%msg = ''
        if( self%l_mlx )then
            if( allocated(self%rows) ) call move_alloc(self%rows, rows)
            return
        endif
        ithr = 1
        !$ ithr = omp_get_thread_num() + 1
        if( .not. allocated(self%bwork) ) return
        if( ithr > size(self%bwork) ) return
        associate( bw => self%bwork(ithr) )
            if( allocated(bw%rows) .and. all(bw%last > 0) ) rows = bw%rows(:, 1:bw%last(1), 1:bw%last(2))
        end associate
    end subroutine block_rows

    module subroutine set_block_minima( self, mins )
        class(polarft_calc), intent(inout) :: self
        logical,             intent(in)    :: mins
        integer :: ithr
        self%msg = ''
        if( mins .and. self%l_mlx )then
            self%msg = 'polarft_calc%set_block_minima: refused: the rows'' minima are kept on the host backend'
            return
        endif
        self%l_mins = mins
        if( .not. allocated(self%bwork) ) return
        do ithr = 1, size(self%bwork)
            if( allocated(self%bwork(ithr)%mins) ) deallocate(self%bwork(ithr)%mins)
            if( mins ) allocate(self%bwork(ithr)%mins(self%nrefs, PFTC_BLOCK_NB))
        end do
    end subroutine set_block_minima

    module subroutine copy_block_minima( self, mins )
        class(polarft_calc), intent(inout) :: self
        real(real32),        intent(inout) :: mins(:,:)
        integer :: ithr
        ithr = 1
        !$ ithr = omp_get_thread_num() + 1
        if( .not. allocated(self%bwork) ) return
        if( ithr > size(self%bwork) ) return
        associate( bw => self%bwork(ithr) )
            if( .not. allocated(bw%mins) ) return
            if( size(mins, 1) > bw%last(1) .or. size(mins, 2) > bw%last(2) ) return
            mins = bw%mins(1:size(mins, 1), 1:size(mins, 2))
        end associate
    end subroutine copy_block_minima

    module subroutine copy_block_rows( self, rows )
        class(polarft_calc), intent(inout) :: self
        real(real32),        intent(inout) :: rows(:,:,:)
        integer :: ithr
        ithr = 1
        !$ ithr = omp_get_thread_num() + 1
        if( .not. allocated(self%bwork) ) return
        if( ithr > size(self%bwork) ) return
        associate( bw => self%bwork(ithr) )
            if( .not. allocated(bw%rows) ) return
            if( size(rows, 1) /= size(bw%rows, 1) .or. size(rows, 2) > bw%last(1) .or. size(rows, 3) > bw%last(2) ) return
            rows = bw%rows(:, 1:size(rows, 2), 1:size(rows, 3))
        end associate
    end subroutine copy_block_rows

    pure module function stage_seconds( self ) result(t)
        class(polarft_calc), intent(in) :: self
        real(real64) :: t(5)
        t = 0._real64
        if( self%l_mlx ) t = stage_seconds_mlx(self)
    end function stage_seconds

end submodule mlxf_toy_polarft_block
