!@descr: host toy of SIMPLE's continuous polar searches (pftc_shsrch_grad) under lm: the shift (fixed or alternating with the rotation), joint and view solves, the cell's refinement, the shift prior, the transaction, the scans' profile, the host batch entries, and the bounded problem opt_lm hands the engine
! pftc_shsrch_grad keeps SIMPLE's names and transaction: the start from the seed (single precision), the prior's centre
! as a stored shift, the alternation of solves and all-rotation scans (each accepted iterate scanned, the last scan
! cached), the joint mode's loosened relative stops, the solve by the resumable engine on the bounded problem (SIMPLE's
! spec_problem of opt_lm: the start projected into the box, outward-frozen bounds, the step clipped, the trial clamped,
! opt_lm's stops), the validity and material improvement tests. The batch entries run each solve on one thread.
module mlxf_toy_pftc_shsrch_grad
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite, ieee_value, ieee_quiet_nan
!$ use omp_lib,                 only: omp_get_thread_num
use mlxf_test_defs,             only: LM_REQUEST_NONE, LM_REQUEST_TRIAL, POLAR_CONT_SOLVES, POLAR_CONT_FACTR, &
                                      POLAR_CONT_PGTOL, SHSRCH_MAX_EVALS, lm_options, polar_cont_solve_batch, &
                                      polar_cont_round, cell_inputs, polar_cell_batch, polar_cell_rows, &
                                      CELL_PATCH_HALF, CELL_PATCH_NODES, CELL_FIT_MIN_CURV, CELL_FITS, POLAR_DIST_MAX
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
! and continuous rotation index, the alternations' cap and whether the rotation alternates with the shift, the solve
! (POLAR_CONT_SOLVES), the first evaluation's cost, factr as specified, the shift solve's matrix and its rotation, the
! scans' counts and seconds (all, the solver's; the solver with them) and whether the solver runs, the last scan and
! its shift, the prior's weight and centre, the rotations' cosines and sines; the opt_spec members the toy reads (ndim,
! limits, x, x_8, factr). The toy's own: the angular step (degrees), the last solve's evaluations, iterations and
! accepted steps, the last minimize's alternations, the refusal of a set-up or a search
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
    integer                           :: max_evals                = SHSRCH_MAX_EVALS
    logical                           :: opt_angle                = .false.
    integer                           :: search_mode              = 0
    real(real64)                      :: joint_initial_cost       = 0._real64
    logical                           :: joint_initial_cost_valid = .false.
    real(real64)                      :: factr0                   = POLAR_CONT_FACTR
    real(real64)                      :: shift_curv(2, 2)         = 0._real64
    integer                           :: shift_curv_irot          = 0
    integer(int64)                    :: profile_scans(2)         = 0_int64
    real(real64)                      :: profile_secs(3)          = 0._real64
    logical                           :: in_solver                = .false.
    real(real32),         allocatable :: vals_cache(:)
    real(real32)                      :: vals_cache_xy(2)         = 0._real32
    logical                           :: vals_cache_on            = .false.
    logical                           :: vals_cache_valid         = .false.
    real(real64)                      :: prior_w                  = 0._real64
    real(real64)                      :: prior_u0(2)              = 0._real64
    real(real64),         allocatable :: rot_cs(:,:)
    integer                           :: ndim                     = 0
    real(real32)                      :: limits(5, 2)             = 0._real32
    real(real32)                      :: x(5)                     = 0._real32
    real(real64)                      :: x_8(5)                   = 0._real64
    real(real64)                      :: factr                    = POLAR_CONT_FACTR
    real(real32)                      :: dang                     = 0._real32
    integer                           :: seed_irot                = 0
    real(real32)                      :: seed_coord               = 0._real32
    real(real32)                      :: seed_angle               = 0._real32
    logical                           :: l_seeded                 = .false.
    logical                           :: l_device                 = .false.
    logical                           :: l_fused                  = .false.
    logical                           :: l_refuse                 = .false.
    integer                           :: nevals                   = 0
    integer                           :: niter                    = 0
    integer                           :: naccepted                = 0
    integer                           :: nalternations            = 0
    logical                           :: exists                   = .false.
    character(len=:),     allocatable :: msg
  contains
    procedure          :: new_alternating
    procedure          :: new_fixed
    procedure          :: new_joint
    procedure          :: new_joint_view
    procedure          :: set_indices
    procedure          :: set_limits
    procedure          :: set_shift_prior
    procedure          :: set_prior_centre
    procedure          :: set_eval_form
    procedure          :: minimize
    procedure          :: minimize_joint
    procedure          :: minimize_in_cell
    procedure          :: minimize_in_cell_batch
    procedure          :: minimize_batch
    procedure          :: minimize_joint_batch
    procedure          :: get_solve_counts
    procedure          :: get_scan_profile
    procedure          :: reset_profile
    procedure          :: message
    procedure          :: kill
    procedure, private :: new_common
    procedure, private :: get_rot
    procedure, private :: prior_centre_rot
    procedure, private :: prior_centre_angle
    procedure, private :: costs
    procedure, private :: add_prior
    procedure, private :: solve_lm
    procedure, private :: solve_finish
    procedure, private :: objfun_vals
    procedure, private :: run_optimizer
end type pftc_shsrch_grad

! what a finished joint or view solve is asked (whether the shift is rotated to the reference's frame, the disk's radius, none
! when not positive) and returns: the score and shift, rotation, continuous rotation index, validity,
! improvement and the seed's cost
type :: joint_outcome
    logical      :: sh_rot       = .false.
    real(real32) :: disk         = 0._real32
    real(real32) :: cxy(3)       = 0._real32
    integer      :: irot         = 0
    real(real64) :: rotind_frac  = 0._real64
    logical      :: valid        = .false.
    logical      :: improved     = .false.
    real(real64) :: initial_cost = 0._real64
end type joint_outcome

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

! the problem of a solve whose accepted iterates call back the search (SIMPLE's spec_problem with an opt_callback): the
! alternating search scans every rotation at the iterate and moves to the best one, which changes the objective;
! without srch an accept only adopts the trial
type, extends(bounded_problem) :: alternating_problem
    class(pftc_shsrch_grad), pointer :: srch => null()
  contains
    procedure :: accept => alternating_accept
end type alternating_problem

! one solve of a lockstep batch: its own copy of the search object (the start, the prior, the stops), the bounded
! problem and the engine's state, the engine's last request and the point it asks for (its variables), the start's
! loss of a shift solve, the base terms of the last point evaluated (the loss, its gradient and matrix, before the
! prior), whether the solve is still running and whether it ended before it began (a refused start)
type :: lock_entry
    type(pftc_shsrch_grad) :: obj
    type(bounded_problem)  :: problem
    type(lm_state)         :: st
    integer                :: req    = LM_REQUEST_NONE
    real(real64)           :: pt(5)  = 0._real64
    real(real64)           :: f0     = 0._real64
    real(real64)           :: fr     = 0._real64
    real(real64)           :: gr(5)  = 0._real64
    real(real64)           :: cr(5, 5) = 0._real64
    logical                :: active = .false.
    logical                :: done   = .false.
end type lock_entry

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

    ! the trial adopted; with a search, SIMPLE's callback of the alternating search: every rotation scanned at the
    ! new iterate and the best one taken, a change of rotation a change of the objective (the engine asks again)
    logical function alternating_accept( self, ratio ) result(changed)
        class(alternating_problem), intent(inout) :: self
        real(real64),               intent(in)    :: ratio
        integer :: prev
        self%x  = self%trial
        changed = .false.
        if( .not. associated(self%srch) ) return
        self%srch%x_8(1:2) = self%x
        self%srch%x(1:2)   = real(self%x, real32)
        prev = self%srch%cur_inpl_idx
        call update_discrete_angle(self%srch)
        changed = self%srch%cur_inpl_idx /= prev
    end function alternating_accept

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

    ! the shift solve alternating with the rotation on the calculator pftc (its continuous evaluators set up) within
    ! lims (2, 2): SIMPLE's alternating mode without the coarse grid, each solve by lm; maxits 100 unless given
    subroutine new_alternating( self, pftc, lims, maxits )
        class(pftc_shsrch_grad),     intent(inout) :: self
        class(polarft_calc), target, intent(in)    :: pftc
        real(real32),                intent(in)    :: lims(:,:)
        integer, optional,           intent(in)    :: maxits
        integer :: mx
        mx = 100
        if( present(maxits) ) mx = maxits
        call self%new_common(pftc, POLAR_CONT_SOLVES%shift, lims, mx)
        if( .not. self%exists ) return
        self%opt_angle = .true.
        allocate(self%vals_cache(self%nrots))
    end subroutine new_alternating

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

    ! the device's form of the stage of this solve (the view's cut, the shift's evaluation): fused when asked, with
    ! refuse a kernel source MLX refuses, to test the fallback to the graph; the joint solve has no fused form
    subroutine set_eval_form( self, fused, refuse )
        class(pftc_shsrch_grad), intent(inout) :: self
        logical,                 intent(in)    :: fused
        logical, optional,       intent(in)    :: refuse
        self%l_fused  = fused
        self%l_refuse = .false.
        if( present(refuse) ) self%l_refuse = refuse
    end subroutine set_eval_form

    ! the shift search from xy_in (zero when absent): at grid rotation irot (fixed mode) the start's score exp(-L)
    ! against the solve's; alternating, the start's best rotation and score, then solves and scans until the rotation
    ! stays (at most max_evals). cxy = (score, shift; rotated to the reference's frame when sh_rot, the default); irot
    ! the rotation, 0 when no better shift was found. prior_origin centres the prior at the stored shift zero
    function minimize( self, irot, sh_rot, xy_in, prior_origin ) result(cxy)
        class(pftc_shsrch_grad), intent(inout)        :: self
        integer,                 intent(inout)        :: irot
        logical, optional,       intent(in)           :: sh_rot
        real(real32), optional,  intent(in)           :: xy_in(2)
        logical, optional,       intent(in)           :: prior_origin
        real(real32) :: cxy(3), lowest_cost
        real(real64) :: lowest_cost_overall, f0, g0(2)
        logical      :: l_sh_rot, l_prior_origin
        cxy = ieee_value(1._real32, ieee_quiet_nan)
        if( .not. self%exists .or. self%search_mode /= POLAR_CONT_SOLVES%shift )then
            irot = 0
            return
        endif
        self%nalternations = 0
        if( self%opt_angle )then
            if( self%pftc%uses_device() )then
                self%msg = 'pftc_shsrch_grad%minimize: refused: the alternating search runs on the host route only: '// &
                    &'its all-rotation scans are gen_objfun_vals on the host memos'
                irot = 0
                return
            endif
        else if( irot < 1 .or. irot > self%nrots )then
            irot = 0
            return
        endif
        self%msg = ''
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
        call self%pftc%load_ref_aln_8(self%reference, self%particle)
        self%shift_curv_irot = 0
        if( self%opt_angle )then
            cxy = minimize_alternating(self, irot, l_sh_rot)
            return
        endif
        self%cur_inpl_idx    = irot
        self%cur_inpl_rotind = real(irot, real32)
        ! the start's score exp(-L), the residual sum of the shift evaluator
        call self%pftc%gen_shift_curv_for_rot_8_aln(self%reference, self%particle, self%x_8(1:2), irot, f0, g0)
        lowest_cost_overall = -exp(-f0)
        call self%run_optimizer(lowest_cost)
        cxy = shift_end(self, lowest_cost, lowest_cost_overall, irot, l_sh_rot)
    end function minimize

    ! SIMPLE's alternation from the start x: the start's all-rotation scan (the rotation its best), then solves at the
    ! current rotation each followed by a scan at its solution (the cached one when the solve ended on the iterate
    ! its callback scanned), until the rotation stays or max_evals; the better of the start and the end is kept
    function minimize_alternating( self, irot, sh_rot ) result(cxy)
        class(pftc_shsrch_grad), intent(inout) :: self
        integer,                 intent(inout) :: irot
        logical,                 intent(in)    :: sh_rot
        real(real32) :: cxy(3), corrs(self%nrots), lowest_cost, rotmat(2, 2)
        real(real64) :: lowest_cost_overall
        integer      :: i, loc
        cxy = ieee_value(1._real32, ieee_quiet_nan)
        self%vals_cache_on    = .true.
        self%vals_cache_valid = .false.
        self%nalternations    = 0
        call self%objfun_vals(self%x(1:2), corrs)
        self%cur_inpl_idx    = maxloc(corrs, dim=1)
        self%cur_inpl_rotind = real(self%cur_inpl_idx, real32)
        lowest_cost_overall  = -corrs(self%cur_inpl_idx)
        do i = 1, self%max_evals
            self%nalternations = i
            call self%run_optimizer(lowest_cost)
            loc = self%cur_inpl_idx
            call self%objfun_vals(self%x(1:2), corrs)
            self%cur_inpl_idx    = maxloc(corrs, dim=1)
            self%cur_inpl_rotind = real(self%cur_inpl_idx, real32)
            if( self%cur_inpl_idx == loc ) exit
        end do
        lowest_cost = -corrs(self%cur_inpl_idx)
        if( lowest_cost < lowest_cost_overall )then
            irot    = self%cur_inpl_idx
            cxy(1)  = -lowest_cost
            cxy(2:) = self%x(1:2)
            if( sh_rot )then
                call rotmat2d(self%get_rot(irot), rotmat)
                cxy(2:) = matmul(cxy(2:), rotmat)
            endif
        else
            irot = 0
        endif
        self%vals_cache_on    = .false.
        self%vals_cache_valid = .false.
    end function minimize_alternating

    ! the result of a finished shift solve (lowest_cost lm's cost, the start's score lowest_cost_overall): the score and
    ! shift when the solve found a better shift, rotated to the reference's frame when sh_rot; irot 0 otherwise
    function shift_end( self, lowest_cost, lowest_cost_overall, irot, sh_rot ) result(cxy)
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32),            intent(in)    :: lowest_cost
        real(real64),            intent(in)    :: lowest_cost_overall
        integer,                 intent(inout) :: irot
        logical,                 intent(in)    :: sh_rot
        real(real32) :: cxy(3), rotmat(2, 2), cost
        cxy = ieee_value(1._real32, ieee_quiet_nan)
        ! lm's cost (the loss and its prior) as the score's cost, -exp(-loss)
        cost = -real(exp(-real(lowest_cost, real64)), real32)
        if( cost < lowest_cost_overall )then
            cxy(1)  = -real(cost, real32)
            cxy(2:) = self%x(1:2)
            if( sh_rot )then
                call rotmat2d(self%get_rot(irot), rotmat)
                cxy(2:) = matmul(cxy(2:), rotmat)
            endif
        else
            irot = 0
        endif
    end function shift_end

    ! the joint or view solve from the seed cell irot_in (or the continuous rotind_seed) at xy_in: the rotation bounded
    ! to two cells either side of the seed, the first evaluation the seed's cost; a solve is valid when its costs are
    ! finite, its point inside the limits, its cost not below -JOINT_NEG_COST_TOL, an improvement when the cost fell
    ! materially and neither a coordinate is pinned to a bound nor the shift to the disk's rim; otherwise the seed is
    ! returned (irot = irot_in)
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
        real(real32)        :: cxy(3), lowest_cost
        type(joint_outcome) :: res
        cxy         = ieee_value(1._real32, ieee_quiet_nan)
        irot        = irot_in
        rotind_frac = ieee_value(1._real64, ieee_quiet_nan)
        if( present(evaluation_valid) ) evaluation_valid = .false.
        if( present(improved) ) improved = .false.
        if( present(initial_cost_out) ) initial_cost_out = rotind_frac
        if( .not. self%exists .or. self%search_mode == POLAR_CONT_SOLVES%shift .or. irot_in < 1 .or. &
            &irot_in > self%nrots ) return
        call joint_begin(self, irot_in, xy_in, rotind_seed)
        if( present(xsol) ) xsol = self%x_8(1:size(xsol))
        call self%run_optimizer(lowest_cost)
        res%sh_rot = sh_rot
        res%disk   = 0._real32
        if( present(disk_radius) ) res%disk = disk_radius
        call joint_end(self, lowest_cost, xy_in, res)
        cxy         = res%cxy
        irot        = res%irot
        rotind_frac = res%rotind_frac
        if( present(evaluation_valid) ) evaluation_valid = res%valid
        if( present(improved) ) improved = res%improved
        if( present(initial_cost_out) ) initial_cost_out = res%initial_cost
        if( present(xsol) .and. res%improved ) xsol = self%x_8(1:size(xsol))
    end function minimize_joint

    ! the refinement from a coarse map's cell xy_cell (the reference's axes at irot, the map's step): the alternating
    ! search from the cell in a box of one step about it within the limits, the prior centred at the stored shift; a
    ! result outside the disk (disk_radius positive) or none falls back to the cell at its best rotation. cxy is the
    ! score and the shift in the particle's axes; l_cont_refined says it beat the stored shift's best rotation, which
    ! origin_corr gives when present (the dense row's best at the stored shift, from the block's kernel) in place of
    ! the scan at the origin; the prior is centred at the stored shift, so its factor there is one
    subroutine minimize_in_cell( self, irot, xy_cell, step, cxy, l_cont_refined, disk_radius, origin_corr )
        class(pftc_shsrch_grad), intent(inout) :: self
        integer,                 intent(inout) :: irot
        real(real32),            intent(in)    :: xy_cell(2), step
        real(real32),            intent(out)   :: cxy(3)
        logical,                 intent(out)   :: l_cont_refined
        real(real32), optional,  intent(in)    :: disk_radius
        real(real32), optional,  intent(in)    :: origin_corr
        type(cell_inputs)         :: ci
        real(real32), allocatable :: corrs(:)
        cxy            = ieee_value(1._real32, ieee_quiet_nan)
        l_cont_refined = .false.
        if( .not. cell_ready(self) )then
            irot = 0
            return
        endif
        ci = cell_inputs(irot=irot, xy_cell=xy_cell, step=step)
        if( present(disk_radius) ) ci%disk = disk_radius
        call cell_solve(self, ci, irot, cxy)
        ! the stored shift at its best rotation, the prior's centre
        if( present(origin_corr) )then
            l_cont_refined = cxy(1) > origin_corr
        else
            allocate(corrs(self%nrots))
            call self%objfun_vals([0._real32, 0._real32], corrs)
            l_cont_refined = cxy(1) > maxval(corrs)
        endif
    end subroutine minimize_in_cell

    ! whether the cell's refinement can run: a shift search object on the host route (else refused, message)
    logical function cell_ready( self ) result(ok)
        class(pftc_shsrch_grad), intent(inout) :: self
        ok = .false.
        if( .not. self%exists .or. self%search_mode /= POLAR_CONT_SOLVES%shift )then
            self%msg = 'pftc_shsrch_grad%minimize_in_cell: refused: the cell''s refinement needs a shift search object'
            return
        endif
        if( self%pftc%uses_device() )then
            self%msg = 'pftc_shsrch_grad%minimize_in_cell: refused: the cell''s refinement runs on the host route '// &
                &'only: its all-rotation scans are gen_objfun_vals on the host memos, which the MLX backend does not hold'
            return
        endif
        self%msg = ''
        ok       = .true.
    end function cell_ready

    ! minimize_in_cell's search of the cell ci (rotation, shift, step, disk): the alternating search in a box of one
    ! step about the cell within the limits, the prior centred at the stored shift; a result outside the disk or
    ! none falls back to the cell at its best rotation; irot and cxy (score, shift in the particle's axes) answer
    subroutine cell_solve( self, ci, irot, cxy )
        class(pftc_shsrch_grad), intent(inout) :: self
        type(cell_inputs),       intent(in)    :: ci
        integer,                 intent(out)   :: irot
        real(real32),            intent(out)   :: cxy(3)
        real(real32), allocatable :: corrs(:)
        real(real32)              :: lims_orig(2, 2), lims_box(2, 2)
        allocate(corrs(self%nrots))
        irot           = ci%irot
        lims_orig      = self%limits(1:2, 1:2)
        lims_box(:, 1) = max(lims_orig(:, 1), ci%xy_cell - ci%step)
        lims_box(:, 2) = min(lims_orig(:, 2), ci%xy_cell + ci%step)
        call self%set_limits(lims_box)
        cxy = self%minimize(irot, sh_rot=.true., xy_in=ci%xy_cell, prior_origin=.true.)
        call self%set_limits(lims_orig)
        if( irot > 0 .and. ci%disk > 0._real32 )then
            if( .not. shift_inside_disk(cxy(2:3), ci%disk) ) irot = 0
        endif
        if( irot < 1 )then
            ! a rejected refinement keeps the cell, scored at its own best rotation
            call self%objfun_vals(ci%xy_cell, corrs)
            irot     = maxloc(corrs, dim=1)
            cxy(1)   = corrs(irot)
            cxy(2:3) = shift_ref2ptcl(ci%xy_cell, self%get_rot(irot))
        endif
    end subroutine cell_solve

    ! the refinements of a batch of cells on the device, each by a patch of shifted references and no iteration: the
    ! nodes of a square of one map step about the cell, a quarter of the step apart, scored at every rotation; among
    ! the nodes inside the limits and the disk (the cell always) the best and its rotation; a quadratic fitted to that
    ! node's stencil at that rotation, and one more row at the fitted shift, kept when its best loss is below the
    ! node's. An answer is minimize_in_cell's, the origin's best read from cb%origin_corr, or from one more row at
    ! the stored shift where the batch brings none
    subroutine minimize_in_cell_batch( self, cb )
        class(pftc_shsrch_grad), intent(inout) :: self
        type(polar_cell_batch),  intent(inout) :: cb
        type(polar_cell_rows)     :: cr, fr
        integer,      allocatable :: who(:)
        real(real32), allocatable :: xy(:,:), loss(:)
        real(real64)              :: v(-1:1, -1:1), d(2), p(2), spacing
        integer                   :: n, e, k, ia, ib, side, nf, j
        n = size(cb%iptcl)
        if( allocated(cb%irot_out) ) deallocate(cb%irot_out, cb%cxy, cb%refined, cb%fit, cb%node_xy, cb%node_loss, &
            &cb%stencil, cb%fit_xy)
        allocate(cb%irot_out(n), cb%cxy(3, n), cb%refined(n), cb%fit(n), cb%node_xy(2, n), cb%node_loss(n), &
            &cb%stencil(9, n), cb%fit_xy(2, n), xy(2, n), loss(n), who(n))
        cb%irot_out  = 0
        cb%cxy       = ieee_value(1._real32, ieee_quiet_nan)
        cb%refined   = .false.
        cb%fit       = 0
        cb%node_xy   = 0._real32
        cb%node_loss = huge(1._real32)
        cb%stencil   = 0._real64
        cb%fit_xy    = 0._real64
        if( .not. cells_ready(self, cb) ) return
        if( .not. allocated(cb%origin_corr) )then
            call origin_scores(self, cb)
            if( len(self%msg) > 0 ) return
        endif
        side    = 2 * CELL_PATCH_HALF + 1
        spacing = real(cb%step, real64) / real(CELL_PATCH_HALF, real64)
        cr%iptcl  = cb%iptcl
        cr%iref   = cb%iref
        cr%centre = cb%xy
        allocate(cr%offset(2, CELL_PATCH_NODES), cr%allowed(CELL_PATCH_NODES, n))
        do k = 1, CELL_PATCH_NODES
            cr%offset(:, k) = real(real(node_steps(k), real64) * spacing, real32)
        end do
        do e = 1, n
            do k = 1, CELL_PATCH_NODES
                cr%allowed(k, e) = all(node_steps(k) == 0) .or. shift_allowed(self, real(cb%xy(:, e) + cr%offset(:, k), &
                    &real64), cb%disk)
            end do
        end do
        call self%pftc%eval_cell_rows(cr)
        if( len(self%pftc%message()) > 0 )then
            self%msg = 'pftc_shsrch_grad%minimize_in_cell_batch: '//self%pftc%message()
            return
        endif
        ! each cell's best node, and the fit about it where the node has a stencil
        nf = 0
        do e = 1, n
            k = cr%node(e)
            if( cr%irot(e) < 1 .or. k < 1 ) cycle
            cb%irot_out(e)   = cr%irot(e)
            xy(:, e)         = cb%xy(:, e) + cr%offset(:, k)
            loss(e)          = cr%loss(k, e)
            cb%node_xy(:, e) = xy(:, e)
            cb%node_loss(e)  = loss(e)
            cb%fit(e)        = CELL_FITS%edge
            if( any(abs(node_steps(k)) == CELL_PATCH_HALF) ) cycle
            do ib = -1, 1
                do ia = -1, 1
                    v(ia, ib) = real(cr%loss(k + ia + ib * side, e), real64)
                end do
            end do
            cb%stencil(:, e) = reshape(v, [9])
            call quadratic_step(v, d, cb%fit(e))
            if( cb%fit(e) /= 0 ) cycle
            p               = real(xy(:, e), real64) + d * spacing
            cb%fit_xy(:, e) = p
            cb%fit(e)       = CELL_FITS%outside
            if( .not. shift_allowed(self, p, cb%disk) ) cycle
            cb%fit(e) = CELL_FITS%value
            nf        = nf + 1
            who(nf)   = e
        end do
        ! the fitted shifts' rows, one a search, kept where the best loss is below the node's
        if( nf > 0 )then
            fr%iptcl  = cb%iptcl(who(1:nf))
            fr%iref   = cb%iref(who(1:nf))
            fr%centre = real(cb%fit_xy(:, who(1:nf)), real32)
            allocate(fr%offset(2, 1), fr%allowed(1, nf))
            fr%offset  = 0._real32
            fr%allowed = .true.
            call self%pftc%eval_cell_rows(fr)
            if( len(self%pftc%message()) > 0 )then
                self%msg     = 'pftc_shsrch_grad%minimize_in_cell_batch: '//self%pftc%message()
                cb%irot_out  = 0
                return
            endif
            do j = 1, nf
                e = who(j)
                if( fr%irot(j) < 1 ) cycle
                if( .not. fr%loss(1, j) < loss(e) ) cycle
                cb%fit(e)      = CELL_FITS%kept
                cb%irot_out(e) = fr%irot(j)
                xy(:, e)       = fr%centre(:, j)
                loss(e)        = fr%loss(1, j)
            end do
        endif
        do e = 1, n
            if( cb%irot_out(e) < 1 ) cycle
            cb%cxy(1, e) = 0._real32
            if( real(loss(e), real64) <= POLAR_DIST_MAX ) cb%cxy(1, e) = exp(-max(0._real32, loss(e)))
            cb%cxy(2:3, e) = shift_ref2ptcl(xy(:, e), self%get_rot(cb%irot_out(e)))
            cb%refined(e)  = cb%cxy(1, e) > cb%origin_corr(e)
        end do
    end subroutine minimize_in_cell_batch

    ! whether a batch of cells can be refined: a shift search object on the device route, a batch whose arrays agree
    ! and a map step (else refused, message)
    logical function cells_ready( self, cb ) result(ok)
        class(pftc_shsrch_grad), intent(inout) :: self
        type(polar_cell_batch),  intent(in)    :: cb
        integer :: n
        ok = .false.
        n  = size(cb%iptcl)
        if( .not. self%exists .or. self%search_mode /= POLAR_CONT_SOLVES%shift )then
            self%msg = 'pftc_shsrch_grad%minimize_in_cell_batch: refused: the cells'' refinement needs a shift search object'
            return
        endif
        if( .not. self%pftc%uses_device() )then
            self%msg = 'pftc_shsrch_grad%minimize_in_cell_batch: refused: the patch of shifted references runs on '// &
                &'the device route only'
            return
        endif
        ok = size(cb%iref) == n .and. size(cb%xy, 2) == n .and. cb%step > 0._real32
        if( ok .and. allocated(cb%origin_corr) ) ok = size(cb%origin_corr) == n
        self%msg = ''
        if( .not. ok ) self%msg = 'pftc_shsrch_grad%minimize_in_cell_batch: refused: the batch''s arrays do not '// &
            &'agree, or no map step'
    end function cells_ready

    ! the origin's best score of every search of a batch that brings none: one row a search at the stored shift on
    ! the device, its best rotation's score (what minimize_in_cell's scan at the origin gives)
    subroutine origin_scores( self, cb )
        class(pftc_shsrch_grad), intent(inout) :: self
        type(polar_cell_batch),  intent(inout) :: cb
        type(polar_cell_rows) :: orow
        integer               :: n, e
        n = size(cb%iptcl)
        allocate(cb%origin_corr(n))
        cb%origin_corr = 0._real32
        if( n < 1 ) return
        orow%iptcl = cb%iptcl
        orow%iref  = cb%iref
        allocate(orow%centre(2, n), orow%offset(2, 1), orow%allowed(1, n))
        orow%centre  = 0._real32
        orow%offset  = 0._real32
        orow%allowed = .true.
        call self%pftc%eval_cell_rows(orow)
        if( len(self%pftc%message()) > 0 )then
            self%msg = 'pftc_shsrch_grad%minimize_in_cell_batch: '//self%pftc%message()
            return
        endif
        do e = 1, n
            if( orow%irot(e) < 1 ) cycle
            if( real(orow%loss(1, e), real64) <= POLAR_DIST_MAX ) cb%origin_corr(e) = exp(-max(0._real32, orow%loss(1, e)))
        end do
    end subroutine origin_scores

    ! the steps of node k of a patch from its centre along the two axes, the first fastest
    pure function node_steps( k ) result(ab)
        integer, intent(in) :: k
        integer :: ab(2), side
        side = 2 * CELL_PATCH_HALF + 1
        ab   = [mod(k - 1, side), (k - 1) / side] - CELL_PATCH_HALF
    end function node_steps

    ! whether the shift xy (the reference's axes) lies inside the object's limits and the disk (radius positive)
    pure logical function shift_allowed( self, xy, disk ) result(inside)
        class(pftc_shsrch_grad), intent(in) :: self
        real(real64),            intent(in) :: xy(2)
        real(real32),            intent(in) :: disk
        inside = all(xy >= real(self%limits(1:2, 1), real64)) .and. all(xy <= real(self%limits(1:2, 2), real64))
        if( inside ) inside = shift_inside_disk(real(xy, real32), disk)
    end function shift_allowed

    ! the step d (in node spacings) to the stationary point of the least-squares quadratic over a node's stencil v of
    ! losses; code 0 when the curvature is positive definite, its ratio at least CELL_FIT_MIN_CURV and the step within
    ! one spacing, else the CELL_FITS code of the guard that refused it
    pure subroutine quadratic_step( v, d, code )
        real(real64), intent(in)  :: v(-1:1, -1:1)
        real(real64), intent(out) :: d(2)
        integer,      intent(out) :: code
        real(real64) :: g(2), h(3), det, tr, lmax, lmin
        integer      :: ia, ib
        d = 0._real64
        g = 0._real64
        h = 0._real64
        do ib = -1, 1
            do ia = -1, 1
                g(1) = g(1) + real(ia, real64) * v(ia, ib) / 6._real64
                g(2) = g(2) + real(ib, real64) * v(ia, ib) / 6._real64
                h(1) = h(1) + (real(ia * ia, real64) - 2._real64 / 3._real64) * v(ia, ib)
                h(2) = h(2) + (real(ib * ib, real64) - 2._real64 / 3._real64) * v(ia, ib)
                h(3) = h(3) + real(ia * ib, real64) * v(ia, ib) / 4._real64
            end do
        end do
        det  = h(1) * h(2) - h(3)**2
        tr   = h(1) + h(2)
        lmax = 0.5_real64 * (tr + sqrt(max(0._real64, tr**2 - 4._real64 * det)))
        lmin = 0.5_real64 * (tr - sqrt(max(0._real64, tr**2 - 4._real64 * det)))
        code = CELL_FITS%curvature
        if( .not. (h(1) > 0._real64 .and. det > 0._real64 .and. lmax > 0._real64) ) return
        if( .not. lmin / lmax >= CELL_FIT_MIN_CURV ) return
        d    = -[h(2) * g(1) - h(3) * g(2), h(1) * g(2) - h(3) * g(1)] / det
        code = CELL_FITS%step
        if( .not. all(abs(d) <= 1._real64) ) return
        code = 0
    end subroutine quadratic_step

    ! the set-up of a joint or view solve from the seed cell irot_in (or the continuous rotind_seed) at xy_in: the start,
    ! the box (the rotation two cells either side of the seed, or at the seed where the angular domain is collapsed),
    ! the prior's centre, the stops
    subroutine joint_begin( self, irot_in, xy_in, rotind_seed )
        class(pftc_shsrch_grad), intent(inout) :: self
        integer,                 intent(in)    :: irot_in
        real(real32),            intent(in)    :: xy_in(2)
        real(real32), optional,  intent(in)    :: rotind_seed
        real(real32) :: joint_lims(5, 2)
        real(real64) :: rel_tol
        integer      :: ndim
        ndim            = self%ndim
        self%seed_irot  = irot_in
        self%seed_coord = real(irot_in, real32)
        self%seed_angle = self%get_rot(irot_in)
        self%l_seeded   = present(rotind_seed)
        if( present(rotind_seed) )then
            self%seed_coord = rotind_seed
            self%seed_angle = (self%seed_coord - 1._real32) * self%dang
        endif
        self%cur_inpl_idx    = irot_in
        self%cur_inpl_rotind = self%seed_coord
        joint_lims(1:ndim, :) = self%limits(1:ndim, :)
        ! a collapsed angular domain asks for the shifts alone: the rotation stays at the seed; otherwise the seed
        ! cell's local neighbourhood, two cells either side
        if( .not. (abs(joint_lims(3, 2) - joint_lims(3, 1)) > 0._real32) )then
            joint_lims(3, :) = self%seed_coord
        else
            joint_lims(3, :) = [self%seed_coord - 2._real32, self%seed_coord + 2._real32]
        endif
        call self%set_limits(joint_lims(1:ndim, :))
        if( self%search_mode == POLAR_CONT_SOLVES%view )then
            self%x(1:5) = [xy_in, self%seed_coord, 0._real32, 0._real32]
        else
            self%x(1:3) = [xy_in, self%seed_coord]
        endif
        self%x_8 = real(self%x, real64)
        ! the prior centred at the start, kept as the stored shift (xy_in is expressed at irot_in)
        call self%set_prior_centre(self%x_8(1:2), irot_in)
        if( present(rotind_seed) ) self%prior_u0 = real(matmul(xy_in, rot2d(self%seed_angle)), real64)
        self%joint_initial_cost       = 0._real64
        self%joint_initial_cost_valid = .false.
        ! the joint matrix's shift-independent terms of this reference, once per solve
        if( self%search_mode == POLAR_CONT_SOLVES%joint .and. .not. self%l_device ) call &
            &self%pftc%load_ref_joint_curv_8(self%reference, self%particle)
        ! the joint mode's relative stops at a tenth of a material gain (the toy has no posterior temperature)
        self%factr = self%factr0
        if( self%search_mode == POLAR_CONT_SOLVES%joint )then
            rel_tol    = 0.1_real64 * JOINT_IMPROVE_REL_TOL
            self%factr = max(self%factr0, rel_tol / epsilon(1._real64))
        endif
    end subroutine joint_begin

    ! the transaction of a finished joint or view solve (lowest_cost its cost): validity, improvement, the bound's
    ! test, and what is returned; the seed when the solve did not improve
    subroutine joint_end( self, lowest_cost, xy_in, res )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32),            intent(in)    :: lowest_cost
        real(real32),            intent(in)    :: xy_in(2)
        type(joint_outcome),     intent(inout) :: res
        real(real32) :: seed_corr
        real(real64) :: initial_cost, final_cost, improve_tol, coordinate_tol(5), brange, mag0, mag1
        integer      :: idim, ndim
        logical      :: valid_result, improved_result, valid_coordinates
        ndim = self%ndim
        res%cxy         = ieee_value(1._real32, ieee_quiet_nan)
        res%irot        = self%seed_irot
        res%rotind_frac = ieee_value(1._real64, ieee_quiet_nan)
        seed_corr    = 0._real32
        initial_cost = self%joint_initial_cost
        final_cost   = real(lowest_cost, real64)
        res%initial_cost = initial_cost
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
        valid_result = self%joint_initial_cost_valid .and. ieee_is_finite(initial_cost) .and. &
            &ieee_is_finite(final_cost) .and. valid_coordinates
        if( valid_result )then
            if( final_cost < -JOINT_NEG_COST_TOL ) valid_result = .false.
        endif
        improved_result = valid_result .and. final_cost < initial_cost - improve_tol
        if( self%l_seeded )then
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
        ! the disk is a bound like the box's: a solution at or beyond its rim is valid and demoted to the seed
        if( improved_result )then
            if( shift_pinned_at_disk(self%x(1:2), res%disk, JOINT_BOUND_TOL) ) improved_result = .false.
        endif
        res%valid    = valid_result
        res%improved = improved_result
        if( .not. improved_result )then
            ! the incoming seed cell and its score
            res%rotind_frac = real(self%seed_coord, real64)
            res%cxy(1)      = seed_corr
            res%cxy(2:)     = xy_in
            if( res%sh_rot ) res%cxy(2:) = matmul(res%cxy(2:), rot2d(self%seed_angle))
            return
        endif
        self%cur_inpl_rotind = self%x(3)
        self%cur_inpl_idx    = modulo(nint(self%cur_inpl_rotind) - 1, self%nrots) + 1
        res%irot             = self%cur_inpl_idx
        res%cxy(1)           = cost_to_score(final_cost)
        res%cxy(2:)          = self%x(1:2)
        res%rotind_frac      = real(self%cur_inpl_rotind, real64)
        if( res%sh_rot ) res%cxy(2:) = matmul(res%cxy(2:), rot2d((self%cur_inpl_rotind - 1._real32) * self%dang))
    end subroutine joint_end

    ! the shift solves of batch (fixed grid rotations) by a team of nthr: each solve on one thread, from a copy of this
    ! object, to its end; batch%irot_out holds a solve's rotation (0: no better shift), batch%cxy its score and shift
    subroutine minimize_batch( self, batch, nthr )
        class(pftc_shsrch_grad),      intent(inout) :: self
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: nthr
        type(pftc_shsrch_grad), allocatable :: objs(:)
        integer                             :: e, ithr, irot
        if( .not. batch_ready(self, batch, nthr, POLAR_CONT_SOLVES%shift) ) return
        if( self%pftc%uses_device() )then
            if( self%opt_angle )then
                self%msg = 'pftc_shsrch_grad: refused: the alternating search runs on the host route only'
                return
            endif
            call lockstep(self, batch, nthr)
            return
        endif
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
        if( self%pftc%uses_device() )then
            call lockstep(self, batch, nthr)
            return
        endif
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

    ! the batch's solves in lockstep rounds on the device: every active solve advanced by the host's team of nthr (the
    ! engine's request, a trial point or the current one), all the requested points evaluated in one round on the
    ! device, every solve answered with its terms (the prior added on the host) until each has ended; each solve's
    ! transaction is the host's. A solve's result does not depend on the batch it is in or on the team
    subroutine lockstep( self, batch, nthr )
        class(pftc_shsrch_grad),      intent(inout) :: self
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: nthr
        type(lock_entry), allocatable :: le(:)
        integer,          allocatable :: act(:)
        integer                       :: e, j, n, m
        n = size(batch%iptcl)
        allocate(le(n), act(n))
        do e = 1, n
            le(e)%obj = self
            le(e)%obj%l_device = .true.
            call le(e)%obj%set_indices(batch%iref(e), batch%iptcl(e))
            call lock_start(le(e), batch, e)
        end do
        m = 0
        do e = 1, n
            if( le(e)%active )then
                m = m + 1
                act(m) = e
            endif
        end do
        if( m > 0 )then
            call lock_round(self, le, batch, act(1:m), .true.)
            !$omp parallel do num_threads(nthr) default(shared) private(j, e) schedule(static, 1) proc_bind(close)
            do j = 1, m
                e = act(j)
                call lock_begin(le(e))
            end do
            !$omp end parallel do
        endif
        do
            !$omp parallel do num_threads(nthr) default(shared) private(e) schedule(static, 1) proc_bind(close)
            do e = 1, n
                if( .not. le(e)%active ) cycle
                call lock_advance(le(e))
            end do
            !$omp end parallel do
            m = 0
            do e = 1, n
                if( le(e)%active )then
                    m = m + 1
                    act(m) = e
                endif
            end do
            if( m == 0 ) exit
            call lock_round(self, le, batch, act(1:m), .false.)
            !$omp parallel do num_threads(nthr) default(shared) private(j, e) schedule(static, 1) proc_bind(close)
            do j = 1, m
                e = act(j)
                call lock_answer(le(e))
            end do
            !$omp end parallel do
        end do
        do e = 1, n
            if( .not. le(e)%done ) call lock_finish(le(e), batch, e)
        end do
    end subroutine lockstep

    ! the set-up of solve e of a batch: the shift solve's start, prior and rotation, or the joint or view solve's seed
    ! (as the host's solves), the bounded problem at the start; a solve whose seed rotation is outside the grid ends
    ! here with the host's refusal
    subroutine lock_start( le, batch, e )
        type(lock_entry),             intent(inout) :: le
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: e
        integer :: n, irot
        n    = le%obj%ndim
        irot = batch%irot(e)
        le%done = .true.
        if( irot < 1 .or. irot > le%obj%nrots )then
            if( le%obj%search_mode == POLAR_CONT_SOLVES%shift )then
                batch%irot_out(e) = 0
                batch%cxy(:, e)   = ieee_value(1._real32, ieee_quiet_nan)
            else
                batch%irot_out(e)      = irot
                batch%cxy(:, e)        = ieee_value(1._real32, ieee_quiet_nan)
                batch%rotind_frac(e)   = ieee_value(1._real64, ieee_quiet_nan)
                batch%initial_cost(e)  = batch%rotind_frac(e)
            endif
            return
        endif
        le%done = .false.
        if( le%obj%search_mode == POLAR_CONT_SOLVES%shift )then
            le%obj%x(1:2)   = batch%xy(:, e)
            le%obj%x_8(1:2) = real(le%obj%x(1:2), real64)
            call le%obj%set_prior_centre(le%obj%x_8(1:2), irot)
            le%obj%shift_curv_irot = 0
            le%obj%cur_inpl_idx    = irot
            le%obj%cur_inpl_rotind = real(irot, real32)
        else
            call joint_begin(le%obj, irot, batch%xy(:, e))
            batch%xsol(1:n, e) = le%obj%x_8(1:n)
        endif
        call le%problem%start(real(le%obj%x(1:n), real64), real(le%obj%limits(1:n, 1), real64), &
            &real(le%obj%limits(1:n, 2), real64))
        le%pt     = 0._real64
        le%pt(1:n) = le%problem%x
        if( le%obj%search_mode == POLAR_CONT_SOLVES%shift ) le%pt(3) = real(irot, real64)
        le%active = .true.
    end subroutine lock_start

    ! one round of the solves in act: the points they ask for evaluated on the device (the first round also, for a
    ! shift solve, at its unprojected start, whose loss is the start's score; its matrix is asked once, with the first
    ! evaluation), the base terms kept in each solve's entry
    subroutine lock_round( self, le, batch, act, first )
        class(pftc_shsrch_grad),      intent(inout) :: self
        type(lock_entry),             intent(inout) :: le(:)
        type(polar_cont_solve_batch), intent(in)    :: batch
        integer,                      intent(in)    :: act(:)
        logical,                      intent(in)    :: first
        type(polar_cont_round) :: rnd
        integer                :: j, e, na, ne
        logical                :: l_shift
        l_shift = self%search_mode == POLAR_CONT_SOLVES%shift
        na = size(act)
        ne = na
        if( l_shift .and. first ) ne = 2 * na
        rnd%solve     = self%search_mode
        rnd%want_curv = .not. l_shift .or. first
        rnd%fused     = self%l_fused
        rnd%refuse    = self%l_refuse
        allocate(rnd%iptcl(ne), rnd%iref(ne), rnd%irot(ne), rnd%x(5, ne))
        if( self%search_mode == POLAR_CONT_SOLVES%view ) allocate(rnd%rref(3, 3, ne))
        do j = 1, ne
            e = act(mod(j - 1, na) + 1)
            rnd%iptcl(j) = le(e)%obj%particle
            rnd%iref(j)  = le(e)%obj%reference
            rnd%irot(j)  = le(e)%obj%cur_inpl_idx
            rnd%x(:, j)  = le(e)%pt
            if( j > na ) rnd%x(1:2, j) = le(e)%obj%x_8(1:2)
            if( self%search_mode == POLAR_CONT_SOLVES%view ) rnd%rref(:, :, j) = batch%rref(:, :, e)
        end do
        if( self%search_mode == POLAR_CONT_SOLVES%view )then
            call self%cont%eval_batch(rnd)
        else
            call self%pftc%eval_round(rnd)
        endif
        do j = 1, na
            e = act(j)
            le(e)%fr = rnd%f(j)
            le(e)%gr = rnd%g(:, j)
            le(e)%cr = rnd%c(:, :, j)
            if( l_shift .and. first ) le(e)%f0 = rnd%f(na + j)
        end do
    end subroutine lock_round

    ! the engine begun on the first evaluation of a solve (the matrix of a shift solve kept for the rotation)
    subroutine lock_begin( le )
        type(lock_entry), intent(inout) :: le
        real(real64) :: f, g(5), c(5, 5)
        integer      :: n
        logical      :: ok
        n = le%obj%ndim
        f = le%fr
        g = le%gr
        c = le%cr
        if( le%obj%search_mode == POLAR_CONT_SOLVES%shift )then
            le%obj%shift_curv      = c(1:2, 1:2)
            le%obj%shift_curv_irot = le%obj%cur_inpl_idx
        endif
        call le%obj%add_prior(le%problem%x, f, g(1:n), c(1:n, 1:n))
        ok = lm_begin(le%st, bounded_lm_options(n, le%obj%maxits, le%obj%factr, POLAR_CONT_PGTOL), f, g(1:n), c(1:n, 1:n))
        le%active = ok
    end subroutine lock_begin

    ! the engine's next request of a running solve and the point it asks for
    subroutine lock_advance( le )
        type(lock_entry), intent(inout) :: le
        integer :: n
        n = le%obj%ndim
        call lm_advance(le%st, le%problem, le%req)
        if( le%req == LM_REQUEST_NONE )then
            le%active = .false.
            return
        endif
        if( le%req == LM_REQUEST_TRIAL )then
            le%pt(1:n) = le%problem%trial
        else
            le%pt(1:n) = le%problem%x
        endif
    end subroutine lock_advance

    ! a solve answered with the terms of the point it asked for
    subroutine lock_answer( le )
        type(lock_entry), intent(inout) :: le
        real(real64) :: f, g(5), c(5, 5)
        integer      :: n
        n = le%obj%ndim
        f = le%fr
        g = le%gr
        c = le%cr
        call le%obj%add_prior(le%pt(1:n), f, g(1:n), c(1:n, 1:n))
        call lm_answer(le%st, le%problem, f, g(1:n), c(1:n, 1:n))
    end subroutine lock_answer

    ! a finished solve's transaction into the batch's outputs
    subroutine lock_finish( le, batch, e )
        type(lock_entry),             intent(inout) :: le
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: e
        type(joint_outcome) :: res
        real(real32)        :: lowest_cost
        integer             :: irot, n
        n = le%obj%ndim
        call le%obj%solve_finish(le%problem, le%st, lowest_cost)
        if( le%obj%search_mode == POLAR_CONT_SOLVES%shift )then
            irot = batch%irot(e)
            batch%cxy(:, e)   = shift_end(le%obj, lowest_cost, -exp(-le%f0), irot, batch%sh_rot)
            batch%irot_out(e) = irot
        else
            res%sh_rot = batch%sh_rot
            call joint_end(le%obj, lowest_cost, batch%xy(:, e), res)
            batch%cxy(:, e)        = res%cxy
            batch%irot_out(e)      = res%irot
            batch%rotind_frac(e)   = res%rotind_frac
            batch%valid(e)         = res%valid
            batch%improved(e)      = res%improved
            batch%initial_cost(e)  = res%initial_cost
            if( res%improved ) batch%xsol(1:n, e) = le%obj%x_8(1:n)
        endif
        batch%nevals(e)    = le%obj%nevals
        batch%niter(e)     = le%obj%niter
        batch%naccepted(e) = le%obj%naccepted
    end subroutine lock_finish

    ! the last solve's evaluations (the start's included), engine iterations and accepted steps; the last alternating
    ! minimize's alternations (solves)
    subroutine get_solve_counts( self, nevals, niter, naccepted, nalternations )
        class(pftc_shsrch_grad), intent(in)  :: self
        integer,                 intent(out) :: nevals, niter, naccepted
        integer, optional,       intent(out) :: nalternations
        nevals    = self%nevals
        niter     = self%niter
        naccepted = self%naccepted
        if( present(nalternations) ) nalternations = self%nalternations
    end subroutine get_solve_counts

    ! the all-rotation scans since the object was made or reset (all, those the solver's callback asked for) and their
    ! seconds (the scans, the callback's, the solver with them)
    subroutine get_scan_profile( self, scans, secs )
        class(pftc_shsrch_grad), intent(in)  :: self
        integer(int64),          intent(out) :: scans(2)
        real(real64),            intent(out) :: secs(3)
        scans = self%profile_scans
        secs  = self%profile_secs
    end subroutine get_scan_profile

    ! the scans' counts and seconds back to zero
    subroutine reset_profile( self )
        class(pftc_shsrch_grad), intent(inout) :: self
        self%profile_scans = 0_int64
        self%profile_secs  = 0._real64
        self%in_solver     = .false.
    end subroutine reset_profile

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
        if( allocated(self%vals_cache) ) deallocate(self%vals_cache)
        self%pftc        => null()
        self%cont        => null()
        self%search_mode = 0
        self%opt_angle   = .false.
        self%vals_cache_on    = .false.
        self%vals_cache_valid = .false.
        self%nalternations    = 0
        call self%reset_profile()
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
        if( self%search_mode == POLAR_CONT_SOLVES%shift )then
            if( self%shift_curv_irot /= self%cur_inpl_idx )then
                call self%pftc%gen_shift_curv_for_rot_8_aln(self%reference, self%particle, vec(1:2), &
                    &self%cur_inpl_idx, f, grad, self%shift_curv)
                self%shift_curv_irot = self%cur_inpl_idx
            else
                call self%pftc%gen_shift_curv_for_rot_8_aln(self%reference, self%particle, vec(1:2), &
                    &self%cur_inpl_idx, f, grad)
            endif
        else if( self%search_mode == POLAR_CONT_SOLVES%view )then
            call self%cont%eval(self%particle, vec(1:5), f, grad(1:5), curv(1:5, 1:5))
        else
            call self%pftc%gen_raw_euclid_grad_at_angle(self%reference, self%particle, vec(1:2), vec(3), f, grad(1:3))
            call self%pftc%gen_joint_curv_at_angle(self%reference, self%particle, vec(1:2), vec(3), curv(1:3, 1:3))
        endif
        call self%add_prior(vec, f, grad, curv)
    end subroutine costs

    ! the shift prior added to a base evaluation (the loss f, its gradient and matrix at vec): the shift solve's matrix
    ! is the stored one; the joint and view solves keep the cost of their first evaluation
    subroutine add_prior( self, vec, f, grad, curv )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real64),            intent(in)    :: vec(:)
        real(real64),            intent(inout) :: f, grad(:), curv(:,:)
        real(real64) :: dprior(2), c0(2), dc0(2), dang, d(2), jprior(2, 5)
        integer      :: axis, n
        n = size(vec)
        if( self%search_mode == POLAR_CONT_SOLVES%shift )then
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
    end subroutine add_prior

    ! opt_lm's solve from x within the limits: the start projected into the box (single-precision start and limits,
    ! as SIMPLE's opt_spec), the engine on the bounded problem with opt_lm's stops, every requested point's terms from
    ! costs; x and x_8 the solution, lowest_cost the objective there in single precision
    subroutine solve_lm( self, lowest_cost )
        class(pftc_shsrch_grad), target, intent(inout) :: self
        real(real32),                    intent(out)   :: lowest_cost
        type(alternating_problem) :: problem
        type(lm_state)            :: st
        real(real64)              :: f, g(self%ndim), c(self%ndim, self%ndim)
        integer                   :: n, req
        logical                   :: ok
        n = self%ndim
        if( self%opt_angle .and. self%search_mode == POLAR_CONT_SOLVES%shift ) problem%srch => self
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
        call self%solve_finish(problem%bounded_problem, st, lowest_cost)
    end subroutine solve_lm

    ! the solution of a finished solve and its counts kept in the object; lowest_cost the objective there in single
    ! precision
    subroutine solve_finish( self, problem, st, lowest_cost )
        class(pftc_shsrch_grad), intent(inout) :: self
        type(bounded_problem),   intent(in)    :: problem
        type(lm_state),          intent(in)    :: st
        real(real32),            intent(out)   :: lowest_cost
        integer :: n
        n = self%ndim
        self%x_8(1:n)  = problem%x
        self%x(1:n)    = real(problem%x, real32)
        lowest_cost    = real(st%outcome%f, real32)
        self%nevals    = st%outcome%nevals + 1
        self%niter     = st%outcome%niter
        self%naccepted = st%outcome%naccepted
    end subroutine solve_finish

    ! SIMPLE's objective over all rotations at shift xy (the score, times the prior's factor at each rotation when there
    ! is a prior): within minimize the last vector is reused at a bitwise equal shift; every scan counted and timed,
    ! apart those the solver's callback asks for
    subroutine objfun_vals( self, xy, vals )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32),            intent(in)    :: xy(2)
        real(real32),            intent(out)   :: vals(:)
        real(real64) :: t0
        integer      :: irot
        if( self%vals_cache_valid )then
            if( all(transfer(xy, 0, 2) == transfer(self%vals_cache_xy, 0, 2)) )then
                vals = self%vals_cache
                return
            endif
        endif
        t0 = clock_s()
        call self%pftc%gen_objfun_vals(self%reference, self%particle, xy, vals)
        if( self%prior_w > 0._real64 )then
            ! the same xy is a different stored shift at every rotation
            do irot = 1, self%nrots
                vals(irot) = vals(irot) * real(exp(-self%prior_w * sum((real(xy, real64) - &
                    &self%prior_centre_rot(irot))**2)), real32)
            end do
        endif
        if( self%vals_cache_on )then
            self%vals_cache       = vals
            self%vals_cache_xy    = xy
            self%vals_cache_valid = .true.
        endif
        t0 = clock_s() - t0
        self%profile_scans(1) = self%profile_scans(1) + 1_int64
        self%profile_secs(1)  = self%profile_secs(1) + t0
        if( self%in_solver )then
            self%profile_scans(2) = self%profile_scans(2) + 1_int64
            self%profile_secs(2)  = self%profile_secs(2) + t0
        endif
    end subroutine objfun_vals

    ! the solve from x, timed with the scans its callback asks for
    subroutine run_optimizer( self, lowest_cost )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32),            intent(out)   :: lowest_cost
        real(real64) :: t0
        t0 = clock_s()
        self%in_solver = .true.
        call self%solve_lm(lowest_cost)
        self%in_solver = .false.
        self%profile_secs(3) = self%profile_secs(3) + (clock_s() - t0)
    end subroutine run_optimizer

    ! SIMPLE's discrete-angle callback: every rotation scanned at the current shift, the best one current
    subroutine update_discrete_angle( self )
        class(pftc_shsrch_grad), intent(inout) :: self
        real(real32) :: corrs(self%nrots)
        call self%objfun_vals(self%x(1:2), corrs)
        self%cur_inpl_idx    = maxloc(corrs, dim=1)
        self%cur_inpl_rotind = real(self%cur_inpl_idx, real32)
    end subroutine update_discrete_angle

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

    ! SIMPLE's test of a shift pinned by the disk of radius: within rel_tol of the diameter from its rim, or beyond
    ! it, as a box bound pins a coordinate; no radius, or one not positive, pins nothing
    pure logical function shift_pinned_at_disk( xy, radius, rel_tol ) result(pinned)
        real(real32),           intent(in) :: xy(2)
        real(real32), optional, intent(in) :: radius
        real(real64),           intent(in) :: rel_tol
        pinned = .false.
        if( .not. present(radius) ) return
        if( radius <= 0._real32 ) return
        pinned = sqrt(sum(real(xy, real64)**2)) > real(radius, real64) * (1._real64 - 2._real64 * rel_tol)
    end function shift_pinned_at_disk

    ! SIMPLE's test of a shift inside the disk of radius (the rounding of a single-precision rotation allowed at the
    ! rim); no radius, or one not positive, keeps the box alone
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

    ! SIMPLE's shift of the reference at in-plane angle rot (degrees) as a stored shift (the particle's axes),
    ! u = R(rot)^T s
    pure function shift_ref2ptcl( s, rot ) result(u)
        real(real32), intent(in) :: s(2), rot
        real(real32) :: u(2), rotmat(2, 2)
        call rotmat2d(rot, rotmat)
        u(1) = s(1) * rotmat(1, 1) + s(2) * rotmat(2, 1)
        u(2) = s(1) * rotmat(1, 2) + s(2) * rotmat(2, 2)
    end function shift_ref2ptcl

    ! seconds of a monotonic clock
    real(real64) function clock_s()
        integer(int64) :: count, rate
        call system_clock(count, rate)
        clock_s = real(count, real64) / real(rate, real64)
    end function clock_s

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
