!@descr: the toy polar calculator's continuous evaluators (host): SIMPLE's Euclidean losses at a shift and a fractional rotation (a supplied section, a reference, a grid rotation) with their gradients and Gauss-Newton matrices
! SIMPLE's procedures in its order and precision: the shifted ring and its two shift columns (and the section's tilt
! columns) extended to the full ring and transformed by FFTW in single precision, their products with the particle's
! memos summed over shells into series of pftsz + 1 coefficients, the series evaluated at the fractional rotation in
! double precision; the matrices by their direct sums in double precision. Each thread works in its own buffers (one
! solve a thread); a refused evaluation returns NaN and writes nothing shared, since a team calls these.
submodule (mlxf_toy_polarft_calc) mlxf_toy_polarft_grad
use, intrinsic :: iso_fortran_env, only: int32
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan, ieee_is_finite
!$ use omp_lib,                    only: omp_get_thread_num
use mlxf_test_defs,                only: POLAR_CONT_SOLVES
use mlxf_test_fftw,                only: fftw_available, fftw_alloc_cbuf, fftw_alloc_rbuf, fftw_free_cbuf, &
                                         fftw_free_rbuf
implicit none

! the plans the team shares: 3 nk complex columns, nk complex columns, nk real columns
integer,      parameter :: GRAD_C2C3 = 1
integer,      parameter :: GRAD_C2C1 = 2
integer,      parameter :: GRAD_R2C  = 3
real(real64), parameter :: DPI       = acos(-1._real64)
real(real64), parameter :: DTWOPI    = 2._real64 * DPI

contains

    module subroutine new_grad_work( self )
        class(polarft_calc), intent(inout) :: self
        character(len=:), allocatable :: msg
        real(real32) :: dang, ang
        real(real64) :: a(2)
        integer      :: ithr, irot, k, st(4)
        if( .not. self%existence )then
            self%msg = 'polarft_calc%new_grad_work: refused: no calculator (new)'
            return
        endif
        if( .not. fftw_available() )then
            self%msg = 'polarft_calc%new_grad_work: refused: the continuous evaluators need FFTW'
            return
        endif
        if( self%nref_staged > 0 .or. self%l_refs_memoized .or. any(self%l_ptcl_set) )then
            self%msg = 'polarft_calc%new_grad_work: refused: it comes before references and particles are set'
            return
        endif
        call kill_grad_work(self)
        self%msg = ''
        self%cont_gen = -1_int64
        allocate(self%gwork(max(1, self%nthr)), self%gplans(3))
        do ithr = 1, size(self%gwork)
            associate( w => self%gwork(ithr) )
                call fftw_alloc_cbuf(self%gwork(ithr)%cjoint, self%nrots, 3 * self%nk, st(1))
                call fftw_alloc_cbuf(self%gwork(ithr)%cmat, self%nrots, self%nk, st(2))
                call fftw_alloc_rbuf(self%gwork(ithr)%r, self%nrots, self%nk, st(3))
                call fftw_alloc_cbuf(self%gwork(ithr)%rc, self%pftsz + 1, self%nk, st(4))
                allocate(w%coeffs(self%pftsz + 1, 3), w%vcoeffs(self%pftsz + 1, 2), &
                    &w%shmat(self%pftsz, self%kfromto(1):self%kfromto(2)), &
                    &w%shmat_8(self%pftsz, self%kfromto(1):self%kfromto(2)), w%shvec(self%pftsz), &
                    &w%pft_ref_aln_8(self%pftsz, self%kfromto(1):self%kfromto(2)), &
                    &w%joint_curv_8(self%pftsz, self%kfromto(1):self%kfromto(2), 3))
            end associate
            if( any(st /= 0) )then
                call kill_grad_work(self)
                self%msg = 'polarft_calc%new_grad_work: refused: FFTW allocated no buffer'
                return
            endif
        end do
        call self%gplans(GRAD_C2C3)%new_fwd_c2c([self%nrots, 3 * self%nk], msg, c=self%gwork(1)%cjoint)
        if( len(msg) == 0 ) call self%gplans(GRAD_C2C1)%new_fwd_c2c([self%nrots, self%nk], msg, c=self%gwork(1)%cmat)
        if( len(msg) == 0 ) call self%gplans(GRAD_R2C)%new_fwd_r2c([self%nrots, self%nk], msg, rin=self%gwork(1)%r, &
            &cout=self%gwork(1)%rc)
        if( len(msg) > 0 )then
            call kill_grad_work(self)
            self%msg = 'polarft_calc%new_grad_work: refused: '//msg
            return
        endif
        ! SIMPLE's argument transfer constants: 2 pi / ldim times the polar coordinates (single precision), all
        ! searched shells and shell one
        a = DPI / (real(self%ldim(1:2), real64) / 2._real64)
        allocate(self%argtransf(self%nrots, self%kfromto(1):self%kfromto(2)), self%argtransf_shellone(self%nrots))
        dang = 2._real32 * acos(-1._real32) / real(self%nrots, real32)
        do irot = 1, self%pftsz
            ang = real(irot - 1, real32) * dang
            self%argtransf_shellone(irot)              = real(sin(ang), real64) * a(1)
            self%argtransf_shellone(self%pftsz + irot) = real(-cos(ang), real64) * a(2)
        end do
        do k = self%kfromto(1), self%kfromto(2)
            self%argtransf(1:self%pftsz, k)              = real(self%polar(1, k, 1:self%pftsz), real64) * a(1)
            self%argtransf(self%pftsz+1:self%nrots, k) = real(self%polar(2, k, 1:self%pftsz), real64) * a(2)
        end do
        ! the resident rings: references by parity, and the batch's particles (no section yet, the CTF at 1)
        allocate(self%refs_rings(self%pftsz, self%kfromto(1):self%kfromto(2), self%nrefs, N_REF_PARITIES))
        self%refs_rings = cmplx(0._real32, 0._real32, real32)
        allocate(self%ptcl_rings(self%pftsz, self%kfromto(1):self%kfromto(2), self%nptcls), &
            &self%ptcl_ctfs(self%pftsz, self%kfromto(1):self%kfromto(2), self%nptcls))
        self%ptcl_rings = cmplx(0._real32, 0._real32, real32)
        self%ptcl_ctfs  = 1._real32
        self%l_rings    = .true.
    end subroutine new_grad_work

    module subroutine kill_grad_work( self )
        class(polarft_calc), intent(inout) :: self
        integer :: ithr
        if( allocated(self%gplans) )then
            do ithr = 1, size(self%gplans)
                call self%gplans(ithr)%kill()
            end do
            deallocate(self%gplans)
        endif
        if( allocated(self%gwork) )then
            do ithr = 1, size(self%gwork)
                call fftw_free_cbuf(self%gwork(ithr)%cjoint)
                call fftw_free_cbuf(self%gwork(ithr)%cmat)
                call fftw_free_rbuf(self%gwork(ithr)%r)
                call fftw_free_cbuf(self%gwork(ithr)%rc)
            end do
            deallocate(self%gwork)
        endif
        if( allocated(self%argtransf) ) deallocate(self%argtransf, self%argtransf_shellone)
        if( allocated(self%refs_rings) ) deallocate(self%refs_rings)
        if( allocated(self%ptcl_rings) ) deallocate(self%ptcl_rings)
        if( allocated(self%ptcl_ctfs) ) deallocate(self%ptcl_ctfs)
        self%l_rings  = .false.
        self%cont_gen = -1_int64
    end subroutine kill_grad_work

    module subroutine gen_sect_euclid_grad_at_angle( self, iptcl, sect, dsect, shvec, rotind_frac, f, grad, curv )
        class(polarft_calc), target,   intent(inout) :: self
        integer,                       intent(in)    :: iptcl
        complex(real32),               intent(in)    :: sect(self%pftsz, self%kfromto(1):self%kfromto(2))
        complex(real32),               intent(in)    :: dsect(self%pftsz, self%kfromto(1):self%kfromto(2), 2)
        real(real64),                  intent(in)    :: shvec(2), rotind_frac
        real(real64),                  intent(out)   :: f, grad(5)
        real(real64),        optional, intent(out)   :: curv(5, 5)
        complex(real32) :: cross_term, ref2_term
        complex(real64) :: u, du, jv(5)
        real(real32)    :: a_sp, shift(2), wk
        real(real64)    :: wsq_now, val, dval, tau, w2pi, rx, ry, x0, fr, ctf2, ax, ay, phi, freq, gk(5, 5), g(5, 5)
        integer         :: i, ithr, k, k0, kk, p, ih, a, b, m, r, i0, p1, p2, st(2)
        logical         :: shifted
        call refuse_terms(f, grad, curv)
        if( .not. ready(self, iptcl, ithr, i) ) return
        ih      = merge(1, 2, self%iseven(i))
        k0      = self%kfromto(1)
        shift   = real(shvec, real32)
        shifted = sum(shift * shift) > 0._real32
        associate( w => self%gwork(ithr), np => self%pftsz, nr => self%nrots, nk => self%nk )
            w%coeffs  = cmplx(0._real32, 0._real32, real32)
            w%vcoeffs = cmplx(0._real32, 0._real32, real32)
            if( shifted ) call gen_shmat4aln(self, ithr, shift)
            ! objective, d/dsx, d/dsy: the column sections of gen_raw_euclid_grad_at_angle
            do k = self%kfromto(1), self%kfromto(2)
                kk = k - k0 + 1
                if( shifted )then
                    w%cjoint(1:np, kk) = w%shmat(:, k) * sect(:, k)
                else
                    w%cjoint(1:np, kk) = sect(:, k)
                endif
                w%cjoint(np+1:nr, kk)        = conjg(w%cjoint(1:np, kk))
                w%cjoint(1:np, nk+kk)        = real(self%argtransf(1:np, k), real32) * w%cjoint(1:np, kk)
                w%cjoint(np+1:nr, nk+kk)     = -conjg(w%cjoint(1:np, nk+kk))
                w%cjoint(1:np, 2*nk+kk)      = real(self%argtransf(np+1:nr, k), real32) * w%cjoint(1:np, kk)
                w%cjoint(np+1:nr, 2*nk+kk)   = -conjg(w%cjoint(1:np, 2*nk+kk))
            end do
            call self%gplans(GRAD_C2C3)%fwd_c2c(self%gwork(ithr)%cjoint, st(1))
            ! the section's power along the full ring, transformed as a bank reference's is memoized
            w%r(1:np, :)    = real(sect * conjg(sect))
            w%r(np+1:nr, :) = w%r(1:np, :)
            call self%gplans(GRAD_R2C)%fwd_r2c(self%gwork(ithr)%r, self%gwork(ithr)%rc, st(2))
            if( any(st /= 0) ) return
            do k = self%kfromto(1), self%kfromto(2)
                wk = self%sigma2_wk(k, ih)
                kk = k - k0 + 1
                do p = 1, np + 1
                    ref2_term       = self%ft_ctf2(p, k, i) * conjg(w%rc(p, kk))
                    cross_term      = self%ft_ptcl_ctf(p, k, i) * conjg(w%cjoint(p, kk))
                    w%coeffs(p, 1)  = w%coeffs(p, 1) + wk * (ref2_term - 2._real32 * cross_term)
                    cross_term      = self%ft_ptcl_ctf(p, k, i) * conjg(w%cjoint(p, nk+kk))
                    w%coeffs(p, 2)  = w%coeffs(p, 2) + wk * cmplx(0._real32, 2._real32, real32) * cross_term
                    cross_term      = self%ft_ptcl_ctf(p, k, i) * conjg(w%cjoint(p, 2*nk+kk))
                    w%coeffs(p, 3)  = w%coeffs(p, 3) + wk * cmplx(0._real32, 2._real32, real32) * cross_term
                end do
            end do
            ! the view columns: the cross term of the shifted section's derivative and the power term 2 Re(conj(S) dS)
            do a = 1, 2
                do k = self%kfromto(1), self%kfromto(2)
                    kk = k - k0 + 1
                    if( shifted )then
                        w%cmat(1:np, kk) = w%shmat(:, k) * dsect(:, k, a)
                    else
                        w%cmat(1:np, kk) = dsect(:, k, a)
                    endif
                    w%cmat(np+1:nr, kk) = conjg(w%cmat(1:np, kk))
                    w%r(1:np, kk)       = 2._real32 * real(conjg(sect(:, k)) * dsect(:, k, a))
                    w%r(np+1:nr, kk)    = w%r(1:np, kk)
                end do
                call self%gplans(GRAD_C2C1)%fwd_c2c(self%gwork(ithr)%cmat, st(1))
                call self%gplans(GRAD_R2C)%fwd_r2c(self%gwork(ithr)%r, self%gwork(ithr)%rc, st(2))
                if( any(st /= 0) ) return
                do k = self%kfromto(1), self%kfromto(2)
                    wk = self%sigma2_wk(k, ih)
                    kk = k - k0 + 1
                    do p = 1, np + 1
                        ref2_term       = self%ft_ctf2(p, k, i) * conjg(w%rc(p, kk))
                        cross_term      = self%ft_ptcl_ctf(p, k, i) * conjg(w%cmat(p, kk))
                        w%vcoeffs(p, a) = w%vcoeffs(p, a) + wk * (ref2_term - 2._real32 * cross_term)
                    end do
                end do
            end do
            ! normalised with the current sigma2, as gen_raw_euclid_grad_at_angle does (the +1 particle self-term)
            wsq_now   = self%wsqsums_ptcls(i)
            a_sp      = real(wsq_now * real(2 * nr, real64), real32)
            w%coeffs  = w%coeffs / a_sp
            w%vcoeffs = w%vcoeffs / a_sp
            w%coeffs(1, 1) = w%coeffs(1, 1) + cmplx(1._real32, 0._real32, real32)
            call eval_joint_coeffs_at_rotind(self, w%coeffs, rotind_frac, f, grad(1:3))
            do a = 1, 2
                call eval_series_at_rotind(self, w%vcoeffs(:, a), rotind_frac, val, dval)
                grad(3+a) = val
            end do
            if( .not. present(curv) ) return
            ! the Gauss-Newton matrix (1/W) J^T W J by the direct sum, the view columns added: the ring derivative of
            ! the unshifted section by one transform and its inverse through the forward plan
            do k = self%kfromto(1), self%kfromto(2)
                kk = k - k0 + 1
                w%cmat(1:np, kk)    = sect(:, k)
                w%cmat(np+1:nr, kk) = conjg(sect(:, k))
            end do
            call self%gplans(GRAD_C2C1)%fwd_c2c(self%gwork(ithr)%cmat, st(1))
            w2pi = DTWOPI / real(nr, real64)
            do m = 1, nr
                if( m - 1 <= nr / 2 )then
                    freq = real(m - 1, real64)
                else
                    freq = real(m - 1 - nr, real64)
                endif
                do kk = 1, nk
                    du = cmplx(w%cmat(m, kk), kind=real64) * cmplx(0._real64, freq * w2pi, real64)
                    w%cmat(m, kk) = cmplx(conjg(du), kind=real32)
                end do
            end do
            call self%gplans(GRAD_C2C1)%fwd_c2c(self%gwork(ithr)%cmat, st(2))
            if( any(st /= 0) )then
                curv = ieee_value(1._real64, ieee_quiet_nan)
                return
            endif
            tau = rotind_frac - 1._real64
            rx  = w2pi * real(self%ldim(2), real64) / real(self%ldim(1), real64)
            ry  = w2pi * real(self%ldim(1), real64) / real(self%ldim(2), real64)
            g   = 0._real64
            do k = self%kfromto(1), self%kfromto(2)
                kk = k - k0 + 1
                gk = 0._real64
                do r = 1, np
                    ! reference ring position r meets the particle at r + tau (CTF period pftsz), linearly interpolated
                    x0   = modulo(real(r - 1, real64) + tau, real(np, real64))
                    i0   = min(int(x0), np - 1)
                    fr   = x0 - real(i0, real64)
                    p1   = i0 + 1
                    p2   = modulo(p1, np) + 1
                    ctf2 = (1._real64 - fr) * real(self%ptcl_ctfs(p1, k, i), real64)**2 + &
                        &fr * real(self%ptcl_ctfs(p2, k, i), real64)**2
                    ax   = self%argtransf(r, k)
                    ay   = self%argtransf(np + r, k)
                    phi  = -rx * ay * shvec(1) + ry * ax * shvec(2)
                    u    = cmplx(sect(r, k), kind=real64)
                    du   = conjg(cmplx(w%cmat(r, kk), kind=real64)) / real(nr, real64)
                    ! the shift's phase is common to every column and drops out of the products
                    jv(1) = cmplx(0._real64, ax, real64) * u
                    jv(2) = cmplx(0._real64, ay, real64) * u
                    jv(3) = -(cmplx(0._real64, phi, real64) * u + du)
                    jv(4) = cmplx(dsect(r, k, 1), kind=real64)
                    jv(5) = cmplx(dsect(r, k, 2), kind=real64)
                    do b = 1, 5
                        do a = 1, b
                            gk(a, b) = gk(a, b) + ctf2 * real(conjg(jv(a)) * jv(b), real64)
                        end do
                    end do
                end do
                g = g + real(self%sigma2_wk(k, ih), real64) * gk
            end do
            ! the Friedel half carries the same products: the full ring is twice the half
            g = 2._real64 * g / wsq_now
            do b = 1, 5
                do a = 1, b
                    curv(a, b) = g(a, b)
                    curv(b, a) = g(a, b)
                end do
            end do
        end associate
    end subroutine gen_sect_euclid_grad_at_angle

    module subroutine gen_raw_euclid_grad_at_angle( self, iref, iptcl, shvec, rotind_frac, f, grad )
        class(polarft_calc), target, intent(inout) :: self
        integer,                     intent(in)    :: iref, iptcl
        real(real64),                intent(in)    :: shvec(2), rotind_frac
        real(real64),                intent(out)   :: f, grad(3)
        complex(real32) :: cross_term, ref2_sums(self%pftsz+1)
        real(real32)    :: a_sp, shift(2), wk
        real(real64)    :: wsq_now
        integer         :: i, ithr, k, k0, kk, p, ieo, ih, st
        logical         :: shifted
        f    = ieee_value(1._real64, ieee_quiet_nan)
        grad = f
        if( .not. ready(self, iptcl, ithr, i) ) return
        if( iref < 1 .or. iref > self%nrefs .or. self%l_refs_pending .or. .not. self%l_refs_memoized ) return
        ih      = merge(1, 2, self%iseven(i))
        ieo     = merge(REF_EVEN, REF_ODD, self%iseven(i))
        k0      = self%kfromto(1)
        shift   = real(shvec, real32)
        shifted = sum(shift * shift) > 0._real32
        associate( w => self%gwork(ithr), np => self%pftsz, nr => self%nrots, nk => self%nk )
            w%coeffs = cmplx(0._real32, 0._real32, real32)
            if( shifted ) call gen_shmat4aln(self, ithr, shift)
            ! column sections: objective (kk), d/dsx (nk+kk), d/dsy (2nk+kk)
            do k = self%kfromto(1), self%kfromto(2)
                kk = k - k0 + 1
                if( shifted )then
                    w%cjoint(1:np, kk) = w%shmat(:, k) * self%refs_rings(:, k, iref, ieo)
                else
                    w%cjoint(1:np, kk) = self%refs_rings(:, k, iref, ieo)
                endif
                w%cjoint(np+1:nr, kk)      = conjg(w%cjoint(1:np, kk))
                w%cjoint(1:np, nk+kk)      = real(self%argtransf(1:np, k), real32) * w%cjoint(1:np, kk)
                w%cjoint(np+1:nr, nk+kk)   = -conjg(w%cjoint(1:np, nk+kk))
                w%cjoint(1:np, 2*nk+kk)    = real(self%argtransf(np+1:nr, k), real32) * w%cjoint(1:np, kk)
                w%cjoint(np+1:nr, 2*nk+kk) = -conjg(w%cjoint(1:np, 2*nk+kk))
            end do
            call self%gplans(GRAD_C2C3)%fwd_c2c(self%gwork(ithr)%cjoint, st)
            if( st /= 0 ) return
            ! the reference power sum_k w_k FT(CTF2) x FT(REF2) from the memoised terms, the cross terms shell by shell
            call ref_power_sums(self, iref, ieo, i, ref2_sums)
            w%coeffs(1:np+1, 1) = ref2_sums
            do k = self%kfromto(1), self%kfromto(2)
                wk = self%sigma2_wk(k, ih)
                kk = k - k0 + 1
                do p = 1, np + 1
                    cross_term     = self%ft_ptcl_ctf(p, k, i) * conjg(w%cjoint(p, kk))
                    w%coeffs(p, 1) = w%coeffs(p, 1) - wk * (2._real32 * cross_term)
                    cross_term     = self%ft_ptcl_ctf(p, k, i) * conjg(w%cjoint(p, nk+kk))
                    w%coeffs(p, 2) = w%coeffs(p, 2) + wk * cmplx(0._real32, 2._real32, real32) * cross_term
                    cross_term     = self%ft_ptcl_ctf(p, k, i) * conjg(w%cjoint(p, 2*nk+kk))
                    w%coeffs(p, 3) = w%coeffs(p, 3) + wk * cmplx(0._real32, 2._real32, real32) * cross_term
                end do
            end do
            ! normalised with the current sigma2: the +1 particle self-term
            wsq_now  = self%wsqsums_ptcls(i)
            a_sp     = real(wsq_now * real(2 * nr, real64), real32)
            w%coeffs = w%coeffs / a_sp
            w%coeffs(1, 1) = w%coeffs(1, 1) + cmplx(1._real32, 0._real32, real32)
            call eval_joint_coeffs_at_rotind(self, w%coeffs, rotind_frac, f, grad)
        end associate
    end subroutine gen_raw_euclid_grad_at_angle

    module subroutine shifted_ref_bins( self, iref, iptcl, shift, ct )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: iref, iptcl
        real(real32),        intent(in)    :: shift(2)
        complex(real32),     intent(out)   :: ct(:)
        real(real32) :: wk
        integer      :: ithr, i, ieo, ih, k, k0, kk, p, st
        ct   = cmplx(ieee_value(1._real32, ieee_quiet_nan), 0._real32, real32)
        ithr = 1
        !$ ithr = omp_get_thread_num() + 1
        if( .not. self%l_rings .or. .not. allocated(self%gwork) ) return
        if( ithr > size(self%gwork) ) return
        i = ptcl_slot(self, iptcl)
        if( i < 1 .or. iref < 1 .or. iref > self%nrefs ) return
        ieo = merge(REF_EVEN, REF_ODD, self%iseven(i))
        ih  = merge(1, 2, self%iseven(i))
        k0  = self%kfromto(1)
        associate( w => self%gwork(ithr), np => self%pftsz, nr => self%nrots, nk => self%nk )
            ! FT(S.REF): the shifted ring extended to the full ring, transformed shell by shell
            call gen_shmat4aln(self, ithr, shift)
            do k = self%kfromto(1), self%kfromto(2)
                kk = k - k0 + 1
                w%cmat(1:np, kk)    = w%shmat(:, k) * self%refs_rings(:, k, iref, ieo)
                w%cmat(np+1:nr, kk) = conjg(w%cmat(1:np, kk))
            end do
            call self%gplans(GRAD_C2C1)%fwd_c2c(self%gwork(ithr)%cmat, st)
            if( st /= 0 ) return
            if( self%cc_objfun == OBJFUN_EUCLID )then
                ! sum_k w_k (FT(CTF2) x FT(REF2) - 2 FT(X.CTF) x FT(S.REF)*): the power from the memos, then the
                ! cross term shell by shell
                call ref_power_sums(self, iref, ieo, i, ct)
                do k = self%kfromto(1), self%kfromto(2)
                    kk = k - k0 + 1
                    wk = self%sigma2_wk(k, ih)
                    do p = 1, np + 1
                        ct(p) = ct(p) - wk * (2._real32 * (self%ft_ptcl_ctf(p, k, i) * conjg(w%cmat(p, kk))))
                    end do
                end do
            else
                ! the correlation's cross term sum_k FT(X.CTF) x FT(S.REF)*, in shell order
                ct(1:np+1) = cmplx(0._real32, 0._real32, real32)
                do k = self%kfromto(1), self%kfromto(2)
                    kk = k - k0 + 1
                    do p = 1, np + 1
                        ct(p) = ct(p) + self%ft_ptcl_ctf(p, k, i) * conjg(w%cmat(p, kk))
                    end do
                end do
            endif
        end associate
    end subroutine shifted_ref_bins

    module subroutine load_ref_joint_curv_8( self, iref, iptcl )
        class(polarft_calc), target, intent(inout) :: self
        integer,                     intent(in)    :: iref, iptcl
        complex(real64) :: u, du
        real(real64)    :: w2pi, freq
        integer         :: ithr, i, ieo, k, kk, k0, m, r, st(2)
        if( .not. ready(self, iptcl, ithr, i) ) return
        if( iref < 1 .or. iref > self%nrefs ) return
        ieo = merge(REF_EVEN, REF_ODD, self%iseven(i))
        k0  = self%kfromto(1)
        associate( w => self%gwork(ithr), np => self%pftsz, nr => self%nrots, nk => self%nk )
            w%jc_iref = 0
            w%jc_ieo  = 0
            do k = self%kfromto(1), self%kfromto(2)
                kk = k - k0 + 1
                w%cmat(1:np, kk)    = self%refs_rings(:, k, iref, ieo)
                w%cmat(np+1:nr, kk) = conjg(self%refs_rings(:, k, iref, ieo))
            end do
            call self%gplans(GRAD_C2C1)%fwd_c2c(self%gwork(ithr)%cmat, st(1))
            w2pi = DTWOPI / real(nr, real64)
            do m = 1, nr
                if( m - 1 <= nr / 2 )then
                    freq = real(m - 1, real64)
                else
                    freq = real(m - 1 - nr, real64)
                endif
                do kk = 1, nk
                    du = cmplx(w%cmat(m, kk), kind=real64) * cmplx(0._real64, freq * w2pi, real64)
                    w%cmat(m, kk) = cmplx(conjg(du), kind=real32)
                end do
            end do
            call self%gplans(GRAD_C2C1)%fwd_c2c(self%gwork(ithr)%cmat, st(2))
            if( any(st /= 0) ) return
            do k = self%kfromto(1), self%kfromto(2)
                kk = k - k0 + 1
                do r = 1, np
                    u  = cmplx(self%refs_rings(r, k, iref, ieo), kind=real64)
                    du = conjg(cmplx(w%cmat(r, kk), kind=real64)) / real(nr, real64)
                    w%joint_curv_8(r, k, 1) = real(u * conjg(u), real64)
                    w%joint_curv_8(r, k, 2) = aimag(conjg(u) * du)
                    w%joint_curv_8(r, k, 3) = real(du * conjg(du), real64)
                end do
            end do
            w%jc_iref = iref
            w%jc_ieo  = ieo
        end associate
    end subroutine load_ref_joint_curv_8

    module subroutine gen_joint_curv_at_angle( self, iref, iptcl, shvec, rotind_frac, curv )
        class(polarft_calc), target, intent(inout) :: self
        integer,                     intent(in)    :: iref, iptcl
        real(real64),                intent(in)    :: shvec(2), rotind_frac
        real(real64),                intent(out)   :: curv(3, 3)
        real(real64) :: tau, w2pi, rx, ry, x0, fr, ctf2, ax, ay, phi, t0, t1, t2, ph, wk, gk(6), g(6)
        integer      :: i, ithr, k, ieo, ih, r, i0, p1, p2, a, b
        curv = ieee_value(1._real64, ieee_quiet_nan)
        if( .not. ready(self, iptcl, ithr, i) ) return
        ih  = merge(1, 2, self%iseven(i))
        ieo = merge(REF_EVEN, REF_ODD, self%iseven(i))
        if( self%gwork(ithr)%jc_iref /= iref .or. self%gwork(ithr)%jc_ieo /= ieo ) return
        associate( w => self%gwork(ithr), np => self%pftsz, nr => self%nrots )
            tau  = rotind_frac - 1._real64
            w2pi = DTWOPI / real(nr, real64)
            ! argtransf is (A1 k sin, -A2 k cos) with A = 2 pi/ldim: the phase's ring derivative is (rx (-a_y), ry a_x)
            rx = w2pi * real(self%ldim(2), real64) / real(self%ldim(1), real64)
            ry = w2pi * real(self%ldim(1), real64) / real(self%ldim(2), real64)
            ! d_x = i a_x S REF, d_y = i a_y S REF, d_tau = -S (i phi REF + REF'): (xx, xy, yy, x tau, y tau, tau tau)
            g = 0._real64
            do k = self%kfromto(1), self%kfromto(2)
                gk = 0._real64
                do r = 1, np
                    ! reference ring position r meets the particle at r + tau (CTF period pftsz), linearly interpolated
                    x0   = modulo(real(r - 1, real64) + tau, real(np, real64))
                    i0   = min(int(x0), np - 1)
                    fr   = x0 - real(i0, real64)
                    p1   = i0 + 1
                    p2   = modulo(p1, np) + 1
                    ctf2 = (1._real64 - fr) * real(self%ptcl_ctfs(p1, k, i), real64)**2 + &
                        &fr * real(self%ptcl_ctfs(p2, k, i), real64)**2
                    ax   = self%argtransf(r, k)
                    ay   = self%argtransf(np + r, k)
                    phi  = -rx * ay * shvec(1) + ry * ax * shvec(2)
                    t0   = w%joint_curv_8(r, k, 1)
                    t1   = w%joint_curv_8(r, k, 2)
                    t2   = w%joint_curv_8(r, k, 3)
                    ph   = phi * t0 + t1
                    gk(1) = gk(1) + ctf2 * ax * ax * t0
                    gk(2) = gk(2) + ctf2 * ax * ay * t0
                    gk(3) = gk(3) + ctf2 * ay * ay * t0
                    gk(4) = gk(4) - ctf2 * ax * ph
                    gk(5) = gk(5) - ctf2 * ay * ph
                    gk(6) = gk(6) + ctf2 * (phi * phi * t0 + 2._real64 * phi * t1 + t2)
                end do
                wk = real(self%sigma2_wk(k, ih), real64)
                g  = g + wk * gk
            end do
            ! the Friedel half carries the same products: the full ring is twice the half
            g = 2._real64 * g
            curv(1, 1) = g(1)
            curv(1, 2) = g(2)
            curv(2, 2) = g(3)
            curv(1, 3) = g(4)
            curv(2, 3) = g(5)
            curv(3, 3) = g(6)
            do b = 1, 3
                do a = b + 1, 3
                    curv(a, b) = curv(b, a)
                end do
            end do
            ! the raw loss is (1/(2W)) sum_k w_k sum over the full ring, so its Gauss-Newton matrix is (1/W) J^T W J
            curv = curv / self%wsqsums_ptcls(i)
        end associate
    end subroutine gen_joint_curv_at_angle

    module subroutine load_ref_aln_8( self, iref, iptcl )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: iref, iptcl
        integer :: ithr, i, ieo
        if( .not. ready(self, iptcl, ithr, i) ) return
        if( iref < 1 .or. iref > self%nrefs ) return
        ieo = merge(REF_EVEN, REF_ODD, self%iseven(i))
        self%gwork(ithr)%pft_ref_aln_8 = cmplx(self%refs_rings(:, self%kfromto(1):self%kfromto(2), iref, ieo), &
            &kind=real64)
        self%gwork(ithr)%aln_iref = iref
        self%gwork(ithr)%aln_ieo  = ieo
    end subroutine load_ref_aln_8

    module subroutine gen_shift_curv_for_rot_8_aln( self, iref, iptcl, shvec, irot, f, grad, curv )
        class(polarft_calc), target,   intent(inout) :: self
        integer,                       intent(in)    :: iref, iptcl
        real(real64),                  intent(in)    :: shvec(2)
        integer,                       intent(in)    :: irot
        real(real64),                  intent(out)   :: f, grad(2)
        real(real64),        optional, intent(out)   :: curv(2, 2)
        real(real64) :: ax, ay, amp2, gk(3), g(3), wk, ctf8, fg(3)
        integer      :: ithr, i, ih, k, p, rp
        f    = ieee_value(1._real64, ieee_quiet_nan)
        grad = f
        if( present(curv) ) curv = f
        if( .not. ready(self, iptcl, ithr, i) ) return
        if( irot < 1 .or. irot > self%nrots ) return
        if( self%gwork(ithr)%aln_iref /= iref .or. &
            &self%gwork(ithr)%aln_ieo /= merge(REF_EVEN, REF_ODD, self%iseven(i)) ) return
        ih   = merge(1, 2, self%iseven(i))
        fg   = euclid_residual_grad(self, ithr, i, shvec, irot)
        f    = fg(1) / self%wsqsums_ptcls(i)
        grad = 2._real64 * fg(2:3) / self%wsqsums_ptcls(i)
        if( .not. present(curv) ) return
        ! sum over shells and the rotated ring of a a^T |REF.CTF|^2 (xx, xy, yy); |shift phase| = 1
        g = 0._real64
        do k = self%kfromto(1), self%kfromto(2)
            gk = 0._real64
            do p = 1, self%pftsz
                rp   = ring_partner(self, p, irot)
                ctf8 = real(self%ptcl_ctfs(p, k, i), real64)
                ax   = self%argtransf(rp, k)
                ay   = self%argtransf(self%pftsz + rp, k)
                amp2 = real(self%gwork(ithr)%pft_ref_aln_8(rp, k) * conjg(self%gwork(ithr)%pft_ref_aln_8(rp, k)), &
                    &real64) * ctf8 * ctf8
                gk   = gk + amp2 * [ax * ax, ax * ay, ay * ay]
            end do
            wk = self%sigma2_wk8(k, ih)
            g  = g + wk * gk
        end do
        g = 2._real64 * g / self%wsqsums_ptcls(i)
        curv(1, 1) = g(1)
        curv(1, 2) = g(2)
        curv(2, 1) = g(2)
        curv(2, 2) = g(3)
    end subroutine gen_shift_curv_for_rot_8_aln

    module logical function uses_device( self )
        class(polarft_calc), intent(in) :: self
        uses_device = self%existence .and. self%l_mlx
    end function uses_device

    module subroutine prepare_round( self, rnd )
        class(polarft_calc),    intent(in)    :: self
        type(polar_cont_round), intent(inout) :: rnd
        integer :: n, e, i, nser, nsum, p, irot, ieo, np, nr
        logical :: conj_half
        n  = size(rnd%iptcl)
        np = self%pftsz
        nr = self%nrots
        nser = 0
        nsum = 6
        if( rnd%solve == POLAR_CONT_SOLVES%joint ) nser = 3
        if( rnd%solve == POLAR_CONT_SOLVES%view )then
            nser = 5
            nsum = 15
        endif
        if( allocated(rnd%f) ) deallocate(rnd%f, rnd%g, rnd%c)
        if( allocated(rnd%ient) ) deallocate(rnd%ient, rnd%rval, rnd%coeffs, rnd%sums)
        if( allocated(rnd%rp) ) deallocate(rnd%rp, rnd%sg)
        allocate(rnd%f(n), rnd%g(5, n), rnd%c(5, 5, n), rnd%ient(3, n), rnd%rval(3, n), rnd%coeffs(np + 1, max(nser, 1), n), &
            &rnd%sums(nsum, n))
        if( allocated(rnd%sect) ) deallocate(rnd%sect, rnd%dsect)
        if( rnd%keep_sect .and. rnd%solve == POLAR_CONT_SOLVES%view )then
            allocate(rnd%sect(np, self%nk, n), rnd%dsect(np, self%nk, n, 2))
            rnd%sect  = cmplx(0._real32, 0._real32, real32)
            rnd%dsect = cmplx(0._real32, 0._real32, real32)
        endif
        rnd%f      = ieee_value(1._real64, ieee_quiet_nan)
        rnd%g      = ieee_value(1._real64, ieee_quiet_nan)
        rnd%c      = ieee_value(1._real64, ieee_quiet_nan)
        rnd%ient   = 1_int32
        rnd%rval   = 0._real32
        rnd%coeffs = cmplx(0._real32, 0._real32, real32)
        rnd%sums   = 0._real32
        if( rnd%solve == POLAR_CONT_SOLVES%shift )then
            allocate(rnd%rp(np, n), rnd%sg(np, n))
            rnd%rp = 1_int32
            rnd%sg = 1._real32
        endif
        do e = 1, n
            i = 0
            if( self%existence .and. self%l_rings .and. self%cc_objfun == OBJFUN_EUCLID .and. self%l_weights .and. &
                &self%ptcl_gen_memo == self%ptcl_gen ) i = ptcl_slot(self, rnd%iptcl(e))
            if( i == 0 ) cycle
            ieo = merge(REF_EVEN, REF_ODD, self%iseven(i))
            rnd%ient(1, e) = int(i, int32)
            rnd%ient(2, e) = int((ieo - 1) * self%nrefs + max(1, rnd%iref(e)), int32)
            rnd%ient(3, e) = int(merge(1, 2, self%iseven(i)), int32)
            rnd%rval(1:2, e) = real(rnd%x(1:2, e), real32)
            rnd%rval(3, e)   = real(rnd%x(3, e) - 1._real64, real32)
            rnd%f(e) = 0._real64
            if( rnd%solve /= POLAR_CONT_SOLVES%shift ) cycle
            irot = rnd%irot(e)
            if( irot < 1 .or. irot > nr )then
                rnd%f(e) = ieee_value(1._real64, ieee_quiet_nan)
                cycle
            endif
            do p = 1, np
                rnd%rp(p, e) = int(ring_partner(self, p, irot), int32)
                if( irot <= np )then
                    conj_half = p < irot
                else
                    conj_half = p >= irot - np
                endif
                rnd%sg(p, e) = merge(-1._real32, 1._real32, conj_half)
            end do
        end do
    end subroutine prepare_round

    module subroutine finish_round( self, rnd )
        class(polarft_calc),    intent(in)    :: self
        type(polar_cont_round), intent(inout) :: rnd
        complex(real32) :: coeffs(self%pftsz + 1, 5)
        real(real64)    :: wsq, val, dval, g(15)
        real(real32)    :: a_sp
        integer         :: e, i, a, b, k, nser
        do e = 1, size(rnd%iptcl)
            if( .not. ieee_is_finite(rnd%f(e)) ) cycle
            i   = rnd%ient(1, e)
            wsq = self%wsqsums_ptcls(i)
            if( rnd%solve == POLAR_CONT_SOLVES%shift )then
                rnd%f(e)       = real(rnd%sums(1, e), real64) / wsq
                rnd%g(1:2, e)  = 2._real64 * real(rnd%sums(2:3, e), real64) / wsq
                if( rnd%want_curv )then
                    g(1:3) = 2._real64 * real(rnd%sums(4:6, e), real64) / wsq
                    rnd%c(1, 1, e) = g(1)
                    rnd%c(1, 2, e) = g(2)
                    rnd%c(2, 1, e) = g(2)
                    rnd%c(2, 2, e) = g(3)
                endif
                cycle
            endif
            nser  = merge(5, 3, rnd%solve == POLAR_CONT_SOLVES%view)
            a_sp  = real(wsq * real(2 * self%nrots, real64), real32)
            coeffs(:, 1:nser) = rnd%coeffs(:, 1:nser, e) / a_sp
            coeffs(1, 1) = coeffs(1, 1) + cmplx(1._real32, 0._real32, real32)
            call eval_joint_coeffs_at_rotind(self, coeffs(:, 1:3), rnd%x(3, e), rnd%f(e), rnd%g(1:3, e))
            do a = 1, nser - 3
                call eval_series_at_rotind(self, coeffs(:, 3 + a), rnd%x(3, e), val, dval)
                rnd%g(3 + a, e) = val
            end do
            if( .not. rnd%want_curv ) cycle
            if( rnd%solve == POLAR_CONT_SOLVES%joint )then
                g(1:6) = 2._real64 * real(rnd%sums(1:6, e), real64) / wsq
                rnd%c(1, 1, e) = g(1)
                rnd%c(1, 2, e) = g(2)
                rnd%c(2, 2, e) = g(3)
                rnd%c(1, 3, e) = g(4)
                rnd%c(2, 3, e) = g(5)
                rnd%c(3, 3, e) = g(6)
                do b = 1, 3
                    do a = b + 1, 3
                        rnd%c(a, b, e) = rnd%c(b, a, e)
                    end do
                end do
            else
                g = 2._real64 * real(rnd%sums(1:15, e), real64) / wsq
                k = 0
                do b = 1, 5
                    do a = 1, b
                        k = k + 1
                        rnd%c(a, b, e) = g(k)
                        rnd%c(b, a, e) = g(k)
                    end do
                end do
            endif
        end do
    end subroutine finish_round

    module subroutine eval_round( self, rnd, cws )
        class(polarft_calc),          intent(inout) :: self
        type(polar_cont_round),       intent(inout) :: rnd
        class(device_work), optional, intent(inout) :: cws
        integer :: status
        call prepare_round(self, rnd)
        self%msg = ''
        if( .not. self%l_mlx )then
            self%msg = 'polarft_calc%eval_round: refused: the calculator is on the host backend'
        else if( rnd%solve == POLAR_CONT_SOLVES%view .and. .not. present(cws) )then
            self%msg = 'polarft_calc%eval_round: refused: the view solve needs the Cartesian calculator''s device state'
        else if( rnd%solve == POLAR_CONT_SOLVES%view .and. .not. allocated(rnd%rows) )then
            self%msg = 'polarft_calc%eval_round: refused: the view solve needs its frames'
        endif
        if( len(self%msg) == 0 )then
            if( present(cws) )then
                call eval_round_mlx(self, rnd, cws, status)
            else
                call eval_round_mlx(self, rnd, status=status)
            endif
            if( status /= 0 .and. len(self%msg) == 0 ) self%msg = 'polarft_calc%eval_round: the device round failed'
        endif
        if( len(self%msg) > 0 )then
            rnd%f = ieee_value(1._real64, ieee_quiet_nan)
            return
        endif
        call finish_round(self, rnd)
    end subroutine eval_round

    ! ---- helpers ---------------------------------------------------------------------------------------------------

    ! whether particle iptcl may be evaluated by the calling thread: the work exists and holds the thread, the particle
    ! is in the batch, its memos are those of its section and the current weights, the objective is Euclidean
    logical function ready( self, iptcl, ithr, i ) result(ok)
        class(polarft_calc), intent(in)  :: self
        integer,             intent(in)  :: iptcl
        integer,             intent(out) :: ithr, i
        ok   = .false.
        ithr = 1
        !$ ithr = omp_get_thread_num() + 1
        i    = 0
        if( .not. self%existence .or. .not. self%l_rings ) return
        if( .not. allocated(self%gwork) ) return
        if( ithr > size(self%gwork) ) return
        if( self%cc_objfun /= OBJFUN_EUCLID .or. .not. self%l_weights ) return
        if( self%ptcl_gen_memo /= self%ptcl_gen ) return
        i  = ptcl_slot(self, iptcl)
        ok = i > 0
    end function ready

    ! the outputs of a refused supplied-section evaluation: NaN
    subroutine refuse_terms( f, grad, curv )
        real(real64),           intent(out) :: f, grad(5)
        real(real64), optional, intent(out) :: curv(5, 5)
        f    = ieee_value(1._real64, ieee_quiet_nan)
        grad = f
        if( present(curv) ) curv = f
    end subroutine refuse_terms

    ! the shift matrix in single precision on the searched shells, from the double precision one (de Moivre's)
    subroutine gen_shmat4aln( self, ithr, shift )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: ithr
        real(real32),        intent(in)    :: shift(2)
        call gen_shmat4aln_8(self, ithr, real(shift, real64))
        self%gwork(ithr)%shmat = cmplx(self%gwork(ithr)%shmat_8, kind=real32)
    end subroutine gen_shmat4aln

    ! the shift matrix in double precision by de Moivre's formula: shell one's phase per sample, the first searched
    ! shell's directly, each further shell the previous one's times shell one's
    subroutine gen_shmat4aln_8( self, ithr, shift_8 )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: ithr
        real(real64),        intent(in)    :: shift_8(2)
        real(real64) :: rarg
        integer      :: k, p
        associate( w => self%gwork(ithr), np => self%pftsz )
            do p = 1, np
                rarg = self%argtransf_shellone(p) * shift_8(1)
                rarg = rarg + self%argtransf_shellone(np + p) * shift_8(2)
                w%shvec(p) = cmplx(cos(rarg), sin(rarg), real64)
            end do
            k = self%kfromto(1)
            do p = 1, np
                rarg = self%argtransf(p, k) * shift_8(1)
                rarg = rarg + self%argtransf(np + p, k) * shift_8(2)
                w%shmat_8(p, k) = cmplx(cos(rarg), sin(rarg), real64)
            end do
            do k = self%kfromto(1) + 1, self%kfromto(2)
                do p = 1, np
                    w%shmat_8(p, k) = w%shmat_8(p, k - 1) * w%shvec(p)
                end do
            end do
        end associate
    end subroutine gen_shmat4aln_8

    ! acc(p) = sum over shells of conj(the reference's power term) times the particle's weighted CTF**2 term, bin by bin
    subroutine ref_power_sums( self, iref, ieo, i, acc )
        class(polarft_calc), intent(in)  :: self
        integer,             intent(in)  :: iref, ieo, i
        complex(real32),     intent(out) :: acc(:)
        integer :: p, kk
        do p = 1, self%pftsz + 1
            acc(p) = cmplx(0._real32, 0._real32, real32)
            do kk = 1, self%nk
                acc(p) = acc(p) + conjg(self%ft_ref_terms(kk, p, iref, ieo)) * self%ft_ptcl_wterms(kk, p, i)
            end do
        end do
    end subroutine ref_power_sums

    ! the series' objective and its gradient in the two shifts and the rotation index at rotind_frac: the real
    ! signal's coefficients 0 .. pftsz, the Nyquist one counted once and only when it is not zero
    subroutine eval_joint_coeffs_at_rotind( self, coeffs, rotind_frac, f, grad )
        class(polarft_calc), intent(in)  :: self
        complex(real32),     intent(in)  :: coeffs(:,:)
        real(real64),        intent(in)  :: rotind_frac
        real(real64),        intent(out) :: f, grad(3)
        complex(real64) :: phase_factor, z
        real(real64)    :: phase, dphase, frequency
        integer         :: m, component
        phase   = DTWOPI * (rotind_frac - 1._real64) / real(self%nrots, real64)
        dphase  = DTWOPI / real(self%nrots, real64)
        f       = real(coeffs(1, 1), real64)
        grad(1) = real(coeffs(1, 2), real64)
        grad(2) = real(coeffs(1, 3), real64)
        grad(3) = 0._real64
        do m = 1, self%pftsz - 1
            frequency    = real(m, real64) * dphase
            phase_factor = exp(cmplx(0._real64, real(m, real64) * phase, real64))
            z       = cmplx(real(coeffs(m+1, 1), real64), aimag(coeffs(m+1, 1)), real64) * phase_factor
            f       = f + 2._real64 * real(z, real64)
            grad(3) = grad(3) - 2._real64 * frequency * aimag(z)
            do component = 1, 2
                z = cmplx(real(coeffs(m+1, component+1), real64), aimag(coeffs(m+1, component+1)), real64) * phase_factor
                grad(component) = grad(component) + 2._real64 * real(z, real64)
            end do
        end do
        m = self%pftsz
        if( abs(coeffs(m+1, 1)) > 0._real32 .or. abs(coeffs(m+1, 2)) > 0._real32 .or. abs(coeffs(m+1, 3)) > 0._real32 )then
            frequency    = real(m, real64) * dphase
            phase_factor = exp(cmplx(0._real64, real(m, real64) * phase, real64))
            z       = cmplx(real(coeffs(m+1, 1), real64), aimag(coeffs(m+1, 1)), real64) * phase_factor
            f       = f + real(z, real64)
            grad(3) = grad(3) - frequency * aimag(z)
            do component = 1, 2
                z = cmplx(real(coeffs(m+1, component+1), real64), aimag(coeffs(m+1, component+1)), real64) * phase_factor
                grad(component) = grad(component) + real(z, real64)
            end do
        endif
    end subroutine eval_joint_coeffs_at_rotind

    ! one series' value and its derivative in the rotation index at rotind_frac
    subroutine eval_series_at_rotind( self, coeffs, rotind_frac, val, dval )
        class(polarft_calc), intent(in)  :: self
        complex(real32),     intent(in)  :: coeffs(:)
        real(real64),        intent(in)  :: rotind_frac
        real(real64),        intent(out) :: val, dval
        complex(real64) :: phase_factor, z
        real(real64)    :: phase, dphase, frequency
        integer         :: m
        phase  = DTWOPI * (rotind_frac - 1._real64) / real(self%nrots, real64)
        dphase = DTWOPI / real(self%nrots, real64)
        val    = real(coeffs(1), real64)
        dval   = 0._real64
        do m = 1, self%pftsz - 1
            frequency    = real(m, real64) * dphase
            phase_factor = exp(cmplx(0._real64, real(m, real64) * phase, real64))
            z    = cmplx(real(coeffs(m+1), real64), aimag(coeffs(m+1)), real64) * phase_factor
            val  = val + 2._real64 * real(z, real64)
            dval = dval - 2._real64 * frequency * aimag(z)
        end do
        m = self%pftsz
        frequency    = real(m, real64) * dphase
        phase_factor = exp(cmplx(0._real64, real(m, real64) * phase, real64))
        z    = cmplx(real(coeffs(m+1), real64), aimag(coeffs(m+1)), real64) * phase_factor
        val  = val + real(z, real64)
        dval = dval - frequency * aimag(z)
    end subroutine eval_series_at_rotind

    ! the reference ring index paired with particle ring index p at grid rotation irot (as the shift evaluators pair them)
    pure integer function ring_partner( self, p, irot ) result(rp)
        class(polarft_calc), intent(in) :: self
        integer,             intent(in) :: p, irot
        if( irot <= self%pftsz )then
            if( p < irot )then
                rp = p + self%pftsz - irot + 1
            else
                rp = p - irot + 1
            endif
        else
            if( p <= irot - self%pftsz - 1 )then
                rp = p + self%nrots - irot + 1
            else
                rp = p - irot + self%pftsz + 1
            endif
        endif
    end function ring_partner

    ! SIMPLE's residual sum of the shift search at grid rotation irot and shift shvec: (the weighted |Rot(Shift(REF))
    ! CTF - PTCL|**2, its two shift derivatives' sums) over the shells and the particle's half ring, in double precision
    function euclid_residual_grad( self, ithr, i, shvec, irot ) result(fg)
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: ithr, i, irot
        real(real64),        intent(in)    :: shvec(2)
        real(real64)    :: fg(3), fk, wk, gkx, gky
        complex(real64) :: crefctf, cdiff, cg
        integer         :: k, p, rp, ih
        ih = merge(1, 2, self%iseven(i))
        fg = 0._real64
        call gen_shmat4aln_8(self, ithr, shvec)
        associate( w => self%gwork(ithr), np => self%pftsz, nr => self%nrots )
            if( irot <= np )then
                do k = self%kfromto(1), self%kfromto(2)
                    fk = 0._real64
                    gkx = 0._real64
                    gky = 0._real64
                    do p = 1, irot - 1
                        rp      = p + np - irot + 1
                        crefctf = conjg(w%pft_ref_aln_8(rp, k) * w%shmat_8(rp, k)) * real(self%ptcl_ctfs(p, k, i), real64)
                        cdiff   = crefctf - cmplx(self%ptcl_rings(p, k, i), kind=real64)
                        fk      = fk + real(cdiff * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, -self%argtransf(rp, k), real64) * crefctf
                        gkx     = gkx + real(cg * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, -self%argtransf(np + rp, k), real64) * crefctf
                        gky     = gky + real(cg * conjg(cdiff), real64)
                    end do
                    do p = irot, np
                        rp      = p - irot + 1
                        crefctf = w%pft_ref_aln_8(rp, k) * w%shmat_8(rp, k) * real(self%ptcl_ctfs(p, k, i), real64)
                        cdiff   = crefctf - cmplx(self%ptcl_rings(p, k, i), kind=real64)
                        fk      = fk + real(cdiff * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, self%argtransf(rp, k), real64) * crefctf
                        gkx     = gkx + real(cg * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, self%argtransf(np + rp, k), real64) * crefctf
                        gky     = gky + real(cg * conjg(cdiff), real64)
                    end do
                    wk = self%sigma2_wk8(k, ih)
                    fg = fg + wk * [fk, gkx, gky]
                end do
            else
                do k = self%kfromto(1), self%kfromto(2)
                    fk = 0._real64
                    gkx = 0._real64
                    gky = 0._real64
                    do p = 1, irot - np - 1
                        rp      = p + nr - irot + 1
                        crefctf = w%pft_ref_aln_8(rp, k) * w%shmat_8(rp, k) * real(self%ptcl_ctfs(p, k, i), real64)
                        cdiff   = crefctf - cmplx(self%ptcl_rings(p, k, i), kind=real64)
                        fk      = fk + real(cdiff * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, self%argtransf(rp, k), real64) * crefctf
                        gkx     = gkx + real(cg * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, self%argtransf(np + rp, k), real64) * crefctf
                        gky     = gky + real(cg * conjg(cdiff), real64)
                    end do
                    do p = irot - np, np
                        rp      = p - irot + np + 1
                        crefctf = conjg(w%pft_ref_aln_8(rp, k) * w%shmat_8(rp, k)) * real(self%ptcl_ctfs(p, k, i), real64)
                        cdiff   = crefctf - cmplx(self%ptcl_rings(p, k, i), kind=real64)
                        fk      = fk + real(cdiff * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, -self%argtransf(rp, k), real64) * crefctf
                        gkx     = gkx + real(cg * conjg(cdiff), real64)
                        cg      = cmplx(0._real64, -self%argtransf(np + rp, k), real64) * crefctf
                        gky     = gky + real(cg * conjg(cdiff), real64)
                    end do
                    wk = self%sigma2_wk8(k, ih)
                    fg = fg + wk * [fk, gkx, gky]
                end do
            endif
        end associate
    end function euclid_residual_grad

end submodule mlxf_toy_polarft_grad
