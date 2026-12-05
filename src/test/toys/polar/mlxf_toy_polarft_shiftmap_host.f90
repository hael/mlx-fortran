!@descr: the toy polar calculator's shift maps on the host: SIMPLE's construction of a pair's map over every rotation, its mode, width and evidence, under the team
! SIMPLE's gen_shiftmap_kernel and shiftmap_draw for the greedy cell, in their precisions: the shell sums of every
! order in single precision (the reference's full-ring spectrum shifted by the order against the particle's), Bessel
! weighted per radius; the orders folded onto the directions as the Hermitian half; one batched inverse real 2D
! transform per pair; the log mass with the shared energy removed, the two-pass mode, the width about the physical
! mode by compensated row sums added in double, the evidence. A pair a thread, each in its own work.
submodule (mlxf_toy_polarft_calc) mlxf_toy_polarft_shiftmap_host
!$ use omp_lib,     only: omp_get_thread_num
use mlxf_test_defs, only: POLAR_BESSEL_JTOL, POLAR_MAP_LOG_CUT
use mlxf_test_fftw, only: fftw_alloc_cbuf, fftw_alloc_rbuf, fftw_free_cbuf, fftw_free_rbuf
implicit none

real(real64), parameter :: DTWOPI = 2._real64 * acos(-1._real64)

! one thread's work of a block's pairs: the full-ring spectra (nrots, band) of the reference and of the particle and
! their product, the order sums (nrots, 0:nmax, nrho), the folded orders (nrots, 0:nalpha-1), the Hermitian halves
! and the map (FFTW's buffers, a radius's plane after another), the log masses (nalpha, nrots, nrho), a row's
! weights and offsets, the reference's weighted power per rotation, the loss's offset and scale per rotation, each
! rotation's largest cross term and row loss, the smallest row loss, and the stages' seconds
type :: host_map_work
    complex(real32),          allocatable :: rhat(:,:), yhat(:,:), prod(:,:), gsum(:,:,:), gfold(:,:)
    complex(real32), pointer, contiguous  :: ghalf(:,:) => null()
    real(real32),    pointer, contiguous  :: gout(:,:)  => null()
    real(real32),             allocatable :: lw(:,:,:), rw(:), dx(:), dy(:), crossbase(:)
    real(real64),             allocatable :: refpow(:), offs(:), scal(:), row_loss(:)
    real(real64)                          :: common_loss = 0._real64
    real(real64)                          :: secs(3)     = 0._real64
end type host_map_work

contains

    module subroutine new_shiftmap_host( self, spec )
        class(polarft_calc),    intent(inout) :: self
        type(polarft_map_spec), intent(in)    :: spec
        character(len=:), allocatable :: msg
        real(real64),     allocatable :: area(:)
        real(real64)                  :: alpha
        integer                       :: im, nrho, ir, k, j, m, r
        im = spec%imap
        call kill_shiftmap_host(self, im)
        nrho = size(spec%rho)
        if( nrho > 1 )then
            if( any(spec%rho(2:) <= spec%rho(:nrho-1)) )then
                self%msg = 'polarft_calc%new_shiftmap: refused: the radii ascend strictly'
                return
            endif
        endif
        if( any(spec%rho < 0._real64) .or. spec%nalpha < 1 )then
            self%msg = 'polarft_calc%new_shiftmap: refused: the radii are not negative and there is a direction'
            return
        endif
        associate( hm => self%hmaps(im) )
            hm%kstop = spec%kstop
            allocate(hm%nharm(nrho))
            do ir = 1, nrho
                hm%nharm(ir) = harmonic_order(DTWOPI * real(spec%kstop, real64) * spec%rho(ir) / real(spec%box, real64))
            end do
            hm%nmax = maxval(hm%nharm)
            allocate(hm%jn(0:hm%nmax, spec%kfrom:spec%kstop, nrho))
            do ir = 1, nrho
                do k = spec%kfrom, spec%kstop
                    hm%jn(:, k, ir) = bessel_jn(0, hm%nmax, DTWOPI * real(k, real64) * spec%rho(ir) / &
                        &real(spec%box, real64))
                end do
            end do
            area       = cell_areas(spec%rho, spec%nalpha)
            hm%logarea = log(area)
            allocate(hm%xy(2, spec%nalpha, nrho))
            do ir = 1, nrho
                do j = 1, spec%nalpha
                    alpha            = real(j - 1, real64) * DTWOPI / real(spec%nalpha, real64)
                    hm%xy(:, j, ir) = spec%rho(ir) * [cos(alpha), sin(alpha)]
                end do
            end do
            ! the factors of the inverse real ring transform of the reference's power (bins 0 .. pftsz)
            allocate(hm%ring_c(0:self%pftsz, self%nrots), hm%ring_s(0:self%pftsz, self%nrots))
            do r = 1, self%nrots
                do m = 0, self%pftsz
                    alpha              = DTWOPI * real(m, real64) * real(r - 1, real64) / real(self%nrots, real64)
                    hm%ring_c(m, r) = cos(alpha)
                    hm%ring_s(m, r) = sin(alpha)
                end do
            end do
            call hm%plan%new_c2r_2d([spec%nalpha, self%nrots, nrho], msg)
        end associate
        if( len(msg) > 0 )then
            call kill_shiftmap_host(self, im)
            self%msg = 'polarft_calc%new_shiftmap: refused: '//msg
        endif
    end subroutine new_shiftmap_host

    module subroutine kill_shiftmap_host( self, imap )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: imap
        integer :: im, i0, i1
        i0 = imap
        i1 = imap
        if( imap == 0 )then
            i0 = 1
            i1 = NSHIFTMAPS
        endif
        do im = i0, i1
            associate( hm => self%hmaps(im) )
                if( allocated(hm%nharm) ) deallocate(hm%nharm)
                if( allocated(hm%logarea) ) deallocate(hm%logarea)
                if( allocated(hm%jn) ) deallocate(hm%jn)
                if( allocated(hm%xy) ) deallocate(hm%xy)
                if( allocated(hm%ring_c) ) deallocate(hm%ring_c, hm%ring_s)
                call hm%plan%kill()
                hm%kstop = 0
                hm%nmax  = 0
            end associate
        end do
    end subroutine kill_shiftmap_host

    module subroutine shiftmap_mode_host( self, mblk, res )
        class(polarft_calc),     intent(inout) :: self
        type(polarft_map_block), intent(in)    :: mblk
        type(polar_map_results), intent(out)   :: res
        type(host_map_work), allocatable :: wk(:)
        real(real32),        allocatable :: wj(:,:,:)
        real(real64)                     :: lse_prior, lmax, s, l
        integer                          :: im, nb, ncand, np, nrots, nalpha, nrho, nmax, k1, k2, k0, ieo, jr
        integer                          :: n, k, nthr, ithr, ipair, st(2)
        im     = mblk%imap
        nb     = size(mblk%islots)
        ncand  = size(mblk%cands, 1)
        np     = ncand * nb
        nrots  = self%nrots
        nalpha = self%map_grid(im)%nalpha
        nrho   = size(self%map_grid(im)%rho)
        nmax   = self%hmaps(im)%nmax
        k0     = self%kfromto(1)
        k1     = self%kfromto(1)
        k2     = self%hmaps(im)%kstop
        ieo    = self%sm_ieo
        nthr   = max(1, self%nthr)
        if( .not. allocated(self%hmaps(im)%jn) )then
            self%msg = 'polarft_calc%shiftmap_mode: refused: no host map (new_shiftmap)'
            return
        endif
        if( any(.not. (mblk%ptclpow > 0._real64)) )then
            self%msg = 'polarft_calc%shiftmap_mode: refused: a particle''s weighted square sum is not positive'
            return
        endif
        ! the Bessel-weighted shell weights of the pairs' half, single precision (SIMPLE's shell_weights)
        allocate(wj(k1:k2, nrho, 0:nmax))
        wj = 0._real32
        do n = 0, nmax
            do jr = 1, nrho
                if( n > self%hmaps(im)%nharm(jr) ) cycle
                do k = k1, k2
                    wj(k, jr, n) = real(self%sigma2_wk8(k, ieo) * self%hmaps(im)%jn(n, k, jr), real32)
                end do
            end do
        end do
        ! the prior's log normaliser over every cell (SIMPLE's shiftmap_prior)
        lmax = -huge(lmax)
        do jr = 1, nrho
            lmax = max(lmax, -mblk%prior_w * self%map_grid(im)%rho(jr)**2 + self%hmaps(im)%logarea(jr))
        end do
        s = 0._real64
        do jr = 1, nrho
            l = -mblk%prior_w * self%map_grid(im)%rho(jr)**2 + self%hmaps(im)%logarea(jr) - lmax
            if( l > POLAR_MAP_LOG_CUT ) s = s + real(nrots, real64) * real(nalpha, real64) * exp(l)
        end do
        lse_prior = lmax + log(s)
        allocate(res%loss(ncand, nb), res%sdev(ncand, nb), res%irot(ncand, nb), res%irho(ncand, nb), &
            &res%ialpha(ncand, nb), res%shifts(2, ncand, nb))
        res%sdev = -1._real32
        if( mblk%evidence ) allocate(res%logz(ncand, nb))
        if( mblk%maps ) allocate(res%maps(nalpha, nrots, nrho, ncand, nb))
        ! each thread's work, made before the team's region
        allocate(wk(nthr))
        do ithr = 1, nthr
            allocate(wk(ithr)%rhat(nrots, k1:k2), wk(ithr)%yhat(nrots, k1:k2), wk(ithr)%prod(nrots, k1:k2), &
                &wk(ithr)%gsum(nrots, 0:nmax, nrho), wk(ithr)%gfold(nrots, 0:nalpha-1), wk(ithr)%lw(nalpha, nrots, nrho), &
                &wk(ithr)%rw(nalpha), wk(ithr)%dx(nalpha), wk(ithr)%dy(nalpha), wk(ithr)%refpow(nrots), &
                &wk(ithr)%offs(nrots), wk(ithr)%scal(nrots), wk(ithr)%row_loss(nrots), wk(ithr)%crossbase(nrots))
            call fftw_alloc_cbuf(wk(ithr)%ghalf, nalpha / 2 + 1, nrots * nrho, st(1))
            call fftw_alloc_rbuf(wk(ithr)%gout, nalpha, nrots * nrho, st(2))
            if( any(st /= 0) )then
                self%msg = 'polarft_calc%shiftmap_mode: refused: FFTW allocated no buffer'
                call free_work
                return
            endif
        end do
        !$omp parallel do num_threads(nthr) default(shared) private(ipair, ithr) schedule(dynamic) proc_bind(close)
        do ipair = 1, np
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            call construct(ipair, wk(ithr))
            call reduce(ipair, wk(ithr))
        end do
        !$omp end parallel do
        do ithr = 1, nthr
            self%hmap_s(1:3) = self%hmap_s(1:3) + wk(ithr)%secs
        end do
        call free_work

      contains

        ! SIMPLE's gen_shiftmap_kernel of pair p into the work: the reference's weighted power under the rotated CTF,
        ! the full-ring spectra, the order sums, the folded Hermitian halves and the batched 2D transform
        subroutine construct( p, w )
            integer,             intent(in)    :: p
            type(host_map_work), intent(inout) :: w
            complex(real32) :: acc(0:self%pftsz)
            real(real64)    :: t0, x
            integer         :: c, b, i, iref, kk, kr, m, nn, nwrap, irho, nh, jn, sgn, r, status
            t0   = clock_s()
            c    = mod(p - 1, ncand) + 1
            b    = (p - 1) / ncand + 1
            i    = mblk%islots(b)
            iref = mblk%cands(c, b)
            ! the weighted reference power: sum_k w_k FT(CTF2) FT(REF2) over the band, back-transformed, over 2 nrots
            do m = 0, self%pftsz
                acc(m) = cmplx(0._real32, 0._real32, real32)
                do kk = k1 - k0 + 1, k2 - k0 + 1
                    acc(m) = acc(m) + conjg(self%ft_ref_terms(kk, m + 1, iref, ieo)) * self%ft_ptcl_wterms(kk, m + 1, i)
                end do
            end do
            do r = 1, nrots
                x = real(real(acc(0)), real64) + real(real(acc(self%pftsz)), real64) * self%hmaps(im)%ring_c(self%pftsz, r)
                do m = 1, self%pftsz - 1
                    x = x + 2._real64 * (real(real(acc(m)), real64) * self%hmaps(im)%ring_c(m, r) - &
                        &real(aimag(acc(m)), real64) * self%hmaps(im)%ring_s(m, r))
                end do
                w%refpow(r) = x / real(2 * nrots, real64)
            end do
            ! the full-ring spectra from the memoised half spectra: F[nrots - m] = (-1)^m conj(F[m])
            do kk = k1, k2
                kr = self%nk + kk - k0 + 1
                do m = 1, self%pftsz + 1
                    w%rhat(m, kk) = self%ft_ref_terms(kr, m, iref, ieo)
                end do
                w%yhat(1:self%pftsz+1, kk) = conjg(self%ft_ptcl_ctf(:, kk, i))
                do m = 1, self%pftsz - 1
                    sgn = 1 - 2 * mod(m, 2)
                    w%rhat(nrots-m+1, kk) = real(sgn, real32) * conjg(self%ft_ref_terms(kr, m + 1, iref, ieo))
                    w%yhat(nrots-m+1, kk) = real(sgn, real32) * self%ft_ptcl_ctf(m + 1, kk, i)
                end do
            end do
            ! the shell sums of every order: R^[m-n] conj(Y^[m]), weighted over the shells for the radii keeping it
            w%gsum = cmplx(0._real32, 0._real32, real32)
            do nn = 0, nmax
                nwrap = modulo(nn, nrots)
                if( nwrap == 0 )then
                    w%prod = w%rhat * w%yhat
                else
                    w%prod(1:nwrap, :)       = w%rhat(nrots-nwrap+1:nrots, :) * w%yhat(1:nwrap, :)
                    w%prod(nwrap+1:nrots, :) = w%rhat(1:nrots-nwrap, :) * w%yhat(nwrap+1:nrots, :)
                endif
                do irho = 1, nrho
                    if( nn > self%hmaps(im)%nharm(irho) ) cycle
                    do kk = k1, k2
                        w%gsum(:, nn, irho) = w%gsum(:, nn, irho) + w%prod(:, kk) * wj(kk, irho, nn)
                    end do
                end do
            end do
            ! the orders onto the directions (folded modulo nalpha, a_0 with a half) as the conjugate Hermitian half
            do irho = 1, nrho
                nh = self%hmaps(im)%nharm(irho)
                if( nh < nalpha )then
                    call hermitian_half(nalpha, 0.5_real32, w%gsum(:, 0:nh, irho), &
                        &w%ghalf(:, (irho - 1) * nrots + 1:irho * nrots))
                else
                    w%gfold(:, 0)          = 0.5_real32 * w%gsum(:, 0, irho)
                    w%gfold(:, 1:nalpha-1) = w%gsum(:, 1:nalpha-1, irho)
                    do nn = nalpha, nh
                        jn = mod(nn, nalpha)
                        w%gfold(:, jn) = w%gfold(:, jn) + w%gsum(:, nn, irho)
                    end do
                    call hermitian_half(nalpha, 1._real32, w%gfold, w%ghalf(:, (irho - 1) * nrots + 1:irho * nrots))
                endif
            end do
            call self%hmaps(im)%plan%c2r_2d(w%ghalf, w%gout, status)
            if( status /= 0 ) w%gout = huge(1._real32)
            w%secs(1) = w%secs(1) + (clock_s() - t0)
        end subroutine construct

        ! SIMPLE's shiftmap_draw of pair p for the greedy cell: the log mass, the two-pass mode and its loss, the width
        ! at the physical temperature about the physical mode unless the cutoff skips it, the evidence, the map
        subroutine reduce( p, w )
            integer,             intent(in)    :: p
            type(host_map_work), intent(inout) :: w
            real(real64) :: temp, tphys, t0, t1, w0, w2, mean(2), ss, rho
            real(real32) :: mring, mmax, lmax_phys, ring_phys, ring_prior, scale
            real(real32) :: physical_ring_max, rotmat(2, 2), origin(2), local_origin(2), row_moment(2), loss
            integer      :: c, b, ir, ro, j, irm, irp, loc(2), imax(3), ipk(2)
            logical      :: l_width
            t0    = clock_s()
            c     = mod(p - 1, ncand) + 1
            b     = (p - 1) / ncand + 1
            temp  = real(mblk%temps(c, b), real64)
            tphys = temp
            l_width = mblk%widths
            if( l_width ) tphys = real(mblk%temps_phys(c, b), real64)
            w%offs = 1._real64 + w%refpow / mblk%ptclpow(b)
            w%scal = -2._real64 / (real(nrots, real64) * mblk%ptclpow(b))
            ! the shared energies removed before rounding: both remaining data terms are non-negative differences
            do ro = 1, nrots
                w%crossbase(ro) = -huge(1._real32)
                do ir = 1, nrho
                    w%crossbase(ro) = max(w%crossbase(ro), maxval(w%gout(:, (ir - 1) * nrots + ro)))
                end do
                w%row_loss(ro) = w%offs(ro) + w%scal(ro) * real(w%crossbase(ro), real64)
            end do
            w%common_loss = minval(w%row_loss)
            call log_mass(w, temp)
            ! the two passes: each radius's largest log mass, the first radius holding the largest; and the physical
            ! map's, an increasing affine image of the tempered one on each radius
            mmax      = -huge(mmax)
            irm       = 1
            lmax_phys = -huge(lmax_phys)
            irp       = 1
            physical_ring_max = -huge(physical_ring_max)
            scale = 1._real32
            if( l_width .and. temp > 0._real64 ) scale = real(tphys / temp, real32)
            do ir = 1, nrho
                mring = maxval(w%lw(:, :, ir))
                if( mring > mmax )then
                    mmax = mring
                    irm  = ir
                endif
                if( l_width )then
                    rho        = self%map_grid(im)%rho(ir)
                    ring_prior = real(self%hmaps(im)%logarea(ir) - mblk%prior_w * rho * rho, real32)
                    ring_phys  = scale * (mring - ring_prior) + ring_prior
                    if( ring_phys > lmax_phys )then
                        lmax_phys = ring_phys
                        irp       = ir
                        physical_ring_max = mring
                    endif
                endif
            end do
            loc  = maxloc(w%lw(:, :, irm))
            imax = [loc(1), loc(2), irm]
            loss = real(w%offs(imax(2)) + w%scal(imax(2)) * real(w%gout(imax(1), (irm - 1) * nrots + imax(2)), real64), &
                &real32)
            t1 = clock_s()
            w%secs(2) = w%secs(2) + (t1 - t0)
            if( l_width .and. allocated(mblk%width_cutoff) )then
                if( loss > mblk%width_cutoff(c, b) ) l_width = .false.
            endif
            if( l_width )then
                ! at a tempered temperature of zero the physical map is made at the physical temperature itself
                if( .not. temp > 0._real64 )then
                    call log_mass(w, tphys)
                    lmax_phys = -huge(lmax_phys)
                    do ir = 1, nrho
                        mring = maxval(w%lw(:, :, ir))
                        if( mring > lmax_phys )then
                            lmax_phys = mring
                            irp       = ir
                            physical_ring_max = mring
                        endif
                    end do
                    scale = 1._real32
                endif
                ipk    = maxloc(w%lw(:, :, irp))
                call rotmat2d(rot_deg(ipk(2)), rotmat)
                origin = matmul(real(self%hmaps(im)%xy(:, ipk(1), irp), real32), rotmat)
                w0   = 0._real64
                w2   = 0._real64
                mean = 0._real64
                do ir = 1, nrho
                    rho        = self%map_grid(im)%rho(ir)
                    ring_prior = real(self%hmaps(im)%logarea(ir) - mblk%prior_w * rho * rho, real32)
                    do ro = 1, nrots
                        call row_weights(scale * (w%lw(:, ro, ir) - ring_prior) + ring_prior, lmax_phys, w%rw)
                        call rotmat2d(rot_deg(ro), rotmat)
                        local_origin = matmul(origin, transpose(rotmat))
                        do j = 1, nalpha
                            w%dx(j) = real(self%hmaps(im)%xy(1, j, ir), real32) - local_origin(1)
                            w%dy(j) = real(self%hmaps(im)%xy(2, j, ir), real32) - local_origin(2)
                        end do
                        w0 = w0 + real(sum_compensated(w%rw), real64)
                        row_moment(1) = sum_compensated(w%rw * w%dx)
                        row_moment(2) = sum_compensated(w%rw * w%dy)
                        mean = mean + real(matmul(row_moment, rotmat), real64)
                        w2 = w2 + real(sum_compensated(w%rw * (w%dx**2 + w%dy**2)), real64)
                    end do
                end do
                res%sdev(c, b) = 0._real32
                if( w0 > 0._real64 )then
                    mean = mean / w0
                    res%sdev(c, b) = real(sqrt(max(0._real64, w2 / w0 - sum(mean**2))), real32)
                endif
                if( mblk%evidence .and. .not. temp > 0._real64 ) call log_mass(w, temp)
            endif
            if( mblk%evidence )then
                ss = 0._real64
                do ir = 1, nrho
                    do ro = 1, nrots
                        call row_weights(w%lw(:, ro, ir), mmax, w%rw)
                        ss = ss + real(sum_compensated(w%rw), real64)
                    end do
                end do
                res%logz(c, b) = real(-temp * w%common_loss + real(mmax, real64) + log(ss) - lse_prior, real32)
            endif
            if( mblk%maps )then
                do ir = 1, nrho
                    do ro = 1, nrots
                        res%maps(:, ro, ir, c, b) = real(w%offs(ro), real32) + real(w%scal(ro), real32) * &
                            &w%gout(:, (ir - 1) * nrots + ro)
                    end do
                end do
            endif
            res%loss(c, b)   = loss
            res%ialpha(c, b) = imax(1)
            res%irot(c, b)   = imax(2)
            res%irho(c, b)   = imax(3)
            res%shifts(:, c, b) = self%hmaps(im)%xy(:, imax(1), imax(3))
            w%secs(3) = w%secs(3) + (clock_s() - t1)
        end subroutine reduce

        ! SIMPLE's log mass of every cell at inverse temperature tt into the work's lw: the cell's log area and
        ! prior, the row's loss above the smallest, and the cell's cross term below its rotation's largest
        subroutine log_mass( w, tt )
            type(host_map_work), intent(inout) :: w
            real(real64),        intent(in)    :: tt
            real(real64) :: cring
            real(real32) :: bcoef, acoef
            integer      :: irr, rr
            do irr = 1, nrho
                cring = self%hmaps(im)%logarea(irr) - mblk%prior_w * self%map_grid(im)%rho(irr)**2
                do rr = 1, nrots
                    acoef = real(-tt * w%scal(rr), real32)
                    bcoef = real(cring - tt * (w%row_loss(rr) - w%common_loss), real32)
                    w%lw(:, rr, irr) = bcoef + acoef * (w%gout(:, (irr - 1) * nrots + rr) - w%crossbase(rr))
                end do
            end do
        end subroutine log_mass

        subroutine free_work
            integer :: it
            do it = 1, size(wk)
                call fftw_free_cbuf(wk(it)%ghalf)
                call fftw_free_rbuf(wk(it)%gout)
            end do
        end subroutine free_work

        ! the angle of grid rotation irot in degrees, single precision (SIMPLE's get_rot)
        pure real(real32) function rot_deg( irot )
            integer, intent(in) :: irot
            rot_deg = real(irot - 1, real32) * (360._real32 / real(nrots, real32))
        end function rot_deg

    end subroutine shiftmap_mode_host

    ! the conjugate Hermitian half of one radius's direction orders g(m, 0:nhv): f0 g(m, 0) at order 0, g(m, n) for
    ! 1 <= n <= nhv, zero beyond; gh(n+1, m) = (conj(G(m, n)) + G(-m, -n)) / 2 for n < nalpha/2 + 1, the indices modulo
    ! the ring and nalpha (SIMPLE's hermitian_half)
    pure subroutine hermitian_half( nalpha, f0, g, gh )
        integer,                 intent(in)  :: nalpha
        real(real32),            intent(in)  :: f0
        complex(real32),         intent(in)  :: g(:, 0:)
        complex(real32),         intent(out) :: gh(nalpha/2+1, size(g, 1))
        complex(real32) :: a, b
        integer         :: nrots, nhv, m, mm, n, j2
        nrots = size(g, 1)
        nhv   = ubound(g, 2)
        do m = 1, nrots
            mm = modulo(1 - m, nrots) + 1
            gh(1, m) = 0.5_real32 * f0 * (conjg(g(m, 0)) + g(mm, 0))
            do n = 1, nalpha / 2
                j2 = nalpha - n
                a  = cmplx(0._real32, 0._real32, real32)
                b  = cmplx(0._real32, 0._real32, real32)
                if( n <= nhv ) a = g(m, n)
                if( j2 <= nhv ) b = g(mm, j2)
                gh(n + 1, m) = 0.5_real32 * (conjg(a) + b)
            end do
        end do
    end subroutine hermitian_half

    ! SIMPLE's truncated relative weights of a row of log masses below lmax: exp(-(lmax - lw)) in single precision,
    ! zero from 40 below on
    pure subroutine row_weights( lw, lmax, weights )
        real(real32), intent(in)  :: lw(:), lmax
        real(real32), intent(out) :: weights(:)
        real(real32) :: arg(size(lw))
        arg = min(80._real32, max(0._real32, lmax - lw))
        call exp_neg_array(size(lw), arg, weights)
        where( arg >= -real(POLAR_MAP_LOG_CUT, real32) ) weights = 0._real32
    end subroutine row_weights

    ! SIMPLE's 2D rotation matrix of ang degrees, [[c, s], [-s, c]], single precision
    pure subroutine rotmat2d( ang, mat )
        real(real32), intent(in)  :: ang
        real(real32), intent(out) :: mat(2, 2)
        real(real32) :: a
        a = ang * acos(-1._real32) / 180._real32
        mat(1, 1) = cos(a)
        mat(1, 2) = sin(a)
        mat(2, 1) = -mat(1, 2)
        mat(2, 2) = mat(1, 1)
    end subroutine rotmat2d

    ! the highest order kept at argument z, SIMPLE's rule: the orders from the first one at or past z whose |J_n(z)|
    ! is below POLAR_BESSEL_JTOL on are dropped
    integer function harmonic_order( z )
        real(real64), intent(in) :: z
        integer :: n
        n = max(0, ceiling(z))
        do while( abs(bessel_jn(n, z)) >= POLAR_BESSEL_JTOL )
            n = n + 1
        end do
        harmonic_order = max(0, n - 1)
    end function harmonic_order

    ! SIMPLE's translation area of one cell at each radius (ascending): the ring between the midpoints to the
    ! neighbouring radii (the edges half a step beyond the smallest and the largest, never below zero) over the
    ! directions
    pure function cell_areas( rho, nalpha ) result(area)
        real(real64), intent(in) :: rho(:)
        integer,      intent(in) :: nalpha
        real(real64) :: area(size(rho)), lo, hi, step
        integer      :: s, nr
        nr = size(rho)
        do s = 1, nr
            if( nr == 1 )then
                step = max(rho(1), 1._real64)
            else if( s == 1 )then
                step = rho(2) - rho(1)
            else
                step = rho(s) - rho(max(s - 1, 1))
            endif
            if( s == 1 )then
                lo = max(0._real64, rho(1) - 0.5_real64 * step)
            else
                lo = 0.5_real64 * (rho(max(s - 1, 1)) + rho(s))
            endif
            if( s == nr )then
                hi = rho(s) + 0.5_real64 * step
            else
                hi = 0.5_real64 * (rho(s) + rho(min(s + 1, nr)))
            endif
            area(s) = 0.5_real64 * DTWOPI * (hi * hi - lo * lo) / real(nalpha, real64)
        end do
    end function cell_areas

    ! seconds of a monotonic clock
    real(real64) function clock_s()
        integer(int64) :: count, rate
        call system_clock(count, rate)
        clock_s = real(count, real64) / real(rate, real64)
    end function clock_s

end submodule mlxf_toy_polarft_shiftmap_host
