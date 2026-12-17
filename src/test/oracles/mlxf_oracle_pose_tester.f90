!@descr: tests of the pose objective's host oracle: its self-check asserted, each error within its own limit
! The oracle returns its checks as (labels, errors, limits) and asserts nothing; here each error is held to its own
! limit, and the count of checks to the oracle's, before the Cartesian calculator is judged against it. Host only.
module mlxf_oracle_pose_tester
use, intrinsic :: iso_fortran_env, only: real64
use mlxf_oracle_pose,              only: oracle_pose_selfcheck
use mlxf_test_utils,               only: assert_true, assert_int
implicit none
private
public :: run_all_oracle_pose_tests

! the checks the self-check reports
integer, parameter :: NCHECK = 32

contains

    subroutine run_all_oracle_pose_tests
        character(len=:), allocatable :: labels(:)
        real(real64),     allocatable :: errors(:), limits(:)
        character(len=160) :: line
        integer            :: i
        write(*,'(a)') '**** running all oracle_pose tests ****'
        call oracle_pose_selfcheck(labels, errors, limits)
        call assert_int(NCHECK, size(labels), 'oracle_pose self-check reports its 32 checks')
        do i = 1, size(labels)
            write(line,'(a,es10.3,a,es10.3)') '    oracle_pose '//trim(labels(i))//': error ', errors(i), ' limit ', &
                &limits(i)
            write(*,'(a)') trim(line)
            call assert_true(errors(i) <= limits(i), 'oracle_pose self-check '//trim(labels(i))//' within its limit')
        end do
    end subroutine run_all_oracle_pose_tests

end module mlxf_oracle_pose_tester
