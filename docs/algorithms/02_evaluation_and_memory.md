# 2. Lazy graphs and unified memory

MLX does not compute when an operation is written. It records the operation in a graph and computes when a
result is needed. On Apple silicon the CPU and the GPU share one memory, so "moving data to the GPU" is not
an operation at all. Together these two facts decide how a Fortran program should be shaped to run fast, and
what a copy or a view costs. This page explains both and gives the measured costs.

## When a graph is evaluated

Operators never evaluate on their own. A graph is evaluated by:

- `mlx_eval(a)` or `mlx_eval([a, b, ...])`, which waits for the result;
- `mlx_async_eval(...)`, which queues the work and returns at once;
- any copy out to Fortran (`mlx_to`, `mlx_to_alloc`), any borrowed view (`mlx_view`) and `mlx_item`, which
  evaluate what they read.

`mlx_synchronize()` waits for everything queued on the devices.

**The overlap pattern.** From one thread, queue block n + 1 with `mlx_async_eval`, copy out block n, and let
the CPU consume it while the GPU works. The polar matching of [page 6](06_polar_matching.md) runs exactly so,
with one or two blocks in flight.

**A graph keeps everything it has not evaluated.** Every intermediate, and every scalar operand (each a buffer
of its own), stays alive until the graph runs. A loop `a = a*0.999 + 0.001` repeated 300,000 times without
evaluating exhausts Metal's resource limit while it is built (measured on the M5 Ultra; 100,000 steps
evaluate). The limit depends on the machine, MLX and the graph, so no count is safe: a loop evaluates at its own
batch boundary. The opposite mistake, evaluating every small step, pays the device's wait every step.

**Counting what has been built.** `mlx_built_since_eval()` says how many arrays the program has made since its
last evaluation: each operator's result, and each scalar operand, which is an array too, so one step of the loop
above adds 4. A program can print it at a batch boundary to see how large its graphs grow. The loop above stopped
after 997,996 arrays (step 249,500), on the GPU and on the CPU device alike: that is what this machine reached
with MLX 0.32.4, not a number to aim at. The count is of what was built, not of what is still waiting: the
library sees its handles, not MLX's graph, so evaluating one array resets it though another graph may wait.
`mlx_set_build_limit(n)` turns a forgotten evaluation into a clear stop: the operator that builds array n + 1
stops with a message that names the count, the limit and the remedy. No limit is set unless the program asks, and
the library never evaluates by itself: an automatic evaluation would put a wait where the program has none,
break the tracing of a compiled function, and change what every timing measures.

## Unified memory: what crosses, and what it costs

On Apple silicon an MLX array's buffer is ordinary memory that the CPU can read. The library offers three
ways across, and the choice is about copies, not transfers:

- **Copies, the default.** `mlx_from(x)` copies a Fortran array into a new MLX array; `mlx_to(y, a)` evaluates
  `a` and copies it into a Fortran array of the same kind and shape. A copy is always safe: the Fortran array
  and the MLX array are independent afterwards.
- **A read-only view.** `mlx_view(a, p)` evaluates `a` and points a Fortran pointer `p` at MLX's buffer, with no
  copy, when the array is contiguous in Fortran's order. `p` is valid until the next statement that changes `a`,
  and is never written through. The owner must be a named variable: a view of an expression dangles when the
  statement ends, because the expression's result is finalized there.
- **A buffer to fill.** `a = mlx_alloc(shape, mold, view)` gives an array whose storage the caller fills through
  a Fortran pointer: page-aligned host memory handed to MLX without a copy when Metal accepts it. Writes are
  allowed only until the array is first passed to the library, because a lazy graph may read the buffer at any
  later evaluation.

The views are what make host work cheap in the reference implementations: the PCG reconstruction forms its
double-precision yardstick of an inner product by reading the device's vectors through views
([page 9](09_pcg_reconstruction.md)), and the density statistics of its assembly run over a view of the
device's array.

The same lifetime rules apply on a discrete GPU. In the Blackwell tests, `mlx_alloc` copied the input
buffer. Reading through a pointer can still trigger a [device transfer](../reference/binding_contract.md#transfers-on-cuda)
even when the Fortran code makes no copy.

## Measured costs

Measured on the M5 Ultra (MLX 0.32.4, full float32 products, a Release build), median of five repeats after a
warm-up; the two values of a cell are two runs of the benchmark. They are measurements of this machine, not
promises.

| What | GPU | CPU device |
| --- | --- | --- |
| a small step (`a = a*0.999 + 0.001`, 4096 float32) evaluated at every step | 152 to 216 µs per step | 11.6 to 13.1 µs |
| the same steps evaluated once at the end | 6.5 to 7.3 µs per step | 4.4 to 4.9 µs |
| one element read through `mlx_item` | 19.1 to 19.5 µs | 10.5 to 12.5 µs |
| all 4096 elements read by one `mlx_to` | 0.15 µs per copy | 0.15 µs |
| 64 MiB in by `mlx_from` and out by `mlx_to` | 3.1 to 3.2 ms (42 GB/s) | 2.8 to 2.9 ms (47 GB/s) |
| the same through a fresh `mlx_alloc` buffer and `mlx_view` | 4.5 to 4.8 ms (allocating and filling the buffer dominates) | 4.8 ms |
| `exp(x)*2 + 1` on 4096 values, direct; compiled (warm) | 157 µs; 142 µs | 13.6 to 15.1 µs; 11.4 to 11.5 µs |
| a compiled function's first application | 140 ms in a fresh process, 1.3 ms with MLX's kernel cache warm | 0.35 to 0.38 ms |

What follows from it:

- On the GPU, a small operation costs the evaluation's wait, not its arithmetic: build a batch of work and
  evaluate it once.
- Read many elements with one copy, never with `mlx_item` in a loop.
- `mlx_alloc` saves a copy only when the data are produced into its buffer, not when a host array must be
  copied into it anyway.
- A host wait inside a pipeline of large work is cheap: in the PCG solve the evaluation and copy of a vector
  of 25,600 to 65,536 partial sums costs 0.16 to 0.17 ms, under 1 % of an iteration
  ([page 9](09_pcg_reconstruction.md)).

## Memory

`mlx_active_memory()`, `mlx_peak_memory()` and `mlx_cache_memory()` report what MLX holds; limits can be set
for the memory and the buffer cache. Over-subscribing unified memory does not fail, it pages, so work is sized
from the measured peak and a budget, not by catching failures. One buffer beyond the device's maximum length
fails the evaluation with a status, and MLX stays usable.

Two measured surprises shape the reference implementations. MLX's GPU Fourier transforms need much working
memory: one forward and inverse pair at 512³ peaks at 6.0e9 bytes, and the PCG solve at that size at 1.14e10
bytes against a resident set of 1.08e9 bytes (counted from the arrays the solve holds). And MLX keeps freed buffers in a cache, which counts in a
process's footprint (up to 11.3e9 bytes in the projection chain of [page 7](07_projection_and_insertion.md)).

## Where to read the rules in full

See [transfers](../reference/binding_contract.md#4-data-in-and-out) and
[evaluation and memory](../reference/binding_contract.md#8-evaluation-and-memory) in the binding contract.
The [installed package guide](../guides/use_installed.md#costs) compares costs.
