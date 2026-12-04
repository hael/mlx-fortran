!@descr: the insertion's fixture: seeded planes of a box on the disc, as the kernel-forms benchmark's insertion probe takes them
! Plain Fortran; it imports no MLX name and no toy. A case holds the disc's pixels in the loop order of the gridding
! insertion and, per plane, the rotation, the weight and every disc pixel's data (the conjugate of the mate where
! k > 0); a pixel within PROJ_TIE_MARGIN of a half-integer coordinate under a plane's rotation carries no data.
module mlxf_oracle_insert_fixture
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf_test_defs,   only: PROJ_TIE_MARGIN, INSERT_PROBE_SEED, probe_case
use mlxf_test_random, only: set_fixed_seed, seeded_random
implicit none

public :: seeded_case
private

real(real64), parameter :: PI = acos(-1._real64)

contains

    ! ---- the cases ---------------------------------------------------------------------------------------------

    ! the disc's pixels of a box n, in the oracle's loop order (k from -nyq to nyq - 1, h from -nyq to nyq)
    function disc_pixels( n ) result(hk)
        integer, intent(in) :: n
        real(real32), allocatable :: hk(:,:)
        integer                   :: h, k, nyq, s
        nyq = n / 2
        allocate(hk(2, (n + 1)**2))
        s = 0
        do k = -nyq, nyq - 1
            do h = -nyq, nyq
                if( h * h + k * k > nyq * (nyq + 1) ) cycle
                s = s + 1
                hk(:, s) = real([h, k], real32)
            end do
        end do
        hk = hk(:, 1:s)
    end function disc_pixels

    ! the kernel's data of every disc pixel from the oracle's half arrays (the conjugate of the mate where k > 0)
    subroutine fill_pixels( cs, p )
        type(probe_case), intent(inout) :: cs
        integer,          intent(in)    :: p
        integer :: i, h, k, nyq
        nyq = cs%n / 2
        do i = 1, cs%npix
            h = nint(cs%hk(1, i))
            k = nint(cs%hk(2, i))
            if( k <= 0 )then
                cs%c(i, p) = cmplx(cs%oc(h+nyq+1, k+nyq+1, p), kind=real32)
                cs%q(i, p) = real(cs%oq(h+nyq+1, k+nyq+1, p), real32)
            else
                cs%c(i, p) = cmplx(conjg(cs%oc(nyq+1-h, nyq+1-k, p)), kind=real32)
                cs%q(i, p) = real(cs%oq(nyq+1-h, nyq+1-k, p), real32)
            endif
        end do
    end subroutine fill_pixels

    ! a pixel of the half k <= 0 near a tie under plane p's rotation (its mate shares the distance) loses its data
    subroutine drop_ties( cs, p )
        type(probe_case), intent(inout) :: cs
        integer,          intent(in)    :: p
        call drop_ties_under(cs, p, cs%rot(:, :, p))
    end subroutine drop_ties

    ! as drop_ties, under the rotation r
    subroutine drop_ties_under( cs, p, r )
        type(probe_case), intent(inout) :: cs
        integer,          intent(in)    :: p
        real(real32),     intent(in)    :: r(3, 3)
        real(real64) :: loc(3)
        integer      :: h, k, nyq, a
        nyq = cs%n / 2
        do k = -nyq, 0
            do h = -nyq, nyq
                do a = 1, 3
                    loc(a) = real(h, real64) * real(r(1, a), real64) + real(k, real64) * real(r(2, a), real64)
                end do
                if( any(abs(loc - (floor(loc) + 0.5_real64)) < PROJ_TIE_MARGIN) )then
                    if( abs(cs%oq(h+nyq+1, k+nyq+1, p)) > 0._real64 .or. abs(cs%oc(h+nyq+1, k+nyq+1, p)) > 0._real64 ) &
                        &cs%ntie = cs%ntie + 1
                    cs%oc(h+nyq+1, k+nyq+1, p) = (0._real64, 0._real64)
                    cs%oq(h+nyq+1, k+nyq+1, p) = 0._real64
                endif
            end do
        end do
    end subroutine drop_ties_under

    ! np seeded planes of box n: data rounded once to single precision (decaying with the radius), weights in
    ! [0.5, 1.5), rotations uniform on the sphere, or all the first one (one); the stream starts from seed + n
    ! (+ 1 for one), the insertion probe's seed when seed is absent
    function seeded_case( name, n, np, one, seed ) result(cs)
        character(len=*),  intent(in) :: name
        integer,           intent(in) :: n, np
        logical,           intent(in) :: one
        integer, optional, intent(in) :: seed
        type(probe_case)          :: cs
        real(real64)              :: u(3), e(3), r1(3, 3), r2(3, 3), r3(3, 3), r21(3, 3), amp, ws
        real(real64), allocatable :: re(:,:), im(:,:), qq(:,:)
        integer                   :: p, h, k, nyq, s0
        s0 = INSERT_PROBE_SEED
        if( present(seed) ) s0 = seed
        cs%name = name
        cs%n    = n
        cs%hk   = disc_pixels(n)
        cs%npix = size(cs%hk, 2)
        nyq     = n / 2
        allocate(cs%rot(3, 3, np), cs%omega(np), cs%c(cs%npix, np), cs%q(cs%npix, np), cs%oc(n+1, n+1, np), &
            &cs%oq(n+1, n+1, np), re(n+1, n+1), im(n+1, n+1), qq(n+1, n+1))
        call set_fixed_seed(s0 + n + merge(1, 0, one))
        do p = 1, np
            if( p == 1 .or. .not. one )then
                call seeded_random(u)
                e   = [360._real64 * u(1), acos(2._real64 * u(2) - 1._real64) * 180._real64 / PI, 360._real64 * u(3)]
                r1  = rot_z(e(1))
                r2  = rot_y(e(2))
                r3  = rot_z(e(3))
                r21 = matmul(r2, r1)
                cs%rot(:, :, p) = real(matmul(r3, r21), real32)
            else
                cs%rot(:, :, p) = cs%rot(:, :, 1)
            endif
            call seeded_random(ws)
            cs%omega(p) = real(0.5_real64 + ws, real32)
            call seeded_random(re)
            call seeded_random(im)
            call seeded_random(qq)
            cs%oc(:, :, p) = (0._real64, 0._real64)
            cs%oq(:, :, p) = 0._real64
            do k = -nyq, 0
                do h = -nyq, nyq
                    amp = 1._real64 / (1._real64 + real(h * h + k * k, real64) / real(nyq * nyq, real64))
                    cs%oc(h+nyq+1, k+nyq+1, p) = cmplx(cmplx(amp * (2._real64 * re(h+nyq+1, k+nyq+1) - 1._real64), &
                        &amp * (2._real64 * im(h+nyq+1, k+nyq+1) - 1._real64), real64), kind=real32)
                    cs%oq(h+nyq+1, k+nyq+1, p) = real(real(amp * (0.1_real64 + qq(h+nyq+1, k+nyq+1)), real32), real64)
                end do
            end do
            call drop_ties(cs, p)
            call fill_pixels(cs, p)
        end do
    end function seeded_case

    pure function rot_z( a ) result(r)
        real(real64), intent(in) :: a
        real(real64) :: r(3, 3), c, s
        c = cos(a * PI / 180._real64)
        s = sin(a * PI / 180._real64)
        r = reshape([c, -s, 0._real64, s, c, 0._real64, 0._real64, 0._real64, 1._real64], [3, 3])
    end function rot_z

    pure function rot_y( a ) result(r)
        real(real64), intent(in) :: a
        real(real64) :: r(3, 3), c, s
        c = cos(a * PI / 180._real64)
        s = sin(a * PI / 180._real64)
        r = reshape([c, 0._real64, s, 0._real64, 1._real64, 0._real64, -s, 0._real64, c], [3, 3])
    end function rot_y

end module mlxf_oracle_insert_fixture
