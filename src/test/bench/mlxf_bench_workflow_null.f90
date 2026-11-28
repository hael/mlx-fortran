!@descr: the workflow benchmark's null workflow: a fixed amount of host arithmetic, the same in both modes, that tests the framework (the parts, the passes, the records, the agreement)
! A block is WORKFLOW_NULL_STEPS steps of the logistic map at r = 3.9 in double precision from a start that depends on
! the block's index; the team computes one block per iteration, then the checksum of the part's blocks is summed in
! order. Neither mode makes an MLX array, so the two modes' times and outputs are the same up to the machine's noise.
submodule (mlxf_bench_workflow) mlxf_bench_workflow_null
use mlxf_test_defs, only: WORKFLOW_NULL_STEPS
implicit none

! the map's parameter and the golden ratio's fraction, which spreads the blocks' starts over (0.1, 0.9)
real(real64), parameter :: R_MAP  = 3.9_real64
real(real64), parameter :: GOLDEN = 0.6180339887498949_real64

contains

    module subroutine null_prepare( self, cfg, msg )
        class(wf_null),                intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
        msg = ''
        if( cfg%hi < cfg%lo )then
            msg = 'the null workflow: a part without blocks'
            return
        endif
        if( allocated(self%out) ) deallocate(self%out)
        allocate(self%out(cfg%lo:cfg%hi), source=0._real64)
        self%checksum = 0._real64
    end subroutine null_prepare

    pure module integer function null_nstages( self )
        class(wf_null), intent(in) :: self
        null_nstages = 2
    end function null_nstages

    module function null_stage_name( self, k ) result(s)
        class(wf_null), intent(in) :: self
        integer,        intent(in) :: k
        character(len=:), allocatable :: s
        s = 'checksum'
        if( k == 1 ) s = 'blocks'
    end function null_stage_name

    module subroutine null_stage( self, cfg, k )
        class(wf_null),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
        integer :: i
        select case( k )
            case( 1 )
                !$omp parallel do num_threads(cfg%nthr) default(shared) private(i) schedule(dynamic, 1) proc_bind(close)
                do i = cfg%lo, cfg%hi
                    self%out(i) = null_block(i)
                end do
                !$omp end parallel do
            case default
                self%checksum = 0._real64
                do i = cfg%lo, cfg%hi
                    self%checksum = self%checksum + self%out(i)
                end do
        end select
    end subroutine null_stage

    ! the host's work is complete when its loop returns: nothing to wait for
    module subroutine null_settle( self, cfg )
        class(wf_null),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine null_settle

    module subroutine null_units( self, cfg, n, unit )
        class(wf_null),                intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
        n    = real(cfg%hi - cfg%lo + 1, real64)
        unit = 'blocks'
    end subroutine null_units

    module subroutine null_context( self, cfg, rec )
        class(wf_null),     intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=32) :: b
        write(b, '(i0)') WORKFLOW_NULL_STEPS
        call rec%add('forms', 'host arithmetic in both modes (no MLX array)')
        call rec%add('steps per block', trim(b))
        write(b, '(es23.15e3)') self%checksum
        call rec%add('checksum', trim(adjustl(b)))
    end subroutine null_context

    ! the blocks of the CPU route and of the GPU route are the same bits
    module subroutine null_agree( self, other, msg )
        class(wf_null),                intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
        msg = 'the GPU route is not a null workflow'
        select type( other )
            type is( wf_null )
                msg = 'the blocks differ between the modes'
                if( size(self%out) /= size(other%out) ) return
                if( any(transfer(self%out, 0_int64, size(self%out)) /= transfer(other%out, 0_int64, &
                    &size(other%out))) ) return
                msg = ''
        end select
    end subroutine null_agree

    module subroutine null_kill( self )
        class(wf_null), intent(inout) :: self
        if( allocated(self%out) ) deallocate(self%out)
        self%checksum = 0._real64
    end subroutine null_kill

    ! block i: the logistic map from a start in (0.1, 0.9) set by i
    pure real(real64) function null_block( i )
        integer, intent(in) :: i
        real(real64) :: x
        integer      :: k
        x = 0.1_real64 + 0.8_real64 * modulo(real(i, real64) * GOLDEN, 1._real64)
        do k = 1, WORKFLOW_NULL_STEPS
            x = R_MAP * x * (1._real64 - x)
        end do
        null_block = x
    end function null_block

end submodule mlxf_bench_workflow_null
