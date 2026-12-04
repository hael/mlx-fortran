!@descr: tests of the gridding fixture's host oracle: its self-checks (fixture, half inverse, guards) asserted
! The oracle returns its checks as (labels, errors, limits) and asserts nothing; here each error is held to its own
! limit, before the reconstruction oracles and the PCG toy are judged against its planes. Host only: no device is
! involved.
module mlxf_oracle_gridding_tester
use, intrinsic :: iso_fortran_env, only: real64
use mlxf_oracle_gridding, only: oracle_grid_selfcheck
use mlxf_test_utils,      only: assert_true, assert_int
implicit none
private
public :: run_all_oracle_gridding_tests

contains

    subroutine run_all_oracle_gridding_tests
        character(len=:), allocatable :: labels(:)
        real(real64),     allocatable :: errors(:), limits(:)
        integer                       :: i
        write(*,'(a)') '**** running all oracle_gridding tests ****'
        write(*,'(a)') 'test_oracle_grid_selfcheck'
        call oracle_grid_selfcheck(labels, errors, limits)
        call assert_int(5, size(labels), 'the gridding oracle runs its 5 self-checks')
        do i = 1, size(labels)
            call assert_true(errors(i) <= limits(i), 'the gridding oracle''s check '//trim(labels(i))// &
                &' lies within its limit')
        end do
    end subroutine run_all_oracle_gridding_tests

end module mlxf_oracle_gridding_tester
