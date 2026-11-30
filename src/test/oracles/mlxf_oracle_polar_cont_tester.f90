!@descr: tests of the polar continuous solve's host oracle: its self-check asserted, each error within its own limit
! The oracle returns its checks as (labels, errors, limits) and asserts nothing; here each error is held to its own
! limit (a matrix that is a rule, not a derivative, is reported under the largest real), and the count of checks to the
! oracle's, before the toys of the polar continuous solve are judged against it. Host only.
module mlxf_oracle_polar_cont_tester
use, intrinsic :: iso_fortran_env, only: real64
use mlxf_oracle_polar_cont, only: oracle_polar_cont_selfcheck
use mlxf_test_utils,        only: assert_true, assert_int
implicit none
private
public :: run_all_oracle_polar_cont_tests

! the checks the self-check reports
integer, parameter :: NCHECK = 20

contains

    subroutine run_all_oracle_polar_cont_tests
        character(len=:), allocatable :: labels(:)
        real(real64),     allocatable :: errors(:), limits(:)
        character(len=160)            :: line
        integer                       :: i
        write(*,'(a)') '**** running all oracle_polar_cont tests ****'
        call oracle_polar_cont_selfcheck(labels, errors, limits)
        call assert_int(NCHECK, size(labels), 'oracle_polar_cont self-check reports its 20 checks')
        do i = 1, size(labels)
            write(line,'(a,es10.3,a,es10.3)') '    oracle_polar_cont '//trim(labels(i))//': error ', errors(i), ' limit ', &
                &limits(i)
            write(*,'(a)') trim(line)
            call assert_true(errors(i) <= limits(i), 'oracle_polar_cont self-check '//trim(labels(i))//' within its limit')
        end do
    end subroutine run_all_oracle_polar_cont_tests

end module mlxf_oracle_polar_cont_tester
