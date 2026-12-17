!@descr: a quadratic problem of the toy Levenberg-Marquardt engine (test only): five parameters its caller evaluates
! The host check of the resumable solve in a build without MLX: the problem holds the current and the trial point
! of a five-parameter objective its caller evaluates (the off-state program's quadratic), steps capped at a length
! and every point feasible. No counterpart in SIMPLE: its engine's testers use their own problems.
module mlxf_toy_cartft_lm_quadratic
use, intrinsic :: iso_fortran_env, only: real64
use mlxf_toy_lm_solver,            only: lm_problem
implicit none

public :: cartft_lm_quadratic
private

! the current point x and the trial point, and the cap of a step's length
type, extends(lm_problem) :: cartft_lm_quadratic
    real(real64) :: x(5)     = 0._real64
    real(real64) :: trial(5) = 0._real64
    real(real64) :: step_cap = 1._real64
  contains
    procedure :: limit_step => quadratic_limit_step
    procedure :: propose    => quadratic_propose
    procedure :: accept     => quadratic_accept
end type cartft_lm_quadratic

contains

    ! a step longer than step_cap shortened to it
    subroutine quadratic_limit_step( self, step, bounded )
        class(cartft_lm_quadratic), intent(inout) :: self
        real(real64),               intent(inout) :: step(:)
        logical,                    intent(out)   :: bounded
        real(real64) :: nrm
        nrm     = norm2(step)
        bounded = nrm > self%step_cap
        if( bounded ) step = step * (self%step_cap / nrm)
    end subroutine quadratic_limit_step

    logical function quadratic_propose( self, step ) result(feasible)
        class(cartft_lm_quadratic), intent(inout) :: self
        real(real64),               intent(in)    :: step(:)
        self%trial = self%x + step
        feasible   = .true.
    end function quadratic_propose

    logical function quadratic_accept( self, ratio ) result(changed)
        class(cartft_lm_quadratic), intent(inout) :: self
        real(real64),               intent(in)    :: ratio
        self%x  = self%trial
        changed = .false.
    end function quadratic_accept

end module mlxf_toy_cartft_lm_quadratic
