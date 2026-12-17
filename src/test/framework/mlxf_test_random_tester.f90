!@descr: tests of the test library's random numbers (mlxf_test_random): the numbers after a seed are the known ones bit for bit, an array is drawn in array element order, and a seed repeats its sequence
module mlxf_test_random_tester
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use mlxf_test_random,              only: set_fixed_seed, seeded_random
use mlxf_test_utils,               only: assert_true, assert_int
implicit none
private
public :: run_all_test_random_tests

! what gfortran's random_number drew after the seed of set_fixed_seed(2026) and of set_fixed_seed(2027), read from
! its runtime library of version 15: four real64, then four real32, then one real64, as bit patterns
integer, parameter :: KNOWN_SEEDS(2) = [2026, 2027]

integer(int64), parameter :: KNOWN_R64(4, 2) = reshape( &
    &[int(z'3FE92B29C5573C14', int64), int(z'3FE8CA899508EA55', int64), int(z'3FE0BF63CE583382', int64), &
    & int(z'3FE50A209EC6BBD1', int64), int(z'3FE92B3235573BEA', int64), int(z'3FE8CA86C508EA3C', int64), &
    & int(z'3FD63ED2DC07A6F8', int64), int(z'3FEF96236E9367BE', int64)], [4, 2])

integer(int32), parameter :: KNOWN_R32(4, 2) = reshape( &
    &[int(z'3E9B9A76', int32), int(z'3EED6E2E', int32), int(z'3E42FF70', int32), int(z'3F2406E1', int32), &
    & int(z'3F3B77F8', int32), int(z'3DCE7230', int32), int(z'3F29F804', int32), int(z'3F3F384D', int32)], [4, 2])

integer(int64), parameter :: KNOWN_LAST(2) = [int(z'3FCEF7158290C76C', int64), int(z'3F9A8F5001B1D000', int64)]

contains

    subroutine run_all_test_random_tests
        write(*,'(a)') '**** running all test_random tests ****'
        call test_known_numbers()
        call test_element_order()
    end subroutine run_all_test_random_tests

    ! the fixtures of every suite are these numbers: a runtime library with another generator must not change them
    subroutine test_known_numbers
        real(real64) :: x(4), last
        real(real32) :: y(4)
        integer      :: k
        write(*,'(a)') 'test_known_numbers'
        do k = 1, size(KNOWN_SEEDS)
            call set_fixed_seed(KNOWN_SEEDS(k))
            call seeded_random(x)
            call seeded_random(y)
            call seeded_random(last)
            call assert_int(0, count(transfer(x, [0_int64]) /= KNOWN_R64(:, k)), 'the real64 numbers after a seed are '// &
                &'the known ones, bit for bit')
            call assert_int(0, count(transfer(y, [0_int32]) /= KNOWN_R32(:, k)), 'the real32 numbers after them are '// &
                &'the known ones, bit for bit')
            call assert_true(transfer(last, 0_int64) == KNOWN_LAST(k), 'a scalar real64 after them is the known one')
            call assert_true(all(x >= 0._real64) .and. all(x < 1._real64) .and. all(y >= 0._real32) .and. &
                &all(y < 1._real32), 'the numbers are in [0, 1)')
        end do
    end subroutine test_known_numbers

    ! an array, a section and a scalar draw the same sequence, element by element, and a seed repeats it
    subroutine test_element_order
        real(real64) :: a(3, 4), b(3, 4), s
        integer      :: i, j, nbad
        write(*,'(a)') 'test_element_order'
        call set_fixed_seed(KNOWN_SEEDS(1))
        call seeded_random(a)
        call set_fixed_seed(KNOWN_SEEDS(1))
        nbad = 0
        do j = 1, 4
            do i = 1, 3
                call seeded_random(s)
                if( transfer(s, 0_int64) /= transfer(a(i, j), 0_int64) ) nbad = nbad + 1
            end do
        end do
        call assert_int(0, nbad, 'an array holds the scalar draws in array element order')
        call set_fixed_seed(KNOWN_SEEDS(1))
        call seeded_random(b(:, 1))
        call seeded_random(b(2:3, 2:4))
        call seeded_random(b(1, 2:4))
        nbad = count(transfer(b(:, 1), [0_int64]) /= transfer(a(:, 1), [0_int64]))
        nbad = nbad + count(transfer(b(2:3, 2:4), [0_int64]) /= transfer(a(:, 2:3), [0_int64]))
        nbad = nbad + count(transfer(b(1, 2:4), [0_int64]) /= transfer(a(:, 4), [0_int64]))
        call assert_int(0, nbad, 'sections are filled in their own element order from the same sequence')
    end subroutine test_element_order

end module mlxf_test_random_tester
