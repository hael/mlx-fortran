!@descr: uploads of Fortran arrays and scalars into mlx_arrays: mlx_from, and mlx_from_checked, which returns a status
submodule(mlxf_transfer) mlxf_transfer_upload
use, intrinsic :: iso_c_binding, only: c_null_ptr, c_loc, c_associated
use mlxf_c_array,                only: mlxc_array_free, mlxc_array_new_data
use mlxf_c_types,                only: MLXC_BOOL, MLXC_INT8, MLXC_INT16, MLXC_INT32, MLXC_INT64, MLXC_FLOAT32, &
                                       MLXC_FLOAT64, MLXC_COMPLEX64
use mlxf_error,                  only: mlxf_check, mlxf_fail
use mlxf_device,                 only: mlxf_enter, mlxf_require_device
use mlxf_array,                  only: mlxf_adopt
implicit none

contains

    ! the MLX object holding a copy of the bytes at p (null when the array has no element), Fortran shape fshape;
    ! h has a null ctx when MLX refused it. An unknown size or a rank or extent MLX cannot hold stops
    subroutine data_handle( h, p, fshape, dtype, proc )
        type(mlxc_array), intent(out) :: h
        type(c_ptr),      intent(in)  :: p
        integer(int64),   intent(in)  :: fshape(:)
        integer(c_int),   intent(in)  :: dtype
        character(len=*), intent(in)  :: proc
        integer(c_int) :: cshape(MAX_RANK)
        integer        :: n
        call mlxf_require_device(proc)
        n = size(fshape)
        if( n > MAX_RANK ) call mlxf_fail(proc, 'rank above 15')
        ! an extent of -1 is an assumed-size actual, or an empty array constructor that GNU Fortran passes with a
        ! corrupt descriptor (size -1); the two cannot be told apart here, so neither guesses a size
        if( any(fshape < 0_int64) ) call mlxf_fail(proc, 'an array of unknown size (an assumed-size array, or '//&
            &'an empty array constructor, which GNU Fortran passes with extent -1): pass a named array, x(0) '//&
            &'for an empty one')
        if( any(fshape > int(huge(1_c_int), int64)) ) call mlxf_fail(proc, 'a dimension above 2**31 - 1')
        cshape(1:n) = int(fshape(n:1:-1), c_int)
        h = mlxc_array_new_data(p, cshape, int(n, c_int), dtype)
    end subroutine data_handle

    ! a new MLX array holding a copy of the data at p, Fortran shape fshape; a refusal of MLX's stops
    subroutine new_from_data( a, p, fshape, dtype, proc )
        type(mlx_array),  intent(inout) :: a
        type(c_ptr),      intent(in)    :: p
        integer(int64),   intent(in)    :: fshape(:)
        integer(c_int),   intent(in)    :: dtype
        character(len=*), intent(in)    :: proc
        type(mlxc_array) :: h
        call data_handle(h, p, fshape, dtype, proc)
        call mlxf_adopt(a, h, proc)
    end subroutine new_from_data

    ! new_from_data with a status: a refusal of MLX's returns it, and a keeps what it held. The new array is
    ! adopted apart and assigned only once it is registered, so that no failure reaches a
    subroutine new_from_data_checked( a, p, fshape, dtype, status )
        type(mlx_array), intent(inout) :: a
        type(c_ptr),     intent(in)    :: p
        integer(int64),  intent(in)    :: fshape(:)
        integer(c_int),  intent(in)    :: dtype
        integer,         intent(out)   :: status
        character(len=*), parameter :: PROC = 'mlx_from_checked'
        type(mlx_array)  :: made
        type(mlxc_array) :: h
        integer          :: freed
        call data_handle(h, p, fshape, dtype, PROC)
        call mlxf_adopt(made, h, PROC, status)
        if( status /= 0 )then
            ! an object MLX made and the registry could not take is released here
            if( c_associated(h%ctx) ) call mlxf_check(mlxc_array_free(h), PROC, freed)
            return
        endif
        a = made
    end subroutine new_from_data_checked

    module function from_r32( x ) result(a)
        real(real32), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_FLOAT32, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_FLOAT32, 'mlx_from')
        endif
    end function from_r32

    module function from_r64( x ) result(a)
        real(real64), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_FLOAT64, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_FLOAT64, 'mlx_from')
        endif
    end function from_r64

    module function from_c32( x ) result(a)
        complex(real32), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_COMPLEX64, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_COMPLEX64, 'mlx_from')
        endif
    end function from_c32

    module function from_i32( x ) result(a)
        integer(int32), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_INT32, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_INT32, 'mlx_from')
        endif
    end function from_i32

    module function from_i8( x ) result(a)
        integer(int8), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_INT8, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_INT8, 'mlx_from')
        endif
    end function from_i8

    module function from_i16( x ) result(a)
        integer(int16), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_INT16, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_INT16, 'mlx_from')
        endif
    end function from_i16

    module function from_i64( x ) result(a)
        integer(int64), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_INT64, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_INT64, 'mlx_from')
        endif
    end function from_i64

    module function from_l( x ) result(a)
        logical(c_bool), target, contiguous, intent(in) :: x(..)
        type(mlx_array) :: a
        call mlxf_enter('mlx_from')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data(a, c_null_ptr, shape(x, kind=int64), MLXC_BOOL, 'mlx_from')
        else
            call new_from_data(a, c_loc(x), shape(x, kind=int64), MLXC_BOOL, 'mlx_from')
        endif
    end function from_l

    module subroutine from_checked_r32( x, a, status )
        real(real32), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                  intent(inout) :: a
        integer,                          intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_FLOAT32, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_FLOAT32, status)
        endif
    end subroutine from_checked_r32

    module subroutine from_checked_r64( x, a, status )
        real(real64), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                  intent(inout) :: a
        integer,                          intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_FLOAT64, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_FLOAT64, status)
        endif
    end subroutine from_checked_r64

    module subroutine from_checked_c32( x, a, status )
        complex(real32), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                     intent(inout) :: a
        integer,                             intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_COMPLEX64, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_COMPLEX64, status)
        endif
    end subroutine from_checked_c32

    module subroutine from_checked_i32( x, a, status )
        integer(int32), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                    intent(inout) :: a
        integer,                            intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_INT32, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_INT32, status)
        endif
    end subroutine from_checked_i32

    module subroutine from_checked_i8( x, a, status )
        integer(int8), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                   intent(inout) :: a
        integer,                           intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_INT8, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_INT8, status)
        endif
    end subroutine from_checked_i8

    module subroutine from_checked_i16( x, a, status )
        integer(int16), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                    intent(inout) :: a
        integer,                            intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_INT16, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_INT16, status)
        endif
    end subroutine from_checked_i16

    module subroutine from_checked_i64( x, a, status )
        integer(int64), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                    intent(inout) :: a
        integer,                            intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_INT64, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_INT64, status)
        endif
    end subroutine from_checked_i64

    module subroutine from_checked_l( x, a, status )
        logical(c_bool), target, contiguous, intent(in)    :: x(..)
        type(mlx_array),                     intent(inout) :: a
        integer,                             intent(out)   :: status
        call mlxf_enter('mlx_from_checked')
        if( size(x, kind=int64) == 0_int64 )then
            call new_from_data_checked(a, c_null_ptr, shape(x, kind=int64), MLXC_BOOL, status)
        else
            call new_from_data_checked(a, c_loc(x), shape(x, kind=int64), MLXC_BOOL, status)
        endif
    end subroutine from_checked_l

end submodule mlxf_transfer_upload
