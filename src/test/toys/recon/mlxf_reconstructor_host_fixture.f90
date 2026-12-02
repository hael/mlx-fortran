!@descr: the fixture of the gridding reconstructor's host route: seeded prepared planes and orientations, the table of calc_3Drec's stored halves
! Plain Fortran over the toy's host records, so that the off-state program and sub-suite reconstructor_host share
! it: it imports no MLX name. The values come from an integer hash of the seed, computed in double precision and
! rounded once, so that every compiler and build makes the same fixture: RH_NPTCLS planes of box RH_BOX in
! alternate halves with weights, rotations from hashed Euler angles, a twofold axis. The table is every nonzero
! element of each half's stored numerator and density, as the bit patterns in hexadecimal.
module mlxf_reconstructor_host_fixture
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use mlxf_test_defs, only: RH_BOX, RH_NPTCLS, builder, rec_partial, fplane_type
implicit none

public :: make_reconstructor_host_builder, make_slab_batch, write_reconstructor_host_table
private

real(real64), parameter :: PI        = acos(-1._real64)
! the fixture's seed, and the seed of the slab rule's batches
integer,      parameter :: RH_SEED   = 11
integer,      parameter :: SLAB_SEED = 23
! the near-top views' largest tilt of the normal from the third index, in radians (10 degrees)
real(real64), parameter :: TOP_TILT  = PI / 18._real64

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
        real(real64)  :: e(3), r(3, 3)
        integer       :: i, nyq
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
            build%fpls(i) = seeded_plane(RH_SEED, i, nyq)
        end do
    end function make_reconstructor_host_builder

    ! a batch of np planes of the box for the slab rule's cases, identity point group, half 0, weights in [0.5, 1.5),
    ! normals (the third row of a rotation, (sin e2 cos e1, sin e2 sin e1, cos e2)) by kind: 'top', within TOP_TILT
    ! of the third index; 'side', across it; 'cross' and 'cross30', alternately along the second and the third index,
    ! or 30 degrees from them in their plane
    function make_slab_batch( box, kind, np ) result(build)
        integer,          intent(in) :: box, np
        character(len=*), intent(in) :: kind
        type(builder) :: build
        real(real64)  :: e(3)
        integer       :: i
        build%pgrpsyms%nsym = 1
        allocate(build%pgrpsyms%rmats(3, 3, 1), source=0._real32)
        build%pgrpsyms%rmats(1, 1, 1) = 1._real32
        build%pgrpsyms%rmats(2, 2, 1) = 1._real32
        build%pgrpsyms%rmats(3, 3, 1) = 1._real32
        allocate(build%spproj_field(np), build%fpls(np))
        do i = 1, np
            e = [2._real64 * PI * unit_of(SLAB_SEED, i, 1, box), 0._real64, 2._real64 * PI * unit_of(SLAB_SEED, i, 3, box)]
            select case( kind )
                case( 'top' )
                    e(2) = TOP_TILT * unit_of(SLAB_SEED, i, 2, box)
                case( 'side' )
                    e(2) = PI / 2._real64
                case( 'cross' )
                    e(1) = PI / 2._real64
                    e(2) = merge(PI / 2._real64, 0._real64, mod(i, 2) == 1)
                case default
                    e(1) = PI / 2._real64
                    e(2) = merge(PI / 3._real64, PI / 6._real64, mod(i, 2) == 1)
            end select
            build%spproj_field(i)%rmat  = real(euler_rotation(e), real32)
            build%spproj_field(i)%state = 1
            build%spproj_field(i)%eo    = 0
            build%spproj_field(i)%w     = real(0.5_real64 + unit_of(SLAB_SEED, i, 4, box), real32)
            build%fpls(i)               = seeded_plane(SLAB_SEED + box, i, box / 2)
        end do
    end function make_slab_batch

    ! plane i of a seed (data on the half k <= 0 inside the Nyquist disc, decaying with the radius)
    function seeded_plane( seed, i, nyq ) result(fpl)
        integer, intent(in) :: seed, i, nyq
        type(fplane_type) :: fpl
        real(real64)      :: amp
        integer           :: h, k
        allocate(fpl%cmplx_plane(-nyq:nyq, -nyq:0), fpl%ctfsq_plane(-nyq:nyq, -nyq:0))
        fpl%cmplx_plane = (0._real32, 0._real32)
        fpl%ctfsq_plane = 0._real32
        do k = -nyq, 0
            do h = -nyq, nyq
                if( h * h + k * k > nyq * (nyq + 1) ) cycle
                amp = 1._real64 / (1._real64 + real(h * h + k * k, real64) / real(nyq * nyq, real64))
                fpl%cmplx_plane(h, k) = cmplx(amp * (2._real64 * unit_of(seed, i, h + 50, 10 + k) - 1._real64), &
                    &amp * (2._real64 * unit_of(seed, i, h + 50, 100 + k) - 1._real64), real32)
                fpl%ctfsq_plane(h, k) = real(amp * (0.1_real64 + unit_of(seed, i, h + 50, 1000 + k)), real32)
            end do
        end do
        fpl%nyq          = nyq
        fpl%frlims       = 0
        fpl%frlims(1, :) = [-2 * nyq, 2 * nyq]
        fpl%frlims(2, :) = [-2 * nyq, 2 * (nyq - 1)]
    end function seeded_plane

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
