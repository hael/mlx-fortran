!@descr: tests of the comparison of derivatives (mlxf_test_grad): true derivatives pass, and custom rules that are not the derivative are refused by the comparison of their mode
! The function is x**3, elementwise, of a (4, 3) array in float64 and float32 on the CPU device. Its own derivative,
! given as a custom vjp or jvp, passes both comparisons; the same values in the transposed order, or scaled by a
! factor just above the floor, are refused by the comparison of the rule's mode and leave the other mode passing.
module mlxf_test_grad_tester
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf,                          only: mlx_array, mlx_function, mlx_custom_vjp, mlx_custom_function, reshape, &
                                         transpose, mlx_set_default_device, mlx_default_device, MLX_DEVICES
use mlxf_test_defs,                only: GRAD_FORWARD64, GRAD_REVERSE64, GRAD_FORWARD32, GRAD_REVERSE32, GRAD_MODES
use mlxf_test_grad,                only: grad_forward_error, grad_reverse_error, check_grad
use mlxf_test_utils,               only: assert_true, seeded_uniform, seeded_array, test_devices
implicit none
private
public :: run_all_test_grad_tests

! the fixture's extents, unequal so that the transposed order puts other values in place; its seed
integer,      parameter :: NR = 4, NC = 3, FIXTURE_SEED = 7400
! the factors of the scaled rules: ten times the float64 floor of the mode each rule belongs to
real(real64), parameter :: VJP_SCALE = 1._real64+10._real64*GRAD_REVERSE64
real(real64), parameter :: JVP_SCALE = 1._real64+10._real64*GRAD_FORWARD64

contains

    subroutine run_all_test_grad_tests
        integer, allocatable :: devs(:)
        integer :: original
        write(*,'(a)') '**** running all test_grad tests ****'
        call test_devices(devs)
        if( .not. any(devs == MLX_DEVICES%cpu) ) return
        original = mlx_default_device()
        call mlx_set_default_device(MLX_DEVICES%cpu)
        call test_true_derivatives(.true.)
        call test_true_derivatives(.false.)
        call test_wrong_vjp_refused(.true.)
        call test_wrong_vjp_refused(.false.)
        call test_wrong_jvp_refused(.true.)
        call test_wrong_jvp_refused(.false.)
        call mlx_set_default_device(original)
    end subroutine run_all_test_grad_tests

    ! MLX's derivative of x**3 and the same derivative given as custom rules pass both comparisons
    subroutine test_true_derivatives( wide )
        logical, intent(in) :: wide
        type(mlx_function) :: f, g
        type(mlx_array)    :: x
        write(*,'(a,l1)') 'test_true_derivatives wide=', wide
        x = fixture(wide)
        f = mlx_function(cube_each)
        call check_grad(f, [x], GRAD_MODES%both, 'x**3')
        g = mlx_custom_vjp(f, cube_vjp)
        call check_grad(g, [x], GRAD_MODES%both, 'x**3 with its derivative as a custom vjp')
        g = mlx_custom_function(f, jvp=cube_jvp)
        call check_grad(g, [x], GRAD_MODES%both, 'x**3 with its derivative as a custom jvp')
    end subroutine test_true_derivatives

    ! a custom vjp laid out in the transposed order, or scaled, fails the reverse comparison, against mlx_jvp and
    ! against the central difference, and leaves the forward comparison passing
    subroutine test_wrong_vjp_refused( wide )
        logical, intent(in) :: wide
        type(mlx_function) :: f, g
        type(mlx_array)    :: x
        real(real64)       :: forward_floor, reverse_floor
        write(*,'(a,l1)') 'test_wrong_vjp_refused wide=', wide
        forward_floor = merge(GRAD_FORWARD64, GRAD_FORWARD32, wide)
        reverse_floor = merge(GRAD_REVERSE64, GRAD_REVERSE32, wide)
        x = fixture(wide)
        f = mlx_function(cube_each)
        g = mlx_custom_vjp(f, transposed_vjp)
        call judge_plant(grad_reverse_error(g, [x], .true.), reverse_floor, .true., &
            &'the reverse comparison refuses a custom vjp whose product is laid out in the transposed order')
        call judge_plant(grad_reverse_error(g, [x], .false.), forward_floor, .true., &
            &'so does the reverse comparison against the central difference')
        call judge_plant(grad_forward_error(g, [x]), forward_floor, .false., &
            &'and the forward comparison, which a vjp does not reach, passes the function')
        if( wide )then
            g = mlx_custom_vjp(f, scaled_vjp)
            call judge_plant(grad_reverse_error(g, [x], .true.), reverse_floor, .true., &
                &'the reverse comparison refuses a custom vjp ten times its float64 floor off the derivative')
        endif
    end subroutine test_wrong_vjp_refused

    ! a custom jvp laid out in the transposed order, or scaled, fails the forward comparison, and the reverse
    ! comparison against the central difference, which a jvp does not reach, passes the function
    subroutine test_wrong_jvp_refused( wide )
        logical, intent(in) :: wide
        type(mlx_function) :: f, g
        type(mlx_array)    :: x
        real(real64)       :: forward_floor
        write(*,'(a,l1)') 'test_wrong_jvp_refused wide=', wide
        forward_floor = merge(GRAD_FORWARD64, GRAD_FORWARD32, wide)
        x = fixture(wide)
        f = mlx_function(cube_each)
        g = mlx_custom_function(f, jvp=transposed_jvp)
        call judge_plant(grad_forward_error(g, [x]), forward_floor, .true., &
            &'the forward comparison refuses a custom jvp whose product is laid out in the transposed order')
        call judge_plant(grad_reverse_error(g, [x], .false.), forward_floor, .false., &
            &'and the reverse comparison against the central difference, which a jvp does not reach, passes the function')
        if( wide )then
            g = mlx_custom_function(f, jvp=scaled_jvp)
            call judge_plant(grad_forward_error(g, [x]), forward_floor, .true., &
                &'the forward comparison refuses a custom jvp ten times its float64 floor off the derivative')
        endif
    end subroutine test_wrong_jvp_refused

    ! a comparison's error on a planted rule printed with the floor, and held above it when refused, else below it
    subroutine judge_plant( err, floor, refused, what )
        real(real64),     intent(in) :: err, floor
        logical,          intent(in) :: refused
        character(len=*), intent(in) :: what
        write(*,'(a,es16.9,a,es9.2,a)') '    error ', err, ' (floor ', floor, '): '//what
        if( refused )then
            call assert_true(err > floor, what)
        else
            call assert_true(err <= floor, what)
        endif
    end subroutine judge_plant

    ! the (NR, NC) fixture in [-1, 1], float64 when wide, else float32
    function fixture( wide ) result(x)
        logical, intent(in) :: wide
        type(mlx_array) :: x, flat
        flat = seeded_array(seeded_uniform(NR*NC, FIXTURE_SEED), wide)
        x = reshape(flat, [NR, NC])
    end function fixture

    ! x**3, elementwise
    subroutine cube_each( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = inputs(1)*inputs(1)*inputs(1)
        status = 0
    end subroutine cube_each

    ! the derivative of x**3 times the cotangent: 3 x**2 c
    subroutine cube_vjp( primals, cotangents, outputs, vjps, status )
        type(mlx_array),              intent(in)  :: primals(:), cotangents(:), outputs(:)
        type(mlx_array), allocatable, intent(out) :: vjps(:)
        integer,                      intent(out) :: status
        status = 1
        if( size(primals) /= 1 .or. size(cotangents) /= 1 .or. size(outputs) /= 1 ) return
        allocate(vjps(1))
        vjps(1) = primals(1)*primals(1)*cotangents(1)*3._real32
        status = 0
    end subroutine cube_vjp

    ! 3 x**2 c with its values in the order of the transposed (NC, NR) array
    subroutine transposed_vjp( primals, cotangents, outputs, vjps, status )
        type(mlx_array),              intent(in)  :: primals(:), cotangents(:), outputs(:)
        type(mlx_array), allocatable, intent(out) :: vjps(:)
        integer,                      intent(out) :: status
        type(mlx_array), allocatable :: right(:)
        call cube_vjp(primals, cotangents, outputs, right, status)
        if( status /= 0 ) return
        allocate(vjps(1))
        vjps(1) = reshape(transpose(right(1)), [NR, NC])
    end subroutine transposed_vjp

    ! 3 x**2 c times VJP_SCALE
    subroutine scaled_vjp( primals, cotangents, outputs, vjps, status )
        type(mlx_array),              intent(in)  :: primals(:), cotangents(:), outputs(:)
        type(mlx_array), allocatable, intent(out) :: vjps(:)
        integer,                      intent(out) :: status
        type(mlx_array), allocatable :: right(:)
        call cube_vjp(primals, cotangents, outputs, right, status)
        if( status /= 0 ) return
        allocate(vjps(1))
        vjps(1) = right(1)*VJP_SCALE
    end subroutine scaled_vjp

    ! the derivative of x**3 times the tangent: 3 x**2 t
    subroutine cube_jvp( primals, tangents, argnums, jvps, status )
        type(mlx_array),              intent(in)  :: primals(:), tangents(:)
        integer,                      intent(in)  :: argnums(:)
        type(mlx_array), allocatable, intent(out) :: jvps(:)
        integer,                      intent(out) :: status
        status = 1
        if( size(primals) /= 1 .or. size(tangents) /= 1 .or. size(argnums) /= 1 ) return
        allocate(jvps(1))
        jvps(1) = primals(1)*primals(1)*tangents(1)*3._real32
        status = 0
    end subroutine cube_jvp

    ! 3 x**2 times the tangent's values in the order of the transposed (NC, NR) array
    subroutine transposed_jvp( primals, tangents, argnums, jvps, status )
        type(mlx_array),              intent(in)  :: primals(:), tangents(:)
        integer,                      intent(in)  :: argnums(:)
        type(mlx_array), allocatable, intent(out) :: jvps(:)
        integer,                      intent(out) :: status
        status = 1
        if( size(primals) /= 1 .or. size(tangents) /= 1 .or. size(argnums) /= 1 ) return
        allocate(jvps(1))
        jvps(1) = primals(1)*primals(1)*reshape(transpose(tangents(1)), [NR, NC])*3._real32
        status = 0
    end subroutine transposed_jvp

    ! 3 x**2 t times JVP_SCALE
    subroutine scaled_jvp( primals, tangents, argnums, jvps, status )
        type(mlx_array),              intent(in)  :: primals(:), tangents(:)
        integer,                      intent(in)  :: argnums(:)
        type(mlx_array), allocatable, intent(out) :: jvps(:)
        integer,                      intent(out) :: status
        type(mlx_array), allocatable :: right(:)
        call cube_jvp(primals, tangents, argnums, right, status)
        if( status /= 0 ) return
        allocate(jvps(1))
        jvps(1) = right(1)*JVP_SCALE
    end subroutine scaled_jvp

end module mlxf_test_grad_tester
