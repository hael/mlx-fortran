!@descr: MLX's cache of compiled CUDA kernels on disk: the directory a caller names before the library's first operation, and the one in effect
! On CUDA, MLX compiles the source of a custom kernel in every process that evaluates it, a second or more a
! kernel. With a directory named by its variable MLX_PTX_CACHE_DIR it keeps each compiled kernel there, and a
! later process loads it instead of compiling. MLX reads the variable once, when it builds its first kernel, and
! has no other setting for it: mlx_set_kernel_cache_dir gives the variable its value, so it is called before
! anything else of the library. A directory the environment already names is the user's and is kept.
! An entry of the cache is code the GPU runs. The directory named here is made for the user alone where it is
! missing, and is refused when it is a link, belongs to another user or can be written by others.
! The entries are written by an MLX built by scripts/build_mlx_deps.sh; another CUDA build of MLX reads the
! directory and writes no custom kernel to it. Metal compiles a kernel in milliseconds and caches nothing: on
! Metal, and on a CPU-only MLX, the call does nothing and no directory is in effect.
module mlxf_kernel_cache
use, intrinsic :: iso_c_binding, only: c_bool, c_int, c_int16_t, c_null_char
use mlxf_c_cuda,                 only: mlxc_cuda_is_available
use mlxf_defs,                   only: MLX_ERROR_CLASSES, mlxf_file_info
use mlxf_libc,                   only: c_file_info, c_geteuid, c_mkdir, c_setenv
use mlxf_error,                  only: mlxf_guard_thread, mlxf_report, mlxf_install_error_handler
use mlxf_device,                 only: mlxf_initialised
implicit none

public :: mlx_set_kernel_cache_dir, mlx_kernel_cache_dir
private

! MLX's variable: the directory of its cache of compiled kernels
character(len=*), parameter :: CACHE_VARIABLE = 'MLX_PTX_CACHE_DIR'

contains

    ! names dir, an absolute path, as the directory of MLX's kernel cache. Refused, with the reason as the last
    ! error: after any other call of the library that initialised it; a relative path; a directory that cannot be
    ! made, is a link, is another user's or is writable by others. A directory the environment names is kept, and
    ! on an MLX without CUDA nothing is done: both are status 0. With status the call never stops
    subroutine mlx_set_kernel_cache_dir( dir, status )
        character(len=*),  intent(in)  :: dir
        integer, optional, intent(out) :: status
        character(len=*), parameter   :: PROC = 'mlx_set_kernel_cache_dir'
        character(len=:), allocatable :: path, why
        integer :: n
        call mlxf_guard_thread(PROC)
        if( present(status) ) status = 0
        if( .not. cuda_mlx() ) return
        if( mlxf_initialised() )then
            call mlxf_report(PROC, 'the library has been used in this process, and MLX reads the directory of its '//&
                &'kernel cache once: name it before any other call', MLX_ERROR_CLASSES%argument, status)
            return
        endif
        if( len(environment_dir()) > 0 ) return
        n = len_trim(dir)
        do while( n > 1 )
            if( dir(n:n) /= '/' ) exit
            n = n - 1
        end do
        path = dir(1:n)
        if( index(path, '/') /= 1 )then
            call mlxf_report(PROC, 'the directory of the kernel cache is named by an absolute path, and this is '//&
                &'not one: '//path, MLX_ERROR_CLASSES%argument, status)
            return
        endif
        call make_private_dir(path, why)
        if( len(why) > 0 )then
            call mlxf_report(PROC, why//': '//path, MLX_ERROR_CLASSES%file, status)
            return
        endif
        if( c_setenv(CACHE_VARIABLE//c_null_char, path//c_null_char, 1_c_int) /= 0 ) &
            call mlxf_report(PROC, 'the variable '//CACHE_VARIABLE//' could not be set in the environment of the '//&
                &'process', MLX_ERROR_CLASSES%memory, status)
    end subroutine mlx_set_kernel_cache_dir

    ! the directory of MLX's kernel cache in effect for a kernel built from now on: the one the environment or
    ! mlx_set_kernel_cache_dir named; empty when none is named, and on an MLX without CUDA
    function mlx_kernel_cache_dir() result(dir)
        character(len=:), allocatable :: dir
        call mlxf_guard_thread('mlx_kernel_cache_dir')
        dir = ''
        if( cuda_mlx() ) dir = environment_dir()
    end function mlx_kernel_cache_dir

    ! whether the MLX loaded is a CUDA build: a constant of its build, asked without initialising the library.
    ! The error handler first, so that a failure of the question is a status and not MLX's exit
    logical function cuda_mlx()
        logical(c_bool) :: flag
        call mlxf_install_error_handler()
        flag     = .false.
        cuda_mlx = mlxc_cuda_is_available(flag) == 0
        if( cuda_mlx ) cuda_mlx = flag
    end function cuda_mlx

    ! what MLX's variable holds in the environment of the process; empty when it is unset or empty
    function environment_dir() result(dir)
        character(len=:), allocatable :: dir
        integer :: n, st
        dir = ''
        call get_environment_variable(CACHE_VARIABLE, length=n, status=st)
        if( st /= 0 .or. n == 0 ) return
        deallocate(dir)
        allocate(character(len=n) :: dir)
        call get_environment_variable(CACHE_VARIABLE, value=dir, status=st)
        if( st /= 0 ) dir = ''
    end function environment_dir

    ! makes the components of the absolute path that are missing, each for the user alone, then holds its last
    ! component to what a private directory is: a directory and not a link to one, the effective user's, and
    ! writable by neither its group nor others. why says what is not so, and is empty when all is. A component
    ! that cannot be made shows at the last one, which then does not exist
    subroutine make_private_dir( path, why )
        character(len=*),              intent(in)  :: path
        character(len=:), allocatable, intent(out) :: why
        type(mlxf_file_info) :: info
        integer(c_int)       :: ierr
        integer              :: k
        why = ''
        do k = 2, len(path)
            if( path(k:k) == '/' ) cycle
            if( k < len(path) )then
                if( path(k+1:k+1) /= '/' ) cycle
            endif
            info = c_file_info(path(1:k))
            if( .not. info%exists ) ierr = c_mkdir(path(1:k)//c_null_char, int(o'700', c_int16_t))
        end do
        info = c_file_info(path)
        if( .not. info%exists )then
            why = 'the directory of the kernel cache could not be made'
        else if( info%link )then
            why = 'the directory of the kernel cache is a symbolic link; name the directory it points to'
        else if( .not. info%directory )then
            why = 'the path of the kernel cache exists and is not a directory'
        else if( info%uid /= int(c_geteuid()) )then
            why = 'the directory of the kernel cache belongs to another user, and its entries are code the GPU runs'
        else if( iand(info%mode, int(o'022')) /= 0 )then
            why = 'the directory of the kernel cache can be written by other users (its mode lets the group or '//&
                &'others write), and its entries are code the GPU runs'
        endif
    end subroutine make_private_dir

end module mlxf_kernel_cache
