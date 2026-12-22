# 8. Continuous pose refinement

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

After the discrete search of [page 6](06_polar_matching.md), SIMPLE polishes each particle's orientation and
shift continuously, by a damped Gauss-Newton solve on five parameters. Every trial pose costs one pass over
the particle's band of the Fourier plane: at each pixel a 27-voxel gather from the reference with its three
derivatives, and the products that sum to an objective, a gradient and a matrix. In SIMPLE one thread carries
one particle through its whole solve. On the GPU the natural unit is the opposite: many particles' trial poses
in one launch. This page explains how the solve was inverted to allow that, with every decision kept in
double precision on the host. The implementation is the calculator `cartft_calc`, the optimizer
`cartft_pose_opt` and the solver `mlxf_toy_lm_solver` under
[`src/test/toys/cartft/`](https://github.com/hael/mlx-fortran/tree/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/toys/cartft).

## What one evaluation computes

The five parameters are a rotation-vector increment applied on the right of the current rotation, and two
shifts. For one particle at one trial pose, every pixel (h, k) of the half plane on the particle's shells:

1. its position in the reference's padded Fourier cube, the padding factor times h R(1, :) + k R(2, :);
2. a quadratic B-spline window, three taps per axis around the nearest lattice point: 27 reads, giving the
   reference's value and its three derivatives there;
3. the phase of the shift, from cos and sin of 2π(h s₁ + k s₂)/box, and the model: the CTF times the phased
   value;
4. the three rotation Jacobians (the cross product of the derivative with the coordinate); the shifts'
   derivatives follow from the phase;
5. the products whose sums make the objective, the gradient and the matrix.

For the fused evaluator, subtract the middle Fourier coefficient from each tap before accumulating the value
and its three derivatives. Add that coefficient back to the value. The value weights sum to one and each
derivative's weights sum to zero, so a constant Fourier bank gives exactly zero rotational curvature.
In eight alternating timing pairs on an M2 Ultra (box 160 and 320 particles), centering increased median
paired solve time by 5.10% for correlation and 4.96% for Euclidean loss. Reference preparation was timed
separately. The CUDA implementation also passed the fused pose comparison on Blackwell.
The timings here apply to the M2 Ultra.

For the Euclidean objective that is **23 sums**: the residual's power, 5 gradient sums, the 15 entries of the
symmetric 5 × 5 Gauss-Newton matrix, and two sums of a regression slope. The correlation is SIMPLE's residual
form: with the model and the observation scaled to unit norm, m = M/|M| and x = X/|X|, one minus the correlation is
half the power of the residual m - x, so near the optimum it is a small sum of small terms instead of the
difference of two numbers near one. It needs 27 sums of the residual, and the two scales are rounded once to
float32, which SIMPLE's finaliser corrects for in double. The model's norm needs its own pass over the pixels
first; the device forms make it themselves and return the model's power and scale as two more sums. On the host
SIMPLE's finalisers turn the sums into the normalised objective, the gradient, and the Gauss-Newton matrix times
the regression slope clamped to [0.05, 20]. About 520 flop a pixel; 6,136 pixels a pass at box 160 (shells 2
to 62), so about 3.2 Mflop a trial pose.

## The solve, inverted

SIMPLE's damped solve (`lm_solve`) is a loop that calls the objective itself. Its rules are kept one by one: a
scaled system, an observability test before the stationary test, an initial damping of 1e-3 with a floor on the
diagonal, an unreliable damped solve counted as a rejection, step caps of 0.1 rad and 1 pixel, the predicted
reduction's tests (a predicted reduction below 3e-5 of the objective ends the solve, and so does an accepted step
whose reduction is below that share: SIMPLE's stops for these two solves, where float32 objectives would otherwise
sway the decisions near the engine's default of 1e-6), an acceptance ratio of 0.25, relaxation at 0.75, a rejection
multiplier from 4 with its cap,
eight consecutive rejections, 40 iterations. Around it, SIMPLE's transaction: evaluate the starting pose, solve
within the shift bound and 10 degrees of it, and commit only a finite objective strictly below the start's;
otherwise the start is returned bit for bit with its status. At most 41 passes a particle.

A GPU cannot be fed one particle at a time, so the loop is turned inside out. The resumable engine has three
calls: `lm_begin` takes the start's terms; `lm_advance` runs the host part of the iterations until it proposes a
trial pose or the solve ends; `lm_answer` takes the trial's terms. The batch then runs in **lockstep rounds**:

1. every active particle's solve is advanced on the host's OpenMP team (no library call inside);
2. all proposed trial poses are evaluated in **one device call**, with **one host wait** at the copy of the
   results;
3. every solve is fed its answer.

Converged particles leave the launch: the device takes the active entries' slot numbers as an input, so a round
evaluates only those still running. A launch of fixed shape would waste 29 to 38 % of its work at the benchmark's
batches. At most 41 rounds a batch. A particle's result is independent of its batch and of the team's size, bit
for bit.

## What crosses, and what stays on the host

**On the device:** the references, expanded once per reference into a full cube of side E = M + 3 (M = 2 × box)
with the Friedel mates' conjugates, so that a tap needs no wrap and no branch (269,586,136 bytes a cube at box
160), stacked into one bank; the batch's particle slots and pixel table; the kernel objects.

**Per round, in:** 40 bytes an active entry: the slot's and the reference's index, the two rotation rows times the
padding factor and the shift, computed in double precision and rounded once to float32. **Out:** each entry's
sums as float32 partial sums.

**On the host:** the preparation of references (embedded and weighted by the window's envelope ratio, in double,
rounded once) and of particle slots (filled by the team, uploaded in one serial step at the next evaluation); the
addition of the partials in double; SIMPLE's finalisers and the clamp; every decision of the solve; the 5 × 5
damped solve in double; the poses and statuses. How the partials meet double precision is
[page 11](11_precision.md).

## Two forms of the evaluation

- **The graph form**, the reference and the CPU path: per tile of 32 entries, the coordinates, weights and 27
  positions as arrays, one `mlx_take` on the bank, the per-pixel products, and `sum` over 32 blocks of the pixel
  dimension, giving 32 partials per sum. A tile of 32 took 0.553 s per batch of 1,500 against 1.530 s at 64.
- **The fused form**: one Metal kernel, **one threadgroup per (particle, pose) entry** (256 threads by default).
  Thread t walks the pixels t, t + 256, ... in that order, keeping a compensated partial per sum; `simd_sum` reduces the
  partials within each SIMD group of 32; the eight SIMD groups' sums pass through a threadgroup array between
  barriers, and one thread adds them in a fixed order. For the correlation a first pass over the pixels, reduced
  the same way, gives the model's power and its scale before the sums. No two threads write one element and nothing
  is atomic, so the result is repeatable by construction. It uses MLX's precise cosine and sine. Metal multiply-add
  contraction is disabled to preserve the graph's separate rounding of the gather's arithmetic.

The smaller default accommodates the compiled kernel's register requirements: a 512-thread launch exceeded
its 448-thread limit on the M2 Ultra. Kernel source availability does not guarantee that a particular launch
will compile. If construction or lazy evaluation is refused, the workspace reports MLX's reason, releases the
failed cache and continues with the graph. `eval_form` reports that route. Only successfully evaluated fused
kernels enter its kernel count; fused correctness checks require a nonzero count and the fused route, and the
benchmark rejects a timing recorded under a different route from the one requested.

Why a threadgroup per entry: measured on this exact shape (500 evaluations of 23 sums over 6,144 terms), a
threadgroup tree with `simd_sum` was 8.1 times faster than one thread per evaluation and about 2.8 times faster
than MLX's graph `sum` ([page 10](10_kernel_forms.md)). Why compensated partials: the pass is bound by its 27
gathered reads and about 520 flop a pixel, not by its 23 additions, and plain partials were not faster on the
canonical driver (a median pass of 1.601 s against 1.584 and 1.596 s compensated), so the compensation stays.

## How it is judged

Against the double-precision pose oracle, which evaluates the B-spline gather, the objectives and their
derivatives directly and solves with its own damped solver.

- **The terms.** Frozen on the calibration seed over both devices, both objectives and the host route: objective
  2.72e-7 (originally measured with the host's uncompensated float32 blocks of 64 pixels), gradient 1.26e-7, matrix 1.00e-6, scale
  8.67e-7, each measured against its natural scale (the objective before
  cancellation, the diagonal of the matrix); judged on two further seeds at twice those numbers. The fused form's
  terms are judged at four times: compiled into one loop, its per-pixel float32 rounding differs from that of MLX's
  separate element-wise operations, and reached 2.06 times the graph's numbers on one seed.
  The host Euclidean blocks now use float32 compensation; on the M2 the seed-1 objective error is 2.121e-7
  in Debug and 1.504e-7 in Release, within that unchanged bound. SIMPLE's SIMD block reduction and the toy's
  compensated serial reduction share the precision and block size, but their addition order differs.
- **The prediction**, a pixel of the model, by two measures: a local one over the pixels whose gathered magnitude is
  at least 1 % of the largest (4.68e-6) and a global one relative to the largest (4.54e-7). Both are needed: at the
  rim of the band, where the reference is a thousandth of its peak, a per-pixel measure divides the float32
  transform's global rounding by a small value and varied five times between seeds. At box 160: 2.38e-5 local
  (the float32 coordinates near 124, as for the projection of [page 7](07_projection_and_insertion.md)) and 1.78e-6
  global.
- **The solve alone**, fed the oracle's double-precision terms, takes the oracle's 4 accepted steps and ends
  within 5.8e-16 rad and 1.1e-16 pixel of its pose.
- **Recovery of planted poses**, noise-free, starts 0.05 to 0.15 rad and 0.5 to 2 pixels away: Euclidean within
  8.6e-8 to 4.5e-7 rad and 1.1e-7 to 3.8e-7 pixel; the correlation within 2.7e-8 to 2.4e-7 on every route and
  seed. Its fixed ceiling of 1e-3 dates from the earlier form, whose objective cancelled near the optimum and left
  errors up to 8.6e-4; the residual form removed the cancellation ([page 11](11_precision.md)).
- **Noisy particles**: the final pose agrees with the oracle's solve from the same start, which stops by the same
  rule, within 2.6e-8 to 2.3e-7 (radians and pixels), and every transaction commits. The stops at 3e-5 end the noisy
  solves one or two passes sooner than the engine's default did; the noise-free recoveries do not move, since near
  a zero residual neither relative stop can act.
- **Independence and repeatability**: a particle alone against its batch, one thread against a team of four, two
  evaluations in a process and two invocations: bit for bit, in both forms.

A finding for SIMPLE: on the recovery fixture its 10-degree guard around the start sent one start in eight on two
seeds to another minimum, 3 to 11 degrees from the truth; the oracle's terms fed to SIMPLE's rules end at the same
wrong poses. The fixture therefore draws its starts until the reference solve recovers the planted pose.

## What was measured

The canonical driver is one part's share of a pass of SIMPLE's continuous refinement: 30,000 particles at box 160,
20 batches of 50 × (threads) particles per part, the Euclidean objective, noise at ten times the model's power,
starts up to 3 degrees and 2 pixels away. Each form at its configuration frozen before the verdict (graph: tile 32,
32 partials; fused: 512 threads, compensated, one partial). These are the original M5 measurements, before the
256-thread default and separate multiply-add rounding; they are not timings of the revised configuration.

| | 1 process (30 threads) | 3 processes (10 threads each) | 6 processes (5 threads each) |
| --- | --- | --- | --- |
| graph, time | 11.01 to 11.24 s a pass | 55.6, 56.2 s to the last exit | 58.8, 56.5 s |
| fused, time | 1.66 to 1.75 s a pass | 6.35, 6.22 s | 5.55, 5.50 s |
| graph over fused | 6.53 (median of five pairs, both invocations) | 8.77, 9.05 | 10.6, 10.3 |
| evaluations a second, graph / fused | 10,000 / 69,000 | 12,350 / 110,000 to 115,000 | 12,470 / 130,000 to 136,000 |

In SIMPLE's units at one process: 2,716 (graph) and about 18,800 (fused) transactions a second, 3.70 passes a
solve, 8.1 and 1.2 ns a pixel-evaluation. The GPU's evaluation is 96 % of a graph pass and the host's lockstep
about 3 %; replacing the evaluation by stored results would have made the graph pass 23.3 to 23.8 times faster.
The graph form saturates the GPU (three processes gain 20 % in total), the fused form does not (1.59 to 1.66 times
at three, 1.88 to 1.96 at six).

Memory per process (largest): graph 6.94e9 to 7.32e9 bytes of footprint, MLX peak 1.60e9 to 1.71e9; fused 4.46e9 to
5.12e9, MLX peak 1.29e9 to 1.39e9.

Measured again with the residual correlation, the solves' new stops and the 256-thread default, each form at its
own tile (graph: 32 entries, 32 partials; fused: 256 threads, compensated, one partial), the canonical driver at one
and at three processes of ten threads, graph, fused and graph again in one window (the two graph runs within 1.3 %),
evaluations a second summed over the processes:

| | 1 process (10 threads) | 3 processes (10 threads each) |
| --- | --- | --- |
| Euclidean, graph / fused | 9,150 to 9,180 / 49,900: fused 5.4 times | 11,450 to 11,600 / 86,900: 7.5 times |
| correlation, graph / fused | 10,150 to 10,160 / 84,500: 8.3 times | 12,830 to 12,880 / 212,400: 16.5 times |

The fused form is kept by the 1.30 that a second code path needs, in both objectives and both settings; why the
correlation's ratio is the larger was not measured apart.

No timing of SIMPLE's continuous refinement at these sizes is in hand, so no speed-up over SIMPLE is claimed; the
rates are printed in SIMPLE's units so that one compares directly.

**Against a CPU route.** The same refinement by the toy's own threaded CPU code (one particle per thread, each
solve carried to its end) and with the GPU, in the same processes and threads, is the workflow `pose` of
[page 13](13_cpu_and_gpu.md).
