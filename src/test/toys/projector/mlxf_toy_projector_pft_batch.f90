!@descr: the toy batch projector (test only): SIMPLE's fproject_polar_batch_opt, the projection of a state's reference bank
! As SIMPLE's: the calculator's polar coordinates times the padding factor (hkcoords), the first two rows of
! every direction's rotation matrix (rotmats), and the gather of every (direction, shell, angle) sample from the
! expanded cube of vol_pad. The preparation is host code. On the MLX backend the gather is the projector's device
! state's, in the form vol_pad was set to, reached by the glue submodule mlxf_toy_projector_pft_batch_mlx; on the
! host backend it is fproject_polar_batch_opt_kernel, SIMPLE's loop under the team with the device kernel's window
! arithmetic. The bank comes back to the host in refs_state (pftsz, nk, nspace) or, by the resident form (an
! addition, the MLX backend's), stays on the device as an opaque object for the calculator's device route.
module mlxf_toy_projector_pft_batch
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf_test_defs,                only: KBALPHA, KBWINSZ, OSMPL_PAD_FAC, fproject_spec
use mlxf_toy_device_work,          only: device_work
use mlxf_toy_projector,            only: projector
use mlxf_toy_polarft_calc,         only: polarft_calc
implicit none

public :: fproject_polar_batch_opt, fproject_polar_batch_resident
private

! the window's polynomial on the host: terms 0 .. NCOEF - 1 of I0's series, then 2/W and 1/W
integer, parameter :: NCOEF = 15

! MLX: the glue procedures, private to the module; the bodies are in the glue submodule
! mlxf_toy_projector_pft_batch_mlx, which a build without MLX compiles as stubs that refuse
interface
    ! the gather of spec's directions from vol_pad's expanded cube, copied to the host
    module subroutine fproject_polar_batch_opt_mlx( vol_pad, spec, refs_state )
        class(projector),    intent(inout) :: vol_pad
        type(fproject_spec), intent(in)    :: spec
        complex(real32),     intent(inout) :: refs_state(:,:,:)
    end subroutine fproject_polar_batch_opt_mlx

    ! the same gather left on the device: bank holds the evaluated sections (pftsz nk, nspace)
    module subroutine fproject_polar_batch_resident_mlx( vol_pad, spec, bank )
        class(projector),                intent(inout) :: vol_pad
        type(fproject_spec),             intent(in)    :: spec
        class(device_work), allocatable, intent(out)   :: bank
    end subroutine fproject_polar_batch_resident_mlx
end interface

contains

    ! the bank of nspace references of one state, (irot, k - kfromto(1) + 1, iproj), from the expanded vol_pad under
    ! the rotation matrices eulspace(:, :, iproj); a refusal (vol_pad%message()) leaves refs_state at zero
    subroutine fproject_polar_batch_opt( vol_pad, eulspace, nspace, pftc, refs_state )
        class(projector),    intent(inout) :: vol_pad
        real(real32),        intent(in)    :: eulspace(:,:,:)
        integer,             intent(in)    :: nspace
        class(polarft_calc), intent(inout) :: pftc
        complex(real32),     intent(inout) :: refs_state(:,:,:)
        type(fproject_spec) :: spec
        refs_state = cmplx(0._real32, 0._real32, real32)
        spec%nspace     = nspace
        spec%refs_shape = shape(refs_state)
        call projection_spec(vol_pad, eulspace, pftc, spec)
        if( len(vol_pad%message()) > 0 ) return
        ! the device state exists on the MLX backend only, the host's expanded cube on the host backend only
        if( allocated(vol_pad%ws) )then
            call fproject_polar_batch_opt_mlx(vol_pad, spec, refs_state)
        else if( allocated(vol_pad%cmat_exp) )then
            call check_projection(vol_pad, spec)
            if( len(vol_pad%message()) > 0 ) return
            call fproject_polar_batch_opt_kernel(vol_pad%cmat_exp, ubound(vol_pad%cmat_exp, 1), spec, refs_state)
        else
            call vol_pad%set_message('fproject_polar_batch_opt: refused: the projector is not expanded (expand_cmat)')
        endif
    end subroutine fproject_polar_batch_opt

    ! the host gather: every (irot, kk, iproj) sample of refs_state from the 27 voxels of cmat_exp (-l:l cubed)
    ! around its rotated padded coordinate, one direction per iteration under the team. The stencil starts at the
    ! coordinate rounded half away from zero, minus one; each axis' three window values are divided by their sum.
    subroutine fproject_polar_batch_opt_kernel( cmat_exp, l, spec, refs_state )
        integer,             intent(in)    :: l
        complex(real32),     intent(in)    :: cmat_exp(-l:l, -l:l, -l:l)
        type(fproject_spec), intent(in)    :: spec
        complex(real32),     intent(inout) :: refs_state(:,:,:)
        real(real32)    :: c(0:NCOEF+1), loc(3), w(3, 3), x, q, u, p, wsum, pad_fac_scaling
        complex(real32) :: fc, fcy, fcz
        integer         :: i0(3), iproj, kk, irot, ipt, a, i, j, m, t, pftsz, nk
        c               = window_coefficients()
        pftsz           = spec%pftsz
        nk              = spec%nk
        pad_fac_scaling = real(OSMPL_PAD_FAC**3, real32)
        !$omp parallel do schedule(static) default(shared) proc_bind(close) &
        !$omp private(iproj, kk, irot, ipt, a, i, j, m, t, loc, i0, w, x, q, u, p, wsum, fc, fcy, fcz)
        do iproj = 1, spec%nspace
            do kk = 1, nk
                do irot = 1, pftsz
                    ipt = irot + (kk - 1) * pftsz
                    do a = 1, 3
                        loc(a) = spec%hk(1, ipt) * spec%rot(1, a, iproj) + spec%hk(2, ipt) * spec%rot(2, a, iproj)
                        i0(a)  = int(sign(aint(abs(loc(a)) + 0.5_real32), loc(a))) - 1
                        ! the window at the three taps of this axis, zero beyond its half-width
                        wsum = 0._real32
                        do i = 1, 3
                            x = (real(i0(a), real32) - loc(a)) + real(i - 1, real32)
                            q = c(NCOEF) * x
                            u = max(1._real32 - q * q, 0._real32)
                            p = u * c(NCOEF-1) + c(NCOEF-2)
                            do t = NCOEF - 3, 0, -1
                                p = p * u + c(t)
                            end do
                            w(i, a) = c(NCOEF+1) * p
                            if( abs(x) > KBWINSZ ) w(i, a) = 0._real32
                            wsum = wsum + w(i, a)
                        end do
                        w(:, a) = w(:, a) / wsum
                    end do
                    ! interpolation
                    fc = cmplx(0._real32, 0._real32, real32)
                    do m = 1, 3
                        fcz = cmplx(0._real32, 0._real32, real32)
                        do j = 1, 3
                            fcy = cmplx(0._real32, 0._real32, real32)
                            do i = 1, 3
                                fcy = fcy + w(i, 1) * cmat_exp(i0(1) + i - 1, i0(2) + j - 1, i0(3) + m - 1)
                            end do
                            fcz = fcz + w(j, 2) * fcy
                        end do
                        fc = fc + w(m, 3) * fcz
                    end do
                    refs_state(irot, kk, iproj) = fc * pad_fac_scaling
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine fproject_polar_batch_opt_kernel

    ! the reason the host gather is refused, in vol_pad's message (empty when it may go ahead): the device state's
    ! refusals, word for word
    subroutine check_projection( vol_pad, spec )
        class(projector),    intent(inout) :: vol_pad
        type(fproject_spec), intent(in)    :: spec
        integer :: i, a, l
        if( .not. allocated(spec%hk) .or. .not. allocated(spec%rot) )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: no polar points or rotation rows')
        else if( spec%nk < 1 .or. spec%pftsz < 1 .or. spec%kto < spec%nk )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: invalid kfromto')
        else if( spec%nspace < 1 )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: nspace must be at least 1')
        else if( spec%noris < spec%nspace .or. size(spec%rot, 3) < spec%nspace )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: eulspace smaller than requested nspace')
        else if( any(spec%refs_shape /= [spec%pftsz, spec%nk, spec%nspace]) )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: refs_state is not (pftsz, nk, nspace)')
        endif
        if( len(vol_pad%message()) > 0 ) return
        ! every tap must lie in the cube: nint(2 kto |(R(1,a), R(2,a))|) + 1 <= L on each axis
        l = ubound(vol_pad%cmat_exp, 1)
        do i = 1, spec%nspace
            do a = 1, 3
                if( nint(real(OSMPL_PAD_FAC * spec%kto, real32) * sqrt(spec%rot(1, a, i)**2 + spec%rot(2, a, i)**2)) + 1 &
                    & > l )then
                    call vol_pad%set_message('fproject_polar_batch_opt: refused: a direction reaches beyond the expanded cube')
                    return
                endif
            end do
        end do
    end subroutine check_projection

    ! the window's coefficients in single precision: (beta**2/4)**j / (j!)**2, j = 0 .. NCOEF - 1, the first terms
    ! of I0's power series in beta**2 u / 4, computed in double precision and rounded once (beta SIMPLE's
    ! pi sqrt((W/alpha)**2 (alpha - 1/2)**2 - 0.8), W = 2 KBWINSZ, alpha = KBALPHA); then 2/W and 1/W
    function window_coefficients() result(c)
        real(real32) :: c(0:NCOEF+1)
        real(real64) :: beta, t
        real(real32) :: w
        integer      :: j
        w    = 2._real32 * KBWINSZ
        beta = acos(-1._real64) * sqrt((real(w, real64)**2 / real(KBALPHA, real64)**2) * &
               &(real(KBALPHA, real64) - 0.5_real64)**2 - 0.8_real64)
        t    = 1._real64
        do j = 0, NCOEF - 1
            c(j) = real(t, real32)
            t    = t * (beta**2 / 4._real64) / real((j + 1)**2, real64)
        end do
        c(NCOEF)   = 2._real32 / w
        c(NCOEF+1) = 1._real32 / w
    end function window_coefficients

    ! the same bank left on the device, evaluated, as (pftsz nk, nspace); a refusal leaves bank unallocated
    subroutine fproject_polar_batch_resident( vol_pad, eulspace, nspace, pftc, bank )
        class(projector),                intent(inout) :: vol_pad
        real(real32),                    intent(in)    :: eulspace(:,:,:)
        integer,                         intent(in)    :: nspace
        class(polarft_calc),             intent(inout) :: pftc
        class(device_work), allocatable, intent(out)   :: bank
        type(fproject_spec) :: spec
        integer             :: kfromto(2)
        kfromto         = pftc%get_kfromto()
        spec%nspace     = nspace
        spec%refs_shape = [pftc%get_pftsz(), kfromto(2) - kfromto(1) + 1, nspace]
        call projection_spec(vol_pad, eulspace, pftc, spec)
        if( len(vol_pad%message()) > 0 ) return
        if( allocated(vol_pad%ws) )then
            call fproject_polar_batch_resident_mlx(vol_pad, spec, bank)
        else if( allocated(vol_pad%cmat_exp) )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: the resident bank is the MLX backend''s')
        else
            call vol_pad%set_message('fproject_polar_batch_opt: refused: the projector is not expanded (expand_cmat)')
        endif
    end subroutine fproject_polar_batch_resident

    ! SIMPLE's preparation: the padded polar coordinates (2, pftsz, nk) and the rotation rows (2, 3, nspace) of
    ! spec%nspace directions, for a bank whose host shape would be spec%refs_shape; a refusal sets vol_pad's message
    subroutine projection_spec( vol_pad, eulspace, pftc, spec )
        class(projector),    intent(inout) :: vol_pad
        real(real32),        intent(in)    :: eulspace(:,:,:)
        class(polarft_calc), intent(inout) :: pftc
        type(fproject_spec), intent(inout) :: spec
        real(real32), allocatable :: tmp(:,:), rotmats(:,:,:), hkcoords(:,:,:)
        integer :: kfromto(2), iproj, nspace
        call vol_pad%set_message('')
        kfromto = pftc%get_kfromto()
        spec%pftsz      = pftc%get_pftsz()
        spec%nk         = kfromto(2) - kfromto(1) + 1
        spec%kto        = kfromto(2)
        spec%noris      = size(eulspace, 3)
        nspace          = spec%nspace
        if( kfromto(1) < 1 .or. kfromto(1) > kfromto(2) .or. spec%pftsz < 1 )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: invalid kfromto')
            return
        endif
        if( size(eulspace, 1) /= 3 .or. size(eulspace, 2) /= 3 )then
            call vol_pad%set_message('fproject_polar_batch_opt: refused: eulspace holds 3 by 3 rotation matrices')
            return
        endif
        allocate(tmp(kfromto(1):kfromto(2), spec%pftsz), rotmats(2, 3, max(nspace, 0)), &
            &hkcoords(2, spec%pftsz, spec%nk))
        ! format polar coordinates, padded
        call pftc%get_polar_coords(1, tmp)
        hkcoords(1, :,:) = transpose(tmp)
        call pftc%get_polar_coords(2, tmp)
        hkcoords(2, :,:) = transpose(tmp)
        deallocate(tmp)
        hkcoords = real(OSMPL_PAD_FAC, real32) * hkcoords
        ! format rotation matrices
        do iproj = 1, min(nspace, spec%noris)
            rotmats(:, :, iproj) = eulspace(1:2, :, iproj)
        end do
        spec%hk  = reshape(hkcoords, [2, spec%pftsz * spec%nk])
        spec%rot = rotmats
    end subroutine projection_spec

end module mlxf_toy_projector_pft_batch
