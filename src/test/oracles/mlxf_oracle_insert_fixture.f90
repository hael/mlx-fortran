!@descr: the insertion's fixture: planes of the gridding oracle and seeded planes, symmetry copies, SIMPLE's packing, references
! Plain Fortran over the gridding and projection oracles; it imports no MLX name and no toy. A case holds the disc's
! pixels in the oracle's loop order and, per plane copy, the rotation, the weight and every disc pixel's data (the
! conjugate of the mate where k > 0); a pixel within PROJ_TIE_MARGIN of a half-integer coordinate under a copy's
! rotation carries no data. The references: the oracle's accumulators in double precision, and the same deposits
! in double precision from the single-precision coordinates a form computes (an fma, or two roundings).
module mlxf_oracle_insert_fixture
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_fma
use mlxf_test_defs,         only: PROJ_TIE_MARGIN, INSERT_PROBE_SEED, FIXTURE_COORD_FMA, probe_case, fplane_type
use mlxf_oracle_gridding,   only: oracle_grid_plane, oracle_grid_lattice
use mlxf_oracle_projection, only: oracle_proj_stencil
use mlxf_test_reduce,       only: nan_maxval
use mlxf_test_random,       only: set_fixed_seed, seeded_random
implicit none

public :: disc_pixels, fill_pixels, drop_ties, oracle_case, seeded_case, oracle_insert, coordinate_floor
public :: symmetric_case, twofold_axis, pack_planes, case_subset, insert_reference, lattice_shape
private

real(real64), parameter :: PI         = acos(-1._real64)
! the oracle's accumulators: h from -HALO_LOW to n/2 + HALO, k and m from -(n/2 + HALO) to n/2 + HALO; the
! numerator's scale; the floor under which a pixel's data count as nothing
integer,      parameter :: HALO_LOW   = 3
integer,      parameter :: HALO       = 2
real(real64), parameter :: NUM_SCALE  = 4._real64
real(real32), parameter :: DATA_FLOOR = 1.e-10_real32
! the oracle's box of its three planes
integer,      parameter :: N_ORACLE   = 8

contains

    ! ---- the cases ---------------------------------------------------------------------------------------------

    ! the accumulators' extents of a box n: (n/2 + 6, n + 5, n + 5)
    pure function lattice_shape( n ) result(d)
        integer, intent(in) :: n
        integer :: d(3)
        d = [n / 2 + HALO_LOW + HALO + 1, n + 2 * HALO + 1, n + 2 * HALO + 1]
    end function lattice_shape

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

    ! the oracle's three planes at n = 8 (their own rotations, weights and data)
    function oracle_case() result(cs)
        type(probe_case)             :: cs
        type(oracle_grid_plane)      :: pl
        complex(real64), allocatable :: c(:,:)
        real(real64),    allocatable :: q(:,:)
        integer                      :: p
        cs%name = 'the oracle''s three planes, n=8'
        cs%n    = N_ORACLE
        cs%hk   = disc_pixels(cs%n)
        cs%npix = size(cs%hk, 2)
        allocate(cs%rot(3, 3, 3), cs%omega(3), cs%c(cs%npix, 3), cs%q(cs%npix, 3), cs%oc(cs%n+1, cs%n+1, 3), &
            &cs%oq(cs%n+1, cs%n+1, 3), c(cs%n+1, cs%n+1), q(cs%n+1, cs%n+1))
        do p = 1, 3
            call pl%new(p, cs%n)
            call pl%samples(c, q)
            cs%oc(:, :, p)  = c
            cs%oq(:, :, p)  = q
            cs%rot(:, :, p) = real(pl%rotation(), real32)
            cs%omega(p)     = real(pl%weight(), real32)
            call pl%kill()
            call drop_ties(cs, p)
            call fill_pixels(cs, p)
        end do
    end function oracle_case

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

    ! the point group of a twofold axis along z, as get_sym_rmat gives it: the identity, then the half turn
    pure function twofold_axis() result(smats)
        real(real32) :: smats(3, 3, 2)
        smats(:, :, 1) = reshape([1._real32, 0._real32, 0._real32, 0._real32, 1._real32, 0._real32, 0._real32, 0._real32, &
            &1._real32], [3, 3])
        smats(:, :, 2) = reshape([-1._real32, 0._real32, 0._real32, 0._real32, -1._real32, 0._real32, 0._real32, &
            &0._real32, 1._real32], [3, 3])
    end function twofold_axis

    ! the composite rotation of copy s of a particle's matrix r: r times the operator, the product in double
    ! precision rounded once to single precision (as the toy forms it)
    pure function composite( r, smat ) result(rc)
        real(real32), intent(in) :: r(3, 3), smat(3, 3)
        real(real32) :: rc(3, 3)
        rc = real(matmul(real(r, real64), real(smat, real64)), real32)
    end function composite

    ! the case of every plane's copies under the operators smats, in the order plane, then copy: a pixel near a
    ! tie under any copy's rotation loses its data in the plane and so in all its copies
    function symmetric_case( cs, smats ) result(cc)
        type(probe_case), intent(in) :: cs
        real(real32),     intent(in) :: smats(:,:,:)
        type(probe_case) :: cc, base
        integer          :: p, s, ns, np, j
        base = cs
        ns   = size(smats, 3)
        np   = size(cs%omega)
        do p = 1, np
            do s = 2, ns
                call drop_ties_under(base, p, composite(cs%rot(:, :, p), smats(:, :, s)))
            end do
            call fill_pixels(base, p)
        end do
        cc%name = trim(cs%name)//', copies'
        cc%n    = cs%n
        cc%npix = cs%npix
        cc%ntie = base%ntie
        cc%hk   = cs%hk
        allocate(cc%rot(3, 3, np * ns), cc%omega(np * ns), cc%c(cs%npix, np * ns), cc%q(cs%npix, np * ns), &
            &cc%oc(cs%n+1, cs%n+1, np * ns), cc%oq(cs%n+1, cs%n+1, np * ns))
        do p = 1, np
            do s = 1, ns
                j = s + ns * (p - 1)
                cc%rot(:, :, j) = composite(cs%rot(:, :, p), smats(:, :, s))
                cc%omega(j)     = base%omega(p)
                cc%c(:, j)      = base%c(:, p)
                cc%q(:, j)      = base%q(:, p)
                cc%oc(:, :, j)  = base%oc(:, :, p)
                cc%oq(:, :, j)  = base%oq(:, :, p)
            end do
        end do
    end function symmetric_case

    ! the planes idx(:) of a case, in that order
    function case_subset( cs, idx ) result(cc)
        type(probe_case), intent(in) :: cs
        integer,          intent(in) :: idx(:)
        type(probe_case) :: cc
        cc%name  = cs%name
        cc%n     = cs%n
        cc%npix  = cs%npix
        cc%ntie  = cs%ntie
        cc%hk    = cs%hk
        cc%rot   = cs%rot(:, :, idx)
        cc%omega = cs%omega(idx)
        cc%c     = cs%c(:, idx)
        cc%q     = cs%q(:, idx)
        cc%oc    = cs%oc(:, :, idx)
        cc%oq    = cs%oq(:, :, idx)
    end function case_subset

    ! the case's planes as SIMPLE prepares them: on the native lattice for k <= 0, h = -nyq .. nyq, k = -nyq .. 0,
    ! in single precision, with the padded limits of the disc the insertion reads (k up to nyq - 1 through mates)
    function pack_planes( cs ) result(fpls)
        type(probe_case), intent(in) :: cs
        type(fplane_type), allocatable :: fpls(:)
        integer                        :: p, nyq, h, k
        nyq = cs%n / 2
        allocate(fpls(size(cs%omega)))
        do p = 1, size(cs%omega)
            allocate(fpls(p)%cmplx_plane(-nyq:nyq, -nyq:0), fpls(p)%ctfsq_plane(-nyq:nyq, -nyq:0))
            do k = -nyq, 0
                do h = -nyq, nyq
                    fpls(p)%cmplx_plane(h, k) = cmplx(cs%oc(h+nyq+1, k+nyq+1, p), kind=real32)
                    fpls(p)%ctfsq_plane(h, k) = real(cs%oq(h+nyq+1, k+nyq+1, p), real32)
                end do
            end do
            fpls(p)%nyq       = nyq
            fpls(p)%frlims    = 0
            fpls(p)%frlims(1, :) = [-2 * nyq, 2 * nyq]
            fpls(p)%frlims(2, :) = [-2 * nyq, 2 * (nyq - 1)]
        end do
    end function pack_planes

    ! ---- the references ----------------------------------------------------------------------------------------

    ! the oracle's numerator and density of a case (the accumulators before compression, widened from the toy's
    ! single-precision inputs), and the sum of the numerator's |terms| per voxel (the data's moduli inserted)
    subroutine oracle_insert( cs, num, dens, scale )
        type(probe_case),             intent(in)  :: cs
        complex(real64), allocatable, intent(out) :: num(:)
        real(real64),    allocatable, intent(out) :: dens(:), scale(:)
        type(oracle_grid_lattice)    :: lat, lab
        complex(real64), allocatable :: acc(:,:,:)
        real(real64),    allocatable :: den(:,:,:), mags(:,:)
        integer                      :: p, nh, nk
        nh = cs%n / 2 + HALO_LOW + HALO + 1
        nk = cs%n + 2 * HALO + 1
        call lat%new(cs%n)
        call lab%new(cs%n)
        allocate(mags(cs%n+1, cs%n+1), acc(nh, nk, nk), den(nh, nk, nk))
        do p = 1, size(cs%omega)
            call lat%insert(cs%oc(:, :, p), cs%oq(:, :, p), real(cs%rot(:, :, p), real64), real(cs%omega(p), real64))
            mags = abs(cs%oc(:, :, p))
            call lab%insert(cmplx(mags, 0._real64, real64), cs%oq(:, :, p), real(cs%rot(:, :, p), real64), &
                &real(cs%omega(p), real64))
        end do
        acc   = lat%numerator()
        num   = reshape(acc, [size(acc)])
        den   = lat%density()
        dens  = reshape(den, [size(den)])
        acc   = lab%numerator()
        scale = reshape(real(acc), [size(acc)])
        call lat%kill()
        call lab%kill()
    end subroutine oracle_insert

    ! the density with the oracle's rule in double precision, but from coordinates rounded to single precision
    ! (h R(1, a) + k R(2, a) in float32, as a float32 kernel forms them): against the oracle's density, the floor
    ! that single-precision coordinates alone set on a voxel's error (reported, not judged)
    function coordinate_floor( cs, dens ) result(err)
        type(probe_case), intent(in) :: cs
        real(real64),     intent(in) :: dens(:)
        real(real64)              :: err
        real(real64), allocatable :: ref(:)
        real(real32)              :: l32
        real(real64)              :: w(3, 3), ww
        integer                   :: tap(3, 3), p, i, a, j1, j2, j3, nh, nk, hk2, v
        nh  = cs%n / 2 + HALO_LOW + HALO + 1
        nk  = cs%n + 2 * HALO + 1
        hk2 = cs%n / 2 + HALO
        allocate(ref(size(dens)), source=0._real64)
        do p = 1, size(cs%omega)
            do i = 1, cs%npix
                if( abs(real(cs%c(i, p))) + abs(aimag(cs%c(i, p))) <= DATA_FLOOR .and. cs%q(i, p) <= DATA_FLOOR ) cycle
                do a = 1, 3
                    l32 = cs%hk(1, i) * cs%rot(1, a, p)
                    l32 = l32 + cs%hk(2, i) * cs%rot(2, a, p)
                    call oracle_proj_stencil(real(l32, real64), tap(:, a), w(:, a))
                end do
                if( all(tap(:, 1) < 0) ) cycle
                do j3 = 1, 3
                    do j2 = 1, 3
                        do j1 = 1, 3
                            ww = w(j1, 1) * w(j2, 2) * w(j3, 3)
                            v  = 1 + (tap(j1, 1) + HALO_LOW) + nh * ((tap(j2, 2) + hk2) + nk * (tap(j3, 3) + hk2))
                            ref(v) = ref(v) + ww * real(cs%omega(p), real64) * real(cs%q(i, p), real64)
                        end do
                    end do
                end do
            end do
        end do
        err = nan_maxval(merge(abs(ref - dens) / max(dens, tiny(1._real64)), 0._real64, dens > 0._real64))
    end function coordinate_floor

    ! the oracle's deposits in double precision from the single-precision coordinates a form computes (rule:
    ! FIXTURE_COORD_FMA or FIXTURE_COORD_TWO, each operation rounded as stated, nothing left to the compiler); the
    ! numerator and the density on the accumulators, flat in Fortran order
    subroutine insert_reference( cs, rule, num, dens )
        type(probe_case),             intent(in)  :: cs
        integer,                      intent(in)  :: rule
        complex(real64), allocatable, intent(out) :: num(:)
        real(real64),    allocatable, intent(out) :: dens(:)
        real(real32) :: l32
        real(real64) :: w(3, 3), ww, om
        integer      :: tap(3, 3), d(3), p, i, a, j1, j2, j3, hk2, v
        d   = lattice_shape(cs%n)
        hk2 = cs%n / 2 + HALO
        allocate(num(product(d)), dens(product(d)))
        num  = (0._real64, 0._real64)
        dens = 0._real64
        do p = 1, size(cs%omega)
            om = real(cs%omega(p), real64)
            do i = 1, cs%npix
                if( abs(real(cs%c(i, p))) + abs(aimag(cs%c(i, p))) <= DATA_FLOOR .and. cs%q(i, p) <= DATA_FLOOR ) cycle
                do a = 1, 3
                    l32 = coordinate(cs%hk(1, i), cs%hk(2, i), cs%rot(1, a, p), cs%rot(2, a, p), rule)
                    call oracle_proj_stencil(real(l32, real64), tap(:, a), w(:, a))
                end do
                if( all(tap(:, 1) < 0) ) cycle
                do j3 = 1, 3
                    do j2 = 1, 3
                        do j1 = 1, 3
                            ww = w(j1, 1) * w(j2, 2) * w(j3, 3)
                            v  = 1 + (tap(j1, 1) + HALO_LOW) + d(1) * ((tap(j2, 2) + hk2) + d(2) * (tap(j3, 3) + hk2))
                            num(v)  = num(v) + ww * NUM_SCALE * om * cmplx(cs%c(i, p), kind=real64)
                            dens(v) = dens(v) + ww * om * real(cs%q(i, p), real64)
                        end do
                    end do
                end do
            end do
        end do
    end subroutine insert_reference

    ! h r1 + k r2 in single precision by a form's rule: the products exact in double precision, each rounding
    ! stated (the fma's one rounding of the exact sum of the second product and the rounded first)
    real(real32) function coordinate( h, k, r1, r2, rule )
        real(real32), intent(in) :: h, k, r1, r2
        integer,      intent(in) :: rule
        ! volatile: an optimiser that folds the round-once forms back to single precision would contract the sum
        ! of two products into an fma
        real(real32), volatile :: p1, p2
        p1 = real(real(h, real64) * real(r1, real64), real32)
        if( rule == FIXTURE_COORD_FMA )then
            coordinate = ieee_fma(k, r2, p1)
        else
            p2         = real(real(k, real64) * real(r2, real64), real32)
            coordinate = real(real(p1, real64) + real(p2, real64), real32)
        endif
    end function coordinate

end module mlxf_oracle_insert_fixture
