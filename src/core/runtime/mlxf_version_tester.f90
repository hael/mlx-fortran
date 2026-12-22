!@descr: tests of mlxf_version: the toolchain links mlx-c and the MLX it loads is one mlx-c 0.8 supports
module mlxf_version_tester
use mlxf_version,    only: mlxf_version_string, mlxf_build_description, mlx_runtime_version, mlxf_runtime_description
use mlxf_device,     only: mlxf_version_mismatch
use mlxf_test_utils, only: assert_true
implicit none
#include "mlxf_c_features.inc"
private

public :: run_all_version_tests

! mlx-c 0.8.0 pins MLX v0.32.4 (FetchContent_Declare in its CMakeLists.txt); a later MLX also serves it
integer, parameter :: MLX_FLOOR(3) = [0, 32, 4]

contains

    subroutine run_all_version_tests
        write(*,'(A)') '**** running all version tests ****'
        call test_runtime_version
        call test_build_description
        call test_runtime_description
        call test_version_comparison
    end subroutine run_all_version_tests

    subroutine test_runtime_version
        character(len=:), allocatable :: v
        integer :: triple(3)
        logical :: ok
        write(*,'(A)') 'test_runtime_version'
        v = mlx_runtime_version()
        write(*,'(A)') '    MLX runtime version: '//v
        call parse_version(v, triple, ok)
        call assert_true(ok, 'mlx_version returns major.minor.patch')
        if( ok ) call assert_true(version_at_least(triple, MLX_FLOOR), &
            &'the MLX loaded at run time is v0.32.4 or later, as mlx-c 0.8.0 needs')
    end subroutine test_runtime_version

    subroutine test_build_description
        character(len=:), allocatable :: d
        write(*,'(A)') 'test_build_description'
        d = mlxf_build_description()
        write(*,'(A)') '    '//d
        call assert_true(index(d, 'mlx-fortran '//mlxf_version_string()//' (') == 1, &
            &'the build description starts with the release')
        call assert_true(index(d, 'mlx-c ') > 0, 'the build description names the mlx-c it was configured with')
        call assert_true(index(d, ', MLX '//mlx_runtime_version()//')') > 0, &
            &'the build description names the MLX it was built against, the one this process runs on')
        call assert_true(source_item_ok(d(index(d, ')', back=.true.) + 1:)), &
            &'the build description ends with the commit of its source, or says that none was recorded')
    end subroutine test_build_description

    ! the last item of the build description: ", commit <12 hexadecimal digits>", the same followed by
    ! " with uncommitted edits", or ", no commit recorded"
    logical function source_item_ok( item )
        character(len=*), intent(in) :: item
        character(len=*), parameter :: HEAD = ', commit ', EDITED = ' with uncommitted edits'
        integer,          parameter :: NDIGITS = 12
        integer :: last
        source_item_ok = item == ', no commit recorded'
        if( source_item_ok ) return
        last = len(HEAD) + NDIGITS
        if( len(item) < last ) return
        if( item(:len(HEAD)) /= HEAD ) return
        if( verify(item(len(HEAD) + 1:last), '0123456789abcdef') /= 0 ) return
        source_item_ok = len(item) == last
        if( len(item) > last ) source_item_ok = item(last + 1:) == EDITED
    end function source_item_ok

    subroutine test_runtime_description
        character(len=:), allocatable :: d
        write(*,'(A)') 'test_runtime_description'
        d = mlxf_runtime_description()
        call assert_true(d == mlxf_runtime_description(), 'the backend queries can be repeated')
#if MLXF_HAS_CUDA_ARCH_LIST
        call assert_true(index(d, '; CUDA targets [') > 0, 'the compiled CUDA targets form a list')
#else
        call assert_true(index(d, '; CUDA targets unknown;') > 0, 'an absent target query is distinct from an empty list')
#endif
#if MLXF_HAS_METAL_NAX
        if( index(d, '; GPU architecture none;') > 0 )then
            call assert_true(index(d, '; Metal NAX unknown;') > 0, 'no Metal probe without a GPU')
        endif
#else
        call assert_true(index(d, '; Metal NAX unknown;') > 0, 'an absent NAX query is distinct from false')
#endif
        write(*,'(A)') '    '//d
        call assert_true(index(d, 'MLX '//mlx_runtime_version()//';') == 1, &
            &'the runtime description starts with the MLX version loaded')
        call assert_true(index(d, 'MLX_ENABLE_TF32=') > 0, 'the runtime description reports MLX_ENABLE_TF32')
        call assert_true(index(d, 'MLX_PTX_CACHE_DIR=') > index(d, 'MLX_ENABLE_TF32='), &
            &'the runtime description reports MLX_PTX_CACHE_DIR, the directory of the kernel cache, last')
        call assert_true(index(d, 'default device ') > 0 .and. index(d, 'GPU architecture ') > 0, &
            &'the runtime description names the default device and the GPU architecture')
    end subroutine test_runtime_description

    ! the comparison the library's first entry makes: no message for equal versions, the stop's message for
    ! versions a patch, a minor version or a suffix apart (compared as text)
    subroutine test_version_comparison
        character(len=*), parameter :: ADVICE = '; rebuild mlx-fortran against the MLX in use'
        write(*,'(A)') 'test_version_comparison'
        call assert_true(len(mlxf_version_mismatch('0.32.4', '0.32.4')) == 0, 'equal versions give no message')
        call assert_true(mlxf_version_mismatch('0.32.4', '0.32.5') == 'built against MLX 0.32.4, running on MLX 0.32.5'//&
            &ADVICE, 'versions a patch apart give the message naming both')
        call assert_true(mlxf_version_mismatch('0.32.4', '0.33.0') == 'built against MLX 0.32.4, running on MLX 0.33.0'//&
            &ADVICE, 'versions a minor version apart give the message naming both')
        call assert_true(mlxf_version_mismatch('0.32.4', '0.32.4.dev20261120+bd2d1fb4') == &
            &'built against MLX 0.32.4, running on MLX 0.32.4.dev20261120+bd2d1fb4'//ADVICE, &
            &'versions a suffix apart give the message naming both')
        call assert_true(len(mlxf_version_mismatch('0.32.4', '0.32.4 ')) > 0, &
            &'a trailing blank makes another version: the comparison is of the text, not of blank-padded strings')
    end subroutine test_version_comparison

    ! the leading major.minor.patch of a version string ("0.32.5.dev20261120+bd2d1fb4" gives 0 32 5)
    subroutine parse_version( v, triple, ok )
        character(len=*), intent(in)  :: v
        integer,          intent(out) :: triple(3)
        logical,          intent(out) :: ok
        integer :: ipart, i, ndigits
        triple  = 0
        ipart   = 1
        ndigits = 0
        ok      = .false.
        do i = 1, len(v)
            if( v(i:i) >= '0' .and. v(i:i) <= '9' )then
                triple(ipart) = 10 * triple(ipart) + (ichar(v(i:i)) - ichar('0'))
                ndigits = ndigits + 1
            else if( v(i:i) == '.' .and. ndigits > 0 .and. ipart < 3 )then
                ipart   = ipart + 1
                ndigits = 0
            else
                exit
            endif
        end do
        ok = ipart == 3 .and. ndigits > 0
    end subroutine parse_version

    logical function version_at_least( v, floor )
        integer, intent(in) :: v(3), floor(3)
        integer :: i
        version_at_least = .true.
        do i = 1, 3
            if( v(i) /= floor(i) )then
                version_at_least = v(i) > floor(i)
                return
            endif
        end do
    end function version_at_least

end module mlxf_version_tester
