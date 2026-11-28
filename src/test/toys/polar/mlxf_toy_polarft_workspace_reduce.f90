!@descr: the polar workspace's classic reductions: the best pair, the best k and the hill climb of a block's table, as MLX graphs, and their collection
! A block's table (rpad, bpad) of in-plane bests is reduced per particle across the references on the device, by
! operations whose tie rule is promised: the best pair is maxloc over the references (the first maximum, the lowest
! reference among equals); the best k are k rounds of it, each chosen entry then set below every score by its
! position (never by its value); the hill climb keeps the ranks of the references whose score is strictly above
! the particle's previous score max(0, its previous reference's entry), takes the least rank with minloc and
! minval, and the best pair with every reference evaluated where none is. An entry at POLAR_SCORE_INVALID is never
! picked: its pick is reference 0. What crosses to the host is a few entries per particle.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_reduce
use, intrinsic :: iso_fortran_env, only: int32, real64
use mlxf,           only: mlx_from, mlx_to, mlx_eval, mlx_concatenate, mlx_arange, reshape, merge, maxloc, minloc, &
                          minval, max, mlx_take_along_dim, mlx_full, MLX_DTYPES
use mlxf_test_defs, only: POLAR_SCORE_INVALID, STRATEGY3D_REDUCE
implicit none

! a rank above every reference's
integer(int32), parameter :: RANK_NONE = huge(1_int32)

contains

    module subroutine reduce_graph( blk, tab, pk, status )
        type(polarft_block_spec), intent(in)  :: blk
        type(classic_table),      intent(in)  :: tab
        type(classic_peaks),      intent(out) :: pk
        integer,                  intent(out) :: status
        type(mlx_array), allocatable :: rcol(:), icol(:), ccol(:)
        type(mlx_array)              :: s, ramp, inv, pick, sc, ir, ok, izero
        integer, allocatable         :: shp(:)
        integer                      :: k, rpad, bpad, npk
        status = 1
        shp  = tab%scores%shape()
        rpad = shp(1)
        bpad = shp(2)
        inv   = mlx_from(POLAR_SCORE_INVALID)
        izero = mlx_from(0_int32)
        if( blk%reduce == STRATEGY3D_REDUCE%shc )then
            call hill_climb(blk, tab, rpad, bpad, pk)
            status = 0
            return
        endif
        npk = classic_rows(blk)
        allocate(rcol(npk), icol(npk), ccol(npk))
        ! the references' positions, to set a chosen entry by its place
        ramp = reshape(mlx_arange(1._real64, real(rpad + 1, real64), dtype=MLX_DTYPES%int32), [rpad, 1])
        s    = tab%scores
        do k = 1, npk
            call best_pair(s, tab%irots, pick, sc, ir)
            ok      = sc > 0.5_real32 * POLAR_SCORE_INVALID
            rcol(k) = merge(pick, izero, ok)
            icol(k) = merge(ir, izero, ok)
            ccol(k) = sc
            if( k < npk ) s = merge(inv, s, ramp == pick)
        end do
        pk%refs   = mlx_concatenate(rcol, 1)
        pk%inpls  = mlx_concatenate(icol, 1)
        pk%corrs  = mlx_concatenate(ccol, 1)
        pk%nevals = mlx_full([1, bpad], tab%nrefs, dtype=MLX_DTYPES%int32)
        status = 0
    end subroutine reduce_graph

    ! the first maximum of every column of s (1, bpad), its score and the rotation of irots there
    subroutine best_pair( s, irots, pick, sc, ir )
        type(mlx_array), intent(in)  :: s, irots
        type(mlx_array), intent(out) :: pick, sc, ir
        integer, allocatable :: shp(:)
        shp  = s%shape()
        pick = reshape(maxloc(s, 1), [1, shp(2)])
        sc   = mlx_take_along_dim(s, pick, 1)
        ir   = mlx_take_along_dim(irots, pick, 1)
    end subroutine best_pair

    ! the hill climb of every column: the least rank among the references strictly above the previous score, its
    ! rank the references evaluated; the best pair and every reference where none is
    subroutine hill_climb( blk, tab, rpad, bpad, pk )
        type(polarft_block_spec), intent(in)  :: blk
        type(classic_table),      intent(in)  :: tab
        integer,                  intent(in)  :: rpad, bpad
        type(classic_peaks),      intent(out) :: pk
        integer(int32), allocatable :: rk(:,:), pv(:)
        type(mlx_array)             :: ranks, prev, prevc, rkm, least, rpick, anyi, gpick, gsc, gir, pick, sc, ir, ok
        type(mlx_array)             :: izero
        integer                     :: nr, nb
        nr = size(blk%ranks, 1)
        nb = size(blk%ranks, 2)
        ! the ranks padded with a rank above every one, the padded particles' previous reference the first
        allocate(rk(rpad, bpad), pv(bpad))
        rk          = RANK_NONE
        rk(1:nr, 1:nb) = int(blk%ranks, int32)
        pv          = 1_int32
        pv(1:nb)    = int(blk%prev_refs, int32)
        ranks = mlx_from(rk)
        prev  = mlx_from(reshape(pv, [1, bpad]))
        izero = mlx_from(0_int32)
        prevc = max(mlx_take_along_dim(tab%scores, prev, 1), mlx_from(0._real32))
        rkm   = merge(ranks, mlx_from(RANK_NONE), tab%scores > prevc)
        least = reshape(minval(rkm, 1), [1, bpad])
        rpick = reshape(minloc(rkm, 1), [1, bpad])
        anyi  = least < RANK_NONE
        call best_pair(tab%scores, tab%irots, gpick, gsc, gir)
        pick  = merge(rpick, gpick, anyi)
        sc    = mlx_take_along_dim(tab%scores, pick, 1)
        ir    = mlx_take_along_dim(tab%irots, pick, 1)
        ok    = sc > 0.5_real32 * POLAR_SCORE_INVALID
        pk%refs   = merge(pick, izero, ok)
        pk%inpls  = merge(ir, izero, ok)
        pk%corrs  = sc
        pk%nevals = merge(least, mlx_full([1, bpad], tab%nrefs, dtype=MLX_DTYPES%int32), anyi)
    end subroutine hill_climb

    module subroutine polarft_workspace_collect_peaks( self, slot, peaks, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: slot
        type(polar_block_peaks),  intent(inout) :: peaks
        integer,                  intent(out)   :: status
        status = 1
        if( slot < 1 .or. slot > POLARFT_NSLOTS )then
            self%msg = 'polarft_workspace%collect_peaks: no such slot'
            return
        endif
        if( .not. self%slots(slot)%busy .or. self%slots(slot)%reduce == 0 )then
            self%msg = 'polarft_workspace%collect_peaks: the slot holds no classic block'
            return
        endif
        associate( s => self%slots(slot) )
            call copy_peaks(s%tab, s%pk, s%l_rows, peaks, status)
            if( status /= 0 ) self%msg = 'polarft_workspace%collect_peaks: the block could not be evaluated'
            call s%tab%scores%kill()
            call s%tab%irots%kill()
            call s%pk%refs%kill()
            call s%pk%inpls%kill()
            call s%pk%corrs%kill()
            call s%pk%nevals%kill()
            s%reduce = 0
            s%busy   = .false.
        end associate
    end subroutine polarft_workspace_collect_peaks

    ! a reduction and, with rows, its table copied to the host, sliced to the block's references and particles
    subroutine copy_peaks( tab, pk, l_rows, peaks, status )
        type(classic_table),     intent(in)    :: tab
        type(classic_peaks),     intent(in)    :: pk
        logical,                 intent(in)    :: l_rows
        type(polar_block_peaks), intent(inout) :: peaks
        integer,                 intent(out)   :: status
        integer,      allocatable :: ri(:,:), ii(:,:), ne(:,:), ti(:,:), shp(:)
        real(real32), allocatable :: cc(:,:), ts(:,:)
        integer                   :: nr, nb, rpad, bpad, npk
        shp  = pk%refs%shape()
        npk  = shp(1)
        shp  = tab%scores%shape()
        rpad = shp(1)
        bpad = shp(2)
        nr   = tab%nrefs
        nb   = tab%nptcls
        allocate(ri(npk, bpad), ii(npk, bpad), cc(npk, bpad), ne(1, bpad))
        call mlx_to(ri, pk%refs, status=status)
        if( status == 0 ) call mlx_to(ii, pk%inpls, status=status)
        if( status == 0 ) call mlx_to(cc, pk%corrs, status=status)
        if( status == 0 ) call mlx_to(ne, pk%nevals, status=status)
        if( status /= 0 ) return
        peaks%refs   = ri(:, 1:nb)
        peaks%inpls  = ii(:, 1:nb)
        peaks%corrs  = cc(:, 1:nb)
        peaks%nevals = ne(1, 1:nb)
        if( allocated(peaks%table_scores) ) deallocate(peaks%table_scores)
        if( allocated(peaks%table_irots) ) deallocate(peaks%table_irots)
        if( .not. l_rows ) return
        allocate(ts(rpad, bpad), ti(rpad, bpad))
        call mlx_to(ts, tab%scores, status=status)
        if( status == 0 ) call mlx_to(ti, tab%irots, status=status)
        if( status /= 0 ) return
        peaks%table_scores = ts(1:nr, 1:nb)
        peaks%table_irots  = ti(1:nr, 1:nb)
    end subroutine copy_peaks

    module subroutine polarft_workspace_reduce_table( self, blk, scores, irots, peaks )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_block_spec), intent(in)    :: blk
        real(real32),             intent(in)    :: scores(:,:)
        integer,                  intent(in)    :: irots(:,:)
        type(polar_block_peaks),  intent(inout) :: peaks
        type(classic_table)           :: tab
        type(classic_peaks)           :: pk
        character(len=:), allocatable :: msg
        integer                       :: st
        self%msg = ''
        if( any(shape(irots) /= shape(scores)) .or. size(scores) < 1 )then
            self%msg = 'polarft_workspace%reduce_table: refused: the scores and rotations are not one table'
            return
        endif
        msg = classic_refusal(blk, size(scores, 1), size(scores, 2))
        if( len(msg) > 0 )then
            self%msg = msg
            return
        endif
        tab%scores = mlx_from(scores)
        tab%irots  = mlx_from(int(irots, int32))
        tab%nrefs  = size(scores, 1)
        tab%nptcls = size(scores, 2)
        call reduce_graph(blk, tab, pk, st)
        if( st == 0 ) call copy_peaks(tab, pk, .false., peaks, st)
        if( st /= 0 ) self%msg = 'polarft_workspace%reduce_table: the reduction could not be evaluated'
    end subroutine polarft_workspace_reduce_table

    pure module function classic_refusal( blk, nr, nb ) result(msg)
        type(polarft_block_spec), intent(in) :: blk
        integer,                  intent(in) :: nr, nb
        character(len=:), allocatable :: msg
        msg = ''
        if( blk%reduce < 1 .or. blk%reduce > 3 )then
            msg = 'polarft_workspace: refused: no such reduction'
        else if( blk%npeaks < 1 )then
            msg = 'polarft_workspace: refused: a reduction takes one peak at least'
        else if( blk%reduce == STRATEGY3D_REDUCE%shc )then
            if( .not. allocated(blk%ranks) .or. .not. allocated(blk%prev_refs) )then
                msg = 'polarft_workspace: refused: the hill climb needs the ranks and the previous references'
            else if( any(shape(blk%ranks) /= [nr, nb]) .or. size(blk%prev_refs) /= nb )then
                msg = 'polarft_workspace: refused: the ranks are not (references, particles) of the block'
            else if( any(blk%prev_refs < 1 .or. blk%prev_refs > nr) )then
                msg = 'polarft_workspace: refused: a previous reference is outside the references'
            endif
        endif
    end function classic_refusal

    ! the rows of a reduction: npeaks for the best k, one for the best pair and the hill climb
    pure module integer function classic_rows( blk )
        type(polarft_block_spec), intent(in) :: blk
        classic_rows = 1
        if( blk%reduce == STRATEGY3D_REDUCE%peaks ) classic_rows = max(1, blk%npeaks)
    end function classic_rows

end submodule mlxf_toy_polarft_workspace_reduce
