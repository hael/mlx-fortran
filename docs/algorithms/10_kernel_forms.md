# 10. Ways of writing a kernel, measured

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

A custom kernel can be written in several shapes: one thread per output item or a SIMD group or threadgroup
per item, with sizes as template constants or as inputs, with a host wait per tile or per pass, with
compensated or plain sums, pushing results with atomics or pulling them in a fixed order. Each choice was
first made by judgement in the families of pages 6 to 9. A dedicated benchmark then took the kernels as they
were and set the alternatives beside them on the GPU, on the same data and shapes, so that later kernels are
written from measurements. This page gives the rule, the results and what they decide. The benchmark is
[`src/test/bench/mlxf_bench_kernel_forms.f90`](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/bench/mlxf_bench_kernel_forms.f90) with its
sources in [`mlxf_bench_kernel_forms_src.f90`](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/bench/mlxf_bench_kernel_forms_src.f90).

## The rule

Each alternative is first checked against the current form on the same data (bit for bit where the arithmetic
is the same, else within a tolerance frozen on the calibration seed), and only then timed. A ratio is the
current form's time over the alternative's: the median of five interleaved pairs, each pair the medians of five
runs. An A-A control (a form against itself) measures the noise floor first.

- **Preferred** at 1.30 or above, with four of five pairs at or above it.
- **Equivalent** between 0.95 and 1.05.
- **Inconclusive** inside twice the A-A floor, or when the floor itself exceeds 10 %.

Every check was shown to fail on a planted defect, except one that could not fail, reported below.

## Results

Measured on the M5 Ultra with MLX 0.32.4, two invocations each.

| Question | The shapes compared | Result | Verdict |
| --- | --- | --- | --- |
| The polar tail: a row of a few hundred rotations per pair | one thread per pair (the kept kernel) against a SIMD group per pair, and against plain sums | a SIMD group per pair 3.28 times faster (both invocations, 5 of 5 pairs); at 6 processes 1.84 and 1.80 on the time to the last exit; first minima exact, draws within the tail's tolerance; plain sums 1.028 | **SIMD group per pair preferred**; compensation free |
| A reduction of 23 sums over 6,144 terms, 500 times (the pose kernel's shape) | one thread per evaluation (serial); the same compensated; a threadgroup tree with `simd_sum`; MLX's graph `sum` | the tree 8.13 and 8.08 times the serial form; MLX's `sum` 2.95 and 2.87 times it; compensated serial 0.86 (14 % slower) but 50 to 90 times more accurate | **the tree preferred**; MLX's `sum` against the tree inconclusive by its own noise floor (10 to 19 %), about 2.8 through the serial form |
| Sizes in the source | template integers against an int32 input, on the projection's gather and an insertion kernel | bit for bit equal; per launch 1.009 and 0.994 (gather), 1.000 and 1.003 (insertion); a new value 42.7 and 42.0 ms as a template, 3.05 and 2.62 ms as an input | **equivalent per launch**; an input 14 to 16 times cheaper per new value |
| The K best of 10,000 candidates for each of 1,024 particles, K = 3 and 10 | K rounds of `maxloc`; `argpartition` with a repair of ties; a thread per particle; a SIMD group per particle | all exact; the SIMD group 2.10 and 2.02 times the rounds of `maxloc` at K = 3, 4.06 and 4.12 at K = 10; 3.5 to 4.0 times the thread per particle; `argpartition` 0.16 and 0.39 | **SIMD group per particle preferred** |
| Insertion at small n | the atomic push; a pull with one thread per voxel; the pull with each plane's patch staged in threadgroup memory | the pull within the push's own noise (1.3 to 2.0e-6 against a tolerance of 3.6e-6), staging equal to it bit for bit, both repeatable; push over pull 0.068 at n = 64 and 0.18 at n = 96; staging 9 to 47 % slower than the plain pull | **the pull slower at small n**; staging dropped |
| A two-stage pass over list tiles | a host wait per tile against a persistent buffer with a sentinel and one wait per pass | bit for bit equal; one wait per pass 2.42 and 2.38 times faster; a wait inside the busy queue about 0.34 ms | **one wait per pass preferred** |

## What the results mean

**An item that reduces to one result gets a SIMD group or a threadgroup, not a thread.** Three independent
shapes agree: the polar tail (3.3 times), the pose reduction (8.1 times) and the selection of the K best (2 to 4
times). The thread-per-item form stays only where the items are many and each reduction short. The pair-list
kernel of [page 6](06_polar_matching.md) and the pose kernel of [page 8](08_pose_refinement.md) are written so;
the polar tail kept its earlier one-thread form. Its driver with that kernel was estimated two ways to be 1.32 to
1.45 times faster if the tail cost nothing; measured, with the tail replaced by a stage that costs nothing, it was at
most 1.31 at one process and 1.27 at three, so no form of the tail, the SIMD group included, can pass the 30 % rule
there, and none was built.

**A preferred shape is not a kept kernel.** The shape decides how a kernel is written, if one is written; the
driver decides whether one is. In the polar classic strategies the per-particle reduction would be the SIMD group
per particle that the selection of the K best preferred, 2 to 4 times faster in isolation, but the reduction it
would replace is under 1 % of the pass, and a free one made the driver 1.01 times faster. The pair stage, a SIMD
group per pair, could gain at most 1.28: the matrix products and inverse transforms are the pass
([page 6](06_polar_matching.md)).

**Sizes that change per call go in an input; templates are for constants of a run.** Per launch the two are equal.
A new template value is a new source, which MLX compiles (about 42 ms); a new value in an input is a new object of
the same source (about 3 ms). The pose kernel therefore reads the count of active particles from an input, and
needs at most 16 kernel objects for a batch of 500.

**Compensation is a choice for each tolerance.** In a kernel bound by other work it costs nothing measurable
(2.8 % in the tail, inside the equivalence band). Where the sums are the kernel it costs 14 % and buys 50 to 90 times
the accuracy. In the polar shift maps' graph on the device (since removed) it bought nothing measurable: plain and compensated sums gave the same
results to every check's resolution, so a planted removal of the compensation could not fail. [Page 11](11_precision.md)
sets these numbers beside the other ways of summing.

**Waits belong at pass boundaries.** A buffer sized once by a persistent capacity, with a sentinel marking the
unused tail, lets a two-stage pass run with one host wait instead of one per tile.

**Atomics are fast and not repeatable; the pull is repeatable, and at SIMPLE's size not slower.** At small sizes
the pull lost (14.5 times slower at n = 64, 5.6 at n = 96); the push grows as n³ with the deposits and the pull more
slowly, so the gap narrowed with size. At n = 160 the plain pull measured 1.04 to 1.09 times the atomic kernel, and
with a stencil pre-pass (one thread per pixel and plane copy, computing each pixel's bases and weights once instead of
once per voxel that reads them) 0.69 to 0.70: the deterministic form is the faster one
([page 7](07_projection_and_insertion.md)). Measurements at small sizes predicted neither number; the extrapolation
from n = 64 and 96 gave 1.66.

**A stable sort is not documented.** `argpartition` without the repair of ties passed the exact check, because MLX
0.32.4 resolved every planted tie to the lower index. That is the one check that could not be made to fail. The
repair stays, since MLX does not document the stability; the question is recorded for the MLX team.

## What the probe of the wrapper found

Before any of this, a probe established what the custom-kernel wrapper allows ([page 4](04_compilation_and_kernels.md)):
threadgroup arrays with barriers, the SIMD-group functions and their attributes all exact; a fixed tree
bit-repeatable over runs and processes; threadgroup memory up to 32,768 bytes, and 65,536 bytes refused with a
status. No form had to fall back for lack of a feature.

## Earlier verdicts on the families' own forms

The same 30 % rule decided the families' fused forms on their whole drivers:

| Form | Verdict | Why |
| --- | --- | --- |
| Polar tail, one thread per pair | kept | 1.65 to 1.80 at one process on the driver |
| Polar pair-list kernel, a SIMD group per (pair, bin) | kept | 3.65 over the list route at a 10-degree cone |
| Polar masked tail | not built | a free one could gain at most 1.15 and 1.21 |
| Polar tail, a SIMD group per pair | not built | a free tail could gain at most 1.31 at one process, 1.27 at three |
| Polar classic strategies, the correlation's pair stage a SIMD group per pair | not built | a free stage could gain at most 1.28 at one process, 1.22 at three |
| Polar classic strategies, the reduction a SIMD group per particle | not built | a free reduction could gain at most 1.01 to 1.02 |
| Polar classic strategies, the pair stage and the reduction fused in one launch | not built | both stages made free gain at most 1.27 |
| Polar fused map reductions, four kernels | removed | 1.23, below 1.30 |
| Projection, one thread per sample | kept | 24 times the graph form |
| Pose evaluation, a threadgroup per entry | kept | 6.5 at one process, about 9 at three |
| Insertion, a pull with a stencil pre-pass, one thread per voxel in 8 × 8 × 8 tiles | kept, then removed with the gridding reconstructor's miniature when SIMPLE dropped that reconstructor | kept on its accuracy and repeatability checks as the GPU's one repeatable form, not by a speed rule; the pre-pass by the 30 % rule, 1.34 over the plain pull at one process and 1.48 to 1.52 at three; 0.69 to 0.70 times the atomic kernel's seconds |
| Insertion, tile lists made on the host | removed | 0.92 to 0.93 against the pre-pass |
| Insertion, tiles of 4 × 8 × 8 and 4 × 4 × 4 | removed | 1.09 to 1.21 against the pre-pass |
| Insertion, a plain wait instead of an asynchronous submission | not kept | 0.0418 against 0.0367 s a batch |
| PCG pointwise kernels, wait-free or compiled iterations | not built | ceilings 1.13 to 1.19 on the driver |
| The accelerated float32 mode for matrix products | not used | 1 % faster, breaks the frozen bounds |
