!@descr: host oracle of the gridding fixture the reconstruction oracles share: planes, the window's envelope, the half inverse
! The fixture: the projection oracle's phantom on an n-cube, its transform, and three planes with their CTF, weight,
! shift and noise variance; a plane's samples are the inputs of an insertion on its half k <= 0. The window's
! envelope per axis is w0 + 2 w1 cos(2 pi x / n), its reciprocal guarded below a floor, and the half inverse the
! real inverse transform of a stored half (h = 0 .. n/2) about the centre voxel. The self-check holds each to a
! closed form, a count or a direct sum.
module mlxf_oracle_gridding
use, intrinsic :: iso_fortran_env, only: real64
use mlxf_oracle_dft,        only: oracle_dft_3d, oracle_idft_3d, oracle_flat, oracle_rel_error
use mlxf_oracle_projection, only: oracle_proj_phantom, oracle_proj_rotation, oracle_proj_stencil, oracle_proj_expand
implicit none

public :: oracle_grid_plane, oracle_grid_envelope, oracle_grid_reciprocal, oracle_grid_half_inverse, oracle_grid_selfcheck
private

real(real64),             parameter :: TWOPI          = 2._real64 * acos(-1._real64)
complex(real64),          parameter :: CZERO          = (0._real64, 0._real64)
! the floor under which an envelope counts as nothing
real(real64),             parameter :: ENVELOPE_FLOOR = 1.e-8_real64
! the fixture's planes: the CTF 1 / (1 + (a h**2 + b h k + c k**2) / n**2) by its (a, b, c), the weight, the
! shift in pixels; the noise variance of plane i on shell s is 1 + (i + s) / 4
integer,                  parameter :: NPLANE         = 3

real(real64), parameter :: CTF_FORMS(3, NPLANE) = reshape([1._real64, 1._real64, 2._real64, 3._real64, -1._real64, &
                                                               1._real64, 2._real64, 2._real64, 4._real64], [3, NPLANE])

real(real64), parameter :: PLANE_WEIGHTS(NPLANE) = [1._real64, 0.75_real64, 1.25_real64]

real(real64), parameter :: PLANE_SHIFTS(2, NPLANE) = reshape([0.25_real64, -0.5_real64, -0.75_real64, 0.25_real64, &
                                                               0.5_real64, 0.375_real64], [2, NPLANE])

! the self-check: the two boxes; per box, the entries of a plane's given half that carry data
integer,                  parameter :: N_SMALL    = 4
integer,                  parameter :: N_LARGE    = 8
integer,                  parameter :: BAND(2)    = [13, 35]
real(real64),             parameter :: TOL_MATRIX = 1.e-12_real64
integer,                  parameter :: NCHECK     = 5
integer,                  parameter :: LABEL_LEN  = 24

character(len=LABEL_LEN), parameter :: CHECK_NAMES(NCHECK) = [character(len=LABEL_LEN) :: &
    'fixture counts', 'fixture transform', 'fixture planes', 'half inverse', 'guards']

real(real64), parameter :: CHECK_LIMITS(NCHECK) = [0._real64, TOL_MATRIX, TOL_MATRIX, TOL_MATRIX, 0._real64]

! one plane: its box, rotation, weight and shift, and on h, k = -n/2 .. n/2 its transform y, CTF t and noise
! variance s2
type :: oracle_grid_plane
    private
    integer                      :: n = 0
    real(real64)                 :: rot(3, 3) = 0._real64, omega = 0._real64, sh(2) = 0._real64
    complex(real64), allocatable :: y(:,:)
    real(real64),    allocatable :: t(:,:), s2(:,:)
    logical                      :: exists = .false.
  contains
    procedure :: new => plane_new
    procedure :: kill => plane_kill
    procedure :: set_data => plane_set_data
    procedure :: set_pose => plane_set_pose
    procedure :: box => plane_box
    procedure :: rotation => plane_rotation
    procedure :: weight => plane_weight
    procedure :: shift => plane_shift
    procedure :: observed => plane_observed
    procedure :: ctf => plane_ctf
    procedure :: variance => plane_variance
    procedure :: samples => plane_samples
end type oracle_grid_plane

contains

    ! plane iplane = 1, 2 or 3 of the fixture in a box of n: y = t exp(+i phi) Fv((h, k, 0) R) / n**3, with Fv the
    ! phantom's transform and phi = 2 pi (h s1 + k s2) / n, so that t exp(-i phi) y is t**2 Fv / n**3
    subroutine plane_new( self, iplane, n )
        class(oracle_grid_plane), intent(inout) :: self
        integer,                  intent(in)    :: iplane, n
        real(real64),    allocatable :: loc(:,:)
        complex(real64), allocatable :: f(:)
        real(real64)                 :: phi
        integer                      :: ip, h, k, s
        call self%kill()
        ip         = min(max(iplane, 1), NPLANE)
        self%n     = n
        self%rot   = oracle_proj_rotation(ip)
        self%omega = PLANE_WEIGHTS(ip)
        self%sh    = PLANE_SHIFTS(:, ip)
        allocate(self%y(-n/2:n/2, -n/2:n/2), self%t(-n/2:n/2, -n/2:n/2), self%s2(-n/2:n/2, -n/2:n/2), &
                 loc(3, (n+1)**2), f((n+1)**2))
        s = 0
        do k = -n / 2, n / 2
            do h = -n / 2, n / 2
                s             = s + 1
                loc(:, s)     = matmul(real([h, k, 0], real64), self%rot)
                self%t(h, k)  = 1._real64 / (1._real64 + (CTF_FORMS(1, ip) * real(h * h, real64) + CTF_FORMS(2, ip) * &
                                                         real(h * k, real64) + CTF_FORMS(3, ip) * real(k * k, real64)) / &
                                             real(n * n, real64))
                self%s2(h, k) = 1._real64 + real(ip + nint(sqrt(real(h * h + k * k, real64))), real64) / 4._real64
            end do
        end do
        f = oracle_grid_transform(oracle_grid_volume(n), loc)
        s = 0
        do k = -n / 2, n / 2
            do h = -n / 2, n / 2
                s            = s + 1
                phi          = TWOPI * (real(h, real64) * self%sh(1) + real(k, real64) * self%sh(2)) / real(n, real64)
                self%y(h, k) = self%t(h, k) * exp(cmplx(0._real64, phi, real64)) * f(s) / real(n, real64)**3
            end do
        end do
        self%exists = .true.
    end subroutine plane_new

    ! release the plane; idempotent
    subroutine plane_kill( self )
        class(oracle_grid_plane), intent(inout) :: self
        if( .not. self%exists ) return
        if( allocated(self%y) ) deallocate(self%y)
        if( allocated(self%t) ) deallocate(self%t)
        if( allocated(self%s2) ) deallocate(self%s2)
        self%n      = 0
        self%exists = .false.
    end subroutine plane_kill

    ! replace the transform, the CTF and the variance, each (n + 1, n + 1) with (h, k) at (h + n/2 + 1, k + n/2 + 1)
    subroutine plane_set_data( self, y, t, s2 )
        class(oracle_grid_plane), intent(inout) :: self
        complex(real64),          intent(in)    :: y(:,:)
        real(real64),             intent(in)    :: t(:,:), s2(:,:)
        self%y(:,:)  = y
        self%t(:,:)  = t
        self%s2(:,:) = s2
    end subroutine plane_set_data

    ! replace the rotation, the weight and the shift
    subroutine plane_set_pose( self, r, omega, shift )
        class(oracle_grid_plane), intent(inout) :: self
        real(real64),             intent(in)    :: r(3, 3), omega, shift(2)
        self%rot   = r
        self%omega = omega
        self%sh    = shift
    end subroutine plane_set_pose

    ! the box n
    pure function plane_box( self ) result(n)
        class(oracle_grid_plane), intent(in) :: self
        integer :: n
        n = self%n
    end function plane_box

    ! the rotation R(i,j)
    pure function plane_rotation( self ) result(r)
        class(oracle_grid_plane), intent(in) :: self
        real(real64) :: r(3, 3)
        r = self%rot
    end function plane_rotation

    ! the plane's weight omega
    pure function plane_weight( self ) result(omega)
        class(oracle_grid_plane), intent(in) :: self
        real(real64) :: omega
        omega = self%omega
    end function plane_weight

    ! the plane's shift (s1, s2) in pixels
    pure function plane_shift( self ) result(s)
        class(oracle_grid_plane), intent(in) :: self
        real(real64) :: s(2)
        s = self%sh
    end function plane_shift

    ! the plane's transform y, (h, k) at (h + n/2 + 1, k + n/2 + 1)
    pure function plane_observed( self ) result(y)
        class(oracle_grid_plane), intent(in) :: self
        complex(real64) :: y(self%n+1, self%n+1)
        y = self%y
    end function plane_observed

    ! the CTF t, indexed as the transform
    pure function plane_ctf( self ) result(t)
        class(oracle_grid_plane), intent(in) :: self
        real(real64) :: t(self%n+1, self%n+1)
        t = self%t
    end function plane_ctf

    ! the noise variance, indexed as the transform
    pure function plane_variance( self ) result(s2)
        class(oracle_grid_plane), intent(in) :: self
        real(real64) :: s2(self%n+1, self%n+1)
        s2 = self%s2
    end function plane_variance

    ! the inputs of the gridding insertion on the half k <= 0, (h, k) at (h + n/2 + 1, k + n/2 + 1):
    ! c = t exp(-i phi) y / s2 and q = t**2 / s2, both zero where nint(sqrt((2h)**2 + (2k)**2)) > n
    subroutine plane_samples( self, c, q )
        class(oracle_grid_plane), intent(in)  :: self
        complex(real64),          intent(out) :: c(:,:)
        real(real64),             intent(out) :: q(:,:)
        real(real64) :: phi
        integer      :: n, h, k
        n = self%n
        c = CZERO
        q = 0._real64
        do k = -n / 2, 0
            do h = -n / 2, n / 2
                if( nint(sqrt(real(4 * h * h + 4 * k * k, real64))) > n ) cycle
                phi                = TWOPI * (real(h, real64) * self%sh(1) + real(k, real64) * self%sh(2)) / real(n, real64)
                c(h+n/2+1, k+n/2+1) = self%t(h, k) * exp(cmplx(0._real64, -phi, real64)) * self%y(h, k) / self%s2(h, k)
                q(h+n/2+1, k+n/2+1) = self%t(h, k)**2 / self%s2(h, k)
            end do
        end do
    end subroutine plane_samples

    ! the projection oracle's phantom on the n-cube: the voxel at centred x = i - 1 - n/2 where the phantom has
    ! one, zero elsewhere
    pure function oracle_grid_volume( n ) result(v)
        integer, intent(in) :: n
        real(real64)              :: v(n, n, n)
        real(real64), allocatable :: ph(:,:,:)
        integer                   :: np, i1, i2, i3, j(3)
        allocate(ph, source=oracle_proj_phantom())
        np = size(ph, 1)
        v  = 0._real64
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    j = [i1, i2, i3] - n / 2 + np / 2
                    if( all(j >= 1 .and. j <= np) ) v(i1, i2, i3) = ph(j(1), j(2), j(3))
                end do
            end do
        end do
    end function oracle_grid_volume

    ! the transform of a cube at any frequencies q(:, s) of its n-grid, by direct sums:
    ! sum over the voxels of v(x) exp(-2 pi i q.x / n), x the centred coordinate
    pure function oracle_grid_transform( v, q ) result(f)
        real(real64), intent(in) :: v(:,:,:), q(:,:)
        complex(real64) :: f(size(q, 2))
        real(real64)    :: x(3)
        integer         :: n, s, i1, i2, i3
        n = size(v, 1)
        do s = 1, size(q, 2)
            f(s) = CZERO
            do i3 = 1, n
                do i2 = 1, n
                    do i1 = 1, n
                        x    = real([i1, i2, i3] - 1 - n / 2, real64)
                        f(s) = f(s) + v(i1, i2, i3) * exp(cmplx(0._real64, -TWOPI * dot_product(q(:, s), x) / &
                                                                real(n, real64), real64))
                    end do
                end do
            end do
        end do
    end function oracle_grid_transform

    ! the transform of the three-point window along one axis at offset d of a grid of the given period:
    ! w0 + 2 w1 cos(2 pi d / period), w0 and w1 the window's weights at an integer coordinate
    elemental function oracle_grid_envelope( d, period ) result(e)
        integer, intent(in) :: d, period
        real(real64) :: e, w(3)
        integer      :: h(3)
        call oracle_proj_stencil(0._real64, h, w)
        e = w(2) + (w(1) + w(3)) * cos(TWOPI * real(modulo(d, period), real64) / real(period, real64))
    end function oracle_grid_envelope

    ! 1 / e, and zero where |e| is below the envelope's floor
    elemental function oracle_grid_reciprocal( e ) result(r)
        real(real64), intent(in) :: e
        real(real64) :: r
        r = 0._real64
        if( .not. (abs(e) < ENVELOPE_FLOOR) ) r = 1._real64 / e
    end function oracle_grid_reciprocal

    ! the unnormalised real inverse transform of a stored half about the centre voxel: h < 0 from the conjugate
    ! mates, the planes h = 0 and n/2 as stored, the real part kept; voxel i holds the centred x = i - 1 - n/2
    function oracle_grid_half_inverse( p ) result(x)
        complex(real64), intent(in) :: p(:,:,:)
        real(real64)    :: x(size(p, 2), size(p, 2), size(p, 2))
        complex(real64) :: g(size(p, 2), size(p, 2), size(p, 2))
        integer         :: n, i1, i2, i3, j(3)
        n = size(p, 2)
        g = oracle_idft_3d(oracle_proj_expand(p)) * real(n, real64)**3
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    j             = 1 + modulo([i1, i2, i3] - 1 - n / 2, n)
                    x(i1, i2, i3) = real(g(j(1), j(2), j(3)))
                end do
            end do
        end do
    end function oracle_grid_half_inverse

    ! the checks against closed forms, counts and direct sums, as named largest errors and their limits; the
    ! fixture's checks run in both boxes and take the largest
    subroutine oracle_grid_selfcheck( labels, errors, limits )
        character(len=:), allocatable, intent(out) :: labels(:)
        real(real64),     allocatable, intent(out) :: errors(:), limits(:)
        allocate(character(len=LABEL_LEN) :: labels(NCHECK))
        allocate(errors(NCHECK), limits(NCHECK))
        labels = CHECK_NAMES
        limits = CHECK_LIMITS
        errors = 0._real64
        call check_fixture(N_SMALL, 1, errors(1:3))
        call check_fixture(N_LARGE, 2, errors(1:3))
        call check_hand_pixels(errors(3))
        call check_half_inverse(errors(4))
        call check_guards(errors(5))
    end subroutine oracle_grid_selfcheck

    ! the signed index -n/2 .. n/2 - 1 stored at position i of an n-grid
    pure function signed_index( i, n ) result(g)
        integer, intent(in) :: i, n
        integer :: g
        g = i - 1
        if( g >= n / 2 ) g = g - n
    end function signed_index

    ! the fixture in a box of n: the volume against the phantom's own voxels and the counts of the planes' data;
    ! the transform at the grid's frequencies against the DFT of the volume moved to the origin, and of a unit
    ! point against its phases; the planes' Friedel symmetry and the samples against t**2 Fv / (s2 n**3)
    subroutine check_fixture( n, ibox, err )
        integer,      intent(in)    :: n, ibox
        real(real64), intent(inout) :: err(3)
        type(oracle_grid_plane)      :: plane
        real(real64),    allocatable :: ph(:,:,:), v(:,:,:), q(:,:), loc(:,:), qs(:,:), t(:,:), s2(:,:)
        complex(real64), allocatable :: f(:,:,:), ref(:), y(:,:), c(:,:), fl(:)
        integer                      :: np, lo, nbad, i1, i2, i3, j(3), s, ip, h, k, x0(3)
        allocate(ph, source=oracle_proj_phantom())
        allocate(v(n, n, n), f(n, n, n), q(3, n**3), ref(n**3), y(n+1, n+1), c(n+1, n/2+1), qs(n+1, n/2+1), &
                 t(n+1, n+1), s2(n+1, n+1), loc(3, (n+1)*(n/2+1)), fl((n+1)*(n/2+1)))
        np = size(ph, 1)
        v  = oracle_grid_volume(n)
        ! the volume: the phantom's voxels at the same centred coordinates, zeros beyond them
        nbad = 0
        if( n <= np )then
            lo   = (np - n) / 2
            nbad = nbad + count(.not. (abs(v - ph(lo+1:lo+n, lo+1:lo+n, lo+1:lo+n)) <= 0._real64))
        else
            lo   = (n - np) / 2
            nbad = nbad + count(.not. (abs(v(lo+1:lo+np, lo+1:lo+np, lo+1:lo+np) - ph) <= 0._real64))
            if( count(abs(v) > 0._real64) /= np**3 ) nbad = nbad + 1
        endif
        ! the transform at the grid's own frequencies, against the DFT of the volume with its centre at the origin
        f = CZERO
        s = 0
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    j                   = 1 + modulo([i1, i2, i3] - 1 - n / 2, n)
                    f(j(1), j(2), j(3)) = cmplx(v(i1, i2, i3), 0._real64, real64)
                    s                   = s + 1
                    q(:, s)             = real([signed_index(i1, n), signed_index(i2, n), signed_index(i3, n)], real64)
                end do
            end do
        end do
        err(2) = max(err(2), oracle_rel_error(oracle_grid_transform(v, q), oracle_flat(oracle_dft_3d(f))))
        ! a unit point at centred x0 has the transform exp(-2 pi i q.x0 / n), at frequencies off the grid too
        x0                                       = [1, -2, 0]
        v                                        = 0._real64
        v(1+n/2+x0(1), 1+n/2+x0(2), 1+n/2+x0(3)) = 1._real64
        q                                        = 0.37_real64 * q + 0.125_real64
        do s = 1, n**3
            ref(s) = exp(cmplx(0._real64, -TWOPI * dot_product(q(:, s), real(x0, real64)) / real(n, real64), real64))
        end do
        err(2) = max(err(2), oracle_rel_error(oracle_grid_transform(v, q), ref))
        v      = oracle_grid_volume(n)
        do ip = 1, NPLANE
            call plane%new(ip, n)
            y  = plane%observed()
            t  = plane%ctf()
            s2 = plane%variance()
            call plane%samples(c, qs)
            ! the given half carries data on the band only; every pixel is the conjugate of its mate
            if( count(qs > 0._real64) /= BAND(ibox) ) nbad = nbad + 1
            if( count(abs(c) > 0._real64) > BAND(ibox) ) nbad = nbad + 1
            if( plane%box() /= n ) nbad = nbad + 1
            err(3) = max(err(3), oracle_rel_error(reshape(y(n+1:1:-1, n+1:1:-1), [(n+1)**2]), &
                                                  reshape(conjg(y), [(n+1)**2])))
            ! the samples: the shift's phase cancels, leaving t**2 Fv / (s2 n**3) and t**2 / s2 on the band
            s = 0
            do k = -n / 2, 0
                do h = -n / 2, n / 2
                    s         = s + 1
                    loc(:, s) = matmul(real([h, k, 0], real64), plane%rotation())
                end do
            end do
            fl = oracle_grid_transform(v, loc)
            s  = 0
            do k = 1, n / 2 + 1
                do h = 1, n + 1
                    s = s + 1
                    if( qs(h, k) > 0._real64 )then
                        fl(s) = t(h, k)**2 * fl(s) / (s2(h, k) * real(n, real64)**3)
                        if( abs(qs(h, k) - t(h, k)**2 / s2(h, k)) > TOL_MATRIX ) nbad = nbad + 1
                    else
                        fl(s) = CZERO
                    endif
                end do
            end do
            err(3) = max(err(3), oracle_rel_error(reshape(c, [size(c)]), fl))
            call plane%kill()
        end do
        err(1) = err(1) + real(nbad, real64)
    end subroutine check_fixture

    ! one pixel of each plane worked by hand, with its CTF, variance, phase and coordinate, the plane's weight and
    ! its shift typed as numbers: plane 1 at (2, -1) and plane 2 at (1, -2) in a box of 4, plane 3 at (2, -2)
    ! in a box of 8, where the shell nint(sqrt(8)) = 3 is not the truncated root
    subroutine check_hand_pixels( err )
        real(real64), intent(inout) :: err
        type(oracle_grid_plane)      :: plane
        complex(real64), allocatable :: y(:,:), c(:,:)
        real(real64),    allocatable :: q(:,:)
        complex(real64)              :: f(1), got(3), ref(3)
        real(real64)                 :: loc(3, 1), t(3), s2(3), phi(3), locs(3, 3), omega(3), shifts(2, 3)
        integer                      :: hk(2, 3), box(3), ip, n, i1, i2, j
        hk     = reshape([2, -1, 1, -2, 2, -2], [2, 3])
        box    = [4, 4, 8]
        t      = [0.8_real64, 0.64_real64, 0.8_real64]
        s2     = [1.75_real64, 2._real64, 2.5_real64]
        phi    = [TWOPI / 4._real64, -5._real64 * TWOPI / 16._real64, TWOPI / 32._real64]
        locs   = reshape([2._real64, -1._real64, 0._real64, -2._real64, -1._real64, 0._real64, -2._real64 / 13._real64, &
                          -14._real64 / 5._real64, -24._real64 / 65._real64], [3, 3])
        omega  = [1._real64, 0.75_real64, 1.25_real64]
        shifts = reshape([0.25_real64, -0.5_real64, -0.75_real64, 0.25_real64, 0.5_real64, 0.375_real64], [2, 3])
        do ip = 1, NPLANE
            n = box(ip)
            allocate(y(n+1, n+1), c(n+1, n/2+1), q(n+1, n/2+1))
            call plane%new(ip, n)
            y = plane%observed()
            call plane%samples(c, q)
            loc(:, 1) = locs(:, ip)
            f         = oracle_grid_transform(oracle_grid_volume(n), loc) / real(n, real64)**3
            i1        = hk(1, ip) + n / 2 + 1
            i2        = hk(2, ip) + n / 2 + 1
            got       = [y(i1, i2), c(i1, i2), cmplx(q(i1, i2), 0._real64, real64)]
            ref       = [t(ip) * exp(cmplx(0._real64, phi(ip), real64)) * f(1), t(ip)**2 * f(1) / s2(ip), &
                         cmplx(t(ip)**2 / s2(ip), 0._real64, real64)]
            do j = 1, 3
                err = max(err, oracle_rel_error(got(j:j), ref(j:j)))
            end do
            err = max(err, real_error([plane%weight(), plane%shift()], [omega(ip), shifts(:, ip)]))
            call plane%kill()
            deallocate(y, c, q)
        end do
    end subroutine check_hand_pixels

    ! the real inverse of a stored half that is no half of a Hermitian array, at n = 4, against the sum it stands
    ! for, each voxel once on the planes h = 0 and n/2 and twice between
    subroutine check_half_inverse( err )
        real(real64), intent(inout) :: err
        complex(real64), allocatable :: p(:,:,:)
        real(real64),    allocatable :: ref(:,:,:)
        real(real64)                 :: mu, ang
        integer                      :: n, i1, i2, i3, j1, j2, j3, x(3)
        n = N_SMALL
        allocate(p(n/2+1, n, n), ref(n, n, n))
        do j3 = 1, n
            do j2 = 1, n
                do j1 = 1, n / 2 + 1
                    p(j1, j2, j3) = cmplx(modulo(3 * j1 + 5 * j2 + 7 * j3, 11) - 5, modulo(4 * j1 + j2 + 6 * j3, 13) - 6, &
                                          real64) / 4._real64
                end do
            end do
        end do
        ref = 0._real64
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    x = [i1, i2, i3] - 1 - n / 2
                    do j3 = 1, n
                        do j2 = 1, n
                            do j1 = 1, n / 2 + 1
                                mu  = merge(1._real64, 2._real64, j1 == 1 .or. j1 == n / 2 + 1)
                                ang = TWOPI * real(dot_product([j1 - 1, signed_index(j2, n), signed_index(j3, n)], x), real64) / &
                                      real(n, real64)
                                ref(i1, i2, i3) = ref(i1, i2, i3) + mu * real(p(j1, j2, j3) * exp(cmplx(0._real64, ang, real64)))
                            end do
                        end do
                    end do
                end do
            end do
        end do
        err = max(err, real_error(reshape(oracle_grid_half_inverse(p), [n**3]), reshape(ref, [n**3])))
    end subroutine check_half_inverse

    ! the guarded reciprocal on typed values: zero below 1e-8 on either side, the plain reciprocal at 1e-8 and
    ! above; and the window's transform at zero offset, where the weights sum to one
    subroutine check_guards( err )
        real(real64), intent(inout) :: err
        real(real64) :: e(8), ref(8), got(8)
        integer      :: nbad
        e    = [1.e-9_real64, -5.e-9_real64, 1.e-8_real64, 0.5_real64, -0.25_real64, 9.9e-9_real64, -9.9e-9_real64, &
                2.e-8_real64]
        ref  = [0._real64, 0._real64, 1.e8_real64, 2._real64, -4._real64, 0._real64, 0._real64, 5.e7_real64]
        got  = oracle_grid_reciprocal(e)
        nbad = count(.not. (abs(got - ref) <= TOL_MATRIX * abs(ref)))
        if( .not. (abs(oracle_grid_envelope(0, N_SMALL) - 1._real64) <= TOL_MATRIX) ) nbad = nbad + 1
        if( .not. (abs(oracle_grid_envelope(N_LARGE, N_LARGE) - 1._real64) <= TOL_MATRIX) ) nbad = nbad + 1
        err = err + real(nbad, real64)
    end subroutine check_guards

    ! the largest |a - ref| relative to the largest |ref| of two real vectors; +Inf for a non-finite value
    pure function real_error( a, ref ) result(e)
        real(real64), intent(in) :: a(:), ref(:)
        real(real64) :: e
        e = oracle_rel_error(cmplx(a, 0._real64, real64), cmplx(ref, 0._real64, real64))
    end function real_error

end module mlxf_oracle_gridding
