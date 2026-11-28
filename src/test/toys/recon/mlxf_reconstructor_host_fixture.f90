!@descr: the fixture of the gridding reconstructor's host route: seeded prepared planes and orientations, the table of calc_3Drec's stored halves
! Plain Fortran over the toy's host records, so that the off-state program and sub-suite reconstructor_host share
! it: it imports no MLX name. The values come from an integer hash of the seed, computed in double precision and
! rounded once, so that every compiler and build makes the same fixture: RH_NPTCLS planes of box RH_BOX in
! alternate halves with weights, rotations from hashed Euler angles, a twofold axis. The table is every nonzero
! element of each half's stored numerator and density, as the bit patterns in hexadecimal.
module mlxf_reconstructor_host_fixture
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use mlxf_test_defs, only: RH_BOX, RH_NPTCLS, builder, rec_partial
implicit none

public :: make_reconstructor_host_builder, write_reconstructor_host_table
private

real(real64), parameter :: PI      = acos(-1._real64)
! the fixture's seed
integer,      parameter :: RH_SEED = 11

contains

    ! a value in [0, 1) from the seed and three indices: a Lehmer generator over an integer key, exact
    pure real(real64) function unit_of( seed, a, b, c )
        integer, intent(in) :: seed, a, b, c
        integer(int64), parameter :: M = 2147483647_int64, G = 48271_int64
        integer(int64)            :: x
        integer                   :: i
        x = mod(int(seed, int64) * 999983_int64 + int(a, int64) * 7919_int64 + int(b, int64) * 104729_int64 + &
            &int(c, int64) * 1299709_int64, M)
        if( x == 0_int64 ) x = 1_int64
        do i = 1, 5
            x = mod(G * x, M)
        end do
        unit_of = real(x - 1_int64, real64) / real(M - 1_int64, real64)
    end function unit_of

    ! the builder of the fixture: point group, orientations (state 1, half mod(i, 2), weight in [0.5, 1.5)) and
    ! prepared planes (data on the half k <= 0 inside the Nyquist disc, decaying with the radius)
    function make_reconstructor_host_builder() result(build)
        type(builder) :: build
        real(real64)  :: e(3), r(3, 3), amp
        integer       :: i, h, k, nyq
        nyq = RH_BOX / 2
        build%pgrpsyms%nsym = 2
        allocate(build%pgrpsyms%rmats(3, 3, 2), source=0._real32)
        build%pgrpsyms%rmats(1, 1, 1) = 1._real32
        build%pgrpsyms%rmats(2, 2, 1) = 1._real32
        build%pgrpsyms%rmats(3, 3, 1) = 1._real32
        build%pgrpsyms%rmats(1, 1, 2) = -1._real32
        build%pgrpsyms%rmats(2, 2, 2) = -1._real32
        build%pgrpsyms%rmats(3, 3, 2) = 1._real32
        allocate(build%spproj_field(RH_NPTCLS), build%fpls(RH_NPTCLS))
        do i = 1, RH_NPTCLS
            e = [2._real64 * PI * unit_of(RH_SEED, i, 1, 0), acos(2._real64 * unit_of(RH_SEED, i, 2, 0) - 1._real64), &
                &2._real64 * PI * unit_of(RH_SEED, i, 3, 0)]
            r = euler_rotation(e)
            build%spproj_field(i)%rmat  = real(r, real32)
            build%spproj_field(i)%state = 1
            build%spproj_field(i)%eo    = mod(i, 2)
            build%spproj_field(i)%w     = real(0.5_real64 + unit_of(RH_SEED, i, 4, 0), real32)
            allocate(build%fpls(i)%cmplx_plane(-nyq:nyq, -nyq:0), build%fpls(i)%ctfsq_plane(-nyq:nyq, -nyq:0))
            build%fpls(i)%cmplx_plane = (0._real32, 0._real32)
            build%fpls(i)%ctfsq_plane = 0._real32
            do k = -nyq, 0
                do h = -nyq, nyq
                    if( h * h + k * k > nyq * (nyq + 1) ) cycle
                    amp = 1._real64 / (1._real64 + real(h * h + k * k, real64) / real(nyq * nyq, real64))
                    build%fpls(i)%cmplx_plane(h, k) = cmplx(amp * (2._real64 * unit_of(RH_SEED, i, h + 50, 10 + k) - &
                        &1._real64), amp * (2._real64 * unit_of(RH_SEED, i, h + 50, 100 + k) - 1._real64), real32)
                    build%fpls(i)%ctfsq_plane(h, k) = real(amp * (0.1_real64 + unit_of(RH_SEED, i, h + 50, 1000 + k)), real32)
                end do
            end do
            build%fpls(i)%nyq          = nyq
            build%fpls(i)%frlims       = 0
            build%fpls(i)%frlims(1, :) = [-2 * nyq, 2 * nyq]
            build%fpls(i)%frlims(2, :) = [-2 * nyq, 2 * (nyq - 1)]
        end do
    end function make_reconstructor_host_builder

    ! R = Rz(e3) Ry(e2) Rz(e1), angles in radians, in double precision
    pure function euler_rotation( e ) result(r)
        real(real64), intent(in) :: e(3)
        real(real64) :: r(3, 3), r1(3, 3), r2(3, 3), r3(3, 3)
        r1 = reshape([cos(e(1)), -sin(e(1)), 0._real64, sin(e(1)), cos(e(1)), 0._real64, 0._real64, 0._real64, &
            &1._real64], [3, 3])
        r2 = reshape([cos(e(2)), 0._real64, sin(e(2)), 0._real64, 1._real64, 0._real64, -sin(e(2)), 0._real64, &
            &cos(e(2))], [3, 3])
        r3 = reshape([cos(e(3)), -sin(e(3)), 0._real64, sin(e(3)), cos(e(3)), 0._real64, 0._real64, 0._real64, &
            &1._real64], [3, 3])
        r = matmul(r3, matmul(r2, r1))
    end function euler_rotation

    ! the lines reconstructor_host <half> <i1> <i2> <i3> <re> <im> <rho> of every element of the stored halves
    ! whose numerator or density is not zero, the values as their bit patterns in hexadecimal
    subroutine write_reconstructor_host_table( parts )
        type(rec_partial), intent(in) :: parts
        integer :: eo, i1, i2, i3
        do eo = 1, 2
            do i3 = 1, size(parts%cmat, 3)
                do i2 = 1, size(parts%cmat, 2)
                    do i1 = 1, size(parts%cmat, 1)
                        if( .not. (abs(parts%cmat(i1, i2, i3, eo)) > 0._real32 .or. &
                            &abs(parts%rho(i1, i2, i3, eo)) > 0._real32) ) cycle
                        write(*,'(a,4(1x,i0),3(1x,z8.8))') 'reconstructor_host', eo, i1, i2, i3, &
                            &transfer(real(parts%cmat(i1, i2, i3, eo)), 0_int32), &
                            &transfer(aimag(parts%cmat(i1, i2, i3, eo)), 0_int32), &
                            &transfer(parts%rho(i1, i2, i3, eo), 0_int32)
                    end do
                end do
            end do
        end do
    end subroutine write_reconstructor_host_table

end module mlxf_reconstructor_host_fixture
