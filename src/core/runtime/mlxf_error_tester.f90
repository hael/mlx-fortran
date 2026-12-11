!@descr: tests of mlxf_error: recorded messages, checked statuses, recovery after a failed evaluation, checked uploads
module mlxf_error_tester
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use mlxf,            only: mlx_array, mlx_from, mlx_to, mlx_eval, mlx_synchronize, mlx_clear_cache, mlx_active_memory, &
                           mlx_live_count, mlx_last_error, mlx_set_default_device, mlx_default_device, &
                           mlx_device_info_size, MLX_DEVICES, MLX_ERROR_CLASSES, mlx_last_error_class, &
                           mlx_cuda_is_available, mlx_zeros, mlx_from_checked, mlx_is_live, mlx_built_since_eval
use mlxf_test_utils, only: assert_true, assert_int, test_devices, device_name, metal_check_runs, bits_equal
implicit none
private

public :: run_all_error_tests, run_all_recovery_half_tests, run_all_checked_construction_tests

! one row of the recovery graph: 2**20 float32, 4 MiB
integer, parameter :: ROW        = 2**20
! the rows of the graph the fast gate evaluates after the failure: 1 GiB
integer, parameter :: SMALL_ROWS = 256

contains

    subroutine run_all_error_tests
        write(*,'(A)') '**** running all error tests ****'
        call test_checked_status
        call test_examples
        call test_recovery
        call test_cuda_out_of_memory
        call test_initial_thread_in_region
    end subroutine run_all_error_tests

    ! the half-batch form of the recovery gate, run only when named: it allocates half the maximum buffer
    subroutine run_all_recovery_half_tests
        write(*,'(A)') '**** running all recovery_half tests ****'
        call test_recovery_half
    end subroutine run_all_recovery_half_tests

    ! the checked forms of graph construction: an upload MLX refuses returns a status where mlx_from stops
    subroutine run_all_checked_construction_tests
        write(*,'(A)') '**** running all checked_construction tests ****'
        call test_checked_upload
        call test_checked_upload_refused
    end subroutine run_all_checked_construction_tests

    ! without a failure, on every device: status 0, mlx_from's bytes, the host array untouched, no error recorded
    subroutine test_checked_upload
        integer,          allocatable :: devs(:)
        real(real32),     allocatable :: x(:,:), x0(:,:), yt(:,:), yc(:,:)
        type(mlx_array)               :: t, c
        character(len=:), allocatable :: msg0, msg1
        integer                       :: i, k, st, s1, s2, original, class0
        logical                       :: same
        write(*,'(A)') 'test_checked_upload'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        original = mlx_default_device()
        allocate(x(5, 3), yt(5, 3), yc(5, 3))
        x  = reshape([(real(1.5_real64 - 0.125_real64 * real(k, real64), real32), k = 1, 15)], [5, 3])
        x0 = x
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            call record_other_error
            class0 = mlx_last_error_class()
            msg0   = mlx_last_error()
            t      = mlx_from(x)
            call mlx_from_checked(x, c, st)
            call assert_int(0, st, device_name(devs(i))//': a checked upload that MLX accepts returns status 0')
            call mlx_to(yt, t, status=s1)
            call mlx_to(yc, c, status=s2)
            same = s1 == 0 .and. s2 == 0
            if( same ) same = all(bits_equal(yt, yc)) .and. all(bits_equal(yc, x0)) .and. all(bits_equal(x, x0))
            call assert_true(same, device_name(devs(i))//': its array is mlx_from''s bit for bit, the host array '//&
                &'untouched')
            k    = mlx_last_error_class()
            msg1 = mlx_last_error()
            call assert_true(k == class0 .and. msg1 == msg0, device_name(devs(i))//': and it records no error: '//&
                &'the last one is still the earlier refusal')
            call t%kill()
            call c%kill()
        end do
        call mlx_set_default_device(original)
    end subroutine test_checked_upload

    ! leaves another error as the last one (a refused copy, of class argument), so that what a check reads
    ! afterwards is the error of the call it tests and not an earlier one's
    subroutine record_other_error
        real(real32)    :: x(3), y(2)
        type(mlx_array) :: a
        integer         :: st, k
        x = 1.0_real32
        a = mlx_from(x)
        call mlx_to(y, a, status=st)
        k = mlx_last_error_class()
        call assert_true(st /= 0 .and. k == MLX_ERROR_CLASSES%argument, 'the fixture''s refused copy leaves an '//&
            &'error of class argument')
    end subroutine record_other_error

    ! an upload beyond the maximum buffer of the Metal allocator, which serves both devices and refuses it before
    ! it copies: the host arrays are allocated and never written, so the check holds no memory. A nonzero status,
    ! the allocator's message and the class memory; a fresh result stays empty and one that held an array keeps
    ! it; nothing is built or left alive, and the device stays usable. A CPU-only MLX and a CUDA build name no
    ! maximum to refuse at: the check is Metal's
    subroutine test_checked_upload_refused
        integer,          allocatable :: devs(:)
        real(real32),     allocatable :: big(:,:), x(:), y(:), probe(:)
        complex(real32),  allocatable :: bigc(:,:)
        integer,          allocatable :: bigi(:,:)
        character(len=:), allocatable :: msg
        type(mlx_array)               :: fresh, held, c
        integer(int64)                :: maxbuf, built0
        integer                       :: i, k, n, st, s1, ierr, live0, original
        logical                       :: live
        write(*,'(A)') 'test_checked_upload_refused'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        if( .not. metal_check_runs('the checked upload beyond the maximum buffer of the Metal allocator') ) return
        maxbuf = mlx_device_info_size(MLX_DEVICES%gpu, 'max_buffer_length')
        if( maxbuf <= 0_int64 )then
            write(*,'(A)') '    SKIP: the device reports no maximum buffer length: the checked upload beyond it'
            return
        endif
        ! ROW by n elements of 4 bytes is the first such array above the maximum; of 8 bytes, with half the columns
        n = int(maxbuf / (4_int64 * ROW)) + 1
        allocate(big(ROW, n), bigi(ROW, n), bigc(ROW, n / 2 + 1), stat=ierr)
        if( ierr /= 0 )then
            write(*,'(A)') '    SKIP: the host cannot reserve the address space of an array beyond the maximum '//&
                &'buffer: the checked upload beyond it'
            return
        endif
        write(*,'(A,I0,A,I0,A)') '    max_buffer_length ', maxbuf, ' B: uploads of ', 4_int64 * ROW * n, &
            &' B, allocated and never written'
        original = mlx_default_device()
        allocate(x(6), y(6), probe(2))
        x = [(real(0.5_real64 * real(k, real64), real32), k = 1, 6)]
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            held = mlx_from(x)
            call mlx_eval(held, status=st)
            live0 = mlx_live_count()
            call record_other_error
            built0 = mlx_built_since_eval()
            call mlx_from_checked(big, fresh, st)
            call assert_true(st /= 0, device_name(devs(i))//': a float32 upload beyond the maximum returns a status')
            call assert_true(mlx_built_since_eval() == built0, device_name(devs(i))//': no array was built')
            msg = mlx_last_error()
            write(*,'(A)') '    '//device_name(devs(i))//': '//msg
            call assert_true(index(msg, 'allocate') > 0 .and. index(msg, 'maximum') > 0, &
                &device_name(devs(i))//': the message names the allocation and the maximum')
            call assert_int(MLX_ERROR_CLASSES%memory, mlx_last_error_class(), device_name(devs(i))//': and its '//&
                &'class is memory')
            live = mlx_is_live(fresh)
            call assert_true(.not. live, device_name(devs(i))//': a fresh result stays empty')
            call record_other_error
            call mlx_from_checked(bigc, fresh, st)
            s1   = mlx_last_error_class()
            live = mlx_is_live(fresh)
            msg  = mlx_last_error()
            call assert_true(st /= 0 .and. s1 == MLX_ERROR_CLASSES%memory .and. index(msg, 'maximum') > 0 .and. &
                &.not. live, &
                &device_name(devs(i))//': a complex upload beyond the maximum: the same')
            call record_other_error
            call mlx_from_checked(bigi, fresh, st)
            s1   = mlx_last_error_class()
            live = mlx_is_live(fresh)
            msg  = mlx_last_error()
            call assert_true(st /= 0 .and. s1 == MLX_ERROR_CLASSES%memory .and. index(msg, 'maximum') > 0 .and. &
                &.not. live, &
                &device_name(devs(i))//': an integer upload beyond the maximum: the same')
            call record_other_error
            call mlx_from_checked(big, held, st)
            live = mlx_is_live(held)
            s1   = mlx_last_error_class()
            call assert_true(st /= 0 .and. s1 == MLX_ERROR_CLASSES%memory .and. live, device_name(devs(i))//&
                &': a result that held an array is still live after the refusal, which is recorded as the others')
            call assert_int(live0, mlx_live_count(), device_name(devs(i))//': the live count is what it was')
            y = 0._real32
            call mlx_to(y, held, status=st)
            call assert_true(st == 0 .and. all(bits_equal(y, x)), device_name(devs(i))//': and it holds the '//&
                &'values it held')
            c = mlx_from(x(1:2)) + 2.0_real32
            call mlx_to(probe, c, status=st)
            call assert_true(st == 0 .and. all(abs(probe - (x(1:2) + 2.0_real32)) <= epsilon(1.0_real32)), &
                &device_name(devs(i))//': the next small evaluation on the device succeeds')
            call mlx_from_checked(x, fresh, st)
            live = mlx_is_live(fresh)
            call assert_true(st == 0 .and. live, device_name(devs(i))//': and so does the next '//&
                &'checked upload')
            call held%kill()
            call fresh%kill()
            call c%kill()
        end do
        call mlx_set_default_device(original)
    end subroutine test_checked_upload_refused

    ! the initial thread builds, evaluates and releases inside a parallel region, and inside a region it opens there,
    ! while the team's other thread works on host data: the bytes of the same graph built outside, no handle left
    subroutine test_initial_thread_in_region
        !$ use omp_lib, only: omp_get_thread_num, omp_get_num_threads
        integer, allocatable :: devs(:)
        real(real32)         :: x(64), y0(64), y1(64), y2(64), host(2)
        type(mlx_array)      :: a, b
        integer              :: i, k, ithr, nteam, live0, st(3), original
        write(*,'(A)') 'test_initial_thread_in_region'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        original = mlx_default_device()
        x = [(real(k, real32) / 8.0_real32, k = 1, size(x))]
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            live0 = mlx_live_count()
            a = mlx_from(x)
            b = a * a + a
            call mlx_to(y0, b, status=st(1))
            call a%kill()
            call b%kill()
            host  = 0.0_real32
            nteam = 1
            y1   = 0.0_real32
            y2   = 0.0_real32
            !$omp parallel num_threads(2) default(shared) private(ithr)
            ithr = 0
            !$ ithr = omp_get_thread_num()
            if( ithr == 0 )then
                !$ nteam = omp_get_num_threads()
                a = mlx_from(x)
                b = a * a + a
                call mlx_to(y1, b, status=st(2))
                !$omp parallel num_threads(1) default(shared)
                b = a * a + a
                call mlx_to(y2, b, status=st(3))
                !$omp end parallel
                call a%kill()
                call b%kill()
            endif
            host(ithr + 1) = sum(x)
            !$omp end parallel
            call assert_true(all(st == 0), 'the copies out succeed on '//device_name(devs(i)))
            call assert_true(all(bits_equal(y1, y0)), 'the initial thread inside a parallel region gives the bytes of '//&
                &'the graph built outside on '//device_name(devs(i)))
            call assert_true(all(bits_equal(y2, y0)), 'and so inside a region it opens there on '//device_name(devs(i)))
            call assert_int(live0, mlx_live_count(), 'no handle is left by the region on '//device_name(devs(i)))
            call assert_true(all(bits_equal(host(:nteam), sum(x))), 'the team worked on host data beside it')
        end do
        call mlx_set_default_device(original)
    end subroutine test_initial_thread_in_region

    ! a checked procedure reports a failure through its status and records the message
    subroutine test_checked_status
        integer, allocatable      :: devs(:)
        real(real32), allocatable :: x(:), y(:)
        type(mlx_array)           :: a
        integer                   :: st, k
        write(*,'(A)') 'test_checked_status'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        allocate(x(6), y(5))
        x = 1.0_real32
        a = mlx_from(x)
        call mlx_to(y, a, status=st)
        call assert_true(st /= 0, 'copying 6 elements into 5 returns a non-zero status')
        call assert_true(index(mlx_last_error(), 'differ in size') > 0, 'the message says the sizes differ')
        call assert_int(MLX_ERROR_CLASSES%argument, mlx_last_error_class(), 'a refused operand is of class argument')
        deallocate(y)
        allocate(y(6))
        call mlx_to(y, a, status=st)
        call assert_int(0, st, 'the copy of 6 elements into 6 succeeds')
        k = mlx_last_error_class()
        call assert_true(index(mlx_last_error(), 'differ in size') > 0 .and. k == MLX_ERROR_CLASSES%argument, &
            &'a success keeps the last failure''s message and class')
    end subroutine test_checked_status

    ! on a CUDA build with a card, an evaluation the card cannot hold (1 TiB of float32) returns a status, the CUDA
    ! runtime's message and the class memory, and the device stays usable; Metal's limit is the recovery gate's
    subroutine test_cuda_out_of_memory
        integer, allocatable :: devs(:)
        type(mlx_array)      :: big
        real(real32)         :: probe(2)
        integer              :: st, original
        write(*,'(A)') 'test_cuda_out_of_memory'
        call test_devices(devs)
        if( .not. mlx_cuda_is_available() .or. .not. any(devs == MLX_DEVICES%gpu) ) return
        original = mlx_default_device()
        call mlx_set_default_device(MLX_DEVICES%gpu)
        big = mlx_zeros([2**19, 2**19])
        call mlx_eval(big, status=st)
        call assert_true(st /= 0, 'gpu: an evaluation of 1 TiB returns a status')
        call assert_true(index(mlx_last_error(), 'out of memory') > 0, 'gpu: the message is the CUDA runtime''s: '// &
            &mlx_last_error())
        call assert_int(MLX_ERROR_CLASSES%memory, mlx_last_error_class(), 'gpu: and its class is memory')
        call big%kill()
        call mlx_to(probe, mlx_from([1._real32, 2._real32]) + 2._real32, status=st)
        call assert_true(st == 0 .and. all(abs(probe - [3._real32, 4._real32]) <= epsilon(1._real32)), &
            &'gpu: MLX and the library stay usable')
        call mlx_set_default_device(original)
    end subroutine test_cuda_out_of_memory

    ! the recovery gate of the fast gate: the failing evaluation is refused before its output is allocated, and
    ! the same graph at 1 GiB then evaluates
    subroutine test_recovery
        write(*,'(A)') 'test_recovery'
        call recovery_gate(half_batch=.false.)
    end subroutine test_recovery

    ! the recovery gate with the evaluation after the failure at half the failing batch (half the maximum buffer)
    subroutine test_recovery_half
        write(*,'(A)') 'test_recovery_half'
        call recovery_gate(half_batch=.true.)
    end subroutine test_recovery_half

    ! an evaluation needing one buffer beyond the device's maximum returns a status whose message names the
    ! allocation; the same graph at a batch that fits then evaluates (half the failing batch, or 1 GiB); the
    ! live count and active memory return to where they were. The maximum is the Metal allocator's, which serves
    ! both devices: a CPU-only MLX allocates on the heap, so the gate is a GPU-only check there
    subroutine recovery_gate( half_batch )
        logical, intent(in) :: half_batch
        integer, allocatable          :: devs(:)
        real(real32), allocatable     :: x(:,:), xb(:,:), probe(:)
        character(len=:), allocatable :: msg
        character(len=64)             :: fits
        type(mlx_array)               :: a, b, c
        integer(int64)                :: maxbuf, mem0
        integer                       :: i, nfull, nok, live0, st, original
        call test_devices(devs)
        if( size(devs) == 0 ) return
        if( .not. metal_check_runs('the recovery gate (the maximum buffer of the Metal allocator)') ) return
        maxbuf = mlx_device_info_size(MLX_DEVICES%gpu, 'max_buffer_length')
        if( maxbuf <= 0_int64 )then
            write(*,'(A)') '    SKIP: the device reports no maximum buffer length'
            return
        endif
        nfull = int(maxbuf / (4_int64 * ROW)) + 1
        if( half_batch )then
            nok = (nfull + 1) / 2
        else
            nok = min(SMALL_ROWS, (nfull + 1) / 2)
        endif
        write(fits,'(I0,A)') nok, ' rows of 4 MiB'
        write(*,'(A,I0,A,I0,A,I0,A)') '    max_buffer_length ', maxbuf, ' B: batches of ', nfull, ' and ', nok, &
            &' rows of 4 MiB'
        original = mlx_default_device()
        allocate(x(ROW, 1), probe(2))
        x = 1.0_real32
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            call mlx_synchronize()
            call mlx_clear_cache()
            live0 = mlx_live_count()
            mem0  = mlx_active_memory()
            a = mlx_from(x)
            allocate(xb(1, nfull))
            xb = 2.0_real32
            b = mlx_from(xb)
            c = a + b
            call mlx_eval(c, status=st)
            call assert_true(st /= 0, device_name(devs(i))//': a buffer beyond the maximum returns a status')
            msg = mlx_last_error()
            write(*,'(A)') '    '//device_name(devs(i))//': '//msg
            call assert_true(index(msg, 'allocate') > 0 .and. index(msg, 'maximum') > 0, &
                &device_name(devs(i))//': the message names the allocation and the maximum')
            call assert_int(MLX_ERROR_CLASSES%memory, mlx_last_error_class(), device_name(devs(i))//': and its '//&
                &'class is memory')
            deallocate(xb)
            allocate(xb(1, nok))
            xb = 2.0_real32
            b = mlx_from(xb)
            c = a + b
            call mlx_eval(c, status=st)
            call assert_int(0, st, device_name(devs(i))//': the same graph at '//trim(fits)//' evaluates')
            call c%kill()
            c = mlx_from(x(1:2, 1)) + 2.0_real32
            call mlx_to(probe, c, status=st)
            call assert_true(st == 0 .and. all(abs(probe - 3.0_real32) <= epsilon(1.0_real32)), &
                &device_name(devs(i))//': MLX and the library stay usable')
            call a%kill()
            call b%kill()
            call c%kill()
            deallocate(xb)
            call mlx_synchronize()
            call mlx_clear_cache()
            call assert_int(live0, mlx_live_count(), device_name(devs(i))//': the live count returns')
            call assert_true(mlx_active_memory() == mem0, device_name(devs(i))//': the active memory returns')
        end do
        call mlx_set_default_device(original)
    end subroutine recovery_gate

    ! the examples of the reference for the class of an error, each followed by the assertions that hold it
    subroutine test_examples
        integer, allocatable          :: devs(:)
        type(mlx_array)               :: a
        real(real32)                  :: y(5)
        character(len=:), allocatable :: what
        integer                       :: st, k
        write(*,'(A)') 'test_examples'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        a = mlx_from([1._real32, 2._real32, 3._real32, 4._real32, 5._real32, 6._real32])
        !@example mlx_last_error_class
        ! a refused copy (six elements into five) returns a status; the class says what kind of failure it was
        call mlx_to(y, a, status=st)
        if( st /= 0 ) k = mlx_last_error_class()
        ! k is MLX_ERROR_CLASSES%argument, and mlx_last_error() holds the message
        !@endexample
        call assert_true(st /= 0 .and. k == MLX_ERROR_CLASSES%argument, 'the example of mlx_last_error_class')
        !@example MLX_ERROR_CLASSES
        ! a program's reaction to the kind of the last failure
        select case( mlx_last_error_class() )
            case( MLX_ERROR_CLASSES%memory )
                what = 'make the batch smaller'
            case( MLX_ERROR_CLASSES%argument )
                what = 'fix the call'
            case( MLX_ERROR_CLASSES%file )
                what = 'check the path'
            case default
                what = 'report it'
        end select
        !@endexample
        call assert_true(what == 'fix the call', 'the example of MLX_ERROR_CLASSES')
    end subroutine test_examples

end module mlxf_error_tester
