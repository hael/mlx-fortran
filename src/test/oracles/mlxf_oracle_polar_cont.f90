!@descr: host oracle of the polar continuous solve: sections cut on polar samples with tilt derivatives, the shift, joint and view objectives by direct sums and Fourier interpolation, SIMPLE's three Gauss-Newton matrices, a bounded reference solve
! A half ring z(1:P, i) holds P = pftsz samples at angles theta_p = 2 pi (p - 1) / N, N = 2 P, of shell
! k = kfrom + i - 1, at the polar position (k sin theta, -k cos theta) of the section's frame; the full ring is
! z(p + P) = conj(z(p)). A section is cut from a real cube prepared by the pose oracle: the frame of tilts
! w = (w1, w2) is F = exp([w1, w2, 0]x) R, the sample reads the quadratic B-spline gather at twice F^T (q1, q2, 0),
! and its tilt derivatives follow the left increments of the frame. The objective at grid rotation j and shift s is
! the polar pair's Euclidean loss of the shifted ring rotated by j - 1 steps against the particle; at a fractional
! rotation index it is the Fourier interpolation of those N values, its gradient the interpolation of the grid
! derivatives and the derivative of the interpolation. Plain Fortran in double precision on intrinsic modules and
! the oracles; no fast transform and no memo.
module mlxf_oracle_polar_cont
use, intrinsic :: iso_fortran_env, only: int64, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite, ieee_value, ieee_quiet_nan
use mlxf_oracle_dft,          only: oracle_finite_or_inf
use mlxf_oracle_pose,         only: oracle_pose_reference, oracle_pose_gather, oracle_pose_euler, oracle_pose_rotate
use mlxf_oracle_polar_objfun, only: oracle_polar_pair
use mlxf_test_defs,           only: POLAR_CONT_SOLVES, oracle_polar_cont_spec, oracle_polar_cont_outcome
use mlxf_test_reduce,         only: nan_maxval, nan_max
implicit none

public :: oracle_polar_cont, oracle_polar_cont_frame, oracle_polar_cont_selfcheck
private

real(real64),             parameter :: PI             = acos(-1._real64)
real(real64),             parameter :: TWOPI          = 2._real64 * PI
complex(real64),          parameter :: CZERO          = (0._real64, 0._real64)
complex(real64),          parameter :: CI             = (0._real64, 1._real64)
real(real64),             parameter :: EPS            = epsilon(1._real64)
! the padding of the prepared cube (the pose oracle's)
integer,                  parameter :: PADFAC         = 2
! the series of the matrix exponential and of the left Jacobian: terms until one is below this, at most MAXTERM
real(real64),             parameter :: SERIES_TOL     = 1.e-20_real64
integer,                  parameter :: MAXTERM        = 40
! the variables of each solve (POLAR_CONT_SOLVES: shift, joint, view, in-frame)
integer,                  parameter :: NVARS(4)       = [2, 3, 5, 5]
! SIMPLE's step control of its Levenberg-Marquardt solve, restated
real(real64),             parameter :: MU_START       = 1.e-3_real64
real(real64),             parameter :: MULT_START     = 4._real64
real(real64),             parameter :: MU_MAX         = 1._real64 / EPS
real(real64),             parameter :: ACCEPT_RATIO   = 0.25_real64
real(real64),             parameter :: RELAX_RATIO    = 0.75_real64
real(real64),             parameter :: FLOOR2         = EPS**2
integer,                  parameter :: MAX_REJECT     = 8
! the central difference of the in-frame objective's gradient
real(real64),             parameter :: INFRAME_STEP   = 1.e-6_real64
! the self-check's fixture: box 16, half ring 16, shells 2 to 6, three Gaussian blobs (amplitude, centre, width) by
! columns, the drawn reference's Euler angles, the two planted poses (exact rotation steps: the zero-tilt one for the
! shift and joint solves, the tilted one for the view solve) and the displacement of their starts
integer,                  parameter :: FIX_BOX        = 16
integer,                  parameter :: FIX_PFTSZ      = 16
integer,                  parameter :: FIX_KFROMTO(2) = [2, 6]

real(real64), parameter :: FIX_BLOBS(5, 3) = reshape([1._real64, 1.25_real64, -0.75_real64, 0.5_real64, 1.1_real64, &
    -0.6_real64, -1.5_real64, 2._real64, -1.25_real64, 0.9_real64, 0.8_real64, 0.25_real64, 0.75_real64, 2.25_real64, &
    1.3_real64], [5, 3])

real(real64), parameter :: FIX_EULER(3) = [0.4_real64, 1.1_real64, -0.7_real64]

real(real64), parameter :: FIX_PLANT(5, 2) = reshape([0.7_real64, -0.4_real64, 5._real64, 0._real64, 0._real64, &
    -0.55_real64, 0.85_real64, 12._real64, 0.03_real64, -0.05_real64], [5, 2])

real(real64), parameter :: FIX_DISPLACE(5) = [0.35_real64, -0.3_real64, 0.4_real64, -0.02_real64, &
                                                          0.025_real64]

! the self-check: the steps of central differences, the least distance of a padded coordinate from a half-integer
! (a knot of the B-spline) where a difference is taken over the tilts, and the limits
real(real64),             parameter :: DIFF_STEP  = 1.e-5_real64
real(real64),             parameter :: HESS_STEP  = 1.e-4_real64
real(real64),             parameter :: MIN_MARGIN = 1.e-3_real64
real(real64),             parameter :: TOL_ROUTE  = 1.e-12_real64
real(real64),             parameter :: TOL_DIFF   = 1.e-7_real64
real(real64),             parameter :: TOL_SOLVE  = 1.e-6_real64
real(real64),             parameter :: REPORTED   = huge(1._real64)
integer,                  parameter :: NCHECK     = 20
integer,                  parameter :: LABEL_LEN  = 28

character(len=LABEL_LEN), parameter :: CHECK_NAMES(NCHECK) = [character(len=LABEL_LEN) :: &
    'counts', 'frame series vs rodrigues', 'jacobian vs differences', 'section hermitian', &
    'tilt derivatives vs diffs', 'grid objective three routes', 'interpolation at the grid', &
    'view gradient vs diffs', 'joint gradient vs diffs', 'shift gradient vs diffs', 'joint is view at zero tilt', &
    'shift is joint at the grid', 'in-frame at the grid', 'zero residual at planted', 'shift matrix vs hessian', &
    'joint matrix vs hessian', 'view matrix vs hessian', 'solve recovers planted', 'solve on a bound', &
    'solve rules']

real(real64), parameter :: CHECK_LIMITS(NCHECK) = [0._real64, TOL_ROUTE, TOL_DIFF, TOL_ROUTE, TOL_DIFF, TOL_ROUTE, &
    TOL_ROUTE, TOL_DIFF, TOL_DIFF, TOL_DIFF, TOL_ROUTE, TOL_ROUTE, TOL_ROUTE, TOL_ROUTE, TOL_DIFF, REPORTED, &
    REPORTED, TOL_SOLVE, 0._real64, 0._real64]

! one drawn reference and one particle: the prepared cube, the reference's rotation and its ring at zero tilt (or a
! supplied ring), the particle's half ring, CTF modulus and noise variances
type :: oracle_polar_cont
    private
    integer                      :: box = 0, pftsz = 0, nrots = 0, kfrom = 0, kto = 0, nk = 0
    complex(real64), allocatable :: cube(:,:,:), ring(:,:), ptcl(:,:)
    real(real64),    allocatable :: ctf(:,:), sigma2(:)
    real(real64)                 :: rref(3, 3) = 0._real64
    logical                      :: exists = .false., has_view = .false., has_ptcl = .false.
  contains
    procedure :: new => cont_new
    procedure :: kill => cont_kill
    procedure :: geometry => cont_geometry
    procedure :: set_view => cont_set_view
    procedure :: set_ring => cont_set_ring
    procedure :: get_ring => cont_get_ring
    procedure :: set_particle => cont_set_particle
    procedure :: wsq => cont_wsq
    procedure :: section => cont_section
    procedure :: model => cont_model
    procedure :: row => cont_row
    procedure :: shift_eval => cont_shift_eval
    procedure :: joint_eval => cont_joint_eval
    procedure :: view_eval => cont_view_eval
    procedure :: inframe_eval => cont_inframe_eval
    procedure :: shift_matrix => cont_shift_matrix
    procedure :: joint_matrix => cont_joint_matrix
    procedure :: view_matrix => cont_view_matrix
    procedure :: solve => cont_solve
end type oracle_polar_cont

contains

    ! ---- the problem -----------------------------------------------------------------------------------------------

    ! a problem from a real cube vol(box, box, box), box even, on the shells kfromto(1) .. kfromto(2) below box/2, with
    ! half rings of pftsz samples; no reference and no particle until set_view (or set_ring) and set_particle
    subroutine cont_new( self, vol, kfromto, pftsz )
        class(oracle_polar_cont), intent(inout) :: self
        real(real64),             intent(in)    :: vol(:,:,:)
        integer,                  intent(in)    :: kfromto(2), pftsz
        call self%kill()
        self%box   = size(vol, 1)
        self%pftsz = pftsz
        self%nrots = 2 * pftsz
        self%kfrom = kfromto(1)
        self%kto   = kfromto(2)
        self%nk    = kfromto(2) - kfromto(1) + 1
        allocate(self%cube(PADFAC*self%box, PADFAC*self%box, PADFAC*self%box))
        self%cube = oracle_pose_reference(vol)
        allocate(self%ring(pftsz, self%nk), self%ptcl(pftsz, self%nk), self%ctf(pftsz, self%nk), self%sigma2(self%nk))
        self%ring   = CZERO
        self%ptcl   = CZERO
        self%ctf    = 1._real64
        self%sigma2 = 1._real64
        self%exists = .true.
    end subroutine cont_new

    ! release the arrays; idempotent
    subroutine cont_kill( self )
        class(oracle_polar_cont), intent(inout) :: self
        if( .not. self%exists ) return
        deallocate(self%cube, self%ring, self%ptcl, self%ctf, self%sigma2)
        self%box      = 0
        self%pftsz    = 0
        self%nrots    = 0
        self%nk       = 0
        self%has_view = .false.
        self%has_ptcl = .false.
        self%exists   = .false.
    end subroutine cont_kill

    ! [pftsz, first shell, last shell, box]
    pure function cont_geometry( self ) result(g)
        class(oracle_polar_cont), intent(in) :: self
        integer :: g(4)
        g = [self%pftsz, self%kfrom, self%kto, self%box]
    end function cont_geometry

    ! the drawn reference's rotation; its ring is the section at zero tilt
    subroutine cont_set_view( self, rref )
        class(oracle_polar_cont), intent(inout) :: self
        real(real64),             intent(in)    :: rref(3, 3)
        complex(real64) :: dz(self%pftsz, self%nk, 2)
        if( .not. self%exists ) return
        self%rref     = rref
        self%has_view = .true.
        call self%section([0._real64, 0._real64], self%ring, dz)
    end subroutine cont_set_view

    ! the reference ring of the shift and joint objectives replaced by a supplied one (pftsz, nk)
    subroutine cont_set_ring( self, ring )
        class(oracle_polar_cont), intent(inout) :: self
        complex(real64),          intent(in)    :: ring(:,:)
        if( .not. self%exists ) return
        self%ring(:,:) = ring
    end subroutine cont_set_ring

    ! a copy of the reference ring of the shift and joint objectives
    function cont_get_ring( self ) result(ring)
        class(oracle_polar_cont), intent(in) :: self
        complex(real64) :: ring(self%pftsz, self%nk)
        ring = self%ring
    end function cont_get_ring

    ! the particle's half ring ptcl(pftsz, nk), its CTF modulus ctf(pftsz, nk) and the noise variances sigma2(nk)
    subroutine cont_set_particle( self, ptcl, ctf, sigma2 )
        class(oracle_polar_cont), intent(inout) :: self
        complex(real64),          intent(in)    :: ptcl(:,:)
        real(real64),             intent(in)    :: ctf(:,:), sigma2(:)
        if( .not. self%exists ) return
        self%ptcl(:,:)  = ptcl
        self%ctf(:,:)   = ctf
        self%sigma2(:)  = sigma2
        self%has_ptcl   = .true.
    end subroutine cont_set_particle

    ! the particle's weighted power, sum over shells of (k / sigma2) sum over the half ring of |X|**2
    pure function cont_wsq( self ) result(w)
        class(oracle_polar_cont), intent(in) :: self
        real(real64) :: w
        integer      :: i
        w = 0._real64
        do i = 1, self%nk
            w = w + weight(self, i) * sum(abs(self%ptcl(:, i))**2)
        end do
    end function cont_wsq

    ! ---- sections --------------------------------------------------------------------------------------------------

    ! the frame F = exp([w1, w2, 0]x) R of tilts omega and the left Jacobian's first two columns v(:, a): a change d of
    ! omega moves the frame by exp([v d]x) to first order; both by their power series
    pure subroutine oracle_polar_cont_frame( rref, omega, frame, v )
        real(real64), intent(in)  :: rref(3, 3), omega(2)
        real(real64), intent(out) :: frame(3, 3), v(3, 2)
        real(real64) :: w(3, 3), term(3, 3), expo(3, 3), jl(3, 3), fact
        integer      :: n, i
        w    = cross_matrix([omega(1), omega(2), 0._real64])
        expo = 0._real64
        jl   = 0._real64
        do i = 1, 3
            expo(i, i) = 1._real64
            jl(i, i)   = 1._real64
        end do
        ! term = w**n / n!: added to the exponential, and divided by n + 1 to the Jacobian's w**n / (n + 1)!
        term = expo
        do n = 1, MAXTERM
            term = matmul(term, w) / real(n, real64)
            fact = real(n + 1, real64)
            expo = expo + term
            jl   = jl + term / fact
            if( nan_maxval(abs(term)) < SERIES_TOL ) exit
        end do
        frame = matmul(expo, rref)
        v     = jl(:, 1:2)
    end subroutine oracle_polar_cont_frame

    ! the section at tilts omega of the drawn reference, sect(pftsz, nk), and its derivatives in the two tilts
    ! dsect(pftsz, nk, 2)
    subroutine cont_section( self, omega, sect, dsect )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: omega(2)
        complex(real64),          intent(out) :: sect(:,:), dsect(:,:,:)
        complex(real64) :: val, dv(3)
        real(real64)    :: frame(3, 3), v(3, 2), q(3), loc(3), dloc(3)
        integer         :: p, i, a
        call oracle_polar_cont_frame(self%rref, omega, frame, v)
        do i = 1, self%nk
            do p = 1, self%pftsz
                q   = position(angle(self, real(p - 1, real64)), self%kfrom + i - 1)
                loc = matmul(transpose(frame), q)
                call oracle_pose_gather(self%cube, real(PADFAC, real64) * loc, val, dv)
                sect(p, i) = val
                ! d loc / d omega_a = ([v_a]x F)^T q = -F^T (v_a x q); the gradient per native unit is PADFAC dv
                do a = 1, 2
                    dloc = -matmul(transpose(frame), cross(v(:, a), q))
                    dsect(p, i, a) = real(PADFAC, real64) * sum(dv * dloc)
                end do
            end do
        end do
    end subroutine cont_section

    ! the in-frame model ring z(pftsz, nk) at x = (shift x, shift y, rotation index, tilt x, tilt y): sample p reads
    ! the section of tilts (x4, x5) at angle theta_p - (x3 - 1) 2 pi / N, times the shift's phase at that angle; at an
    ! integer rotation index it is the shifted section rotated by x3 - 1 steps
    subroutine cont_model( self, x, z )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: x(5)
        complex(real64),          intent(out) :: z(:,:)
        complex(real64) :: val, dv(3)
        real(real64)    :: frame(3, 3), v(3, 2), q(3), theta
        integer         :: p, i
        call oracle_polar_cont_frame(self%rref, x(4:5), frame, v)
        do i = 1, self%nk
            do p = 1, self%pftsz
                theta = angle(self, real(p - 1, real64) - (x(3) - 1._real64))
                q     = position(theta, self%kfrom + i - 1)
                call oracle_pose_gather(self%cube, real(PADFAC, real64) * matmul(transpose(frame), q), val, dv)
                z(p, i) = phase(self, theta, self%kfrom + i - 1, x(1:2)) * val
            end do
        end do
    end subroutine cont_model

    ! ---- objectives ------------------------------------------------------------------------------------------------

    ! the objective at every grid rotation, l(N), of the reference ring shifted by shift, or of the section at tilts
    ! omega when it is present
    subroutine cont_row( self, shift, l, omega )
        class(oracle_polar_cont), intent(in)           :: self
        real(real64),             intent(in)           :: shift(2)
        real(real64),             intent(out)          :: l(:)
        real(real64),             optional, intent(in) :: omega(2)
        complex(real64) :: z(self%pftsz, self%nk), dz(self%pftsz, self%nk, 2)
        real(real64)    :: g(self%nrots, 3)
        if( present(omega) )then
            call self%section(omega, z, dz)
        else
            z = self%ring
        endif
        call grid_terms(self, z, dz(:,:, 1:0), shift, g)
        l(1:self%nrots) = g(:, 1)
    end subroutine cont_row

    ! the shift objective at grid rotation irot and its gradient in the two shifts
    subroutine cont_shift_eval( self, irot, shift, f, g )
        class(oracle_polar_cont), intent(in)  :: self
        integer,                  intent(in)  :: irot
        real(real64),             intent(in)  :: shift(2)
        real(real64),             intent(out) :: f, g(2)
        complex(real64) :: dz(self%pftsz, self%nk, 0)
        real(real64)    :: t(self%nrots, 3)
        call grid_terms(self, self%ring, dz, shift, t)
        f = t(irot, 1)
        g = t(irot, 2:3)
    end subroutine cont_shift_eval

    ! the joint objective at x = (shift x, shift y, rotation index) and its gradient
    subroutine cont_joint_eval( self, x, f, g )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: x(3)
        real(real64),             intent(out) :: f, g(3)
        complex(real64) :: dz(self%pftsz, self%nk, 0)
        real(real64)    :: t(self%nrots, 3), d
        call grid_terms(self, self%ring, dz, x(1:2), t)
        call interpolate(self, t(:, 1), x(3) - 1._real64, f, g(3))
        call interpolate(self, t(:, 2), x(3) - 1._real64, g(1), d)
        call interpolate(self, t(:, 3), x(3) - 1._real64, g(2), d)
    end subroutine cont_joint_eval

    ! the view objective at x = (shift x, shift y, rotation index, tilt x, tilt y) and its gradient
    subroutine cont_view_eval( self, x, f, g )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: x(5)
        real(real64),             intent(out) :: f, g(5)
        complex(real64) :: z(self%pftsz, self%nk), dz(self%pftsz, self%nk, 2)
        real(real64)    :: t(self%nrots, 5), d
        integer         :: c
        call self%section(x(4:5), z, dz)
        call grid_terms(self, z, dz, x(1:2), t)
        call interpolate(self, t(:, 1), x(3) - 1._real64, f, g(3))
        do c = 2, 5
            call interpolate(self, t(:, c), x(3) - 1._real64, g(merge(c - 1, c, c <= 3)), d)
        end do
    end subroutine cont_view_eval

    ! the view objective with the in-plane rotation inside the frame: the particle against the in-frame model at x,
    ! no series
    subroutine cont_inframe_eval( self, x, f )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: x(5)
        real(real64),             intent(out) :: f
        complex(real64) :: z(self%pftsz, self%nk)
        integer         :: i
        call self%model(x, z)
        f = 0._real64
        do i = 1, self%nk
            f = f + weight(self, i) * sum(abs(self%ctf(:, i) * z(:, i) - self%ptcl(:, i))**2)
        end do
        f = f / self%wsq()
    end subroutine cont_inframe_eval

    ! ---- SIMPLE's Gauss-Newton matrices, by direct sums -----------------------------------------------------------

    ! the shift solve's matrix at grid rotation irot, which does not depend on the shift: 2 / W times the sum over
    ! shells (weight k / sigma2) and the particle's half ring of CTF**2 |REF|**2 a a^T at the ring partner, a = (a_x, a_y)
    ! the shift's phase constants
    subroutine cont_shift_matrix( self, irot, curv )
        class(oracle_polar_cont), intent(in)  :: self
        integer,                  intent(in)  :: irot
        real(real64),             intent(out) :: curv(2, 2)
        real(real64) :: a(2), amp2, g(2, 2)
        integer      :: i, p, q
        curv = 0._real64
        do i = 1, self%nk
            g = 0._real64
            do p = 1, self%pftsz
                q = 1 + modulo(p - irot, self%nrots)
                if( q > self%pftsz ) q = q - self%pftsz
                a    = phase_constants(self, q, self%kfrom + i - 1)
                amp2 = abs(self%ring(q, i))**2 * self%ctf(p, i)**2
                g    = g + amp2 * spread(a, 2, 2) * spread(a, 1, 2)
            end do
            curv = curv + weight(self, i) * g
        end do
        curv = 2._real64 * curv / self%wsq()
    end subroutine cont_shift_matrix

    ! the joint solve's matrix at x = (shift x, shift y, rotation index): SIMPLE's formula on the reference ring
    subroutine cont_joint_matrix( self, x, curv )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: x(3)
        real(real64),             intent(out) :: curv(3, 3)
        complex(real64) :: dz(self%pftsz, self%nk, 0)
        call gn_matrix(self, self%ring, dz, x, curv)
    end subroutine cont_joint_matrix

    ! the view solve's matrix at x = (shift x, shift y, rotation index, tilt x, tilt y): SIMPLE's formula on the section
    ! at the tilts with its two tilt columns
    subroutine cont_view_matrix( self, x, curv )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: x(5)
        real(real64),             intent(out) :: curv(5, 5)
        complex(real64) :: z(self%pftsz, self%nk), dz(self%pftsz, self%nk, 2)
        call self%section(x(4:5), z, dz)
        call gn_matrix(self, z, dz, x(1:3), curv)
    end subroutine cont_view_matrix

    ! ---- the reference solve ---------------------------------------------------------------------------------------

    ! SIMPLE's damped Gauss-Newton solve within the box of spec, written out here: the start projected into the box;
    ! per iteration a coordinate on a bound with its gradient pointing outward frozen, the stationary test on the free
    ! gradient, a coordinate with zero gradient and curvature given a unit diagonal, the damping mu max(C_ii, sqrt(eps)
    ! max|C|, eps**2), a Cholesky solve whose pivot at or below sqrt(eps) max|A| rejects, the step clipped to the box,
    ! the predicted reduction's tests, the trial clamped into the box, the acceptance and relaxation ratios, the
    ! damping's growth, eight rejections in a row, maxits. x holds the start and returns the solution
    subroutine cont_solve( self, spec, x, outcome )
        class(oracle_polar_cont),        intent(in)    :: self
        type(oracle_polar_cont_spec),    intent(in)    :: spec
        real(real64),                    intent(inout) :: x(:)
        type(oracle_polar_cont_outcome), intent(out)   :: outcome
        real(real64) :: lo(NVARS(spec%mode)), up(NVARS(spec%mode)), g(NVARS(spec%mode)), d(NVARS(spec%mode))
        real(real64) :: c(NVARS(spec%mode), NVARS(spec%mode)), cm(NVARS(spec%mode), NVARS(spec%mode))
        real(real64) :: a(NVARS(spec%mode), NVARS(spec%mode)), gm(NVARS(spec%mode)), xt(NVARS(spec%mode))
        real(real64) :: gt(NVARS(spec%mode)), ct(NVARS(spec%mode), NVARS(spec%mode))
        real(real64) :: gc(NVARS(spec%mode), NVARS(spec%mode) + 1)
        real(real64) :: f, ft, mu, mult, tol, pred, actual, ratio, cs
        logical      :: free(NVARS(spec%mode)), ok, bounded
        integer      :: n, i, it, nrej
        n  = NVARS(spec%mode)
        lo = spec%lower(1:n)
        up = spec%upper(1:n)
        x(1:n) = min(max(x(1:n), lo), up)
        call terms(self, spec, x(1:n), f, gc)
        g = gc(:, 1)
        c = gc(:, 2:)
        outcome%f0     = f
        outcome%f      = f
        outcome%nevals = 1
        ! a start with non-finite terms ends the solve before an iteration
        if( .not. (ieee_is_finite(f) .and. all(ieee_is_finite(g)) .and. all(ieee_is_finite(c))) ) return
        tol  = spec%factr * EPS
        mu   = MU_START
        mult = MULT_START
        nrej = 0
        bounded = .false.
        do it = 1, spec%maxits
            outcome%niter = it
            do i = 1, n
                free(i) = .not. ((x(i) <= lo(i) .and. g(i) > 0._real64) .or. (x(i) >= up(i) .and. g(i) < 0._real64))
            end do
            gm = merge(g, 0._real64, free)
            cm = c
            do i = 1, n
                if( free(i) ) cycle
                cm(i, :) = 0._real64
                cm(:, i) = 0._real64
                cm(i, i) = 1._real64
            end do
            if( sqrt(sum(gm**2)) < spec%pgtol )then
                outcome%converged = .true.
                exit
            endif
            do i = 1, n
                if( abs(gm(i)) > 0._real64 .or. abs(cm(i, i)) > 0._real64 ) cycle
                cm(i, :) = 0._real64
                cm(:, i) = 0._real64
                cm(i, i) = 1._real64
            end do
            cs = nan_max(nan_maxval(abs(cm)), FLOOR2)
            a  = cm
            do i = 1, n
                a(i, i) = a(i, i) + mu * max(cm(i, i), sqrt(EPS) * cs, FLOOR2)
            end do
            call cholesky_solve(a, -gm, d, ok)
            if( .not. ok )then
                call grow(mu, mult, nrej)
                if( nrej >= MAX_REJECT ) exit
                cycle
            endif
            do i = 1, n
                if( x(i) + d(i) < lo(i) )then
                    d(i)    = lo(i) - x(i)
                    bounded = .true.
                else if( x(i) + d(i) > up(i) )then
                    d(i)    = up(i) - x(i)
                    bounded = .true.
                endif
            end do
            pred = -dot_product(g, d) - 0.5_real64 * dot_product(d, matmul(c, d))
            if( .not. ieee_is_finite(pred) ) exit
            if( pred <= 0._real64 )then
                call grow(mu, mult, nrej)
                if( nrej >= MAX_REJECT ) exit
                cycle
            endif
            if( pred < tol * max(abs(f), FLOOR2) )then
                ! a stop below the resolved reduction converges unless nothing was accepted and a trial was clipped
                outcome%converged = outcome%naccepted > 0 .or. .not. bounded
                exit
            endif
            xt = min(max(x(1:n) + d, lo), up)
            call terms(self, spec, xt, ft, gc)
            gt = gc(:, 1)
            ct = gc(:, 2:)
            outcome%nevals = outcome%nevals + 1
            actual = f - ft
            ratio  = actual / pred
            ok = ieee_is_finite(ft) .and. all(ieee_is_finite(gt)) .and. all(ieee_is_finite(ct))
            if( ok .and. actual > 0._real64 .and. ratio >= ACCEPT_RATIO )then
                if( ratio > RELAX_RATIO ) mu = max(mu / 2._real64, EPS)
                ok     = actual / max(abs(f), FLOOR2) < tol
                x(1:n) = xt
                f      = ft
                g      = gt
                c      = ct
                outcome%naccepted = outcome%naccepted + 1
                nrej = 0
                mult = MULT_START
                if( ok )then
                    outcome%converged = .true.
                    exit
                endif
            else
                call grow(mu, mult, nrej)
                if( nrej >= MAX_REJECT ) exit
            endif
        end do
        outcome%f = f
    end subroutine cont_solve

    ! ---- the self-check --------------------------------------------------------------------------------------------

    ! the checks against a second route, hand rules, central differences, the zero residual at a planted pose and the
    ! reference solve, as named largest errors and their limits; a limit is not applied here, and a matrix's distance
    ! from the finite-difference Hessian of a rule that is not a derivative is reported under the largest real
    subroutine oracle_polar_cont_selfcheck( labels, errors, limits )
        character(len=:), allocatable, intent(out) :: labels(:)
        real(real64),     allocatable, intent(out) :: errors(:), limits(:)
        type(oracle_polar_cont) :: prob
        allocate(character(len=LABEL_LEN) :: labels(NCHECK))
        allocate(errors(NCHECK), limits(NCHECK))
        labels = CHECK_NAMES
        limits = CHECK_LIMITS
        errors = 0._real64
        call fixture_problem(prob, 2)
        call check_counts(prob, errors(1))
        call check_frame(errors(2:3))
        call check_section(prob, errors(4:5))
        call check_routes(prob, errors(6:7))
        call check_gradients(prob, errors(8:10))
        call check_identities(prob, errors(11:14))
        call check_matrices(prob, errors(15:17))
        call check_solves(prob, errors(18:20))
        call prob%kill()
    end subroutine oracle_polar_cont_selfcheck

    ! the sizes: N = 2 P, the shells, the cube's side, and every polar position on its shell's circle
    subroutine check_counts( prob, err )
        type(oracle_polar_cont), intent(in)    :: prob
        real(real64),            intent(inout) :: err
        real(real64) :: q(3)
        integer      :: p, i, nbad
        nbad = 0
        if( prob%nrots /= 2 * FIX_PFTSZ .or. prob%nk /= FIX_KFROMTO(2) - FIX_KFROMTO(1) + 1 ) nbad = nbad + 1
        if( size(prob%cube, 1) /= PADFAC * FIX_BOX ) nbad = nbad + 1
        if( any(prob%geometry() /= [FIX_PFTSZ, FIX_KFROMTO(1), FIX_KFROMTO(2), FIX_BOX]) ) nbad = nbad + 1
        do i = 1, prob%nk
            do p = 1, prob%pftsz
                q = position(angle(prob, real(p - 1, real64)), prob%kfrom + i - 1)
                if( abs(norm2(q) - real(prob%kfrom + i - 1, real64)) > 1.e-13_real64 .or. abs(q(3)) > 0._real64 ) &
                    &nbad = nbad + 1
            end do
        end do
        err = real(nbad, real64)
    end subroutine check_counts

    ! the frame's series against the pose oracle's Rodrigues formula (exp([w]x) R = (R^T exp(-[w]x))^T), and the
    ! Jacobian's columns against central differences of the frame: dF F^T = [v_a]x d omega_a
    subroutine check_frame( err )
        real(real64), intent(inout) :: err(2)
        real(real64), parameter :: OMEGAS(2, 4) = reshape([0._real64, 0._real64, 0.03_real64, -0.05_real64, &
            0.2_real64, 0.15_real64, -1.1_real64, 0.7_real64], [2, 4])
        real(real64)            :: r(3, 3), rt(3, 3), f(3, 3), v(3, 2), fp(3, 3), fm(3, 3), vp(3, 2), e(2), dfdt(3, 3)
        integer                 :: iw, a
        r  = oracle_pose_euler(FIX_EULER(1), FIX_EULER(2), FIX_EULER(3))
        rt = transpose(r)
        do iw = 1, size(OMEGAS, 2)
            call oracle_polar_cont_frame(r, OMEGAS(:, iw), f, v)
            err(1) = nan_max(err(1), oracle_finite_or_inf(nan_maxval(abs(f - transpose(oracle_pose_rotate(rt, &
                &-[OMEGAS(1, iw), OMEGAS(2, iw), 0._real64]))))))
            do a = 1, 2
                e    = 0._real64
                e(a) = DIFF_STEP
                call oracle_polar_cont_frame(r, OMEGAS(:, iw) + e, fp, vp)
                call oracle_polar_cont_frame(r, OMEGAS(:, iw) - e, fm, vp)
                dfdt   = matmul((fp - fm) / (2._real64 * DIFF_STEP), transpose(f))
                err(2) = nan_max(err(2), oracle_finite_or_inf(nan_maxval(abs(dfdt - cross_matrix(v(:, a))))))
            end do
        end do
    end subroutine check_frame

    ! the half ring's Friedel mates (the gather at theta + pi is the conjugate), and the tilt derivatives against central
    ! differences of the section at the samples whose padded coordinates stay MIN_MARGIN from a knot
    subroutine check_section( prob, err )
        type(oracle_polar_cont), intent(in)    :: prob
        real(real64),            intent(inout) :: err(2)
        complex(real64) :: s(prob%pftsz, prob%nk), ds(prob%pftsz, prob%nk, 2), sp(prob%pftsz, prob%nk)
        complex(real64) :: sm(prob%pftsz, prob%nk), dd(prob%pftsz, prob%nk, 2), val, dv(3)
        real(real64)    :: frame(3, 3), v(3, 2), q(3), omega(2), e(2), worst, scale
        logical         :: keep(prob%pftsz, prob%nk)
        integer         :: p, i, a
        omega = FIX_PLANT(4:5, 2)
        call prob%section(omega, s, ds)
        call oracle_polar_cont_frame(prob%rref, omega, frame, v)
        worst = 0._real64
        do i = 1, prob%nk
            do p = 1, prob%pftsz
                q = position(angle(prob, real(p - 1 + prob%pftsz, real64)), prob%kfrom + i - 1)
                call oracle_pose_gather(prob%cube, real(PADFAC, real64) * matmul(transpose(frame), q), val, dv)
                worst = nan_max(worst, oracle_finite_or_inf(abs(val - conjg(s(p, i)))))
            end do
        end do
        err(1) = nan_max(err(1), oracle_finite_or_inf(worst / nan_maxval(abs(s))))
        keep = margins(prob, omega) > MIN_MARGIN
        do a = 1, 2
            e    = 0._real64
            e(a) = DIFF_STEP
            call prob%section(omega + e, sp, dd)
            call prob%section(omega - e, sm, dd)
            scale  = nan_maxval(abs(ds(:,:, a)))
            worst  = nan_maxval(merge(abs((sp - sm) / (2._real64 * DIFF_STEP) - ds(:,:, a)), 0._real64, keep))
            err(2) = nan_max(err(2), oracle_finite_or_inf(worst / scale))
        end do
        if( count(keep) < size(keep) / 2 ) err(2) = ieee_value(err(2), ieee_quiet_nan)
    end subroutine check_section

    ! the grid objective by this oracle's sums against the polar pair's direct sum and its ring transforms, and the
    ! interpolation at every grid point against the grid value
    subroutine check_routes( prob, err )
        type(oracle_polar_cont), intent(in)    :: prob
        real(real64),            intent(inout) :: err(2)
        type(oracle_polar_pair) :: pair
        complex(real64)         :: s(prob%pftsz, prob%nk), ds(prob%pftsz, prob%nk, 2)
        real(real64)            :: t(prob%nrots, 5), lr(prob%nrots), f, d, shift(2)
        integer                 :: j
        shift = FIX_PLANT(1:2, 2) + FIX_DISPLACE(1:2)
        call prob%section(FIX_PLANT(4:5, 2), s, ds)
        call grid_terms(prob, s, ds, shift, t)
        call pair%new(prob%box, prob%kfrom, s, prob%ptcl)
        call pair%set_weights(prob%ctf, prob%sigma2)
        lr = pair%dists_by_rings(shift)
        do j = 1, prob%nrots
            err(1) = nan_max(err(1), oracle_finite_or_inf(max(abs(t(j, 1) - pair%dist(j, shift)), &
                &abs(t(j, 1) - lr(j))) / nan_maxval(abs(t(:, 1)))))
            call interpolate(prob, t(:, 1), real(j - 1, real64), f, d)
            err(2) = nan_max(err(2), oracle_finite_or_inf(abs(f - t(j, 1)) / nan_maxval(abs(t(:, 1)))))
        end do
        call pair%kill()
    end subroutine check_routes

    ! each gradient against central differences of its objective at a fractional point; the view's tilt point is
    ! taken where no sample of the sections within the step crosses a knot
    subroutine check_gradients( prob, err )
        type(oracle_polar_cont), intent(in)    :: prob
        real(real64),            intent(inout) :: err(3)
        real(real64) :: x(5), g(5), e(5), fp, fm, gd(5), gs
        integer      :: a, irot
        x = FIX_PLANT(:, 2) + FIX_DISPLACE + [0._real64, 0._real64, 0.13_real64, 0._real64, 0._real64]
        call prob%view_eval(x, fp, g)
        gs = nan_maxval(abs(g))
        do a = 1, 5
            e    = 0._real64
            e(a) = DIFF_STEP
            call prob%view_eval(x + e, fp, gd)
            call prob%view_eval(x - e, fm, gd)
            err(1) = nan_max(err(1), oracle_finite_or_inf(abs((fp - fm) / (2._real64 * DIFF_STEP) - g(a)) / gs))
        end do
        ! a sample whose coordinate crosses a knot within the step would make the difference wrong, not the gradient
        if( .not. minval(margins(prob, x(4:5))) > 2._real64 * real(PADFAC * prob%kto, real64) * DIFF_STEP ) &
            &err(1) = ieee_value(err(1), ieee_quiet_nan)
        call prob%joint_eval(x(1:3), fp, g(1:3))
        gs = nan_maxval(abs(g(1:3)))
        do a = 1, 3
            e    = 0._real64
            e(a) = DIFF_STEP
            call prob%joint_eval(x(1:3) + e(1:3), fp, gd(1:3))
            call prob%joint_eval(x(1:3) - e(1:3), fm, gd(1:3))
            err(2) = nan_max(err(2), oracle_finite_or_inf(abs((fp - fm) / (2._real64 * DIFF_STEP) - g(a)) / gs))
        end do
        irot = nint(x(3))
        call prob%shift_eval(irot, x(1:2), fp, g(1:2))
        gs = nan_maxval(abs(g(1:2)))
        do a = 1, 2
            e    = 0._real64
            e(a) = DIFF_STEP
            call prob%shift_eval(irot, x(1:2) + e(1:2), fp, gd(1:2))
            call prob%shift_eval(irot, x(1:2) - e(1:2), fm, gd(1:2))
            err(3) = nan_max(err(3), oracle_finite_or_inf(abs((fp - fm) / (2._real64 * DIFF_STEP) - g(a)) / gs))
        end do
    end subroutine check_gradients

    ! the joint objective (on the ring at zero tilt) is the view objective at zero tilt; the shift objective and matrix
    ! are the joint ones at a grid rotation; the in-frame objective is the grid objective at every grid rotation; the
    ! objective and its shift and tilt derivatives vanish at the planted pose of a noise-free particle
    subroutine check_identities( prob, err )
        type(oracle_polar_cont), intent(inout) :: prob
        real(real64),            intent(inout) :: err(4)
        real(real64) :: x(5), fv, gv(5), fj, gj(3), fs, gs(2), cj(3, 3), cs(2, 2), l(prob%nrots), f0, fd, gd(5)
        integer      :: j
        x = FIX_PLANT(:, 1) + FIX_DISPLACE + [0._real64, 0._real64, 0.21_real64, 0._real64, 0._real64]
        x(4:5) = 0._real64
        call prob%view_eval(x, fv, gv)
        call prob%joint_eval(x(1:3), fj, gj)
        err(1) = nan_max(err(1), oracle_finite_or_inf(max(abs(fv - fj) / abs(fj), nan_maxval(abs(gv(1:3) - gj)) / &
            &nan_maxval(abs(gj)))))
        do j = 1, prob%nrots
            x(3) = real(j, real64)
            call prob%joint_eval(x(1:3), fj, gj)
            call prob%shift_eval(j, x(1:2), fs, gs)
            call prob%joint_matrix(x(1:3), cj)
            call prob%shift_matrix(j, cs)
            err(2) = nan_max(err(2), oracle_finite_or_inf(max(abs(fs - fj) / abs(fj), nan_maxval(abs(gs - &
                &gj(1:2))) / nan_maxval(abs(gj(1:2))), nan_maxval(abs(cs - cj(1:2, 1:2))) / nan_maxval(abs(cj)))))
        end do
        x = FIX_PLANT(:, 2) + FIX_DISPLACE
        call prob%row(x(1:2), l, omega=x(4:5))
        do j = 1, prob%nrots
            x(3) = real(j, real64)
            call prob%inframe_eval(x, fv)
            err(3) = nan_max(err(3), oracle_finite_or_inf(abs(fv - l(j)) / nan_maxval(abs(l))))
        end do
        call prob%view_eval(FIX_PLANT(:, 2), f0, gv)
        call prob%view_eval(FIX_PLANT(:, 2) + FIX_DISPLACE, fd, gd)
        ! the rotation's component is the slope of the interpolation, which a zero grid value does not make zero
        err(4) = nan_max(err(4), oracle_finite_or_inf(max(abs(f0) / fd, nan_maxval(abs(gv([1, 2, 4, 5]))) / &
            &nan_maxval(abs(gd)))))
    end subroutine check_identities

    ! each matrix at the planted pose of a noise-free particle against the central differences of its gradient there,
    ! relative to the matrix's largest entry; the shift matrix is the Hessian there (zero residual, exact grid)
    subroutine check_matrices( prob, err )
        type(oracle_polar_cont), intent(inout) :: prob
        real(real64),            intent(inout) :: err(3)
        real(real64) :: x(5), h(5, 5), c(5, 5), c2(2, 2), c3(3, 3), gp(5), gm(5), e(5), f
        integer      :: a
        call fixture_particle(prob, 1)
        x = FIX_PLANT(:, 1)
        call prob%shift_matrix(nint(x(3)), c2)
        do a = 1, 2
            e    = 0._real64
            e(a) = HESS_STEP
            call prob%shift_eval(nint(x(3)), x(1:2) + e(1:2), f, gp(1:2))
            call prob%shift_eval(nint(x(3)), x(1:2) - e(1:2), f, gm(1:2))
            h(1:2, a) = (gp(1:2) - gm(1:2)) / (2._real64 * HESS_STEP)
        end do
        err(1) = oracle_finite_or_inf(nan_maxval(abs(h(1:2, 1:2) - c2)) / nan_maxval(abs(c2)))
        call prob%joint_matrix(x(1:3), c3)
        do a = 1, 3
            e    = 0._real64
            e(a) = HESS_STEP
            call prob%joint_eval(x(1:3) + e(1:3), f, gp(1:3))
            call prob%joint_eval(x(1:3) - e(1:3), f, gm(1:3))
            h(1:3, a) = (gp(1:3) - gm(1:3)) / (2._real64 * HESS_STEP)
        end do
        err(2) = oracle_finite_or_inf(nan_maxval(abs(h(1:3, 1:3) - c3)) / nan_maxval(abs(c3)))
        call fixture_particle(prob, 2)
        x = FIX_PLANT(:, 2)
        call prob%view_matrix(x, c)
        do a = 1, 5
            e    = 0._real64
            e(a) = HESS_STEP
            call prob%view_eval(x + e, f, gp)
            call prob%view_eval(x - e, f, gm)
            h(:, a) = (gp - gm) / (2._real64 * HESS_STEP)
        end do
        err(3) = oracle_finite_or_inf(nan_maxval(abs(h - c)) / nan_maxval(abs(c)))
    end subroutine check_matrices

    ! the reference solve from the displaced starts of the three solves ends at the planted poses (exact grid rotations,
    ! zero residual); a start on a bound whose gradient points outward stays on it; the solution stays in its box and
    ! its objective does not exceed the start's
    subroutine check_solves( prob, err )
        type(oracle_polar_cont), intent(inout) :: prob
        real(real64),            intent(inout) :: err(3)
        type(oracle_polar_cont_spec)    :: spec
        type(oracle_polar_cont_outcome) :: out
        real(real64)                    :: x(5), planted(5)
        integer                         :: mode, n, nbad
        nbad = 0
        do mode = POLAR_CONT_SOLVES%shift, POLAR_CONT_SOLVES%view
            n = NVARS(mode)
            call fixture_particle(prob, merge(2, 1, mode == POLAR_CONT_SOLVES%view))
            planted = FIX_PLANT(:, merge(2, 1, mode == POLAR_CONT_SOLVES%view))
            call fixture_spec(planted, mode, spec)
            x = planted + FIX_DISPLACE
            call prob%solve(spec, x, out)
            err(1) = nan_max(err(1), oracle_finite_or_inf(nan_maxval(abs(x(1:n) - planted(1:n)))))
            if( any(x(1:n) < spec%lower(1:n)) .or. any(x(1:n) > spec%upper(1:n)) .or. .not. out%f <= out%f0 ) &
                &nbad = nbad + 1
            ! the lower shift bound above the planted shift: the start on it is pushed outward, the coordinate frozen
            spec%lower(1) = planted(1) + 0.25_real64
            x    = planted + FIX_DISPLACE
            x(1) = spec%lower(1)
            call prob%solve(spec, x, out)
            if( transfer(x(1), 0_int64) /= transfer(spec%lower(1), 0_int64) ) err(2) = err(2) + 1._real64
            if( any(x(1:n) < spec%lower(1:n)) .or. any(x(1:n) > spec%upper(1:n)) .or. .not. out%f <= out%f0 ) &
                &nbad = nbad + 1
        end do
        err(3) = real(nbad, real64)
    end subroutine check_solves

    ! the self-check's problem: the three-blob cube, the drawn reference, and the noise-free particle of planted pose ip
    subroutine fixture_problem( prob, ip )
        type(oracle_polar_cont), intent(inout) :: prob
        integer,                 intent(in)    :: ip
        real(real64) :: vol(FIX_BOX, FIX_BOX, FIX_BOX), xyz(3)
        integer      :: i1, i2, i3, b
        do i3 = 1, FIX_BOX
            do i2 = 1, FIX_BOX
                do i1 = 1, FIX_BOX
                    xyz = real([i1, i2, i3] - 1 - FIX_BOX / 2, real64)
                    vol(i1, i2, i3) = 0._real64
                    do b = 1, size(FIX_BLOBS, 2)
                        vol(i1, i2, i3) = vol(i1, i2, i3) + FIX_BLOBS(1, b) * exp(-sum((xyz - FIX_BLOBS(2:4, b))**2) / &
                            &(2._real64 * FIX_BLOBS(5, b)**2))
                    end do
                end do
            end do
        end do
        call prob%new(vol, FIX_KFROMTO, FIX_PFTSZ)
        call prob%set_view(oracle_pose_euler(FIX_EULER(1), FIX_EULER(2), FIX_EULER(3)))
        call fixture_particle(prob, ip)
    end subroutine fixture_problem

    ! the noise-free particle of planted pose ip: a CTF modulus even in (h, k), noise variances rising with the shell,
    ! and the CTF times the in-frame model at the pose
    subroutine fixture_particle( prob, ip )
        type(oracle_polar_cont), intent(inout) :: prob
        integer,                 intent(in)    :: ip
        complex(real64) :: z(prob%pftsz, prob%nk)
        real(real64)    :: ctf(prob%pftsz, prob%nk), sigma2(prob%nk), q(3), r2
        integer         :: p, i
        do i = 1, prob%nk
            sigma2(i) = 1._real64 + 0.3_real64 * real(prob%kfrom + i - 1, real64)
            do p = 1, prob%pftsz
                q  = position(angle(prob, real(p - 1, real64)), prob%kfrom + i - 1)
                r2 = real((prob%kfrom + i - 1)**2, real64) / real((prob%box / 2)**2, real64)
                ctf(p, i) = -sin(0.5_real64 + 6._real64 * r2 + 0.4_real64 * (q(1)**2 - q(2)**2) / &
                    &real((prob%box / 2)**2, real64))
            end do
        end do
        call prob%model(FIX_PLANT(:, ip), z)
        call prob%set_particle(ctf * z, ctf, sigma2)
    end subroutine fixture_particle

    ! the self-check's solve of mode about a planted pose: shifts within 2 pixels of it, the rotation within two cells,
    ! tilts within 0.1 rad; stops tight enough to meet TOL_SOLVE at a zero residual
    subroutine fixture_spec( planted, mode, spec )
        real(real64),                 intent(in)  :: planted(5)
        integer,                      intent(in)  :: mode
        type(oracle_polar_cont_spec), intent(out) :: spec
        spec%mode   = mode
        spec%irot   = nint(planted(3))
        spec%lower  = planted - [2._real64, 2._real64, 2._real64, 0.1_real64, 0.1_real64]
        spec%upper  = planted + [2._real64, 2._real64, 2._real64, 0.1_real64, 0.1_real64]
        spec%maxits = 60
        spec%factr  = 10._real64
        spec%pgtol  = 0._real64
    end subroutine fixture_spec

    ! ---- helpers ---------------------------------------------------------------------------------------------------

    ! the objective and its derivatives at every grid rotation j: t(j, 1) the loss, t(j, 2:3) its shift derivatives,
    ! t(j, 4:3+nw) its derivatives in the nw ring derivatives dz(:,:,a) of z (the tilts). The ring rotated by j - 1
    ! steps reads the shifted ring at q = 1 + modulo(p - j, N), the conjugate of sample q - P beyond the half ring
    subroutine grid_terms( self, z, dz, shift, t )
        class(oracle_polar_cont), intent(in)  :: self
        complex(real64),          intent(in)  :: z(:,:), dz(:,:,:)
        real(real64),             intent(in)  :: shift(2)
        real(real64),             intent(out) :: t(:,:)
        complex(real64) :: e, zs(self%pftsz, self%nk, 3 + size(dz, 3)), a(3 + size(dz, 3)), r
        real(real64)    :: ac(2), w
        integer         :: p, i, j, q, c, nc
        nc = 3 + size(dz, 3)
        do i = 1, self%nk
            do p = 1, self%pftsz
                e  = phase(self, angle(self, real(p - 1, real64)), self%kfrom + i - 1, shift)
                ac = phase_constants(self, p, self%kfrom + i - 1)
                zs(p, i, 1) = e * z(p, i)
                zs(p, i, 2) = CI * ac(1) * zs(p, i, 1)
                zs(p, i, 3) = CI * ac(2) * zs(p, i, 1)
                do c = 4, nc
                    zs(p, i, c) = e * dz(p, i, c - 3)
                end do
            end do
        end do
        w = self%wsq()
        t = 0._real64
        do j = 1, self%nrots
            do i = 1, self%nk
                do p = 1, self%pftsz
                    q = 1 + modulo(p - j, self%nrots)
                    if( q <= self%pftsz )then
                        a = zs(q, i, :)
                    else
                        a = conjg(zs(q - self%pftsz, i, :))
                    endif
                    r = self%ctf(p, i) * a(1) - self%ptcl(p, i)
                    t(j, 1) = t(j, 1) + weight(self, i) * abs(r)**2
                    do c = 2, nc
                        t(j, c) = t(j, c) + 2._real64 * weight(self, i) * real(conjg(r) * self%ctf(p, i) * a(c), real64)
                    end do
                end do
            end do
        end do
        t = t / w
    end subroutine grid_terms

    ! the Fourier interpolation of the grid values g(N) (real) at tau = rotation index - 1, and its derivative in tau:
    ! C_m = (1/N) sum_j g_j exp(-2 pi i m j / N), the value C_0 + 2 sum_{m<P} Re(C_m e^{i m phi}) + Re(C_P e^{i P phi})
    ! at phi = 2 pi tau / N
    subroutine interpolate( self, g, tau, val, dval )
        class(oracle_polar_cont), intent(in)  :: self
        real(real64),             intent(in)  :: g(:), tau
        real(real64),             intent(out) :: val, dval
        complex(real64) :: cm, z
        real(real64)    :: phi, ang, wm
        integer         :: m, j
        phi  = TWOPI * tau / real(self%nrots, real64)
        val  = 0._real64
        dval = 0._real64
        do m = 0, self%pftsz
            cm = CZERO
            do j = 1, self%nrots
                ang = -TWOPI * real(modulo(m * (j - 1), self%nrots), real64) / real(self%nrots, real64)
                cm  = cm + g(j) * cmplx(cos(ang), sin(ang), real64)
            end do
            cm = cm / real(self%nrots, real64)
            z  = cm * cmplx(cos(real(m, real64) * phi), sin(real(m, real64) * phi), real64)
            wm = 2._real64
            if( m == 0 .or. m == self%pftsz ) wm = 1._real64
            val  = val + wm * real(z, real64)
            dval = dval - wm * real(m, real64) * TWOPI / real(self%nrots, real64) * aimag(z)
        end do
    end subroutine interpolate

    ! SIMPLE's Gauss-Newton matrix of the joint (nw = 0) or view (nw = 2) objective at x = (shift x, shift y, rotation
    ! index) on the unshifted ring z with tilt columns dz: 2 / W times the sum over shells (k / sigma2) and the half ring
    ! of CTF**2 Re(conj(J_a) J_b), the CTF**2 interpolated linearly at r + tau (period P), J = (i a_x u, i a_y u,
    ! -(i phi u + u'), dz_1, dz_2) with u' the ring derivative of z by its Fourier series and phi the shift's phase rate
    subroutine gn_matrix( self, z, dz, x, curv )
        class(oracle_polar_cont), intent(in)  :: self
        complex(real64),          intent(in)  :: z(:,:), dz(:,:,:)
        real(real64),             intent(in)  :: x(3)
        real(real64),             intent(out) :: curv(:,:)
        complex(real64) :: zf(self%nrots), zh(self%nrots), du, jv(3 + size(dz, 3))
        real(real64)    :: tau, x0, fr, ctf2, ac(2), ph, w2pi, freq, ang, g(3 + size(dz, 3), 3 + size(dz, 3))
        integer         :: i, r, m, j, i0, p1, p2, a, b, n
        n    = 3 + size(dz, 3)
        tau  = x(3) - 1._real64
        w2pi = TWOPI / real(self%nrots, real64)
        curv = 0._real64
        do i = 1, self%nk
            zf(1:self%pftsz)            = z(:, i)
            zf(self%pftsz+1:self%nrots) = conjg(z(:, i))
            do m = 1, self%nrots
                zh(m) = CZERO
                do j = 1, self%nrots
                    ang   = -TWOPI * real(modulo((m - 1) * (j - 1), self%nrots), real64) / real(self%nrots, real64)
                    zh(m) = zh(m) + zf(j) * cmplx(cos(ang), sin(ang), real64)
                end do
            end do
            g = 0._real64
            do r = 1, self%pftsz
                du = CZERO
                do m = 1, self%nrots
                    freq = real(m - 1, real64)
                    if( m - 1 > self%nrots / 2 ) freq = real(m - 1 - self%nrots, real64)
                    ang = TWOPI * real(modulo((m - 1) * (r - 1), self%nrots), real64) / real(self%nrots, real64)
                    du  = du + CI * freq * w2pi * zh(m) * cmplx(cos(ang), sin(ang), real64)
                end do
                du   = du / real(self%nrots, real64)
                x0   = modulo(real(r - 1, real64) + tau, real(self%pftsz, real64))
                i0   = min(int(x0), self%pftsz - 1)
                fr   = x0 - real(i0, real64)
                p1   = i0 + 1
                p2   = modulo(p1, self%pftsz) + 1
                ctf2 = (1._real64 - fr) * self%ctf(p1, i)**2 + fr * self%ctf(p2, i)**2
                ac   = phase_constants(self, r, self%kfrom + i - 1)
                ph   = -w2pi * ac(2) * x(1) + w2pi * ac(1) * x(2)
                jv(1) = CI * ac(1) * z(r, i)
                jv(2) = CI * ac(2) * z(r, i)
                jv(3) = -(CI * ph * z(r, i) + du)
                do a = 4, n
                    jv(a) = dz(r, i, a - 3)
                end do
                do b = 1, n
                    do a = 1, n
                        g(a, b) = g(a, b) + ctf2 * real(conjg(jv(a)) * jv(b), real64)
                    end do
                end do
            end do
            curv(1:n, 1:n) = curv(1:n, 1:n) + weight(self, i) * g
        end do
        curv(1:n, 1:n) = 2._real64 * curv(1:n, 1:n) / self%wsq()
    end subroutine gn_matrix

    ! the objective f, gradient gc(:, 1) and matrix gc(:, 2:) of a solve's mode at x(n)
    subroutine terms( self, spec, x, f, gc )
        class(oracle_polar_cont),     intent(in)  :: self
        type(oracle_polar_cont_spec), intent(in)  :: spec
        real(real64),                 intent(in)  :: x(:)
        real(real64),                 intent(out) :: f, gc(:,:)
        real(real64) :: e(5), fp, fm, g(size(x)), c(size(x), size(x))
        integer      :: a
        select case( spec%mode )
            case( POLAR_CONT_SOLVES%shift )
                call self%shift_eval(spec%irot, x(1:2), f, g)
                call self%shift_matrix(spec%irot, c)
            case( POLAR_CONT_SOLVES%joint )
                call self%joint_eval(x(1:3), f, g)
                call self%joint_matrix(x(1:3), c)
            case( POLAR_CONT_SOLVES%view )
                call self%view_eval(x(1:5), f, g)
                call self%view_matrix(x(1:5), c)
            case default
                call self%inframe_eval(x(1:5), f)
                do a = 1, 5
                    e    = 0._real64
                    e(a) = INFRAME_STEP
                    call self%inframe_eval(x(1:5) + e, fp)
                    call self%inframe_eval(x(1:5) - e, fm)
                    g(a) = (fp - fm) / (2._real64 * INFRAME_STEP)
                end do
                call self%view_matrix(x(1:5), c)
        end select
        gc(:, 1)  = g
        gc(:, 2:) = c
    end subroutine terms

    ! one more rejection in a row: the damping grows by its multiplier, which doubles
    pure subroutine grow( mu, mult, nrej )
        real(real64), intent(inout) :: mu, mult
        integer,      intent(inout) :: nrej
        nrej = nrej + 1
        mu   = min(mu * mult, MU_MAX)
        mult = min(2._real64 * mult, MU_MAX)
    end subroutine grow

    ! a x = b for a symmetric positive-definite a by Cholesky; not ok for a matrix not above eps**2, a pivot at or
    ! below sqrt(eps) max|a|, or a non-finite solution
    pure subroutine cholesky_solve( a, b, x, ok )
        real(real64), intent(in)  :: a(:,:), b(:)
        real(real64), intent(out) :: x(:)
        logical,      intent(out) :: ok
        real(real64) :: l(size(b), size(b)), y(size(b)), piv, scale
        integer      :: i, j, n
        n  = size(b)
        x  = 0._real64
        l  = 0._real64
        ok = .false.
        if( .not. all(ieee_is_finite(a)) ) return
        scale = nan_maxval(abs(a))
        if( scale <= FLOOR2 ) return
        do j = 1, n
            piv = a(j, j) - sum(l(j, 1:j-1)**2)
            if( piv <= sqrt(EPS) * scale ) return
            l(j, j) = sqrt(piv)
            do i = j + 1, n
                l(i, j) = (a(i, j) - sum(l(i, 1:j-1) * l(j, 1:j-1))) / l(j, j)
            end do
        end do
        do i = 1, n
            y(i) = (b(i) - sum(l(i, 1:i-1) * y(1:i-1))) / l(i, i)
        end do
        do i = n, 1, -1
            x(i) = (y(i) - sum(l(i+1:n, i) * x(i+1:n))) / l(i, i)
        end do
        ok = all(ieee_is_finite(x))
    end subroutine cholesky_solve

    ! the smallest distance of a padded gather coordinate from a half-integer (a knot of the quadratic B-spline) per
    ! sample of the section at tilts omega
    function margins( self, omega ) result(mg)
        class(oracle_polar_cont), intent(in) :: self
        real(real64),             intent(in) :: omega(2)
        real(real64) :: mg(self%pftsz, self%nk), frame(3, 3), v(3, 2), loc(3)
        integer      :: p, i
        call oracle_polar_cont_frame(self%rref, omega, frame, v)
        do i = 1, self%nk
            do p = 1, self%pftsz
                loc = real(PADFAC, real64) * matmul(transpose(frame), position(angle(self, real(p - 1, real64)), &
                    &self%kfrom + i - 1))
                mg(p, i) = minval(abs(abs(loc - real(nint(loc), real64)) - 0.5_real64))
            end do
        end do
    end function margins

    ! the angle of ring position t (samples from the first, fractional allowed)
    pure function angle( self, t ) result(theta)
        class(oracle_polar_cont), intent(in) :: self
        real(real64),             intent(in) :: t
        real(real64) :: theta
        theta = TWOPI * t / real(self%nrots, real64)
    end function angle

    ! the polar position of angle theta on shell k in the section's frame, (k sin theta, -k cos theta, 0)
    pure function position( theta, k ) result(q)
        real(real64), intent(in) :: theta
        integer,      intent(in) :: k
        real(real64) :: q(3)
        q = real(k, real64) * [sin(theta), -cos(theta), 0._real64]
    end function position

    ! the shift's phase constants (a_x, a_y) = 2 pi / box (k sin theta, -k cos theta) at sample p of shell k
    pure function phase_constants( self, p, k ) result(a)
        class(oracle_polar_cont), intent(in) :: self
        integer,                  intent(in) :: p, k
        real(real64) :: a(2), q(3)
        q = position(angle(self, real(p - 1, real64)), k)
        a = TWOPI / real(self%box, real64) * q(1:2)
    end function phase_constants

    ! the shift's phase exp(i a . shift) at angle theta of shell k
    pure function phase( self, theta, k, shift ) result(e)
        class(oracle_polar_cont), intent(in) :: self
        real(real64),             intent(in) :: theta, shift(2)
        integer,                  intent(in) :: k
        complex(real64) :: e
        real(real64)    :: q(3), arg
        q   = position(theta, k)
        arg = TWOPI / real(self%box, real64) * (q(1) * shift(1) + q(2) * shift(2))
        e   = cmplx(cos(arg), sin(arg), real64)
    end function phase

    ! the weight k / sigma2 of shell index i
    pure function weight( self, i ) result(w)
        class(oracle_polar_cont), intent(in) :: self
        integer,                  intent(in) :: i
        real(real64) :: w
        w = real(self%kfrom + i - 1, real64) / self%sigma2(i)
    end function weight

    ! [w]x, rows [0, -w3, w2], [w3, 0, -w1], [-w2, w1, 0]
    pure function cross_matrix( w ) result(m)
        real(real64), intent(in) :: w(3)
        real(real64) :: m(3, 3)
        m = reshape([0._real64, w(3), -w(2), -w(3), 0._real64, w(1), w(2), -w(1), 0._real64], [3, 3])
    end function cross_matrix

    ! a x b
    pure function cross( a, b ) result(c)
        real(real64), intent(in) :: a(3), b(3)
        real(real64) :: c(3)
        c = [a(2) * b(3) - a(3) * b(2), a(3) * b(1) - a(1) * b(3), a(1) * b(2) - a(2) * b(1)]
    end function cross

end module mlxf_oracle_polar_cont
