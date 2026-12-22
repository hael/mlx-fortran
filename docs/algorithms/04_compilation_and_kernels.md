# 4. Fortran callbacks, compilation and custom GPU kernels

Most work is written as ordinary array operations. Two mechanisms go further: a Fortran subroutine can be
turned into an MLX function, which MLX can differentiate and compile into fused kernels; and a GPU kernel can
be written by hand in Metal or CUDA and inserted into a graph as one node. This page explains both, and
the measured facts about kernels that every fused kernel of the reference implementations rests on.

## Fortran callbacks and graph compilation

`f = mlx_function(callback)` wraps a Fortran subroutine that takes an array of input handles and returns an
array of output handles and a status:

```fortran
subroutine callback(inputs, outputs, status)
    type(mlx_array), intent(in) :: inputs(:)
    type(mlx_array), allocatable, intent(out) :: outputs(:)
    integer, intent(out) :: status
end subroutine callback
```

The callback builds a graph from its inputs. `call f%apply(inputs, outputs, status)` runs it. Three things can
be done with such a function:

- **Compile it.** `g = mlx_compile(f)` traces the callback once and lets MLX fuse its element-wise chains into
  fewer GPU kernels. A compiled function is for the shapes it was traced with, unless compiled `shapeless`, which
  lets one trace serve other extents of the same rank and kind. The callback runs only at a trace; a counter
  on the function says how often.
- **Differentiate it.** `mlx_value_and_grad`, `mlx_vjp` and `mlx_jvp` give gradients and Jacobian products of
  the callback's graph, with positions among the inputs counted from 1 and derivatives in the Fortran shape of
  what they are taken with respect to.
- **Call it from C++ safely.** The callback is reached through a C trampoline. It must return a status rather
  than stop, because a Fortran `stop` cannot unwind through C++ frames; the library turns a missing or stale
  output into a failure.

The interface is a subroutine with an `intent(out)` allocatable list, not a function returning an array,
because GNU Fortran 16.2 frees an allocatable array result of a finalizable type before finalizing it when
the result is passed straight on as an argument.

**What compilation bought.** In the polar matching of [page 6](06_polar_matching.md), the last stage of the
dense score (about twenty array operations over a tile's rows) is a compiled function; it is the reference
form there. In isolation `exp(x)*2 + 1` on 4096 values took 142 µs compiled against 157 µs direct on the GPU.
Compiling does not pay for a function applied once: the first application in a fresh process took 140 ms. In
the PCG reconstruction a compiled iteration was bounded by measurement at 1.13 to 1.19 times the driver's speed,
below the 1.30 a second form must earn, and was not written ([page 9](09_pcg_reconstruction.md)).

## Custom kernels

`k = mlx_custom_kernel(spec)` builds a kernel from a record of plain components, and
`call k%apply(inputs, outputs, status)` adds one application of it to the graph. The record holds the kernel's
name, its source, the names of its input and output buffers, the launch grid and threadgroup, the outputs'
Fortran shapes and kinds, template parameters, and switches (an initial value for the outputs, atomic outputs,
whether a strided input is copied first). MLX writes the function's signature; the source is its body.

**A kernel is for a measured bottleneck.** It runs on the GPU only, so the graph form of the same computation
stays: it is the CPU path and the reference against which the kernel is judged. In this repository a kernel
is kept only when it makes the whole workload, not the kernel alone, more than 30 % faster
([page 5](05_reference_implementations.md)).

**One spec, two backends.** The record has a Metal source and a CUDA source; the kernel takes the one of the
backend MLX was built with. A kernel that gains a CUDA source changes nothing else, so a program written for
the Apple GPU needs only its kernel sources for NVIDIA. The [kernel checks](../reference/binding_contract.md#math-mode-and-validation)
cover compilation with NVRTC and execution on Blackwell. With the pinned CUDA build, processes can
share a [cache of compiled kernels](../reference/binding_contract.md#the-compiled-kernel-cache-on-cuda).

### The source sees MLX's layout

Inside the source the Fortran view ends: the buffer is MLX's, row-major and 0-based, the shape reversed. A
Fortran array `a(n1, n2)` is MLX's `[n2, n1]`: `a_shape[0]` is n2, `a_shape[1]` is n1, and `a(i, j)` is
`a[(j-1)*n1 + (i-1)]`. In general element (i1, ..., ir) sits at its position in Fortran's array element order,
less one. So one thread per element, `elem = thread_position_in_grid.x` with a grid of `size(a)` threads,
visits the array in Fortran's own order. Index values a Fortran program stores in an array stay as stored: the
reference implementations pass 1-based values and the source subtracts 1.

### Facts measured through the wrapper

These were measured with MLX 0.32.4 on the M5 Ultra, by dedicated probes and by the kernels of the reference
implementations. Each one decides how a kernel is written.

- **Math mode.** Kernels built through mlx-c run in MLX's default safe mode. A compensated sum is honoured, not
  optimised away. `metal::precise::exp` is within one unit in the last place of the correctly rounded value and
  equal to MLX's own `exp`; plain `exp` is 62 units off. `fma` is a true fused multiply-add, while MLX's
  compiled graph does not contract `a*b + c`, so a kernel and its graph form can differ by one unit there. A
  kernel that needs accuracy calls the `precise` functions.
- **Threadgroup memory and SIMD-group functions work**, though MLX's documentation does not name them: a
  `threadgroup` array with a barrier after each level gives exact group sums for 32 to 1,024 threads (and
  wrong ones from 256 threads up without the barriers); `simd_sum`, `simd_min`, `simd_prefix_inclusive_sum`,
  `simd_shuffle` and the lane attributes are exact; a fixed reduction tree is bit-repeatable over runs and
  processes. Arrays up to 32,768 bytes build; 65,536 bytes is refused at evaluation with a status, and the
  process continues.
- **Atomic float32 outputs add correctly, in no fixed order.** One million additions of 0.1 to one element
  land within 3.5e-6 of the exact sum, but an insertion of 2.84e8 deposits gives different bits in up to 49 % of
  its elements from run to run ([page 12](12_determinism.md)).
- **MLX compiles a source once per process and keys its kernel library by the source alone.** The first
  evaluation of a new source cost 42.0 to 60 ms in different measurements; a second kernel object of the same
  source with another grid cost 0.2 ms to build and apply in one measurement and 2.6 to 3.1 ms at its first
  evaluation in another.
- **So sizes that change per call go in an input, not a template.** An int32 input of fewer than 8 elements
  (which MLX places in Metal's constant space) gave the same bits and the same time per launch as template
  integers, and a new value cost 2.6 to 3.1 ms instead of about 42 ms. Templates are for constants of a run.
- **The threadgroup size did not matter once the GPU was warm** for the tail kernel of the polar score (64 was
  kept), and was within 5 % across 128 to 512 threads for the pose kernel of [page 8](08_pose_refinement.md).
- **An edge threadgroup is smaller, and says so.** On a grid that is not a multiple of the threadgroup, MLX launches the
  grid's exact extents, and Metal reports the smaller `threads_per_threadgroup` of a group at the grid's edge. A kernel
  that places a tile as "group index times group size" misplaces the edge tiles; the insertion's pull (a kernel since
  removed with the gridding reconstructor's miniature) took its tile's origin from `thread_position_in_grid −
  thread_position_in_threadgroup` and its size from an input. A small fixture
  hid the defect (n = 16); SIMPLE's size showed it (n = 160, errors of 1.0 in 4,864 voxels).
- **An explicit `fma` is honoured and nothing is contracted on its own.** Over a million coordinates the kernel's
  `fma(k, r2, h·r1)` equalled the host's `ieee_fma` bit for bit, and a plain `h·r1 + k·r2` equalled the host's two
  roundings; the two forms differ in 31 % of them. So a kernel and a host loop can be made to round alike.
- **A compiled function around a kernel gains nothing,** and MLX refuses to compile one shapeless ("cannot infer
  output shapes"): a kernel's grid and output shapes belong to the kernel object.

## Where to read the rules in full

See [callbacks and compilation](../reference/binding_contract.md#11-fortran-callbacks-and-graph-compilation),
[custom kernels](../reference/binding_contract.md#12-custom-kernels-metal-and-cuda-sources)
and [function transforms](../reference/binding_contract.md#14-function-transforms-functions-in-files-compilation-controls)
in the binding contract. [Page 10](10_kernel_forms.md) compares ways of writing a kernel.
