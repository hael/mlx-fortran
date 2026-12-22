# 11. Precision: float32 work on the GPU against double-precision references

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

MLX refuses float64 operations on the GPU. On the CPU, [precision depends on the operation](../reference/binding_contract.md#storage-dtype-and-calculation-precision).
For example, MLX 0.32.5 computes float64 `exp`, `sin` and `cos` to double precision, while FFTs still
use float32 and complex64. Scientific codes such as SIMPLE need double precision for particular
quantities, including inner products, step sizes and optimizer decisions.

The approach of this repository rests on one observation. On unified memory the host's double precision is
always at hand and costs only a copy of what it needs. So the work is split by what each quantity needs:

- the bulk work (transforms, gathers, products, the terms of every sum) runs in float32 on the GPU, where its
  error is at or below a floor the problem sets anyway;
- the few quantities whose accuracy decides the result are finished in double on the host, from float32 partial
  results small enough to copy cheaply.

This page gives the recipes that do it, with what each was measured to buy and cost; then the floors that no
recipe removes; then how float32 results are judged against double-precision references.

## Recipe 1: float32 partial sums on the device, added in double on the host

A long float32 sum loses accuracy as it grows, because each addition rounds to the precision of the running
total. Splitting the sum into P partial sums, each over a fraction of the terms in float32, and adding the P
partials in double on the host, leaves only the rounding inside each partial. The products themselves are still
rounded once to float32, so the recipe cannot beat the products' own rounding; it removes the accumulation's.

**In the PCG solve** ([page 9](09_pcg_reconstruction.md)) every inner product a·b of two N³ volumes comes back
as N² float32 line sums, each over the N products along one line (`sum(a * b, dim=1)`). The host adds the N²
line sums in double. The step sizes α and β and the stopping tests are host doubles; α and β return to the
device rounded once to float32, as SIMPLE applies its double scalars to its single-precision vectors. SIMPLE's own
host inner product has since taken the same shape, float32 products summed along each line and the line sums added
in double, and the toy's host route has it (within 1.4e-8 of the double sum on the small fixture).

Measured over 250 inner products of 50 iterations on the GPU, as the largest relative error against the double sum
of double products (read through views of the device's vectors):

| Form | N = 160 | N = 256 |
| --- | --- | --- |
| line sums on the device, added in double on the host | 5.9e-9 | 6.4e-9 |
| one float32 sum on the device | 1.20e-7 | 1.34e-7 |

The rule fixed before the measurement accepted a form at 1e-6 or better (16 float32 epsilons), so the line sums
stay, and a compensated sum on the device, the next rung, was not needed. On the small fixture (N = 8) the
same forms give 3.8e-8 and 1.44e-7 on the GPU, 4.3e-8 and 1.56e-7 on the CPU device.

What it costs: the copy of the partial sums is a host wait, 0.163 ms at N = 160 and 0.168 ms at N = 256; two
waits are 0.9 % of an iteration at N = 256. What the float32 vector updates still cost in accuracy: the drift of
the recursive residual from the true one, |‖r_k‖ − ‖b − H x_k‖| / ‖b‖, is at most 7.0e-9 (N = 160), 6.9e-9
(N = 256) and 2.3e-8 (N = 8) over 50 iterations, so the periodic recomputation of the residual has nothing to
repair, and SIMPLE's 2 to 5 iterations never reach it.

**In pose refinement** ([page 8](08_pose_refinement.md)) each of the 23 (or 27) sums of an evaluation comes back
as P float32 partials, and the host adds them in double and runs SIMPLE's finalisers, the clamp, the 5 × 5 damped
solve, the poses and every accept or reject decision in double. P was not guessed: it was chosen per form from a
measured table, the smallest P whose errors are within 1.5 times the best. On the middle fixture (box 64), errors
of objective / gradient / matrix against the double oracle:

| P | CPU device, Euclidean | GPU, Euclidean |
| --- | --- | --- |
| 1 | 3.70e-7 / 4.06e-7 / 1.92e-6 | 1.49e-7 / 3.63e-7 / 5.88e-7 |
| 8 | 1.78e-7 / 2.51e-7 / 4.90e-7 | 1.32e-7 / 3.64e-7 / 5.82e-7 |
| 32 | 7.67e-8 / 2.50e-7 / 3.66e-7 | 1.17e-7 / 3.65e-7 / 5.87e-7 |
| 128 | 7.98e-8 / 2.51e-7 / 3.67e-7 | 1.24e-7 / 3.63e-7 / 5.76e-7 |

On the GPU one partial is already within 1.5 times the best, because MLX's GPU `sum` is a tree; on the CPU device
it is not (the matrix 5.2 times the best), because MLX's CPU `sum` is serial. The graph form, which is also the CPU
path, therefore uses 32 partials, at no measurable cost (a batch of 1,500 took 0.553 s at P = 1 and at P = 32,
0.563 s at 128). The fused kernel's tree gives one float32 total per sum within 1.5 times the best (for example
1.234e-7 / 3.509e-7 / 5.244e-7 at P = 1 against 1.317e-7 / 3.510e-7 / 4.565e-7 at P = 8, Euclidean), so it sends
one partial. The two pose solves stop on relative reductions of 3e-5, SIMPLE's choice for them: near its engine's
default of 1e-6 the float32 objectives moved the acceptance ratio by up to 0.42 against a double reference, and at
3e-5 by a few hundredths. The host route keeps SIMPLE's precision and block size: float32 partials over blocks of
64 pixels, each block added in double, the centre pixel in double. Its Euclidean partials retain a float32
rounding correction, whereas SIMPLE uses an OpenMP SIMD reduction. On the M2 the toy's uncompensated serial
blocks put the calibration objective just above its frozen bound; compensation brings it from 2.737e-7 to
2.121e-7 in Debug and 1.504e-7 in Release against the unchanged 2.718e-7 bound. The per-pixel products and final
double accumulation are unchanged.

## Recipe 2: constants in double on the host, rounded once

A constant derived through a chain of float32 operations carries the chain's rounding; computed in double and
rounded once, it carries half a unit in the last place. The reference implementations compute in double and
round once:

- the projection window's 15 polynomial coefficients ([page 7](07_projection_and_insertion.md));
- the pose refinement's prepared reference (its embedding and the window's envelope ratio) and, per trial pose,
  the two rotation rows times the padding factor and the shift ([page 8](08_pose_refinement.md));
- the PCG solve's α and β ([page 9](09_pcg_reconstruction.md)).

Two pieces of the pose kernel are float32 where SIMPLE's are double, and both stay below the floor that SIMPLE's
own single-precision coordinates set: the coordinate is a float32 product of float32 rows (SIMPLE rounds a
double product once), and the shift's phase is float32 (about 1.0e-6 rad at shell 62 and a shift of 5 pixels,
from the float32 epsilon). SIMPLE itself gathers in single precision at single-precision coordinates and forms
its phases, products and sums in double.

## Recipe 3: the order of a reduction

How a float32 sum is ordered matters as much as its length. Measured on the pose kernel's shape (500 evaluations
of 23 sums over 6,144 terms), as the error relative to the sum of the terms' magnitudes:

| Order | Error | Time |
| --- | --- | --- |
| serial float32, one thread per evaluation | 2.4e-7 | the reference |
| MLX's graph `sum` | 8.5e-9 | 2.95 and 2.87 times faster |
| a threadgroup tree with `simd_sum` | 8.6e-9 | 8.13 and 8.08 times faster |
| compensated serial | 3.2e-9 | 0.86 (14 % slower) |

A tree adds partial sums of similar size, so its rounding grows with the logarithm of the length rather than with
the length; that is why the tree and MLX's `sum` land near 8.5e-9 where the serial loop lands at 2.4e-7, and why
the fused kernels of pages 6 and 8 reduce by trees.

MLX's CPU `sum` also depends on the processor: on Apple silicon it adds a float32 sum in eight lanes, on x86-64 one
element at a time. The shift objective of the polar continuous solve ([page 14](14_polar_continuous_solve.md)), a sum
of 80 terms on the small fixture, is within 7.8e-8 of the oracle on a Mac's two devices and within 3.8e-7 on the CPU
device of an x86-64 Linux build; on the middle fixture, 1,728 terms, within 2.3e-7 and 9.6e-7. A tolerance frozen
on a Mac alone therefore does not hold on Linux: the device route's frozen values are the largest over the GPU and
both CPU devices.

**Compensation** carries each addition's rounding error into the next. Its cost depends on what bounds the kernel:

- free where the kernel is bound by other work: 2.8 % in the polar tail, inside the equivalence band, so the
  tail's sum of weights and the pose kernel's per-thread partials are compensated;
- 14 % where the sums are the kernel, for 50 to 90 times the accuracy: a choice for each tolerance;
- in the reductions of the polar shift maps' graph on the device, which were graphs rather than kernels, a
  pairwise tree of error-free sums (each addition's error kept beside it and added once at the end) carried
  SIMPLE's compensated sums: on data whose plain float32 sum loses its small terms it gave the exact sum inside a
  compiled graph on both devices. With the shared energy removed before rounding and the width's moments taken
  about the mode, the maps' variance error fell two to three times, to at most 2.4e-7. That graph has been removed
  ([page 6](06_polar_matching.md)); the host route's maps keep SIMPLE's sums in SIMPLE's precisions, and the
  pairwise tree remains a recipe for a sum inside a graph.

Kernels built through mlx-c run in MLX's safe math mode, which honours compensated sums instead of optimising them
away, and where `metal::precise::exp`, `cos` and `sin` are within one unit of the correctly rounded value; plain
`exp` is 62 units off. The kernels call the precise functions, and use a true `fma` where the source writes one.

## Recipe 4: full float32 matrix products

MLX's default lets a GPU with matrix units multiply float32 at reduced precision (TF32). Full precision is
`MLX_ENABLE_TF32=0` in the environment. The library never changes it (mlx-c has no setter) and reports it in its
runtime description; the test suite sets it. On the dense polar score the reduced mode gained 1 % and broke the
frozen bounds: a block's row error of 4.2e-4 against a bound of 1.45e-6, and the shift-map suites failing.

## Recipe 5: one scale for the rows of a batched GPU transform

MLX's inverse real FFT on the GPU errs relative to the largest rows of its batch, not relative to each row. A probe
transformed a batch of eight half spectra (n = 32), one of them a thousandth of the others: that one came back with a
relative error of 2.1e-4 on the GPU against a sum in double, and 7.5e-8 on the CPU device; the other seven were within
1.6e-7 on the GPU, and `matmul` of the same shapes within 1.5e-7 on both devices. The small row's error is about
float32's rounding of the batch's largest values.

The polar correlation met it. The test fixture's weak particle, a thousandth of the others' power, shares its
transforms with its neighbours, and its correlation was 3.7e-5 off on the GPU, above the ceiling fixed for the scores;
scaled by 1,000 the same particle was 1.4e-7 off, which locates the cause. The correlation does not depend on the
particle's scale, so the recipe is to stage a scale-free quantity: the host divides each particle's cross terms by the
root of twice its power, in double and rounded once, before the upload, and every row of the batch then has one
scale. The largest error over the calibration seed, the weak particle included, fell to 2.27e-7 on the GPU, the same
order as the CPU device's 1.87e-7.

**The recipe is for scale-free quantities only.** It moves a division that the correlation's own definition contains
(by the root of the particle's power) from after the transform to before it. No particle, weight or noise estimate is
changed, the memoised terms stay as they were, and the result is the same correlation to rounding.

A score that depends on the particle's scale must never be treated this way. The Euclidean score, and the posterior
built on it, weigh a particle's distance against its noise: rescaling a particle there changes the probabilities, not
the rounding. The Euclidean rows are therefore not rescaled, and the posterior's route refuses the correlation
objective.

The transform's error is still there for the Euclidean rows, and a probe measured it on the distances themselves
(the fixture's scores cannot show it: its weak particle's distances are so large that its scores are 0). One block of
16 particles was scored against 40 references with one particle's amplitude scaled down, every distance compared
with the oracle's in double, on the host route, MLX's CPU device and the GPU. The largest error of the scaled
particle's distances, with the particles 10 to 1,000 times the references' amplitude (the regime where distances
sit near 1):

| The particle's power, of its neighbours' | Host route | CPU device | GPU | GPU over CPU |
| --- | --- | --- | --- | --- |
| 1 | 6.0e-8 to 8.1e-8 | 6.0e-8 to 6.9e-8 | 6.0e-8 to 7.8e-8 | 1.0 to 1.1 |
| 1/2 to 1/10 | 6.0e-8 to 1.5e-7 | 6.0e-8 to 1.2e-7 | 6.0e-8 to 2.7e-7 | 1.0 to 2.2 |
| 1/100 | 6.1e-8 to 7.4e-7 | 6.0e-8 to 4.6e-7 | 6.6e-8 to 2.1e-6 | 1.1 to 4.9 |
| 1/1,000 | 6.1e-8 to 5.3e-6 | 6.1e-8 to 3.8e-6 | 2.4e-7 to 1.9e-5 | 3.9 to 17.8 |
| 1/10,000 | 8.1e-8 to 6.7e-6 | 6.9e-8 to 5.4e-6 | 1.9e-6 to 6.1e-5 | 11 to 44 |

The other 15 particles of the block keep the CPU device's error (6.0e-8 to 8.0e-8) in every case, and two runs
print the same digits. The host route and the CPU device stay at the float32 floor of the particle's own distances;
only the GPU's error grows with the gap to its neighbours. A posterior weight is the exponential of minus the
temperature factor times a distance difference, so its relative error is that factor times the distance error.
Within a factor of 10 in power the GPU is at most 2.2 times the CPU device and below 3e-7. The probe is small (32
rotations, 6 shells, one seed, one particle scaled with its transfer function and noise weights unchanged), so it
shows the size of the effect, not a bound at production sizes. The transform's behaviour is recorded for the MLX
team.

## What the device's own operations give

- MLX's float32 FFTs on the GPU are less exact than on the CPU: a forward and inverse round trip at 320³ comes back
  within 21 float32 epsilons of the largest value on the GPU and 4 on the CPU. Judged against direct double DFTs,
  every transform stays within 4 float32 epsilons of the largest magnitude ([page 0](00_fortran_view.md)).
- MLX 0.32.4's float32 `expm1` on Metal loses accuracy as its argument grows: about 20 float32 epsilons at 0.5 and
  168 at 10, against below 1 on the CPU. MLX 0.32.5 fixes this error.
- MLX 0.32.4's inverse real FFT on the GPU errs relative to the largest rows of its batch: a row a thousandth of its
  neighbours gets 2.1e-4 relative error, against 7.5e-8 on the CPU (recipe 5).

## The floors no recipe removes

**Float32 coordinates.** A position in a padded Fourier cube near 124 has a unit in the last place of 7.6e-6
(9.5e-7 near 14). Where a window's weights depend on that position, its rounding moves them. The insertion probe of
[page 7](07_projection_and_insertion.md) was the clean measurement: at n = 160 the atomic float32 kernel was
1.07e-4 of a voxel's terms from the double gridding oracle, and **the same deposits computed in double from the
same float32 coordinates were 1.09e-4 off**: the rounding of h R(1, a) + k R(2, a) near 80 set the error, not the
arithmetic that follows. The same floor appears as 1.45e-5 in the projection at SIMPLE's sizes and 2.38e-5 in the
pose refinement's prediction at the same coordinates. SIMPLE's own gathers are computed at single-precision
coordinates and carry it too. The remedy, where a computation must go below it, is coordinates kept in double on
the host. The gridding reconstructor's deterministic insertion, while its miniature was here, was therefore judged
twice: against the double oracle (8.8e-5 to 1.02e-4 at n = 160, the floor) and against a double-precision reference
that deposits from the kernel's own float32 coordinates, which isolates the arithmetic (1.93e-6 to 5.35e-6). Even
that second error peaked at the window's edge, where one unit of a coordinate moves a weight about 14 times as much
on each of three axes, so the ceilings of those checks were set at the float32 floor of the edge (2e-5 of a voxel's
terms for most), not at a rounding of the sum alone.

**Cancellation near an optimum.** Written as 1 minus a correlation, the correlation objective cancels: near the
optimum the correlation is close to 1, its float32 error, about 1e-7, is the objective a pose 1e-4 rad from the
minimum still has, and the solver stopped on its reduction tests there (3e-6 to 1.4e-4 rad short on the CPU device
and up to 8.6e-4 on the GPU). No partial-sum recipe helps, because the loss happens in the objective's definition,
not in the sums. SIMPLE's residual form changes the definition instead: with model and observation at unit norm,
one minus the correlation is half the power of their difference, a small sum of small terms at the optimum, with
the two norms rounded once and corrected for in double. In that form the correlation recovers planted poses to
2.7e-8 to 2.4e-7 on every route, as the Euclidean objective does (8.6e-8 to 4.5e-7 rad), which has no
cancellation at zero residual. The correlation's recovery is still judged at its fixed ceiling of 1e-3.

**A ridge below float32's resolution.** SIMPLE's PCG uses an absolute ridge of 1e-3, estimated (not measured) to lie
far below what float32 resolves of the operator on the benchmark's data, so a residual target means nothing there; the solve is judged
iterate by iterate against the oracle's iterates, at SIMPLE's 2 and 5 iterations ([page 9](09_pcg_reconstruction.md)).

## How float32 results are judged against double-precision references

**An independent reference fed the device's inputs.** Every expected value comes from a double-precision oracle
that shares no code with the implementation ([page 5](05_reference_implementations.md)). Where the device's input is
itself rounded, the oracle is given the same rounded input: the PCG oracle receives the accumulators rounded once to
float32, and the projection at SIMPLE's sizes is judged on the device's own transform. The comparison then measures
the arithmetic under test, not the rounding of its inputs.

**A measure at the quantity's own scale.** An error is measured against the scale its rounding works at:

- a gathered sample over the sum of the moduli of its 27 terms;
- a polar row relative to the row's largest distance;
- the classic strategies' correlation and Euclidean score as absolute errors, since both lie in [−1, 1];
- an inner product or a residual relative to ‖b‖;
- the pose objective relative to its value before cancellation, the gradient and the matrix relative to the
  matrix's diagonal.

Where one measure cannot be fair everywhere, two are frozen. The pose prediction is judged locally (pixels whose
gathered magnitude is at least 1 % of the largest) and globally (relative to the largest): at the band's rim, where
the reference is a thousandth of its peak, a per-pixel measure divides the transform's global rounding by a small
value and varied five times between seeds.

**Tolerances measured, frozen, then used.** Each inexact check runs first on a calibration seed, on both devices,
with its limit at a ceiling fixed in advance. Its tolerance is frozen from that measurement, before any other seed
runs, and not below a floor of a few float32 epsilons (4 epsilons, 4.77e-7, for a relative error in the PCG
suite; 2⁻²³ for the polar rows). The judged seeds must then pass within a named factor of the calibration error:
2 in general (folded into the frozen number in some suites, named at the call in others), 4 for quantities at a
float32 floor, whose spread over seeds was measured up to 2.95 times. A measured value above its ceiling stops the work for a
decision; a tolerance widened until a test passes is a finding, never a fix.

The polar classic strategies show the procedure at the float32 floor. The scores' tolerances are twice the largest
error on the calibration seed, frozen per route, with the devices' measured apart so that a frozen host tolerance is
never widened by a device:

| Score | Host route, calibration | Devices, calibration (CPU / GPU) | Frozen (host / devices) | Largest judged error (host / devices) |
| --- | --- | --- | --- | --- |
| correlation | 2.48906612e-7 | 1.87e-7 / 2.27274758e-7 | 2 × 2.49e-7 / 2 × 2.27e-7 | 3.11e-7 / 2.40e-7 |
| Euclidean score | 2.38418579e-7 | 2.98e-7 / 3.45393007e-7 | 2 × 2.38e-7 / 2 × 3.45e-7 | 3.68e-7 / 4.17e-7 |

The frozen values lie 14 to 22 times under the ceiling of 1e-5 fixed in advance, and every judged error is a few
units of float32's 2⁻²³ (1.19e-7). The device's correlation tolerance is the one measured after recipe 5; without
it the GPU's error was 3.7e-5, above the ceiling.

**A floor whose spread exceeds any factor is frozen over its spread.** The adjoint identity of the gridding
insertion, ⟨G z, y⟩ = ⟨z, Gᴴ y⟩, measured a float32 cancellation far under its ceiling of 1e-5. On the GPU the
graph form filled its grids with `mlx_scatter_add`, whose order of addition changes from run to run, so the
identity's error was not repeatable: the calibration seed's own value moved from 3.4e-10 to 1.4e-9 between two
runs, and a freeze at twice one run's value failed 4 of 360 values over 30 runs. The check was therefore frozen at
the largest value measured on the calibration seed over the forms, the devices and 30 GPU runs (4.74e-9 for the
numerator, 2.01e-8 for the density, about 2,000 and 500 times under the ceiling), and judged at twice that; every
one of the 360 values lay under it.

**A reference must keep the roundings it states.** A double-precision reference written to round once (each product
and a sum rounded through double to float32, as SIMPLE's CPU code forms a coordinate) was rewritten by GNU Fortran at
`-O3`: the round-once statements folded back to single precision and the sum of products contracted into a fused
multiply-add. The insertion's graph form, whose coordinates follow the stated roundings bit for bit, was then judged
against coordinates one unit off, which an edge voxel amplified to an apparent error of 6.70e-6; with the reference's
intermediates declared `volatile` it measured 1.21e-6 on the same fixture. A reference that pins roundings must pin them
against the optimiser too (`volatile` intermediates, or an explicit `ieee_fma` where a fused form is meant).

**Each float32 form against the reference, never against another float32 form.** Comparing two float32 forms of a
cancelling quantity (a width computed from moments) measures their own errors, not either's correctness: judged
against the oracle, the form that looked worse in the comparison was the closer one.

**Exact where the result is exact.** Lists, pools, covers, stop iterations and data movement are compared exactly;
GPU arithmetic is compared by bytes only to itself, for repeatability ([page 12](12_determinism.md)).

**Every check can fail.** Each has a planted violation, built apart, shown to fail and removed.
