!@descr: the toy Levenberg-Marquardt engine (test only): SIMPLE's damped Gauss-Newton solve in a resumable form
! The rules are SIMPLE's lm_solve one by one: the scaled and masked system, the observability test before the
! stationary test, the damping and its floor, an unreliable damped solve as a rejection, the client's step limits,
! the predicted reduction's tests, the acceptance and relaxation ratios, the rejection multiplier, eight consecutive
! rejections, maxits. The form differs: the problem has no eval. lm_begin takes the seed's terms, lm_advance runs
! the host part until a trial point is proposed or the solve ends, lm_answer takes the terms the advance asked for.
module mlxf_toy_lm_solver
use, intrinsic :: iso_fortran_env, only: real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
use mlxf_test_defs,                only: LM_ACCEPTED, LM_NO_IMPROVEMENT, LM_NO_RELIABLE_UPDATE, LM_BOUND_REJECTED, &
                                         LM_INVALID_NUMERICS, LM_ITERATION_LIMIT, LM_REQUEST_NONE, LM_REQUEST_TRIAL, &
                                         LM_REQUEST_CURRENT, lm_options, lm_outcome
implicit none

public :: lm_problem, lm_state, lm_begin, lm_advance, lm_answer, lm_scale_system, spd_solve_rel
private

! SIMPLE's step control
real(real64), parameter :: LM_NUMERIC_FLOOR              = epsilon(1._real64)**2
real(real64), parameter :: LM_INITIAL_DAMPING            = 1.e-3_real64
real(real64), parameter :: LM_INITIAL_REJECTION_MULT     = 4._real64
real(real64), parameter :: LM_MAX_DAMPING                = 1._real64 / epsilon(1._real64)
real(real64), parameter :: LM_MIN_ACCEPTANCE_RATIO       = 0.25_real64
real(real64), parameter :: LM_DAMPING_DECREASE_RATIO     = 0.75_real64
integer,      parameter :: LM_MAX_CONSECUTIVE_REJECTIONS = 8
! the phases of a solve between calls: running (the next advance proposes), waiting for a trial's terms, waiting
! for the current point's terms after an accept that changed it, ended
integer,      parameter :: PHASE_RUNNING                 = 0
integer,      parameter :: PHASE_TRIAL                   = 1
integer,      parameter :: PHASE_CURRENT                 = 2
integer,      parameter :: PHASE_ENDED                   = 3

! the client of the solve: it holds the current point and a trial point; propose forms the trial from the current
! one, accept adopts it. Its terms come from the caller, through lm_answer
type, abstract :: lm_problem
  contains
    procedure(lm_limit_step_i), deferred :: limit_step
    procedure(lm_propose_i),    deferred :: propose
    procedure(lm_accept_i),     deferred :: accept
    procedure                            :: penalty         => lm_no_penalty
    procedure                            :: observable      => lm_always_observable
    procedure                            :: free            => lm_all_free
    procedure                            :: negligible_step => lm_no_negligible_step
end type lm_problem

! one solve between calls: the options, the terms at the current point and their totals with the penalty, the
! damping and the rejection multiplier, the rejections in a row, whether a trial was bounded, the iteration, the
! last step and its predicted reduction, the reduction relative to the objective held for an accept awaiting its
! re-evaluation, the phase; and the outcome so far
type :: lm_state
    private
    type(lm_options)              :: options
    real(real64),     allocatable :: g(:), curv(:,:), total_g(:), total_curv(:,:), step(:)
    real(real64)                  :: f = 0._real64, total_f = 0._real64, mu = 0._real64, rejection_multiplier = 0._real64
    real(real64)                  :: predicted = 0._real64, relative_reduction = 0._real64
    integer                       :: consecutive_rejections = 0
    integer                       :: iteration              = 0
    integer                       :: phase                  = PHASE_ENDED
    logical                       :: bounded_trial          = .false.
    type(lm_outcome), public      :: outcome
end type lm_state

abstract interface
    ! may shorten the step (physical coordinates); bounded reports whether it did
    subroutine lm_limit_step_i( self, step, bounded )
        import :: real64, lm_problem
        class(lm_problem), intent(inout) :: self
        real(real64),      intent(inout) :: step(:)
        logical,           intent(out)   :: bounded
    end subroutine lm_limit_step_i

    ! forms the trial point from the current one and the step; false when it is infeasible
    logical function lm_propose_i( self, step ) result(feasible)
        import :: real64, lm_problem
        class(lm_problem), intent(inout) :: self
        real(real64),      intent(in)    :: step(:)
    end function lm_propose_i

    ! makes the trial point current; true when the objective at the new current point changed (the caller is then
    ! asked for its terms again)
    logical function lm_accept_i( self, ratio ) result(changed)
        import :: real64, lm_problem
        class(lm_problem), intent(inout) :: self
        real(real64),      intent(in)    :: ratio
    end function lm_accept_i
end interface

contains

    ! DEFAULT HOOKS

    ! no penalty: false, with zero terms
    logical function lm_no_penalty( self, at_trial, penalty, g, curv ) result(has_penalty)
        class(lm_problem), intent(inout) :: self
        logical,           intent(in)    :: at_trial
        real(real64),      intent(out)   :: penalty, g(:), curv(:,:)
        penalty     = 0._real64
        g           = 0._real64
        curv        = 0._real64
        has_penalty = .false.
    end function lm_no_penalty

    ! every scaled, masked data system is solved
    logical function lm_always_observable( self, scaled_g, scaled_curv ) result(observable)
        class(lm_problem), intent(inout) :: self
        real(real64),      intent(in)    :: scaled_g(:), scaled_curv(:,:)
        observable = .true.
    end function lm_always_observable

    ! every coordinate may move
    subroutine lm_all_free( self, g, free )
        class(lm_problem), intent(inout) :: self
        real(real64),      intent(in)    :: g(:)
        logical,           intent(out)   :: free(:)
        free = .true.
    end subroutine lm_all_free

    ! no accepted step is too small to continue from
    logical function lm_no_negligible_step( self, step ) result(negligible)
        class(lm_problem), intent(inout) :: self
        real(real64),      intent(in)    :: step(:)
        negligible = .false.
    end function lm_no_negligible_step

    ! THE RESUMABLE ENGINE

    ! a solve from the seed's terms (f, g, curv at the start, which is not evaluated); a non-finite seed ends it
    ! with LM_INVALID_NUMERICS. Returns false for inconsistent sizes or options (the state then is ended)
    logical function lm_begin( state, options, seed_f, seed_g, seed_curv ) result(ok)
        type(lm_state),   intent(inout) :: state
        type(lm_options), intent(in)    :: options
        real(real64),     intent(in)    :: seed_f, seed_g(:), seed_curv(:,:)
        integer :: n
        state%outcome = lm_outcome()
        state%phase   = PHASE_ENDED
        ok            = .false.
        if( .not. allocated(options%scale) .or. .not. allocated(options%active) ) return
        n = size(options%scale)
        if( n < 1 .or. size(options%active) /= n .or. options%maxits < 1 .or. size(seed_g) /= n .or. &
            &any(shape(seed_curv) /= [n, n]) ) return
        if( .not. (options%predicted_tol >= 0._real64 .and. options%accepted_tol >= 0._real64 .and. &
            &options%stationary_tol >= 0._real64) ) return
        ok            = .true.
        state%options = options
        state%f       = seed_f
        state%g       = seed_g
        state%curv    = seed_curv
        if( allocated(state%step) ) deallocate(state%step, state%total_g, state%total_curv)
        allocate(state%step(n), state%total_g(n), state%total_curv(n, n), source=0._real64)
        state%outcome%f              = seed_f
        state%mu                     = LM_INITIAL_DAMPING
        state%rejection_multiplier   = LM_INITIAL_REJECTION_MULT
        state%consecutive_rejections = 0
        state%bounded_trial          = .false.
        state%iteration              = 0
        if( .not. ieee_is_finite(seed_f) .or. any(.not. ieee_is_finite(seed_g)) .or. &
            &any(.not. ieee_is_finite(seed_curv)) )then
            state%outcome%status = LM_INVALID_NUMERICS
            return
        endif
        state%phase = PHASE_RUNNING
    end function lm_begin

    ! the host part of the iterations until a trial point is proposed (LM_REQUEST_TRIAL: the problem holds it) or the
    ! solve ends (LM_REQUEST_NONE); after an accept that changed the current point, LM_REQUEST_CURRENT (its terms are
    ! wanted again). Allocates nothing and calls no library: a team may advance its solves
    subroutine lm_advance( state, problem, request )
        type(lm_state),    intent(inout) :: state
        class(lm_problem), intent(inout) :: problem
        integer,           intent(out)   :: request
        real(real64) :: penalty_g(size(state%g)), penalty_curv(size(state%g), size(state%g)), scaled_g(size(state%g))
        real(real64) :: scaled_curv(size(state%g), size(state%g)), solve_matrix(size(state%g), size(state%g))
        real(real64) :: scaled_step(size(state%g)), penalty, curv_scale
        logical      :: lfree(size(state%g)), mask(size(state%g)), bounded_step, reliable
        integer      :: n, axis
        request = LM_REQUEST_NONE
        if( state%phase == PHASE_TRIAL ) request = LM_REQUEST_TRIAL
        if( state%phase == PHASE_CURRENT ) request = LM_REQUEST_CURRENT
        if( state%phase /= PHASE_RUNNING ) return
        n = size(state%g)
        do
            if( state%iteration >= state%options%maxits )then
                call finish(state)
                return
            endif
            state%iteration     = state%iteration + 1
            state%outcome%niter = state%iteration
            call problem%free(state%g, lfree)
            mask = state%options%active .and. lfree
            ! the client's observability test sees the data system before any penalty curvature
            call lm_scale_system(state%g, state%curv, state%options%scale, mask, scaled_g, scaled_curv)
            if( .not. problem%observable(scaled_g, scaled_curv) )then
                state%outcome%status = merge(LM_ACCEPTED, LM_NO_RELIABLE_UPDATE, state%outcome%naccepted > 0)
                call finish(state)
                return
            endif
            state%total_f    = state%f
            state%total_g    = state%g
            state%total_curv = state%curv
            if( problem%penalty(.false., penalty, penalty_g, penalty_curv) )then
                state%total_f    = state%f + penalty
                state%total_g    = state%g + penalty_g
                state%total_curv = state%curv + penalty_curv
                call lm_scale_system(state%total_g, state%total_curv, state%options%scale, mask, scaled_g, scaled_curv)
                if( .not. ieee_is_finite(state%total_f) .or. any(.not. ieee_is_finite(state%total_g)) .or. &
                    &any(.not. ieee_is_finite(state%total_curv)) )then
                    state%outcome%status = LM_INVALID_NUMERICS
                    call finish(state)
                    return
                endif
            endif
            ! keep any improvement already accepted when the solve stops
            if( sqrt(dot_product(scaled_g, scaled_g)) < state%options%stationary_tol )then
                state%outcome%status    = merge(LM_ACCEPTED, LM_NO_IMPROVEMENT, state%outcome%naccepted > 0)
                state%outcome%converged = .true.
                call finish(state)
                return
            endif
            ! a coordinate the cost does not depend on (zero gradient and curvature) takes a zero step
            do axis = 1, n
                if( abs(scaled_g(axis)) > 0._real64 .or. abs(scaled_curv(axis, axis)) > 0._real64 ) cycle
                scaled_curv(axis, :)    = 0._real64
                scaled_curv(:, axis)    = 0._real64
                scaled_curv(axis, axis) = 1._real64
            end do
            ! C + mu diag(d), d_i = max(C_ii, sqrt(eps) max|C|, eps**2): definite even where C is singular
            curv_scale   = max(largest_magnitude(scaled_curv), LM_NUMERIC_FLOOR)
            solve_matrix = scaled_curv
            do axis = 1, n
                solve_matrix(axis, axis) = solve_matrix(axis, axis) + state%mu * max(scaled_curv(axis, axis), &
                    &sqrt(epsilon(1._real64)) * curv_scale, LM_NUMERIC_FLOOR)
            end do
            call spd_solve_rel(solve_matrix, -scaled_g, scaled_step, reliable)
            if( .not. reliable )then
                ! an unreliable damped solve counts as a rejection: damping grows and the step shrinks
                if( reject(state) ) return
                cycle
            endif
            state%step = state%options%scale * scaled_step
            call problem%limit_step(state%step, bounded_step)
            if( any(.not. ieee_is_finite(state%step)) )then
                state%outcome%status = proposal_status(state)
                call finish(state)
                return
            endif
            state%bounded_trial = state%bounded_trial .or. bounded_step
            if( bounded_step ) state%outcome%nbound_hits = state%outcome%nbound_hits + 1
            ! the reduction the local quadratic model predicts: -g^T d - 1/2 d^T C d
            state%predicted = -dot_product(state%total_g, state%step) - 0.5_real64 * &
                              &dot_product(state%step, matmul(state%total_curv, state%step))
            if( .not. ieee_is_finite(state%predicted) )then
                state%outcome%status = proposal_status(state)
                call finish(state)
                return
            else if( state%predicted <= 0._real64 )then
                if( reject(state) ) return
                cycle
            endif
            ! stop unevaluated below what the objective resolves
            if( state%predicted < state%options%predicted_tol * max(abs(state%total_f), LM_NUMERIC_FLOOR) )then
                state%outcome%status    = rejection_terminal_status(state%outcome%naccepted, state%bounded_trial)
                state%outcome%converged = state%outcome%status /= LM_BOUND_REJECTED
                call finish(state)
                return
            endif
            state%outcome%nattempted = state%outcome%nattempted + 1
            if( .not. problem%propose(state%step) )then
                ! an infeasible trial: more damping and a smaller step
                if( .not. bounded_step ) state%outcome%nbound_hits = state%outcome%nbound_hits + 1
                state%bounded_trial = .true.
                if( reject(state) ) return
                cycle
            endif
            state%phase = PHASE_TRIAL
            request     = LM_REQUEST_TRIAL
            return
        end do
    end subroutine lm_advance

    ! the terms the last advance asked for: a trial point's (accepted or rejected here), or the current point's after
    ! an accept that changed it; the caller then advances again
    subroutine lm_answer( state, problem, f, g, curv )
        type(lm_state),    intent(inout) :: state
        class(lm_problem), intent(inout) :: problem
        real(real64),      intent(in)    :: f, g(:), curv(:,:)
        real(real64) :: penalty_g(size(state%g)), penalty_curv(size(state%g), size(state%g))
        real(real64) :: penalty, trial_total, actual, ratio
        logical      :: finite
        finite = ieee_is_finite(f) .and. all(ieee_is_finite(g)) .and. all(ieee_is_finite(curv))
        select case( state%phase )
            case( PHASE_TRIAL )
                state%outcome%nevals  = state%outcome%nevals + 1
                state%outcome%ntrials = state%outcome%ntrials + 1
                state%phase           = PHASE_RUNNING
                if( .not. finite )then
                    state%consecutive_rejections = state%consecutive_rejections + 1
                    call increase_lm_damping(state%mu, state%rejection_multiplier)
                    state%outcome%status = proposal_status(state)
                    if( state%consecutive_rejections >= LM_MAX_CONSECUTIVE_REJECTIONS ) call finish(state)
                    return
                endif
                trial_total = f
                if( problem%penalty(.true., penalty, penalty_g, penalty_curv) ) trial_total = f + penalty
                actual = state%total_f - trial_total
                ratio  = actual / state%predicted
                if( actual > 0._real64 .and. ratio >= LM_MIN_ACCEPTANCE_RATIO )then
                    state%relative_reduction = actual / max(abs(state%total_f), LM_NUMERIC_FLOOR)
                    state%f    = f
                    state%g    = g
                    state%curv = curv
                    if( ratio > LM_DAMPING_DECREASE_RATIO ) state%mu = max(state%mu / 2._real64, epsilon(1._real64))
                    if( problem%accept(ratio) )then
                        state%phase = PHASE_CURRENT
                        return
                    endif
                    call complete_accept(state, problem)
                else
                    if( reject(state) ) return
                endif
            case( PHASE_CURRENT )
                state%outcome%nevals = state%outcome%nevals + 1
                state%phase          = PHASE_RUNNING
                state%f              = f
                state%g              = g
                state%curv           = curv
                if( .not. finite )then
                    state%outcome%status = LM_INVALID_NUMERICS
                    call finish(state)
                    return
                endif
                call complete_accept(state, problem)
        end select
    end subroutine lm_answer

    ! the counters and the stops of an accepted step, once its current point's terms are known
    subroutine complete_accept( state, problem )
        type(lm_state),    intent(inout) :: state
        class(lm_problem), intent(inout) :: problem
        state%outcome%naccepted      = state%outcome%naccepted + 1
        state%consecutive_rejections = 0
        state%rejection_multiplier   = LM_INITIAL_REJECTION_MULT
        state%outcome%status         = LM_ACCEPTED
        ! stop after an accepted but negligible step or reduction
        if( problem%negligible_step(state%step) .or. state%relative_reduction < state%options%accepted_tol )then
            state%outcome%converged = .true.
            call finish(state)
        endif
    end subroutine complete_accept

    ! one more consecutive rejection: more damping; true at the limit, which ends the solve with its status
    logical function reject( state ) result(ended)
        type(lm_state), intent(inout) :: state
        state%consecutive_rejections = state%consecutive_rejections + 1
        call increase_lm_damping(state%mu, state%rejection_multiplier)
        ended = state%consecutive_rejections >= LM_MAX_CONSECUTIVE_REJECTIONS
        if( ended )then
            state%outcome%status = rejection_terminal_status(state%outcome%naccepted, state%bounded_trial)
            call finish(state)
        endif
    end function reject

    ! the end of a solve: an iteration cap with no accepted step and a bounded trial is a bound rejection; the
    ! objective at the returned current point
    subroutine finish( state )
        type(lm_state), intent(inout) :: state
        if( state%outcome%status == LM_ITERATION_LIMIT .and. state%outcome%naccepted == 0 .and. state%bounded_trial ) &
            &state%outcome%status = LM_BOUND_REJECTED
        state%outcome%f = state%f
        state%phase     = PHASE_ENDED
    end subroutine finish

    ! a non-finite proposal is a rejection: the status describes the returned point, accepted when a step was
    pure integer function proposal_status( state )
        type(lm_state), intent(in) :: state
        proposal_status = merge(LM_ACCEPTED, LM_INVALID_NUMERICS, state%outcome%naccepted > 0)
    end function proposal_status

    ! the system in the scaled coordinates s_i x_i, masked: an inactive coordinate gets a zero gradient and a unit
    ! diagonal, so it takes a zero step
    pure subroutine lm_scale_system( g, curv, scale, mask, scaled_g, scaled_curv )
        real(real64), intent(in)  :: g(:), curv(:,:), scale(:)
        logical,      intent(in)  :: mask(:)
        real(real64), intent(out) :: scaled_g(:), scaled_curv(:,:)
        integer :: axis, jaxis
        do axis = 1, size(g)
            scaled_g(axis) = scale(axis) * g(axis)
            do jaxis = 1, size(g)
                scaled_curv(axis, jaxis) = scale(axis) * curv(axis, jaxis) * scale(jaxis)
            end do
        end do
        do axis = 1, size(g)
            if( mask(axis) ) cycle
            scaled_g(axis)          = 0._real64
            scaled_curv(axis, :)    = 0._real64
            scaled_curv(:, axis)    = 0._real64
            scaled_curv(axis, axis) = 1._real64
        end do
    end subroutine lm_scale_system

    ! a finite rejection limit keeps an earlier accepted point
    pure integer function rejection_terminal_status( naccepted, bounded_trial ) result(status)
        integer, intent(in) :: naccepted
        logical, intent(in) :: bounded_trial
        if( naccepted > 0 )then
            status = LM_ACCEPTED
        else if( bounded_trial )then
            status = LM_BOUND_REJECTED
        else
            status = LM_NO_IMPROVEMENT
        endif
    end function rejection_terminal_status

    ! damping grows faster across consecutive rejections; an acceptance resets the multiplier
    pure subroutine increase_lm_damping( mu, rejection_multiplier )
        real(real64), intent(inout) :: mu, rejection_multiplier
        mu = min(mu * rejection_multiplier, LM_MAX_DAMPING)
        rejection_multiplier = min(2._real64 * rejection_multiplier, LM_MAX_DAMPING)
    end subroutine increase_lm_damping

    ! the largest |a(i, j)| of a finite matrix (both callers have checked theirs)
    pure real(real64) function largest_magnitude( a ) result(m)
        real(real64), intent(in) :: a(:,:)
        integer :: i, j
        m = 0._real64
        do j = 1, size(a, 2)
            do i = 1, size(a, 1)
                if( .not. (abs(a(i, j)) <= m) ) m = abs(a(i, j))
            end do
        end do
    end function largest_magnitude

    ! A x = b for a small symmetric positive-definite A by row-wise Cholesky (SIMPLE's reduction order). reliable is
    ! false for a non-finite input, max|A| <= eps**2, a pivot at or below sqrt(eps) max|A|, or a non-finite x (x = 0)
    pure subroutine spd_solve_rel( matrix, rhs, solution, reliable )
        real(real64), intent(in)  :: matrix(:,:), rhs(:)
        real(real64), intent(out) :: solution(:)
        logical,      intent(out) :: reliable
        real(real64) :: lower(size(rhs), size(rhs)), intermediate(size(rhs)), pivot, pivot_floor, matrix_scale
        integer      :: i, j, n
        n            = size(rhs)
        solution     = 0._real64
        intermediate = 0._real64
        lower        = 0._real64
        reliable     = .false.
        if( any(.not. ieee_is_finite(matrix)) .or. any(.not. ieee_is_finite(rhs)) ) return
        matrix_scale = largest_magnitude(matrix)
        if( matrix_scale <= epsilon(1._real64)**2 ) return
        pivot_floor = sqrt(epsilon(1._real64)) * matrix_scale
        do i = 1, n
            do j = 1, i - 1
                lower(i, j) = (matrix(i, j) - dot_product(lower(i, 1:j-1), lower(j, 1:j-1))) / lower(j, j)
            end do
            pivot = matrix(i, i) - dot_product(lower(i, 1:i-1), lower(i, 1:i-1))
            if( .not. ieee_is_finite(pivot) .or. pivot <= pivot_floor ) return
            lower(i, i) = sqrt(pivot)
        end do
        do i = 1, n
            intermediate(i) = (rhs(i) - dot_product(lower(i, 1:i-1), intermediate(1:i-1))) / lower(i, i)
        end do
        do i = n, 1, -1
            solution(i) = (intermediate(i) - dot_product(lower(i+1:n, i), solution(i+1:n))) / lower(i, i)
        end do
        reliable = all(ieee_is_finite(solution))
    end subroutine spd_solve_rel

end module mlxf_toy_lm_solver
