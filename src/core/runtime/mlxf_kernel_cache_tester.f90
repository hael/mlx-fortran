!@descr: the members of the kernel-cache check: two kernels of one name whose results a driver compares, and the refusals of mlx_set_kernel_cache_dir
! Each sub-suite is one process of scripts/check_kernel_cache.py, which names the cache directory in the member's
! environment, or leaves it unnamed, and judges what the directory holds afterwards. The members run only by name:
! mlx_set_kernel_cache_dir acts only as the first call of the library in a process.
! The two kernels have one name and one signature and differ in their arithmetic, so that the compiled code of
! one, put in the place of the other's cache entry, shows in the result. A member prints its result and its
! Fortran reference as hexadecimal words on the lines "KERNEL_CACHE RESULT" and "KERNEL_CACHE ORACLE"; which of
! the two references the result must equal is the driver's to say.
module mlxf_kernel_cache_tester
use, intrinsic :: iso_c_binding,   only: c_int, c_int16_t, c_null_char
use, intrinsic :: iso_fortran_env, only: real32, int32
use mlxf_defs,       only: mlxf_file_info
use mlxf_libc,       only: c_file_info, c_mkdir, c_chmod, c_symlink, c_geteuid
use mlxf,            only: mlx_array, mlx_custom_kernel, mlx_custom_kernel_spec, mlx_from, mlx_to, mlx_last_error, &
                           mlx_last_error_class, mlx_cuda_is_available, mlx_set_kernel_cache_dir, mlx_kernel_cache_dir, &
                           MLX_ERROR_CLASSES
use mlxf_test_utils, only: assert_true, assert_int, gpu_check_runs
implicit none
private
public :: run_all_kernel_cache_k_tests, run_all_kernel_cache_k2_tests, run_all_kernel_cache_call_tests, &
    &run_all_kernel_cache_env_tests

character(len=*), parameter :: NL        = new_line('a')
! the elements of the kernels' input
integer,          parameter :: NPROBE    = 64
! the file in a member's working directory from which it reads that directory's absolute path (the driver's)
character(len=*), parameter :: BASE_FILE = 'kernel_cache_base.txt'
integer,          parameter :: BASE_MAX  = 4096

contains

    ! the first kernel: twice each element, plus one
    subroutine run_all_kernel_cache_k_tests
        write(*,'(a)') '**** running the kernel-cache member K ****'
        call run_probe(2, 1)
    end subroutine run_all_kernel_cache_k_tests

    ! the second kernel, of the same name and signature: three times each element, plus two
    subroutine run_all_kernel_cache_k2_tests
        write(*,'(a)') '**** running the kernel-cache member K'' ****'
        call run_probe(3, 2)
    end subroutine run_all_kernel_cache_k2_tests

    ! the spec of the probe kernel that gives inp*factor + offset; its name does not depend on the two constants
    function probe_spec( factor, offset ) result(spec)
        integer, intent(in) :: factor, offset
        type(mlx_custom_kernel_spec) :: spec
        character(len=16)            :: f, o
        write(f, '(i0)') factor
        write(o, '(i0)') offset
        spec%name = 'mlxf_test_cache_probe'
        spec%input_names = ['inp']
        spec%output_names = ['out']
        spec%source = 'uint elem = thread_position_in_grid.x;'//NL//&
            &'out[elem] = inp[elem] * '//trim(f)//'.0f + '//trim(o)//'.0f;'
        spec%cuda_source = 'int elem = blockIdx.x * blockDim.x + threadIdx.x;'//NL//&
            &'if (elem >= inp_shape[0]) return;'//NL//&
            &'out[elem] = inp[elem] * '//trim(f)//'.0f + '//trim(o)//'.0f;'
        spec%grid = [NPROBE, 1, 1]
        spec%threadgroup = [NPROBE, 1, 1]
        spec%output_shapes = [NPROBE]
    end function probe_spec

    ! evaluates the probe kernel on the GPU and prints its result beside the Fortran reference; small integers,
    ! so both are exact
    subroutine run_probe( factor, offset )
        integer, intent(in) :: factor, offset
        type(mlx_custom_kernel)      :: k
        type(mlx_array)              :: a
        type(mlx_array), allocatable :: outputs(:)
        real(real32)                 :: x(NPROBE), y(NPROBE), oracle(NPROBE)
        integer                      :: i, st
        write(*,'(a)') 'test_probe_kernel'
        if( .not. gpu_check_runs('the kernel-cache probe') ) return
        do i = 1, NPROBE
            x(i) = real(i, real32)
            oracle(i) = x(i)*real(factor, real32) + real(offset, real32)
        end do
        k = mlx_custom_kernel(probe_spec(factor, offset))
        a = mlx_from(x)
        call k%apply([a], outputs, status=st)
        if( st /= 0 ) write(*,'(a)') mlx_last_error()
        call assert_int(0, st, 'the probe kernel applies with status zero')
        if( st /= 0 ) return
        y = 0.0_real32
        call mlx_to(y, outputs(1), status=st)
        if( st /= 0 ) write(*,'(a)') mlx_last_error()
        call assert_int(0, st, 'the probe kernel evaluates with status zero')
        if( st /= 0 ) return
        write(*,'(a,*(z8.8))') 'KERNEL_CACHE RESULT ', transfer(y, 1_int32, NPROBE)
        write(*,'(a,*(z8.8))') 'KERNEL_CACHE ORACLE ', transfer(oracle, 1_int32, NPROBE)
    end subroutine run_probe

    ! the absolute path of the member's working directory, read from the file the driver left there
    function base_dir() result(base)
        character(len=:), allocatable :: base
        character(len=BASE_MAX)       :: line
        integer                       :: u, ios
        base = ''
        open(newunit=u, file=BASE_FILE, status='old', action='read', iostat=ios)
        if( ios /= 0 ) return
        read(u, '(a)', iostat=ios) line
        close(u)
        if( ios == 0 ) base = trim(line)
    end function base_dir

    ! the call as the first of the library in the process, with no directory named in the environment: its
    ! refusals, the directory it makes, and its refusal once the library has been used. On an MLX without CUDA
    ! every call is accepted and nothing is made or named. Then the probe kernel, whose cache entry the driver
    ! looks for in the directory named
    subroutine run_all_kernel_cache_call_tests
        character(len=:), allocatable :: base, made, before, after, relative_error
        integer                       :: st_relative, st_link, st_open, st_file, st_foreign, st_made, st_late
        integer                       :: class_relative, class_link, k
        logical                       :: cuda
        write(*,'(a)') '**** running the kernel-cache call tests ****'
        write(*,'(a)') 'test_call_first'
        base = base_dir()
        call assert_true(index(base, '/') == 1, 'the driver left the absolute path of the working directory in '//BASE_FILE)
        if( index(base, '/') /= 1 ) return
        made = base//'/made/deeper/cache'
        k = int(c_mkdir(base//'/target'//c_null_char, int(o'700', c_int16_t)))
        k = int(c_symlink(base//'/target'//c_null_char, base//'/link'//c_null_char))
        k = int(c_mkdir(base//'/open'//c_null_char, int(o'700', c_int16_t)))
        k = int(c_chmod(base//'/open'//c_null_char, int(o'777', c_int16_t)))
        call write_file(base//'/file')
        call mlx_set_kernel_cache_dir('mlxf_relative/cache', status=st_relative)
        relative_error = mlx_last_error()
        class_relative = mlx_last_error_class()
        call mlx_set_kernel_cache_dir(base//'/link', status=st_link)
        class_link = mlx_last_error_class()
        call mlx_set_kernel_cache_dir(base//'/open', status=st_open)
        call mlx_set_kernel_cache_dir(base//'/file', status=st_file)
        st_foreign = 1
        if( c_geteuid() /= 0 ) call mlx_set_kernel_cache_dir('/', status=st_foreign)
        before = mlx_kernel_cache_dir()
        call mlx_set_kernel_cache_dir(made//'//', status=st_made)
        after = mlx_kernel_cache_dir()
        cuda = mlx_cuda_is_available()
        call mlx_set_kernel_cache_dir(base//'/late', status=st_late)
        call assert_int(0, len(before), 'no directory is in effect before one is named')
        call assert_int(0, st_made, 'an absolute path under a directory of the user''s is accepted')
        call assert_true(.not. exists(base//'/late'), 'a call after the library was used makes no directory')
        if( .not. cuda )then
            call assert_true(all([st_relative, st_link, st_open, st_file, st_late] == 0), &
                &'on an MLX without CUDA every call is accepted')
            call assert_int(0, len(after), 'on an MLX without CUDA no directory is in effect')
            call assert_true(.not. exists(base//'/made'), 'on an MLX without CUDA no directory is made')
            return
        endif
        call assert_true(st_relative /= 0, 'a relative path is refused')
        call assert_int(MLX_ERROR_CLASSES%argument, class_relative, 'a relative path is an error of the argument')
        call assert_true(index(relative_error, 'mlx_set_kernel_cache_dir: ') == 1, 'the refusal names the procedure')
        call assert_true(st_link /= 0, 'a symbolic link to a directory is refused')
        call assert_int(MLX_ERROR_CLASSES%file, class_link, 'a link is an error of the file')
        call assert_true(st_open /= 0, 'a directory that others can write is refused')
        call assert_true(st_file /= 0, 'a regular file is refused')
        call assert_true(st_foreign /= 0, 'a directory of another user is refused')
        call assert_true(after == made, 'the directory named is in effect, its trailing slashes dropped')
        call assert_true(private_dir(base//'/made'), 'the first missing component is made for the user alone')
        call assert_true(private_dir(base//'/made/deeper'), 'a missing component between is made for the user alone')
        call assert_true(private_dir(made), 'the directory itself is made for the user alone')
        call assert_true(st_late /= 0, 'a call after the library was used is refused')
        call assert_true(mlx_kernel_cache_dir() == made, 'a refused call leaves the directory in effect as it was')
        call run_probe(2, 1)
    end subroutine run_all_kernel_cache_call_tests

    ! the call with a directory named in the environment (the driver's, <working directory>/env): accepted, the
    ! environment's directory kept and the one named in the call not made
    subroutine run_all_kernel_cache_env_tests
        character(len=:), allocatable :: base, dir
        integer                       :: st
        logical                       :: cuda
        write(*,'(a)') '**** running the kernel-cache environment tests ****'
        write(*,'(a)') 'test_environment_kept'
        base = base_dir()
        call assert_true(index(base, '/') == 1, 'the driver left the absolute path of the working directory in '//BASE_FILE)
        if( index(base, '/') /= 1 ) return
        call mlx_set_kernel_cache_dir(base//'/other', status=st)
        dir  = mlx_kernel_cache_dir()
        cuda = mlx_cuda_is_available()
        call assert_int(0, st, 'the call is accepted when the environment names a directory')
        call assert_true(.not. exists(base//'/other'), 'the directory named in the call is not made')
        if( cuda )then
            call assert_true(dir == base//'/env', 'the directory the environment names stays in effect')
        else
            call assert_int(0, len(dir), 'on an MLX without CUDA no directory is in effect')
        endif
    end subroutine run_all_kernel_cache_env_tests

    logical function exists( path )
        character(len=*), intent(in) :: path
        type(mlxf_file_info) :: info
        info   = c_file_info(path)
        exists = info%exists
    end function exists

    ! a directory of the effective user's with mode 0700
    logical function private_dir( path )
        character(len=*), intent(in) :: path
        type(mlxf_file_info) :: info
        integer              :: euid
        info        = c_file_info(path)
        euid        = int(c_geteuid())
        private_dir = info%directory .and. info%mode == int(o'700') .and. info%uid == euid
    end function private_dir

    ! an empty regular file
    subroutine write_file( path )
        character(len=*), intent(in) :: path
        integer :: u, ios
        open(newunit=u, file=path, status='replace', action='write', iostat=ios)
        if( ios == 0 ) close(u)
    end subroutine write_file

end module mlxf_kernel_cache_tester
