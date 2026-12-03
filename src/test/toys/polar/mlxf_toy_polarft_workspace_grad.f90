!@descr: the polar workspace's continuous evaluations (test only, device): the resident rings and terms, and the shift, joint and view evaluations of a round's entries in graph form
! Each evaluation returns what the host finishes in double precision: the series' coefficients of the objective and of
! its gradient (pftsz+1 bins), as SIMPLE's evaluators sum them over shells from the transforms of the shifted ring, its
! two shift columns and (the view) the section's power and tilt derivatives, and the sums of the matrix. The transforms
! are the library's batched complex fft along the ring, the real columns as complex ones with a zero imaginary part (the
! real transform pairs columns, so a column's bits would depend on its neighbour). A tile has one shape whatever the
! round, the last entry repeated as padding, so that an entry's bits do not depend on the round it is in.
submodule (mlxf_toy_polarft_workspace) mlxf_toy_polarft_workspace_grad
use, intrinsic :: iso_fortran_env, only: int32
use mlxf,           only: mlx_from, mlx_to, mlx_eval, mlx_fft, mlx_take, mlx_take_along_dim, mlx_slice, &
                          mlx_concatenate, mlx_stack, mlx_permute, mlx_broadcast_to, mlx_astype, reshape, conjg, real, &
                          aimag, cmplx, sum, cos, sin, floor, min, MLX_DTYPES
use mlxf_test_defs, only: POLAR_CONT_SOLVES, POLAR_CONT_TILE_GRAPH, POLAR_CONT_TILE_FUSED
implicit none

! the per-entry arrays of a tile: the particles, reference slots and halves (int32, tile), the shifts and the rotation
! index less one (1, 1, tile)
type :: round_arrays
    type(mlx_array) :: ip
    type(mlx_array) :: irs
    type(mlx_array) :: ih
    type(mlx_array) :: sx
    type(mlx_array) :: sy
    type(mlx_array) :: tau
end type round_arrays

real(real64), parameter :: DTWOPI = 2._real64 * acos(-1._real64)

contains

    module subroutine set_cont_data( self, res, status )
        class(polarft_workspace),  intent(inout) :: self
        type(polar_cont_resident), intent(in)    :: res
        integer,                   intent(out)   :: status
        type(mlx_array)              :: a, b
        real(real32),    allocatable :: ax(:,:), ay(:,:)
        complex(real32), allocatable :: fq(:,:,:)
        real(real64)                 :: w2pi, freq
        integer                      :: np, nk, nr, nrefs, m
        status   = 1
        self%msg = ''
        np       = res%pftsz
        nk       = res%nk
        nr       = 2 * np
        nrefs    = size(res%refs, 3)
        a        = mlx_from(res%refs)
        self%cont%refs = reshape(a, [np, nk, 2 * nrefs])
        self%cont%ptcl = mlx_from(res%ptcl)
        self%cont%ctf  = mlx_from(res%ctf)
        self%cont%ctf2 = self%cont%ctf * self%cont%ctf
        self%cont%pc   = mlx_from(res%ft_pc)
        self%cont%c2   = mlx_from(res%ft_c2)
        a = mlx_from(res%wterms)
        b = mlx_slice(a, 1, 1, nk)
        self%cont%pw = mlx_permute(b, [2, 1, 3])
        a = mlx_from(res%ref_terms)
        b = mlx_slice(a, 1, 1, nk)
        a = mlx_permute(b, [2, 1, 3, 4])
        self%cont%rt = reshape(a, [np + 1, nk, 2 * nrefs])
        allocate(ax(np, nk), ay(np, nk))
        ax = real(res%argtransf(1:np, :), real32)
        ay = real(res%argtransf(np+1:nr, :), real32)
        self%cont%ax = mlx_from(ax)
        self%cont%ay = mlx_from(ay)
        self%cont%wk = mlx_from(res%wk)
        w2pi = DTWOPI / real(nr, real64)
        allocate(fq(nr, 1, 1))
        do m = 1, nr
            if( m - 1 <= nr / 2 )then
                freq = real(m - 1, real64)
            else
                freq = real(m - 1 - nr, real64)
            endif
            fq(m, 1, 1) = cmplx(0._real32, real(freq * w2pi, real32), real32)
        end do
        self%cont%freq = mlx_from(fq)
        self%cont%np    = np
        self%cont%nk    = nk
        self%cont%nr    = nr
        self%cont%nrefs = nrefs
        self%cont%rx    = real(w2pi * real(res%ldim(2), real64) / real(res%ldim(1), real64), real32)
        self%cont%ry    = real(w2pi * real(res%ldim(1), real64) / real(res%ldim(2), real64), real32)
        call mlx_eval([self%cont%refs, self%cont%ptcl, self%cont%ctf, self%cont%ctf2, self%cont%pc, self%cont%c2, &
            &self%cont%pw, self%cont%rt, self%cont%ax, self%cont%ay, self%cont%wk, self%cont%freq], status=status)
        if( status /= 0 )then
            self%msg = 'polarft_calc: the continuous evaluations'' resident data could not be evaluated'
            return
        endif
        self%cont%ready = .true.
    end subroutine set_cont_data

    module subroutine set_cont_cut( self, q, status )
        class(polarft_workspace), intent(inout) :: self
        real(real32),             intent(in)    :: q(:,:,:)
        integer,                  intent(out)   :: status
        real(real32), allocatable :: x(:), y(:)
        status = 1
        allocate(x(size(q, 2) * size(q, 3)), y(size(q, 2) * size(q, 3)))
        x = reshape(q(1, :, :), [size(q, 2) * size(q, 3)])
        y = reshape(q(2, :, :), [size(q, 2) * size(q, 3)])
        self%cont%qx = mlx_from(x)
        self%cont%qy = mlx_from(y)
        call mlx_eval([self%cont%qx, self%cont%qy], status=status)
        self%cont%l_cut = status == 0
    end subroutine set_cont_cut

    module subroutine cont_locations( self, rnd, t0, loc )
        class(polarft_workspace), intent(in)  :: self
        type(polar_cont_round),   intent(in)  :: rnd
        integer,                  intent(in)  :: t0
        type(mlx_array),          intent(out) :: loc
        type(mlx_array) :: rows, f1, f2, qx, qy
        integer         :: ns, tn
        tn   = POLAR_CONT_TILE_GRAPH(POLAR_CONT_SOLVES%view)
        ns   = self%cont%np * self%cont%nk
        rows = mlx_from(rnd%rows(:, tile_index(rnd, t0, tn)))
        f1   = reshape(mlx_slice(rows, 1, 1, 3), [3, 1, tn])
        f2   = reshape(mlx_slice(rows, 1, 4, 6), [3, 1, tn])
        qx   = reshape(self%cont%qx, [1, ns, 1])
        qy   = reshape(self%cont%qy, [1, ns, 1])
        loc  = qx * f1 + qy * f2
    end subroutine cont_locations

    module subroutine cont_cut_inputs( self, rnd, t0, inp )
        class(polarft_workspace), intent(in)  :: self
        type(polar_cont_round),   intent(in)  :: rnd
        integer,                  intent(in)  :: t0
        type(mlx_array),          intent(out) :: inp(3)
        inp(1) = mlx_from(rnd%rows(:, tile_index(rnd, t0, POLAR_CONT_TILE_FUSED(POLAR_CONT_SOLVES%view))))
        inp(2) = self%cont%qx
        inp(3) = self%cont%qy
    end subroutine cont_cut_inputs

    module subroutine eval_shift( self, rnd, t0, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        integer,                  intent(out)   :: status
        type(mlx_array)           :: ip, irs, ih, sx, sy, rp, sg, rr, axr, ayr, ptcl, ctf, wk, arg, cr, crr, cri, dr, di, cgr, cgi
        type(mlx_array)           :: fk, gx, gy, amp2, sums(6), r
        real(real32), allocatable :: tmp(:,:)
        type(round_arrays)        :: ra
        integer                   :: np, nk, ns, tn, nn
        np = self%cont%np
        nk = self%cont%nk
        tn = POLAR_CONT_TILE_GRAPH(POLAR_CONT_SOLVES%shift)
        nn = min(tn, size(rnd%iptcl) - t0 + 1)
        call round_inputs(rnd, tile_index(rnd, t0, tn), ra)
        ip  = ra%ip
        irs = ra%irs
        ih  = ra%ih
        sx  = ra%sx
        sy  = ra%sy
        rp  = reshape(mlx_from(rnd%rp(:, tile_index(rnd, t0, tn))), [np, 1, tn])
        rp  = mlx_broadcast_to(rp, [np, nk, tn])
        sg  = reshape(mlx_from(rnd%sg(:, tile_index(rnd, t0, tn))), [np, 1, tn])
        rr  = mlx_take(self%cont%refs, irs, dim=3)
        axr = mlx_broadcast_to(reshape(self%cont%ax, [np, nk, 1]), [np, nk, tn])
        ayr = mlx_broadcast_to(reshape(self%cont%ay, [np, nk, 1]), [np, nk, tn])
        rr  = mlx_take_along_dim(rr, rp, 1)
        axr = mlx_take_along_dim(axr, rp, 1)
        ayr = mlx_take_along_dim(ayr, rp, 1)
        ptcl = mlx_take(self%cont%ptcl, ip, dim=3)
        ctf  = mlx_take(self%cont%ctf, ip, dim=3)
        wk   = weights(self, ih, tn)
        arg  = axr * sx + ayr * sy
        cr   = rr * cmplx(cos(arg), sin(arg))
        crr  = real(cr) * ctf
        cri  = aimag(cr) * ctf * sg
        dr   = crr - real(ptcl)
        di   = cri - aimag(ptcl)
        cgr  = -(axr * sg) * cri
        cgi  = (axr * sg) * crr
        fk   = dr * dr + di * di
        gx   = cgr * dr + cgi * di
        cgr  = -(ayr * sg) * cri
        cgi  = (ayr * sg) * crr
        gy   = cgr * dr + cgi * di
        sums(1) = plane_sum(fk * wk)
        sums(2) = plane_sum(gx * wk)
        sums(3) = plane_sum(gy * wk)
        ns = 3
        if( rnd%want_curv )then
            amp2 = (real(rr) * real(rr) + aimag(rr) * aimag(rr)) * ctf * ctf * wk
            sums(4) = plane_sum(amp2 * axr * axr)
            sums(5) = plane_sum(amp2 * axr * ayr)
            sums(6) = plane_sum(amp2 * ayr * ayr)
            ns = 6
        endif
        r = mlx_stack(sums(1:ns), dim=1)
        call mlx_eval(r, status=status)
        if( status /= 0 )then
            self%msg = 'polarft_calc: the shift evaluation of a round failed'
            return
        endif
        allocate(tmp(ns, tn))
        call mlx_to(tmp, r, status=status)
        if( status == 0 ) rnd%sums(1:ns, t0:t0+nn-1) = tmp(:, 1:nn)
    end subroutine eval_shift

    module subroutine eval_joint( self, rnd, t0, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        integer,                  intent(out)   :: status
        type(mlx_array)              :: ip, irs, ih, sx, sy, tau, s, sh, c0, cx, cy, wk, f, c(3), pc, rsum, ser(3), r, i2
        type(mlx_array)              :: du, ctf2, phi, sm(6), ur, ui, dr, di, t0a, t1a, t2a, ph, e0, all3, mx, my
        complex(real32), allocatable :: ctmp(:,:,:)
        real(real32),    allocatable :: tmp(:,:)
        type(round_arrays)           :: ra
        integer                      :: np, nk, nr, tn, nn
        np = self%cont%np
        nk = self%cont%nk
        nr = self%cont%nr
        tn = POLAR_CONT_TILE_GRAPH(POLAR_CONT_SOLVES%joint)
        nn = min(tn, size(rnd%iptcl) - t0 + 1)
        call round_inputs(rnd, tile_index(rnd, t0, tn), ra)
        ip  = ra%ip
        irs = ra%irs
        ih  = ra%ih
        sx  = ra%sx
        sy  = ra%sy
        tau = ra%tau
        s    = mlx_take(self%cont%refs, irs, dim=3)
        sh   = shift_matrix(self, sx, sy)
        c0   = sh * s
        cx   = self%cont%ax * c0
        cy   = self%cont%ay * c0
        e0   = ext_even(c0)
        mx   = ext_odd(cx)
        my   = ext_odd(cy)
        all3 = mlx_concatenate([e0, mx, my], dim=2)
        f    = mlx_slice(mlx_fft(all3, 1), 1, 1, np + 1)
        wk   = weights(self, ih, tn)
        pc   = mlx_take(self%cont%pc, ip, dim=3)
        i2   = mlx_from([cmplx(0._real32, 2._real32, real32)])
        c(1) = mlx_slice(f, 2, 1, nk)
        c(2) = mlx_slice(f, 2, nk + 1, 2 * nk)
        c(3) = mlx_slice(f, 2, 2 * nk + 1, 3 * nk)
        rsum = sum(conjg(mlx_take(self%cont%rt, irs, dim=3)) * mlx_take(self%cont%pw, ip, dim=3), dim=2)
        ser(1) = rsum - sum(wk * pc * conjg(c(1)), dim=2) * 2._real32
        ser(2) = sum(wk * pc * conjg(c(2)), dim=2) * i2
        ser(3) = sum(wk * pc * conjg(c(3)), dim=2) * i2
        r = mlx_stack(ser, dim=2)
        call mlx_eval(r, status=status)
        if( status /= 0 )then
            self%msg = 'polarft_calc: the joint evaluation of a round failed'
            return
        endif
        allocate(ctmp(np + 1, 3, tn))
        call mlx_to(ctmp, r, status=status)
        if( status /= 0 ) return
        rnd%coeffs(:, 1:3, t0:t0+nn-1) = ctmp(:, :, 1:nn)
        if( .not. rnd%want_curv ) return
        call ring_derivative(self, s, du)
        ctf2 = interp_ctf2(self, ip, tau, tn)
        ur   = real(s)
        ui   = aimag(s)
        dr   = real(du)
        di   = aimag(du)
        phi  = phase_derivative(self, sx, sy)
        t0a  = ur * ur + ui * ui
        t1a  = ur * di - ui * dr
        t2a  = dr * dr + di * di
        ph   = phi * t0a + t1a
        ctf2 = ctf2 * wk
        sm(1) = plane_sum(ctf2 * self%cont%ax * self%cont%ax * t0a)
        sm(2) = plane_sum(ctf2 * self%cont%ax * self%cont%ay * t0a)
        sm(3) = plane_sum(ctf2 * self%cont%ay * self%cont%ay * t0a)
        sm(4) = -plane_sum(ctf2 * self%cont%ax * ph)
        sm(5) = -plane_sum(ctf2 * self%cont%ay * ph)
        sm(6) = plane_sum(ctf2 * (phi * phi * t0a + 2._real32 * phi * t1a + t2a))
        r = mlx_stack(sm, dim=1)
        call mlx_eval(r, status=status)
        if( status /= 0 )then
            self%msg = 'polarft_calc: the joint matrix of a round failed'
            return
        endif
        allocate(tmp(6, tn))
        call mlx_to(tmp, r, status=status)
        if( status == 0 ) rnd%sums(1:6, t0:t0+nn-1) = tmp(:, 1:nn)
    end subroutine eval_joint

    module subroutine eval_view( self, rnd, t0, gv, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        type(mlx_array),          intent(in)    :: gv(4)
        integer,                  intent(out)   :: status
        type(mlx_array)              :: rows, q1, q2, gs(3), ds(2), fa(3, 3), vs(3, 2), t1, t2, sd(3)
        integer                      :: np, nk, tn, ns, a, b, k
        np = self%cont%np
        nk = self%cont%nk
        ns = np * nk
        tn = POLAR_CONT_TILE_GRAPH(POLAR_CONT_SOLVES%view)
        rows = mlx_from(rnd%rows(:, tile_index(rnd, t0, tn)))
        do a = 1, 3
            do b = 1, 3
                k = 3 * (a - 1) + b
                fa(a, b) = reshape(mlx_slice(rows, 1, k, k), [1, tn])
            end do
            do b = 1, 2
                k = 9 + 3 * (b - 1) + a
                vs(a, b) = reshape(mlx_slice(rows, 1, k, k), [1, tn])
            end do
        end do
        q1 = reshape(self%cont%qx, [ns, 1])
        q2 = reshape(self%cont%qy, [ns, 1])
        do a = 1, 3
            gs(a) = fa(a, 1) * gv(2) + fa(a, 2) * gv(3) + fa(a, 3) * gv(4)
        end do
        do b = 1, 2
            t1 = vs(3, b) * (q1 * gs(2) - q2 * gs(1))
            t2 = (vs(1, b) * q2 - vs(2, b) * q1) * gs(3)
            ds(b) = -(t1 + t2)
        end do
        sd(1) = gv(1)
        sd(2) = ds(1)
        sd(3) = ds(2)
        call eval_view_sd(self, rnd, t0, sd, status)
    end subroutine eval_view

    module subroutine eval_view_sd( self, rnd, t0, sd, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        type(mlx_array),          intent(in)    :: sd(3)
        integer,                  intent(out)   :: status
        type(mlx_array)              :: ip, irs, ih, sx, sy, tau, s, d1, d2, sh, c0, cx, cy, cc, ff, rc, wk, pc, c2, i2, r
        type(mlx_array)              :: e0, ex, ey, e1, e2, pw, p1, p2, rr, ser(5), du, ctf2, phi, ur, ui, dr, di, sm(15)
        type(mlx_array)              :: ja(2, 5), tmp, sk(3)
        complex(real32), allocatable :: ctmp(:,:,:)
        real(real32),    allocatable :: htmp(:,:)
        type(round_arrays)           :: ra
        integer                      :: np, nk, nr, tn, a, b, i, nn
        integer,         allocatable :: shp(:)
        np = self%cont%np
        nk = self%cont%nk
        nr = self%cont%nr
        shp = sd(1)%shape()
        tn  = shp(2)
        nn = min(tn, size(rnd%iptcl) - t0 + 1)
        call round_inputs(rnd, tile_index(rnd, t0, tn), ra)
        ip  = ra%ip
        irs = ra%irs
        ih  = ra%ih
        sx  = ra%sx
        sy  = ra%sy
        tau = ra%tau
        s  = reshape(sd(1), [np, nk, tn])
        d1 = reshape(sd(2), [np, nk, tn])
        d2 = reshape(sd(3), [np, nk, tn])
        sh = shift_matrix(self, sx, sy)
        c0 = sh * s
        cx = self%cont%ax * c0
        cy = self%cont%ay * c0
        e0 = ext_even(c0)
        ex = ext_odd(cx)
        ey = ext_odd(cy)
        tmp = sh * d1
        e1  = ext_even(tmp)
        tmp = sh * d2
        e2  = ext_even(tmp)
        cc  = mlx_concatenate([e0, ex, ey, e1, e2], dim=2)
        ff  = mlx_slice(mlx_fft(cc, 1), 1, 1, np + 1)
        pw  = real(s) * real(s) + aimag(s) * aimag(s)
        p1  = (real(s) * real(d1) + aimag(s) * aimag(d1)) * 2._real32
        p2  = (real(s) * real(d2) + aimag(s) * aimag(d2)) * 2._real32
        rr  = mlx_concatenate([pw, p1, p2], dim=2)
        rr  = mlx_concatenate([rr, rr], dim=1)
        rc  = mlx_slice(mlx_fft(rr * mlx_from([cmplx(1._real32, 0._real32, real32)]), 1), 1, 1, np + 1)
        wk  = weights(self, ih, tn)
        pc  = mlx_take(self%cont%pc, ip, dim=3)
        c2  = mlx_take(self%cont%c2, ip, dim=3)
        i2  = mlx_from([cmplx(0._real32, 2._real32, real32)])
        ser(1) = sum(wk * (c2 * conjg(col(rc, 1, nk, np, tn)) - pc * conjg(col(ff, 1, nk, np, tn)) * 2._real32), dim=2)
        ser(2) = sum(wk * pc * conjg(col(ff, 2, nk, np, tn)), dim=2) * i2
        ser(3) = sum(wk * pc * conjg(col(ff, 3, nk, np, tn)), dim=2) * i2
        ser(4) = sum(wk * (c2 * conjg(col(rc, 2, nk, np, tn)) - pc * conjg(col(ff, 4, nk, np, tn)) * 2._real32), dim=2)
        ser(5) = sum(wk * (c2 * conjg(col(rc, 3, nk, np, tn)) - pc * conjg(col(ff, 5, nk, np, tn)) * 2._real32), dim=2)
        r = mlx_stack(ser, dim=2)
        call mlx_eval(r, status=status)
        if( status /= 0 )then
            self%msg = 'polarft_calc: the view evaluation of a round failed'
            return
        endif
        allocate(ctmp(np + 1, 5, tn))
        call mlx_to(ctmp, r, status=status)
        if( status /= 0 ) return
        rnd%coeffs(:, 1:5, t0:t0+nn-1) = ctmp(:, :, 1:nn)
        if( rnd%keep_sect )then
            sk(1) = s
            sk(2) = d1
            sk(3) = d2
            call keep_sections(rnd, t0, nn, sk, status)
        endif
        if( status /= 0 ) return
        if( .not. rnd%want_curv ) return
        call ring_derivative(self, s, du)
        ctf2 = interp_ctf2(self, ip, tau, tn) * wk
        phi  = phase_derivative(self, sx, sy)
        ur   = real(s)
        ui   = aimag(s)
        dr   = real(du)
        di   = aimag(du)
        ja(1, 1) = -self%cont%ax * ui
        ja(2, 1) = self%cont%ax * ur
        ja(1, 2) = -self%cont%ay * ui
        ja(2, 2) = self%cont%ay * ur
        ja(1, 3) = phi * ui - dr
        ja(2, 3) = -(phi * ur) - di
        ja(1, 4) = real(d1)
        ja(2, 4) = aimag(d1)
        ja(1, 5) = real(d2)
        ja(2, 5) = aimag(d2)
        i = 0
        do b = 1, 5
            do a = 1, b
                i = i + 1
                sm(i) = plane_sum(ctf2 * (ja(1, a) * ja(1, b) + ja(2, a) * ja(2, b)))
            end do
        end do
        r = mlx_stack(sm, dim=1)
        call mlx_eval(r, status=status)
        if( status /= 0 )then
            self%msg = 'polarft_calc: the view matrix of a round failed'
            return
        endif
        allocate(htmp(15, tn))
        call mlx_to(htmp, r, status=status)
        if( status == 0 ) rnd%sums(1:15, t0:t0+nn-1) = htmp(:, 1:nn)
    end subroutine eval_view_sd

    ! ---- helpers ---------------------------------------------------------------------------------------------------

    ! the entries t0 .. t0 + tn - 1 of a round: the particle, the reference slot and the half (int32, tn), the shifts
    ! (1, 1, tn) and the rotation index less one
    subroutine round_inputs( rnd, idx, ra )
        type(polar_cont_round), intent(in)  :: rnd
        integer,                intent(in)  :: idx(:)
        type(round_arrays),     intent(out) :: ra
        integer :: tn
        tn     = size(idx)
        ra%ip  = mlx_from(rnd%ient(1, idx))
        ra%irs = mlx_from(rnd%ient(2, idx))
        ra%ih  = mlx_from(rnd%ient(3, idx))
        ra%sx  = reshape(mlx_from(rnd%rval(1, idx)), [1, 1, tn])
        ra%sy  = reshape(mlx_from(rnd%rval(2, idx)), [1, 1, tn])
        ra%tau = reshape(mlx_from(rnd%rval(3, idx)), [1, 1, tn])
    end subroutine round_inputs

    ! the entries of the tile that starts at t0, padded to the tile's size with the last entry: a tile has one shape
    ! whatever the round, so an entry's bits do not depend on the round it is in
    module function tile_index( rnd, t0, tn ) result(idx)
        type(polar_cont_round), intent(in) :: rnd
        integer,                intent(in) :: t0, tn
        integer :: idx(tn), j, n
        n = size(rnd%iptcl)
        do j = 1, tn
            idx(j) = min(t0 + j - 1, n)
        end do
    end function tile_index

    ! the entries' sections and their two tilt derivatives copied to the round
    subroutine keep_sections( rnd, t0, tn, sd, status )
        type(polar_cont_round), intent(inout) :: rnd
        integer,                intent(in)    :: t0, tn
        type(mlx_array),        intent(in)    :: sd(3)
        integer,                intent(out)   :: status
        complex(real32), allocatable :: tmp(:,:,:)
        integer,         allocatable :: shp(:)
        shp = sd(1)%shape()
        allocate(tmp(size(rnd%sect, 1), size(rnd%sect, 2), shp(3)))
        call mlx_to(tmp, sd(1), status=status)
        if( status /= 0 ) return
        rnd%sect(:, :, t0:t0+tn-1) = tmp(:, :, 1:tn)
        call mlx_to(tmp, sd(2), status=status)
        if( status /= 0 ) return
        rnd%dsect(:, :, t0:t0+tn-1, 1) = tmp(:, :, 1:tn)
        call mlx_to(tmp, sd(3), status=status)
        if( status /= 0 ) return
        rnd%dsect(:, :, t0:t0+tn-1, 2) = tmp(:, :, 1:tn)
    end subroutine keep_sections

    ! the shell weights of each entry's half, (1, nk, tn)
    function weights( self, ih, tn ) result(w)
        class(polarft_workspace), intent(in) :: self
        type(mlx_array),          intent(in) :: ih
        integer,                  intent(in) :: tn
        type(mlx_array) :: w, t
        t = mlx_take(self%cont%wk, ih, dim=2)
        w = reshape(t, [1, self%cont%nk, tn])
    end function weights

    ! the shift's phase exp(i (a_x sx + a_y sy)) of every sample, (pftsz, nk, tn)
    function shift_matrix( self, sx, sy ) result(sh)
        class(polarft_workspace), intent(in) :: self
        type(mlx_array),          intent(in) :: sx, sy
        type(mlx_array) :: sh, arg
        arg = self%cont%ax * sx + self%cont%ay * sy
        sh  = cmplx(cos(arg), sin(arg))
    end function shift_matrix

    ! the derivative of that phase along the ring index of the rotation, (pftsz, nk, tn)
    function phase_derivative( self, sx, sy ) result(phi)
        class(polarft_workspace), intent(in) :: self
        type(mlx_array),          intent(in) :: sx, sy
        type(mlx_array) :: phi
        phi = self%cont%ay * sx * (-self%cont%rx) + self%cont%ax * sy * self%cont%ry
    end function phase_derivative

    ! the full ring [c; conj c] along the first dimension
    function ext_even( c ) result(e)
        type(mlx_array), intent(in) :: c
        type(mlx_array) :: e, cj
        cj = conjg(c)
        e  = mlx_concatenate([c, cj], dim=1)
    end function ext_even

    ! the full ring [c; -conj c] of a shift column
    function ext_odd( c ) result(e)
        type(mlx_array), intent(in) :: c
        type(mlx_array) :: e, cj
        cj = conjg(c) * (-1._real32)
        e  = mlx_concatenate([c, cj], dim=1)
    end function ext_odd

    ! the sum over a plane's samples and shells (the first two dimensions) for each entry, in two stages: each shell's
    ! ring, then the shells. One reduction of the whole plane rounds as the backend accumulates it, and MLX's CPU device
    ! keeps one partial sum on x86 and eight on Apple silicon: on x86 the objective of the small fixtures erred five
    ! times more than on the Mac. Two stages bound the rounding by the ring's length and the shells' count on every
    ! backend
    function plane_sum( x ) result(s)
        type(mlx_array), intent(in) :: x
        type(mlx_array) :: s
        s = sum(sum(x, dim=1), dim=1)
    end function plane_sum

    ! the columns of transform j of a batch of columns of width nk, bins 1 .. np+1
    function col( x, j, nk, np, tn ) result(c)
        type(mlx_array), intent(in) :: x
        integer,         intent(in) :: j, nk, np, tn
        type(mlx_array) :: c
        c = mlx_slice(x, 2, (j - 1) * nk + 1, j * nk)
    end function col

    ! the ring derivative of a section's full ring [z; conj z] by two transforms (the frequencies' multiplier between,
    ! the conjugate of the product transformed again), at the half ring, (pftsz, nk, tn)
    subroutine ring_derivative( self, s, du )
        class(polarft_workspace), intent(in)  :: self
        type(mlx_array),          intent(in)  :: s
        type(mlx_array),          intent(out) :: du
        type(mlx_array)      :: e, g, h
        integer              :: np, nk
        integer, allocatable :: shp(:)
        np  = self%cont%np
        nk  = self%cont%nk
        shp = s%shape()
        e   = ext_even(s)
        g   = mlx_fft(e, 1) * self%cont%freq
        g   = conjg(g)
        h   = mlx_fft(g, 1)
        du  = conjg(mlx_slice(h, 1, 1, np)) * (1._real32 / real(self%cont%nr, real32))
    end subroutine ring_derivative

    ! the particle's CTF squared at the reference's ring positions, linearly interpolated at the rotation tau cells
    ! from the grid (the CTF has the half ring's period), weights excluded, (pftsz, nk, tn)
    function interp_ctf2( self, ip, tau, tn ) result(ct)
        class(polarft_workspace), intent(in) :: self
        type(mlx_array),          intent(in) :: ip, tau
        integer,                  intent(in) :: tn
        type(mlx_array)           :: ct, tab, x0, i0, fr, p1, p2, c1, c2
        real(real32), allocatable :: r(:,:,:)
        real(real32)              :: fnp
        integer                   :: np, nk, i
        np  = self%cont%np
        nk  = self%cont%nk
        fnp = real(np, real32)
        allocate(r(np, 1, 1))
        do i = 1, np
            r(i, 1, 1) = real(i - 1, real32)
        end do
        tab = mlx_take(self%cont%ctf2, ip, dim=3)
        x0  = mlx_from(r) + tau
        x0  = x0 - floor(x0 * (1._real32 / fnp)) * fnp
        i0  = min(floor(x0), fnp - 1._real32)
        fr  = x0 - i0
        p1  = i0 + 1._real32
        p2  = p1 - floor(p1 * (1._real32 / fnp)) * fnp + 1._real32
        p1  = mlx_broadcast_to(mlx_astype(p1, MLX_DTYPES%int32), [np, nk, tn])
        p2  = mlx_broadcast_to(mlx_astype(p2, MLX_DTYPES%int32), [np, nk, tn])
        c1  = mlx_take_along_dim(tab, p1, 1)
        c2  = mlx_take_along_dim(tab, p2, 1)
        ct  = (fr * (-1._real32) + 1._real32) * c1 + fr * c2
    end function interp_ctf2

end submodule mlxf_toy_polarft_workspace_grad
