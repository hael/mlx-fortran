!@descr: tests of mlxf_array: the leak gate, byte identity of data movement, memory order, views, the zero-copy table
module mlxf_array_tester
use, intrinsic :: iso_c_binding,   only: c_bool, c_int, c_f_pointer
use, intrinsic :: iso_fortran_env, only: int8, int16, int32, int64, real32, real64
use mlxf_c_array,     only: mlxc_array_ndim, mlxc_array_shape
use mlxf_c_ops,       only: mlxc_transpose
use mlxf,             only: mlx_array, mlx_function, mlx_compile, MLX_DEVICES, MLX_DTYPES, mlx_from, mlx_to, &
                            mlx_to_alloc, mlx_item, mlx_astype, mlx_view, mlx_alloc, mlx_eval, mlx_synchronize, &
                            mlx_clear_cache, mlx_active_memory, mlx_live_count, mlx_is_live, mlx_last_error, &
                            mlx_default_device, mlx_set_default_device, exp, sum, sqrt, reshape, transpose, matmul, &
                            mlx_rfft, mlx_irfft, mlx_built_since_eval, mlx_set_build_limit, mlx_async_eval, &
                            mlx_from_checked
use mlxf_registry,    only: registry_stale_releases
use mlxf_array,       only: mlxf_handle
use mlxf_calls,       only: mlxf_unary
use mlxf_test_utils,  only: assert_true, assert_int, bits_equal, test_devices, device_name
use mlxf_test_random, only: set_fixed_seed, seeded_random
implicit none
private

public :: run_all_array_tests

integer, parameter :: NITER = 10000

! a derived type with plain handle components: intrinsic assignment calls their defined assignment
type :: plain_holder
    type(mlx_array) :: s
    type(mlx_array) :: arr(2)
end type plain_holder

! a derived type with allocatable handle components: its own assignment copies them element by element
! (gfortran skips the components' defined assignment in intrinsic assignment)
type :: alloc_holder
    type(mlx_array), allocatable :: s
    type(mlx_array), allocatable :: arr(:)
  contains
    procedure, private :: alloc_holder_assign
    generic            :: assignment(=) => alloc_holder_assign
end type alloc_holder

contains

    subroutine run_all_array_tests
        integer, allocatable :: devs(:)
        integer              :: i, original
        write(*,'(A)') '**** running all array tests ****'
        call test_devices(devs)
        if( size(devs) == 0 ) return
        original = mlx_default_device()
        do i = 1, size(devs)
            write(*,'(A)') '  on the '//device_name(devs(i))
            call mlx_set_default_device(devs(i))
            call test_examples
            call test_identity_real32(devs(i))
            call test_identity_kinds(devs(i))
            call test_sections_and_empty
            call test_memory_order
            call test_view_survives
            call test_checked_failures
            call test_leak_gate(devs(i))
            call test_operation_leaks
            call test_compiled_leak
            call test_integer_scalars
            call test_small_integer_kinds(devs(i))
            call test_item(devs(i))
            call test_device_dtypes(devs(i))
            call test_kind_leaks(devs(i))
            call test_built_count
            call test_from_checked(devs(i))
            call test_build_limit
        end do
        call mlx_set_default_device(original)
        call test_zero_copy_table
    end subroutine run_all_array_tests

    ! the arithmetic operators with a default-integer scalar on either side, against the matrix frozen before the
    ! change: exact in an integer array's kind (int8, uint8, int64 near their limits), true division to float32, the
    ! integer power, int32 with booleans, the real and complex kinds kept, rank 0 kept; and native integer
    ! expressions unchanged
    subroutine test_integer_scalars
        type(mlx_array)             :: k, r
        integer(int64), allocatable :: got(:)
        real(real64),   allocatable :: val(:)
        integer                     :: n(3), host
        write(*,'(a)') 'test_integer_scalars'
        k = mlx_from([-7, 0, 7])
        call exact(k+2, MLX_DTYPES%int32, [-5_int64, 2_int64, 9_int64], 'int32 + 2')
        call exact(2+k, MLX_DTYPES%int32, [-5_int64, 2_int64, 9_int64], '2 + int32')
        call exact(k-2, MLX_DTYPES%int32, [-9_int64, -2_int64, 5_int64], 'int32 - 2')
        call exact(2-k, MLX_DTYPES%int32, [9_int64, 2_int64, -5_int64], '2 - int32')
        call exact(k*2, MLX_DTYPES%int32, [-14_int64, 0_int64, 14_int64], 'int32 * 2')
        call exact(2*k, MLX_DTYPES%int32, [-14_int64, 0_int64, 14_int64], '2 * int32')
        call exact(k**2, MLX_DTYPES%int32, [49_int64, 0_int64, 49_int64], 'int32 ** 2')
        call exact(2**mlx_from([0, 1, 3]), MLX_DTYPES%int32, [1_int64, 2_int64, 8_int64], '2 ** int32')
        call real_values(k/2, MLX_DTYPES%float32, [-3.5_real64, 0._real64, 3.5_real64], 'int32 / 2, true division')
        call real_values(14/mlx_from([4, -7]), MLX_DTYPES%float32, [3.5_real64, -2._real64], '14 / int32, true division')
        call exact(mlx_astype(mlx_from([100, -100]), MLX_DTYPES%int8)+27, MLX_DTYPES%int8, [127_int64, -73_int64], &
            &'int8 [100, -100] + 27, in int8')
        call exact(mlx_astype(mlx_from([200]), MLX_DTYPES%uint8)+55, MLX_DTYPES%uint8, [255_int64], 'uint8 200 + 55')
        call exact(mlx_from([2_int64**40])+1, MLX_DTYPES%int64, [1099511627777_int64], 'int64 2**40 + 1, exact')
        call exact(mlx_from([.true._c_bool, .false._c_bool])+1, MLX_DTYPES%int32, [2_int64, 1_int64], &
            &'boolean + 1 promotes to int32')
        call real_values(mlx_from([0.5_real32])+1, MLX_DTYPES%float32, [1.5_real64], 'float32 + 1 stays float32')
        call real_values(1-mlx_astype(mlx_from([0.25_real32]), MLX_DTYPES%float16), MLX_DTYPES%float16, &
            &[0.75_real64], '1 - float16 stays float16')
        r = mlx_from([(1._real32, 2._real32)])*2
        call assert_int(MLX_DTYPES%complex64, r%kind(), 'complex64 * 2 stays complex64')
        if( mlx_default_device() == MLX_DEVICES%cpu )then
            call real_values(mlx_from([0.5_real64])/2, MLX_DTYPES%float64, [0.25_real64], 'float64 / 2 stays float64')
        endif
        r = mlx_from(5)-2
        call assert_int(0, r%ndim(), 'a rank-0 array minus 2 stays rank 0')
        ! native integer expressions on intrinsic types are untouched
        n = [1, 2, 3]
        host = sum(n+1)*2
        call assert_int(18, host, 'a native integer array plus an integer still compiles and computes on the host')

    contains

        subroutine exact( res, kind, want, label )
            type(mlx_array),  intent(in) :: res
            integer,          intent(in) :: kind
            integer(int64),   intent(in) :: want(:)
            character(len=*), intent(in) :: label
            integer :: rk
            rk = res%kind()
            allocate(got(size(want)))
            call mlx_to(got, mlx_astype(res, MLX_DTYPES%int64))
            call assert_true(rk == kind .and. all(got == want), label//': exact, in the expected kind')
            deallocate(got)
        end subroutine exact

        subroutine real_values( res, kind, want, label )
            type(mlx_array),  intent(in) :: res
            integer,          intent(in) :: kind
            real(real64),     intent(in) :: want(:)
            character(len=*), intent(in) :: label
            real(real32), allocatable :: v32(:)
            integer                   :: rk
            rk = res%kind()
            allocate(val(size(want)), v32(size(want)))
            if( kind == MLX_DTYPES%float64 )then
                call mlx_to(val, res)
            else
                call mlx_to(v32, mlx_astype(res, MLX_DTYPES%float32))
                val = real(v32, real64)
            endif
            call assert_true(rk == kind .and. all(abs(val-want) <= 0._real64), label//': exact, in the expected kind')
            deallocate(val)
        end subroutine real_values

    end subroutine test_integer_scalars

    ! ---- the leak gate -------------------------------------------------------------------------------------

    impure elemental subroutine alloc_holder_assign( lhs, rhs )
        class(alloc_holder), intent(inout) :: lhs
        class(alloc_holder), intent(in)    :: rhs
        integer :: i
        if( allocated(rhs%s) )then
            if( .not. allocated(lhs%s) ) allocate(lhs%s)
            lhs%s = rhs%s
        else if( allocated(lhs%s) )then
            deallocate(lhs%s)
        endif
        if( allocated(lhs%arr) .and. allocated(rhs%arr) )then
            if( size(lhs%arr) /= size(rhs%arr) ) deallocate(lhs%arr)
        endif
        if( allocated(rhs%arr) )then
            if( .not. allocated(lhs%arr) ) allocate(lhs%arr(size(rhs%arr)))
            do i = 1, size(rhs%arr)
                lhs%arr(i) = rhs%arr(i)
            end do
        else if( allocated(lhs%arr) )then
            deallocate(lhs%arr)
        endif
    end subroutine alloc_holder_assign

    subroutine take_one( x )
        type(mlx_array), intent(in) :: x
        type(mlx_array) :: y
        y = x * x
    end subroutine take_one

    subroutine take_list( xs )
        type(mlx_array), intent(in) :: xs(:)
        type(mlx_array) :: y
        y = xs(1) + xs(size(xs))
    end subroutine take_list

    subroutine make( x, a, b )
        type(mlx_array), intent(out) :: x
        type(mlx_array), intent(in)  :: a, b
        x = a - b
    end subroutine make

    subroutine scoped( a, b )
        type(mlx_array), intent(in) :: a, b
        type(mlx_array) :: loc, arr(2)
        loc    = a + b
        arr(1) = loc
        arr(2) = exp(b)
    end subroutine scoped

    ! one iteration: every supported form of the handle model
    subroutine leak_body( a, b )
        type(mlx_array), intent(in) :: a, b
        type(mlx_array)              :: c, d, e, pair(2)
        type(mlx_array), allocatable :: v(:), w(:,:,:)
        type(plain_holder)           :: p1, p2
        type(alloc_holder)           :: q1, q2
        integer                      :: i, j, k
        c = exp(a*2.0 + b)
        call mlx_eval(c)
        c = c
        d = (a)
        call take_list([c, d])
        pair(1) = c
        pair(2) = d
        call mlx_eval(pair)
        call take_one(exp(a))
        call take_one(a + b)
        call make(e, a, b)
        call make(e, b, a)
        allocate(v(3), w(2, 2, 2))
        do i = 1, size(v)
            v(i) = a
        end do
        v(2) = exp(b)
        do k = 1, 2
            do j = 1, 2
                do i = 1, 2
                    w(i, j, k) = b
                end do
            end do
        end do
        w(2, 1, 2) = c + d
        w = c
        v(3) = v(1)
        deallocate(v, w)
        p1%s      = a
        p1%arr(1) = b
        p1%arr(2) = c
        p2 = p1
        p2%arr(1) = d
        allocate(q1%s, q1%arr(2))
        q1%s      = a
        q1%arr(1) = b
        q1%arr(2) = c
        q2 = q1
        q2 = q1
        call scoped(a, b)
    end subroutine leak_body

    ! the leak gate: after a warm-up, with synchronize and clear_cache before both reads, the active memory,
    ! the live count and the stale releases after NITER iterations equal their values before
    subroutine test_leak_gate( dev )
        integer, intent(in) :: dev
        real(real32)    :: x(4, 3), z(4, 3)
        type(mlx_array) :: a, b
        integer(int64)  :: mem0, t0, t1, rate
        integer         :: it, live0, stale0
        write(*,'(A)') 'test_leak_gate'
        x = 0.25_real32
        z = 0.5_real32
        a = mlx_from(x)
        b = mlx_from(z)
        call leak_body(a, b)
        call mlx_synchronize()
        call mlx_clear_cache()
        mem0   = mlx_active_memory()
        live0  = mlx_live_count()
        stale0 = registry_stale_releases()
        call system_clock(t0, rate)
        do it = 1, NITER
            call leak_body(a, b)
        end do
        call system_clock(t1)
        write(*,'(A,I0,A,F7.2,A)') '    ', NITER, ' iterations in ', real(t1 - t0) / real(rate), ' s'
        call mlx_synchronize()
        call mlx_clear_cache()
        call assert_true(mlx_active_memory() == mem0, device_name(dev)//': the active memory after the loop equals '//&
            &'the memory before')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': the live count after the loop equals the count before')
        call assert_int(stale0, registry_stale_releases(), device_name(dev)//': no stale release in the loop')
    end subroutine test_leak_gate

    ! ---- byte identity -------------------------------------------------------------------------------------

    ! n float32 of arbitrary bit patterns (NaN payloads and signed zeros included), from the seeded generator
    function random_r32( n ) result(x)
        integer, intent(in) :: n
        real(real32) :: x(n)
        real(real64) :: r(n)
        call seeded_random(r)
        x = transfer(int(r * 4294967295._real64 - 2147483648._real64, int32), x)
    end function random_r32

    function random_i64( n ) result(k)
        integer, intent(in) :: n
        integer(int64) :: k(n)
        real(real64)   :: r(n)
        call seeded_random(r)
        k = ieor(ishft(int(r * 2._real64**31, int64), 33), int(r * 2._real64**52, int64))
    end function random_i64

    ! float32 at ranks 0 to 4 and 7: mlx_from, then mlx_to and mlx_to_alloc give back every byte
    subroutine test_identity_real32( dev )
        integer, intent(in) :: dev
        real(real32)              :: x0, y0, flat(36)
        real(real32), allocatable :: x1(:), y1(:), x2(:,:), y2(:,:), x3(:,:,:), y3(:,:,:), x4(:,:,:,:), y4(:,:,:,:)
        real(real32), allocatable :: x7(:,:,:,:,:,:,:), y7(:,:,:,:,:,:,:)
        type(mlx_array)           :: a
        integer(int64)            :: n
        integer                   :: st, st2, nd
        write(*,'(A)') 'test_identity_real32'
        call set_fixed_seed(11)
        flat = random_r32(36)
        x0 = flat(1)
        a  = mlx_from(x0)
        call mlx_to(y0, a, status=st)
        nd = a%ndim()
        call assert_true(st == 0 .and. bits_equal(x0, y0) .and. nd == 0, &
            &device_name(dev)//': float32 rank 0 round-trips byte for byte')
        x1 = flat(1:7)
        a  = mlx_from(x1)
        allocate(y1(7))
        call mlx_to(y1, a, status=st)
        call assert_true(st == 0 .and. all(bits_equal(x1, y1)), device_name(dev)//': float32 rank 1 via mlx_to')
        deallocate(y1)
        call mlx_to_alloc(y1, a, status=st2)
        call assert_true(st2 == 0 .and. all(bits_equal(x1, y1)), device_name(dev)//': float32 rank 1 via mlx_to_alloc')
        x2 = reshape(flat(1:15), [3, 5])
        a  = mlx_from(x2)
        call mlx_to_alloc(y2, a, status=st)
        call assert_true(st == 0 .and. all(shape(y2) == [3, 5]) .and. all(bits_equal(x2, y2)), &
            &device_name(dev)//': float32 rank 2 (3,5) round-trips')
        x3 = reshape(flat(1:30), [3, 2, 5])
        a  = mlx_from(x3)
        call mlx_to_alloc(y3, a, status=st)
        call assert_true(st == 0 .and. all(shape(y3) == [3, 2, 5]) .and. all(bits_equal(x3, y3)), &
            &device_name(dev)//': float32 rank 3 (3,2,5) round-trips')
        x4 = reshape(flat(1:30), [2, 3, 1, 5])
        a  = mlx_from(x4)
        call mlx_to_alloc(y4, a, status=st)
        call assert_true(st == 0 .and. all(shape(y4) == [2, 3, 1, 5]) .and. all(bits_equal(x4, y4)), &
            &device_name(dev)//': float32 rank 4 (2,3,1,5) round-trips')
        x7 = reshape(flat(1:36), [2, 1, 3, 1, 2, 1, 3])
        a  = mlx_from(x7)
        call mlx_to_alloc(y7, a, status=st)
        call assert_true(st == 0 .and. all(shape(y7) == [2, 1, 3, 1, 2, 1, 3]) .and. all(bits_equal(x7, y7)), &
            &device_name(dev)//': float32 rank 7 (2,1,3,1,2,1,3) round-trips')
        nd = a%kind()
        n  = a%size()
        call assert_true(nd == MLX_DTYPES%float32 .and. n == 36_int64, &
            &device_name(dev)//': a float32 array reports its kind and size')
    end subroutine test_identity_real32

    ! the other five kinds at ranks 0, 2 (3,5) and 3 (3,2,5); float64 on the CPU device only
    subroutine test_identity_kinds( dev )
        integer, intent(in) :: dev
        integer(int64)               :: bits(30)
        real(real64)                 :: d0, e0
        real(real64)                 :: d2(3, 5), d3(3, 2, 5)
        real(real64),    allocatable :: e2(:,:), e3(:,:,:)
        complex(real32)              :: c0, f0
        complex(real32)              :: c2(3, 5), c3(3, 2, 5)
        complex(real32), allocatable :: f2(:,:), f3(:,:,:)
        integer(int32)               :: i0, j0
        integer(int32)               :: i2(3, 5), i3(3, 2, 5)
        integer(int32),  allocatable :: j2(:,:), j3(:,:,:)
        integer(int64)               :: k0, l0
        integer(int64)               :: k2(3, 5), k3(3, 2, 5)
        integer(int64),  allocatable :: l2(:,:), l3(:,:,:)
        logical(c_bool)              :: b0, g0
        logical(c_bool)              :: b2(3, 5), b3(3, 2, 5)
        logical(c_bool), allocatable :: g2(:,:), g3(:,:,:)
        type(mlx_array)              :: a
        integer                      :: st, s2, s3, dkind
        write(*,'(A)') 'test_identity_kinds'
        call set_fixed_seed(12)
        bits = random_i64(30)
        if( dev == MLX_DEVICES%cpu )then
            d0 = transfer(bits(1), d0)
            a  = mlx_from(d0)
            call mlx_to(e0, a, status=st)
            d2 = reshape(transfer(bits(1:15), 1._real64, 15), [3, 5])
            a  = mlx_from(d2)
            call mlx_to_alloc(e2, a, status=s2)
            d3 = reshape(transfer(bits(1:30), 1._real64, 30), [3, 2, 5])
            a  = mlx_from(d3)
            call mlx_to_alloc(e3, a, status=s3)
        dkind = a%kind()
            call assert_true(st == 0 .and. s2 == 0 .and. s3 == 0 .and. bits_equal(d0, e0) .and. &
                &all(bits_equal(d2, e2)) .and. all(bits_equal(d3, e3)) .and. dkind == MLX_DTYPES%float64, &
                &device_name(dev)//': float64 ranks 0, 2, 3 round-trip byte for byte')
        endif
        c0 = transfer(bits(2), c0)
        a  = mlx_from(c0)
        call mlx_to(f0, a, status=st)
        c2 = reshape(transfer(bits(1:15), (1._real32, 0._real32), 15), [3, 5])
        a  = mlx_from(c2)
        call mlx_to_alloc(f2, a, status=s2)
        c3 = reshape(transfer(bits(1:30), (1._real32, 0._real32), 30), [3, 2, 5])
        a  = mlx_from(c3)
        call mlx_to_alloc(f3, a, status=s3)
        dkind = a%kind()
        call assert_true(st == 0 .and. s2 == 0 .and. s3 == 0 .and. bits_equal(c0, f0) .and. &
            &all(bits_equal(c2, f2)) .and. all(bits_equal(c3, f3)) .and. dkind == MLX_DTYPES%complex64, &
            &device_name(dev)//': complex64 ranks 0, 2, 3 round-trip byte for byte')
        i0 = int(ibits(bits(3), 0, 31), int32)
        a  = mlx_from(i0)
        call mlx_to(j0, a, status=st)
        i2 = reshape(int(ibits(bits(1:15), 0, 31), int32), [3, 5])
        a  = mlx_from(i2)
        call mlx_to_alloc(j2, a, status=s2)
        i3 = reshape(int(ibits(bits(1:30), 0, 31), int32), [3, 2, 5])
        a  = mlx_from(i3)
        call mlx_to_alloc(j3, a, status=s3)
        dkind = a%kind()
        call assert_true(st == 0 .and. s2 == 0 .and. s3 == 0 .and. i0 == j0 .and. all(i2 == j2) .and. &
            &all(i3 == j3) .and. dkind == MLX_DTYPES%int32, device_name(dev)//': int32 ranks 0, 2, 3 round-trip')
        k0 = bits(4)
        a  = mlx_from(k0)
        call mlx_to(l0, a, status=st)
        k2 = reshape(bits(1:15), [3, 5])
        a  = mlx_from(k2)
        call mlx_to_alloc(l2, a, status=s2)
        k3 = reshape(bits(1:30), [3, 2, 5])
        a  = mlx_from(k3)
        call mlx_to_alloc(l3, a, status=s3)
        dkind = a%kind()
        call assert_true(st == 0 .and. s2 == 0 .and. s3 == 0 .and. k0 == l0 .and. all(k2 == l2) .and. &
            &all(k3 == l3) .and. dkind == MLX_DTYPES%int64, device_name(dev)//': int64 ranks 0, 2, 3 round-trip')
        b0 = .true.
        a  = mlx_from(b0)
        call mlx_to(g0, a, status=st)
        b2 = reshape(logical(btest(bits(1:15), 7), c_bool), [3, 5])
        a  = mlx_from(b2)
        call mlx_to_alloc(g2, a, status=s2)
        b3 = reshape(logical(btest(bits(1:30), 9), c_bool), [3, 2, 5])
        a  = mlx_from(b3)
        call mlx_to_alloc(g3, a, status=s3)
        dkind = a%kind()
        call assert_true(st == 0 .and. s2 == 0 .and. s3 == 0 .and. (b0 .eqv. g0) .and. all(b2 .eqv. g2) .and. &
            &all(b3 .eqv. g3) .and. dkind == MLX_DTYPES%bool, device_name(dev)//': bool ranks 0, 2, 3 round-trip')
    end subroutine test_identity_kinds

    ! strided sections in and out (the compiler copies in and out of the contiguous dummies), odd sizes, a
    ! zero-size array, and a never-assigned mlx_array assigned over a live one
    subroutine test_sections_and_empty
        real(real32)              :: x(7, 6), y(10, 6), empty(0)
        real(real32), allocatable :: z(:)
        type(mlx_array)           :: a, unset
        integer(int64)            :: n
        integer, allocatable      :: shp(:)
        integer                   :: st, live, now
        logical                   :: held
        write(*,'(A)') 'test_sections_and_empty'
        call set_fixed_seed(13)
        x = reshape(random_r32(42), [7, 6])
        y = 0._real32
        a = mlx_from(x(1:7:2, 2:6))
        call assert_true(all(a%shape() == [4, 5]), 'a strided section reaches MLX with its own shape')
        call mlx_to(y(1:10:3, 2:6), a, status=st)
        call assert_true(st == 0 .and. all(bits_equal(y(1:10:3, 2:6), x(1:7:2, 2:6))), &
            &'a strided section in and a strided section out keep every byte')
        call assert_true(all(bits_equal(y(2:10:3, :), 0._real32)) .and. all(bits_equal(y(:, 1), 0._real32)), &
            &'elements outside the output section are untouched')
        a = mlx_from(empty)
        n   = a%size()
        shp = a%shape()
        call assert_true(n == 0_int64 .and. all(shp == [0]), 'a zero-size array is an empty MLX array')
        call mlx_to_alloc(z, a, status=st)
        call assert_true(st == 0 .and. size(z) == 0, 'a zero-size array comes back with size 0')
        live = mlx_live_count()
        a    = unset
        held = mlx_is_live(a)
        now  = mlx_live_count()
        call assert_true(.not. held .and. now == live-1, &
            &'a never-assigned mlx_array assigned over a live one frees its object and leaves it empty')
    end subroutine test_sections_and_empty

    ! (3,5) reaches MLX as [5,3]; a transposed view holds the transpose and is no view of Fortran order; mlx_to
    ! copies it into its own shape or a vector of its size, never into another shape of that size
    subroutine test_memory_order
        real(real32)              :: x(3, 5), y(5, 3), yy(3, 5), flat(15)
        real(real32), pointer     :: p(:,:)
        type(mlx_array)           :: a, t
        integer(c_int), pointer   :: cs(:)
        integer                   :: st, i, j
        write(*,'(A)') 'test_memory_order'
        do j = 1, 5
            do i = 1, 3
                x(i, j) = real(10 * i + j, real32)
            end do
        end do
        a = mlx_from(x)
        call c_f_pointer(mlxc_array_shape(mlxf_handle(a, 'test')), cs, [2])
        call assert_true(mlxc_array_ndim(mlxf_handle(a, 'test')) == 2 .and. all(cs == [5, 3]), &
            &'a Fortran (3,5) array reaches MLX as shape [5,3] over the same bytes')
        call assert_true(all(a%shape() == [3, 5]), 'a%shape() returns the Fortran shape [3,5]')
        call mlxf_unary(t, mlxc_transpose, a, 'test')
        call assert_true(all(t%shape() == [5, 3]), 'the transpose has the Fortran shape [5,3]')
        call mlx_to(y, t, status=st)
        call assert_true(st == 0 .and. all(bits_equal(y, transpose(x))), &
            &'copying out the transposed view gives Fortran''s transpose')
        yy = 0._real32
        call mlx_to(yy, t, status=st)
        call assert_true(st /= 0 .and. all(bits_equal(yy, 0._real32)), &
            &'a (3,5) destination for the (5,3) transpose is refused and left untouched')
        call assert_true(index(mlx_last_error(), 'differ in shape') > 0, 'and the message says the shapes differ')
        call mlx_to(flat, t, status=st)
        call assert_true(st == 0 .and. all(bits_equal(flat, reshape(transpose(x), [15]))), &
            &'a rank-1 destination of the same size takes the transpose in Fortran element order')
        nullify(p)
        call mlx_view(t, p, status=st)
        call assert_true(st /= 0 .and. .not. associated(p), 'mlx_view of a non-contiguous array returns a status')
        call assert_true(index(mlx_last_error(), 'not contiguous') > 0, 'and the message says it is not contiguous')
    end subroutine test_memory_order

    ! a view of an evaluated array survives unrelated evaluations
    subroutine test_view_survives
        real(real32)          :: x(3, 5), z(16)
        real(real32), pointer :: p(:,:)
        type(mlx_array)       :: a, b, o
        integer               :: st, k
        logical               :: ok
        write(*,'(A)') 'test_view_survives'
        call set_fixed_seed(14)
        x = reshape(random_r32(15), [3, 5])
        z = 0.5_real32
        a = mlx_from(x)
        b = mlx_from(z)
        call mlx_view(a, p, status=st)
        call assert_true(st == 0 .and. associated(p), 'an evaluated row-contiguous array can be viewed')
        if( .not. associated(p) ) return
        call assert_true(all(shape(p) == [3, 5]) .and. all(bits_equal(p, x)), 'the view shows the array in Fortran order')
        ok = .true.
        do k = 1, 20
            o = exp(b*2.0) + b
            call mlx_eval(o)
            ok = ok .and. all(bits_equal(p, x))
        end do
        call assert_true(ok, 'the view survives twenty unrelated evaluations')
    end subroutine test_view_survives

    ! the failures of the checked procedures return a status and leave the pointer disassociated
    subroutine test_checked_failures
        real(real32),     target      :: x(3, 5), empty(0), x8(1, 1, 1, 1, 1, 1, 1, 1)
        real(real32),     pointer     :: p2(:,:), p1(:), p3(:,:,:), p8(:,:,:,:,:,:,:,:)
        real(real32),     allocatable :: col(:,:), row(:,:), big(:,:)
        real(real64),     allocatable :: keep64(:,:)
        real(real32),     allocatable :: keep3(:,:,:)
        character(len=:), allocatable :: msg
        type(mlx_array)               :: a, ca, cb
        integer                       :: st
        write(*,'(A)') 'test_checked_failures'
        x  = 1.0_real32
        x8 = 1.0_real32
        p2 => x
        a  = mlx_alloc([3, 5], 1.0_real32, p1, status=st)
        call assert_true(st /= 0 .and. .not. associated(p1), &
            &'mlx_alloc with a view whose rank differs from the shape returns a status and no view')
        ! the byte count at the edge of what a size holds: one side is refused before any allocation, the
        ! other is representable and fails in the allocator; neither returns a view
        p3 => null()
        a  = mlx_alloc([2**30, 2**29, 7], 1.0_real32, p3, status=st)
        msg = mlx_last_error()
        call assert_true(st /= 0 .and. .not. associated(p3) .and. index(msg, 'not representable') > 0, &
            &'mlx_alloc refuses a shape whose size in bytes does not fit before allocating')
        a  = mlx_alloc([2**30, 2**29, 3], 1.0_real32, p3, status=st)
        msg = mlx_last_error()
        call assert_true(st /= 0 .and. .not. associated(p3) .and. index(msg, 'posix_memalign') > 0, &
            &'mlx_alloc of a representable size no host holds returns the allocator''s failure')
        a  = mlx_alloc([3, 5, 2], 1.0_real32, p3, status=st)
        call assert_true(st == 0 .and. associated(p3), 'mlx_alloc of an ordinary shape still succeeds')
        ! a pointer of a rank above 7, associated before the call, is null after any refusal
        p8 => x8
        a  = mlx_alloc([1, 1, 1, 1, 1, 1, 1, 1], 1.0_real32, p8, status=st)
        call assert_true(st /= 0 .and. .not. associated(p8), &
            &'mlx_alloc refuses a rank above 7 and disassociates the pointer')
        a = mlx_from(empty)
        call mlx_view(a, p1, status=st)
        call assert_true(st /= 0 .and. .not. associated(p1), 'mlx_view of an array without elements returns a status')
        a = mlx_from(x)
        p8 => x8
        call mlx_view(a, p8, status=st)
        call assert_true(st /= 0 .and. .not. associated(p8), &
            &'mlx_view with a pointer of a rank above 7 returns a status and disassociates the pointer')
        p1 => x(:, 1)
        call mlx_view(a, p1, status=st)
        call assert_true(st /= 0 .and. .not. associated(p1), &
            &'mlx_view with a pointer of the wrong rank returns a status and disassociates the pointer')
        call mlx_view(a, p2, status=st)
        call assert_true(st == 0 .and. associated(p2), 'the same array viewed at its own rank succeeds')
        ! a destination no host can allocate: a lazy broadcast of 2**48 float32 (1 PiB), never evaluated
        allocate(col(2**24, 1), row(1, 2**24), source=0.0_real32)
        ca = mlx_from(col)
        cb = mlx_from(row)
        a  = ca + cb
        call mlx_to_alloc(big, a, status=st)
        msg = mlx_last_error()
        call assert_true(st /= 0 .and. .not. allocated(big) .and. index(msg, 'could not be allocated') > 0, &
            &'mlx_to_alloc to a destination that cannot be allocated returns a status and a message')
        ! a failed mlx_to_alloc leaves an allocated destination as it was: wrong kind, wrong rank, no memory
        allocate(keep64(2, 2), source=7._real64)
        a = mlx_from(x)
        call mlx_to_alloc(keep64, a, status=st)
        call assert_true(st /= 0 .and. allocated(keep64), 'mlx_to_alloc of the wrong kind returns a status')
        if( allocated(keep64) )then
            call assert_true(all(shape(keep64) == [2, 2]) .and. all(bits_equal(keep64, 7._real64)), &
                &'mlx_to_alloc of the wrong kind leaves the destination allocated with its values')
        endif
        allocate(keep3(2, 1, 2), source=5._real32)
        call mlx_to_alloc(keep3, a, status=st)
        call assert_true(st /= 0 .and. allocated(keep3), 'mlx_to_alloc of the wrong rank returns a status')
        if( allocated(keep3) )then
            call assert_true(all(shape(keep3) == [2, 1, 2]) .and. all(bits_equal(keep3, 5._real32)), &
                &'mlx_to_alloc of the wrong rank leaves the destination allocated with its values')
        endif
        allocate(big(2, 3), source=3._real32)
        a = ca + cb
        call mlx_to_alloc(big, a, status=st)
        call assert_true(st /= 0 .and. allocated(big), 'mlx_to_alloc that cannot allocate returns a status')
        if( allocated(big) )then
            call assert_true(all(shape(big) == [2, 3]) .and. all(bits_equal(big, 3._real32)), &
                &'mlx_to_alloc that cannot allocate leaves an allocated destination with its values')
        endif
        a = mlx_from(x)
        call mlx_to_alloc(big, a, status=st)
        call assert_true(st == 0 .and. all(shape(big) == [3, 5]) .and. all(bits_equal(big, x)), &
            &'mlx_to_alloc replaces an allocated destination when it succeeds')
    end subroutine test_checked_failures

    ! int8 and int16 at ranks 0, 2 (3,5) and 3 (3,2,5) through mlx_from, mlx_to and mlx_to_alloc, with the
    ! extreme values; their views and their mlx_alloc buffers
    subroutine test_small_integer_kinds( dev )
        integer, intent(in) :: dev
        integer(int64)               :: bits(30)
        integer(int8)                :: i0, j0
        integer(int8)                :: i2(3, 5), i3(3, 2, 5), back8(5)
        integer(int8),  allocatable  :: j2(:,:), j3(:,:,:)
        integer(int8),  pointer      :: p8(:,:), v8(:)
        integer(int16)               :: k0, l0
        integer(int16)               :: k2(3, 5), k3(3, 2, 5), back(7)
        integer(int16), allocatable  :: l2(:,:), l3(:,:,:)
        integer(int16), pointer      :: p16(:,:,:), v16(:)
        type(mlx_array)              :: a
        integer                      :: st, s2, s3, dkind, i
        logical                      :: ok
        write(*,'(A)') 'test_small_integer_kinds'
        call set_fixed_seed(21)
        bits = random_i64(30)
        i0 = int(-128, int8)
        a  = mlx_from(i0)
        call mlx_to(j0, a, status=st)
        i2 = reshape(int(ibits(bits(1:15), 3, 8)-128_int64, int8), [3, 5])
        i2(1, 1) = huge(1_int8)
        i2(2, 1) = int(-128, int8)
        a  = mlx_from(i2)
        call mlx_to_alloc(j2, a, status=s2)
        call mlx_view(a, p8, status=s3)
        ok = s3 == 0 .and. associated(p8)
        if( ok ) ok = all(shape(p8) == [3, 5])
        if( ok ) ok = all(p8 == i2)
        call assert_true(ok, device_name(dev)//': an int8 array can be viewed in Fortran order')
        i3 = reshape(int(ibits(bits(1:30), 11, 8)-128_int64, int8), [3, 2, 5])
        a  = mlx_from(i3)
        call mlx_to_alloc(j3, a, status=s3)
        dkind = a%kind()
        call assert_true(st == 0 .and. s2 == 0 .and. s3 == 0 .and. i0 == j0 .and. all(i2 == j2) .and. &
            &all(i3 == j3) .and. dkind == MLX_DTYPES%int8, device_name(dev)//': int8 ranks 0, 2, 3 round-trip')
        k0 = int(-32768, int16)
        a  = mlx_from(k0)
        call mlx_to(l0, a, status=st)
        k2 = reshape(int(ibits(bits(1:15), 5, 16)-32768_int64, int16), [3, 5])
        k2(1, 1) = huge(1_int16)
        k2(2, 1) = int(-32768, int16)
        a  = mlx_from(k2)
        call mlx_to_alloc(l2, a, status=s2)
        k3 = reshape(int(ibits(bits(1:30), 17, 16)-32768_int64, int16), [3, 2, 5])
        a  = mlx_from(k3)
        call mlx_to_alloc(l3, a, status=s3)
        dkind = a%kind()
        call assert_true(st == 0 .and. s2 == 0 .and. s3 == 0 .and. k0 == l0 .and. all(k2 == l2) .and. &
            &all(k3 == l3) .and. dkind == MLX_DTYPES%int16, device_name(dev)//': int16 ranks 0, 2, 3 round-trip')
        call mlx_view(a, p16, status=st)
        ok = st == 0 .and. associated(p16)
        if( ok ) ok = all(shape(p16) == [3, 2, 5])
        if( ok ) ok = all(p16 == k3)
        call assert_true(ok, device_name(dev)//': an int16 array can be viewed in Fortran order')
        a = mlx_alloc([7], 0_int16, v16, status=st)
        ok = st == 0 .and. associated(v16)
        if( ok )then
            v16 = [(int(1000*i-4000, int16), i=1, 7)]
            call mlx_to(back, a, status=st)
            dkind = a%kind()
            ok = st == 0 .and. all(back == [(int(1000*i-4000, int16), i=1, 7)]) .and. dkind == MLX_DTYPES%int16
        endif
        call assert_true(ok, device_name(dev)//': data written through the view of an int16 mlx_alloc is the array''s')
        a = mlx_alloc([5], 0_int8, v8, status=st)
        ok = st == 0 .and. associated(v8)
        if( ok )then
            v8 = [(int(20*i-60, int8), i=1, 5)]
            call mlx_to(back8, a, status=st)
            dkind = a%kind()
            ok = st == 0 .and. all(back8 == [(int(20*i-60, int8), i=1, 5)]) .and. dkind == MLX_DTYPES%int8
        endif
        call assert_true(ok, device_name(dev)//': data written through the view of an int8 mlx_alloc is the array''s')
        a = mlx_from(k2)
        call mlx_to(j2, a, status=st)
        call assert_true(st /= 0, device_name(dev)//': mlx_to of an int16 array into an int8 array is refused with a status')
    end subroutine test_small_integer_kinds

    ! mlx_item of every transfer kind, and its checked refusals
    subroutine test_item( dev )
        integer, intent(in) :: dev
        type(mlx_array) :: a
        real(real32)    :: r4
        real(real64)    :: r8
        complex(real32) :: c4
        integer(int8)   :: i1
        integer(int16)  :: i2
        integer(int32)  :: i4
        integer(int64)  :: i8
        logical(c_bool) :: l1
        integer         :: st
        write(*,'(A)') 'test_item'
        a = mlx_from(1.5_real32)
        call mlx_item(a, r4, status=st)
        call assert_true(st == 0 .and. bits_equal(r4, 1.5_real32), device_name(dev)//': mlx_item returns a float32 element')
        a = mlx_from([2.5_real32])
        call mlx_item(a, r4, status=st)
        call assert_true(st == 0 .and. bits_equal(r4, 2.5_real32), device_name(dev)//': mlx_item takes one element of any rank')
        a = mlx_from([1._real32, 2._real32, 4._real32])
        a = sum(a)
        call mlx_item(a, r4)
        call assert_true(bits_equal(r4, 7._real32), device_name(dev)//': mlx_item evaluates a lazy rank-0 result')
        a = mlx_from(cmplx(1.25_real32, -2.5_real32, real32))
        call mlx_item(a, c4, status=st)
        call assert_true(st == 0 .and. bits_equal(c4, cmplx(1.25_real32, -2.5_real32, real32)), &
            &device_name(dev)//': mlx_item returns a complex64 element')
        a = mlx_from(int(-128, int8))
        call mlx_item(a, i1, status=st)
        call assert_true(st == 0 .and. i1 == int(-128, int8), device_name(dev)//': mlx_item returns an int8 element')
        a = mlx_from(int(-32768, int16))
        call mlx_item(a, i2, status=st)
        call assert_true(st == 0 .and. i2 == int(-32768, int16), device_name(dev)//': mlx_item returns an int16 element')
        a = mlx_from(-huge(1_int32))
        call mlx_item(a, i4, status=st)
        call assert_true(st == 0 .and. i4 == -huge(1_int32), device_name(dev)//': mlx_item returns an int32 element')
        a = mlx_from(huge(1_int64)-7_int64)
        call mlx_item(a, i8, status=st)
        call assert_true(st == 0 .and. i8 == huge(1_int64)-7_int64, device_name(dev)//': mlx_item returns an int64 element')
        a = mlx_from(.true._c_bool)
        call mlx_item(a, l1, status=st)
        call assert_true(st == 0 .and. l1, device_name(dev)//': mlx_item returns a boolean element')
        if( dev == MLX_DEVICES%cpu )then
            a = mlx_from(0.1_real64)
            call mlx_item(a, r8, status=st)
            call assert_true(st == 0 .and. bits_equal(r8, 0.1_real64), device_name(dev)//': mlx_item returns a float64 element')
        endif
        a = mlx_from(3_int32)
        r4 = 9._real32
        call mlx_item(a, r4, status=st)
        call assert_true(st /= 0 .and. bits_equal(r4, 0._real32), &
            &device_name(dev)//': mlx_item into another kind is refused with a status and converts nothing')
        a = mlx_from([1._real32, 2._real32])
        call mlx_item(a, r4, status=st)
        call assert_true(st /= 0, device_name(dev)//': mlx_item of two elements is refused with a status')
    end subroutine test_item

    ! the dtypes that exist on the device only: mlx_astype reaches them, kind() names them, values survive the
    ! way back, and no Fortran array takes them
    subroutine test_device_dtypes( dev )
        integer, intent(in) :: dev
        integer, parameter :: CODES(6) = [MLX_DTYPES%uint8, MLX_DTYPES%uint16, MLX_DTYPES%uint32, MLX_DTYPES%uint64, &
            &MLX_DTYPES%float16, MLX_DTYPES%bfloat16]
        type(mlx_array)    :: a, u, b
        integer(int32)     :: x(5), y(5)
        real(real32)       :: z(5)
        integer            :: c, st
        logical            :: ok
        write(*,'(A)') 'test_device_dtypes'
        x = [0, 1, 2, 100, 255]
        a = mlx_from(x)
        ok = .true.
        do c = 1, size(CODES)
            u = mlx_astype(a, CODES(c))
            if( u%kind() /= CODES(c) ) ok = .false.
            b = mlx_astype(u, MLX_DTYPES%int32)
            call mlx_to(y, b, status=st)
            if( st /= 0 .or. any(y /= x) ) ok = .false.
        end do
        call assert_true(ok, device_name(dev)//': unsigned integers and 16-bit floats hold small whole numbers exactly')
        u = mlx_astype(a, MLX_DTYPES%uint8)
        call mlx_to(y, u, status=st)
        call assert_true(st /= 0, device_name(dev)//': mlx_to of a uint8 array into an int32 array is refused with a status')
        a = mlx_from([-1_int32])
        u = mlx_astype(a, MLX_DTYPES%uint8)
        u = mlx_astype(u, MLX_DTYPES%int32)
        call mlx_to(y(1:1), u, status=st)
        call assert_true(st == 0 .and. y(1) == 255, device_name(dev)//': -1 as uint8 is 255 (negative control: the dtype is unsigned)')
        a = mlx_from([0.1_real32, 1._real32, 1.5_real32, 2._real32, 1024._real32])
        u = mlx_astype(a, MLX_DTYPES%float16)
        u = mlx_astype(u, MLX_DTYPES%float32)
        call mlx_to(z, u, status=st)
        call assert_true(st == 0 .and. abs(z(1)-0.1_real32) > 0._real32 .and. abs(z(1)-0.1_real32) < 1.e-4_real32 .and. &
            &bits_equal(z(3), 1.5_real32), device_name(dev)//': float16 rounds 0.1 to half precision and keeps 1.5')
    end subroutine test_device_dtypes

    ! the leak gate of the transfer kinds: every movement of int8 and int16 data and mlx_item of every kind,
    ! 10,000 times, leaves the active memory, the live count and the stale releases where they were
    subroutine test_kind_leaks( dev )
        integer, intent(in) :: dev
        integer(int64) :: mem0
        integer        :: it, live0, stale0
        write(*,'(A)') 'test_kind_leaks'
        call kind_leak_body(dev)
        call mlx_synchronize()
        call mlx_clear_cache()
        mem0 = mlx_active_memory()
        live0 = mlx_live_count()
        stale0 = registry_stale_releases()
        do it = 1, NITER
            call kind_leak_body(dev)
        end do
        call mlx_synchronize()
        call mlx_clear_cache()
        call assert_true(mem0 == mlx_active_memory(), device_name(dev)//': the transfer-kind loop returns active memory exactly')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': the transfer-kind loop returns live handles exactly')
        call assert_int(stale0, registry_stale_releases(), device_name(dev)//': the transfer-kind loop has no stale release')
    end subroutine test_kind_leaks

    ! one iteration: int8 and int16 in, out, allocated, viewed and borrowed; one element of every kind
    subroutine kind_leak_body( dev )
        integer, intent(in) :: dev
        type(mlx_array)             :: a, b, u
        integer(int8)               :: x8(4, 3), y8(4, 3), e8
        integer(int8),  allocatable :: z8(:,:)
        integer(int8),  pointer     :: p8(:,:), v8(:)
        integer(int16)              :: x16(4, 3), y16(4, 3), e16
        integer(int16), allocatable :: z16(:,:)
        integer(int16), pointer     :: p16(:,:), v16(:)
        real(real32)                :: r4
        real(real64)                :: r8
        complex(real32)             :: c4
        integer(int32)              :: i4
        integer(int64)              :: i8
        logical(c_bool)             :: l1
        integer                     :: st
        x8 = 3_int8
        x16 = 300_int16
        a = mlx_from(x8)
        call mlx_to(y8, a, status=st)
        call mlx_to_alloc(z8, a, status=st)
        call mlx_view(a, p8, status=st)
        b = mlx_from(x16)
        call mlx_to(y16, b, status=st)
        call mlx_to_alloc(z16, b, status=st)
        call mlx_view(b, p16, status=st)
        a = mlx_alloc([8], 0_int8, v8, status=st)
        b = mlx_alloc([8], 0_int16, v16, status=st)
        u = mlx_astype(b, MLX_DTYPES%uint16)
        call mlx_eval(u)
        a = mlx_from(7_int8)
        call mlx_item(a, e8, status=st)
        a = mlx_from(7_int16)
        call mlx_item(a, e16, status=st)
        a = mlx_from(7_int32)
        call mlx_item(a, i4, status=st)
        a = mlx_from(7_int64)
        call mlx_item(a, i8, status=st)
        a = mlx_from(7._real32)
        call mlx_item(a, r4, status=st)
        a = mlx_from(cmplx(7._real32, 1._real32, real32))
        call mlx_item(a, c4, status=st)
        a = mlx_from(.true._c_bool)
        call mlx_item(a, l1, status=st)
        if( dev == MLX_DEVICES%cpu )then
            a = mlx_from(7._real64)
            call mlx_item(a, r8, status=st)
        endif
    end subroutine kind_leak_body

    ! which mlx_alloc sizes Metal takes without a copy (printed), and that the data written through the view
    ! is the array's either way
    subroutine test_zero_copy_table
        integer,      parameter   :: NSIZES = 11
        integer,      parameter   :: BYTES(NSIZES) = [1024, 4096, 16384, 20480, 49152, 100000, 1048576, 1052672, 16777216, &
            &67104768, 67108864]
        real(real32), pointer     :: view(:)
        real(real32), allocatable :: y(:)
        type(mlx_array)           :: a
        integer                   :: k, i, n, st
        logical                   :: zc, ok
        write(*,'(A)') 'test_zero_copy_table'
        write(*,'(A)') '    bytes      multiple_of_16KiB  zero_copy'
        do k = 1, NSIZES
            n = BYTES(k) / 4
            a = mlx_alloc([n], 1.0_real32, view, status=st, zero_copy=zc)
            ok = st == 0 .and. associated(view)
            if( ok )then
                do i = 1, n
                    view(i) = real(i, real32)
                end do
                call mlx_to_alloc(y, a, status=st)
                ok = st == 0 .and. size(y) == n
                if( ok ) ok = all(bits_equal(y, view))
            endif
            write(*,'(4X,I10,1X,L18,1X,L10)') BYTES(k), mod(BYTES(k), 16384) == 0, zc
            call assert_true(ok, 'the data written through the view of mlx_alloc is the array''s')
            call a%kill()
        end do
    end subroutine test_zero_copy_table

    ! the operation modules' expressions (reductions, matmul, FFTs), evaluated 10,000 times per device,
    ! leave the live count and active memory where they were
    subroutine test_operation_leaks
        type(mlx_array) :: a
        real(real32)    :: x(4, 3)
        integer         :: family, it, live0, stale0
        integer(int64)  :: mem0
        write(*,'(a)') 'test_operation_leaks'
        x = 0.25_real32
        a = mlx_from(x)
        do family = 1, 3
            call operation_leak_body(a, family)
            call mlx_synchronize()
            call mlx_clear_cache()
            mem0 = mlx_active_memory()
            live0 = mlx_live_count()
            stale0 = registry_stale_releases()
            do it = 1, NITER
                call operation_leak_body(a, family)
            end do
            call mlx_synchronize()
            call mlx_clear_cache()
            call assert_true(mem0 == mlx_active_memory(), 'operation loop returns active memory exactly')
            call assert_int(live0, mlx_live_count(), 'operation loop returns live handles exactly')
            call assert_int(stale0, registry_stale_releases(), 'operation loop has no stale release')
        end do
    end subroutine test_operation_leaks

    ! one evaluated expression of each operation family
    subroutine operation_leak_body( a, family )
        type(mlx_array), intent(in) :: a
        integer,         intent(in) :: family
        type(mlx_array) :: r
        select case(family)
            case(1)
                r = sum(sqrt(reshape(a, [4, 3])+2._real64), dim=1)
            case(2)
                r = matmul(transpose(a), a)
            case(3)
                r = mlx_irfft(mlx_rfft(a, 1), 1)
        end select
        call mlx_eval(r)
    end subroutine operation_leak_body

    ! a compiled function applied 10,000 times leaks no handle, stale release or byte, closures included
    subroutine test_compiled_leak
        type(mlx_function) :: f, g
        type(mlx_array)    :: a
        real(real32)       :: x(4, 3)
        integer            :: it, live0, stale0, entry_live, entry_stale
        integer(int64)     :: mem0, entry_mem
        write(*,'(a)') 'test_compiled_leak'
        call mlx_synchronize()
        call mlx_clear_cache()
        entry_live = mlx_live_count()
        entry_stale = registry_stale_releases()
        entry_mem = mlx_active_memory()
        x = 0.25_real32
        a = mlx_from(x)
        f = mlx_function(leak_callback)
        g = mlx_compile(f, shapeless=.true.)
        call compiled_leak_body(g, a)
        call mlx_synchronize()
        call mlx_clear_cache()
        live0 = mlx_live_count()
        stale0 = registry_stale_releases()
        mem0 = mlx_active_memory()
        do it = 1, NITER
            call compiled_leak_body(g, a)
        end do
        call mlx_synchronize()
        call mlx_clear_cache()
        call assert_int(live0, mlx_live_count(), 'compiled-call loop returns live handles exactly')
        call assert_int(stale0, registry_stale_releases(), 'compiled-call loop has no stale release')
        call assert_true(mem0 == mlx_active_memory(), 'compiled-call loop returns active memory exactly')
        call g%kill()
        call f%kill()
        call a%kill()
        call mlx_synchronize()
        call mlx_clear_cache()
        call assert_int(entry_live, mlx_live_count(), 'compiled closure teardown returns live handles exactly')
        call assert_int(entry_stale, registry_stale_releases(), 'compiled closure teardown has no stale release')
        call assert_true(entry_mem == mlx_active_memory(), 'compiled closure teardown returns active memory exactly')
    end subroutine test_compiled_leak

    ! one compiled application, evaluated
    subroutine compiled_leak_body( f, a )
        type(mlx_function), intent(in) :: f
        type(mlx_array),    intent(in) :: a
        type(mlx_array), allocatable :: outputs(:)
        call f%apply([a], outputs)
        call mlx_eval(outputs)
    end subroutine compiled_leak_body

    ! mlx_from_checked without a failure against mlx_from: status 0, the same kind, shape and bytes for every
    ! transfer kind, a scalar and an empty array; one array built by each and no evaluation; a result that held
    ! an array holds the new one, and nothing is left alive
    subroutine test_from_checked( dev )
        integer, intent(in) :: dev
        real(real32)                 :: x(3, 2, 4), xs, e(0)
        real(real32),    allocatable :: yt(:,:,:), yc(:,:,:)
        real(real64)                 :: d(5)
        real(real64),    allocatable :: dt(:), dc(:)
        complex(real32)              :: z(4, 3)
        complex(real32), allocatable :: zt(:,:), zc(:,:)
        integer(int8)                :: i1(6)
        integer(int8),   allocatable :: i1t(:), i1c(:)
        integer(int16)               :: i2(6)
        integer(int16),  allocatable :: i2t(:), i2c(:)
        integer(int32)               :: i4(2, 3)
        integer(int32),  allocatable :: i4t(:,:), i4c(:,:)
        integer(int64)               :: i8(6), n0, n1, n2
        integer(int64),  allocatable :: i8t(:), i8c(:)
        logical(c_bool)              :: l(5)
        logical(c_bool), allocatable :: lt(:), lc(:)
        type(mlx_array)              :: t, c
        integer,         allocatable :: shp(:)
        integer                      :: st, s1, s2, k, live0
        logical                      :: same
        write(*,'(A)') 'test_from_checked'
        live0 = mlx_live_count()
        x  = reshape([(real(0.25_real64 * real(k, real64) - 1.7_real64, real32), k = 1, 24)], [3, 2, 4])
        d  = [(1._real64 / real(2 * k + 1, real64), k = 1, 5)]
        z  = reshape([(cmplx(real(k, real32), -0.5_real32 * real(k, real32), real32), k = 1, 12)], [4, 3])
        i1 = [(int(k - 4, int8), k = 1, 6)]
        i2 = [(int(1000 * k - 3500, int16), k = 1, 6)]
        i4 = reshape([(100000 * k - 350000, k = 1, 6)], [2, 3])
        i8 = [(int(k, int64) * 2_int64**40 - 7_int64, k = 1, 6)]
        l  = [(logical(mod(k, 2) == 0, c_bool), k = 1, 5)]
        xs = 2.5_real32
        t  = mlx_from(x)
        call mlx_eval(t)
        n0 = mlx_built_since_eval()
        t  = mlx_from(x)
        n1 = mlx_built_since_eval()
        call mlx_from_checked(x, c, st)
        n2 = mlx_built_since_eval()
        call assert_true(st == 0 .and. n1 - n0 == 1_int64 .and. n2 - n1 == 1_int64, device_name(dev)//&
            &': a checked upload builds one array, as mlx_from does, and evaluates nothing')
        same = same_form(t, c, MLX_DTYPES%float32)
        call mlx_to_alloc(yt, t, status=s1)
        call mlx_to_alloc(yc, c, status=s2)
        if( same ) same = s1 == 0 .and. s2 == 0
        if( same ) same = all(bits_equal(yt, yc)) .and. all(bits_equal(yc, x))
        call assert_true(same, device_name(dev)//': float32 rank 3: the checked upload is mlx_from''s, bit for bit')
        ! the result held the float32 array: it now holds the complex one
        t = mlx_from(z)
        call mlx_from_checked(z, c, st)
        same = same_form(t, c, MLX_DTYPES%complex64)
        same = same .and. st == 0
        call mlx_to_alloc(zt, t, status=s1)
        call mlx_to_alloc(zc, c, status=s2)
        if( same ) same = s1 == 0 .and. s2 == 0
        if( same ) same = all(bits_equal(zt, zc)) .and. all(bits_equal(zc, z))
        call assert_true(same, device_name(dev)//': complex64: the same, and a result that held an array holds '//&
            &'the new one')
        t = mlx_from(i4)
        call mlx_from_checked(i4, c, st)
        same = same_form(t, c, MLX_DTYPES%int32)
        same = same .and. st == 0
        call mlx_to_alloc(i4t, t, status=s1)
        call mlx_to_alloc(i4c, c, status=s2)
        if( same ) same = s1 == 0 .and. s2 == 0
        if( same ) same = all(i4t == i4c) .and. all(i4c == i4)
        call assert_true(same, device_name(dev)//': int32: the same')
        t = mlx_from(i1)
        call mlx_from_checked(i1, c, st)
        same = same_form(t, c, MLX_DTYPES%int8)
        same = same .and. st == 0
        call mlx_to_alloc(i1t, t, status=s1)
        call mlx_to_alloc(i1c, c, status=s2)
        if( same ) same = s1 == 0 .and. s2 == 0
        if( same ) same = all(i1t == i1c) .and. all(i1c == i1)
        call assert_true(same, device_name(dev)//': int8: the same')
        t = mlx_from(i2)
        call mlx_from_checked(i2, c, st)
        same = same_form(t, c, MLX_DTYPES%int16)
        same = same .and. st == 0
        call mlx_to_alloc(i2t, t, status=s1)
        call mlx_to_alloc(i2c, c, status=s2)
        if( same ) same = s1 == 0 .and. s2 == 0
        if( same ) same = all(i2t == i2c) .and. all(i2c == i2)
        call assert_true(same, device_name(dev)//': int16: the same')
        t = mlx_from(i8)
        call mlx_from_checked(i8, c, st)
        same = same_form(t, c, MLX_DTYPES%int64)
        same = same .and. st == 0
        call mlx_to_alloc(i8t, t, status=s1)
        call mlx_to_alloc(i8c, c, status=s2)
        if( same ) same = s1 == 0 .and. s2 == 0
        if( same ) same = all(i8t == i8c) .and. all(i8c == i8)
        call assert_true(same, device_name(dev)//': int64: the same')
        t = mlx_from(l)
        call mlx_from_checked(l, c, st)
        same = same_form(t, c, MLX_DTYPES%bool)
        same = same .and. st == 0
        call mlx_to_alloc(lt, t, status=s1)
        call mlx_to_alloc(lc, c, status=s2)
        if( same ) same = s1 == 0 .and. s2 == 0
        if( same ) same = all(lt .eqv. lc) .and. all(lc .eqv. l)
        call assert_true(same, device_name(dev)//': bool: the same')
        if( dev == MLX_DEVICES%cpu )then
            t = mlx_from(d)
            call mlx_from_checked(d, c, st)
            same = same_form(t, c, MLX_DTYPES%float64)
        same = same .and. st == 0
            call mlx_to_alloc(dt, t, status=s1)
            call mlx_to_alloc(dc, c, status=s2)
            if( same ) same = s1 == 0 .and. s2 == 0
            if( same ) same = all(bits_equal(dt, dc)) .and. all(bits_equal(dc, d))
            call assert_true(same, device_name(dev)//': float64: the same')
        endif
        call mlx_from_checked(xs, c, st)
        shp  = c%shape()
        same = st == 0 .and. size(shp) == 0
        xs   = 0._real32
        if( same ) call mlx_item(c, xs, status=st)
        call assert_true(same .and. st == 0 .and. bits_equal(xs, 2.5_real32), device_name(dev)//': a scalar '//&
            &'uploads as a rank-0 array')
        call mlx_from_checked(e, c, st)
        shp  = c%shape()
        same = st == 0 .and. size(shp) == 1
        if( same ) same = shp(1) == 0
        call assert_true(same, device_name(dev)//': an empty array uploads as an empty array')
        call t%kill()
        call c%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': nothing is left alive')
    end subroutine test_from_checked

    ! whether t and c have the same shape and both the kind dtype
    logical function same_form( t, c, dtype )
        type(mlx_array), intent(in) :: t, c
        integer,         intent(in) :: dtype
        integer, allocatable :: st(:), sc(:)
        integer              :: kt, kc
        kt = t%kind()
        kc = c%kind()
        st = t%shape()
        sc = c%shape()
        same_form = kt == dtype .and. kc == dtype .and. size(st) == size(sc)
        if( same_form ) same_form = all(st == sc)
    end function same_form

    ! the affine callback the compiled leak loop applies
    ! the count of arrays built since the last evaluation: one per operator of two arrays, back to 0 after each call
    ! that evaluates (mlx_eval, mlx_async_eval, mlx_to, mlx_to_alloc, mlx_view, mlx_item)
    subroutine test_built_count
        type(mlx_array)           :: a, b, c, d
        real(real32)              :: x(3), y(3), v
        real(real32), allocatable :: z(:)
        real(real32), pointer     :: p(:)
        integer(int64)            :: n0, n3
        integer                   :: st
        write(*,'(a)') 'test_built_count'
        x = [1._real32, 2._real32, 3._real32]
        a = mlx_from(x)
        call mlx_eval(a)
        n0 = mlx_built_since_eval()
        call build_three(a, b, c, d)
        n3 = mlx_built_since_eval()
        call assert_true(n0 == 0_int64 .and. n3 == 3_int64, 'none after mlx_eval, three after three operators of '//&
            &'two arrays')
        call mlx_eval(d)
        call assert_true(mlx_built_since_eval() == 0_int64, 'mlx_eval starts the count again')
        call build_three(a, b, c, d)
        call mlx_async_eval(d)
        call assert_true(mlx_built_since_eval() == 0_int64, 'mlx_async_eval starts the count again')
        call mlx_synchronize()
        call build_three(a, b, c, d)
        call mlx_to(y, d, status=st)
        n3 = mlx_built_since_eval()
        call assert_true(st == 0 .and. n3 == 0_int64, 'mlx_to starts the count again')
        call build_three(a, b, c, d)
        call mlx_to_alloc(z, d, status=st)
        n3 = mlx_built_since_eval()
        call assert_true(st == 0 .and. n3 == 0_int64, 'mlx_to_alloc starts the count again')
        call build_three(a, b, c, d)
        call mlx_view(d, p, status=st)
        n3 = mlx_built_since_eval()
        call assert_true(st == 0 .and. n3 == 0_int64, 'mlx_view starts the count again')
        nullify(p)
        call build_three(a, b, c, d)
        b = sum(d)
        call mlx_item(b, v, status=st)
        n3 = mlx_built_since_eval()
        call assert_true(st == 0 .and. n3 == 0_int64, 'mlx_item starts the count again')
        call mlx_to(z(1:2), d, status=st)
        call assert_true(st /= 0, 'a refused copy evaluates nothing')
        call build_three(a, b, c, d)
        call mlx_to(z(1:2), d, status=st)
        call assert_true(mlx_built_since_eval() == 3_int64, 'and leaves the count as it was')
    end subroutine test_built_count

    ! b = a + a, c = b * b, d = c - a: three operators of two arrays
    subroutine build_three( a, b, c, d )
        type(mlx_array), intent(in)    :: a
        type(mlx_array), intent(inout) :: b, c, d
        b = a + a
        c = b * b
        d = c - a
    end subroutine build_three

    ! a limit of 100: 100 operators build without a stop; with the count beyond the limit, adoptions with a status
    ! (a compiled function's trace, its outputs, a failing callback) return their statuses and never stop
    subroutine test_build_limit
        type(mlx_function)           :: f, g, h
        type(mlx_array)              :: a, b
        type(mlx_array), allocatable :: outputs(:)
        integer(int64)               :: n3
        integer                      :: i, previous, st, st2
        write(*,'(a)') 'test_build_limit'
        a = mlx_from([1._real32, 2._real32])
        call mlx_eval(a)
        call mlx_set_build_limit(100, previous=previous)
        call assert_int(0, previous, 'no limit is the default')
        do i = 1, 100
            b = a + a
        end do
        call assert_true(mlx_built_since_eval() == 100_int64, '100 operators build under a limit of 100')
        call mlx_set_build_limit(1)
        f = mlx_function(identity_callback)
        g = mlx_compile(f)
        call g%apply([a], outputs, status=st)
        h = mlx_function(failing_callback)
        call h%apply([a], outputs, status=st2)
        n3 = mlx_built_since_eval()
        call assert_true(st == 0 .and. st2 /= 0 .and. n3 > 1_int64, 'beyond the limit, a '//&
            &'compiled trace returns status 0 and a failing callback its failure, without a stop')
        call mlx_set_build_limit(0, previous=previous)
        call assert_int(1, previous, 'the previous limit is returned')
        call mlx_eval(a)
    end subroutine test_build_limit

    ! returns its input: builds no array of its own
    subroutine identity_callback( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        allocate(outputs(1))
        outputs(1) = inputs(1)
        status = 0
    end subroutine identity_callback

    ! fails through its status
    subroutine failing_callback( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        if( size(inputs) < 0 ) allocate(outputs(0))
        status = 1
    end subroutine failing_callback

    subroutine leak_callback( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        allocate(outputs(1))
        outputs(1) = inputs(1)*2._real32+1._real32
        status = 0
    end subroutine leak_callback

    ! the examples of the reference for the count of built arrays and its limit, each followed by the assertions
    ! that hold it
    subroutine test_examples
        type(mlx_array) :: a, b, c
        integer(int64)  :: n, left
        integer         :: i, old
        write(*,'(a)') 'test_examples'
        a = mlx_from([1._real32, 1._real32])
        !@example mlx_built_since_eval
        ! operators build a graph and compute nothing; the count says how much was built since the last evaluation
        call mlx_eval(a)
        b = a + a
        c = b * b
        n = mlx_built_since_eval()
        ! n is 2: two operators of two arrays (a scalar operand is an array too, and counts)
        !@endexample
        call assert_true(n == 2_int64, 'the example of mlx_built_since_eval')
        !@example mlx_set_build_limit
        ! a loop that evaluates at its batch boundary, under a limit that would stop it, with a clear message,
        ! if the evaluation were forgotten
        call mlx_set_build_limit(10000, previous=old)
        do i = 1, 100
            c = c * a
            if( mod(i, 50) == 0 ) call mlx_eval(c)
        end do
        call mlx_set_build_limit(old)
        !@endexample
        left = mlx_built_since_eval()
        call assert_true(left == 0_int64 .and. old == 0, 'the example of mlx_set_build_limit')
    end subroutine test_examples

end module mlxf_array_tester
