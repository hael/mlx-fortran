!@descr: the derivatives of an mlx_function checked in one random direction: mlx_jvp against a central difference, mlx_vjp against mlx_jvp
! For real inputs of one kind, float64 or float32, on the default device: the forward error is mlx_jvp's J t against
! (f(x+ht)-f(x-ht))/(2h), element by element; the reverse error is <c, J t> against <J^T c, t> from mlx_vjp, J t from
! mlx_jvp or, where MLX has no Jacobian-vector product, from the central difference. Each error is relative to
! max(1, the magnitudes); tangents and cotangents come from the test library's generator at fixed seeds, the step
! and the floors from the inputs' kind (mlxf_test_defs).
module mlxf_test_grad
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf,             only: mlx_array, mlx_function, mlx_jvp, mlx_vjp, mlx_to, mlx_astype, reshape, MLX_DTYPES
use mlxf_test_defs,   only: GRAD_STEP64, GRAD_FORWARD64, GRAD_REVERSE64, GRAD_STEP32, GRAD_FORWARD32, GRAD_REVERSE32, &
                            GRAD_TANGENT_SEED, GRAD_COTANGENT_SEED, GRAD_MODES
use mlxf_test_reduce, only: nan_max, nan_maxval
use mlxf_test_utils,  only: assert_true, seeded_uniform, seeded_array
implicit none
private
public :: grad_forward_error, grad_reverse_error, check_grad

contains

    ! the derivative of f at primals in the modes given (a member of GRAD_MODES), each error printed and held to the
    ! floor of the inputs' kind; a mode MLX lacks is named by the other: reverse alone is held against the central
    ! difference at the forward floor
    subroutine check_grad( f, primals, modes, label )
        type(mlx_function), intent(in) :: f
        type(mlx_array),    intent(in) :: primals(:)
        integer,            intent(in) :: modes
        character(len=*),   intent(in) :: label
        character(len=7) :: dtype
        real(real64)     :: forward_floor, reverse_floor
        logical          :: wide
        wide = primals(1)%kind() == MLX_DTYPES%float64
        dtype = merge('float64', 'float32', wide)
        forward_floor = merge(GRAD_FORWARD64, GRAD_FORWARD32, wide)
        reverse_floor = merge(GRAD_REVERSE64, GRAD_REVERSE32, wide)
        if( modes /= GRAD_MODES%reverse )then
            call judge(grad_forward_error(f, primals), forward_floor, label//' in '//dtype// &
                &': mlx_jvp agrees with the central difference')
        endif
        if( modes == GRAD_MODES%both )then
            call judge(grad_reverse_error(f, primals, .true.), reverse_floor, label//' in '//dtype// &
                &': <c, J t> of mlx_jvp agrees with <J^T c, t> of mlx_vjp')
        else if( modes == GRAD_MODES%reverse )then
            call judge(grad_reverse_error(f, primals, .false.), forward_floor, label//' in '//dtype// &
                &': <J^T c, t> of mlx_vjp agrees with <c, the central difference>')
        endif
    end subroutine check_grad

    ! the largest over the outputs' elements of |J t - d| / max(1, |J t|, |d|): J t from mlx_jvp, d the central
    ! difference along the same tangents; huge when f cannot be applied at the shifted inputs
    function grad_forward_error( f, primals ) result(err)
        type(mlx_function), intent(in) :: f
        type(mlx_array),    intent(in) :: primals(:)
        real(real64)                 :: err
        type(mlx_array), allocatable :: tangents(:), outputs(:), jvps(:), plus(:), minus(:)
        real(real64),    allocatable :: jt(:), d(:)
        integer                      :: j
        err = huge(1._real64)
        call draw_direction(primals, GRAD_TANGENT_SEED, tangents)
        call mlx_jvp(f, primals, tangents, outputs, jvps)
        call shifted_outputs(f, primals, tangents, plus, minus)
        if( .not. allocated(plus) ) return
        if( size(plus) /= size(jvps) ) return
        err = 0._real64
        do j = 1, size(jvps)
            jt = flat64(jvps(j))
            d = (flat64(plus(j))-flat64(minus(j)))/(2._real64*step(primals(1)))
            if( size(jt) /= size(d) )then
                err = huge(1._real64)
                return
            endif
            err = nan_max(err, nan_maxval(abs(jt-d)/max(1._real64, abs(jt), abs(d))))
        end do
    end function grad_forward_error

    ! |<c, J t> - <J^T c, t>| / max(1, sum |c J t|, sum |J^T c t|), J^T c from mlx_vjp and J t from mlx_jvp, or from
    ! the central difference when with_jvp is false; huge when the products do not match the inputs and outputs
    function grad_reverse_error( f, primals, with_jvp ) result(err)
        type(mlx_function), intent(in) :: f
        type(mlx_array),    intent(in) :: primals(:)
        logical,            intent(in) :: with_jvp
        real(real64)                 :: err
        type(mlx_array), allocatable :: tangents(:), cotangents(:), outputs(:), jvps(:), minus(:), values(:), vjps(:)
        real(real64),    allocatable :: c(:), jt(:), t(:), v(:)
        real(real64)                 :: forward, backward, forward_mag, backward_mag
        integer                      :: i, j
        err = huge(1._real64)
        call draw_direction(primals, GRAD_TANGENT_SEED, tangents)
        if( with_jvp )then
            call mlx_jvp(f, primals, tangents, outputs, jvps)
        else
            call shifted_outputs(f, primals, tangents, outputs, minus)
            if( .not. allocated(outputs) ) return
        endif
        call draw_direction(outputs, GRAD_COTANGENT_SEED, cotangents)
        call mlx_vjp(f, primals, cotangents, values, vjps)
        if( size(vjps) /= size(primals) ) return
        forward = 0._real64
        forward_mag = 0._real64
        do j = 1, size(outputs)
            c = flat64(cotangents(j))
            if( with_jvp )then
                jt = flat64(jvps(j))
            else
                jt = (flat64(outputs(j))-flat64(minus(j)))/(2._real64*step(primals(1)))
            endif
            if( size(c) /= size(jt) ) return
            forward = forward+sum(c*jt)
            forward_mag = forward_mag+sum(abs(c*jt))
        end do
        backward = 0._real64
        backward_mag = 0._real64
        do i = 1, size(primals)
            t = flat64(tangents(i))
            v = flat64(vjps(i))
            if( size(t) /= size(v) ) return
            backward = backward+sum(v*t)
            backward_mag = backward_mag+sum(abs(v*t))
        end do
        err = abs(forward-backward)/max(1._real64, forward_mag, backward_mag)
    end function grad_reverse_error

    ! an error printed with its floor and held to it
    subroutine judge( err, floor, what )
        real(real64),     intent(in) :: err, floor
        character(len=*), intent(in) :: what
        write(*,'(a,es16.9,a,es9.2,a)') '    error derivative '//what//': ', err, ' (floor ', floor, ')'
        call assert_true(err <= floor, 'the derivative of '//what//' within its floor')
    end subroutine judge

    ! one array per entry of like, of its shape and kind (float64, else float32), uniform in [-1, 1] from the seed
    ! after the entry's position
    subroutine draw_direction( like, seed, dirs )
        type(mlx_array),              intent(in)  :: like(:)
        integer,                      intent(in)  :: seed
        type(mlx_array), allocatable, intent(out) :: dirs(:)
        type(mlx_array) :: flat
        integer         :: i
        allocate(dirs(size(like)))
        do i = 1, size(like)
            flat = seeded_array(seeded_uniform(int(like(i)%size()), seed+i), like(i)%kind() == MLX_DTYPES%float64)
            dirs(i) = reshape(flat, like(i)%shape())
        end do
    end subroutine draw_direction

    ! the outputs of f at x + h t and at x - h t; plus unallocated when f fails there
    subroutine shifted_outputs( f, primals, tangents, plus, minus )
        type(mlx_function),           intent(in)  :: f
        type(mlx_array),              intent(in)  :: primals(:), tangents(:)
        type(mlx_array), allocatable, intent(out) :: plus(:), minus(:)
        type(mlx_array), allocatable :: up(:), down(:)
        integer                      :: i, st
        allocate(up(size(primals)), down(size(primals)))
        do i = 1, size(primals)
            up(i) = primals(i)+tangents(i)*step(primals(i))
            down(i) = primals(i)-tangents(i)*step(primals(i))
        end do
        call f%apply(down, minus, status=st)
        if( st /= 0 ) return
        call f%apply(up, plus, status=st)
        if( st /= 0 .and. allocated(plus) ) deallocate(plus)
    end subroutine shifted_outputs

    ! the step of the central difference for the kind of x, as that kind holds it
    real(real64) function step( x )
        type(mlx_array), intent(in) :: x
        if( x%kind() == MLX_DTYPES%float64 )then
            step = GRAD_STEP64
        else
            step = real(real(GRAD_STEP32, real32), real64)
        endif
    end function step

    ! the elements of a in array element order as real64; huge when they cannot be read
    function flat64( a ) result(v)
        type(mlx_array), intent(in) :: a
        real(real64), allocatable :: v(:)
        type(mlx_array)           :: b
        integer                   :: n, st
        n = int(a%size())
        allocate(v(n))
        b = reshape(mlx_astype(a, MLX_DTYPES%float64), [n])
        call mlx_to(v, b, status=st)
        if( st /= 0 ) v = huge(1._real64)
    end function flat64

end module mlxf_test_grad
