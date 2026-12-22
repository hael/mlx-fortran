# How to time an MLX computation from Fortran

MLX is lazy and asynchronous: an operation records a graph and returns, and the device computes later, while the
program goes on. A clock placed the way one would place it around a Fortran loop therefore measures the wrong
thing, usually something much faster than the computation. This page shows how to time correctly, with the lines
of `test/consumer/mlxf_example_timing.f90`, a program the installed package builds and runs in
`scripts/check_install.sh`. It prints its times and judges none.

For a ready-made comparison of evaluation frequency, transfers and callback costs,
run the manual benchmark from a build with tests enabled.

```bash
MLX_ENABLE_TF32=0 build/test/mlxf_test_exec test=bench_user_costs suite=costs device=all
```

It checks the results outside the timed sections. See [the BLAS comparison](replace_blas.md)
to compare matrix products with and without transfers.

## An operator computes nothing

An operator builds a node of the graph and returns at once. A clock around it measures the building of the graph:

<!-- example: test/consumer/mlxf_example_timing.f90 -->
```fortran
! an operator computes nothing: this clock measures the building of a graph, not the product
t0 = now()
c = exp(matmul(a, a))
t_build = now() - t0
```

The time printed for this is that of building two nodes, whatever the size of `a`.

## Evaluate, then wait, inside the clock

`mlx_eval` runs the graph; `mlx_synchronize` waits until every device has finished what was queued. The clock
stops after both, so that a sample holds the whole computation and nothing of the next one. The first evaluation of
a graph compiles its kernels (on an M5 Ultra 42 to 60 ms for a new kernel source, and 140 ms for the first
application of a compiled function in a fresh process; pages 2 and 4 of `docs/algorithms/` have the
measurements), so one untimed pass comes first:

<!-- example: test/consumer/mlxf_example_timing.f90 -->
```fortran
! one untimed pass first: the first evaluation of a graph compiles its kernels
call mlx_eval(c)
call mlx_synchronize()
```

and each timed sample builds the graph again, evaluates it, and stops the clock after the device has finished:

<!-- example: test/consumer/mlxf_example_timing.f90 -->
```fortran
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
```

## Repeat until a sample is long enough, then take ten

A computation of a fraction of a millisecond is lost in the clock's resolution and in the wake-up of the device.
The program doubles the number of evaluations in a sample until one sample lasts at least 50 ms, then takes ten
samples of that size and reports the median and the range per evaluation, the way ArrayFire's `timeit` sizes its
repeats. The median is robust to one slow sample; the range shows how much the machine varied.

<!-- example: test/consumer/mlxf_example_timing.f90 -->
```fortran
! repeats sized so that one sample lasts at least 50 ms, then ten samples
reps = 1
do while( sample(reps) < MIN_SAMPLE .and. reps < MAX_REPS )
    reps = 2 * reps
end do
do k = 1, SAMPLES
    t(k) = sample(reps) / reps
end do
```

## Time the transfers apart

A copy to Fortran evaluates what it copies. Timed together with the computation it hides the cost of each; on
unified memory the copy is often the larger part for small arrays. Evaluate first, then time the copy alone:

<!-- example: test/consumer/mlxf_example_timing.f90 -->
```fortran
! the copy to Fortran timed apart from the computation: c is evaluated, so only the copy is in the clock
do k = 1, SAMPLES
    t0 = now()
    call mlx_to(y, c)
    copies(k) = now() - t0
end do
```

## Report the memory beside the time

A faster form that holds twice the memory may not fit the next problem. `mlx_reset_peak_memory` and
`mlx_peak_memory` give the peak of the memory MLX allocated over one evaluation:

<!-- example: test/consumer/mlxf_example_timing.f90 -->
```fortran
! the peak memory of one evaluation, beside its time
call mlx_reset_peak_memory()
c = exp(matmul(a, a))
call mlx_eval(c)
peak = mlx_peak_memory()
```

## Count the traces of a compiled function

A compiled function (`mlx_compile`) runs its Fortran callback to trace the graph the first time it is applied to
a shape, and again for a new shape or dtype; a trace costs far more than an application. A loop that traces inside
the clock times the tracing. `f%trace_count()` counts the callback's runs: read it before and after the timed loop,
and a count that moved means the loop timed a trace (apply once more before the clock, or keep the shapes fixed):

<!-- example: test/consumer/mlxf_example_timing.f90 -->
```fortran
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
```

The program prints both counts; they are equal when the loop timed applications only.

## The machine

- **Precision of the matrix products.** On a GPU with matrix units MLX may multiply float32 at a reduced
  precision unless `MLX_ENABLE_TF32=0` is set (the tests set it). The two settings time differently, so state
  which one was used: `mlxf_runtime_description()` prints it, with MLX's version and the device.
- **A quiet machine.** Run nothing else heavy while timing, and record the load (`uptime`) with the result.
  Processes that share one GPU share its queue: a second program's work lands inside your samples, and the
  range widens.
- **Repeat across runs.** One run's range is not the spread between runs: a later run on the same machine may
  differ by a few percent. To compare two versions of a code, run them alternately, several times each, and
  compare their medians; a difference smaller than the spread between runs of one version is not a difference.

## What a report of a timing contains

The machine (chip, memory, operating system), MLX's and mlx-fortran's versions, the device, `MLX_ENABLE_TF32`,
the shapes and dtypes, the number of evaluations a sample and of samples, the median and the range, the time of
the transfers apart, the peak memory, the trace counts of a compiled function before and after its loop, the
machine's load, and how the program was built (Debug or Release, the compiler). The issue template for performance
reports, `.github/ISSUE_TEMPLATE/performance.md`, asks for these.
