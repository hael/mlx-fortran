!@descr: tests of the test library's ledger of expected failures (mlxf_test_utils): which assertion of which suite a ledger owns, alone and with the values a failed assertion appends
module mlxf_test_utils_tester
use mlxf_test_defs,  only: expected_failure
use mlxf_test_utils, only: assert_int, expected_question
implicit none
private
public :: run_all_test_utils_tests

contains

    subroutine run_all_test_utils_tests
        write(*,'(a)') '**** running all test_utils tests ****'
        call test_expected_question()
    end subroutine run_all_test_utils_tests

    ! a ledger of this test's own, so that the real one can shrink to nothing
    subroutine test_expected_question
        type(expected_failure) :: ledger(2), empty(0)
        write(*,'(a)') 'test_expected_question'
        ledger(1) = expected_failure('alpha', 'the first compiles', 7)
        ledger(2) = expected_failure('beta', 'the second is exact', 9)
        call assert_int(7, expected_question(ledger, 'alpha', 'the first compiles'), 'a listed assertion of its '// &
            &'suite has its question')
        call assert_int(7, expected_question(ledger, 'alpha', 'the first compiles expected=0 actual=1'), 'a '// &
            &'listed assertion with the values a failure appends')
        call assert_int(9, expected_question(ledger, 'beta', 'the second is exact'), 'the second line has its own')
        call assert_int(0, expected_question(ledger, 'beta', 'the first compiles'), 'the same text in another '// &
            &'suite is not listed')
        call assert_int(0, expected_question(ledger, 'alpha', 'the first compiles twice'), 'a longer text is '// &
            &'another assertion')
        call assert_int(0, expected_question(ledger, 'alpha', 'the first'), 'a shorter text is another assertion')
        call assert_int(0, expected_question(empty, 'alpha', 'the first compiles'), 'an empty ledger lists nothing')
    end subroutine test_expected_question

end module mlxf_test_utils_tester
