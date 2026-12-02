!@descr: tests of the test library (mlxf_test_utils): the ledger of expected failures, the cause a refused comparison names and the record of a failed comparison's worst element
module mlxf_test_utils_tester
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan, ieee_positive_inf
use mlxf,            only: MLX_DEVICES, MLX_DTYPES, mlx_array, mlx_from, mlx_custom_kernel, mlx_custom_kernel_spec, &
                           mlx_default_device, mlx_set_default_device
use mlxf_test_defs,  only: expected_failure
use mlxf_test_utils, only: assert_int, assert_true, expected_question, checked_error, comparison_report, shaped_error, &
                           test_devices, gpu_check_runs
implicit none
private
public :: run_all_test_utils_tests

contains

    subroutine run_all_test_utils_tests
        write(*,'(a)') '**** running all test_utils tests ****'
        call test_expected_question()
        call test_refused_comparisons()
        call test_failed_read()
        call test_worst_element()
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

    ! a comparison refused for its rank, its shape, its dtype, a non-finite reference or a non-finite bound is huge
    ! and names its cause with the values that decide it (shaped_error prints the same line)
    subroutine test_refused_comparisons
        integer, allocatable          :: devs(:)
        character(len=:), allocatable :: cause
        type(mlx_array)               :: a, k
        real(real64)                  :: x(2, 3), ref(2, 3), bound(2, 3), err
        integer                       :: original
        write(*,'(a)') 'test_refused_comparisons'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        original = mlx_default_device()
        call mlx_set_default_device(devs(1))
        x = reshape([1._real64, 2._real64, 3._real64, 4._real64, 5._real64, 6._real64], shape(x))
        a = mlx_from(real(x, real32))
        err = checked_error(a, [6], reshape(x, [6]), [1._real64, 1._real64, 1._real64, 1._real64, 1._real64, &
            &1._real64], cause)
        call assert_true(err >= huge(1._real64) .and. index(cause, 'rank 2 and shape (2, 3)') > 0 .and. &
            &index(cause, 'reference rank 1 and shape (6)') > 0, 'a result of another rank: huge, both ranks and '// &
            &'shapes named ('//cause//')')
        err = shaped_error(a, reshape(x, [6]), reshape(x, [6]))
        call assert_true(err >= huge(1._real64), 'shaped_error refuses the rank too')
        err = checked_error(a, [3, 2], reshape(x, [6]), reshape(x, [6]), cause)
        call assert_true(err >= huge(1._real64) .and. index(cause, 'shape (2, 3) and the reference shape (3, 2)') > 0, &
            &'a result of another shape: huge, both shapes named ('//cause//')')
        err = shaped_error(a, reshape(x, [3, 2]), reshape(x, [3, 2]))
        call assert_true(err >= huge(1._real64), 'shaped_error refuses the shape too')
        k = mlx_from([1, 2, 3, 4, 5, 6])
        err = checked_error(k, [6], reshape(x, [6]), reshape(x, [6]), cause)
        call assert_true(err >= huge(1._real64) .and. index(cause, 'the result is int32') > 0, 'an int32 result: '// &
            &'huge, its dtype named ('//cause//')')
        err = shaped_error(k, reshape(x, [6]), reshape(x, [6]))
        call assert_true(err >= huge(1._real64), 'shaped_error refuses the dtype too')
        ref   = x
        bound = 1._real64
        ref(2, 3) = ieee_value(1._real64, ieee_quiet_nan)
        err = checked_error(a, shape(x), reshape(ref, [6]), reshape(bound, [6]), cause)
        call assert_true(err >= huge(1._real64) .and. index(cause, 'reference is NaN at (2, 3)') > 0, 'a NaN '// &
            &'reference: huge, its subscripts named ('//cause//')')
        err = shaped_error(a, ref, bound)
        call assert_true(err >= huge(1._real64), 'shaped_error refuses the NaN reference too')
        ref = x
        bound(1, 2) = ieee_value(1._real64, ieee_positive_inf)
        err = checked_error(a, shape(x), reshape(ref, [6]), reshape(bound, [6]), cause)
        call assert_true(err >= huge(1._real64) .and. index(cause, 'bound is Infinity at (1, 2)') > 0, 'an '// &
            &'infinite bound: huge, its subscripts named ('//cause//')')
        err = shaped_error(a, ref, bound)
        call assert_true(err >= huge(1._real64), 'shaped_error refuses the infinite bound too')
        call mlx_set_default_device(original)
    end subroutine test_refused_comparisons

    ! a result whose evaluation fails (a custom kernel whose source does not compile, on the GPU) is huge, and the
    ! cause carries the transfer's status and MLX's message
    subroutine test_failed_read
        type(mlx_custom_kernel_spec)  :: spec
        type(mlx_custom_kernel)       :: kernel
        type(mlx_array)               :: a
        type(mlx_array),  allocatable :: outputs(:)
        character(len=:), allocatable :: cause
        real(real64)                  :: x(2, 3), err
        integer                       :: original, st
        write(*,'(a)') 'test_failed_read'
        if( .not. gpu_check_runs('a custom kernel that fails to compile') ) return
        original = mlx_default_device()
        call mlx_set_default_device(MLX_DEVICES%gpu)
        x = 1._real64
        a = mlx_from(real(x, real32))
        spec%name          = 'mlxf_test_utils_broken'
        spec%input_names   = ['inp']
        spec%output_names  = ['out']
        spec%source        = 'out[thread_position_in_grid.x] = no_such_buffer[0];'
        spec%cuda_source   = 'out[blockIdx.x * blockDim.x + threadIdx.x] = no_such_buffer[0];'
        spec%grid          = [size(x), 1, 1]
        spec%threadgroup   = [8, 1, 1]
        spec%output_shapes = shape(x)
        spec%output_dtypes = [MLX_DTYPES%float32]
        kernel = mlx_custom_kernel(spec)
        call kernel%apply([a], outputs, status=st)
        call assert_int(0, st, 'the broken kernel is applied (its source compiles at evaluation)')
        if( st == 0 )then
            err = checked_error(outputs(1), shape(x), reshape(x, [6]), reshape(x, [6]), cause)
            call assert_true(err >= huge(1._real64) .and. index(cause, 'returned status') > 0 .and. &
                &index(cause, 'no_such_buffer') > 0, 'a failed read: huge, the status and MLX''s message named ('// &
                &cause//')')
            err = shaped_error(outputs(1), x, x)
            call assert_true(err >= huge(1._real64), 'shaped_error refuses the failed read too')
        endif
        call mlx_set_default_device(original)
    end subroutine test_failed_read

    ! the comparison with the largest error since the last assertion is recorded: the worst element's subscripts,
    ! value, reference and bound, with its neighbours along dimension 1; a smaller error keeps it, a larger one
    ! replaces it, a NaN is the worst, and the next assertion clears the record
    subroutine test_worst_element
        integer, allocatable          :: devs(:)
        character(len=:), allocatable :: text, smaller, larger, nan_text, after
        type(mlx_array)               :: a
        real(real64)                  :: x(4, 5, 3), ref(4, 5, 3), bound(4, 5, 3), err, err_small
        character(len=128)            :: row
        integer                       :: i, j, l, original
        write(*,'(a)') 'test_worst_element'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        original = mlx_default_device()
        call mlx_set_default_device(devs(1))
        do l = 1, size(x, 3)
            do j = 1, size(x, 2)
                do i = 1, size(x, 1)
                    x(i, j, l) = real(i + 10*j + 100*l, real64) / 8._real64
                end do
            end do
        end do
        a     = mlx_from(real(x, real32))
        bound = 1._real64
        ref   = x
        ref(3, 4, 2) = x(3, 4, 2) + 0.5_real64
        err  = shaped_error(a, ref, bound)
        text = comparison_report()
        ref(3, 4, 2) = x(3, 4, 2)
        ref(1, 1, 1) = x(1, 1, 1) + 0.25_real64
        err_small = shaped_error(a, ref, bound)
        smaller   = comparison_report()
        ref(1, 1, 1) = x(1, 1, 1)
        ref(2, 5, 3) = x(2, 5, 3) - 0.75_real64
        err_small = shaped_error(a, ref, bound)
        larger    = comparison_report()
        call assert_true(abs(err - 0.5_real64) <= 0._real64, 'the error of one element off by 0.5 is 0.5')
        call assert_true(len(comparison_report()) == 0, 'an assertion clears the record')
        call assert_true(index(text, 'worst element (3, 4, 2) of a result of shape (4, 5, 3)') > 0, 'the record '// &
            &'names the worst element''s three subscripts and the shape')
        row = '> (3, 4, 2) value '//number(x(3, 4, 2))//', reference '//number(x(3, 4, 2) + 0.5_real64)//', bound '//&
            &number(1._real64)
        call assert_true(index(text, trim(row)) > 0, 'the record holds its value, reference and bound ('// &
            &trim(row)//')')
        call assert_true(index(text, '  (1, 4, 2) value') > 0 .and. index(text, '  (4, 4, 2) value') > 0 .and. &
            &index(text, '(5, 4, 2)') == 0, 'the window runs along dimension 1, two each way within the extent')
        call assert_true(smaller == text, 'a smaller error leaves the record as it was')
        call assert_true(index(larger, 'worst element (2, 5, 3)') > 0 .and. abs(err_small - 0.75_real64) <= &
            &0._real64, 'a larger error replaces the record')
        ref(2, 5, 3) = x(2, 5, 3)
        a = mlx_from(real(merge(ieee_value(1._real64, ieee_quiet_nan), x, spread(spread([.false., .true., .false., &
            &.false.], 2, 5), 3, 3)), real32))
        err = shaped_error(a, ref, bound)
        nan_text = comparison_report()
        call assert_true(err > huge(1._real64) .and. index(nan_text, 'worst element (2, 1, 1)') > 0, 'a NaN in the '// &
            &'result is +infinity, recorded at its first element')
        after = comparison_report()
        call assert_true(len(after) == 0, 'the record is gone after the next assertion')
        call mlx_set_default_device(original)
    end subroutine test_worst_element

    ! a value as the record writes it: ES16.9 without its leading blanks
    function number( x ) result(text)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: text
        character(len=32)             :: buf
        write(buf,'(ES16.9)') x
        text = trim(adjustl(buf))
    end function number

end module mlxf_test_utils_tester
