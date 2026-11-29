!@descr: the toy PCG engine on the host (test only): SIMPLE's pcg_operator, pcg_solve and pcg_solver_outcome of simple_pcg_solver
! The host half of the engine's miniature: SIMPLE's abstract operator on contiguous rank-1 host vectors, its
! pcg_solve with the scalars and the inner products in double, and the record of a solve, which the device engine
! (mlxf_toy_pcg_solver_mlx, on device vectors) fills too. It imports no MLX name and compiles without the library.
! Where SIMPLE stops, the engine returns with x as it came and the reason in stop_reason.
module mlxf_toy_pcg_solver
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
use mlxf_test_defs, only: pcg_solver_options, PCG_STOP_INDEFINITE
implicit none

public :: pcg_operator, pcg_solver_outcome, pcg_solve
private

! a client exposes its operator, its preconditioner and its inner product through contiguous rank-1 views; the
! engine owns only the Krylov vectors
type, abstract :: pcg_operator
  contains
    procedure(pcg_size_i),    deferred :: size
    procedure(pcg_apply_i),   deferred :: apply
    procedure(pcg_precond_i), deferred :: precond
    procedure(pcg_dot_i),     deferred :: dot
end type pcg_operator

! SIMPLE's solver facts, for the members the toy keeps: the reason (also a refusal's), the iterations done and
! asked for, the first and last relative residuals and the last relative update, an indefinite product and its
! iteration, convergence, a rejected start, |b| and |x0|, and per iteration the residual, the update and seconds
type :: pcg_solver_outcome
    character(len=24)         :: stop_reason          = 'not_started'
    integer                   :: iteration_count      = 0
    integer                   :: requested_maxits     = 0
    real(real32)              :: initial_rel_residual = 0._real32
    real(real32)              :: final_rel_residual   = 0._real32
    real(real32)              :: final_rel_update     = 0._real32
    real(real64)              :: failure_curvature    = 0._real64
    integer                   :: failure_iteration    = 0
    logical                   :: converged            = .false.
    logical                   :: start_rejected       = .false.
    real(real32)              :: rhs_norm             = 0._real32
    real(real32)              :: start_norm           = 0._real32
    real(real32), allocatable :: rel_residual_history(:)
    real(real32), allocatable :: rel_update_history(:)
    real(real32), allocatable :: iteration_seconds(:)
  contains
    procedure :: kill => pcg_solver_outcome_kill
end type pcg_solver_outcome

abstract interface
    integer function pcg_size_i( self ) result(n)
        import :: pcg_operator
        class(pcg_operator), intent(in) :: self
    end function pcg_size_i

    subroutine pcg_apply_i( self, x, y )
        import :: pcg_operator, real32
        class(pcg_operator),              intent(inout) :: self
        real(real32), contiguous, target, intent(in)    :: x(:)
        real(real32), contiguous, target, intent(out)   :: y(:)
    end subroutine pcg_apply_i

    subroutine pcg_precond_i( self, r, z )
        import :: pcg_operator, real32
        class(pcg_operator),              intent(inout) :: self
        real(real32), contiguous, target, intent(in)    :: r(:)
        real(real32), contiguous, target, intent(out)   :: z(:)
    end subroutine pcg_precond_i

    real(real64) function pcg_dot_i( self, a, b ) result(value)
        import :: pcg_operator, real32, real64
        class(pcg_operator),              intent(in) :: self
        real(real32), contiguous, target, intent(in) :: a(:), b(:)
    end function pcg_dot_i
end interface

contains

    ! solves H x = b from the start in x, which it updates in place; only r, p, z and Hp are allocated here. A
    ! refusal (sizes, options, a zero b, a non-positive first r . z) leaves x as it came and names itself in
    ! stop_reason; a product p . Hp that is not positive ends the solve as indefinite
    subroutine pcg_solve( op, b, x, options, outcome )
        class(pcg_operator),      intent(inout) :: op
        real(real32), contiguous, intent(in)    :: b(:)
        real(real32), contiguous, intent(inout) :: x(:)
        type(pcg_solver_options), intent(in)    :: options
        type(pcg_solver_outcome), intent(out)   :: outcome
        real(real32), allocatable :: r(:), p(:), hp(:), z(:), rhist(:), xhist(:), thist(:)
        real(real64)              :: rho, rho_new, alpha, beta, php, bnorm, rnorm, xnorm, dxnorm, dxx, t0
        integer                   :: n, iter, n_done
        logical                   :: l_warm, stop_rtol, stop_xtol
        n = op%size()
        outcome%requested_maxits = options%maxits
        if( n < 1 .or. size(b) /= n .or. size(x) /= n )then
            outcome%stop_reason = 'size_differs'
            return
        endif
        if( options%maxits < 1 .or. options%residual_replace < 1 .or. .not. ieee_is_finite(options%rtol) )then
            outcome%stop_reason = 'options_invalid'
            return
        endif
        if( .not. ieee_is_finite(options%xtol) )then
            outcome%stop_reason = 'options_invalid'
            return
        endif
        allocate(r(n), p(n), hp(n), z(n))
        allocate(rhist(options%maxits), xhist(options%maxits), thist(options%maxits), source=0._real32)
        bnorm = sqrt(op%dot(b, b))
        if( bnorm <= 0._real64 )then
            outcome%stop_reason = 'zero_rhs'
            return
        endif
        outcome%rhs_norm   = real(bnorm, real32)
        outcome%start_norm = real(sqrt(op%dot(x, x)), real32)
        l_warm = outcome%start_norm > 0._real32
        if( l_warm )then
            call op%apply(x, hp)
            r = b - hp
        else
            r = b
        endif
        rnorm = sqrt(op%dot(r, r))
        outcome%initial_rel_residual = real(rnorm / bnorm, real32)
        if( l_warm .and. options%start_max_rel_residual >= 0._real32 .and. &
            &outcome%initial_rel_residual > options%start_max_rel_residual )then
            outcome%start_rejected       = .true.
            outcome%start_norm           = 0._real32
            outcome%initial_rel_residual = 1._real32
            r      = b
            rnorm  = bnorm
            l_warm = .false.
        endif
        call op%precond(r, z)
        p   = z
        rho = op%dot(r, z)
        if( rho <= 0._real64 )then
            outcome%stop_reason = 'nonpositive_rz'
            return
        endif
        ! a rejected start is replaced by zero only once the solve is not refused
        if( outcome%start_rejected ) x = 0._real32
        outcome%stop_reason = 'maxits'
        if( .not. (options%rtol > 0._real32) ) outcome%stop_reason = 'fixed_iterations'
        n_done = 0
        dxx    = 0._real64
        do iter = 1, options%maxits
            t0 = clock_s()
            call op%apply(p, hp)
            php = op%dot(p, hp)
            if( .not. ieee_is_finite(php) .or. .not. (php > 0._real64) )then
                outcome%failure_curvature = php
                outcome%failure_iteration = iter
                outcome%stop_reason       = PCG_STOP_INDEFINITE
                outcome%converged         = .false.
                exit
            endif
            alpha = rho / php
            x = x + real(alpha, real32) * p
            r = r - real(alpha, real32) * hp
            if( modulo(iter, options%residual_replace) == 0 )then
                call op%apply(x, hp)
                r = b - hp
            endif
            n_done = iter
            rnorm  = sqrt(op%dot(r, r))
            xnorm  = sqrt(op%dot(x, x))
            dxnorm = abs(alpha) * sqrt(op%dot(p, p))
            dxx    = dxnorm / max(xnorm, epsilon(1._real64))
            rhist(iter) = real(rnorm / bnorm, real32)
            xhist(iter) = real(dxx, real32)
            stop_rtol   = options%rtol > 0._real32 .and. rnorm / bnorm <= real(options%rtol, real64)
            stop_xtol   = options%rtol > 0._real32 .and. dxx <= real(options%xtol, real64)
            if( stop_rtol .or. stop_xtol .or. iter == options%maxits )then
                thist(iter) = real(clock_s() - t0, real32)
                if( stop_rtol )then
                    outcome%stop_reason = 'rtol'
                    outcome%converged   = .true.
                else if( stop_xtol )then
                    outcome%stop_reason = 'xtol'
                    outcome%converged   = .true.
                endif
                exit
            endif
            call op%precond(r, z)
            rho_new = op%dot(r, z)
            thist(iter) = real(clock_s() - t0, real32)
            beta = rho_new / rho
            p    = z + real(beta, real32) * p
            rho  = rho_new
        end do
        outcome%iteration_count      = n_done
        outcome%final_rel_residual   = real(rnorm / bnorm, real32)
        outcome%final_rel_update     = real(dxx, real32)
        outcome%rel_residual_history = rhist(1:n_done)
        outcome%rel_update_history   = xhist(1:n_done)
        outcome%iteration_seconds    = thist(1:n_done)
    end subroutine pcg_solve

    real(real64) function clock_s()
        integer(int64) :: count, rate
        call system_clock(count, rate)
        clock_s = real(count, real64) / real(rate, real64)
    end function clock_s

    ! back to the state of a new record
    subroutine pcg_solver_outcome_kill( self )
        class(pcg_solver_outcome), intent(inout) :: self
        if( allocated(self%rel_residual_history) ) deallocate(self%rel_residual_history)
        if( allocated(self%rel_update_history) ) deallocate(self%rel_update_history)
        if( allocated(self%iteration_seconds) ) deallocate(self%iteration_seconds)
        self%stop_reason          = 'not_started'
        self%iteration_count      = 0
        self%requested_maxits     = 0
        self%initial_rel_residual = 0._real32
        self%final_rel_residual   = 0._real32
        self%final_rel_update     = 0._real32
        self%failure_curvature    = 0._real64
        self%failure_iteration    = 0
        self%converged            = .false.
        self%start_rejected       = .false.
        self%rhs_norm             = 0._real32
        self%start_norm           = 0._real32
    end subroutine pcg_solver_outcome_kill

end module mlxf_toy_pcg_solver
