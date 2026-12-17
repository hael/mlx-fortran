!@descr: errors: the mlx-c error handler, the hard-error stop, checked statuses, the last error and the one-thread guard
! Operators and functions stop on an error MLX reports while building a graph (a program error); checked
! procedures (evaluation, data movement) return a status when the caller passes one. Every stop the library
! makes is error stop MLXF_HARD_ERROR_STATUS, so that a test can tell it from a runtime failure.
module mlxf_error
use, intrinsic :: iso_c_binding,   only: c_char, c_int, c_ptr, c_funloc, c_null_ptr, c_null_funptr
use, intrinsic :: iso_fortran_env, only: error_unit
use mlxf_c_error,                  only: mlxc_set_error_handler
use mlxf_defs,                     only: MLXF_HARD_ERROR_STATUS, MLX_ERROR_CLASSES
use mlxf_libc,                     only: c_string_copy
implicit none

public :: mlx_last_error, mlx_last_error_class, mlxf_fail, mlxf_check, mlxf_report, mlxf_install_error_handler
public :: mlxf_guard_thread
private

! fragments of MLX's messages that give an error a class of its own (MLX 0.32.4's allocators, and mlx-c 0.8.0's
! closures, which raise it when a Fortran callback returned a failure); any other message of MLX's is of class mlx.
! The CUDA allocator reports the runtime's own failure as "<call> failed: out of memory" (cudaMallocAsync,
! cudaMalloc, cudaMallocManaged, cudaMallocHost), and its pool's refusal as "[malloc] Unable to allocate"
integer, parameter :: NFRAGMENTS = 4

character(len=32), parameter :: FRAGMENTS(NFRAGMENTS) = [character(len=32) :: '[metal::malloc]', &
    &'[malloc] Unable to allocate', 'failed: out of memory', 'returned a non-zero value']

integer, parameter :: FRAGMENT_CLASSES(NFRAGMENTS) = [MLX_ERROR_CLASSES%memory, MLX_ERROR_CLASSES%memory, &
    &MLX_ERROR_CLASSES%memory, MLX_ERROR_CLASSES%callback]

! the last error MLX or the library reported: its message and its class
type :: last_error_record
    character(len=:), allocatable :: message
    integer                       :: err_class = MLX_ERROR_CLASSES%none
end type last_error_record

! process-global like MLX's own state
type(last_error_record) :: last

contains

    ! the message of the last error MLX or the library reported (empty if none)
    function mlx_last_error() result(msg)
        character(len=:), allocatable :: msg
        call mlxf_guard_thread('mlx_last_error')
        msg = last_or_empty()
    end function mlx_last_error

    ! the class (a member of MLX_ERROR_CLASSES) of the error mlx_last_error describes; MLX_ERROR_CLASSES%none if none
    integer function mlx_last_error_class()
        call mlxf_guard_thread('mlx_last_error_class')
        mlx_last_error_class = last%err_class
    end function mlx_last_error_class

    function last_or_empty() result(msg)
        character(len=:), allocatable :: msg
        if( allocated(last%message) )then
            msg = last%message
        else
            msg = ''
        endif
    end function last_or_empty

    ! installs the handler that records MLX's messages instead of printing them and exiting
    subroutine mlxf_install_error_handler()
        call mlxc_set_error_handler(c_funloc(record_mlx_error), c_null_ptr, c_null_funptr)
    end subroutine mlxf_install_error_handler

    ! called by mlx-c from C++: records the message and its class and returns, never stops
    subroutine record_mlx_error( msg, data ) bind(c)
        type(c_ptr), value :: msg, data
        integer :: k
        last%message = c_string_copy(msg)
        last%err_class   = MLX_ERROR_CLASSES%mlx
        do k = 1, NFRAGMENTS
            if( index(last%message, trim(FRAGMENTS(k))) > 0 )then
                last%err_class = FRAGMENT_CLASSES(k)
                exit
            endif
        end do
    end subroutine record_mlx_error

    ! stops with the library's hard-error status: mlxf: <procedure>: <message>. One thread stops the process: when
    ! several threads of a parallel region arrive at once (the one-thread guard), the others wait at the critical
    ! section while the first one exits. A C library whose exit is not safe for concurrent callers otherwise lets
    ! the exit handlers of the loaded libraries meet, and the process ends on a signal instead of this status
    subroutine mlxf_fail( proc, msg )
        character(len=*), intent(in) :: proc, msg
        !$omp critical (mlxf_hard_stop)
        write(error_unit,'(a)') 'mlxf: '//proc//': '//msg
        flush(error_unit)
        error stop MLXF_HARD_ERROR_STATUS, quiet = .true.
        !$omp end critical (mlxf_hard_stop)
    end subroutine mlxf_fail

    ! an mlx-c status: 0 passes; otherwise the status is returned when the caller asked for it, else a stop
    subroutine mlxf_check( ierr, proc, status )
        integer(c_int),    intent(in)  :: ierr
        character(len=*),  intent(in)  :: proc
        integer, optional, intent(out) :: status
        if( present(status) ) status = int(ierr)
        if( ierr == 0 .or. present(status) ) return
        call mlxf_fail(proc, last_or_empty())
    end subroutine mlxf_check

    ! a failure the library finds itself in a checked procedure: recorded as the last error with its class (a member
    ! of MLX_ERROR_CLASSES), then as mlxf_check
    subroutine mlxf_report( proc, msg, err_class, status )
        character(len=*),  intent(in)  :: proc, msg
        integer,           intent(in)  :: err_class
        integer, optional, intent(out) :: status
        last%message = proc//': '//msg
        last%err_class   = err_class
        if( present(status) )then
            status = 1
            return
        endif
        call mlxf_fail(proc, msg)
    end subroutine mlxf_report

    ! graphs are built and evaluated from one thread, the program's initial thread: refuse a call from any other
    ! thread of an OpenMP team. Inside parallel regions the initial thread is thread 0 of every enclosing level
    subroutine mlxf_guard_thread( proc )
        !$ use omp_lib, only: omp_get_level, omp_get_ancestor_thread_num
        character(len=*), intent(in) :: proc
        !$ integer :: lev
        !$ do lev = 1, omp_get_level()
        !$     if( omp_get_ancestor_thread_num(lev) /= 0 ) call mlxf_fail(proc, 'called inside an OpenMP parallel '//&
        !$         &'region from a thread other than the initial thread; graphs are built and evaluated from one thread')
        !$ end do
    end subroutine mlxf_guard_thread

end module mlxf_error
