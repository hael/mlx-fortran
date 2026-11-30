!@descr: the toy polar calculator's continuous evaluators (host): SIMPLE's Euclidean losses at a shift and a fractional rotation (a supplied section, a reference, a grid rotation) with their gradients and Gauss-Newton matrices
! SIMPLE's procedures in its order and precision: the shifted ring and its two shift columns (and the section's tilt
! columns) extended to the full ring and transformed by FFTW in single precision, their products with the particle's
! memos summed over shells into series of pftsz + 1 coefficients, the series evaluated at the fractional rotation in
! double precision; the matrices by their direct sums in double precision. Each thread works in its own buffers (one
! solve a thread); a refused evaluation returns NaN and writes nothing shared, since a team calls these.
submodule (mlxf_toy_polarft_calc) mlxf_toy_polarft_grad
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan
!$ use omp_lib,     only: omp_get_thread_num
use mlxf_test_fftw, only: fftw_available, fftw_alloc_cbuf, fftw_alloc_rbuf, fftw_free_cbuf, fftw_free_rbuf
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
        real(real32)                  :: dang, ang
        real(real64)                  :: a(2)
        integer                       :: ithr, irot, k, st(4)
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
        self%l_rings = .false.
    end subroutine kill_grad_work

    module subroutine gen_sect_euclid_grad_at_angle( self, iptcl, sect, dsect, shvec, rotind_frac, f, grad, curv )
        class(polarft_calc),    target, intent(inout) :: self
        integer,                intent(in)            :: iptcl
        complex(real32),        intent(in)            :: sect(self%pftsz, self%kfromto(1):self%kfromto(2))
        complex(real32),        intent(in)            :: dsect(self%pftsz, self%kfromto(1):self%kfromto(2), 2)
        real(real64),           intent(in)            :: shvec(2), rotind_frac
        real(real64),           intent(out)           :: f, grad(5)
        real(real64), optional, intent(out)           :: curv(5, 5)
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
        integer,             intent(in)            :: iref, iptcl
        real(real64),        intent(in)            :: shvec(2), rotind_frac
        real(real64),        intent(out)           :: f, grad(3)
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

    module subroutine load_ref_joint_curv_8( self, iref, iptcl )
        class(polarft_calc), target, intent(inout) :: self
        integer,             intent(in)            :: iref, iptcl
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
        integer,             intent(in)            :: iref, iptcl
        real(real64),        intent(in)            :: shvec(2), rotind_frac
        real(real64),        intent(out)           :: curv(3, 3)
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
        class(polarft_calc),    target, intent(inout) :: self
        integer,                intent(in)            :: iref, iptcl
        real(real64),           intent(in)            :: shvec(2)
        integer,                intent(in)            :: irot
        real(real64),           intent(out)           :: f, grad(2)
        real(real64), optional, intent(out)           :: curv(2, 2)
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
