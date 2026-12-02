!@descr: the toy Cartesian pose optimizer (test only): SIMPLE's bounded five-parameter transaction, run over a batch
! The type and its procedures carry SIMPLE's names. A transaction evaluates the seed, runs the joint solve within
! trs and the rotation bound of the seed and commits only a finite, strictly lower objective; any other outcome
! returns the seed bit for bit with its status. The batch runs every particle's resumable solve in lockstep: a
! round advances every active solve on the host team, evaluates all proposed trials in one call of the calculator
! and feeds each its answer. On a calculator of the host backend one thread carries each particle's solve to its
! end, as SIMPLE's does. Host code throughout: every MLX object is the calculator's.
module mlxf_toy_cartft_pose_opt
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
use mlxf_test_defs,       only: CARTFT_DEFAULT_MAXITS, CARTFT_DEFAULT_ROTATION_SCALE, CARTFT_DEFAULT_SHIFT_STEP_NATIVE, &
                                CARTFT_NOT_ATTEMPTED, CARTFT_INVALID_PREPARATION, CARTFT_ACCEPTED, &
                                CARTFT_NO_IMPROVEMENT, CARTFT_INVALID_NUMERICS, LM_REQUEST_NONE, LM_REQUEST_CURRENT, &
                                CARTFT_LM_RELATIVE_TOL, lm_options, cartft_pose_batch, cartft_pose_terms
use mlxf_toy_lm_solver,   only: lm_problem, lm_state, lm_begin, lm_advance, lm_answer, spd_solve_rel
use mlxf_toy_cartft_calc, only: cartft_calc
implicit none

public :: cartft_pose_opt, cartft_pose_problem, right_increment_rotation
private

real(real64), parameter :: PI              = acos(-1._real64)
! an accepted step this small (radians or pixels) ends a solve
real(real64), parameter :: NEGLIGIBLE_STEP = 1.e-8_real64

! SIMPLE's members under SIMPLE's names, for the members the toy has: the boxes, the policy (shifts refined when
! trs > 0, iterations, the rotation's scale, the cumulative rotation bound, the shift step bound, the cumulative
! shift bound) and the record of the last solve (status, objectives, passes, the shell residual at the returned
! pose). The toy's own: msg, the reason of the last refusal
type :: cartft_pose_opt
    private
    integer                       :: box                = 0
    integer                       :: box_crop           = 0
    logical                       :: refine_shifts      = .true.
    integer                       :: maxits             = CARTFT_DEFAULT_MAXITS
    real(real64)                  :: rotation_scale     = 0._real64
    real(real64)                  :: max_total_rotation = 0._real64
    real(real64)                  :: shift_step_bound   = 0._real64
    real(real64)                  :: max_total_shift    = 0._real64
    integer                       :: status             = CARTFT_NOT_ATTEMPTED
    real(real64)                  :: objective_before   = -1._real64
    real(real64)                  :: objective_after    = -1._real64
    integer                       :: npasses            = 0
    real(real64),     allocatable :: shell_residual(:)
    logical                       :: exists             = .false.
    character(len=:), allocatable :: msg
  contains
    procedure :: new
    procedure :: kill
    procedure :: refine_pose
    procedure :: refine_pose_batch
    procedure :: get_status
    procedure :: get_objectives
    procedure :: get_shell_residual
    procedure :: message
end type cartft_pose_opt

! SIMPLE's joint problem, without its evaluation (the caller's): the current and the trial pose, the anchor of the
! cumulative guard (the seed), the step caps and the cumulative bounds. Public, so that a test's reference solve
! (the same rules fed other terms) uses this one
type, extends(lm_problem) :: cartft_pose_problem
    real(real64) :: rotmat(3, 3)        = 0._real64
    real(real64) :: shift(2)            = 0._real64
    real(real64) :: trial_rotmat(3, 3)  = 0._real64
    real(real64) :: trial_shift(2)      = 0._real64
    real(real64) :: anchor_rotmat(3, 3) = 0._real64
    real(real64) :: anchor_shift(2)     = 0._real64
    real(real64) :: rotation_scale      = 0._real64
    real(real64) :: shift_step_bound    = 0._real64
    real(real64) :: max_total_rotation  = 0._real64
    real(real64) :: max_total_shift     = 0._real64
  contains
    procedure :: limit_step      => pose_problem_limit_step
    procedure :: propose         => pose_problem_propose
    procedure :: accept          => pose_problem_accept
    procedure :: observable      => pose_problem_observable
    procedure :: negligible_step => pose_problem_negligible_step
end type cartft_pose_problem

contains

    ! LIFECYCLE

    ! geometry (box of the shifts, box_crop of the calculator) and bounds (trs the total shift in native pixels, 0
    ! freezes the shifts; rotation_bound the total rotation in degrees); a refusal (message) leaves no optimizer
    subroutine new( self, box, box_crop, trs, rotation_bound, maxits, rotation_scale, shift_step_bound )
        class(cartft_pose_opt),           intent(inout) :: self
        integer,                          intent(in)    :: box, box_crop
        real(real32),                     intent(in)    :: trs, rotation_bound
        integer,                optional, intent(in)    :: maxits
        real(real64),           optional, intent(in)    :: rotation_scale, shift_step_bound
        real(real64) :: crop_scale
        call self%kill()
        if( box < 2 .or. box_crop < 2 .or. mod(box, 2) /= 0 .or. mod(box_crop, 2) /= 0 .or. .not. ieee_is_finite(trs) &
            &.or. trs < 0._real32 .or. .not. (rotation_bound > 0._real32 .and. ieee_is_finite(rotation_bound)) )then
            self%msg = 'cartft_pose_opt%new: refused: even boxes, a finite trs >= 0 and a positive rotation bound'
            return
        endif
        self%box                = box
        self%box_crop           = box_crop
        crop_scale              = real(box_crop, real64) / real(box, real64)
        self%max_total_rotation = real(rotation_bound, real64) * PI / 180._real64
        self%max_total_shift    = real(trs, real64) * crop_scale
        self%refine_shifts      = trs > 0._real32
        self%maxits             = CARTFT_DEFAULT_MAXITS
        self%rotation_scale     = CARTFT_DEFAULT_ROTATION_SCALE
        self%shift_step_bound   = CARTFT_DEFAULT_SHIFT_STEP_NATIVE * crop_scale
        if( present(maxits) ) self%maxits = maxits
        if( present(rotation_scale) ) self%rotation_scale = rotation_scale
        if( present(shift_step_bound) ) self%shift_step_bound = shift_step_bound
        if( self%maxits < 1 .or. .not. (self%rotation_scale > 0._real64) .or. .not. (self%shift_step_bound > 0._real64) )then
            self%msg = 'cartft_pose_opt%new: refused: at least one iteration and positive step bounds'
            return
        endif
        self%exists = .true.
    end subroutine new

    ! the policy and the record reset
    subroutine kill( self )
        class(cartft_pose_opt), intent(inout) :: self
        self%box                = 0
        self%box_crop           = 0
        self%refine_shifts      = .true.
        self%maxits             = CARTFT_DEFAULT_MAXITS
        self%rotation_scale     = 0._real64
        self%max_total_rotation = 0._real64
        self%shift_step_bound   = 0._real64
        self%max_total_shift    = 0._real64
        self%status             = CARTFT_NOT_ATTEMPTED
        self%objective_before   = -1._real64
        self%objective_after    = -1._real64
        self%npasses            = 0
        if( allocated(self%shell_residual) ) deallocate(self%shell_residual)
        self%exists             = .false.
        self%msg                = ''
    end subroutine kill

    ! SOLVES

    ! the transaction of one particle in the calculator's coordinates: rotmat and shift are the seed on entry and the
    ! committed pose on return (the seed unless accepted); with trs = 0 only the rotation is refined. A batch of one
    subroutine refine_pose( self, calc, state, iseven, iptcl, rotmat, shift )
        class(cartft_pose_opt), intent(inout) :: self
        class(cartft_calc),     intent(inout) :: calc
        integer,                intent(in)    :: state, iptcl
        logical,                intent(in)    :: iseven
        real(real64),           intent(inout) :: rotmat(3, 3), shift(2)
        type(cartft_pose_batch) :: batch
        allocate(batch%iptcl(1), batch%state(1), batch%iseven(1), batch%rotmat(3, 3, 1), batch%shift(2, 1))
        batch%iptcl(1)          = iptcl
        batch%state(1)          = state
        batch%iseven(1)         = iseven
        batch%rotmat(:, :, 1)   = rotmat
        batch%shift(:, 1)       = shift
        call self%refine_pose_batch(calc, batch)
        rotmat                = batch%rotmat(:, :, 1)
        shift                 = batch%shift(:, 1)
        self%status           = batch%status(1)
        self%objective_before = batch%objective0(1)
        self%objective_after  = batch%objective(1)
        self%npasses          = batch%passes(1)
        if( allocated(self%shell_residual) ) deallocate(self%shell_residual)
        if( allocated(batch%shell_residual) ) self%shell_residual = batch%shell_residual(:, 1)
    end subroutine refine_pose

    ! the transactions of a batch in lockstep: the seeds in one evaluation; then rounds of one advance of every active
    ! solve on the host team, one evaluation of every proposed trial, and one answer each, until every solve ends;
    ! then the commit rule per particle, and the shell residual at the returned poses in one more evaluation.
    ! Invalid slots get CARTFT_INVALID_PREPARATION without an evaluation; a calculator's refusal is the message.
    ! A calculator without device state evaluates on the host: after the seeds, one particle per iteration of the
    ! team's loop, each solve carried to its end by its thread
    subroutine refine_pose_batch( self, calc, batch )
        class(cartft_pose_opt),  intent(inout) :: self
        class(cartft_calc),      intent(inout) :: calc
        type(cartft_pose_batch), intent(inout) :: batch
        type(cartft_pose_problem), allocatable :: prob(:)
        type(lm_state),            allocatable :: st(:)
        type(cartft_pose_terms)                :: terms
        type(lm_options)                       :: options
        integer,                   allocatable :: act(:), req(:), asked(:)
        logical,                   allocatable :: begun(:)
        integer                                :: n, i, k, na, nask
        n = size(batch%iptcl)
        if( allocated(batch%status) ) deallocate(batch%status, batch%objective0, batch%objective, batch%passes)
        allocate(batch%status(n), batch%passes(n), source=0)
        allocate(batch%objective0(n), batch%objective(n), source=-1._real64)
        batch%status = CARTFT_NOT_ATTEMPTED
        self%msg     = ''
        if( .not. self%exists )then
            self%msg = 'cartft_pose_opt: refused: no optimizer (new)'
            return
        endif
        allocate(prob(n), st(n), req(n), begun(n))
        req   = LM_REQUEST_NONE
        begun = .false.
        do i = 1, n
            if( .not. calc%ptcl_is_valid(batch%iptcl(i)) ) batch%status(i) = CARTFT_INVALID_PREPARATION
        end do
        ! the seeds, the single baseline of each transaction, whose terms seed the solves
        act = pack([(i, i = 1, n)], batch%status /= CARTFT_INVALID_PREPARATION)
        if( size(act) == 0 ) return
        if( .not. evaluate(calc, batch, act, terms, self%msg) ) return
        options%maxits = self%maxits
        options%scale  = [self%rotation_scale, self%rotation_scale, self%rotation_scale, 1._real64, 1._real64]
        options%active = [.true., .true., .true., self%refine_shifts, self%refine_shifts]
        options%predicted_tol = CARTFT_LM_RELATIVE_TOL
        options%accepted_tol  = CARTFT_LM_RELATIVE_TOL
        do k = 1, size(act)
            i = act(k)
            batch%passes(i)     = 1
            batch%objective0(i) = terms%objective(k)
            batch%objective(i)  = terms%objective(k)
            if( .not. ieee_is_finite(terms%objective(k)) )then
                batch%status(i) = CARTFT_INVALID_NUMERICS
                cycle
            endif
            call init_problem(self, batch%rotmat(:, :, i), batch%shift(:, i), prob(i))
            begun(i) = lm_begin(st(i), options, terms%objective(k), terms%gradient(:, k), terms%hessian(:, :, k))
        end do
        act = pack([(i, i = 1, n)], begun)
        if( .not. allocated(calc%ws) )then
            na = size(act)
            !$omp parallel do default(shared) private(k) schedule(static) proc_bind(close)
            do k = 1, na
                call solve_to_end(calc, batch, act(k), st(act(k)), prob(act(k)))
            end do
            !$omp end parallel do
            deallocate(act)
            allocate(act(0))
        endif
        do while( size(act) > 0 )
            na = size(act)
            !$omp parallel do default(shared) private(k) schedule(static) proc_bind(close)
            do k = 1, na
                call lm_advance(st(act(k)), prob(act(k)), req(act(k)))
            end do
            !$omp end parallel do
            ! the converged leave the evaluation: only the proposed trials (or re-asked current poses) are evaluated
            nask  = count(req(act) /= LM_REQUEST_NONE)
            asked = pack(act, req(act) /= LM_REQUEST_NONE)
            if( nask == 0 ) exit
            call request_poses(prob, req, asked, batch)
            if( .not. evaluate(calc, batch, asked, terms, self%msg) )then
                ! a failed evaluation ends every transaction with its seed
                call restore_seeds(prob, asked, batch)
                return
            endif
            call restore_seeds(prob, asked, batch)
            do k = 1, nask
                i = asked(k)
                batch%passes(i) = batch%passes(i) + 1
                call lm_answer(st(i), prob(i), terms%objective(k), terms%gradient(:, k), terms%hessian(:, :, k))
            end do
            act = asked
        end do
        do i = 1, n
            if( begun(i) ) call commit(st(i), prob(i), batch, i)
        end do
        call shell_residuals(calc, batch, self%msg)
    end subroutine refine_pose_batch

    ! the begun solve of entry i carried to its end by the calling thread: an advance, the calculator's terms of
    ! this particle at the asked pose, the answer, until the solve asks nothing. Writes only the entry's own
    subroutine solve_to_end( calc, batch, i, st, prob )
        class(cartft_calc),        intent(inout) :: calc
        type(cartft_pose_batch),   intent(inout) :: batch
        integer,                   intent(in)    :: i
        type(lm_state),            intent(inout) :: st
        type(cartft_pose_problem), intent(inout) :: prob
        real(real64) :: f, g(5), h(5, 5)
        integer      :: req
        do
            call lm_advance(st, prob, req)
            if( req == LM_REQUEST_NONE ) exit
            if( req == LM_REQUEST_CURRENT )then
                call calc%pose_normal_terms(batch%state(i), batch%iseven(i), batch%iptcl(i), prob%rotmat, prob%shift, &
                    &f, g, h)
            else
                call calc%pose_normal_terms(batch%state(i), batch%iseven(i), batch%iptcl(i), prob%trial_rotmat, &
                    &prob%trial_shift, f, g, h)
            endif
            batch%passes(i) = batch%passes(i) + 1
            call lm_answer(st, prob, f, g, h)
        end do
    end subroutine solve_to_end

    ! the problem of one transaction: current and trial pose at the seed, which anchors the cumulative guard
    subroutine init_problem( self, rotmat, shift, prob )
        class(cartft_pose_opt),    intent(in)  :: self
        real(real64),              intent(in)  :: rotmat(3, 3), shift(2)
        type(cartft_pose_problem), intent(out) :: prob
        prob%rotmat             = rotmat
        prob%shift              = shift
        prob%trial_rotmat       = rotmat
        prob%trial_shift        = shift
        prob%anchor_rotmat      = rotmat
        prob%anchor_shift       = shift
        prob%rotation_scale     = self%rotation_scale
        prob%shift_step_bound   = self%shift_step_bound
        prob%max_total_rotation = self%max_total_rotation
        prob%max_total_shift    = self%max_total_shift
    end subroutine init_problem

    ! the poses of the asked entries written into the batch for the evaluation: a trial's, or the current pose's
    subroutine request_poses( prob, req, asked, batch )
        type(cartft_pose_problem), intent(in)    :: prob(:)
        integer,                   intent(in)    :: req(:), asked(:)
        type(cartft_pose_batch),   intent(inout) :: batch
        integer :: k, i
        do k = 1, size(asked)
            i = asked(k)
            if( req(i) == LM_REQUEST_CURRENT )then
                batch%rotmat(:, :, i) = prob(i)%rotmat
                batch%shift(:, i)     = prob(i)%shift
            else
                batch%rotmat(:, :, i) = prob(i)%trial_rotmat
                batch%shift(:, i)     = prob(i)%trial_shift
            endif
        end do
    end subroutine request_poses

    ! the seeds written back into the batch's poses of the asked entries (a transaction returns its seed unless it
    ! commits)
    subroutine restore_seeds( prob, asked, batch )
        type(cartft_pose_problem), intent(in)    :: prob(:)
        integer,                   intent(in)    :: asked(:)
        type(cartft_pose_batch),   intent(inout) :: batch
        integer :: k
        do k = 1, size(asked)
            batch%rotmat(:, :, asked(k)) = prob(asked(k))%anchor_rotmat
            batch%shift(:, asked(k))     = prob(asked(k))%anchor_shift
        end do
    end subroutine restore_seeds

    ! the terms of the entries idx of the batch at their poses in one evaluation; false with the calculator's
    ! message on a refusal
    logical function evaluate( calc, batch, idx, terms, msg ) result(ok)
        class(cartft_calc),            intent(inout) :: calc
        type(cartft_pose_batch),       intent(in)    :: batch
        integer,                       intent(in)    :: idx(:)
        type(cartft_pose_terms),       intent(out)   :: terms
        character(len=:), allocatable, intent(inout) :: msg
        type(cartft_pose_batch) :: sub
        sub%iptcl  = batch%iptcl(idx)
        sub%state  = batch%state(idx)
        sub%iseven = batch%iseven(idx)
        sub%rotmat = batch%rotmat(:, :, idx)
        sub%shift  = batch%shift(:, idx)
        call calc%pose_normal_terms_batch(sub, terms)
        msg = calc%message()
        ok  = len(msg) == 0
    end function evaluate

    ! SIMPLE's commit rule: a solve that ended other than accepted or without improvement returns the seed with its
    ! status; otherwise the endpoint is committed only if its objective is finite and strictly below the seed's
    subroutine commit( st, prob, batch, i )
        type(lm_state),            intent(in)    :: st
        type(cartft_pose_problem), intent(in)    :: prob
        type(cartft_pose_batch),   intent(inout) :: batch
        integer,                   intent(in)    :: i
        batch%objective(i) = batch%objective0(i)
        if( st%outcome%status /= CARTFT_ACCEPTED .and. st%outcome%status /= CARTFT_NO_IMPROVEMENT )then
            batch%status(i) = st%outcome%status
        else if( .not. ieee_is_finite(st%outcome%f) )then
            batch%status(i) = CARTFT_INVALID_NUMERICS
        else if( .not. (st%outcome%f < batch%objective0(i)) )then
            batch%status(i) = CARTFT_NO_IMPROVEMENT
        else
            batch%status(i)       = CARTFT_ACCEPTED
            batch%objective(i)    = st%outcome%f
            batch%rotmat(:, :, i) = prob%rotmat
            batch%shift(:, i)     = prob%shift
        endif
    end subroutine commit

    ! the residual's power by shell at every evaluated entry's returned pose, once, after the solves (the solve never
    ! reads it); zero for the others and for the correlation
    subroutine shell_residuals( calc, batch, msg )
        class(cartft_calc),            intent(inout) :: calc
        type(cartft_pose_batch),       intent(inout) :: batch
        character(len=:), allocatable, intent(inout) :: msg
        type(cartft_pose_batch) :: sub
        type(cartft_pose_terms) :: terms
        integer, allocatable    :: idx(:)
        integer                 :: k
        idx = pack([(k, k = 1, size(batch%iptcl))], batch%passes > 0)
        if( size(idx) == 0 ) return
        sub%iptcl  = batch%iptcl(idx)
        sub%state  = batch%state(idx)
        sub%iseven = batch%iseven(idx)
        sub%rotmat = batch%rotmat(:, :, idx)
        sub%shift  = batch%shift(:, idx)
        call calc%pose_normal_terms_batch(sub, terms, shells=.true.)
        msg = calc%message()
        if( .not. allocated(terms%shell_residual) ) return
        allocate(batch%shell_residual(size(terms%shell_residual, 1), size(batch%iptcl)), source=0._real64)
        do k = 1, size(idx)
            batch%shell_residual(:, idx(k)) = terms%shell_residual(:, k)
        end do
    end subroutine shell_residuals

    ! RECORD OF THE LAST SOLVE

    pure integer function get_status( self )
        class(cartft_pose_opt), intent(in) :: self
        get_status = self%status
    end function get_status

    pure subroutine get_objectives( self, objective_before, objective_after )
        class(cartft_pose_opt), intent(in)  :: self
        real(real64),           intent(out) :: objective_before, objective_after
        objective_before = self%objective_before
        objective_after  = self%objective_after
    end subroutine get_objectives

    ! the whitened |r|**2 per shell at the returned pose of the last refine_pose (none for the correlation)
    subroutine get_shell_residual( self, shell_residual )
        class(cartft_pose_opt),    intent(in)  :: self
        real(real64), allocatable, intent(out) :: shell_residual(:)
        if( allocated(self%shell_residual) ) shell_residual = self%shell_residual
    end subroutine get_shell_residual

    ! the reason the last call was refused, or an empty string
    pure function message( self ) result(msg)
        class(cartft_pose_opt), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

    ! THE JOINT PROBLEM

    ! the rotation's step capped at rotation_scale and the shift's at shift_step_bound, each apart
    subroutine pose_problem_limit_step( self, step, bounded )
        class(cartft_pose_problem), intent(inout) :: self
        real(real64),               intent(inout) :: step(:)
        logical,                    intent(out)   :: bounded
        real(real64) :: rotation_norm, shift_norm
        bounded       = .false.
        rotation_norm = sqrt(dot_product(step(1:3), step(1:3)))
        if( rotation_norm > self%rotation_scale )then
            step(1:3) = step(1:3) * (self%rotation_scale / rotation_norm)
            bounded   = .true.
        endif
        shift_norm = sqrt(dot_product(step(4:5), step(4:5)))
        if( shift_norm > self%shift_step_bound )then
            step(4:5) = step(4:5) * (self%shift_step_bound / shift_norm)
            bounded   = .true.
        endif
    end subroutine pose_problem_limit_step

    ! the trial pose (the rotation incremented on the right), feasible within the cumulative bounds of the seed
    logical function pose_problem_propose( self, step ) result(feasible)
        class(cartft_pose_problem), intent(inout) :: self
        real(real64),               intent(in)    :: step(:)
        real(real64) :: sine_half, cumulative_rotation, cumulative_shift
        self%trial_rotmat   = right_increment_rotation(self%rotmat, step(1:3))
        self%trial_shift    = self%shift + step(4:5)
        sine_half           = sqrt(sum((self%trial_rotmat - self%anchor_rotmat)**2)) / (2._real64 * sqrt(2._real64))
        cumulative_rotation = 2._real64 * asin(max(0._real64, min(1._real64, sine_half)))
        cumulative_shift    = sqrt(sum((self%trial_shift - self%anchor_shift)**2))
        feasible = .not. (cumulative_rotation > self%max_total_rotation + 10._real64 * epsilon(1._real64) .or. &
                   &cumulative_shift > self%max_total_shift + 10._real64 * epsilon(1._real64))
    end function pose_problem_propose

    ! the trial pose made current; the objective there is the trial's
    logical function pose_problem_accept( self, ratio ) result(changed)
        class(cartft_pose_problem), intent(inout) :: self
        real(real64),               intent(in)    :: ratio
        self%rotmat = self%trial_rotmat
        self%shift  = self%trial_shift
        changed     = .false.
    end function pose_problem_accept

    ! the data system is observable when its scaled, masked matrix factors with SIMPLE's relative pivot floor
    logical function pose_problem_observable( self, scaled_g, scaled_curv ) result(observable)
        class(cartft_pose_problem), intent(inout) :: self
        real(real64),               intent(in)    :: scaled_g(:), scaled_curv(:,:)
        real(real64) :: ignored(size(scaled_g))
        call spd_solve_rel(scaled_curv, -scaled_g, ignored, observable)
    end function pose_problem_observable

    logical function pose_problem_negligible_step( self, step ) result(negligible)
        class(cartft_pose_problem), intent(inout) :: self
        real(real64),               intent(in)    :: step(:)
        negligible = max(sqrt(dot_product(step(1:3), step(1:3))), sqrt(dot_product(step(4:5), step(4:5)))) < &
                     &NEGLIGIBLE_STEP
    end function pose_problem_negligible_step

    ! R exp([omega]x): the rotation incremented on the right by the rotation vector omega, the exponential by its
    ! sinc and cosc factors (their series below theta**2 = 1e-8)
    pure function right_increment_rotation( rotmat, omega ) result(updated_rotmat)
        real(real64), intent(in) :: rotmat(3, 3), omega(3)
        real(real64) :: updated_rotmat(3, 3), skew(3, 3), e(3, 3), theta2, sinc, cosc
        integer      :: i
        skew = reshape([0._real64, omega(3), -omega(2), -omega(3), 0._real64, omega(1), omega(2), -omega(1), 0._real64], &
                       &[3, 3])
        theta2 = dot_product(omega, omega)
        if( theta2 < 1.e-8_real64 )then
            sinc = 1._real64 - theta2 / 6._real64 + theta2 * theta2 / 120._real64
            cosc = 0.5_real64 - theta2 / 24._real64 + theta2 * theta2 / 720._real64
        else
            sinc = sin(sqrt(theta2)) / sqrt(theta2)
            cosc = (1._real64 - cos(sqrt(theta2))) / theta2
        endif
        e = sinc * skew + cosc * matmul(skew, skew)
        do i = 1, 3
            e(i, i) = e(i, i) + 1._real64
        end do
        updated_rotmat = matmul(rotmat, e)
    end function right_increment_rotation

end module mlxf_toy_cartft_pose_opt
