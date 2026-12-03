!@descr: the connected chain's seeded fixture (test only): a Gaussian-blob phantom, two initial half maps, the references' rotations, and particles each made once as one image's transform, its Cartesian and polar forms taken from that transform; the checks of the forms and of a map against the phantom
! A particle is one real image of the box: the phantom's projection at its pose (the blobs' analytic transform on the
! plane (h, k, 0) R / box), its signed CTF, its shift's phase exp(+2 pi i (h s1 + k s2) / box) and its seeded noise,
! in the Cartesian calculator's normalization (a volume's transform over box**3). The Cartesian form is that transform;
! the polar section is sampled from it: the image's transform on the twice-padded lattice (exact, by the image's
! trigonometric interpolant), read by the projector's three-tap stencil per axis, in the same normalization (the
! projector's references are scaled back from the padded cube's to the box's, as the toy's gather does).
module mlxf_oracle_hybrid_fixture
use, intrinsic :: iso_fortran_env, only: real32, real64
!$ use omp_lib,             only: omp_get_max_threads, omp_get_thread_num
use mlxf_test_defs,         only: HYBRID_PLANT_SHIFT, HYBRID_NOISE_SHARE, HYBRID_MAP_NOISE, HYBRID_NBLOBS, &
                                  HYBRID_BLOB_RADIUS, HYBRID_BLOB_SIG, HYBRID_BLOB_SIG_MIN, OSMPL_PAD_FAC, &
                                  hybrid_fixture_spec, hybrid_fixture
use mlxf_oracle_projection, only: oracle_proj_stencil
use mlxf_oracle_neigh,      only: oracle_neigh_spiral
use mlxf_oracle_dft,        only: oracle_idft_1d
use mlxf_test_reduce,       only: nan_maxval
use mlxf_test_random,       only: set_fixed_seed, seeded_random
implicit none

public :: hybrid_fixture_make, hybrid_fixture_polar_error, hybrid_fixture_map_terms, hybrid_fixture_rotation
private

real(real64),    parameter :: PI    = acos(-1._real64)
real(real64),    parameter :: TWOPI = 2._real64 * PI
complex(real64), parameter :: CZERO = (0._real64, 0._real64)
! the particles drawn, then made under the team, in chunks of this many
integer,         parameter :: CHUNK = 256

! the phantom: per blob its centre (pixels from the box's centre, index box/2 + 1), width (pixels) and amplitude
type :: blobs
    real(real64) :: c(3, HYBRID_NBLOBS) = 0._real64
    real(real64) :: sig(HYBRID_NBLOBS)  = 0._real64
    real(real64) :: amp(HYBRID_NBLOBS)  = 0._real64
end type blobs

! what a chunk's particles are made from: the interpolation matrix a and its transpose, the chunk's first particle,
! its noise and every particle's CTF parameters
type :: chunk_inputs
    complex(real64), allocatable :: a(:,:), at(:,:), nz(:,:,:)
    real(real64),    allocatable :: cp(:,:)
    integer                      :: i0 = 1
end type chunk_inputs

! a thread's work: the image's transform x, the product t = a x and the padded lattice f = t a^T
type :: particle_work
    complex(real64), allocatable :: x(:,:), t(:,:), f(:,:)
end type particle_work

contains

    ! the fixture of spec: the draws in the order phantom, maps' noise, then per particle its rotation, shift, CTF and
    ! noise, all from spec%seed; the transforms of a chunk's particles are made by the team after its draws
    subroutine hybrid_fixture_make( spec, fx )
        type(hybrid_fixture_spec), intent(in)    :: spec
        type(hybrid_fixture),      intent(inout) :: fx
        type(blobs)                      :: bl
        type(chunk_inputs)               :: ci
        type(particle_work), allocatable :: w(:)
        real(real64),        allocatable :: u(:)
        real(real64)                     :: sn2, q(4)
        integer                          :: n, b2, nb, nj, np, i, i0, i1, ith, nthr, k, sh(2), g
        n   = spec%box
        b2  = n / 2
        nb  = b2 - 1
        nj  = 2 * spec%kfromto(2) + 2
        sh  = spec%share
        if( sh(1) < 1 ) sh = [1, spec%nptcls]
        np  = sh(2) - sh(1) + 1
        call clear(fx)
        fx%spec       = spec
        fx%spec%share = sh
        call set_fixed_seed(spec%seed)
        bl = draw_blobs(n)
        allocate(fx%phantom(n, n, n), fx%maps(n, n, n, 2))
        fx%phantom = real(phantom_volume(bl, n), real32)
        allocate(u(n * n * n))
        do k = 1, 2
            call seeded_random(u)
            fx%maps(:, :, :, k) = fx%phantom + real(HYBRID_MAP_NOISE * real(maxval(fx%phantom), real64) * &
                &reshape(2._real64 * u - 1._real64, [n, n, n]), real32)
        end do
        allocate(fx%rref(3, 3, spec%nrefs))
        fx%rref = real(spiral_rotations(spec%nrefs), real32)
        ! the noise's variance per pixel: a share of the mean power of the unrotated, unshifted, CTF-free projection
        ! over the band
        sn2 = HYBRID_NOISE_SHARE * band_power(bl, n, spec%kfromto)
        allocate(fx%sigma2(spec%kfromto(1):spec%kfromto(2), 2), fx%psigma2(spec%kfromto(1):spec%kfromto(2), 2))
        fx%sigma2  = real(sn2, real32)
        fx%psigma2 = real(sn2, real32)
        allocate(fx%id(np), fx%half(np), fx%rot(3, 3, np), fx%shift(2, np), fx%cart(-b2:b2, -b2:b2, np), &
            &fx%ctf(-b2:b2, -b2:b2, np), fx%pft(spec%pftsz, spec%kfromto(1):spec%kfromto(2), np), &
            &fx%pctf(spec%pftsz, spec%kfromto(1):spec%kfromto(2), np), ci%cp(2, np))
        ! the padded lattice's frequencies -nj..nj (half-integers of the box) from the image's frequencies -nb..nb
        ci%a  = interp_matrix(n, nb, nj)
        ci%at = transpose(ci%a)
        nthr  = 1
        !$ nthr = omp_get_max_threads()
        allocate(ci%nz(2 * nb + 1, 2 * nb + 1, CHUNK), w(nthr))
        do ith = 1, nthr
            allocate(w(ith)%x(2 * nb + 1, 2 * nb + 1), w(ith)%t(2 * nj + 1, 2 * nb + 1), w(ith)%f(2 * nj + 1, 2 * nj + 1))
        end do
        ! every particle's draws in the identifiers' order; those before the share are drawn and dropped
        do g = 1, sh(1) - 1
            call seeded_random(q)
            call seeded_random(q)
            call draw_noise(nb, sqrt(sn2), .false., ci%nz(:, :, 1))
        end do
        do i0 = 1, np, CHUNK
            ci%i0 = i0
            i1    = min(np, i0 + CHUNK - 1)
            do i = ci%i0, i1
                fx%id(i)   = sh(1) + i - 1
                fx%half(i) = 1 + modulo(fx%id(i) - 1, 2)
                call seeded_random(q)
                fx%rot(:, :, i) = quaternion_matrix([sqrt(1._real64 - q(1)) * sin(TWOPI * q(2)), sqrt(1._real64 - &
                    &q(1)) * cos(TWOPI * q(2)), sqrt(q(1)) * sin(TWOPI * q(3)), sqrt(q(1)) * cos(TWOPI * q(3))])
                call seeded_random(q)
                fx%shift(:, i) = 0._real64
                if( spec%l_shift ) fx%shift(:, i) = HYBRID_PLANT_SHIFT * (2._real64 * q(1:2) - 1._real64)
                ci%cp(:, i) = q(3:4)
                call draw_noise(nb, sqrt(sn2), spec%l_noise, ci%nz(:, :, i - ci%i0 + 1))
            end do
            !$omp parallel do default(shared) private(i, ith) schedule(static) proc_bind(close)
            do i = ci%i0, i1
                ith = 1
                !$ ith = omp_get_thread_num() + 1
                call make_particle(fx, bl, ci, i, w(ith))
            end do
            !$omp end parallel do
        end do
    end subroutine hybrid_fixture_make

    ! the fixture's arrays released
    subroutine clear( fx )
        type(hybrid_fixture), intent(inout) :: fx
        if( allocated(fx%phantom) ) deallocate(fx%phantom)
        if( allocated(fx%maps) ) deallocate(fx%maps)
        if( allocated(fx%rref) ) deallocate(fx%rref)
        if( allocated(fx%id) ) deallocate(fx%id, fx%half)
        if( allocated(fx%rot) ) deallocate(fx%rot, fx%shift)
        if( allocated(fx%cart) ) deallocate(fx%cart, fx%ctf)
        if( allocated(fx%pft) ) deallocate(fx%pft, fx%pctf)
        if( allocated(fx%sigma2) ) deallocate(fx%sigma2, fx%psigma2)
    end subroutine clear

    ! particle i: its CTF, its image's transform (the Cartesian form) and the polar section with its CTF, from the
    ! chunk's inputs ci, in the thread's work w (no allocation: the team calls it)
    subroutine make_particle( fx, bl, ci, i, w )
        type(hybrid_fixture), intent(inout) :: fx
        type(blobs),          intent(in)    :: bl
        type(chunk_inputs),   intent(in)    :: ci
        integer,              intent(in)    :: i
        type(particle_work),  intent(inout) :: w
        real(real64)    :: c, arg, qv(3), th, tp(2), w1(3), w2(3), cp(2)
        complex(real64) :: v
        integer         :: n, b2, nb, nj, h, k, p, kk, h1(3), h2(3), j1, j2, nrots, j
        n     = fx%spec%box
        b2    = n / 2
        nb    = b2 - 1
        nj    = (size(ci%a, 1) - 1) / 2
        nrots = 2 * fx%spec%pftsz
        cp    = ci%cp(:, i)
        j     = i - ci%i0 + 1
        fx%ctf(:, :, i)  = 0._real32
        fx%cart(:, :, i) = (0._real32, 0._real32)
        do k = -nb, nb
            do h = -nb, nb
                c   = ctf_value(cp, real(h * h + k * k, real64), b2, fx%spec%l_ctf)
                qv  = (real(h, real64) * fx%rot(1, :, i) + real(k, real64) * fx%rot(2, :, i)) / real(n, real64)
                arg = TWOPI * (real(h, real64) * fx%shift(1, i) + real(k, real64) * fx%shift(2, i)) / real(n, real64)
                v   = c * blob_transform(bl, qv) / real(n, real64)**3 * cmplx(cos(arg), sin(arg), real64)
                w%x(h + nb + 1, k + nb + 1) = v + ci%nz(h + nb + 1, k + nb + 1, j)
                fx%ctf(h, k, i)  = real(c, real32)
                fx%cart(h, k, i) = cmplx(w%x(h + nb + 1, k + nb + 1), kind=real32)
            end do
        end do
        ! the image's transform on the padded lattice, A X A^T, read by the projector's stencil at 2 p
        w%t = matmul(ci%a, w%x)
        w%f = matmul(w%t, ci%at)
        do kk = fx%spec%kfromto(1), fx%spec%kfromto(2)
            do p = 1, fx%spec%pftsz
                th = TWOPI * real(p - 1, real64) / real(nrots, real64)
                tp = real(OSMPL_PAD_FAC, real64) * real(kk, real64) * [sin(th), -cos(th)]
                call oracle_proj_stencil(tp(1), h1, w1)
                call oracle_proj_stencil(tp(2), h2, w2)
                v = CZERO
                do j2 = 1, 3
                    do j1 = 1, 3
                        v = v + w1(j1) * w2(j2) * w%f(h1(j1) + nj + 1, h2(j2) + nj + 1)
                    end do
                end do
                fx%pft(p, kk, i)  = cmplx(v, kind=real32)
                fx%pctf(p, kk, i) = real(ctf_value(cp, real(kk * kk, real64), b2, fx%spec%l_ctf), real32)
            end do
        end do
    end subroutine make_particle

    ! the matrix A (2 nj + 1, 2 nb + 1) whose product A X A^T is the transform on the padded lattice (frequencies j / 2)
    ! of the image of box n whose transform X has the frequencies -nb..nb: A(j, h) = (1 / n) sum_r exp(-2 pi i r (j / 2
    ! - h) / n), r = -n/2 .. n/2 - 1 (the origin at the box's centre)
    function interp_matrix( n, nb, nj ) result(a)
        integer, intent(in) :: n, nb, nj
        complex(real64), allocatable :: a(:,:)
        real(real64)                 :: arg
        integer                      :: j, h, r
        allocate(a(-nj:nj, -nb:nb), source=CZERO)
        do h = -nb, nb
            do j = -nj, nj
                do r = -n / 2, n / 2 - 1
                    arg     = -TWOPI * real(r, real64) * (0.5_real64 * real(j, real64) - real(h, real64)) / real(n, real64)
                    a(j, h) = a(j, h) + cmplx(cos(arg), sin(arg), real64)
                end do
                a(j, h) = a(j, h) / real(n, real64)
            end do
        end do
    end function interp_matrix

    ! seeded complex Gaussian noise of standard deviation sigma per component on -nb..nb, drawn on the half plane (h
    ! > 0, or h = 0 and k >= 0), its Friedel mate the conjugate, the centre real; zero without noise (the draws made)
    subroutine draw_noise( nb, sigma, l_noise, z )
        integer,         intent(in)  :: nb
        real(real64),    intent(in)  :: sigma
        logical,         intent(in)  :: l_noise
        complex(real64), intent(out) :: z(-nb:nb, -nb:nb)
        real(real64) :: u(2), r
        integer      :: h, k
        z = CZERO
        do k = -nb, nb
            do h = 0, nb
                if( h == 0 .and. k < 0 ) cycle
                call seeded_random(u)
                r = sigma * sqrt(-2._real64 * log(max(u(1), tiny(1._real64))))
                if( l_noise ) z(h, k) = cmplx(r * cos(TWOPI * u(2)), r * sin(TWOPI * u(2)), real64)
                if( h == 0 .and. k == 0 ) z(h, k) = cmplx(real(z(h, k)), 0._real64, real64)
                if( h > 0 .or. k > 0 ) z(-h, -k) = conjg(z(h, k))
            end do
        end do
    end subroutine draw_noise

    ! the CTF at squared radius r2 (pixels of the transform), the pose workflow's form: -sin(0.3 + u1 + (20 + 10 u2) r2 /
    ! b2**2); one without a CTF
    pure real(real64) function ctf_value( cp, r2, b2, l_ctf )
        real(real64), intent(in) :: cp(2), r2
        integer,      intent(in) :: b2
        logical,      intent(in) :: l_ctf
        ctf_value = 1._real64
        if( l_ctf ) ctf_value = -sin(0.3_real64 + cp(1) + (20._real64 + 10._real64 * cp(2)) * r2 / real(b2 * b2, real64))
    end function ctf_value

    ! the blobs: centres uniform in the ball of radius HYBRID_BLOB_RADIUS box, widths uniform in HYBRID_BLOB_SIG box
    ! (at least HYBRID_BLOB_SIG_MIN pixels), amplitudes uniform in [0.3, 1]
    function draw_blobs( n ) result(bl)
        integer, intent(in) :: n
        type(blobs)  :: bl
        real(real64) :: u(5), rad
        integer      :: b
        rad = HYBRID_BLOB_RADIUS * real(n, real64)
        do b = 1, HYBRID_NBLOBS
            do
                call seeded_random(u)
                bl%c(:, b) = (2._real64 * u(1:3) - 1._real64) * rad
                if( norm2(bl%c(:, b)) <= rad ) exit
            end do
            bl%sig(b) = max(HYBRID_BLOB_SIG_MIN, (HYBRID_BLOB_SIG(1) + (HYBRID_BLOB_SIG(2) - HYBRID_BLOB_SIG(1)) * u(4)) * &
                &real(n, real64))
            bl%amp(b) = 0.3_real64 + 0.7_real64 * u(5)
        end do
    end function draw_blobs

    ! the phantom on the box's voxels, the centre at index n/2 + 1
    function phantom_volume( bl, n ) result(v)
        type(blobs), intent(in) :: bl
        integer,     intent(in) :: n
        real(real64), allocatable :: v(:,:,:)
        real(real64)              :: r(3)
        integer                   :: i1, i2, i3, b
        allocate(v(n, n, n), source=0._real64)
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    r = real([i1, i2, i3] - 1 - n / 2, real64)
                    do b = 1, HYBRID_NBLOBS
                        v(i1, i2, i3) = v(i1, i2, i3) + bl%amp(b) * exp(-sum((r - bl%c(:, b))**2) / (2._real64 * &
                            &bl%sig(b)**2))
                    end do
                end do
            end do
        end do
    end function phantom_volume

    ! the phantom's continuous transform at q (cycles per pixel): per blob a (2 pi sig**2)**1.5 exp(-2 pi**2 sig**2
    ! |q|**2) exp(-2 pi i q c)
    pure complex(real64) function blob_transform( bl, q )
        type(blobs),  intent(in) :: bl
        real(real64), intent(in) :: q(3)
        real(real64) :: arg
        integer      :: b
        blob_transform = CZERO
        do b = 1, HYBRID_NBLOBS
            arg = -TWOPI * dot_product(q, bl%c(:, b))
            blob_transform = blob_transform + bl%amp(b) * (TWOPI * bl%sig(b)**2)**1.5_real64 * exp(-2._real64 * PI**2 * &
                &bl%sig(b)**2 * sum(q**2)) * cmplx(cos(arg), sin(arg), real64)
        end do
    end function blob_transform

    ! the mean power per pixel over the band of the projection along z, CTF-free and unshifted (Cartesian form)
    real(real64) function band_power( bl, n, kfromto )
        type(blobs), intent(in) :: bl
        integer,     intent(in) :: n, kfromto(2)
        real(real64) :: s, r
        integer      :: h, k, c
        s = 0._real64
        c = 0
        do k = -n / 2 + 1, n / 2 - 1
            do h = -n / 2 + 1, n / 2 - 1
                r = sqrt(real(h * h + k * k, real64))
                if( nint(r) < kfromto(1) .or. nint(r) > kfromto(2) ) cycle
                s = s + abs(blob_transform(bl, [real(h, real64), real(k, real64), 0._real64] / real(n, real64)) / &
                    &real(n, real64)**3)**2
                c = c + 1
            end do
        end do
        band_power = s / real(max(c, 1), real64)
    end function band_power

    ! the references' rotations: the spiral's directions (oracle_neigh_spiral) as Ry(theta) Rz(phi), as the reprojection
    ! workflow's spiral makes them
    function spiral_rotations( n ) result(rots)
        integer, intent(in) :: n
        real(real64), allocatable :: rots(:,:,:)
        real(real64)              :: v(3, n)
        integer                   :: i
        v = oracle_neigh_spiral(n)
        allocate(rots(3, 3, n))
        do i = 1, n
            rots(:, :, i) = hybrid_fixture_rotation(acos(max(-1._real64, min(1._real64, v(3, i)))), atan2(v(2, i), v(1, i)))
        end do
    end function spiral_rotations

    ! Ry(theta) Rz(phi) in the reprojection workflow's form: Rz with columns [c, -s, 0], [s, c, 0], [0, 0, 1], Ry with
    ! columns [c, 0, s], [0, 1, 0], [-s, 0, c]
    pure function hybrid_fixture_rotation( th, ph ) result(r)
        real(real64), intent(in) :: th, ph
        real(real64) :: r(3, 3), r1(3, 3), r2(3, 3)
        r1 = reshape([cos(ph), -sin(ph), 0._real64, sin(ph), cos(ph), 0._real64, 0._real64, 0._real64, 1._real64], [3, 3])
        r2 = reshape([cos(th), 0._real64, sin(th), 0._real64, 1._real64, 0._real64, -sin(th), 0._real64, cos(th)], [3, 3])
        r  = matmul(r2, r1)
    end function hybrid_fixture_rotation

    ! a uniform rotation from a unit quaternion (the pose workflow's form)
    pure function quaternion_matrix( q ) result(r)
        real(real64), intent(in) :: q(4)
        real(real64) :: r(3, 3)
        r(1, :) = [1._real64 - 2._real64 * (q(2)**2 + q(3)**2), 2._real64 * (q(1) * q(2) - q(3) * q(4)), &
                   &2._real64 * (q(1) * q(3) + q(2) * q(4))]
        r(2, :) = [2._real64 * (q(1) * q(2) + q(3) * q(4)), 1._real64 - 2._real64 * (q(1)**2 + q(3)**2), &
                   &2._real64 * (q(2) * q(3) - q(1) * q(4))]
        r(3, :) = [2._real64 * (q(1) * q(3) - q(2) * q(4)), 2._real64 * (q(2) * q(3) + q(1) * q(4)), &
                   &1._real64 - 2._real64 * (q(1)**2 + q(2)**2)]
    end function quaternion_matrix

    ! particle i's polar section against its image's direct transform at the same samples, in double: the image is the
    ! inverse transform of the Cartesian form (oracle_idft_1d by rows and columns), its transform at p the direct sum
    ! over the box; err the largest |section - transform| over the largest |transform|
    function hybrid_fixture_polar_error( fx, i ) result(err)
        type(hybrid_fixture), intent(in) :: fx
        integer,              intent(in) :: i
        real(real64)                 :: err
        complex(real64), allocatable :: z(:,:), img(:,:), d(:,:), s(:,:)
        real(real64)                 :: th, pv(2), arg
        integer                      :: n, b2, h, k, r1, r2, p, kk, nrots
        n     = fx%spec%box
        b2    = n / 2
        nrots = 2 * fx%spec%pftsz
        ! the transform in the DFT's order (frequency h at 1 + modulo(h, n)), then the image there (r at 1 + modulo(r, n))
        allocate(z(n, n), source=CZERO)
        do k = -b2, b2 - 1
            do h = -b2, b2 - 1
                z(1 + modulo(h, n), 1 + modulo(k, n)) = cmplx(fx%cart(h, k, i), kind=real64)
            end do
        end do
        allocate(img(n, n))
        do k = 1, n
            img(:, k) = oracle_idft_1d(z(:, k))
        end do
        do h = 1, n
            img(h, :) = oracle_idft_1d(img(h, :))
        end do
        allocate(d(fx%spec%pftsz, fx%spec%kfromto(1):fx%spec%kfromto(2)), s(fx%spec%pftsz, fx%spec%kfromto(1):fx%spec%kfromto(2)))
        do kk = fx%spec%kfromto(1), fx%spec%kfromto(2)
            do p = 1, fx%spec%pftsz
                th = TWOPI * real(p - 1, real64) / real(nrots, real64)
                pv = real(kk, real64) * [sin(th), -cos(th)]
                d(p, kk) = CZERO
                do r2 = -b2, b2 - 1
                    do r1 = -b2, b2 - 1
                        arg = -TWOPI * (pv(1) * real(r1, real64) + pv(2) * real(r2, real64)) / real(n, real64)
                        d(p, kk) = d(p, kk) + img(1 + modulo(r1, n), 1 + modulo(r2, n)) * cmplx(cos(arg), sin(arg), real64)
                    end do
                end do
                s(p, kk) = cmplx(fx%pft(p, kk, i), kind=real64)
            end do
        end do
        err = nan_maxval(abs(s - d)) / nan_maxval(abs(d))
    end function hybrid_fixture_polar_error

    ! a map against the phantom inside the sphere of radius rad (pixels, about index box/2 + 1): the least-squares
    ! amplitude a of the phantom in the map (sum m v / sum v v) and the relative residual |m - a v| / |a v|
    function hybrid_fixture_map_terms( fx, map, rad ) result(t)
        type(hybrid_fixture), intent(in) :: fx
        real(real32),         intent(in) :: map(:,:,:)
        real(real64),         intent(in) :: rad
        real(real64) :: t(2), smv, svv, smm, r2
        integer      :: n, i1, i2, i3
        n   = fx%spec%box
        smv = 0._real64
        svv = 0._real64
        smm = 0._real64
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    r2 = real((i1 - 1 - n / 2)**2 + (i2 - 1 - n / 2)**2 + (i3 - 1 - n / 2)**2, real64)
                    if( r2 > rad * rad ) cycle
                    smv = smv + real(map(i1, i2, i3), real64) * real(fx%phantom(i1, i2, i3), real64)
                    svv = svv + real(fx%phantom(i1, i2, i3), real64)**2
                    smm = smm + real(map(i1, i2, i3), real64)**2
                end do
            end do
        end do
        t(1) = smv / svv
        t(2) = sqrt(max(0._real64, smm - 2._real64 * t(1) * smv + t(1)**2 * svv)) / (abs(t(1)) * sqrt(svv))
    end function hybrid_fixture_map_terms

end module mlxf_oracle_hybrid_fixture
