# How mlx-fortran works

This section describes how mlx-fortran maps modern Fortran onto MLX, Apple's array framework for the unified
CPU and GPU memory of Apple silicon, and what came of using it on real scientific work: GPU implementations of
the computations that dominate the cryo-EM package SIMPLE, each judged against an independent double-precision
reference, with their measured speed and accuracy. It is written for a reviewer who knows Fortran, GPU
computing and numerical analysis but not this code, and for people who use the library and want to know why it
behaves as it does. Each section ends with the pages that give it in full.

## The shape of the method

MLX offers lazily evaluated arrays, function transforms (gradients, compilation into fused kernels) and custom
GPU kernels, through interfaces in Python, Swift, C++ and C. mlx-fortran binds its C API (mlx-c) so that a
Fortran program gets all of that while keeping Fortran's own view of data: column-major arrays, 1-based
dimensions, indices and positions, and the names of the Fortran intrinsics (`matmul`, `sum`, `exp`).

Around that core, the library and its worked examples add four things that the rest of this page explains:

1. The translation between Fortran's world and MLX's is the library's job, done inside the graph, and costs
   neither a copy nor a transpose.
2. Handles to MLX objects behave like Fortran values, MLX errors never end the program from inside C++, and the
   forms that GNU Fortran mishandles are caught, at run time or before the build.
3. On unified memory the host's double precision is always at hand. The GPU does the bulk work in float32; the
   few quantities that decide a result are finished in double on the host, from float32 partial results small
   enough to copy cheaply.
4. Every GPU algorithm exists first as a graph of library operations, which is its reference and CPU path; a
   hand-written kernel is kept only when it makes the whole workload more than 30 % faster, inside every accuracy
   and repeatability check.

## Fortran's view, MLX's arrays

A Fortran array of shape (n1, ..., nr) and an MLX array of shape [nr, ..., n1] are the same bytes in the same
order: column-major order of a shape is row-major order of the reversed shape. So the library hands MLX the
Fortran buffer as it is, reports the Fortran shape back, and turns Fortran dimension d into MLX axis r − d.
Everything else follows: an operation along dimension 1 runs along MLX's contiguous axis; broadcasting aligns
leading Fortran dimensions; `matmul(a, b)` calls MLX's product with the operands exchanged, which over the same
bytes is the Fortran product; index arguments and results are 1-based, shifted by one inside the graph. A
Fortran program never writes a C-order shape or a 0-based index, except in the source of a hand-written GPU
kernel, which reads MLX's buffer.

Scalars are weak: `x + 0.1_real64` with a float32 `x` stays float32, so that a double literal never turns a GPU
graph into a float64 graph the GPU cannot run. Real transforms halve the first listed dimension, as FFTW's Fortran
interface does, which happens to be MLX's own default once the shape is reversed; SIMPLE's packed spectra and the
device's pass between each other without a permutation.

In full: [Fortran's view of MLX's arrays](00_fortran_view.md).

## Handles, lifetime and errors

The C layer is generated at build time from the mlx-c headers that are linked, and checked against an independent
list of their prototypes. The hand-written layer gives `type(mlx_array)` a counted handle: assignment shares the
MLX object, finalization releases it, and a registry with serial numbers detects a handle copied behind the
defined assignment's back before it can reach a freed object. Two forms leak in GNU Fortran because the compiler
never finalizes them (a function result inside an array constructor of handles, and one assigned to a whole array
of handles); an installed checker reads a program's sources and reports them with their safe spelling before the
build.

MLX's error handler is replaced by one that records the message and returns. An error while a graph is built is
a program error and stops with a message; an error at run time (evaluation, copying, files, memory, a callback, a
kernel) returns a status, and MLX stays usable. No procedure that C++ calls ever stops.

In full: [handles, lifetime and errors](01_lifetime_and_errors.md).

## Lazy graphs and unified memory

Operations build a graph; it is evaluated when a result is needed (an explicit evaluation, a copy out, a view).
On Apple silicon the GPU's buffers are ordinary memory, so there is no transfer to manage, only copies to choose:
copying in and out is the default and always safe, a read-only view borrows MLX's buffer without a copy, and a
writable buffer can be handed to MLX before the graph uses it.

What matters for speed is the number of evaluations. On the M5 Ultra a small step evaluated at every step cost 152
to 216 µs on the GPU against 6.5 to 7.3 µs when the steps were evaluated together; reading one element cost 19 µs,
reading 4096 in one copy 0.15 µs. A graph that is never evaluated keeps every intermediate alive and eventually
exhausts the GPU's resources, so a loop evaluates at its own batch boundary. Inside large work a host wait is cheap:
in the PCG solve the evaluation and copy of tens of thousands of partial sums costs 0.17 ms, under 1 % of an
iteration.

In full: [lazy graphs and unified memory](02_evaluation_and_memory.md).

## Devices, threads and processes

The GPU is the default device when present; nothing falls back silently between devices or kinds, and float64
exists on the CPU device only. Graphs are built and evaluated from one thread, the program's initial thread: in an
OpenMP build a library call from any other thread of a parallel region stops. Host work runs in parallel regions on data copied out, and the device work is
submitted serially between them; the pose refinement does exactly that, round after round.

SIMPLE runs as several part processes, each with a team of threads, all sharing the one GPU. Every benchmark is
therefore run alone and as 3 and 6 simultaneous processes, judged on the time from a common start to the last
process's exit (summed per-process rates were measured to mislead when processes drift apart), and reports memory
per process, which is bought or traded for fewer parts, never a reason to reject a faster form.

In full: [devices, streams, threads and processes](03_devices_and_threads.md).

## Compilation and custom kernels

A Fortran subroutine becomes an MLX function that MLX can compile into fused kernels or differentiate; it returns a
status instead of stopping, because it is called from C++. A custom kernel is a record holding a Metal source (and a
CUDA source, for MLX's NVIDIA backend), its launch configuration and its outputs' Fortran shapes; MLX writes the
signature and compiles the source once per process. The facts the reference kernels rest on were measured through
the wrapper: kernels run in MLX's safe math mode, which honours compensated sums and gives `metal::precise::exp`
within one unit (plain `exp` is 62 units off); threadgroup memory and the SIMD-group functions work exactly; atomic
float32 outputs add correctly in no fixed order; sizes that change per call belong in an input (a new value costs
about 3 ms) rather than a template (about 42 ms, a new source).

In full: [Fortran callbacks, compilation and custom GPU kernels](04_compilation_and_kernels.md).

## The reference implementations

To learn what the library is worth on real science, the repository carries GPU implementations of the
computations that carry SIMPLE's time: polar matching, projection, continuous pose refinement and the PCG
reconstruction (an insertion of planes for SIMPLE's gridding reconstructor was carried too, until SIMPLE replaced
that reconstructor). They are
**worked reference implementations in the test tree, not library API**: they compile only into the test executable
and use the public module as any program does. Each mirrors SIMPLE's classes, method names and call order, with the
file layout SIMPLE's class would have on MLX (host files that compile without the library, a glue layer, device
modules behind one opaque component), so that integration is a transcription.

Each is judged against an **oracle**: plain Fortran in double precision, written from the mathematics, sharing no
code with what it judges, its own self-checks asserted (identities to about 1e-15). Each computation exists first as
a graph of library operations, the reference and the CPU path; a fused kernel is written only if a free version of
the stage it replaces could make the workload 1.30 times faster, and kept only if it then does. All timings are on
one Apple M5 Ultra (30 CPU cores, 96 GiB unified memory) with MLX 0.32.4, mlx-c 0.8.0 and GNU Fortran 16.2.

In full: [the reference implementations and how they are judged](05_reference_implementations.md).

## Polar matching

SIMPLE's orientation search scores every particle against every reference projection over all in-plane rotations,
in polar Fourier coordinates where a rotation is a cyclic shift, and draws each pair's rotation from its posterior.
On the GPU the references stay resident as tiles; per tile of 64 particles against 250 references, each angular
bin's sums over the shells are one real matrix product, batched over the bins; an inverse FFT gives each pair's row
over the rotations; and a tail turns the row into the pair's entry. Only 8 bytes a pair come back.

The dense score runs at 1.76e7 pairs per second on the GPU against 3.75e6 for SIMPLE's block scorer on all 30 cores:
4.69 times, standalone rates. A fused tail with one thread per pair makes the whole driver 1.65 to 1.80 times faster
at one process. For neighbourhood searches, the listed references are gathered from the resident tiles into tiles of
the same layout (2.49 times the dense fill at a 10-degree cone), and a kernel with a SIMD group per (pair, angular
bin) scores sparse lists 3.65 times faster again. Shift lattices and fused map reductions were built, measured and
removed: the fastest gained 1.23 or failed a test of agreement with SIMPLE frozen before timing. SIMPLE's shift
maps themselves were built as a graph on the device, measured at about half the rate of the 30 cores, and removed
too: the host makes SIMPLE's maps, and the device screens a particle's references by rows of shifted particles
([page 6](06_polar_matching.md)).

SIMPLE's classic strategies (the best pair, the best k, the stochastic hill climb) and its correlation objective run
on the device as MLX operations only: two products and two inverse FFTs for the correlation, a compiled stage that
gives each pair's in-plane best, and the reductions across references as `maxloc`, rounds of it masked by position
and `minloc`. Both objectives are within 4.2e-7 of the double oracle and every reduction is the oracle's exactly, at
1.3e7 to 1.8e7 pairs per second under the correlation and 1.9e7 to 3.0e7 under the Euclidean objective. The products
and transforms are the pass and the reductions under 1 % of it, so no fused kernel could gain 30 % (ceilings 1.28,
1.01 and 1.27), nor could a SIMD-group form of the draw's tail (1.27 at three processes).

In full: [polar matching](06_polar_matching.md).

## Projection and insertion

A reference projection samples a central plane of the map's padded 3D Fourier transform: each sample reads 27 voxels
through a separable Kaiser-Bessel window, and no two samples share a destination. One thread per sample makes the
reprojection of a state's 2,500 directions at box 160 24 times faster than the graph form (0.040 s against 0.97 s at
one process), and a device route takes the projections to the polar matching's resident tiles without leaving the GPU
(0.03 s against 1.05 s).

Insertion, the adjoint, adds each particle plane's values and weights into the 27 voxels around each sample, and
planes overlap everywhere. A probe with atomic float32 additions was fast (0.037 s per 500 planes at n = 160) and
accurate to 1.07e-4 of a voxel's terms, but the same deposits computed in double from the same float32 coordinates
were 1.09e-4 off: the coordinates' rounding sets that floor, not the additions. Atomics are not bit-repeatable, so
the repeatable GPU form of SIMPLE's gridding insertion was a pull: a pre-pass computed each pixel's window once per
plane copy, then one thread per voxel added the terms that reach it in SIMPLE's order and wrote the voxel once. It
inserted a batch of 500 planes at n = 160 in 0.026 s, 0.69 to 0.70 times the atomic kernel's time, and reproduced
SIMPLE's CPU sum bit for bit, because every a·b + c was pinned to one rounding on both sides and the terms were
added in the same order. Yet the whole workflow was no faster than the CPU route (0.83), and the miniature left
with SIMPLE's gridding reconstructor. The PCG reconstruction accumulates its planes on the host, in SIMPLE's order,
to a serial reference's bits at every team ([page 9](09_pcg_reconstruction.md)).

In full: [projection and insertion in 3D Fourier space](07_projection_and_insertion.md).

## Continuous pose refinement

SIMPLE polishes each particle's pose by a damped Gauss-Newton (Levenberg-Marquardt) solve on five parameters, one
thread carrying one particle through its whole solve. On the GPU the loop is turned inside out: a resumable solver
stops at each request for an evaluation, the batch advances in lockstep rounds (every particle's solver advanced on
the host's threads, all trial poses evaluated in one device call with one wait), and converged particles leave the
launch. One evaluation is a 27-voxel B-spline gather with its derivatives at every pixel of the particle's band,
reduced to 23 sums (the correlation, in SIMPLE's residual form, to 27 and the model's norm); the 5 × 5 solve, the
poses and every accept or reject decision stay in double on the host, and the solve stops, as SIMPLE's, at a
relative reduction of 3e-5.

A fused kernel with one threadgroup per (particle, pose) and a fixed reduction tree refines one part's share of a pass
(30,000 particles at box 160) 5.4 times faster than the graph form at one process of ten threads and 7.5 times at
three (the correlation 8.3 and 16.5 times). The terms
agree with the double oracle to about 1e-6, planted poses are recovered to float32's floor, and a particle's result is
independent of its batch and of the thread team, bit for bit.

In full: [continuous pose refinement](08_pose_refinement.md).

## The PCG reconstruction

The regularised reconstruction of the 3D map solves its normal equations by preconditioned conjugate gradients: the
operator and the preconditioner are 3D FFTs at twice the box, spectral products and element-wise work on volumes that
stay on the GPU. Every inner product comes back as N² float32 line sums, which the host adds in double; the step sizes
and stopping tests are host doubles, rounded once on the way back. One half's assembly and solve, from the raw
accumulators to the map, takes 0.084 and 0.105 s at a padded 320³ grid and 0.33 and 0.41 s at 512³, at SIMPLE's 2 and 5
iterations, 24 to 36 times MLX's own CPU device on one core; the iterates agree with the double oracle within 6e-6, and
the maps repeat bit for bit. The transforms and the host's assembly leave no fused or wait-free form a 30 % gain, so
none was written. SIMPLE's own solve at these boxes has not been timed.

In full: [the PCG reconstruction](09_pcg_reconstruction.md).

## Ways of writing a kernel

A benchmark set alternative shapes beside the kernels as they were, on the same data. An item that reduces to one
result was faster with a SIMD group or a threadgroup than with one thread, in three independent shapes (3.3, 8.1 and 2
to 4 times); sizes that change per call are equal in an input and far cheaper to change; one host wait per pass beat one
per tile 2.4 times; compensated sums were free where other work bounds the kernel and cost 14 % where the sums are the
kernel; the pull form of insertion was 14.5 times slower than the atomic push at n = 64, but at SIMPLE's n = 160,
with its stencil computed once in a pre-pass, it was the faster one.

In full: [ways of writing a kernel, measured](10_kernel_forms.md).

## Precision

Apple GPUs have no float64, and the codes this library serves form some quantities in double on purpose. Five recipes
answer it, each measured:

- **Float32 partial sums on the device, added in double on the host.** In the PCG solve, inner products formed so land
  within 6.4e-9 of a full double sum at N = 160 and 256, against 1.20e-7 and 1.34e-7 for one float32 sum on the device,
  for a wait of 0.17 ms. In pose refinement the number of partials per sum was frozen from a measured table: 32 for the
  graph form, because MLX's CPU sum is serial, one for the fused kernel's tree.
- **Constants computed in double on the host and rounded once.**
- **A reduction order chosen for accuracy.** On one shape a serial float32 loop erred by 2.4e-7 of the sum of the terms'
  magnitudes, MLX's `sum` by 8.5e-9, a `simd_sum` tree by 8.6e-9 and a compensated loop by 3.2e-9.
- **Full float32 matrix products** (`MLX_ENABLE_TF32=0`): the reduced mode gained 1 % and broke the frozen bounds.
- **One scale for the rows of a batched GPU transform.** MLX's GPU inverse real FFT errs relative to the largest rows
  of its batch (2.1e-4 for a row a thousandth of its neighbours, 7.5e-8 on the CPU); staging the correlation's cross
  terms divided by the root of the particle's power, a scale-free quantity, took a weak particle's error from 3.7e-5
  to within 2.27e-7.

Two floors remain that no recipe removes: float32 coordinates move a window's edge weights (1.07e-4 against the double
oracle in the insertion at n = 160, the same with deposits computed in double), and 1 minus a correlation cancels near
the optimum, so a pose stops resolving at about 1e-4 rad in that objective while the Euclidean one reaches 1e-7.
Float32 work is judged against double oracles fed the device's own inputs, by measures at each quantity's scale, with
tolerances measured on a calibration seed, frozen, and applied to later seeds with a named factor under a ceiling fixed
in advance.

In full: [precision](11_precision.md).

## Determinism

Repeatability is judged apart from accuracy: a form that is accurate but not repeatable is not kept. Kernels write
each output from one thread, reduce in fixed orders, and take random variates from keys; the tiles are always full,
so results do not depend on batching. The polar score and its classic reductions, the projection, the pose
refinement and the PCG reconstruction are bit for bit repeatable across evaluations and invocations; the pose
refinement across batch sizes and thread teams; the PCG reconstruction's host accumulation across teams and range
layouts, equal to a serial reference written after SIMPLE's. Bits do move where products block by shape: with the
GPU's tile shape, and with OpenBLAS on a Linux CPU, where tolerances replace bit identity. Atomic additions are
accurate but not repeatable (49 % of the voxels differed between two runs of the insertion probe), and so is MLX's
`scatter_add` on the GPU (1.16e6 to 1.17e6 of 2.34e6 voxels), though not on the CPU: which is why the repeatable
GPU form of the gridding insertion was a pull.

In full: [determinism and repeatability](12_determinism.md).

## The CPU and the GPU, side by side

The toys' workflows run as SIMPLE runs them, with the same processes and threads, once on the toy's own CPU route
(plain Fortran under OpenMP, FFTW where it transforms) and once with the GPU shared by those processes. On an M5
Ultra with three processes of ten threads, at box 160, the GPU makes the dense table of particles against
references 15 times faster (its fill 17 times), the preparation of a state's references 5.8 times (the gather of
the sections alone 70 times), the continuous pose refinement 4.5 times and the assembly and solve of a
reconstruction 2.4 times (the solve 3 to 4 times). The insertion of particle planes for the gridding reconstructor,
while its miniature was here, was 1.3 times faster on the CPU route, both when three processes shared the one GPU
and when one process of 30 threads had it to itself. Flags mark the stages whose CPU baseline is weak. The numbers
are capacity added to that CPU allocation, not a comparison with SIMPLE; one command reproduces them on another
machine.

In full: [the CPU and the GPU, side by side](13_cpu_and_gpu.md).

## The polar continuous solve

SIMPLE's shift, joint and view solves cut a section from the Cartesian reference, resample it on the particle's polar
grid and solve for two, three or five unknowns with a damped Gauss-Newton step. The toys run them on the host, one
solve a thread, and on the GPU in lockstep rounds: the evaluations of every active solve of a batch go to the device
together, in tiles, and the host finishes each objective, gradient and matrix in double and answers every solve.
A tile is one launch, and each solve and form has its own (16 to 256 entries), found by running the workflow at each:
the bits are the same at every tile, and the time differs by a factor of 2 to 6. The rounds are bound by launches, and
for the view solve by the cut (86 % of a round of the graph form). At three processes of ten threads the host route is
faster than the shared GPU's graph form at every size measured, by 1.1 to 14 times. Both hand-written kernels are kept,
each at its own tile: the shift evaluation makes its pass 4.2 times (3.0 at one process) faster than the graph form's,
the cut 3.3 times (2.7), and with them the view solve at box 160 runs 2.0 times faster than the host's.

In full: [the polar continuous solve](14_polar_continuous_solve.md).

## The rules behind these pages

The binding contract, [doc/policies/binding_contract_policy.md](../policies/binding_contract_policy.md), is the complete
statement of what the library promises. The [quickstart](../quickstart.md) lists where Fortran and the library differ,
the [API reference](../api_reference.md) has every name, and the test rules are in
[doc/policies/test_environment_policy.md](../policies/test_environment_policy.md).
