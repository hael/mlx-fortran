# 5. The reference implementations and how they are judged

The library offers general array operations. To learn what those operations are worth on real science, the
repository carries worked GPU implementations of the computations that dominate the cryo-EM package SIMPLE,
for which the library was started. They are **reference implementations in the test tree, not library API:**
they live under [`src/test/toys/`](../../src/test/toys/), compile only into the test executable, and import
the public `mlxf` module as any user program does. No SIMPLE type, name or constant enters the library. In the
code they are called toys; this page says what they are, how each is judged against an independent
double-precision reference, and how a faster form earns its place. Pages 6 to 10 give the algorithms.

## Four families

SIMPLE's time goes to the probabilistic orientation search, to reprojection of the 3D model, and to
reconstruction. Four computations carry all of it, and each fits a GPU for its own structural reason:

| Family | What SIMPLE uses it for | Why it fits a GPU | Page |
| --- | --- | --- | --- |
| Polar matching | scoring every particle image against every reference projection, over all in-plane rotations | many particles share the same references, so the work is large matrix products | [6](06_polar_matching.md) |
| Projection (a 3D Fourier gather) | the reference projections of the model; on-the-fly reprojection in continuous refinement | one read-only volume shared by every output; no write conflicts | [7](07_projection_and_insertion.md), [8](08_pose_refinement.md) |
| Insertion (a 3D Fourier scatter) | adding particle planes into the reconstruction's Fourier volume | large independent work per plane; the problem is accumulating without races | [7](07_projection_and_insertion.md), [9](09_pcg_reconstruction.md) |
| The PCG solve | the regularised reconstruction of the 3D map | 3D transforms, element-wise work and reductions on volumes that stay resident | [9](09_pcg_reconstruction.md) |

## Shaped like SIMPLE, so that integration is a transcription

A reference implementation does two jobs: it works out a GPU kernel on a small example, and it shows how
that kernel would sit in SIMPLE. For the second it mirrors SIMPLE's classes, method names, dummy arguments,
data shapes and call order: the polar calculator is `polarft_calc` with `new`, `memoize_refs`,
`score_block_posterior` and `kill`, as in SIMPLE. A ledger lists every public procedure as mirrored (with its
SIMPLE counterpart) or as an addition (with its reason), and a rule of the static gate holds the ledger to
the code.

Each class has the file layout SIMPLE's class would have once it can run on MLX:

- **host files** import no MLX name and compile without the library;
- **glue** submodules, one per host unit that crosses to the device, hold the device calls under one
  preprocessor branch and, without MLX, stubs that refuse with "built without MLX";
- **device modules** hold every MLX handle of the class behind one opaque, polymorphic component, created in
  `new` and released in `kill`.

The build without MLX is proved by the compiler: a separate project compiles the host and glue files with no
path to the library, and its program fills the polar host route's table, which must equal byte for byte the
table the full build writes on its host backend.

This shape answers in code the questions an integration asks: which class owns the GPU state and for how long,
what is resident on the GPU, what crosses to the host, and where the host waits. Each family's page answers
them with measured bytes.

## Independent references in double precision

Each kernel is judged against an **oracle**: plain Fortran in double precision under
[`src/test/oracles/`](../../src/test/oracles/), written from the mathematics, sharing no index, weight or
layout code with the implementation it judges. The oracles compute what SIMPLE computes by the most direct
route available: direct DFTs instead of FFTs, explicit matrices and Cholesky factorisations for the PCG
problem, the B-spline gather and its derivatives by central differences for the pose objective.

The oracles are themselves checked, and those checks are asserted in the test suite. Identities and closed
forms hold to about 1e-15 (largest 8.0e-15 for the transforms, against a limit of 1e-12); derivatives agree
with central differences to 4.5e-10 (limit 1e-7); the oracle's own pose solve recovers a planted pose to
1.5e-10 rad and 3.8e-11 pixel. Writing them taught one lesson worth stating: checks that cannot fail are
common. Six of the first oracles' checks were wrong as first written and about thirty of the second set's,
and the third set's reviews found more: a check quadratic in the error, a fixture whose box equalled the number
of rotations, the same formula typed on both sides, a boundary no fixture pixel reached. Each was exposed by a
planted error or an independent review, and every gate now has a planted violation shown to fail. The same holds
for the gates of the implementations: in the classic strategies a padded reference scored as 0 passed the end-to-end
check, because the strategies drop a pick beyond the real references, and a score term that depended on how often
the calculator had been called passed, because every repeated search built a new calculator. Both are now caught, by checking the device's raw reductions with
more peaks than references and by queueing one block twice on one calculator.

## Two forms, and the rule that keeps a second one

Every computation exists first as a **graph form**, built from library operations. It is the reference, the
CPU path (a Metal kernel has none), and the default. A **fused form**, one or a few custom kernels, is written
only where a measurement says it can pay, and is kept only if it passes this rule:

- **the ceiling first:** before a kernel is written, the stage it would replace is made free (its results
  stored and replayed) and the whole workload timed; if even a free stage cannot make the workload 1.30 times
  faster, the kernel is not written;
- **the verdict on the workload,** not on the kernel: the canonical driver (one part's share of SIMPLE's real
  work, at SIMPLE's sizes) must be at least 1.30 times faster with the fused form, at one process and at three;
- **inside every accuracy and repeatability gate** of the graph form.

The threshold is the house rule for any second code path of the same computation: a 30 % measured gain, so
that every kept form pays for its maintenance. A kept fused form is selectable; the graph form stays the default
until the choice is made for SIMPLE's integration.

## Timing as SIMPLE runs

- Each benchmark times a canonical driver: SIMPLE's own sequence of calls at SIMPLE's sizes (box 160 padded
  to 320, 182 angular bins, 61 shells, 2,500 directions per state, batches of particles as SIMPLE forms them).
- It runs alone and as 3 and 6 simultaneous processes, as SIMPLE's part processes would share the GPU
  ([page 3](03_devices_and_threads.md)).
- A verdict is the median of five interleaved pairs (current form, then alternative), each the median of
  several passes after an untimed one; an A-A control (a form against itself) measures the noise floor first,
  and a verdict inside twice that floor is inconclusive.
- Release builds, nothing else built or run, a one-minute load of at most 4, recorded before and after.

## The machine and the software

Every number on these pages was measured on one Apple M5 Ultra (30 CPU cores, 96 GiB of unified memory,
macOS) with MLX 0.32.4, mlx-c 0.8.0 and GNU Fortran 16.2, with full float32 matrix products
(`MLX_ENABLE_TF32=0`), unless a page says otherwise. SIMPLE's own timings are quoted only where SIMPLE was run on
the same machine at the same sizes; where it was not, the page says so.

## What came of it

| Family | Fused form | Measured result (conditions on its page) |
| --- | --- | --- |
| Polar dense score | graph form | 4.69 times SIMPLE's rate on all 30 cores (the GPU alone against the cores alone) |
| Polar, the score's last stage | one thread per pair, kept | 1.65 to 1.80 times the compiled graph form on the whole driver at one process; a SIMD group per pair not built, since a free tail gains at most 1.31 at one process and 1.27 at three |
| Polar, the correlation and the classic strategies (best pair, best k, hill climb) | graph form only | both objectives within 4.2e-7 of the oracle and every reduction exactly the oracle's, on the host and both devices; 1.3e7 to 1.8e7 pairs/s under the correlation, 1.9e7 to 3.0e7 under the Euclidean objective; no kernel can gain 30 % (ceilings 1.28, 1.01 and 1.27) |
| Polar, reference lists | a SIMD group per (pair, bin), kept | lists 2.49 times the dense fill; the kernel 3.65 times the list route, at a 10-degree cone |
| Polar, shift lattices and fused map reductions | measured, not kept | 1.23 at best against the required 1.30, or failed a decision-level test |
| Polar, SIMPLE's shift maps as a graph on the device | measured, removed | 0.55 and 0.58 of the rate of SIMPLE's 30 threads; in the table's shift refinement a pass 4.7 times slower than with the maps on the host; the device screens by rows of shifted particles instead |
| Projection of a state's references | one thread per sample, kept | 24 times the graph form |
| Insertion | a pull with a stencil pre-pass, one thread per voxel; removed with SIMPLE's gridding reconstructor | SIMPLE's CPU sum bit for bit; 0.69 to 0.70 times the atomic kernel's time; a batch about 12 times faster than the graph form on the GPU, yet the whole insertion was no faster than the CPU route (0.83) |
| Pose refinement | one threadgroup per (particle, pose), kept | 6.5 times the graph form at one process, about 9 at three |
| PCG reconstruction | graph form only | 0.084 to 0.105 s at a padded 320³ grid, 24 to 36 times MLX's CPU device; no kernel can gain 30 % |

## Where to read more

The test rules, the oracles' coverage and the tolerances' names are in
[doc/policies/test_environment_policy.md](../policies/test_environment_policy.md); the mirror rule and the
integration shape in [doc/policies/toy_example_policy.md](../policies/toy_example_policy.md).
