!@descr: the function transforms against closed-form derivatives: gradients, vector-Jacobian and Jacobian-vector products, custom rules; the derivatives through the wrappers against central differences
! Three fixed functions on seeded operands: a polynomial, exp(a x) and a chain of two matrix products. Each
! derivative is written out in real64 from its closed form, and a result is judged by its largest error relative to
! max(1, a sum of magnitudes that bounds it, or its own magnitude). Custom rules, positions among the inputs, the
! results' shapes and the refusals are exact. The derivatives through the wrappers that translate the Fortran view,
! and those of the three functions again, are held to central differences by the comparison of mlxf_test_grad.
! The gradient through merge is held as MLX gives it: NaN where the branch not taken is not finite, finite when its
! argument is masked too.
module mlxf_transforms_tester
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite, ieee_is_nan
use mlxf,             only: mlx_array, mlx_function, mlx_grad_function, mlx_value_and_grad, mlx_vjp, mlx_jvp, &
                            mlx_custom_vjp, mlx_custom_function, mlx_checkpoint, mlx_depends, mlx_stop_gradient, &
                            mlx_compile, mlx_from, mlx_to, mlx_live_count, mlx_last_error, mlx_set_default_device, &
                            mlx_default_device, MLX_DEVICES, sum, exp, matmul, mlx_eval, mlx_synchronize, &
                            mlx_active_memory, mlx_function_exporter, mlx_imported_function, norm2, mlx_mean, reshape, &
                            mlx_astype, MLX_DTYPES, mlx_slice, mlx_slice_update, mlx_take, mlx_take_along_dim, &
                            mlx_gather, mlx_scatter_add, transpose, mlx_permute, mlx_einsum, mlx_tensordot, &
                            mlx_concatenate, mlx_stack, mlx_split, mlx_tril, mlx_diag, mlx_rfftn, mlx_fftshift, &
                            mlx_conv1d, mlx_conv_spec, tanh, real, aimag, MLX_FFT_NORMS, mlx_clamp_indices, log, merge
use mlxf_test_utils,  only: assert_true, assert_int, test_devices, device_name, bits_equal, judge_error, &
                            find_tolerance, family_seeds, seeded_uniform, seeded_array, shaped_error
use mlxf_test_defs,   only: ELEM_CEILING, GRAD_TOLERANCES, elem_tolerance, GRAD_MODES, GRAD_WEIGHT_SEED
use mlxf_test_grad,   only: check_grad
use mlxf_test_reduce, only: nan_max
implicit none
private
public :: run_all_transforms_tests

! the extents of the fixtures: the vectors, and the chain a(M, K) b(K, N) v(N)
integer, parameter :: NV = 48, M = 4, K = 3, N = 5

! the wrappers whose derivatives are checked through tanh of their result, and the modes MLX has for each: no
! Jacobian-vector product for a scatter, which mlx_diag of a vector is built on, nor for a convolution
character(len=20), parameter :: VIEW_WRAPPERS(21) = [character(len=20) :: 'mlx_slice', 'mlx_slice_update', &
    &'mlx_take', 'mlx_take_along_dim', 'mlx_gather', 'mlx_scatter_add', 'reshape', 'transpose', 'mlx_permute', 'matmul', &
    &'mlx_einsum', 'mlx_tensordot', 'mlx_concatenate', 'mlx_stack', 'mlx_split', 'mlx_tril', 'mlx_diag of a matrix', &
    &'mlx_diag of a vector', 'mlx_rfftn', 'mlx_fftshift', 'mlx_conv1d']

integer, parameter :: VIEW_MODES(21) = [GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, &
    &GRAD_MODES%both, GRAD_MODES%reverse, GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, &
    &GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%both, &
    &GRAD_MODES%both, GRAD_MODES%reverse, GRAD_MODES%both, GRAD_MODES%both, GRAD_MODES%reverse]

! the seed base of their inputs, and the one-based positions their index operations take
integer,           parameter :: VIEW_SEED = 7600
integer(int32),    parameter :: TAKE_COLUMNS(6) = [4, 2, 4, 1, 3, 2]
integer(int32),    parameter :: GATHER_ROWS(3) = [1, 4, 2], GATHER_COLS(3) = [3, 1, 4]
integer(int32),    parameter :: SCATTER_COLUMNS(2) = [3, 3]

contains

    subroutine run_all_transforms_tests
        integer, allocatable :: devs(:), seeds(:)
        integer              :: i, s, original, live0
        write(*,'(a)') '**** running all transforms tests ****'
        call assert_true(all(GRAD_TOLERANCES%f32 <= ELEM_CEILING), &
            &'every frozen float32 tolerance of a transform is within the ceiling of 64 float32 epsilons')
        call test_empty_grad_functions_parallel
        call test_devices(devs)
        original = mlx_default_device()
        seeds = family_seeds()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            live0 = mlx_live_count()
            do s = 1, size(seeds)
                call test_value_and_grad(seeds(s), .false.)
                call test_products(seeds(s), .false.)
                call test_scaled_gradients(seeds(s), .false.)
                call test_scaled_dim_gradients(seeds(s), .false.)
                if( devs(i) == MLX_DEVICES%cpu )then
                    call test_scaled_dim_gradients(seeds(s), .true.)
                    call test_scaled_gradients(seeds(s), .true.)
                    call test_value_and_grad(seeds(s), .true.)
                    call test_products(seeds(s), .true.)
                endif
            end do
            call test_half_gradients
            call test_positions_and_outputs
            call test_custom_rules
            call test_stop_gradient_and_depends
            call test_lifecycle_and_failures
            call test_higher_order
            call test_merge_gradient
            call test_no_leak
            if( devs(i) == MLX_DEVICES%cpu )then
                call test_wrapper_derivatives
                call test_closed_form_derivatives
                call test_clamped_take_derivative
            endif
            call assert_int(live0, mlx_live_count(), 'functions, their transforms and their arrays leave no live handles')
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_transforms_tests

    ! copying, killing and finalizing empty gradient functions inside an OpenMP region does not stop
    subroutine test_empty_grad_functions_parallel
        integer :: i, completed(8)
        write(*,'(a)') 'test_empty_grad_functions_parallel'
        completed = 0
        !$omp parallel do num_threads(2) default(shared) private(i) schedule(static) proc_bind(close)
        do i = 1, size(completed)
            call empty_grad_scope
            completed(i) = 1
        end do
        !$omp end parallel do
        call assert_true(all(completed == 1), 'empty gradient functions, exporters and imported functions are copied, killed and finalized safely in parallel')
    end subroutine test_empty_grad_functions_parallel

    ! an empty gradient function copied, killed and finalized on leaving the scope
    subroutine empty_grad_scope
        type(mlx_grad_function)     :: g, copy
        type(mlx_function_exporter) :: e, ecopy
        type(mlx_imported_function) :: h, hcopy
        copy = g
        call copy%kill()
        ecopy = e
        call ecopy%kill()
        hcopy = h
        call hcopy%kill()
    end subroutine empty_grad_scope

    ! the gradients of the scaled reductions, whose graphs hold a stopped scale: norm2's is x/norm2(x) and the
    ! mean's 1/n, judged by the frozen tolerance of mlx_value_and_grad; norm2's also for x scaled by 1e20 in float32
    ! (1e200 in float64), where the plain norm's square overflowed. At zero neither norm has a derivative: the
    ! gradient there is printed, not judged
    subroutine test_scaled_gradients( seed, wide )
        integer, intent(in) :: seed
        logical, intent(in) :: wide
        type(mlx_function)           :: f
        type(mlx_grad_function)      :: g
        type(mlx_array)              :: x
        type(mlx_array), allocatable :: values(:), grads(:)
        type(elem_tolerance)         :: tol
        real(real64)                 :: xs(NV), err, limit, nrm, big, small
        real(real32)                 :: gz(NV)
        write(*,'(a,i0,a,l1)') 'test_scaled_gradients seed=', seed, ' wide=', wide
        tol = find_tolerance(GRAD_TOLERANCES, 'mlx_value_and_grad')
        limit = merge(tol%f64, tol%f32, wide)
        err = 0._real64
        xs = seeded_uniform(NV, seed+500)
        nrm = sqrt(sum(xs**2))
        f = mlx_function(norm_value)
        g = mlx_value_and_grad(f)
        x = seeded_array(xs, wide)
        call g%apply([x], values, grads)
        err = nan_max(err, shaped_error(values(1), nrm, nrm))
        err = nan_max(err, shaped_error(grads(1), xs/nrm, abs(xs)/nrm))
        big = merge(1.e200_real64, 1.e20_real64, wide)
        x = seeded_array(xs*big, wide)
        call g%apply([x], values, grads)
        err = nan_max(err, shaped_error(values(1)*(1._real64/big), nrm, nrm))
        err = nan_max(err, shaped_error(grads(1), xs/nrm, abs(xs)/nrm))
        ! small nonzero values, whose squares underflow: the scaled norm stands, and its derivative must not take the
        ! plain norm's 0/0 through the branch merge masks
        small = merge(1.e-200_real64, 1.e-30_real64, wide)
        x = seeded_array(xs*small, wide)
        call g%apply([x], values, grads)
        err = nan_max(err, shaped_error(values(1)*(1._real64/small), nrm, nrm))
        err = nan_max(err, shaped_error(grads(1), xs/nrm, abs(xs)/nrm))
        f = mlx_function(mean_value)
        g = mlx_value_and_grad(f)
        x = seeded_array(xs, wide)
        call g%apply([x], values, grads)
        err = nan_max(err, shaped_error(values(1), sum(xs)/NV, sum(abs(xs))/NV))
        err = nan_max(err, shaped_error(grads(1), spread(1._real64/NV, 1, NV), spread(1._real64/NV, 1, NV)))
        call judge_error(err, limit, 'scaled norm2 and mean gradients', merge('float64', 'float32', wide), seed)
        if( .not. wide .and. seed == 1 )then
            f = mlx_function(norm_value)
            g = mlx_value_and_grad(f)
            x = seeded_array(spread(0._real64, 1, NV), wide)
            call g%apply([x], values, grads)
            call mlx_to(gz, grads(1))
            write(*,'(a,l1)') '    the gradient of norm2 at zero is finite: ', all(ieee_is_finite(gz))
        endif
    end subroutine test_scaled_gradients

    ! norm2 along a dimension and over a list of dimensions, of a (NV/2, 2) array at the scales 1 and small (1e-30,
    ! 1e-200 wide), whose squares underflow: value and gradient against the closed forms (the column norms' sum and
    ! x over its column's norm; the whole norm and x over it), under the frozen gradient tolerance
    subroutine test_scaled_dim_gradients( seed, wide )
        integer, intent(in) :: seed
        logical, intent(in) :: wide
        type(mlx_function)           :: f
        type(mlx_grad_function)      :: g
        type(mlx_array)              :: x
        type(mlx_array), allocatable :: values(:), grads(:)
        type(elem_tolerance)         :: tol
        real(real64)                 :: xs(NV), err, limit, nc(2), nrm, scale
        real(real64)                 :: want(NV)
        integer                      :: k
        write(*,'(a,i0,a,l1)') 'test_scaled_dim_gradients seed=', seed, ' wide=', wide
        tol = find_tolerance(GRAD_TOLERANCES, 'mlx_value_and_grad')
        limit = merge(tol%f64, tol%f32, wide)
        err = 0._real64
        xs = seeded_uniform(NV, seed+600)
        nc = [sqrt(sum(xs(1:NV/2)**2)), sqrt(sum(xs(NV/2+1:)**2))]
        nrm = sqrt(sum(xs**2))
        want = [xs(1:NV/2)/nc(1), xs(NV/2+1:)/nc(2)]
        do k = 1, 2
            scale = merge(1._real64, merge(1.e-200_real64, 1.e-30_real64, wide), k == 1)
            x = seeded_array(xs*scale, wide)
            f = mlx_function(norm_dim_value)
            g = mlx_value_and_grad(f)
            call g%apply([x], values, grads)
            err = nan_max(err, shaped_error(values(1)*(1._real64/scale), sum(nc), sum(nc)))
            err = nan_max(err, shaped_error(grads(1), want, abs(want)))
            f = mlx_function(norm_dims_value)
            g = mlx_value_and_grad(f)
            call g%apply([x], values, grads)
            err = nan_max(err, shaped_error(values(1)*(1._real64/scale), nrm, nrm))
            err = nan_max(err, shaped_error(grads(1), xs/nrm, abs(xs)/nrm))
        end do
        call judge_error(err, limit, 'scaled norm2 gradients along dim and over dims', &
            &merge('float64', 'float32', wide), seed)
    end subroutine test_scaled_dim_gradients

    ! norm2 and mlx_mean of 65,536 float16 and bfloat16 ones, which the narrow kinds hold (256 and 1) but cannot sum:
    ! values and gradients (1/256 and 1/65536, a subnormal float16) exact, in the operand's kind
    subroutine test_half_gradients
        integer,         parameter   :: NH = 65536
        type(mlx_function)           :: f
        type(mlx_grad_function)      :: g
        type(mlx_array)              :: x
        type(mlx_array), allocatable :: values(:), grads(:)
        real(real32)                 :: v(1)
        real(real32),    allocatable :: gv(:)
        integer                      :: k, dt
        character(len=8)             :: label
        write(*,'(a)') 'test_half_gradients'
        allocate(gv(NH))
        do k = 1, 2
            dt    = merge(MLX_DTYPES%float16, MLX_DTYPES%bfloat16, k == 1)
            label = merge('float16 ', 'bfloat16', k == 1)
            x = mlx_astype(mlx_from(spread(1._real32, 1, NH)), dt)
            f = mlx_function(norm_value)
            g = mlx_value_and_grad(f)
            call g%apply([x], values, grads)
            call mlx_to(v, reshape(mlx_astype(values(1), MLX_DTYPES%float32), [1]))
            call mlx_to(gv, mlx_astype(grads(1), MLX_DTYPES%float32))
            call assert_int(dt, values(1)%kind(), trim(label)//': norm2 keeps the operand''s kind')
            call assert_int(dt, grads(1)%kind(), trim(label)//': its gradient keeps the operand''s kind')
            call assert_true(bits_equal(v(1), 256._real32) .and. all(bits_equal(gv, 1._real32/256._real32)), &
                &trim(label)//': norm2 of 65536 ones is 256 and its gradient 1/256, exactly')
            f = mlx_function(mean_value)
            g = mlx_value_and_grad(f)
            call g%apply([x], values, grads)
            call mlx_to(v, reshape(mlx_astype(values(1), MLX_DTYPES%float32), [1]))
            call mlx_to(gv, mlx_astype(grads(1), MLX_DTYPES%float32))
            call assert_true(bits_equal(v(1), 1._real32) .and. all(bits_equal(gv, 2._real32**(-16))), &
                &trim(label)//': the mean of 65536 ones is 1 and its gradient 1/65536, exactly')
        end do
    end subroutine test_half_gradients

    ! values and gradients of the three functions; float64 operands (wide) for the polynomial and the chain,
    ! which MLX computes in float64 on the CPU device
    subroutine test_value_and_grad( seed, wide )
        integer, intent(in) :: seed
        logical, intent(in) :: wide
        type(mlx_function)           :: f
        type(mlx_grad_function)      :: g
        type(mlx_array)              :: x, a, b, v
        type(mlx_array), allocatable :: values(:), grads(:)
        type(elem_tolerance)         :: tol
        real(real64)                 :: xs(NV), as(NV), am(M, K), bm(K, N), vv(N), ones(M), err, limit
        real(real64)                 :: da(M, K), db(K, N), dv(N)
        integer                      :: i, j
        write(*,'(a,i0,a,l1)') 'test_value_and_grad seed=', seed, ' wide=', wide
        tol = find_tolerance(GRAD_TOLERANCES, 'mlx_value_and_grad')
        limit = merge(tol%f64, tol%f32, wide)
        err = 0._real64
        xs = seeded_uniform(NV, seed)
        as = seeded_uniform(NV, seed+100)
        am = reshape(seeded_uniform(M*K, seed+200), [M, K])
        bm = reshape(seeded_uniform(K*N, seed+300), [K, N])
        vv = seeded_uniform(N, seed+400)
        x = seeded_array(xs, wide)
        f = mlx_function(poly_sum)
        g = mlx_value_and_grad(f)
        call g%apply([x], values, grads)
        call assert_int(1, size(grads), 'one gradient for the one input a polynomial is differentiated by')
        err = nan_max(err, shaped_error(values(1), sum(poly(xs)), sum(poly_magnitude(xs))))
        err = nan_max(err, shaped_error(grads(1), poly_slope(xs), poly_slope_magnitude(xs)))
        if( .not. wide )then
            a = seeded_array(as, wide)
            f = mlx_function(exp_sum)
            g = mlx_value_and_grad(f, [1, 2])
            call g%apply([a, x], values, grads)
            call assert_int(2, size(grads), 'two gradients for argnums [1, 2]')
            err = nan_max(err, shaped_error(values(1), sum(exp(as*xs)), sum(exp(as*xs))))
            err = nan_max(err, shaped_error(grads(1), xs*exp(as*xs), abs(xs)*exp(as*xs)))
            err = nan_max(err, shaped_error(grads(2), as*exp(as*xs), abs(as)*exp(as*xs)))
        endif
        a = seeded_array(am, wide)
        b = seeded_array(bm, wide)
        v = seeded_array(vv, wide)
        f = mlx_function(chain_sum)
        g = mlx_value_and_grad(f, [1, 2, 3])
        call g%apply([a, b, v], values, grads)
        call assert_int(3, size(grads), 'three gradients for argnums [1, 2, 3]')
        ones = 1._real64
        do j = 1, K
            do i = 1, M
                da(i, j) = dot_product(bm(j, :), vv)
            end do
        end do
        do j = 1, N
            do i = 1, K
                db(i, j) = sum(am(:, i))*vv(j)
            end do
        end do
        dv = matmul(transpose(bm), matmul(transpose(am), ones))
        err = nan_max(err, shaped_error(values(1), sum(matmul(am, matmul(bm, vv))), sum(matmul(abs(am), matmul(abs(bm), abs(vv))))))
        err = nan_max(err, shaped_error(grads(1), da, spread(matmul(abs(bm), abs(vv)), 1, M)))
        err = nan_max(err, shaped_error(grads(2), db, abs(db)))
        err = nan_max(err, shaped_error(grads(3), dv, matmul(transpose(abs(bm)), matmul(transpose(abs(am)), ones))))
        call judge_error(err, limit, 'mlx_value_and_grad', merge('float64', 'float32', wide), seed)
    end subroutine test_value_and_grad

    ! vector-Jacobian and Jacobian-vector products of the three functions in their array-valued forms
    subroutine test_products( seed, wide )
        integer, intent(in) :: seed
        logical, intent(in) :: wide
        type(mlx_function)           :: f
        type(mlx_array)              :: x, a, b, v, w, ta, tb, tv
        type(mlx_array), allocatable :: outputs(:), products(:)
        type(elem_tolerance)         :: tolv, tolj
        real(real64)                 :: xs(NV), as(NV), ws(NV), ts(NV), us(NV), e(NV), errv, errj
        real(real64)                 :: am(M, K), bm(K, N), vv(N), wm(M), tam(M, K), tbm(K, N), tvv(N), y(M), ybound(M)
        real(real64)                 :: da(M, K), db(K, N), dv(N), jv(M), jbound(M)
        integer                      :: i, j
        write(*,'(a,i0,a,l1)') 'test_products seed=', seed, ' wide=', wide
        tolv = find_tolerance(GRAD_TOLERANCES, 'mlx_vjp')
        tolj = find_tolerance(GRAD_TOLERANCES, 'mlx_jvp')
        errv = 0._real64
        errj = 0._real64
        xs = seeded_uniform(NV, seed)
        as = seeded_uniform(NV, seed+100)
        ws = seeded_uniform(NV, seed+500)
        ts = seeded_uniform(NV, seed+600)
        us = seeded_uniform(NV, seed+700)
        x = seeded_array(xs, wide)
        w = seeded_array(ws, wide)
        tv = seeded_array(ts, wide)
        f = mlx_function(poly_each)
        call mlx_vjp(f, [x], [w], outputs, products)
        errv = nan_max(errv, shaped_error(outputs(1), poly(xs), poly_magnitude(xs)))
        errv = nan_max(errv, shaped_error(products(1), ws*poly_slope(xs), abs(ws)*poly_slope_magnitude(xs)))
        call mlx_jvp(f, [x], [tv], outputs, products)
        errj = nan_max(errj, shaped_error(outputs(1), poly(xs), poly_magnitude(xs)))
        errj = nan_max(errj, shaped_error(products(1), ts*poly_slope(xs), abs(ts)*poly_slope_magnitude(xs)))
        if( .not. wide )then
            a = seeded_array(as, wide)
            ta = seeded_array(us, wide)
            e = exp(as*xs)
            f = mlx_function(exp_each)
            call mlx_vjp(f, [a, x], [w], outputs, products)
            call assert_int(2, size(products), 'a vector-Jacobian product has one array per input')
            errv = nan_max(errv, shaped_error(outputs(1), e, e))
            errv = nan_max(errv, shaped_error(products(1), ws*xs*e, abs(ws*xs)*e))
            errv = nan_max(errv, shaped_error(products(2), ws*as*e, abs(ws*as)*e))
            call mlx_jvp(f, [a, x], [ta, tv], outputs, products)
            call assert_int(1, size(products), 'a Jacobian-vector product has one array per output')
            errj = nan_max(errj, shaped_error(products(1), e*(xs*us+as*ts), e*(abs(xs*us)+abs(as*ts))))
        endif
        am = reshape(seeded_uniform(M*K, seed+200), [M, K])
        bm = reshape(seeded_uniform(K*N, seed+300), [K, N])
        vv = seeded_uniform(N, seed+400)
        wm = seeded_uniform(M, seed+800)
        tam = reshape(seeded_uniform(M*K, seed+900), [M, K])
        tbm = reshape(seeded_uniform(K*N, seed+1000), [K, N])
        tvv = seeded_uniform(N, seed+1100)
        a = seeded_array(am, wide)
        b = seeded_array(bm, wide)
        v = seeded_array(vv, wide)
        w = seeded_array(wm, wide)
        y = matmul(am, matmul(bm, vv))
        ybound = matmul(abs(am), matmul(abs(bm), abs(vv)))
        do j = 1, K
            do i = 1, M
                da(i, j) = wm(i)*dot_product(bm(j, :), vv)
            end do
        end do
        do j = 1, N
            do i = 1, K
                db(i, j) = dot_product(am(:, i), wm)*vv(j)
            end do
        end do
        dv = matmul(transpose(bm), matmul(transpose(am), wm))
        f = mlx_function(chain_each)
        call mlx_vjp(f, [a, b, v], [w], outputs, products)
        call assert_int(3, size(products), 'the chain''s vector-Jacobian product has three arrays')
        errv = nan_max(errv, shaped_error(outputs(1), y, ybound))
        errv = nan_max(errv, shaped_error(products(1), da, abs(da)))
        errv = nan_max(errv, shaped_error(products(2), db, matmul(reshape(matmul(transpose(abs(am)), abs(wm)), [K, 1]), reshape(abs(vv), [1, N]))))
        errv = nan_max(errv, shaped_error(products(3), dv, matmul(transpose(abs(bm)), matmul(transpose(abs(am)), abs(wm)))))
        ta = seeded_array(tam, wide)
        tb = seeded_array(tbm, wide)
        tv = seeded_array(tvv, wide)
        jv = matmul(tam, matmul(bm, vv))+matmul(am, matmul(tbm, vv))+matmul(am, matmul(bm, tvv))
        jbound = matmul(abs(tam), matmul(abs(bm), abs(vv)))+matmul(abs(am), matmul(abs(tbm), abs(vv)))+matmul(abs(am), matmul(abs(bm), abs(tvv)))
        call mlx_jvp(f, [a, b, v], [ta, tb, tv], outputs, products)
        errj = nan_max(errj, shaped_error(outputs(1), y, ybound))
        errj = nan_max(errj, shaped_error(products(1), jv, jbound))
        call judge_error(errv, merge(tolv%f64, tolv%f32, wide), 'mlx_vjp', merge('float64', 'float32', wide), seed)
        call judge_error(errj, merge(tolj%f64, tolj%f32, wide), 'mlx_jvp', merge('float64', 'float32', wide), seed)
    end subroutine test_products

    ! argnums are one-based positions among the inputs; every output of the function comes back in values
    subroutine test_positions_and_outputs
        type(mlx_function)           :: f, f3
        type(mlx_grad_function)      :: g
        type(mlx_array)              :: p, q, a3, b3, v3
        type(mlx_array), allocatable :: values(:), grads(:)
        real(real32)                 :: x(3), y(3), got(3), total(1)
        integer                      :: st, i
        write(*,'(a)') 'test_positions_and_outputs'
        x = [1._real32, 2._real32, 3._real32]
        y = [5._real32, 7._real32, 11._real32]
        p = mlx_from(x)
        q = mlx_from(y)
        f = mlx_function(product_sum)
        g = mlx_value_and_grad(f)
        call g%apply([p, q], values, grads)
        call assert_int(2, size(values), 'every output of the function comes back: the scalar and its companion')
        call assert_int(1, size(grads), 'without argnums, the gradient with respect to the first input')
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, y)), 'the gradient of sum(p q) with respect to input 1 is q')
        call mlx_to(total, values(1))
        call assert_true(bits_equal(total(1), 52._real32), 'the first value is the scalar that was differentiated')
        call mlx_to(got, values(2))
        call assert_true(all(bits_equal(got, x+y)), 'the second value is the function''s second output')
        g = mlx_value_and_grad(f, [2])
        call g%apply([p, q], values, grads)
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, x)), 'argnums [2] is the second input: the gradient is p')
        g = mlx_value_and_grad(f, [2, 1])
        call g%apply([p, q], values, grads)
        call assert_int(2, size(grads), 'two positions give two gradients')
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, x)), 'the gradients come in the order of argnums: first with respect to input 2')
        call mlx_to(got, grads(2))
        call assert_true(all(bits_equal(got, y)), 'then with respect to input 1')
        g = mlx_value_and_grad(f, [1, 1])
        call g%apply([p, q], values, grads, status=st)
        call assert_true(st /= 0, 'a repeated position is refused at the application, with a status')
        f3 = mlx_function(chain_sum)
        g = mlx_value_and_grad(f3, [2, 3, 1])
        a3 = mlx_from(reshape([(real(i, real32), i=1, M*K)], [M, K]))
        b3 = mlx_from(reshape([(real(i, real32), i=1, K*N)], [K, N]))
        v3 = mlx_from([(real(i, real32), i=1, N)])
        call g%apply([a3, b3, v3], values, grads)
        call assert_true(all(grads(1)%shape() == [K, N]), 'argnums [2, 3, 1]: the first gradient has the second input''s shape')
        call assert_true(all(grads(2)%shape() == [N]), 'the second gradient has the third input''s shape')
        call assert_true(all(grads(3)%shape() == [M, K]), 'the third gradient has the first input''s shape')
        f = mlx_compile(f)
        g = mlx_value_and_grad(f, [2])
        call g%apply([p, q], values, grads)
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, x)), 'a compiled function is differentiated as its callback is')
    end subroutine test_positions_and_outputs

    ! a custom rule replaces MLX's own derivative and leaves the values alone; an absent rule stays MLX's
    subroutine test_custom_rules
        type(mlx_function)           :: f, g
        type(mlx_grad_function)      :: gr
        type(mlx_array)              :: p, q, w, tp, tq
        type(mlx_array), allocatable :: outputs(:), products(:), plain(:), grads(:)
        real(real32)                 :: x(3), y(3), c(3), t(3), u(3), got(3), want(3)
        integer                      :: st, before
        write(*,'(a)') 'test_custom_rules'
        x = [1._real32, 2._real32, 3._real32]
        y = [5._real32, 7._real32, 11._real32]
        c = [2._real32, -1._real32, 4._real32]
        t = [1._real32, 3._real32, -2._real32]
        u = [4._real32, 1._real32, 2._real32]
        p = mlx_from(x)
        q = mlx_from(y)
        w = mlx_from(c)
        tp = mlx_from(t)
        tq = mlx_from(u)
        f = mlx_function(square)
        g = mlx_custom_vjp(f, tripled_cotangent)
        call g%apply([p], outputs)
        call f%apply([p], plain)
        call mlx_to(got, outputs(1))
        call mlx_to(want, plain(1))
        call assert_true(all(bits_equal(got, want)), 'a function with a custom vjp returns the function''s values')
        call mlx_vjp(g, [p], [w], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 3._real32*c)), 'its vector-Jacobian product is the custom rule''s: three times the cotangent')
        call mlx_vjp(f, [p], [w], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 2._real32*x*c)), 'the plain function keeps MLX''s rule, 2 x times the cotangent')
        gr = mlx_value_and_grad(mlx_function(sum_of_custom))
        call gr%apply([p], outputs, grads)
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, 3._real32)), 'a gradient through a custom vjp built inside a callback uses the custom rule')
        g = mlx_custom_vjp(f, mixed_rule)
        call mlx_vjp(g, [p], [w], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, c*x+x*x)), 'a custom vjp receives the inputs, the cotangents and the outputs, in that order')
        g = mlx_custom_vjp(f, short_rule)
        gr = mlx_value_and_grad(mlx_function(sum_of_short))
        call gr%apply([p], outputs, grads, status=st)
        call assert_true(st /= 0, 'a custom vjp that does not return one array per input is refused with a status')
        g = mlx_custom_function(f, vjp=tripled_cotangent)
        call mlx_vjp(g, [p], [w], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 3._real32*c)), 'mlx_custom_function with a vjp uses it')
        call mlx_jvp(g, [p], [tp], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 2._real32*x*t)), 'and keeps MLX''s Jacobian-vector product when no jvp is given')
        f = mlx_function(product_each)
        g = mlx_custom_function(f, jvp=marked_tangents)
        call mlx_jvp(g, [p, q], [tp, tq], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, t+20._real32*u)), 'a custom jvp receives the tangents and their one-based positions 1 and 2')
        call mlx_to(got, outputs(1))
        call assert_true(all(bits_equal(got, x*y)), 'and the function''s values are unchanged')
        call mlx_vjp(g, [p, q], [w], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, c*y)), 'with a jvp only, the vector-Jacobian product stays MLX''s')
        f = mlx_function(constant_first)
        call mlx_jvp(f, [q], [tq], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 2._real32*u)), 'a custom jvp given one tangent, of its second input, receives the position 2')
        f = mlx_function(product_sum)
        g = mlx_checkpoint(f)
        gr = mlx_value_and_grad(g, [1, 2])
        before = f%trace_count()
        call gr%apply([p, q], outputs, grads)
        call assert_int(before+2, g%trace_count(), 'a checkpointed function runs its callback again for the gradient, and shares the function''s trace count')
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, y)), 'a checkpointed function has the function''s gradient with respect to input 1')
        call mlx_to(got, grads(2))
        call assert_true(all(bits_equal(got, x)), 'and with respect to input 2')
    end subroutine test_custom_rules

    ! mlx_stop_gradient holds an operand constant in a derivative; mlx_depends returns its inputs' values
    subroutine test_stop_gradient_and_depends
        type(mlx_grad_function)      :: g
        type(mlx_array)              :: p, q
        type(mlx_array), allocatable :: values(:), grads(:), outs(:)
        real(real32)                 :: x(3), y(3), got(3)
        write(*,'(a)') 'test_stop_gradient_and_depends'
        x = [1._real32, 2._real32, 3._real32]
        y = [5._real32, 7._real32, 11._real32]
        p = mlx_from(x)
        q = mlx_from(y)
        g = mlx_value_and_grad(mlx_function(half_stopped))
        call g%apply([p], values, grads)
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, x)), 'the gradient of sum(x stop_gradient(x)) is x, not 2 x')
        call mlx_depends([p, q], [q], outs)
        call assert_int(2, size(outs), 'mlx_depends returns one array per input')
        call mlx_to(got, outs(1))
        call assert_true(all(bits_equal(got, x)), 'the first has the first input''s values')
        call mlx_to(got, outs(2))
        call assert_true(all(bits_equal(got, y)), 'the second has the second input''s values')
    end subroutine test_stop_gradient_and_depends

    ! a gradient function is one counted object; a failing callback returns a status and leaves MLX usable
    subroutine test_lifecycle_and_failures
        type(mlx_function)            :: f
        type(mlx_grad_function)       :: g, copy
        type(mlx_array)               :: p
        type(mlx_array),  allocatable :: values(:), grads(:)
        real(real32)                  :: x(3), got(3)
        integer                       :: live0, st
        character(len=:), allocatable :: message
        write(*,'(a)') 'test_lifecycle_and_failures'
        x = [1._real32, 2._real32, 3._real32]
        p = mlx_from(x)
        live0 = mlx_live_count()
        f = mlx_function(poly_sum)
        g = mlx_value_and_grad(f)
        call assert_int(live0+2, mlx_live_count(), 'a function and its gradient function are two live objects')
        copy = g
        call assert_int(live0+2, mlx_live_count(), 'a copy of a gradient function shares the object')
        call g%kill()
        call g%kill()
        call f%kill()
        call copy%apply([p], values, grads, status=st)
        call assert_int(0, st, 'a copy outlives the original and the function it was made from')
        call mlx_to(got, grads(1))
        call assert_true(all(bits_equal(got, 9._real32*x*x-4._real32*x+1._real32)), 'and gives the gradient of the polynomial')
        deallocate(values, grads)
        call copy%kill()
        call assert_int(live0, mlx_live_count(), 'killing the last copy frees the gradient function')
        f = mlx_function(failing)
        g = mlx_value_and_grad(f)
        call g%apply([p], values, grads, status=st)
        call assert_true(st /= 0, 'a failure inside the callback returns through the gradient function as a status')
        call assert_true(.not. allocated(values), 'a failed gradient publishes no values')
        call assert_true(.not. allocated(grads), 'a failed gradient publishes no gradients')
        message = mlx_last_error()
        call assert_true(len(message) > 0, 'the failure leaves a message')
        f = mlx_function(vector_valued)
        g = mlx_value_and_grad(f)
        call g%apply([p], values, grads, status=st)
        call assert_true(st /= 0, 'a function whose first output is not a scalar is refused with a status')
        f = mlx_function(poly_sum)
        g = mlx_value_and_grad(f, [2])
        call g%apply([p], values, grads, status=st)
        call assert_true(st /= 0, 'a position beyond the inputs is refused with a status')
        g = mlx_value_and_grad(f)
        call g%apply([p], values, grads, status=st)
        call assert_int(0, st, 'MLX remains usable after the failures')
    end subroutine test_lifecycle_and_failures

    ! a derivative of a derivative: a callback that takes a gradient or a product is itself differentiated
    subroutine test_higher_order
        type(mlx_function)           :: f
        type(mlx_array)              :: p, w
        type(mlx_array), allocatable :: outputs(:), products(:)
        real(real32)                 :: x(3), c(3), got(3)
        write(*,'(a)') 'test_higher_order'
        x = [1._real32, 2._real32, 3._real32]
        c = [2._real32, -1._real32, 4._real32]
        p = mlx_from(x)
        w = mlx_from(c)
        f = mlx_function(slope_by_grad)
        call mlx_vjp(f, [p], [w], outputs, products)
        call mlx_to(got, outputs(1))
        call assert_true(all(bits_equal(got, 3._real32*x*x)), 'a callback that applies a gradient function returns the slope of x**3')
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 6._real32*x*c)), 'and its vector-Jacobian product is the second derivative, 6 x, times the cotangent')
        f = mlx_function(slope_by_vjp)
        call mlx_vjp(f, [p], [w], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 6._real32*x*c)), 'mlx_vjp of a callback that calls mlx_vjp is the second derivative')
        call mlx_jvp(f, [p], [w], outputs, products)
        call mlx_to(got, products(1))
        call assert_true(all(bits_equal(got, 6._real32*x*c)), 'mlx_jvp of a callback that calls mlx_vjp is the second derivative too')
    end subroutine test_higher_order

    ! many applications of every transform leave the active memory and the live handles where they were: no
    ! vector, closure or array is left behind
    subroutine test_no_leak
        type(mlx_function)           :: f, g
        type(mlx_grad_function)      :: gr
        type(mlx_array)              :: p, w
        type(mlx_array), allocatable :: outputs(:), products(:), outs(:)
        real(real32)                 :: x(4096)
        integer(int64)               :: memory0
        integer                      :: k, live0
        integer, parameter           :: NLOOP = 300
        write(*,'(a)') 'test_no_leak'
        x = 0.5_real32
        p = mlx_from(x)
        w = mlx_from(x)
        f = mlx_function(square)
        do k = 0, NLOOP
            if( k == 1 )then
                call mlx_synchronize()
                memory0 = mlx_active_memory()
                live0 = mlx_live_count()
            endif
            gr = mlx_value_and_grad(mlx_function(poly_sum))
            call gr%apply([p], outputs, products)
            call mlx_eval(products)
            call mlx_vjp(f, [p], [w], outputs, products)
            call mlx_eval(products)
            call mlx_jvp(f, [p], [w], outputs, products)
            call mlx_eval(products)
            g = mlx_custom_function(f, vjp=tripled_cotangent, jvp=doubled_tangent)
            call mlx_vjp(g, [p], [w], outputs, products)
            call mlx_eval(products)
            call mlx_jvp(g, [p], [w], outputs, products)
            call mlx_eval(products)
            g = mlx_checkpoint(f)
            call g%apply([p], outputs)
            call mlx_depends([p], [w], outs)
            call mlx_eval(outs)
            deallocate(outputs, products, outs)
            call g%kill()
            call gr%kill()
        end do
        call mlx_synchronize()
        call assert_true(mlx_active_memory() == memory0, 'the active memory after 300 rounds of every transform is what it was after the first')
        call assert_int(live0, mlx_live_count(), 'and so is the number of live handles')
    end subroutine test_no_leak

    ! the derivative through each wrapper that translates the Fortran view, as sum(w * tanh(op(x))) with weights that
    ! differ in every element, by the comparison of mlxf_test_grad on the CPU device, in each mode MLX has
    subroutine test_wrapper_derivatives
        type(mlx_function)           :: f
        type(mlx_array), allocatable :: primals(:)
        integer                      :: i
        write(*,'(a)') 'test_wrapper_derivatives'
        do i = 1, size(VIEW_WRAPPERS)
            call view_case(i, f, primals)
            call check_grad(f, primals, VIEW_MODES(i), trim(VIEW_WRAPPERS(i)))
        end do
    end subroutine test_wrapper_derivatives

    ! the three functions held to closed forms above, through the same comparison: the polynomial and the chain in
    ! float64, exp(a x) in float32 (MLX computes exp in float32 on the CPU)
    subroutine test_closed_form_derivatives
        type(mlx_function) :: f
        type(mlx_array)    :: x, a, b, v
        write(*,'(a)') 'test_closed_form_derivatives'
        x = seeded_array(seeded_uniform(NV, VIEW_SEED+1), .true.)
        f = mlx_function(poly_each)
        call check_grad(f, [x], GRAD_MODES%both, 'the polynomial')
        a = seeded_array(seeded_uniform(NV, VIEW_SEED+2), .false.)
        x = seeded_array(seeded_uniform(NV, VIEW_SEED+3), .false.)
        f = mlx_function(exp_each)
        call check_grad(f, [a, x], GRAD_MODES%both, 'exp(a x)')
        a = view_fixture([M, K], VIEW_SEED+4, .true.)
        b = view_fixture([K, N], VIEW_SEED+5, .true.)
        v = view_fixture([N], VIEW_SEED+6, .true.)
        f = mlx_function(chain_each)
        call check_grad(f, [a, b, v], GRAD_MODES%both, 'the chain of two matmul')
    end subroutine test_closed_form_derivatives

    ! the gradient of sum(merge(log(x), 0, x > 0)) at x = (0, 0.5, 2, -1): the branch not taken enters it as its
    ! slope times a zero cotangent, which is NaN at x = 0 (1/0) and 0 at x = -1; with the argument masked too,
    ! log(merge(x, 1, x > 0)), it is 0 at both, and 1/x at the positive elements in either form
    subroutine test_merge_gradient
        type(mlx_function)           :: f
        type(mlx_grad_function)      :: g
        type(mlx_array)              :: x
        type(mlx_array), allocatable :: values(:), grads(:)
        real(real32)                 :: slope(4)
        integer                      :: st
        write(*,'(a)') 'test_merge_gradient'
        x = mlx_from([0._real32, 0.5_real32, 2._real32, -1._real32])
        f = mlx_function(merge_log_sum)
        g = mlx_value_and_grad(f)
        call g%apply([x], values, grads, status=st)
        call assert_int(0, st, 'the gradient through merge applies')
        if( st == 0 )then
            call mlx_to(slope, grads(1))
            call assert_true(ieee_is_nan(slope(1)), 'through merge, the gradient at x = 0 is NaN: log''s slope there '//&
                &'times the zero cotangent of the branch not taken')
            call assert_true(all(bits_equal(slope(2:4), [2._real32, 0.5_real32, 0._real32])), &
                &'and 1/x at the positive elements, 0 at the negative one')
        endif
        f = mlx_function(masked_log_sum)
        g = mlx_value_and_grad(f)
        call g%apply([x], values, grads, status=st)
        call assert_int(0, st, 'the gradient through merge with the argument masked applies')
        if( st == 0 )then
            call mlx_to(slope, grads(1))
            call assert_true(all(bits_equal(slope, [0._real32, 2._real32, 0.5_real32, 0._real32])), &
                &'with the argument masked, log(merge(x, 1, x > 0)), the gradient is 0 at x = 0 and finite everywhere')
        endif
        call g%kill()
    end subroutine test_merge_gradient

    ! sum(merge(log(x), 0, x > 0))
    subroutine merge_log_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = sum(merge(log(inputs(1)), mlx_from(0._real32), inputs(1) > 0._real32))
        status = 0
    end subroutine merge_log_sum

    ! sum(merge(log(merge(x, 1, x > 0)), 0, x > 0))
    subroutine masked_log_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array) :: safe
        status = 1
        if( size(inputs) /= 1 ) return
        safe = merge(inputs(1), mlx_from(1._real32), inputs(1) > 0._real32)
        allocate(outputs(1))
        outputs(1) = sum(merge(log(safe), mlx_from(0._real32), inputs(1) > 0._real32))
        status = 0
    end subroutine masked_log_sum

    ! the derivative through a take of clamped indices, some far outside the array, by the comparison of
    ! mlxf_test_grad in float64 on the CPU device, in both modes: the clamp is a graph of integers, and the take of
    ! its result differentiates as a take of the edge columns
    subroutine test_clamped_take_derivative
        type(mlx_function) :: f
        type(mlx_array)    :: x
        write(*,'(a)') 'test_clamped_take_derivative'
        x = view_fixture([5, 4, 3], VIEW_SEED+300, .true.)
        f = mlx_function(clamped_take_sum)
        call check_grad(f, [x], GRAD_MODES%both, 'mlx_take of clamped indices')
    end subroutine test_clamped_take_derivative

    ! the scalar function and the inputs of entry which of VIEW_WRAPPERS: float64, but float32 for mlx_rfftn and
    ! mlx_conv1d, which MLX computes in float32 on the CPU; every input has a different extent in every dimension
    subroutine view_case( which, f, primals )
        integer,                      intent(in)  :: which
        type(mlx_function),           intent(out) :: f
        type(mlx_array), allocatable, intent(out) :: primals(:)
        integer :: s
        s = VIEW_SEED+10*which
        select case(which)
            case(1)
                f = mlx_function(slice_sum)
                allocate(primals(1))
                primals(1) = view_fixture([5, 4, 3], s+1, .true.)
            case(2)
                f = mlx_function(slice_update_sum)
                allocate(primals(2))
                primals(1) = view_fixture([5, 4, 3], s+1, .true.)
                primals(2) = view_fixture([2, 2, 2], s+2, .true.)
            case(3)
                f = mlx_function(take_sum)
                allocate(primals(1))
                primals(1) = view_fixture([5, 4, 3], s+1, .true.)
            case(4)
                f = mlx_function(take_along_sum)
                allocate(primals(1))
                primals(1) = view_fixture([5, 4, 3], s+1, .true.)
            case(5)
                f = mlx_function(gather_sum)
                allocate(primals(1))
                primals(1) = view_fixture([5, 4, 3], s+1, .true.)
            case(6)
                f = mlx_function(scatter_add_sum)
                allocate(primals(2))
                primals(1) = view_fixture([5, 4, 3], s+1, .true.)
                primals(2) = view_fixture([5, 1, 3, 2], s+2, .true.)
            case(7)
                f = mlx_function(reshape_sum)
                allocate(primals(1))
                primals(1) = view_fixture([3, 4, 5], s+1, .true.)
            case(8)
                f = mlx_function(transpose_sum)
                allocate(primals(1))
                primals(1) = view_fixture([3, 5, 2], s+1, .true.)
            case(9)
                f = mlx_function(permute_sum)
                allocate(primals(1))
                primals(1) = view_fixture([3, 4, 5], s+1, .true.)
            case(10)
                f = mlx_function(matmul_sum)
                allocate(primals(2))
                primals(1) = view_fixture([4, 3], s+1, .true.)
                primals(2) = view_fixture([3, 5], s+2, .true.)
            case(11)
                f = mlx_function(einsum_sum)
                allocate(primals(2))
                primals(1) = view_fixture([2, 3, 4], s+1, .true.)
                primals(2) = view_fixture([3, 5], s+2, .true.)
            case(12)
                f = mlx_function(tensordot_sum)
                allocate(primals(2))
                primals(1) = view_fixture([2, 3, 4], s+1, .true.)
                primals(2) = view_fixture([4, 5, 3], s+2, .true.)
            case(13)
                f = mlx_function(concatenate_sum)
                allocate(primals(2))
                primals(1) = view_fixture([3, 2, 4], s+1, .true.)
                primals(2) = view_fixture([3, 5, 4], s+2, .true.)
            case(14)
                f = mlx_function(stack_sum)
                allocate(primals(2))
                primals(1) = view_fixture([3, 4], s+1, .true.)
                primals(2) = view_fixture([3, 4], s+2, .true.)
            case(15)
                f = mlx_function(split_sum)
                allocate(primals(1))
                primals(1) = view_fixture([3, 7, 2], s+1, .true.)
            case(16)
                f = mlx_function(tril_sum)
                allocate(primals(1))
                primals(1) = view_fixture([5, 4, 2], s+1, .true.)
            case(17)
                f = mlx_function(diag_matrix_sum)
                allocate(primals(1))
                primals(1) = view_fixture([5, 4], s+1, .true.)
            case(18)
                f = mlx_function(diag_vector_sum)
                allocate(primals(1))
                primals(1) = view_fixture([4], s+1, .true.)
            case(19)
                f = mlx_function(rfftn_sum)
                allocate(primals(1))
                primals(1) = view_fixture([6, 5, 4], s+1, .false.)
            case(20)
                f = mlx_function(fftshift_sum)
                allocate(primals(1))
                primals(1) = view_fixture([5, 4, 3], s+1, .true.)
            case default
                f = mlx_function(conv1d_sum)
                allocate(primals(2))
                primals(1) = view_fixture([2, 9, 3], s+1, .false.)
                primals(2) = view_fixture([2, 3, 4], s+2, .false.)
        end select
    end subroutine view_case

    ! an array of Fortran shape shp in [-1, 1] from the seed, float64 when wide, else float32
    function view_fixture( shp, seed, wide ) result(a)
        integer, intent(in) :: shp(:), seed
        logical, intent(in) :: wide
        type(mlx_array) :: a, flat
        flat = seeded_array(seeded_uniform(product(shp), seed), wide)
        a = reshape(flat, shp)
    end function view_fixture

    ! sum(w * tanh(y)) with weights from the seed after part, of y's shape and kind; a complex y enters as its squared
    ! modulus
    function weighted_tanh( y, part ) result(s)
        type(mlx_array), intent(in) :: y
        integer,         intent(in) :: part
        type(mlx_array) :: s, w, flat, m
        if( y%kind() == MLX_DTYPES%complex64 )then
            m = real(y)*real(y)+aimag(y)*aimag(y)
        else
            m = y
        endif
        flat = seeded_array(seeded_uniform(int(m%size()), GRAD_WEIGHT_SEED+part), m%kind() == MLX_DTYPES%float64)
        w = reshape(flat, m%shape())
        s = sum(w*tanh(m))
    end function weighted_tanh

    ! the polynomial 3 x**3 - 2 x**2 + x - 5 elementwise, its slope, and the sums of the magnitudes of their terms
    elemental function poly( x ) result(y)
        real(real64), intent(in) :: x
        real(real64) :: y
        y = 3._real64*x**3-2._real64*x**2+x-5._real64
    end function poly

    elemental function poly_magnitude( x ) result(y)
        real(real64), intent(in) :: x
        real(real64) :: y
        y = 3._real64*abs(x)**3+2._real64*x**2+abs(x)+5._real64
    end function poly_magnitude

    elemental function poly_slope( x ) result(y)
        real(real64), intent(in) :: x
        real(real64) :: y
        y = 9._real64*x**2-4._real64*x+1._real64
    end function poly_slope

    elemental function poly_slope_magnitude( x ) result(y)
        real(real64), intent(in) :: x
        real(real64) :: y
        y = 9._real64*x**2+4._real64*abs(x)+1._real64
    end function poly_slope_magnitude

    ! the polynomial of the first input, elementwise
    subroutine poly_each( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = inputs(1)*inputs(1)*inputs(1)*3._real32-inputs(1)*inputs(1)*2._real32+inputs(1)-5._real32
        status = 0
    end subroutine poly_each

    ! the sum of the polynomial over the first input: a scalar
    subroutine poly_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable :: each(:)
        call poly_each(inputs, each, status)
        if( status /= 0 ) return
        allocate(outputs(1))
        outputs(1) = sum(each(1))
    end subroutine poly_sum

    ! exp(a x) of the two inputs, elementwise
    subroutine exp_each( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = exp(inputs(1)*inputs(2))
        status = 0
    end subroutine exp_each

    ! norm2 of the one input
    subroutine norm_value( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 0
        allocate(outputs(1))
        outputs(1) = norm2(inputs(1))
    end subroutine norm_value

    ! the sum of the norms of the two columns of the one input, taken as a (NV/2, 2) array
    subroutine norm_dim_value( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 0
        allocate(outputs(1))
        outputs(1) = sum(norm2(reshape(inputs(1), [NV/2, 2]), dim=1))
    end subroutine norm_dim_value

    ! the norm over both dimensions of the one input, taken as a (NV/2, 2) array
    subroutine norm_dims_value( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 0
        allocate(outputs(1))
        outputs(1) = norm2(reshape(inputs(1), [NV/2, 2]), [1, 2])
    end subroutine norm_dims_value

    ! mlx_mean of the one input
    subroutine mean_value( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 0
        allocate(outputs(1))
        outputs(1) = mlx_mean(inputs(1))
    end subroutine mean_value

    ! sum(exp(a x)) of the two inputs
    subroutine exp_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable :: each(:)
        call exp_each(inputs, each, status)
        if( status /= 0 ) return
        allocate(outputs(1))
        outputs(1) = sum(each(1))
    end subroutine exp_sum

    ! matmul(a, matmul(b, v)) of the three inputs: a vector
    subroutine chain_each( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 3 ) return
        allocate(outputs(1))
        outputs(1) = matmul(inputs(1), matmul(inputs(2), inputs(3)))
        status = 0
    end subroutine chain_each

    ! the sum of the chain's vector
    subroutine chain_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable :: each(:)
        call chain_each(inputs, each, status)
        if( status /= 0 ) return
        allocate(outputs(1))
        outputs(1) = sum(each(1))
    end subroutine chain_sum

    ! sum(p q) and, as a second output, p + q
    subroutine product_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(2))
        outputs(1) = sum(inputs(1)*inputs(2))
        outputs(2) = inputs(1)+inputs(2)
        status = 0
    end subroutine product_sum

    ! p q elementwise
    subroutine product_each( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = inputs(1)*inputs(2)
        status = 0
    end subroutine product_each

    ! x x elementwise
    subroutine square( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = inputs(1)*inputs(1)
        status = 0
    end subroutine square

    ! the sum of the square with the tripled-cotangent rule, built and applied inside the callback
    subroutine sum_of_custom( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_function)           :: f, g
        type(mlx_array), allocatable :: each(:)
        f = mlx_function(square)
        g = mlx_custom_vjp(f, tripled_cotangent)
        call g%apply(inputs, each, status=status)
        if( status /= 0 ) return
        allocate(outputs(1))
        outputs(1) = sum(each(1))
    end subroutine sum_of_custom

    ! sum(x stop_gradient(x))
    subroutine half_stopped( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = sum(inputs(1)*mlx_stop_gradient(inputs(1)))
        status = 0
    end subroutine half_stopped

    ! a callback that fails through its status
    subroutine failing( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        allocate(outputs(0))
        status = 7+0*size(inputs)
    end subroutine failing

    ! a function whose first output is not a scalar: nothing a gradient can be taken of
    subroutine vector_valued( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        allocate(outputs(1))
        outputs(1) = inputs(1)*2._real32
        status = 0
    end subroutine vector_valued

    ! a rule that is not the derivative, so that its use shows: three times the cotangent for the one input
    subroutine tripled_cotangent( primals, cotangents, outputs, vjps, status )
        type(mlx_array), intent(in)               :: primals(:), cotangents(:), outputs(:)
        type(mlx_array), allocatable, intent(out) :: vjps(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(primals) /= 1 .or. size(cotangents) /= 1 .or. size(outputs) /= 1 ) return
        allocate(vjps(1))
        vjps(1) = cotangents(1)*3._real32
        status = 0
    end subroutine tripled_cotangent

    ! a rule that uses its three lists differently: cotangent times input plus output
    subroutine mixed_rule( primals, cotangents, outputs, vjps, status )
        type(mlx_array), intent(in)               :: primals(:), cotangents(:), outputs(:)
        type(mlx_array), allocatable, intent(out) :: vjps(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(primals) /= 1 .or. size(cotangents) /= 1 .or. size(outputs) /= 1 ) return
        allocate(vjps(1))
        vjps(1) = cotangents(1)*primals(1)+outputs(1)
        status = 0
    end subroutine mixed_rule

    ! a rule that returns no array for its one input
    subroutine short_rule( primals, cotangents, outputs, vjps, status )
        type(mlx_array), intent(in)               :: primals(:), cotangents(:), outputs(:)
        type(mlx_array), allocatable, intent(out) :: vjps(:)
        integer,         intent(out)              :: status
        allocate(vjps(0))
        status = 0*(size(primals)+size(cotangents)+size(outputs))
    end subroutine short_rule

    ! the sum of the square under the rule that returns no array
    subroutine sum_of_short( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_function)           :: f, g
        type(mlx_array), allocatable :: each(:)
        f = mlx_function(square)
        g = mlx_custom_vjp(f, short_rule)
        call g%apply(inputs, each, status=status)
        if( status /= 0 ) return
        allocate(outputs(1))
        outputs(1) = sum(each(1))
    end subroutine sum_of_short

    ! twice the tangent of the one input
    subroutine doubled_tangent( primals, tangents, argnums, jvps, status )
        type(mlx_array), intent(in)               :: primals(:), tangents(:)
        integer,         intent(in)               :: argnums(:)
        type(mlx_array), allocatable, intent(out) :: jvps(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(primals) /= 1 .or. size(tangents) /= 1 .or. size(argnums) /= 1 ) return
        allocate(jvps(1))
        jvps(1) = tangents(1)*2._real32
        status = 0
    end subroutine doubled_tangent

    ! a rule for one tangent: the tangent times the position of the input it belongs to
    subroutine position_times_tangent( primals, tangents, argnums, jvps, status )
        type(mlx_array), intent(in)               :: primals(:), tangents(:)
        integer,         intent(in)               :: argnums(:)
        type(mlx_array), allocatable, intent(out) :: jvps(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(primals) /= 2 .or. size(tangents) /= 1 .or. size(argnums) /= 1 ) return
        allocate(jvps(1))
        jvps(1) = tangents(1)*real(argnums(1), real32)
        status = 0
    end subroutine position_times_tangent

    ! the product of a constant and the input, through a custom function whose jvp shows the position it is given
    subroutine constant_first( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_function) :: f, g
        type(mlx_array)    :: fixed
        fixed = mlx_from([1._real32, 1._real32, 1._real32])
        f = mlx_function(product_each)
        g = mlx_custom_function(f, jvp=position_times_tangent)
        call g%apply([fixed, inputs(1)], outputs, status=status)
    end subroutine constant_first

    ! the sum of x**3 over the first input
    subroutine cube_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        allocate(outputs(1))
        outputs(1) = sum(inputs(1)*inputs(1)*inputs(1))
        status = 0
    end subroutine cube_sum

    ! x**3 elementwise
    subroutine cube_each( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        allocate(outputs(1))
        outputs(1) = inputs(1)*inputs(1)*inputs(1)
        status = 0
    end subroutine cube_each

    ! the slope of x**3, 3 x**2, as the gradient of its sum taken inside the callback
    subroutine slope_by_grad( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_grad_function)      :: g
        type(mlx_array), allocatable :: values(:)
        g = mlx_value_and_grad(mlx_function(cube_sum))
        call g%apply(inputs, values, outputs, status=status)
    end subroutine slope_by_grad

    ! the slope of x**3 as a vector-Jacobian product with a cotangent of ones, taken inside the callback
    subroutine slope_by_vjp( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable :: values(:)
        type(mlx_array)              :: ones
        ones = mlx_from([1._real32, 1._real32, 1._real32])
        call mlx_vjp(mlx_function(cube_each), inputs, [ones], values, outputs)
        status = 0
    end subroutine slope_by_vjp

    ! a rule that shows the positions it was given: tangent 1 times its position plus tangent 2 times ten times its
    subroutine marked_tangents( primals, tangents, argnums, jvps, status )
        type(mlx_array), intent(in)               :: primals(:), tangents(:)
        integer,         intent(in)               :: argnums(:)
        type(mlx_array), allocatable, intent(out) :: jvps(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(primals) /= 2 .or. size(tangents) /= 2 .or. size(argnums) /= 2 ) return
        allocate(jvps(1))
        jvps(1) = tangents(1)*real(argnums(1), real32)+tangents(2)*real(10*argnums(2), real32)
        status = 0
    end subroutine marked_tangents

    ! the scalar functions of the wrappers' derivatives: sum(w * tanh(op(x))) of a section with strides of both signs
    subroutine slice_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_slice(inputs(1), [5, 4, 2], [1, 1, 3], stride=[-2, -3, 1]), 1)
        status = 0
    end subroutine slice_sum

    ! a strided section of the first input replaced by the second
    subroutine slice_update_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_slice_update(inputs(1), inputs(2), [2, 1, 2], [4, 3, 3], stride=[2, 2, 1]), 1)
        status = 0
    end subroutine slice_update_sum

    ! columns taken along dimension 2, some twice
    subroutine take_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array) :: idx
        status = 1
        if( size(inputs) /= 1 ) return
        idx = mlx_from(TAKE_COLUMNS)
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_take(inputs(1), idx, dim=2), 1)
        status = 0
    end subroutine take_sum

    ! columns taken along dimension 2 at indices clamped to its extent, 4: -7 and 0 read column 1, 9 and 100 column 4
    subroutine clamped_take_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array) :: idx, clamped, in_range
        status = 1
        if( size(inputs) /= 1 ) return
        idx = mlx_from([-7_int32, 2_int32, 9_int32, 0_int32, 3_int32, 100_int32])
        call mlx_clamp_indices(idx, 4, clamped, in_range)
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_take(inputs(1), clamped, dim=2), 1)
        status = 0
    end subroutine clamped_take_sum

    ! one row along dimension 1 for each element of a (2, 4, 3) index array
    subroutine take_along_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array) :: idx
        integer(int32)  :: rows(2, 4, 3)
        integer         :: i, j, l
        status = 1
        if( size(inputs) /= 1 ) return
        do l = 1, 3
            do j = 1, 4
                do i = 1, 2
                    rows(i, j, l) = int(mod(7*i+3*j+5*l, 5)+1, int32)
                end do
            end do
        end do
        idx = mlx_from(rows)
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_take_along_dim(inputs(1), idx, 1), 1)
        status = 0
    end subroutine take_along_sum

    ! (2, 1, 2) slabs gathered at three starts in dimensions 1 and 2
    subroutine gather_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array) :: rows, cols
        status = 1
        if( size(inputs) /= 1 ) return
        rows = mlx_from(GATHER_ROWS)
        cols = mlx_from(GATHER_COLS)
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_gather(inputs(1), [rows, cols], [1, 2], [2, 1, 2]), 1)
        status = 0
    end subroutine gather_sum

    ! two slabs of the second input added at the same column of the first
    subroutine scatter_add_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array) :: idx
        status = 1
        if( size(inputs) /= 2 ) return
        idx = mlx_from(SCATTER_COLUMNS)
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_scatter_add(inputs(1), idx, inputs(2), 2), 1)
        status = 0
    end subroutine scatter_add_sum

    ! a (3, 4, 5) array read as (6, 10)
    subroutine reshape_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(reshape(inputs(1), [6, 10]), 1)
        status = 0
    end subroutine reshape_sum

    ! dimensions 1 and 2 exchanged, dimension 3 a batch
    subroutine transpose_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(transpose(inputs(1)), 1)
        status = 0
    end subroutine transpose_sum

    ! dimensions in the order 3, 1, 2
    subroutine permute_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_permute(inputs(1), [3, 1, 2]), 1)
        status = 0
    end subroutine permute_sum

    ! the product of a (4, 3) and a (3, 5) matrix
    subroutine matmul_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(matmul(inputs(1), inputs(2)), 1)
        status = 0
    end subroutine matmul_sum

    ! a contraction whose result reorders the dimensions of its operands
    subroutine einsum_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_einsum('ijk,jl->kil', inputs), 1)
        status = 0
    end subroutine einsum_sum

    ! dimensions 2 and 3 of the first input contracted with dimensions 3 and 1 of the second
    subroutine tensordot_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_tensordot(inputs(1), inputs(2), [2, 3], [3, 1]), 1)
        status = 0
    end subroutine tensordot_sum

    ! the two inputs joined along dimension 2
    subroutine concatenate_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_concatenate(inputs, 2), 1)
        status = 0
    end subroutine concatenate_sum

    ! the two inputs stacked in a new dimension 2
    subroutine stack_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 2 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_stack(inputs, 2), 1)
        status = 0
    end subroutine stack_sum

    ! three parts cut before columns 3 and 6, each with weights of its own
    subroutine split_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_array), allocatable :: parts(:)
        status = 1
        if( size(inputs) /= 1 ) return
        call mlx_split(inputs(1), [3, 6], parts, dim=2)
        if( size(parts) /= 3 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(parts(1), 1)+weighted_tanh(parts(2), 2)+weighted_tanh(parts(3), 3)
        status = 0
    end subroutine split_sum

    ! the lower triangle below the first subdiagonal of each (5, 4) matrix of a batch
    subroutine tril_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_tril(inputs(1), k=-1), 1)
        status = 0
    end subroutine tril_sum

    ! the first superdiagonal of a (5, 4) matrix
    subroutine diag_matrix_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_diag(inputs(1), k=1), 1)
        status = 0
    end subroutine diag_matrix_sum

    ! the (5, 5) matrix holding a vector of four on its first subdiagonal
    subroutine diag_vector_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_diag(inputs(1), k=-1), 1)
        status = 0
    end subroutine diag_vector_sum

    ! the real transform over dimensions 3 and 1, halved along dimension 3, scaled by the square root of its size so
    ! that the squared moduli are of order one
    subroutine rfftn_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_rfftn(inputs(1), dims=[3, 1], norm=MLX_FFT_NORMS%ortho), 1)
        status = 0
    end subroutine rfftn_sum

    ! the zero frequency moved to the centre of dimensions 1 and 3
    subroutine fftshift_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_fftshift(inputs(1), dims=[1, 3]), 1)
        status = 0
    end subroutine fftshift_sum

    ! a (2, 9, 3) input correlated with (2, 3, 4) kernels at stride 2 and padding 1
    subroutine conv1d_sum( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        type(mlx_conv_spec) :: spec
        status = 1
        if( size(inputs) /= 2 ) return
        spec = mlx_conv_spec(stride=[2], padding=[1])
        allocate(outputs(1))
        outputs(1) = weighted_tanh(mlx_conv1d(inputs(1), inputs(2), spec), 1)
        status = 0
    end subroutine conv1d_sum

end module mlxf_transforms_tester
