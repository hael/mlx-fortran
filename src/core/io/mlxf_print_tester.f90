!@descr: tests of mlx_print: the text of every dtype at ranks 0 to 4 against the tester's own formatting of the host values, limits, views and refusals
module mlxf_print_tester
use, intrinsic :: iso_c_binding,   only: c_bool
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use mlxf,            only: mlx_array, mlx_from, mlx_astype, mlx_print, reshape, transpose, mlx_set_default_device, &
                           mlx_default_device, MLX_DEVICES, MLX_DTYPES, MLX_ERROR_CLASSES, mlx_last_error_class
use mlxf_test_utils, only: assert_true, assert_int, test_devices, device_name
implicit none
private

public :: run_all_print_tests

integer, parameter :: LINELEN = 1024, TEXTLEN = 64

! one expected print: the name, the dtype's name, the Fortran shape, each element's text in array element order,
! the limit
type :: print_case
    character(len=:),       allocatable :: name, dtype
    integer,                allocatable :: shp(:)
    character(len=TEXTLEN), allocatable :: texts(:)
    integer                             :: limit = 8
end type print_case

contains

    subroutine run_all_print_tests
        integer, allocatable :: devs(:)
        integer              :: i, original
        write(*,'(a)') '**** running all print tests ****'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        original = mlx_default_device()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            call test_examples
            call test_dtypes_and_ranks(devs(i))
            call test_written_form
            call test_unsigned64
            call test_empty_view_and_limits
            call test_refusals
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_print_tests

    ! every dtype (float64 on the CPU device only) at ranks 0 to 4, as the tester formats the host values
    subroutine test_dtypes_and_ranks( device )
        integer, intent(in) :: device
        character(len=9), parameter   :: NAMES(14) = [character(len=9) :: 'bool', 'int8', 'int16', 'int32', 'int64', &
            &'uint8', 'uint16', 'uint32', 'uint64', 'float16', 'bfloat16', 'float32', 'float64', 'complex64']
        integer,          allocatable :: shp(:)
        type(mlx_array)               :: a
        type(print_case)              :: c
        integer                       :: k, r
        logical                       :: same
        write(*,'(a)') 'test_dtypes_and_ranks'
        do k = 1, size(NAMES)
            if( trim(NAMES(k)) == 'float64' .and. device /= MLX_DEVICES%cpu ) cycle
            do r = 0, 4
                shp = rank_shape(r)
                call make_case(trim(NAMES(k)), shp, a, c)
                same = prints_as(a, c)
                call assert_true(same, 'mlx_print of '//trim(NAMES(k))//' at rank '//char(48+r)//' is the host '//&
                    &'values'' text, character for character')
            end do
        end do
    end subroutine test_dtypes_and_ranks

    ! the form written out in full for one array, so that the layout is held to text, not to a second formatter
    subroutine test_written_form
        type(mlx_array)        :: a
        character(len=LINELEN) :: got(12)
        integer                :: n
        write(*,'(a)') 'test_written_form'
        a = reshape(mlx_from([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]), [3, 2, 2])
        call print_lines(a, 'q', 2, got, n)
        call assert_int(9, n, 'a (3, 2, 2) array under a limit of 2 writes nine lines')
        call assert_true(got(1) == 'q: int32 (3, 2, 2)' .and. got(2) == '  (:, :, 1)' .and. got(3) == '     1  4' .and. &
            &got(4) == '     2  5' .and. got(5) == '    ... the first 2 of 3 rows' .and. got(6) == '  (:, :, 2)' .and. &
            &got(7) == '     7 10' .and. got(8) == '     8 11' .and. got(9) == '    ... the first 2 of 3 rows', &
            &'row i of matrix k is a(i, :, k), right-aligned to the widest value shown, and the rows left out are said')
        a = mlx_from([1.5_real32, -2._real32])
        call print_lines(a, 'v', 8, got, n)
        call assert_true(n == 3 .and. got(1) == 'v: float32 (2)' .and. got(2) == '   1.50000000E+00' .and. &
            &got(3) == '  -2.00000000E+00', 'a rank-1 array is one value a line, right-aligned')
    end subroutine test_written_form

    ! uint64 above 2**63 - 1 prints exactly: 2**63 and 2**64 - 1, made from int64's bits in the graph
    subroutine test_unsigned64
        type(mlx_array)        :: a
        character(len=LINELEN) :: got(8)
        integer                :: n
        write(*,'(a)') 'test_unsigned64'
        a = mlx_astype(mlx_from([-huge(1_int64) - 1_int64, -1_int64, 5_int64]), MLX_DTYPES%uint64)
        call print_lines(a, 'u', 8, got, n)
        call assert_true(n == 4 .and. got(1) == 'u: uint64 (3)' .and. got(2) == '   9223372036854775808' .and. &
            &got(3) == '  18446744073709551615' .and. got(4) == '                     5', 'uint64 2**63 and '//&
            &'2**64 - 1 print exactly')
    end subroutine test_unsigned64

    ! an array of no element writes its header; a strided view (a transpose) prints its own rows; an array beyond
    ! the limit in each dimension prints the first rows, columns and matrices and says what it left out
    subroutine test_empty_view_and_limits
        type(mlx_array)  :: a, t
        type(print_case) :: c
        real(real32)     :: x(3, 4), z(0, 3)
        integer          :: i
        write(*,'(a)') 'test_empty_view_and_limits'
        a = mlx_from(z)
        c%name  = 'e'
        c%dtype = 'float32'
        c%shp   = [0, 3]
        allocate(c%texts(0))
        call assert_true(prints_as(a, c), 'an array of no element writes its header alone')
        x = reshape([(real(i, real32) / 4._real32, i = 1, 12)], [3, 4])
        a = mlx_from(x)
        t = transpose(a)
        c%name  = 't'
        c%shp   = [4, 3]
        c%texts = real32_texts(reshape(transpose(x), [12]))
        call assert_true(prints_as(t, c), 'a strided view prints the transpose''s rows')
        call make_case('float32', [10, 9, 10], a, c)
        call assert_true(prints_as(a, c), 'beyond the limit of 8 in each dimension: the first 8 rows, columns and '//&
            &'matrices, and what was left out')
        c%limit = 3
        call assert_true(prints_as(a, c), 'and so under a limit of 3')
    end subroutine test_empty_view_and_limits

    ! an empty or a stale array, a unit that is not open and a limit below 1 return a status and their class
    subroutine test_refusals
        type(mlx_array)              :: a, never
        type(mlx_array), allocatable :: s
        integer                      :: st, u, k
        write(*,'(a)') 'test_refusals'
        call mlx_print(never, status=st)
        k = mlx_last_error_class()
        call assert_true(st /= 0 .and. k == MLX_ERROR_CLASSES%argument, 'an empty array is refused with a status')
        a = mlx_from([1._real32])
        allocate(s, source=a)
        call a%kill()
        call mlx_print(s, status=st)
        k = mlx_last_error_class()
        call assert_true(st /= 0 .and. k == MLX_ERROR_CLASSES%argument, 'a stale array is refused with a status')
        deallocate(s)
        a = mlx_from([1._real32])
        open(newunit=u, status='scratch')
        close(u)
        call mlx_print(a, unit=u, status=st)
        k = mlx_last_error_class()
        call assert_true(st /= 0 .and. k == MLX_ERROR_CLASSES%file, 'a unit that is not open is refused with a status')
        call mlx_print(a, limit=0, status=st)
        call assert_true(st /= 0, 'a limit below 1 is refused with a status')
    end subroutine test_refusals

    ! the shape of rank r used for every dtype
    function rank_shape( r ) result(shp)
        integer, intent(in) :: r
        integer, allocatable :: shp(:)
        select case( r )
            case( 0 )
                allocate(shp(0))
            case( 1 )
                shp = [5]
            case( 2 )
                shp = [3, 4]
            case( 3 )
                shp = [2, 3, 2]
            case default
                shp = [2, 2, 2, 3]
        end select
    end function rank_shape

    ! an array of the named dtype and shape, its values a pattern exact in that dtype, and the case that expects them
    subroutine make_case( dtype, shp, a, c )
        character(len=*), intent(in)    :: dtype
        integer,          intent(in)    :: shp(:)
        type(mlx_array),  intent(inout) :: a
        type(print_case), intent(inout) :: c
        type(mlx_array)              :: flat
        integer(int64),  allocatable :: iv(:)
        real(real32),    allocatable :: rv(:)
        real(real64),    allocatable :: dv(:)
        complex(real32), allocatable :: cv(:)
        logical(c_bool), allocatable :: lv(:)
        integer                      :: n, k
        n = product(shp)
        c%name  = 'x'
        c%dtype = dtype
        c%shp   = shp
        c%limit = 8
        if( allocated(c%texts) ) deallocate(c%texts)
        allocate(c%texts(n))
        select case( dtype )
            case( 'bool' )
                lv = [(logical(mod(k, 3) == 0, c_bool), k = 1, n)]
                flat = mlx_from(lv)
                do k = 1, n
                    c%texts(k) = merge('T', 'F', logical(lv(k)))
                end do
            case( 'float16', 'bfloat16', 'float32' )
                rv = [(real(k - 1, real32) * 0.25_real32 - 1.5_real32, k = 1, n)]
                flat = mlx_from(rv)
                if( dtype /= 'float32' ) flat = mlx_astype(flat, dtype_code(dtype))
                c%texts = real32_texts(rv)
            case( 'float64' )
                dv = [(real(k - 1, real64) / 3._real64 - 1.5_real64, k = 1, n)]
                flat = mlx_from(dv)
                do k = 1, n
                    write(c%texts(k), '(ES26.16E3)') dv(k)
                    c%texts(k) = adjustl(c%texts(k))
                end do
            case( 'complex64' )
                cv = [(cmplx(real(k, real32) * 0.5_real32, -real(k, real32) * 0.25_real32, real32), k = 1, n)]
                flat = mlx_from(cv)
                do k = 1, n
                    c%texts(k) = '('//trim(real32_text(real(cv(k))))//', '//trim(real32_text(aimag(cv(k))))//')'
                end do
            case default
                ! signed dtypes from -7 up, unsigned from 0 up, in steps of 3
                iv = [(int(3 * (k - 1), int64), k = 1, n)]
                if( dtype(1:1) == 'i' ) iv = iv - 7_int64
                flat = mlx_astype(mlx_from(iv), dtype_code(dtype))
                do k = 1, n
                    write(c%texts(k), '(I0)') iv(k)
                end do
        end select
        a = reshape(flat, shp)
    end subroutine make_case

    function real32_texts( x ) result(texts)
        real(real32), intent(in) :: x(:)
        character(len=TEXTLEN) :: texts(size(x))
        integer                :: k
        do k = 1, size(x)
            texts(k) = real32_text(x(k))
        end do
    end function real32_texts

    function real32_text( x ) result(text)
        real(real32), intent(in) :: x
        character(len=TEXTLEN) :: text
        write(text, '(ES16.8E2)') x
        text = adjustl(text)
    end function real32_text

    integer function dtype_code( name )
        character(len=*), intent(in) :: name
        select case( name )
            case( 'int8' )
                dtype_code = MLX_DTYPES%int8
            case( 'int16' )
                dtype_code = MLX_DTYPES%int16
            case( 'int32' )
                dtype_code = MLX_DTYPES%int32
            case( 'int64' )
                dtype_code = MLX_DTYPES%int64
            case( 'uint8' )
                dtype_code = MLX_DTYPES%uint8
            case( 'uint16' )
                dtype_code = MLX_DTYPES%uint16
            case( 'uint32' )
                dtype_code = MLX_DTYPES%uint32
            case( 'uint64' )
                dtype_code = MLX_DTYPES%uint64
            case( 'float16' )
                dtype_code = MLX_DTYPES%float16
            case default
                dtype_code = MLX_DTYPES%bfloat16
        end select
    end function dtype_code

    ! whether mlx_print writes exactly the lines the tester expects of c
    logical function prints_as( a, c )
        type(mlx_array),  intent(in) :: a
        type(print_case), intent(in) :: c
        character(len=LINELEN), allocatable :: want(:)
        character(len=LINELEN)              :: got(400)
        integer                             :: n, i
        want = expected_lines(c)
        call print_lines(a, c%name, c%limit, got, n)
        prints_as = n == size(want)
        if( .not. prints_as ) write(*,'(a,i0,a,i0)') '    lines written ', n, ', expected ', size(want)
        do i = 1, min(n, size(want))
            if( got(i) /= want(i) )then
                write(*,'(a)') '    got:  "'//trim(got(i))//'"', '    want: "'//trim(want(i))//'"'
                prints_as = .false.
                exit
            endif
        end do
    end function prints_as

    ! the lines mlx_print writes of a under name and limit, through a scratch unit
    subroutine print_lines( a, name, limit, got, n )
        type(mlx_array),        intent(in)  :: a
        character(len=*),       intent(in)  :: name
        integer,                intent(in)  :: limit
        character(len=LINELEN), intent(out) :: got(:)
        integer,                intent(out) :: n
        integer :: u, st, ios
        got = ''
        n = 0
        open(newunit=u, status='scratch', action='readwrite', recl=4*LINELEN)
        call mlx_print(a, name=name, unit=u, limit=limit, status=st)
        call assert_int(0, st, 'mlx_print of '//name//' returns status 0')
        rewind(u)
        do
            read(u, '(A)', iostat=ios) got(n+1)
            if( ios /= 0 ) exit
            n = n + 1
            if( n == size(got) ) exit
        end do
        close(u)
    end subroutine print_lines

    ! the tester's own layout: the header; per matrix (:, :, k, ...) in array element order its first rows, each
    ! the row's first columns right-aligned to the widest text shown, separated by one blank; what was left out
    function expected_lines( c ) result(lines)
        type(print_case), intent(in) :: c
        character(len=LINELEN), allocatable :: lines(:)
        character(len=LINELEN)              :: buf(400), num
        character(len=:),       allocatable :: indent, text, what
        integer                             :: nrow, ncol, nmat, rows, cols, mats, w, n, i, j, m, d, rest, k
        text = c%name//': '//c%dtype//' ('
        do d = 1, size(c%shp)
            write(num, '(I0)') c%shp(d)
            if( d > 1 ) text = text//', '
            text = text//trim(num)
        end do
        n = 1
        buf(1) = text//')'
        if( size(c%texts) > 0 )then
            nrow = 1
            ncol = 1
            nmat = 1
            if( size(c%shp) >= 1 ) nrow = c%shp(1)
            if( size(c%shp) >= 2 ) ncol = c%shp(2)
            if( size(c%shp) >= 3 ) nmat = product(c%shp(3:))
            rows = min(nrow, c%limit)
            cols = min(ncol, c%limit)
            mats = min(nmat, c%limit)
            w = 0
            do m = 1, mats
                do j = 1, cols
                    do i = 1, rows
                        w = max(w, len_trim(c%texts(i + (j-1)*nrow + (m-1)*nrow*ncol)))
                    end do
                end do
            end do
            indent = '  '
            if( size(c%shp) >= 3 ) indent = '    '
            do m = 1, mats
                if( size(c%shp) >= 3 )then
                    text = '  (:, :'
                    rest = m - 1
                    do d = 3, size(c%shp)
                        write(num, '(I0)') mod(rest, c%shp(d)) + 1
                        text = text//', '//trim(num)
                        rest = rest / c%shp(d)
                    end do
                    n = n + 1
                    buf(n) = text//')'
                endif
                do i = 1, rows
                    text = indent
                    do j = 1, cols
                        k = i + (j-1)*nrow + (m-1)*nrow*ncol
                        if( j > 1 ) text = text//' '
                        text = text//repeat(' ', w - len_trim(c%texts(k)))//trim(c%texts(k))
                    end do
                    n = n + 1
                    buf(n) = text
                end do
                text = ''
                what = 'rows'
                if( size(c%shp) == 1 ) what = 'elements'
                if( rows < nrow )then
                    write(num, '(A,I0,A,I0,A)') 'the first ', rows, ' of ', nrow, ' '//what
                    text = trim(num)
                endif
                if( cols < ncol )then
                    write(num, '(A,I0,A,I0,A)') 'the first ', cols, ' of ', ncol, ' columns'
                    if( len(text) > 0 ) text = text//', '
                    text = text//trim(num)
                endif
                if( len(text) > 0 )then
                    n = n + 1
                    buf(n) = indent//'... '//text
                endif
            end do
            if( mats < nmat )then
                n = n + 1
                write(buf(n), '(A,I0,A,I0,A)') '  ... the first ', mats, ' of ', nmat, ' matrices'
            endif
        endif
        lines = buf(1:n)
    end function expected_lines

    ! the example of the reference for mlx_print, followed by the assertions that hold it
    subroutine test_examples
        type(mlx_array)        :: a
        character(len=LINELEN) :: got(3)
        integer                :: u, k
        write(*,'(a)') 'test_examples'
        open(newunit=u, status='scratch', action='readwrite')
        !@example mlx_print
        ! a (2, 3) int32 array written to unit u (the standard output when unit is absent), its rows as in Fortran:
        !     a: int32 (2, 3)
        !       1 3 5
        !       2 4 6
        a = mlx_from(reshape([1, 2, 3, 4, 5, 6], [2, 3]))
        call mlx_print(a, name='a', unit=u)
        !@endexample
        rewind(u)
        read(u, '(A)') (got(k), k = 1, 3)
        close(u)
        call assert_true(got(1) == 'a: int32 (2, 3)' .and. got(2) == '  1 3 5' .and. got(3) == '  2 4 6', &
            &'the example of mlx_print')
    end subroutine test_examples

end module mlxf_print_tester
