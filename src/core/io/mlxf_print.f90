!@descr: mlx_print: an array's dtype, Fortran shape and values written as text, rows and columns as Fortran sees them
! The values are evaluated and copied out in array element order; the dtypes that exist on the device only are
! converted in the graph to a kind that holds them exactly (uint64 through int64's bits). At most limit rows,
! columns and matrices are written, from the first, with a line saying what was left out.
module mlxf_print
use, intrinsic :: iso_c_binding,   only: c_bool
use, intrinsic :: iso_fortran_env, only: output_unit, int8, int16, int32, int64, real32, real64
use mlxf_defs,            only: MLX_DTYPES, MLX_ERROR_CLASSES
use mlxf_error,           only: mlxf_report
use mlxf_device,          only: mlxf_enter
use mlxf_array,           only: mlx_array, mlx_is_live
use mlxf_transfer,        only: mlx_to
use mlxf_ops_elementwise, only: mlx_astype
implicit none

public :: mlx_print
private

! the rows, columns and matrices written when the caller gives no limit
integer, parameter :: DEFAULT_LIMIT = 8

! an array's values on the host, in array element order, in the one kind that holds its dtype exactly
type :: host_values
    integer                      :: dtype = 0
    logical                      :: unsigned64 = .false.
    integer(int64),  allocatable :: i(:)
    real(real32),    allocatable :: r(:)
    real(real64),    allocatable :: d(:)
    complex(real32), allocatable :: c(:)
    logical(c_bool), allocatable :: l(:)
end type host_values

contains

    ! evaluates a and writes, to unit (the standard output by default), a header (name, the dtype, the Fortran
    ! shape) and the values: rank 0 and 1 one value a line, rank 2 as rows and columns (row i is a(i, :)), a higher
    ! rank as its matrices (:, :, k, ...) in array element order; at most limit (8) rows, columns and matrices
    subroutine mlx_print( a, name, unit, limit, status )
        type(mlx_array),            intent(in)  :: a
        character(len=*), optional, intent(in)  :: name
        integer,          optional, intent(in)  :: unit, limit
        integer,          optional, intent(out) :: status
        character(len=*), parameter   :: PROC = 'mlx_print'
        type(host_values)             :: v
        integer,          allocatable :: shp(:)
        integer                       :: u, lim, ios
        logical                       :: opened
        call mlxf_enter(PROC)
        if( present(status) ) status = 0
        u = output_unit
        if( present(unit) ) u = unit
        inquire(unit=u, opened=opened, iostat=ios)
        if( ios /= 0 .or. .not. opened )then
            call mlxf_report(PROC, 'the unit is not open', MLX_ERROR_CLASSES%file, status)
            return
        endif
        lim = DEFAULT_LIMIT
        if( present(limit) ) lim = limit
        if( lim < 1 )then
            call mlxf_report(PROC, 'the limit is below 1', MLX_ERROR_CLASSES%argument, status)
            return
        endif
        if( .not. mlx_is_live(a) )then
            call mlxf_report(PROC, 'the mlx_array is empty or stale', MLX_ERROR_CLASSES%argument, status)
            return
        endif
        shp = a%shape()
        call read_values(a, v, status)
        if( present(status) )then
            if( status /= 0 ) return
        endif
        write(u, '(A)', iostat=ios) header(a%kind(), shp, name)
        if( ios == 0 ) call write_values(u, shp, v, lim, ios)
        if( ios /= 0 ) call mlxf_report(PROC, 'writing to the unit failed', MLX_ERROR_CLASSES%file, status)
    end subroutine mlx_print

    ! the header line: [name: ]dtype (shape)
    function header( dtype, shp, name ) result(line)
        integer,                    intent(in) :: dtype, shp(:)
        character(len=*), optional, intent(in) :: name
        character(len=:), allocatable :: line
        integer                       :: i
        line = dtype_name(dtype)//' ('
        do i = 1, size(shp)
            if( i > 1 ) line = line//', '
            line = line//int_text(int(shp(i), int64))
        end do
        line = line//')'
        if( present(name) ) line = name//': '//line
    end function header

    ! evaluates a and copies its values out in array element order, converting a device-only dtype in the graph
    subroutine read_values( a, v, status )
        type(mlx_array),   intent(in)    :: a
        type(host_values), intent(inout) :: v
        integer, optional, intent(out)   :: status
        type(mlx_array)              :: b
        integer(int8),   allocatable :: i8(:)
        integer(int16),  allocatable :: i16(:)
        integer(int32),  allocatable :: i32(:)
        integer                      :: n
        n = int(a%size())
        v%dtype = a%kind()
        if( v%dtype == MLX_DTYPES%bool )then
            allocate(v%l(n))
            call mlx_to(v%l, a, status)
        else if( v%dtype == MLX_DTYPES%float32 )then
            allocate(v%r(n))
            call mlx_to(v%r, a, status)
        else if( v%dtype == MLX_DTYPES%float16 .or. v%dtype == MLX_DTYPES%bfloat16 )then
            allocate(v%r(n))
            b = mlx_astype(a, MLX_DTYPES%float32)
            call mlx_to(v%r, b, status)
        else if( v%dtype == MLX_DTYPES%float64 )then
            allocate(v%d(n))
            call mlx_to(v%d, a, status)
        else if( v%dtype == MLX_DTYPES%complex64 )then
            allocate(v%c(n))
            call mlx_to(v%c, a, status)
        else if( v%dtype == MLX_DTYPES%int8 )then
            allocate(i8(n))
            call mlx_to(i8, a, status)
            v%i = int(i8, int64)
        else if( v%dtype == MLX_DTYPES%int16 )then
            allocate(i16(n))
            call mlx_to(i16, a, status)
            v%i = int(i16, int64)
        else if( v%dtype == MLX_DTYPES%int32 )then
            allocate(i32(n))
            call mlx_to(i32, a, status)
            v%i = int(i32, int64)
        else if( v%dtype == MLX_DTYPES%uint8 .or. v%dtype == MLX_DTYPES%uint16 )then
            allocate(i32(n))
            b = mlx_astype(a, MLX_DTYPES%int32)
            call mlx_to(i32, b, status)
            v%i = int(i32, int64)
        else
            ! int64 as it is; uint32 into int64 exactly; uint64 into int64's bits, read back as unsigned
            allocate(v%i(n))
            v%unsigned64 = v%dtype == MLX_DTYPES%uint64
            if( v%dtype == MLX_DTYPES%int64 )then
                call mlx_to(v%i, a, status)
            else
                b = mlx_astype(a, MLX_DTYPES%int64)
                call mlx_to(v%i, b, status)
            endif
        endif
    end subroutine read_values

    ! the values matrix by matrix, row by row; ios is the first write's failure, 0 if none
    subroutine write_values( u, shp, v, lim, ios )
        integer,           intent(in)  :: u, shp(:), lim
        type(host_values), intent(in)  :: v
        integer,           intent(out) :: ios
        character(len=:), allocatable :: line, indent
        integer                       :: nrow, ncol, nmat, rows, cols, mats, width, i, c, m, j
        ios = 0
        if( product(shp) == 0 ) return
        nrow = 1
        ncol = 1
        nmat = 1
        if( size(shp) >= 1 ) nrow = shp(1)
        if( size(shp) >= 2 ) ncol = shp(2)
        if( size(shp) >= 3 ) nmat = product(shp(3:))
        rows = min(nrow, lim)
        cols = min(ncol, lim)
        mats = min(nmat, lim)
        width = 0
        do m = 1, mats
            do c = 1, cols
                do i = 1, rows
                    width = max(width, len(field(v, i + (c-1)*nrow + (m-1)*nrow*ncol)))
                end do
            end do
        end do
        indent = '  '
        if( size(shp) >= 3 ) indent = '    '
        do m = 1, mats
            if( size(shp) >= 3 ) write(u, '(A)', iostat=ios) '  '//matrix_label(m, shp)
            if( ios /= 0 ) return
            do i = 1, rows
                line = indent
                do c = 1, cols
                    j = i + (c-1)*nrow + (m-1)*nrow*ncol
                    if( c > 1 ) line = line//' '
                    line = line//repeat(' ', width - len(field(v, j)))//field(v, j)
                end do
                write(u, '(A)', iostat=ios) line
                if( ios /= 0 ) return
            end do
            line = left_out(size(shp), rows, nrow, cols, ncol)
            if( len(line) > 0 ) write(u, '(A)', iostat=ios) indent//line
            if( ios /= 0 ) return
        end do
        if( mats < nmat ) write(u, '(A)', iostat=ios) '  ... the first '//int_text(int(mats, int64))//' of '//&
            &int_text(int(nmat, int64))//' matrices'
    end subroutine write_values

    ! what the rows and columns of one matrix left out, empty when nothing was
    function left_out( rank, rows, nrow, cols, ncol ) result(line)
        integer, intent(in) :: rank, rows, nrow, cols, ncol
        character(len=:), allocatable :: line
        character(len=:), allocatable :: what
        line = ''
        what = 'rows'
        if( rank == 1 ) what = 'elements'
        if( rows < nrow ) line = 'the first '//int_text(int(rows, int64))//' of '//int_text(int(nrow, int64))//' '//what
        if( cols < ncol )then
            if( len(line) > 0 ) line = line//', '
            line = line//'the first '//int_text(int(cols, int64))//' of '//int_text(int(ncol, int64))//' columns'
        endif
        if( len(line) > 0 ) line = '... '//line
    end function left_out

    ! (:, :, k, ...) of matrix m, in array element order over the dimensions from the third
    function matrix_label( m, shp ) result(line)
        integer, intent(in) :: m, shp(:)
        character(len=:), allocatable :: line
        integer                       :: d, rest
        line = '(:, :'
        rest = m - 1
        do d = 3, size(shp)
            line = line//', '//int_text(int(mod(rest, shp(d)) + 1, int64))
            rest = rest / shp(d)
        end do
        line = line//')'
    end function matrix_label

    ! the text of element j: exact for every dtype (float32 and the 16-bit floats with 9 significant digits,
    ! float64 with 17), complex as (re, im), booleans as T and F
    function field( v, j ) result(text)
        type(host_values), intent(in) :: v
        integer,           intent(in) :: j
        character(len=:), allocatable :: text
        if( allocated(v%l) )then
            text = 'F'
            if( v%l(j) ) text = 'T'
        else if( allocated(v%r) )then
            text = real32_text(v%r(j))
        else if( allocated(v%d) )then
            text = real64_text(v%d(j))
        else if( allocated(v%c) )then
            text = '('//real32_text(real(v%c(j)))//', '//real32_text(aimag(v%c(j)))//')'
        else if( v%unsigned64 .and. v%i(j) < 0_int64 )then
            text = unsigned_text(v%i(j))
        else
            text = int_text(v%i(j))
        endif
    end function field

    function real32_text( x ) result(text)
        real(real32), intent(in) :: x
        character(len=:), allocatable :: text
        character(len=32)             :: buf
        write(buf, '(ES16.8E2)') x
        text = trim(adjustl(buf))
    end function real32_text

    function real64_text( x ) result(text)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: text
        character(len=40)             :: buf
        write(buf, '(ES26.16E3)') x
        text = trim(adjustl(buf))
    end function real64_text

    function int_text( i ) result(text)
        integer(int64), intent(in) :: i
        character(len=:), allocatable :: text
        character(len=24)             :: buf
        write(buf, '(I0)') i
        text = trim(buf)
    end function int_text

    ! the unsigned value of int64 bits whose top bit is set (2**63 to 2**64 - 1): u = 2h + b with h the bits
    ! shifted right, so u/10 = h/5 and the last digit is 2*mod(h, 5) + b, without an overflow
    function unsigned_text( x ) result(text)
        integer(int64), intent(in) :: x
        character(len=:), allocatable :: text
        integer(int64)                :: h, q
        h = shiftr(x, 1)
        q = h / 5_int64
        text = int_text(q)//int_text(2_int64*(h - 5_int64*q) + iand(x, 1_int64))
    end function unsigned_text

    function dtype_name( dtype ) result(text)
        integer, intent(in) :: dtype
        character(len=:), allocatable :: text
        character(len=9), parameter   :: NAMES(14) = [character(len=9) :: 'bool', 'int32', 'int64', 'float32', &
            &'float64', 'complex64', 'int8', 'int16', 'uint8', 'uint16', 'uint32', 'uint64', 'float16', 'bfloat16']
        integer                       :: codes(14), k
        codes = [MLX_DTYPES%bool, MLX_DTYPES%int32, MLX_DTYPES%int64, MLX_DTYPES%float32, MLX_DTYPES%float64, &
            &MLX_DTYPES%complex64, MLX_DTYPES%int8, MLX_DTYPES%int16, MLX_DTYPES%uint8, MLX_DTYPES%uint16, &
            &MLX_DTYPES%uint32, MLX_DTYPES%uint64, MLX_DTYPES%float16, MLX_DTYPES%bfloat16]
        k = findloc(codes, dtype, 1)
        text = 'dtype '//int_text(int(dtype, int64))
        if( k > 0 ) text = trim(NAMES(k))
    end function dtype_name

end module mlxf_print
