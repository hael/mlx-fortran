!@descr: timing a lazy, asynchronous computation: evaluate and wait inside the clock, warm up, repeat, median and range, the traces of a compiled function
! mlxf_example_timing [require-gpu]: the program docs/guides/time.md shows. It prints its times and judges none.
! It runs on the GPU where one opens, on the CPU device of a CPU-only MLX, and prints SKIP and exits 0 where MLX
! cannot allocate (a failure under require-gpu).
! A module callback needs no executable stack with GNU Fortran on Linux.
module mlxf_example_timing_callback
use mlxf, only: mlx_array, matmul, exp
implicit none
private
public :: exp_product

contains

    ! the function the compiled form traces: exp(matmul(x, x)) of its one input
    subroutine exp_product( inputs, results, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: results(:)
        integer,                      intent(out) :: status
        status = 1
        if( size(inputs) /= 1 ) return
        allocate(results(1))
        results(1) = exp(matmul(inputs(1), inputs(1)))
        status = 0
    end subroutine exp_product

end module mlxf_example_timing_callback

program mlxf_example_timing
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use mlxf_example_timing_callback,  only: exp_product
use mlxf,                          only: mlx_array, mlx_from, mlx_to, mlx_eval, mlx_synchronize, matmul, exp, &
                                         mlx_peak_memory, mlx_reset_peak_memory, mlxf_runtime_description, &
                                         mlx_metal_is_available, mlx_cuda_is_available, mlx_device_count, &
                                         mlx_set_default_device, MLX_DEVICES, mlx_function, mlx_compile
implicit none
integer,      parameter :: N = 512, SAMPLES = 10, MAX_REPS = 65536
real(real64), parameter :: MIN_SAMPLE = 0.05_real64
type(mlx_array) :: a, c
type(mlx_array), allocatable :: outputs(:)
type(mlx_function) :: f
real(real32), allocatable :: x(:,:), y(:,:)
real(real64)      :: t(SAMPLES), copies(SAMPLES), t0, t_build, t_compiled
integer(int64)    :: peak
integer           :: i, k, reps, traces_before, traces_after
character(len=32) :: arg
call get_command_argument(1, arg)
if( mlx_device_count(MLX_DEVICES%gpu) > 0 )then
    call mlx_set_default_device(MLX_DEVICES%gpu)
else if( trim(arg) == 'require-gpu' )then
    error stop 'mlxf_example_timing: require-gpu, and no GPU device in this session'
else if( mlx_metal_is_available() .or. mlx_cuda_is_available() )then
    write(*,'(a)') 'SKIP: mlxf_example_timing: Metal or CUDA without a GPU; MLX cannot allocate'
    stop
endif
allocate(x(N, N), y(N, N))
x = reshape([(real(mod(i, 7), real32) / 7._real32, i = 1, N*N)], [N, N])
a = mlx_from(x)

! an operator computes nothing: this clock measures the building of a graph, not the product
t0 = now()
c = exp(matmul(a, a))
t_build = now() - t0

! one untimed pass first: the first evaluation of a graph compiles its kernels
call mlx_eval(c)
call mlx_synchronize()

! repeats sized so that one sample lasts at least 50 ms, then ten samples
reps = 1
do while( sample(reps) < MIN_SAMPLE .and. reps < MAX_REPS )
    reps = 2 * reps
end do
do k = 1, SAMPLES
    t(k) = sample(reps) / reps
end do

! the copy to Fortran timed apart from the computation: c is evaluated, so only the copy is in the clock
do k = 1, SAMPLES
    t0 = now()
    call mlx_to(y, c)
    copies(k) = now() - t0
end do

! the peak memory of one evaluation, beside its time
call mlx_reset_peak_memory()
c = exp(matmul(a, a))
call mlx_eval(c)
peak = mlx_peak_memory()

! a compiled function traces its callback at its first application to a shape: apply it once untimed, and read its
! count of traces before and after the timed loop; a count that moved means the loop timed a trace
f = mlx_compile(mlx_function(exp_product))
call f%apply([a], outputs)
call mlx_eval(outputs)
call mlx_synchronize()
traces_before = f%trace_count()
t0 = now()
do k = 1, SAMPLES
    call f%apply([a], outputs)
    call mlx_eval(outputs)
end do
call mlx_synchronize()
t_compiled = (now() - t0) / SAMPLES
traces_after = f%trace_count()

write(*,'(a)') mlxf_runtime_description()
write(*,'(a,i0,a,i0,a)') 'exp(matmul(a, a)) of (', N, ', ', N, ') float32'
write(*,'(a,es10.3,a)') '  building the graph: ', t_build, ' s (nothing computed)'
write(*,'(a,i0,a,i0,a)') '  ', SAMPLES, ' samples of ', reps, ' evaluations each'
write(*,'(a,es10.3,a,es10.3,a,es10.3,a)') '  per evaluation: median ', median(t), ' s, range ', minval(t), &
    &' to ', maxval(t), ' s'
write(*,'(a,es10.3,a,es10.3,a,es10.3,a)') '  copy to Fortran: median ', median(copies), ' s, range ', &
    &minval(copies), ' to ', maxval(copies), ' s'
write(*,'(a,i0,a)') '  peak memory of one evaluation: ', peak, ' bytes'
write(*,'(a,es10.3,a)') '  compiled, per application: ', t_compiled, ' s'
write(*,'(a,i0,a,i0)') '  traces of the compiled function before and after its loop: ', traces_before, ' and ', &
    &traces_after
if( traces_after /= traces_before ) write(*,'(a)') '  the loop timed a trace: apply once more before the clock'

contains

    ! the wall clock in seconds
    function now() result(s)
        real(real64)   :: s
        integer(int64) :: count, rate
        call system_clock(count, rate)
        s = real(count, real64) / real(rate, real64)
    end function now

    ! the seconds of count evaluations: each builds the graph again, evaluates it, and the clock stops only after
    ! the device has finished
    function sample( count ) result(s)
        integer, intent(in) :: count
        real(real64) :: s
        integer      :: r
        s = now()
        do r = 1, count
            c = exp(matmul(a, a))
            call mlx_eval(c)
        end do
        call mlx_synchronize()
        s = now() - s
    end function sample

    ! the median of a few values
    function median( v ) result(m)
        real(real64), intent(in) :: v(:)
        real(real64) :: m, w(size(v)), swap
        integer      :: p, q
        w = v
        do p = 2, size(w)
            do q = p, 2, -1
                if( w(q) >= w(q-1) ) exit
                swap   = w(q)
                w(q)   = w(q-1)
                w(q-1) = swap
            end do
        end do
        m = w((size(w) + 1) / 2)
        if( mod(size(w), 2) == 0 ) m = 0.5_real64 * (w(size(w) / 2) + w(size(w) / 2 + 1))
    end function median

end program mlxf_example_timing
