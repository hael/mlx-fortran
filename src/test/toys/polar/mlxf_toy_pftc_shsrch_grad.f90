!@descr: host toy of SIMPLE's continuous polar searches (pftc_shsrch_grad) under lm: the shift, joint and view solves, the shift prior, the transaction, the host batch entries, and the bounded problem opt_lm hands the engine
! pftc_shsrch_grad keeps SIMPLE's names and transaction: the start from the seed (single precision), the prior's centre
! as a stored shift, the joint mode's loosened relative stops, the solve by the resumable engine on the bounded problem
! (SIMPLE's spec_problem of opt_lm: the start projected into the box, a coordinate on a bound whose gradient points
! outward frozen, the step clipped, the trial clamped, opt_lm's stops from factr and pgtol), the validity and the
! material improvement tests, the seed returned otherwise. The batch entries run each solve to its end on one thread.
module mlxf_toy_pftc_shsrch_grad
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite, ieee_value, ieee_quiet_nan
!$ use omp_lib,                 only: omp_get_thread_num
use mlxf_test_defs,             only: LM_REQUEST_NONE, LM_REQUEST_TRIAL, POLAR_CONT_SOLVES, POLAR_CONT_FACTR, &
                                      POLAR_CONT_PGTOL, lm_options, polar_cont_solve_batch
use mlxf_toy_lm_solver,         only: lm_problem, lm_state, lm_begin, lm_advance, lm_answer
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_polarft_cont_calc, only: polarft_cont_calc
implicit none

public :: pftc_shsrch_grad, bounded_problem, bounded_lm_options
private

real(real64), parameter :: DPI                   = acos(-1._real64)
! the transaction's tolerances: a final cost this far below zero is a series artifact (an invalid solve); a gain is
! material above this share of the start's cost; a coordinate this share of its range from a bound is pinned to it
real(real64), parameter :: JOINT_NEG_COST_TOL    = 1.e-2_real64
real(real64), parameter :: JOINT_IMPROVE_REL_TOL = 1.e-4_real64
real(real64), parameter :: JOINT_BOUND_TOL       = 1.e-3_real64
! the variables of each solve (POLAR_CONT_SOLVES: shift, joint, view)
integer,      parameter :: NVARS(3)              = [2, 3, 5]

! SIMPLE's members, for those the toy has: the calculators instead of the builder (the polar calculator, and the
! sections of the view solve), the reference and particle, the grid's rotations, maxits, the current grid rotation
! and continuous rotation index, the solve (POLAR_CONT_SOLVES), the first evaluation's cost, factr as specified, the
! shift solve's matrix and its rotation, the prior's weight and centre, the rotations' cosines and sines; the opt_spec
! members the toy reads (ndim, limits, x, x_8, factr). The toy's own: the angular step (degrees), the last solve's
! evaluations, iterations and accepted steps, the refusal of a set-up
type :: pftc_shsrch_grad
    private
    class(polarft_calc),      pointer :: pftc                     => null()
    class(polarft_cont_calc), pointer :: cont                     => null()
    integer                           :: reference                = 0
    integer                           :: particle                 = 0
    integer                           :: nrots                    = 0
    integer                           :: maxits                   = 100
    integer                           :: cur_inpl_idx             = 0
    real(real32)                      :: cur_inpl_rotind          = 0._real32
    integer                           :: search_mode              = 0
    real(real64)                      :: joint_initial_cost       = 0._real64
    logical                           :: joint_initial_cost_valid = .false.
    real(real64)                      :: factr0                   = POLAR_CONT_FACTR
    real(real64)                      :: shift_curv(2, 2)         = 0._real64
    integer                           :: shift_curv_irot          = 0
    real(real64)                      :: prior_w                  = 0._real64
    real(real64)                      :: prior_u0(2)              = 0._real64
    real(real64),         allocatable :: rot_cs(:,:)
    integer                           :: ndim                     = 0
    real(real32)                      :: limits(5, 2)             = 0._real32
    real(real32)                      :: x(5)                     = 0._real32
    real(real64)                      :: x_8(5)                   = 0._real64
    real(real64)                      :: factr                    = POLAR_CONT_FACTR
    real(real32)                      :: dang                     = 0._real32
    integer                           :: nevals                   = 0
    integer                           :: niter                    = 0
    integer                           :: naccepted                = 0
    logical                           :: exists                   = .false.
    character(len=:),     allocatable :: msg
  contains
    procedure          :: new_fixed
    procedure          :: new_joint
    procedure          :: new_joint_view
    procedure          :: set_indices
    procedure          :: set_limits
    procedure          :: set_shift_prior
    procedure          :: set_prior_centre
    procedure          :: minimize
    procedure          :: minimize_joint
    procedure          :: minimize_batch
    procedure          :: minimize_joint_batch
    procedure          :: get_solve_counts
    procedure          :: message
    procedure          :: kill
    procedure, private :: new_common
    procedure, private :: get_rot
    procedure, private :: prior_centre_rot
    procedure, private :: prior_centre_angle
    procedure, private :: costs
    procedure, private :: solve_lm
end type pftc_shsrch_grad

! the cost's variables within their box: the current point, the trial point, the bounds
type, extends(lm_problem) :: bounded_problem
    real(real64), allocatable :: x(:), trial(:), lower(:), upper(:)
    logical                   :: bounded = .false.
  contains
    procedure :: start      => problem_start
    procedure :: free       => problem_free
    procedure :: limit_step => problem_limit_step
    procedure :: propose    => problem_propose
    procedure :: accept     => problem_accept
end type bounded_problem

contains

    ! the start x0 projected into the box [lower, upper] when both are present (no box otherwise); the trial is the start
    subroutine problem_start( self, x0, lower, upper )
        class(bounded_problem), intent(inout)        :: self
        real(real64),           intent(in)           :: x0(:)
        real(real64), optional, intent(in)           :: lower(:), upper(:)
        self%x       = x0
        self%bounded = present(lower) .and. present(upper)
        if( self%bounded )then
            self%lower = lower
            self%upper = upper
            self%x     = min(max(self%x, self%lower), self%upper)
        endif
        self%trial = self%x
    end subroutine problem_start

    ! a coordinate on a bound whose gradient points outward is frozen this iteration
    subroutine problem_free( self, g, free )
        class(bounded_problem), intent(inout) :: self
        real(real64),           intent(in)    :: g(:)
        logical,                intent(out)   :: free(:)
        free = .true.
        if( .not. self%bounded ) return
        free = .not. ((self%x <= self%lower .and. g > 0._real64) .or. (self%x >= self%upper .and. g < 0._real64))
    end subroutine problem_free

    ! the step clipped to the box
    subroutine problem_limit_step( self, step, bounded )
        class(bounded_problem), intent(inout) :: self
        real(real64),           intent(inout) :: step(:)
        logical,                intent(out)   :: bounded
        integer :: i
        bounded = .false.
        if( .not. self%bounded ) return
        do i = 1, size(step)
            if( self%x(i) + step(i) < self%lower(i) )then
                step(i) = self%lower(i) - self%x(i)
                bounded = .true.
            else if( self%x(i) + step(i) > self%upper(i) )then
                step(i) = self%upper(i) - self%x(i)
                bounded = .true.
            endif
        end do
    end subroutine problem_limit_step

    ! the trial point, kept in the box against rounding
    logical function problem_propose( self, step ) result(feasible)
        class(bounded_problem), intent(inout) :: self
        real(real64),           intent(in)    :: step(:)
        self%trial = self%x + step
        if( self%bounded ) self%trial = min(max(self%trial, self%lower), self%upper)
        feasible = .true.
    end function problem_propose

    ! the trial adopted; no callback changes the objective, so the current point's terms are the trial's
    logical function problem_accept( self, ratio ) result(changed)
        class(bounded_problem), intent(inout) :: self
        real(real64),           intent(in)    :: ratio
        self%x  = self%trial
        changed = .false.
    end function problem_accept

    ! the engine's options of a solve of n variables: maxits, both relative stops at factr machine epsilons, the
    ! stationary stop at pgtol, unit scales, every coordinate active
    function bounded_lm_options( n, maxits, factr, pgtol ) result(options)
        integer,      intent(in) :: n, maxits
        real(real64), intent(in) :: factr, pgtol
        type(lm_options) :: options
        options%maxits         = maxits
        options%predicted_tol  = factr * epsilon(1._real64)
        options%accepted_tol   = factr * epsilon(1._real64)
        options%stationary_tol = pgtol
        allocate(options%scale(n), source=1._real64)
        allocate(options%active(n), source=.true.)
    end function bounded_lm_options

    ! ---- the searches -----------------------------------------------------------------------------------------------

    ! the shift solve at a grid rotation on the calculator pftc (its continuous evaluators set up) within lims (2, 2):
    ! SIMPLE's fixed-angle mode (no discrete angle, no coarse grid), solved by lm; maxits 100 unless given
    subroutine new_fixed( self, pftc, lims, maxits )
        class(pftc_shsrch_grad),     intent(inout) :: self
        class(polarft_calc), target, intent(in)    :: pftc
        real(real32),                intent(in)    :: lims(:,:)
        integer, optional,           intent(in)    :: maxits
        integer :: mx
        mx = 100
        if( present(maxits) ) mx = maxits
        call self%new_common(pftc, POLAR_CONT_SOLVES%shift, lims, mx)
    end subroutine new_fixed

    ! the joint solve of the two shifts and the fractional rotation index within lims (3, 2), solved by lm
    subroutine new_joint( self, pftc, lims, maxits )
        class(pftc_shsrch_grad),     intent(inout) :: self
        class(polarft_calc), target, intent(in)    :: pftc
        real(real32),                intent(in)    :: lims(3, 2)
        integer,                     intent(in)    :: maxits
        call self%new_common(pftc, POLAR_CONT_SOLVES%joint, lims, maxits)
    end subroutine new_joint

    ! the view solve of the joint variables and the two tilts on the sections of cont (made on pftc) within lims (5, 2),
    ! solved by lm; the caller sets the drawn reference (cont%set_view_ref) before minimize_joint
    subroutine new_joint_view( self, pftc, cont, lims, maxits )
        class(pftc_shsrch_grad),          intent(inout) :: self
        class(polarft_calc),      target, intent(in)    :: pftc
        class(polarft_cont_calc), target, intent(in)    :: cont
        real(real32),                     intent(in)    :: lims(5, 2)
        integer,                          intent(in)    :: maxits
        call self%new_common(pftc, POLAR_CONT_SOLVES%view, lims, maxits)
        if( self%exists ) self%cont => cont
    end subroutine new_joint_view

    ! the set-up of a solve on pftc: its mode, its box, maxits, the grid's rotations; refused before the calculator
    ! exists
    subroutine new_common( self, pftc, mode, lims, maxits )
        class(pftc_shsrch_grad),     intent(inout) :: self
        class(polarft_calc), target, intent(in)    :: pftc
        integer,                     intent(in)    :: mode
        real(real32),                intent(in)    :: lims(:,:)
        integer,                     intent(in)    :: maxits
        real(real32) :: dang_rad
        integer      :: irot
        real(real64) :: ang
        call self%kill()
        self%msg = ''
        if( pftc%get_pftsz() < 1 )then
            self%msg = 'pftc_shsrch_grad%new: refused: the polar calculator does not exist (new)'
            return
        endif
        if( size(lims, 1) /= NVARS(mode) .or. size(lims, 2) /= 2 .or. maxits < 1 )then
            self%msg = 'pftc_shsrch_grad%new: refused: the limits are (variables, 2) and maxits is positive'
            return
        endif
        self%pftc        => pftc
        self%search_mode =  mode
        self%ndim        =  size(lims, 1)
        self%limits(1:self%ndim, :) = lims
        self%maxits      = maxits
        self%nrots       = 2 * pftc%get_pftsz()
        self%factr0      = POLAR_CONT_FACTR
        self%factr       = POLAR_CONT_FACTR
        ! SIMPLE's angular step and grid angles in degrees, single precision
        dang_rad  = 2._real32 * acos(-1._real32) / real(self%nrots, real32)
        self%dang = dang_rad * 180._real32 / acos(-1._real32)
        allocate(self%rot_cs(2, self%nrots))
        do irot = 1, self%nrots
            ang = real(self%get_rot(irot), real64) * DPI / 180._real64
            self%rot_cs(1, irot) = cos(ang)
            self%rot_cs(2, irot) = sin(ang)
        end do
        self%exists = .true.
    end subroutine new_common

    ! the reference and the particle of the next minimisation
    subroutine set_indices( self, ref, ptcl )
        class(pftc_shsrch_grad), intent(inout) :: self
        integer,                 intent(in)    :: ref, ptcl
        self%reference = ref
        self%particle  = ptcl
    end subroutine set_indices

    ! the box of the variables (ndim, 2)
    subroutine set_limits( self, lims )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32),            intent(in)    :: lims(:,:)
        self%limits(1:self%ndim, :) = lims(1:self%ndim, :)
    end subroutine set_limits

    ! the shift prior of the next minimisations, w = 1 / (2 sigma2 temp); refused unless both are positive
    subroutine set_shift_prior( self, sigma2, temp )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32),            intent(in)    :: sigma2, temp
        if( .not. (sigma2 > 0._real32 .and. temp > 0._real32) )then
            self%msg = 'pftc_shsrch_grad%set_shift_prior: refused: a positive variance and temperature'
            return
        endif
        self%msg     = ''
        self%prior_w = 1._real64 / (2._real64 * real(sigma2, real64) * real(temp, real64))
    end subroutine set_shift_prior

    ! the prior's centre from a minimisation's start xy_start at grid rotation irot, kept as the stored shift
    ! u0 = R(irot)^T xy_start; outside the grid the start itself
    subroutine set_prior_centre( self, xy_start, irot )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real64),            intent(in)    :: xy_start(2)
        integer,                 intent(in)    :: irot
        real(real64) :: c, s
        self%prior_u0 = xy_start
        if( irot < 1 .or. irot > self%nrots ) return
        c = self%rot_cs(1, irot)
        s = self%rot_cs(2, irot)
        self%prior_u0(1) = c * xy_start(1) - s * xy_start(2)
        self%prior_u0(2) = s * xy_start(1) + c * xy_start(2)
    end subroutine set_prior_centre

    ! the shift solve at grid rotation irot from xy_in (zero when absent): the start's score exp(-L) against the
    ! solve's, cxy = (score, shift; rotated to the reference's frame when sh_rot, the default); irot 0 when no better
    ! shift was found. prior_origin centres the prior at the stored shift zero
    function minimize( self, irot, sh_rot, xy_in, prior_origin ) result(cxy)
        class(pftc_shsrch_grad), intent(inout)        :: self
        integer,                 intent(inout)        :: irot
        logical, optional,       intent(in)           :: sh_rot
        real(real32), optional,  intent(in)           :: xy_in(2)
        logical, optional,       intent(in)           :: prior_origin
        real(real32) :: cxy(3), rotmat(2, 2), lowest_shift(2), lowest_cost
        real(real64) :: lowest_cost_overall, f0, g0(2)
        logical      :: found_better, l_sh_rot, l_prior_origin
        cxy = ieee_value(1._real32, ieee_quiet_nan)
        if( .not. self%exists .or. self%search_mode /= POLAR_CONT_SOLVES%shift .or. irot < 1 .or. irot > self%nrots )then
            irot = 0
            return
        endif
        l_sh_rot = .true.
        if( present(sh_rot) ) l_sh_rot = sh_rot
        self%x(1:2) = 0._real32
        if( present(xy_in) ) self%x(1:2) = xy_in
        self%x_8(1:2) = real(self%x(1:2), real64)
        l_prior_origin = .false.
        if( present(prior_origin) ) l_prior_origin = prior_origin
        if( l_prior_origin )then
            call self%set_prior_centre([0._real64, 0._real64], irot)
        else
            call self%set_prior_centre(self%x_8(1:2), irot)
        endif
        found_better = .false.
        call self%pftc%load_ref_aln_8(self%reference, self%particle)
        self%shift_curv_irot = 0
        self%cur_inpl_idx    = irot
        self%cur_inpl_rotind = real(irot, real32)
        ! the start's score exp(-L), the residual sum of the shift evaluator
        call self%pftc%gen_shift_curv_for_rot_8_aln(self%reference, self%particle, self%x_8(1:2), irot, f0, g0)
        lowest_cost_overall = -exp(-f0)
        call self%solve_lm(lowest_cost)
        ! lm's cost (the loss and its prior) as the score's cost, -exp(-loss)
        lowest_cost = -real(exp(-real(lowest_cost, real64)), real32)
        if( lowest_cost < lowest_cost_overall )then
            found_better        = .true.
            lowest_cost_overall = lowest_cost
            lowest_shift        = self%x(1:2)
        endif
        if( found_better )then
            cxy(1)  = -real(lowest_cost_overall, real32)
            cxy(2:) = lowest_shift
            if( l_sh_rot )then
                call rotmat2d(self%get_rot(irot), rotmat)
                cxy(2:) = matmul(cxy(2:), rotmat)
            endif
        else
            irot = 0
        endif
    end function minimize

    ! the joint or view solve from the seed cell irot_in (or the continuous rotind_seed) at xy_in: the rotation bounded
    ! to two cells either side of the seed, the first evaluation the seed's cost; a solve is valid when its costs are
    ! finite, its point inside the limits and the disk, its cost not below -JOINT_NEG_COST_TOL, an improvement when the
    ! cost fell materially and no coordinate is pinned to a bound; otherwise the seed is returned (irot = irot_in)
    function minimize_joint( self, irot, xy_in, sh_rot, rotind_frac, evaluation_valid, improved, initial_cost_out, &
            &irot_in, xsol, rotind_seed, disk_radius ) result(cxy)
        class(pftc_shsrch_grad), intent(inout)         :: self
        integer,                 intent(out)           :: irot
        real(real32),            intent(in)            :: xy_in(2)
        logical,                 intent(in)            :: sh_rot
        real(real64),            intent(out)           :: rotind_frac
        logical,      optional,  intent(out)           :: evaluation_valid, improved
        real(real64), optional,  intent(out)           :: initial_cost_out
        integer,                 intent(in)            :: irot_in
        real(real64), optional,  intent(out)           :: xsol(:)
        real(real32), optional,  intent(in)            :: rotind_seed
        real(real32), optional,  intent(in)            :: disk_radius
        real(real32) :: cxy(3), lowest_cost, seed_corr, joint_lims(5, 2), seed_coord, seed_angle
        real(real64) :: initial_cost, final_cost, improve_tol, coordinate_tol(5), brange, rel_tol, mag0, mag1
        integer      :: idim, ndim
        logical      :: valid_result, improved_result, valid_coordinates
        cxy         = ieee_value(1._real32, ieee_quiet_nan)
        irot        = irot_in
        rotind_frac = ieee_value(1._real64, ieee_quiet_nan)
        if( present(evaluation_valid) ) evaluation_valid = .false.
        if( present(improved) ) improved = .false.
        if( present(initial_cost_out) ) initial_cost_out = rotind_frac
        if( .not. self%exists .or. self%search_mode == POLAR_CONT_SOLVES%shift .or. irot_in < 1 .or. &
            &irot_in > self%nrots ) return
        ndim       = self%ndim
        seed_corr  = 0._real32
        seed_coord = real(irot, real32)
        seed_angle = self%get_rot(irot)
        if( present(rotind_seed) )then
            seed_coord = rotind_seed
            seed_angle = (seed_coord - 1._real32) * self%dang
        endif
        self%cur_inpl_idx    = irot
        self%cur_inpl_rotind = seed_coord
        joint_lims(1:ndim, :) = self%limits(1:ndim, :)
        joint_lims(3, :)      = [seed_coord - 2._real32, seed_coord + 2._real32]
        call self%set_limits(joint_lims(1:ndim, :))
        if( self%search_mode == POLAR_CONT_SOLVES%view )then
            self%x(1:5) = [xy_in, seed_coord, 0._real32, 0._real32]
        else
            self%x(1:3) = [xy_in, seed_coord]
        endif
        self%x_8 = real(self%x, real64)
        if( present(xsol) ) xsol = self%x_8(1:size(xsol))
        ! the prior centred at the start, kept as the stored shift (xy_in is expressed at irot_in)
        call self%set_prior_centre(self%x_8(1:2), irot_in)
        if( present(rotind_seed) ) self%prior_u0 = real(matmul(xy_in, rot2d(seed_angle)), real64)
        self%joint_initial_cost       = 0._real64
        self%joint_initial_cost_valid = .false.
        ! the joint matrix's shift-independent terms of this reference, once per solve
        if( self%search_mode == POLAR_CONT_SOLVES%joint ) call self%pftc%load_ref_joint_curv_8(self%reference, &
            &self%particle)
        ! the joint mode's relative stops at a tenth of a material gain (the toy has no posterior temperature)
        self%factr = self%factr0
        if( self%search_mode == POLAR_CONT_SOLVES%joint )then
            rel_tol    = 0.1_real64 * JOINT_IMPROVE_REL_TOL
            self%factr = max(self%factr0, rel_tol / epsilon(1._real64))
        endif
        call self%solve_lm(lowest_cost)
        initial_cost = self%joint_initial_cost
        final_cost   = real(lowest_cost, real64)
        if( present(initial_cost_out) ) initial_cost_out = initial_cost
        if( self%joint_initial_cost_valid .and. ieee_is_finite(initial_cost) ) seed_corr = cost_to_score(initial_cost)
        ! a material gain: above the rounding of the costs and a share of the start's (non-finite costs are invalid)
        mag0        = abs(initial_cost)
        mag1        = abs(final_cost)
        improve_tol = max(64._real64 * epsilon(1._real64) * max(1._real64, mag0, mag1), JOINT_IMPROVE_REL_TOL * mag0)
        coordinate_tol(1:ndim) = 64._real64 * real(epsilon(1._real32), real64) * &
            &max(1._real64, max(abs(real(self%limits(1:ndim, 1), real64)), abs(real(self%limits(1:ndim, 2), real64))))
        valid_coordinates = all(ieee_is_finite(self%x(1:ndim)))
        if( valid_coordinates )then
            valid_coordinates = all(real(self%x(1:ndim), real64) >= real(self%limits(1:ndim, 1), real64) - &
                &coordinate_tol(1:ndim)) .and. all(real(self%x(1:ndim), real64) <= &
                &real(self%limits(1:ndim, 2), real64) + coordinate_tol(1:ndim))
        endif
        if( valid_coordinates ) valid_coordinates = shift_inside_disk(self%x(1:2), disk_radius)
        valid_result = self%joint_initial_cost_valid .and. ieee_is_finite(initial_cost) .and. &
            &ieee_is_finite(final_cost) .and. valid_coordinates
        if( valid_result )then
            if( final_cost < -JOINT_NEG_COST_TOL ) valid_result = .false.
        endif
        improved_result = valid_result .and. final_cost < initial_cost - improve_tol
        if( present(rotind_seed) )then
            ! a failed geometric solve may still contribute its independently evaluated seed
            if( .not. valid_result .and. self%joint_initial_cost_valid .and. ieee_is_finite(initial_cost) )then
                if( initial_cost >= -JOINT_NEG_COST_TOL ) valid_result = .true.
            endif
        endif
        ! bound-pinned solutions never displace the seed; collapsed dimensions are skipped
        if( improved_result )then
            do idim = 1, ndim
                brange = real(self%limits(idim, 2), real64) - real(self%limits(idim, 1), real64)
                if( brange <= 0._real64 ) cycle
                if( real(self%x(idim), real64) - real(self%limits(idim, 1), real64) < JOINT_BOUND_TOL * brange .or. &
                    &real(self%limits(idim, 2), real64) - real(self%x(idim), real64) < JOINT_BOUND_TOL * brange )then
                    improved_result = .false.
                    exit
                endif
            end do
        endif
        if( present(evaluation_valid) ) evaluation_valid = valid_result
        if( present(improved) ) improved = improved_result
        if( .not. improved_result )then
            ! the incoming seed cell (irot = irot_in) and its score
            rotind_frac = real(seed_coord, real64)
            cxy(1)      = seed_corr
            cxy(2:)     = xy_in
            if( sh_rot ) cxy(2:) = matmul(cxy(2:), rot2d(seed_angle))
            return
        endif
        self%cur_inpl_rotind = self%x(3)
        self%cur_inpl_idx    = modulo(nint(self%cur_inpl_rotind) - 1, self%nrots) + 1
        irot                 = self%cur_inpl_idx
        cxy(1)      = cost_to_score(final_cost)
        cxy(2:)     = self%x(1:2)
        rotind_frac = real(self%cur_inpl_rotind, real64)
        if( present(xsol) ) xsol = self%x_8(1:size(xsol))
        if( sh_rot ) cxy(2:) = matmul(cxy(2:), rot2d((self%cur_inpl_rotind - 1._real32) * self%dang))
    end function minimize_joint

    ! the shift solves of batch (fixed grid rotations) by a team of nthr: each solve on one thread, from a copy of this
    ! object, to its end; batch%irot_out holds a solve's rotation (0: no better shift), batch%cxy its score and shift
    subroutine minimize_batch( self, batch, nthr )
        class(pftc_shsrch_grad),      intent(inout) :: self
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: nthr
        type(pftc_shsrch_grad), allocatable :: objs(:)
        integer                             :: e, ithr, irot
        if( .not. batch_ready(self, batch, nthr, POLAR_CONT_SOLVES%shift) ) return
        allocate(objs(nthr))
        do ithr = 1, nthr
            objs(ithr) = self
        end do
        !$omp parallel do num_threads(nthr) default(shared) private(e, ithr, irot) schedule(static, 1) proc_bind(close)
        do e = 1, size(batch%iptcl)
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            call objs(ithr)%set_indices(batch%iref(e), batch%iptcl(e))
            irot = batch%irot(e)
            batch%cxy(:, e)     = objs(ithr)%minimize(irot, sh_rot=batch%sh_rot, xy_in=batch%xy(:, e))
            batch%irot_out(e)   = irot
            batch%nevals(e)     = objs(ithr)%nevals
            batch%niter(e)      = objs(ithr)%niter
            batch%naccepted(e)  = objs(ithr)%naccepted
        end do
        !$omp end parallel do
    end subroutine minimize_batch

    ! the joint or view solves of batch from their seed cells by a team of nthr, each on one thread to its end; the view
    ! solve's drawn reference (state 1, the particle's half, batch%rref) set on the solve's thread first
    subroutine minimize_joint_batch( self, batch, nthr )
        class(pftc_shsrch_grad),      intent(inout) :: self
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: nthr
        type(pftc_shsrch_grad), allocatable :: objs(:)
        integer                             :: e, ithr, irot, n
        if( .not. batch_ready(self, batch, nthr, self%search_mode) ) return
        n = self%ndim
        allocate(objs(nthr))
        do ithr = 1, nthr
            objs(ithr) = self
        end do
        !$omp parallel do num_threads(nthr) default(shared) private(e, ithr, irot) schedule(static, 1) proc_bind(close)
        do e = 1, size(batch%iptcl)
            ithr = 1
            !$ ithr = omp_get_thread_num() + 1
            call objs(ithr)%set_indices(batch%iref(e), batch%iptcl(e))
            if( self%search_mode == POLAR_CONT_SOLVES%view ) call self%cont%set_view_ref(1, &
                &self%pftc%ptcl_iseven(batch%iptcl(e)), batch%rref(:, :, e))
            batch%cxy(:, e) = objs(ithr)%minimize_joint(irot, batch%xy(:, e), batch%sh_rot, batch%rotind_frac(e), &
                &evaluation_valid=batch%valid(e), improved=batch%improved(e), initial_cost_out=batch%initial_cost(e), &
                &irot_in=batch%irot(e), xsol=batch%xsol(1:n, e))
            batch%irot_out(e)  = irot
            batch%nevals(e)    = objs(ithr)%nevals
            batch%niter(e)     = objs(ithr)%niter
            batch%naccepted(e) = objs(ithr)%naccepted
        end do
        !$omp end parallel do
    end subroutine minimize_joint_batch

    ! the last solve's evaluations (the start's included), engine iterations and accepted steps
    subroutine get_solve_counts( self, nevals, niter, naccepted )
        class(pftc_shsrch_grad), intent(in)  :: self
        integer,                 intent(out) :: nevals, niter, naccepted
        nevals    = self%nevals
        niter     = self%niter
        naccepted = self%naccepted
    end subroutine get_solve_counts

    ! the refusal of the last set-up or batch, empty when there was none
    function message( self ) result(msg)
        class(pftc_shsrch_grad), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

    ! idempotent teardown
    subroutine kill( self )
        class(pftc_shsrch_grad), intent(inout) :: self
        if( allocated(self%rot_cs) ) deallocate(self%rot_cs)
        self%pftc        => null()
        self%cont        => null()
        self%search_mode = 0
        self%ndim        = 0
        self%nrots       = 0
        self%prior_w     = 0._real64
        self%prior_u0    = 0._real64
        self%exists      = .false.
    end subroutine kill

    ! ---- private ---------------------------------------------------------------------------------------------------

    ! the angle of grid rotation irot in degrees (single precision, SIMPLE's get_rot)
    pure real(real32) function get_rot( self, irot )
        class(pftc_shsrch_grad), intent(in) :: self
        integer,                 intent(in) :: irot
        get_rot = real(irot - 1, real32) * self%dang
    end function get_rot

    ! the prior's centre in the optimizer's frame at grid rotation irot: R(irot) u0
    pure function prior_centre_rot( self, irot ) result(xy0)
        class(pftc_shsrch_grad), intent(in) :: self
        integer,                 intent(in) :: irot
        real(real64) :: xy0(2)
        xy0(1) =  self%rot_cs(1, irot) * self%prior_u0(1) + self%rot_cs(2, irot) * self%prior_u0(2)
        xy0(2) = -self%rot_cs(2, irot) * self%prior_u0(1) + self%rot_cs(1, irot) * self%prior_u0(2)
    end function prior_centre_rot

    ! the prior's centre at the continuous angle ang (degrees), c0 = R(ang) u0, and its derivative per unit of the
    ! rotation index (one unit = dang degrees)
    pure subroutine prior_centre_angle( self, ang, dang, c0, dc0 )
        class(pftc_shsrch_grad), intent(in)  :: self
        real(real64),            intent(in)  :: ang, dang
        real(real64),            intent(out) :: c0(2), dc0(2)
        real(real64) :: a, c, s
        a = ang * DPI / 180._real64
        c = cos(a)
        s = sin(a)
        c0(1)  =  c * self%prior_u0(1) + s * self%prior_u0(2)
        c0(2)  = -s * self%prior_u0(1) + c * self%prior_u0(2)
        dc0(1) = (-s * self%prior_u0(1) + c * self%prior_u0(2)) * dang * DPI / 180._real64
        dc0(2) = (-c * self%prior_u0(1) - s * self%prior_u0(2)) * dang * DPI / 180._real64
    end subroutine prior_centre_angle

    ! SIMPLE's lm callback (grad_shsrch_fdfcurvfun): the solve's loss at vec with the shift prior, its gradient and its
    ! matrix; the joint and view solves keep their first evaluation's cost, the shift solve its matrix per rotation
    subroutine costs( self, vec, f, grad, curv )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real64),            intent(in)    :: vec(:)
        real(real64),            intent(out)   :: f, grad(:), curv(:,:)
        real(real64) :: dprior(2), c0(2), dc0(2), dang, d(2), jprior(2, 5)
        integer      :: axis, n
        n = size(vec)
        if( self%search_mode == POLAR_CONT_SOLVES%shift )then
            if( self%shift_curv_irot /= self%cur_inpl_idx )then
                call self%pftc%gen_shift_curv_for_rot_8_aln(self%reference, self%particle, vec(1:2), &
                    &self%cur_inpl_idx, f, grad, self%shift_curv)
                self%shift_curv_irot = self%cur_inpl_idx
            else
                call self%pftc%gen_shift_curv_for_rot_8_aln(self%reference, self%particle, vec(1:2), &
                    &self%cur_inpl_idx, f, grad)
            endif
            curv = self%shift_curv
            if( self%prior_w > 0._real64 )then
                dprior = vec(1:2) - self%prior_centre_rot(self%cur_inpl_idx)
                f      = f + self%prior_w * sum(dprior**2)
                grad   = grad + 2._real64 * self%prior_w * dprior
                do axis = 1, 2
                    curv(axis, axis) = curv(axis, axis) + 2._real64 * self%prior_w
                end do
            endif
            return
        endif
        if( self%search_mode == POLAR_CONT_SOLVES%view )then
            call self%cont%eval(self%particle, vec(1:5), f, grad(1:5), curv(1:5, 1:5))
        else
            call self%pftc%gen_raw_euclid_grad_at_angle(self%reference, self%particle, vec(1:2), vec(3), f, grad(1:3))
            call self%pftc%gen_joint_curv_at_angle(self%reference, self%particle, vec(1:2), vec(3), curv(1:3, 1:3))
        endif
        if( self%prior_w > 0._real64 )then
            ! the MAP loss: L + w |xy - c0(ang)|**2 with c0 the stored centre at the continuous angle
            dang = real(self%dang, real64)
            call self%prior_centre_angle((vec(3) - 1._real64) * dang, dang, c0, dc0)
            d         = vec(1:2) - c0
            f         = f + self%prior_w * sum(d**2)
            grad(1:2) = grad(1:2) + 2._real64 * self%prior_w * d
            grad(3)   = grad(3) - 2._real64 * self%prior_w * sum(d * dc0)
            jprior      = 0._real64
            jprior(1, 1) = 1._real64
            jprior(2, 2) = 1._real64
            jprior(:, 3) = -dc0
            curv = curv + 2._real64 * self%prior_w * matmul(transpose(jprior(:, 1:n)), jprior(:, 1:n))
        endif
        if( .not. self%joint_initial_cost_valid )then
            self%joint_initial_cost       = f
            self%joint_initial_cost_valid = .true.
        endif
    end subroutine costs

    ! opt_lm's solve from x within the limits: the start projected into the box (single-precision start and limits,
    ! as SIMPLE's opt_spec), the engine on the bounded problem with opt_lm's stops, every requested point's terms from
    ! costs; x and x_8 the solution, lowest_cost the objective there in single precision
    subroutine solve_lm( self, lowest_cost )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32),            intent(out)   :: lowest_cost
        type(bounded_problem) :: problem
        type(lm_state)        :: st
        real(real64)          :: f, g(self%ndim), c(self%ndim, self%ndim)
        integer               :: n, req
        logical               :: ok
        n = self%ndim
        call problem%start(real(self%x(1:n), real64), real(self%limits(1:n, 1), real64), real(self%limits(1:n, 2), real64))
        call self%costs(problem%x, f, g, c)
        ok = lm_begin(st, bounded_lm_options(n, self%maxits, self%factr, POLAR_CONT_PGTOL), f, g, c)
        if( ok )then
            do
                call lm_advance(st, problem, req)
                if( req == LM_REQUEST_NONE ) exit
                if( req == LM_REQUEST_TRIAL )then
                    call self%costs(problem%trial, f, g, c)
                else
                    call self%costs(problem%x, f, g, c)
                endif
                call lm_answer(st, problem, f, g, c)
            end do
        endif
        self%x_8(1:n)  = problem%x
        self%x(1:n)    = real(problem%x, real32)
        lowest_cost    = real(st%outcome%f, real32)
        self%nevals    = st%outcome%nevals + 1
        self%niter     = st%outcome%niter
        self%naccepted = st%outcome%naccepted
    end subroutine solve_lm

    ! a batch's set-up checked: the object made for the solve, a team, and the record's arrays of one length (the
    ! outputs allocated here); the refusal in msg
    logical function batch_ready( self, batch, nthr, mode ) result(ok)
        class(pftc_shsrch_grad),      intent(inout) :: self
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: nthr, mode
        integer :: n
        ok = .false.
        self%msg = ''
        if( .not. self%exists .or. self%search_mode /= mode )then
            self%msg = 'pftc_shsrch_grad: refused: the batch is not of the solve the object was made for'
            return
        endif
        if( nthr < 1 .or. .not. allocated(batch%iptcl) )then
            self%msg = 'pftc_shsrch_grad: refused: a batch needs a team and its entries'
            return
        endif
        n = size(batch%iptcl)
        if( size(batch%iref) /= n .or. size(batch%irot) /= n .or. any(shape(batch%xy) /= [2, n]) )then
            self%msg = 'pftc_shsrch_grad: refused: the batch''s entries are not of one length'
            return
        endif
        if( mode == POLAR_CONT_SOLVES%view )then
            if( .not. allocated(batch%rref) )then
                self%msg = 'pftc_shsrch_grad: refused: the view solves need their drawn references'
                return
            endif
            if( any(shape(batch%rref) /= [3, 3, n]) )then
                self%msg = 'pftc_shsrch_grad: refused: the view solves need their drawn references'
                return
            endif
        endif
        if( allocated(batch%irot_out) ) deallocate(batch%irot_out, batch%cxy, batch%rotind_frac, batch%valid, &
            &batch%improved, batch%initial_cost, batch%xsol, batch%nevals, batch%niter, batch%naccepted)
        allocate(batch%irot_out(n), batch%cxy(3, n), batch%rotind_frac(n), batch%valid(n), batch%improved(n), &
            &batch%initial_cost(n), batch%xsol(5, n), batch%nevals(n), batch%niter(n), batch%naccepted(n))
        batch%irot_out     = 0
        batch%cxy          = 0._real32
        batch%rotind_frac  = 0._real64
        batch%valid        = .false.
        batch%improved     = .false.
        batch%initial_cost = 0._real64
        batch%xsol         = 0._real64
        batch%nevals       = 0
        batch%niter        = 0
        batch%naccepted    = 0
        ok = .true.
    end function batch_ready

    ! the score of a cost: exp(-loss) in [0, 1]
    pure real(real32) function cost_to_score( cost )
        real(real64), intent(in) :: cost
        cost_to_score = real(exp(-max(0._real64, cost)), real32)
    end function cost_to_score

    ! whether a shift lies in the disk of radius (no radius, or one not positive: always), allowing the rounding of a
    ! single-precision rotation at the rim
    pure logical function shift_inside_disk( xy, radius ) result(inside)
        real(real32),           intent(in) :: xy(2)
        real(real32), optional, intent(in) :: radius
        real(real64) :: bound
        inside = .true.
        if( .not. present(radius) ) return
        if( radius <= 0._real32 ) return
        bound  = real(radius, real64) * (1._real64 + 8._real64 * real(epsilon(1._real32), real64))
        inside = all(ieee_is_finite(xy))
        if( inside ) inside = sum(real(xy, real64)**2) <= bound**2
    end function shift_inside_disk

    ! SIMPLE's 2D rotation matrix of ang degrees, [[c, s], [-s, c]]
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

    ! the same matrix as a function
    pure function rot2d( ang ) result(mat)
        real(real32), intent(in) :: ang
        real(real32) :: mat(2, 2)
        call rotmat2d(ang, mat)
    end function rot2d

end module mlxf_toy_pftc_shsrch_grad
