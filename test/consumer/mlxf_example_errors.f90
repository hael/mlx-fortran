!@descr: what a caller handles: whether the GPU can be used, asked once; a status with mlx_last_error(); the named owner of mlx_view
! mlxf_example_errors [require-gpu]: asks once whether this process can use the GPU (gpu_usable, of checked calls
! only), tells the sessions apart (a GPU, Metal or CUDA; a GPU backend without a GPU; a CPU-only MLX), runs where
! MLX can allocate, prints SKIP and exits 0 where it cannot (a failure under require-gpu).
program mlxf_example_errors
use, intrinsic :: iso_fortran_env, only: real32
use mlxf, only: mlx_array, mlx_from, mlx_to, mlx_view, mlx_last_error, mlx_metal_is_available, mlx_cuda_is_available, &
                mlx_device_count, mlx_set_default_device, MLX_DEVICES, exp, mlx_default_device, mlx_from_checked, &
                mlx_custom_kernel, mlx_custom_kernel_spec, matmul
implicit none
type(mlx_array)               :: a, w
real(real32)                  :: x(6), y(5)
real(real32), pointer         :: p(:)
character(len=32)             :: arg
character(len=:), allocatable :: why
integer                       :: status
logical                       :: gpu_backend, usable, kernels
call get_command_argument(1, arg)
! asked once, before any work: can this process use the GPU, and its custom kernels? A program that has a CPU
! route takes it when the answer is no, and prints the reason
call gpu_usable(usable, kernels, why)
if( usable .and. kernels )then
    write(*,'(a)') 'the GPU can be used, custom kernels included'
else if( usable )then
    write(*,'(a)') 'the GPU can be used, without custom kernels: '//why
else
    write(*,'(a)') 'the GPU cannot be used: '//why
endif
if( trim(arg) == 'require-gpu' .and. .not. (usable .and. kernels) )then
    error stop 'mlxf_example_errors: require-gpu, and the GPU cannot be used'
endif
! the session: a GPU opens (Metal or CUDA); or a GPU backend is built in but no GPU opens (MLX cannot allocate at
! all); or MLX is CPU-only
gpu_backend = mlx_metal_is_available()
if( mlx_cuda_is_available() ) gpu_backend = .true.
if( mlx_device_count(MLX_DEVICES%gpu) > 0 )then
    write(*,'(a)') 'session: a GPU (Metal or CUDA); both devices allocate'
    call mlx_set_default_device(MLX_DEVICES%gpu)
else if( trim(arg) == 'require-gpu' )then
    error stop 'mlxf_example_errors: require-gpu, and no GPU device in this session'
else if( .not. gpu_backend )then
    write(*,'(a)') 'session: a CPU-only MLX; the CPU device allocates'
    call mlx_set_default_device(MLX_DEVICES%cpu)
else
    write(*,'(a)') 'SKIP: mlxf_example_errors: Metal or CUDA without a GPU (headless, sandboxed, virtual, none '//&
        &'visible); MLX cannot allocate'
    stop
endif
x = [1., 2., 3., 4., 5., 6.]
a = mlx_from(x)
! a recoverable failure: a checked procedure returns a status and leaves the message in mlx_last_error()
call mlx_to(y, a, status=status)
if( status == 0 ) error stop 'mlxf_example_errors: copying 6 elements into 5 was accepted'
write(*,'(a)') 'refused with a status: '//mlx_last_error()
! the library and MLX stay usable after it
call mlx_to(x, a, status=status)
if( status /= 0 ) error stop 'mlxf_example_errors: the copy after the refusal failed'
! mlx_view points at MLX's storage; its owner is a named variable, so p is valid while w is unchanged
! (call mlx_view(exp(a), p) would dangle: the expression's result is finalized when the statement ends)
w = exp(a)
call mlx_view(w, p, status=status)
if( status /= 0 ) error stop 'mlxf_example_errors: the view was refused'
if( .not. all(abs(p - exp(x)) <= 1.e-6 * exp(x)) ) error stop 'mlxf_example_errors: wrong values through the view'
write(*,'(a,6f9.4)') 'through the view of w: ', p
call w%kill()
nullify(p)
write(*,'(a)') 'mlxf_example_errors: passed'

contains

    ! whether this process can use the GPU, and whether its driver compiles and runs a custom kernel; why says what
    ! failed (empty when both hold). Every step is a checked call, so the answer is a status and a message, never
    ! a stop, and nothing is allocated before a GPU device is known to open. The default device is left as it was
    subroutine gpu_usable( usable, kernels, why )
        logical,                       intent(out) :: usable, kernels
        character(len=:), allocatable, intent(out) :: why
        type(mlx_custom_kernel_spec) :: spec
        type(mlx_custom_kernel)      :: k
        type(mlx_array)              :: m, c
        type(mlx_array), allocatable :: outs(:)
        real(real32)                 :: h(2, 2), r(2, 2)
        integer                      :: st, previous
        usable  = .false.
        kernels = .false.
        why     = ''
        ! 1. a GPU device opens here: none with a CPU-only MLX, or headless, sandboxed, or hidden from the process;
        !    without one a Metal or CUDA build of MLX cannot allocate at all, so this is asked first
        if( mlx_device_count(MLX_DEVICES%gpu) <= 0 )then
            why = 'no GPU device opens in this session'
            return
        endif
        previous = mlx_default_device()
        ! 2. it can be selected
        call mlx_set_default_device(MLX_DEVICES%gpu, status=st)
        if( st /= 0 )then
            why = 'the GPU cannot be selected: '//mlx_last_error()
            return
        endif
        ! 3. it takes an upload and evaluates a small product: mlx_from_checked returns a status where the device
        !    refuses the allocation, and mlx_to one where the evaluation fails
        h = reshape([1., 2., 3., 4.], [2, 2])
        call mlx_from_checked(h, m, st)
        if( st == 0 )then
            c = matmul(m, m)
            call mlx_to(r, c, status=st)
        endif
        if( st /= 0 )then
            why = 'the GPU cannot allocate or evaluate: '//mlx_last_error()
        else if( .not. all(abs(r - matmul(h, h)) <= 1.e-5) )then
            why = 'the GPU evaluates a small product wrongly'
        endif
        if( len(why) > 0 )then
            call mlx_set_default_device(previous, status=st)
            return
        endif
        usable = .true.
        ! 4. its driver compiles and runs a custom kernel (one thread an element: out = inp + 1). The source is
        !    compiled at the first evaluation, so the status that tells is the evaluation's
        spec%name          = 'gpu_usable_probe'
        spec%input_names   = ['inp']
        spec%output_names  = ['out']
        spec%source        = 'uint elem = thread_position_in_grid.x;'//new_line('a')//'out[elem] = inp[elem] + 1.0f;'
        spec%cuda_source   = 'int elem = blockIdx.x * blockDim.x + threadIdx.x;'//new_line('a')// &
                             'if (elem >= 4) return;'//new_line('a')//'out[elem] = inp[elem] + 1.0f;'
        spec%grid          = [4, 1, 1]
        spec%threadgroup   = [4, 1, 1]
        spec%output_shapes = [2, 2]
        call k%new(spec, status=st)
        if( st == 0 ) call k%apply([m], outs, status=st)
        if( st == 0 ) call mlx_to(r, outs(1), status=st)
        if( st /= 0 )then
            why = 'the GPU does not compile or run a custom kernel: '//mlx_last_error()
        else if( .not. all(abs(r - (h + 1.)) <= 1.e-6) )then
            why = 'the GPU runs a custom kernel wrongly'
        else
            kernels = .true.
        endif
        call mlx_set_default_device(previous, status=st)
    end subroutine gpu_usable

end program mlxf_example_errors
