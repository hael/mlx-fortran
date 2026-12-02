!@descr: the polar workspace's shift-map reductions: a tile's mode, widths and evidence from its maps, and their compiled callbacks
! A map's construction ends in its maps L (nalpha, nrots, nrho, pairs) of SIMPLE's cells and their parts; the
! reductions are SIMPLE's shiftmap_draw in its order: the log mass with the shared energy removed before rounding,
! the mode by a two-pass maximum and its loss, the widths at the physical temperature about the physical mode under
! the pairs' cutoffs (one synchronization per tile supplies every cutoff decision), the optional evidence, sums
! compensated, and the copies to the host.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_mapreduce
use, intrinsic :: iso_fortran_env, only: int32, int64
use mlxf,           only: mlx_from, mlx_to, mlx_eval, reshape, mlx_take_along_dim, mlx_take, merge, minval, minloc, &
                          maxval, maxloc, sqrt, exp, log, max, mlx_slice, mlx_concatenate, mlx_zeros_like
use mlxf_test_defs, only: POLAR_MAP_LOG_CUT
implicit none

contains

    module subroutine reduce_map_tile( self, mblk, sh, tl, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        type(map_shared),         intent(in)    :: sh
        type(map_tile),           intent(inout) :: tl
        integer,                  intent(out)   :: status
        type(mlx_array)              :: lp, tt, ta, tp, idx, loss, sdev, logz, lse, active_idx
        type(mlx_array)              :: wg, wr, wp
        type(mlx_array), allocatable :: outs(:)
        real(real32),    allocatable :: t(:), tph(:), widths(:), cuts(:)
        integer,         allocatable :: active(:)
        real(real64)                 :: t0
        integer                      :: im, np, ncand, nrots, nalpha, nrho, b, nactive
        status = 0
        im     = mblk%imap
        np     = size(tl%pref)
        ncand  = size(tl%cands, 1)
        nrots  = self%maps(im)%nrots
        nalpha = self%maps(im)%nalpha
        nrho   = self%maps(im)%nrho
        lp = tl%lp
        allocate(t(np), tph(np))
        tph = 0._real32
        do b = 1, np
            t(b) = mblk%temps(mod(b - 1, ncand) + 1, tl%pptcl(b))
            if( mblk%widths ) tph(b) = mblk%temps_phys(mod(b - 1, ncand) + 1, tl%pptcl(b))
        end do
        t0   = map_clock()
        tt   = mlx_from(reshape(t, [1, 1, 1, np]))
        call self%maps(im)%map_select%apply([tl%gout, tl%rp, tl%pp, tt, sh%cellprior, lp], outs, status)
        if( status /= 0 )then
            self%msg = 'polarft_workspace%score_maps: a tile''s selection could not be built'
            return
        endif
        idx  = outs(1)
        loss = outs(2)
        if( mblk%profile ) call map_stage_done(self, 2, t0, [idx, loss])
        t0   = map_clock()
        allocate(tl%idx(np), tl%loss(np), tl%sdev(np), tl%logz(np))
        active = [(b, b = 1, np)]
        if( allocated(mblk%width_cutoff) )then
            ! One synchronization per tile supplies every cutoff decision; no moment graph for rejected pairs.
            call mlx_to(tl%idx, idx, status=status)
            if( status == 0 ) call mlx_to(tl%loss, loss, status=status)
            if( status /= 0 ) return
            cuts = reshape(mblk%width_cutoff(:, tl%ptcls), [np])
            active = pack(active, tl%loss <= cuts)
        endif
        if( .not. mblk%widths ) active = pack(active, .false.)
        nactive = size(active)
        if( nactive > 0 )then
            wg = tl%gout
            wr = tl%rp
            wp = tl%pp
            if( nactive < np )then
                active_idx = mlx_from(int(active, int32))
                wg = mlx_take(tl%gout, active_idx, 4)
                wr = mlx_take(tl%rp, active_idx, 4)
                wp = mlx_take(tl%pp, active_idx, 4)
            endif
            ta = mlx_from(reshape(t(active), [1, 1, 1, nactive]))
            tp = mlx_from(reshape(tph(active), [1, 1, 1, nactive]))
            call self%maps(im)%map_reduce%apply([wg, wr, wp, ta, tp, sh%cellprior, self%maps(im)%cellx, &
                &self%maps(im)%celly, sh%cosr, sh%sinr], outs, status)
            if( status /= 0 )then
                self%msg = 'polarft_workspace%score_maps: a tile''s width reduction could not be built'
                return
            endif
            sdev = outs(1)
            if( mblk%profile ) call mlx_eval([sdev])
        endif
        ! Separate compiled graphs ensure unrequested evidence is never evaluated with the width.
        if( mblk%evidence )then
            lse = mlx_from(real(sh%lse_prior, real32))
            call self%maps(im)%map_evidence%apply([tl%gout, tl%rp, tl%pp, tt, sh%cellprior, lse], outs, status)
            if( status /= 0 )then
                self%msg = 'polarft_workspace%score_maps: a tile''s evidence reduction could not be built'
                return
            endif
            logz = outs(1)
            if( mblk%profile ) call mlx_eval([logz])
        endif
        if( mblk%profile ) self%mstage_s(3) = self%mstage_s(3) + map_clock() - t0
        t0 = map_clock()
        if( .not. allocated(mblk%width_cutoff) )then
            call mlx_to(tl%idx, idx, status=status)
            if( status == 0 ) call mlx_to(tl%loss, loss, status=status)
        endif
        tl%sdev = -1._real32
        if( status == 0 .and. nactive > 0 )then
            allocate(widths(nactive))
            call mlx_to(widths, sdev, status=status)
            tl%sdev(active) = widths
        endif
        if( status == 0 .and. mblk%evidence ) call mlx_to(tl%logz, logz, status=status)
        if( status == 0 .and. mblk%maps )then
            allocate(tl%maps(nalpha, nrots, nrho, np))
            call mlx_to(tl%maps, lp, status=status)
        endif
        if( status /= 0 ) self%msg = 'polarft_workspace%score_maps: a tile could not be evaluated'
        ! profiled, every result is evaluated before the copies: their seconds are the transfer's
        if( mblk%profile ) self%mstage_s(4) = self%mstage_s(4) + (map_clock() - t0)
    end subroutine reduce_map_tile

    ! the compiled selection: inputs (the cross terms gout (nalpha, nrots, nrho, np), the reference's power
    ! (1, nrots, 1, np), the particle's (1, 1, 1, np), the tempered inverse temperatures (1, 1, 1, np), the cells'
    ! prior with the log area (1, 1, nrho, 1), the maps L); outputs (the flat index of the mode, the first largest log
    ! mass in Fortran order by the two-pass maximum, and its loss), each (np)
    module subroutine map_select_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
        type(mlx_array) :: lw, common, idx, m
        integer         :: shp(4), ncell, np
        status = 1
        if( size(inputs) /= 6 ) return
        shp   = inputs(1)%shape()
        ncell = shp(1) * shp(2) * shp(3)
        np    = shp(4)
        call log_mass(inputs(1:3), inputs(4), inputs(5), lw, common)
        call two_pass_max(lw, idx, m)
        allocate(outputs(2))
        outputs(1) = idx
        outputs(2) = reshape(mlx_take_along_dim(reshape(inputs(6), [ncell, np]), reshape(idx, [1, np]), 1), [np])
        status = 0
    end subroutine map_select_callback

    ! Width inputs: the parts of the maps (as the selection's), tempered and physical inverse temperatures, prior,
    ! the cells' shifts x and y and the rotations' cosines and sines. The physical map's mode is the origin: each
    ! row's shifts about the mode's place in the row's frame, the row's moments turned into the particle's frame;
    ! negligible mass is cut before summing
    module subroutine map_reduce_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
        type(mlx_array) :: lph, common, idx, mp, a, w, zero, c, sn, xr, yr, ox, oy, lox, loy, dx, dy
        type(mlx_array) :: w0, rmx, rmy, mx, my, w2, var
        integer         :: shp(4), na, nr, nh, np, ncell
        status = 1
        if( size(inputs) /= 10 ) return
        shp   = inputs(1)%shape()
        na    = shp(1)
        nr    = shp(2)
        nh    = shp(3)
        np    = shp(4)
        ncell = na * nr * nh
        call log_mass(inputs(1:3), inputs(5), inputs(6), lph, common)
        call two_pass_max(lph, idx, mp)
        ! the mode's place in the particle's frame, then in each row's frame
        c   = reshape(inputs(9), [1, nr, 1, 1])
        sn  = reshape(inputs(10), [1, nr, 1, 1])
        xr  = inputs(7) * c - inputs(8) * sn
        yr  = inputs(7) * sn + inputs(8) * c
        ox  = reshape(mlx_take(reshape(xr, [ncell]), idx, 1), [1, 1, 1, np])
        oy  = reshape(mlx_take(reshape(yr, [ncell]), idx, 1), [1, 1, 1, np])
        lox = ox * c + oy * sn
        loy = oy * c - ox * sn
        dx  = inputs(7) - lox
        dy  = inputs(8) - loy
        a    = lph - reshape(mp, [1, 1, 1, np])
        zero = mlx_from(0._real32)
        w    = merge(exp(a), zero, a > real(POLAR_MAP_LOG_CUT, real32))
        ! each row's sums over its directions, then the rows' sums
        w0  = row_sums(w, na, nr * nh * np)
        rmx = reshape(row_sums(w * dx, na, nr * nh * np), [nr, nh, np])
        rmy = reshape(row_sums(w * dy, na, nr * nh * np), [nr, nh, np])
        c   = reshape(inputs(9), [nr, 1, 1])
        sn  = reshape(inputs(10), [nr, 1, 1])
        mx  = compensated_sum(reshape(rmx * c - rmy * sn, [nr * nh, np]))
        my  = compensated_sum(reshape(rmx * sn + rmy * c, [nr * nh, np]))
        w2  = compensated_sum(reshape(row_sums(w * (dx * dx + dy * dy), na, nr * nh * np), [nr * nh, np]))
        w0  = compensated_sum(reshape(w0, [nr * nh, np]))
        mx  = mx / w0
        my  = my / w0
        var = w2 / w0 - (mx * mx + my * my)
        allocate(outputs(1))
        outputs(1) = sqrt(max(var, 0._real32))
        status = 0
    end subroutine map_reduce_callback

    ! Evidence uses the tempered temperature and the prior normalizer, independently of the width graph: the
    ! removed energy restored, the largest log mass, and the log of the compensated mass relative to it
    module subroutine map_evidence_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
        type(mlx_array) :: lw, common, idx, m, a, w, zero, s
        integer         :: shp(4), na, nr, nh, np
        status = 1
        if( size(inputs) /= 6 ) return
        shp = inputs(1)%shape()
        na  = shp(1)
        nr  = shp(2)
        nh  = shp(3)
        np  = shp(4)
        call log_mass(inputs(1:3), inputs(4), inputs(5), lw, common)
        call two_pass_max(lw, idx, m)
        a    = lw - reshape(m, [1, 1, 1, np])
        zero = mlx_from(0._real32)
        w    = merge(exp(a), zero, a > real(POLAR_MAP_LOG_CUT, real32))
        s    = compensated_sum(reshape(row_sums(w, na, nr * nh * np), [nr * nh, np]))
        allocate(outputs(1))
        outputs(1) = reshape(-(inputs(4) * common), [np]) + m + log(s) - inputs(6)
        status = 0
    end subroutine map_evidence_callback

    ! SIMPLE's log mass of the cells at inverse temperature t, cell prior cp: from the parts [gout, rp, pp], each
    ! rotation's largest cross term and, of the rows' losses, the smallest are removed before rounding, so that the
    ! cells hold small non-negative differences; common is the smallest row loss, the removed constant
    subroutine log_mass( parts, t, cp, lw, common )
        type(mlx_array), intent(in)  :: parts(:)
        type(mlx_array), intent(in)  :: t, cp
        type(mlx_array), intent(out) :: lw, common
        type(mlx_array) :: cb, q, ic, rpc, cbc, rowd
        real(real32)    :: c
        integer         :: shp(4), nr, np
        shp = parts(1)%shape()
        nr  = shp(2)
        np  = shp(4)
        c   = 2._real32 / real(nr, real32)
        ! each rotation's largest cross term, and its row loss less one, (1, nrots, 1, np)
        cb  = maxval(parts(1), dims=[1, 3], keepdims=.true.)
        q   = (parts(2) - cb * c) / parts(3)
        ! the rows' losses less the smallest, as differences of the parts
        ic     = reshape(minloc(reshape(q, [nr, np]), 1), [1, np])
        rpc    = reshape(mlx_take_along_dim(reshape(parts(2), [nr, np]), ic, 1), [1, 1, 1, np])
        cbc    = reshape(mlx_take_along_dim(reshape(cb, [nr, np]), ic, 1), [1, 1, 1, np])
        rowd   = ((parts(2) - rpc) - (cb - cbc) * c) / parts(3)
        rowd   = rowd - reshape(minval(reshape(rowd, [nr, np]), 1), [1, 1, 1, np])
        common = reshape(mlx_take_along_dim(reshape(q, [nr, np]), ic, 1), [1, 1, 1, np]) + 1._real32
        lw     = (cp - t * rowd) + ((t * c) / parts(3)) * (parts(1) - cb)
    end subroutine log_mass

    ! SIMPLE's two-pass maximum of a map (nalpha, nrots, nrho, np): each magnitude's largest log mass, the first
    ! magnitude holding the largest, and its first cell in Fortran order; idx the flat 1-based cell, m the maximum
    subroutine two_pass_max( lw, idx, m )
        type(mlx_array), intent(in)  :: lw
        type(mlx_array), intent(out) :: idx, m
        type(mlx_array) :: cells, ringmax, irm, ring
        integer         :: shp(4), nc, nh, np
        shp     = lw%shape()
        nc      = shp(1) * shp(2)
        nh      = shp(3)
        np      = shp(4)
        cells   = reshape(lw, [nc, nh, np])
        ringmax = maxval(cells, 1)
        irm     = maxloc(ringmax, 1)
        m       = maxval(ringmax, 1)
        ring    = reshape(mlx_take_along_dim(cells, reshape(irm, [1, 1, np]), 2), [nc, np])
        idx     = maxloc(ring, 1) + (irm - 1) * nc
    end subroutine two_pass_max

    ! the sums of the rows of x along its first dimension of n, compensated: (n, m) to (m)
    function row_sums( x, n, m ) result(r)
        type(mlx_array), intent(in) :: x
        integer,         intent(in) :: n, m
        type(mlx_array) :: r
        r = compensated_sum(reshape(x, [n, m]))
    end function row_sums

    ! a compensated sum along the first dimension of x (n, m), to (m): a pairwise tree of error-free sums, the
    ! errors carried beside the sums and added once at the end
    function compensated_sum( x ) result(r)
        type(mlx_array), intent(in) :: x
        type(mlx_array) :: r
        type(mlx_array) :: hi, lo, a, b, la, lb, s, bb, e, l, parts(2)
        integer         :: shp(2), n, m, h
        shp = x%shape()
        n   = shp(1)
        m   = shp(2)
        hi  = x
        lo  = mlx_zeros_like(x)
        do while( n > 1 )
            h  = n / 2
            a  = mlx_slice(hi, [1, 1], [h, m])
            b  = mlx_slice(hi, [h + 1, 1], [2 * h, m])
            la = mlx_slice(lo, [1, 1], [h, m])
            lb = mlx_slice(lo, [h + 1, 1], [2 * h, m])
            s  = a + b
            bb = s - a
            e  = (a - (s - bb)) + (b - bb)
            l  = (la + lb) + e
            if( mod(n, 2) == 1 )then
                parts(1) = s
                parts(2) = mlx_slice(hi, [n, 1], [n, m])
                hi       = mlx_concatenate(parts, 1)
                parts(1) = l
                parts(2) = mlx_slice(lo, [n, 1], [n, m])
                lo       = mlx_concatenate(parts, 1)
            else
                hi = s
                lo = l
            endif
            n = h + mod(n, 2)
        end do
        r = reshape(hi + lo, [m])
    end function compensated_sum

    module function map_clock() result(t)
        real(real64)   :: t
        integer(int64) :: count, rate
        call system_clock(count, rate)
        t = real(count, real64) / real(rate, real64)
    end function map_clock

    module subroutine map_stage_done( self, i, t0, arrays )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: i
        real(real64),             intent(in)    :: t0
        type(mlx_array),          intent(in)    :: arrays(:)
        call mlx_eval(arrays)
        self%mstage_s(i) = self%mstage_s(i) + (map_clock() - t0)
    end subroutine map_stage_done

end submodule mlxf_toy_polarft_workspace_mapreduce
