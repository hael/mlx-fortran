!@descr: the toy polar calculator's correlations: gen_objfun_vals, SIMPLE's scores of one pair at every rotation on the host memos
! A miniature of SIMPLE's gen_corrs and gen_euclids, in single precision, on the memos the host block kernel reads:
! per bin the sums of the particle's terms against the reference's memo (at a shift, against the shifted reference
! transformed on the fly, as SIMPLE's), the kernel's inverse transform, then the correlation (the cross term over the
! root of the rotated reference's power under the CTF, the particle's power and 2 nrots, without shell weights) or
! exp(-max(0, d)) of the kernel's own distance. A call writes the caller's vals and the calling thread's work only.
submodule (mlxf_toy_polarft_calc) mlxf_toy_polarft_corr
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan
!$ use omp_lib,                    only: omp_get_thread_num, omp_in_parallel
use mlxf_test_defs,                only: OBJFUN_CC, SHERRSQ, POLAR_DIST_VALID
implicit none

! why gen_objfun_vals cannot score a pair
character(len=*), parameter :: CORR_REFUSALS(8) = [character(len=120) :: &
    &'polarft_calc%gen_objfun_vals: refused: no calculator on the host backend (new)', &
    &'polarft_calc%gen_objfun_vals: refused: the references are not memoized (memoize_refs)', &
    &'polarft_calc%gen_objfun_vals: refused: the particle memos are not those of the particles set (memoize_ptcls)', &
    &'polarft_calc%gen_objfun_vals: refused: no shell weights (set_sigma2_weights)', &
    &'polarft_calc%gen_objfun_vals: refused: a reference is outside 1..nrefs', &
    &'polarft_calc%gen_objfun_vals: refused: the particle is not in the batch', &
    &'polarft_calc%gen_objfun_vals: refused: a shift needs the continuous evaluators (new_grad_work)', &
    &'polarft_calc%gen_objfun_vals: refused: vals holds nrots scores and the team the work''s threads at most']

contains

    module subroutine gen_objfun_vals( self, iref, iptcl, shift, vals )
        class(polarft_calc), intent(inout) :: self
        integer,             intent(in)    :: iref, iptcl
        real(real32),        intent(in)    :: shift(2)
        real(real32),        intent(out)   :: vals(:)
        complex(real32) :: acc
        real(real32)    :: nan, sq, twon
        integer         :: why, ithr, i, ieo, j, kk, k, irot
        logical         :: l_serial, l_shifted
        nan      = ieee_value(nan, ieee_quiet_nan)
        vals     = nan
        ithr     = 1
        l_serial = .true.
        !$ ithr     = omp_get_thread_num() + 1
        !$ l_serial = .not. omp_in_parallel()
        why = 0
        if( .not. self%existence .or. self%l_mlx .or. .not. allocated(self%bwork) )then
            why = 1
        else if( self%l_refs_pending .or. .not. self%l_refs_memoized )then
            why = 2
        else if( self%ptcl_gen_memo /= self%ptcl_gen )then
            why = 3
        else if( self%cc_objfun /= OBJFUN_CC .and. .not. self%l_weights )then
            why = 4
        else if( iref < 1 .or. iref > self%nrefs )then
            why = 5
        else if( iptcl < self%pfromto(1) .or. iptcl > self%pfromto(2) )then
            why = 6
        else if( self%pinds(iptcl) < 1 )then
            why = 6
        else if( shift(1)**2 + shift(2)**2 > SHERRSQ .and. .not. self%l_rings )then
            why = 7
        else if( size(vals) /= self%nrots .or. ithr > size(self%bwork) )then
            why = 8
        else if( shift(1)**2 + shift(2)**2 > SHERRSQ )then
            ! the shifted reference is made in the continuous evaluators' work of the calling thread
            if( ithr > size(self%gwork) ) why = 8
        endif
        ! inside a team the reason cannot be kept: another thread may be writing it
        if( l_serial )then
            self%msg = ''
            if( why /= 0 ) self%msg = trim(CORR_REFUSALS(why))
        endif
        if( why /= 0 ) return
        i         = self%pinds(iptcl)
        ieo       = merge(REF_EVEN, REF_ODD, self%iseven(i))
        l_shifted = shift(1)**2 + shift(2)**2 > SHERRSQ
        associate( bw => self%bwork(ithr) )
            if( self%cc_objfun == OBJFUN_CC )then
                ! the rotated reference's power under the CTF: FT(CTF2) against the memo's rows 1..nk
                do j = 1, self%pftsz + 1
                    acc = cmplx(0._real32, 0._real32, real32)
                    do kk = 1, self%nk
                        k   = self%kfromto(1) + kk - 1
                        acc = acc + conjg(self%ft_ctf2(j, k, i)) * self%ft_ref_terms(kk, j, iref, ieo)
                    end do
                    bw%ct(j) = conjg(acc)
                end do
                call pair_inverse(bw%out)
                ! the cross term: FT(X.CTF) against the memo's rows nk+1..2nk, or against the shifted reference
                if( l_shifted )then
                    call shifted_ref_bins(self, iref, iptcl, shift, bw%ct)
                else
                    do j = 1, self%pftsz + 1
                        acc = cmplx(0._real32, 0._real32, real32)
                        do kk = 1, self%nk
                            k   = self%kfromto(1) + kk - 1
                            acc = acc + conjg(self%ft_ptcl_ctf(j, k, i)) * self%ft_ref_terms(self%nk + kk, j, iref, ieo)
                        end do
                        bw%ct(j) = conjg(acc)
                    end do
                endif
                call pair_inverse(vals)
                sq   = real(sum(self%kshell_sqsums_ptcls(:, i)), real32)
                twon = real(2 * self%nrots, real32)
                do irot = 1, self%nrots
                    if( sq > 0._real32 .and. bw%out(irot) > 0._real32 )then
                        vals(irot) = vals(irot) / sqrt(bw%out(irot) * sq * twon)
                    else
                        vals(irot) = nan
                    endif
                end do
            else
                if( .not. self%wsqsums_ptcls(i) > 0._real64 ) return
                ! the host kernel's sums of the particle's weighted terms against the memo, in its order, or against
                ! the shifted reference
                if( l_shifted )then
                    call shifted_ref_bins(self, iref, iptcl, shift, bw%ct)
                else
                    do j = 1, self%pftsz + 1
                        acc = cmplx(0._real32, 0._real32, real32)
                        do kk = 1, 2 * self%nk
                            acc = acc + conjg(self%ft_ptcl_wterms(kk, j, i)) * self%ft_ref_terms(kk, j, iref, ieo)
                        end do
                        bw%ct(j) = conjg(acc)
                    end do
                endif
                call pair_inverse(bw%out)
                call euclid_dists_from_crvec(self%nrots, bw%out, self%wsqsums_ptcls(i) * real(2 * self%nrots, real64), &
                    &bw%rot_dists)
                do irot = 1, self%nrots
                    vals(irot) = 0._real32
                    if( bw%rot_dists(irot) < POLAR_DIST_VALID ) vals(irot) = exp(-max(0._real32, bw%rot_dists(irot)))
                end do
            endif
        end associate

      contains

        ! the pair's inverse transform of the thread's bins ct into r: FFTW's plan of one pair under l_fft, else the
        ! direct sum
        subroutine pair_inverse( r )
            real(real32), intent(out) :: r(:)
            if( self%l_fft )then
                call ring_inverse_fft(self%plans(PLAN_PAIR), self%bwork(ithr)%fct, self%bwork(ithr)%fout, self%bwork(ithr)%ct, r)
            else
                call ring_inverse(self%idft_e, self%bwork(ithr)%ct, r)
            endif
        end subroutine pair_inverse

    end subroutine gen_objfun_vals

end submodule mlxf_toy_polarft_corr
