# 13. The CPU and the GPU, side by side

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

These measurements compared the host and GPU routes of the same prototypes with the
same number of processes and threads. The [recorded timings](../../benchmarks/) describe
those workloads. The scripts named below belong to the archived source.

## What is compared

Each workflow is a toy's calls in SIMPLE's order, with SIMPLE's split of the work among processes:

- **`insert`** reconstructed a part's share of 6,000 particle planes at box 160 into its two halves of the Fourier
  volume ([page 7](07_projection_and_insertion.md)): per half the planes gathered in batches of 500, the
  insertion, the compression of the stored half and its density correction. It left with SIMPLE's gridding
  reconstructor, which SIMPLE replaced by its PCG reconstruction; its rows below are the record of what it
  measured.
- **`match`** fills the dense table of a part's share of 6,000 particles against 2,500 references per half
  ([page 6](06_polar_matching.md)): the particles set and memoized, the table filled (every pair's posterior draw
  over 364 in-plane rotations, shells 2 to 62), and each particle's best pair taken. With `refine=map` it then runs
  SIMPLE's shift refinement of the table ([page 6](06_polar_matching.md), "Refining the shifts in the table") on
  480 particles: each particle's pool of shift maps, the searches in their cells, and the refined entries. With
  the GPU, `refine=map_rows` makes the screen on the device as rows of shifted particles, and `refine=joint_rows`
  makes the window's searches there too, as patches of shifted references. `screen=disk` runs the path at a first
  centring: 96 particles, each screened on the disk under the map's prior.
- **`reproject`** prepares one state's references from its volume ([page 7](07_projection_and_insertion.md)): both
  halves padded and transformed, expanded, 2,500 central sections each sampled on the polar grid (182 angles,
  shells 2 to 62), and the references memoized in the polar calculator. Every process does all of it, as every
  process of a SIMPLE job prepares its own references.
- **`pose`** refines the poses of particles against a volume ([page 8](08_pose_refinement.md)): the reference
  prepared once, then 20 batches of 50 particles per thread, each particle's five pose parameters solved to the
  end. A process refines its own batches: 10,000 particles for a process of ten threads.
- **`pcg`** assembles and solves the two half maps of a reconstruction at box 160, on the padded grid of 320³
  ([page 9](09_pcg_reconstruction.md)): the accumulators set, the right-hand side and the kernel made, and the
  system solved from zero for 2 and then for 5 iterations. It is one step of a job, not a process's share, so it
  runs as one process with all the threads of the setting.

The **CPU route** is plain Fortran in single precision under OpenMP, written after SIMPLE's loops, with FFTW where
SIMPLE transforms:

- the insertion (while it was here) added a batch of planes in SIMPLE's order with each thread owning slabs of the
  volume;
- the table is SIMPLE's block kernel, one block of particles per thread, with FFTW's inverse transforms of a
  particle's tile of rows, and the particles are memoized with FFTW's batched transforms;
- the reprojection transforms the padded volume with FFTW, expands it, and gathers each section's samples from
  their 27 voxels, one direction per iteration of the threads' loop;
- the pose refinement evaluates one particle at one pose over the half plane of its band (the gather with its
  derivatives in single precision, the sums in double), one particle per thread, each solve carried to its end;
- the reconstruction applies its operator with FFTW's threaded 3D transforms of the padded cube and sums its inner
  products in double;
- under `refine=map`, the table's shift maps are SIMPLE's construction, mode and width under the team, with FFTW's
  batched two-dimensional transform, and its searches are the toy's search object, one search per thread.

A CPU route makes no MLX array (its record would be refused). The **GPU route** is the toys' kept forms: for the
insertion, while it was here, the deterministic pull, which gave the CPU route's bits; the fused tail for the
table (under `refine=map` the GPU fills the rows and the host makes the maps and the searches, as on the CPU route;
`refine=map_rows` and `refine=joint_rows` run the device's own forms of the screen and of the search,
[page 6](06_polar_matching.md)); the fused gather with the sections handed to the calculator on the device; the
fused pose kernel with the solves of a batch in step; the reconstruction's operator as MLX operations. Before anything was timed, each CPU
route was held to its toy's double-precision reference at the bound already frozen for the GPU route, and the two
routes' outputs were compared with each other at the small sizes: the same bits for the insertion, and within the
sum of the two routes' bounds for the table's rows, the sections, the refined poses and the maps.

Both runs use the same `nparts` processes of `nthr` threads, here 3 of 10 on a 30-core M5 Ultra, gated on one go
file so that the processes work at once. The GPU run adds the one GPU, shared by the three processes. A number on
this page is therefore capacity added to that CPU allocation, not the GPU alone against all the cores.

## How it is measured

A process makes its data, runs a warm pass, waits for the go file, then runs nine timed passes and one profile
pass in which every stage ends evaluated, so that each stage's seconds are its own. A mode's time is the seconds
from the first process's go to the last process's end of its timed passes, over the passes. Each mode runs twice,
interleaved, CPU, GPU, CPU, GPU. The scripts start immediately and record load before and after; the user controls
the machine's state. The measurements reported here used an idle machine with a one-minute load at most 2.0.
For the measurements reported here, when the two runs of a mode differed by more than 2.3 % a third was run and
the time is the median of the three; the tables mark those. The driver no longer adds that third run: it reports
the spread of the two, marks one beyond 2.3 %, and leaves a repeat to the person measuring. A stage's seconds are the slowest process's in the profile pass, so the stages of a pass do not
add up exactly to its time. Every process writes its record in SIMPLE's benchmark report layout.

A baseline is shown not to be a strawman by two flags. *Weak scaling*: with one process, ten threads make the stage
less than six times faster than one thread. *Slow baseline*: the stage's thread-seconds per unit of work exceed
three times a cost recorded elsewhere (for the insertion, 5.7 Mflop per plane copy at 1.9 GFLOP/s per thread; for
the table, 5 thread-microseconds per pair; for the reprojection, 12 thread-nanoseconds per sample). The pose
refinement and the reconstruction have no recorded cost to compare with, only the scaling.

## What the M5 Ultra measured

Box 160, 3 processes of 10 threads (`pcg`: one process of 30), seconds per pass:

| Workflow, stage | CPU route | With the GPU | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| `insert`: gathering the planes | 0.0077 | 0.0146 | 0.53 | weak scaling (not threaded) |
| `insert`: inserting them | 0.221 | 0.302 | 0.73 | weak scaling (5.4) |
| `insert`: compression, correction | 0.018 | 0.043 | 0.42 | weak scaling (not threaded) |
| **`insert`, the whole pass** | **0.256** | **0.326** | **0.79** | |
| `match`: memoizing the particles | 0.083 | 0.090 | 0.92 | weak scaling (3.4) |
| `match`: filling the table | 7.496 | 0.437 | 17.2 |  |
| **`match`, the whole pass** | **7.591** | **0.510** | **14.9** | |
| `reproject`: padding and transforming | 0.058 | 0.056 | 1.03 | weak scaling (5.7) |
| `reproject`: expanding | 0.011 | 0.018 | 0.59 |  |
| `reproject`: the sections and their memoization | 0.734 | 0.063 | 11.6 | weak scaling (5.6); slow baseline (3.7 of the limit) |
| **`reproject`, the whole pass** | **0.841** | **0.145** | **5.8** | both modes ran three times |
| `pose`: preparing the reference | 0.055 | 0.034 | 1.62 |  |
| `pose`: refining the particles | 4.782 | 1.017 | 4.7 |  |
| **`pose`, the whole pass** | **4.840** | **1.071** | **4.5** | |
| `pcg`: setting the accumulators | 0.0069 | 0.0054 | 1.28 | weak scaling (not threaded) |
| `pcg`: the assembly | 0.134 | 0.106 | 1.26 | weak scaling (5.0) |
| `pcg`: two iterations | 0.139 | 0.044 | 3.1 |  |
| `pcg`: five iterations | 0.332 | 0.092 | 3.6 |  |
| **`pcg`, the whole pass** | **0.614** | **0.253** | **2.4** | |

The rows of `insert`, `match`, `pose` and `pcg` were measured again after the toys took SIMPLE's later forms (the
insertion's slab rule, the PCG's inner product, the polar host rows' arithmetic, the pose solve's sums and stops);
their two runs of a mode differed by 0.06 % to 2.8 % (`insert` with the GPU). The flags are those of the first
measurement, whose one-thread runs were not repeated. `reproject`'s rows are the first measurement's (its code did
not change); its two runs of a mode differed by 2.8 % on the CPU route and 4.2 % with the GPU, over three runs
each. In `reproject` the CPU route memoizes the references as it sets them, inside the
sections' stage, and the GPU route in a stage of its own (0.053 s); the row adds the two. The sections alone take
0.010 s with the GPU.

**How the CPU routes plan their transforms.** FFTW chooses an algorithm for each transform before it runs. The
toys plan by FFTW's estimate, which makes the same algorithm in every process, as the identity tests need;
production plans by measurement, which times candidate algorithms on the machine and keeps the fastest. The padded
cube's transforms of `pcg` (the operator's pair), `reproject` (the padded volume) and `pose` (the reference) can be
planned by measurement instead (the benchmark's `plan=measure`, which `scripts/run_workflow.sh` passes to its timed
runs unless told `plan=estimate`). The measurement is made before the timed passes, on the planner's own arrays,
and its seconds are recorded apart; the one-dimensional transforms planned on a caller's buffers stay estimated,
since a measured planning overwrites its arrays. At box 160 on the M5 Ultra, in the setting of the table above, each
measured row run between two estimated ones in one window (seconds per pass; the measured planning in seconds, a
process):

| Workflow, the whole pass | CPU route, estimated plans | CPU route, measured plans | With the GPU | Measured planning |
| --- | --- | --- | --- | --- |
| `pcg` (one process of 30) | 0.604 before, 0.612 after | 0.564 | 0.251 | 8.1 |
| `reproject` (3 of 10) | 0.836 before, 0.838 after | 0.831 | 0.143 | 3.8 to 4.0 |
| `pose` (3 of 10) | 4.843 before, 4.847 after | 4.844 | 1.072 | 3.2 |

Measured plans make `pcg`'s CPU pass 7 % faster (its two and five iterations, 0.128 and 0.303 s against 0.137 and
0.327; the assembly 0.126 against 0.129); `reproject` and `pose` do not move beyond their runs' spread, their
transforms being a small part of their passes. The `reproject` rows here are in the pass's slow state (the sections'
stage 0.75 s against 0.57 s): in the same session that state followed the processes' environment, not the code
(the same executable started from a directory of another name ran the pass at 0.64 s, the difference all in the
sections' stage), which points at where its data land in memory; the measured plans change neither state.

At the `small` sizes, for a 16 GB Mac (box 64; `insert` 12,000 planes; `match` 18,000 particles against 1,000
references per half on rings of 144 rotations, shells 2 to 25; `reproject` 2,000 directions; `pose` batches as
above, shells 2 to 25; `pcg` 24 half maps on the padded grid of 128³), measured on the same machine and setting
(the first measurement; these sizes were not timed again):

| Workflow, the whole pass | CPU route | With the GPU | CPU / GPU |
| --- | --- | --- | --- |
| `insert` | 0.128 | 0.286 | 0.45 |
| `match` | 1.492 | 0.203 | 7.3 |
| `reproject` | 0.0840 | 0.0128 | 6.6 |
| `pose` | 0.950 | 0.403 | 2.4 |
| `pcg` | 1.100 | 0.253 | 4.3 |

The same 30 threads cut differently, at box 160, CPU route / with the GPU / ratio:

| Workflow | 1 process of 30 threads | 3 of 10 | 6 of 5 |
| --- | --- | --- | --- |
| `insert` | 0.313 / 0.410 / 0.76 | 0.256 / 0.326 / 0.79 | 0.224 / 0.337 / 0.67 |
| `match` | 7.74 / 0.682 / 11.3 | 7.59 / 0.510 / 14.9 | 7.02 / 0.492 / 14.3 |
| `reproject` | 0.361 / 0.0673 / 5.4 | 0.841 / 0.145 / 5.8 | 1.554 / 0.277 / 5.6 |
| `pose` | 4.51 / 1.69 / 2.7 | 4.84 / 1.07 / 4.5 | 5.98 / 1.04 / 5.8 |
| `pcg` | 0.614 / 0.253 / 2.4 | the same run | the same run |

`insert` and `match` do the same work in the three columns, and so does `pose` (30,000 particles). The columns of
one and three processes for `insert`, `match`, `pose` and `pcg` are the second measurement; the six-process column
and `reproject`'s row are the first. Every process of
`reproject` prepares the whole state, so its columns hold one, three and six preparations at once. With six
processes the GPU's first run of `match` took 0.699 s and the next two 0.492 and 0.489 s; the table has the median.

`match` at the 2D sizes, a bank of classes on the ring and band of SIMPLE's 2D search ([page 6](06_polar_matching.md);
box 88 or 128, the band of the first or last low-pass limit, 100, 200 or 500 classes, 20,000 particles), three
processes of ten threads, seconds per pass (CPU route / with the GPU / ratio):

| Box, band | 100 classes | 200 classes | 500 classes |
| --- | --- | --- | --- |
| 88, shells 2 to 13 | 0.255 / 0.093 / 2.7 | 0.453 / 0.105 / 4.3 | 1.032 / 0.198 / 5.2 |
| 88, shells 2 to 29 | 0.417 / 0.150 / 2.8 | 0.734 / 0.171 / 4.3 | 1.681 / 0.255 / 6.6 |
| 128, shells 2 to 17 | 0.449 / 0.151 / 3.0 | 0.790 / 0.179 / 4.4 | 1.812 / 0.329 / 5.5 |
| 128, shells 2 to 43 | 0.876 / 0.300 / 2.9 | 1.551 / 0.328 / 4.7 | 3.561 / 0.496 / 7.2 |

The same rows filled in other ways (200 classes, box 128, shells 2 to 43; the share of the bank a particle keeps
in brackets):

| Form of a row | CPU route | With the GPU | CPU / GPU |
| --- | --- | --- | --- |
| every class (the dense table) | 1.551 | 0.328 | 4.7 |
| every class, a keyed half kept | 1.550 | 0.333 | 4.7 |
| every class, the best pair | 1.611 | 0.328 | 4.9 |
| the first improvement on the previous class | 0.443 | 0.349 | 1.3 |
| each particle's own list (5 %) | 0.281 | 0.283 | 1.0 |
| each particle's own list (10 %) | 0.370 | 0.319 | 1.2 |
| each particle's own list (25 %) | 0.761 | 0.386 | 2.0 |
| each particle's own list (50 %) | 1.350 | 0.563 | 2.4 |

And cut differently (box 88 and 128, shells to 29 and 43, 200 classes, the dense table):

| Box | 1 process of 30 threads | 3 of 10 | 6 of 5 |
| --- | --- | --- | --- |
| 88 | 0.888 / 0.382 / 2.3 | 0.734 / 0.171 / 4.3 | 1.357 / 0.228 / 6.0 (runs disagree) |
| 128 | 1.823 / 0.733 / 2.5 | 1.551 / 0.328 / 4.7 | 1.539 / 0.233 / 6.6 |

At box 88 with six processes the two runs of each mode differed by a factor of two (1.82 and 0.90 s on the CPU
route, 0.12 and 0.34 s with the GPU); the medians are shown. One process of ten threads fills the box-128 table 9.2
times faster than one thread, a sound baseline.

`match` with the shift refinement (`refine=map`, box 160, 2,500 references per half, three processes of ten
threads, 480 particles). Every particle gets 1,466 maps (its pool, above the floor of 238) and 119 searches. Seconds
per pass, the stages the slowest process's:

| Where the maps and searches run | Pass | Filling the table | The screen of maps | The searches |
| --- | --- | --- | --- | --- |
| CPU route | 25.19 and 25.51 | 0.589 | 13.7 to 14.0 | 10.9 to 11.0 |
| with the GPU filling the rows, the maps and searches on the host | 24.75 | 0.053 | 13.7 to 14.0 | 10.9 |
| with the GPU filling the rows and making SIMPLE's maps as a graph (one process of ten threads; since removed) | 274.8, against 58.0 and 58.5 | 0.77 | 246.5 | 27.5 |

The GPU's rows alone make the pass 1.02 times faster. SIMPLE's maps built as a graph on the GPU, the table's third
row, made it 4.7 times slower: each particle's pool has its own size, so nearly every particle compiled and cached
new map graphs. One process held 85 GB, and three would not fit the machine's memory. That form was measured and
then removed, with its key: its screen took 246.5 s of a pass in the one process that fit, where the rows of
shifted particles, the device's form of the screen below, take 2.0 s of a pass in each of three. With the origin's best read from the row (the CPU route's form since
SIMPLE `a8b82df33`) a search makes 43.07 scans in place of 44.07. The same reduction on the GPU's rows made the pass 1.018 times faster,
so it is not kept. On these synthetic particles (random rings, shifts planted in the window) a search makes 44
scans, nearly all inside the solver; on noisy projections of a phantom it makes 4.8, near the 5.1 SIMPLE recorded on
simulated particles.

The same path with the device's own forms of the screen and of the search ([page 6](06_polar_matching.md), "On the
device"), measured later in brackets of base, candidate, base on the same executable. Three processes of ten
threads, two invocations of five passes an arm, seconds per pass, the stages the slowest process's:

| Window: 480 particles, 43 shifts, 119 searches a particle | Pass | The screen | The searches |
| --- | --- | --- | --- |
| the GPU's rows, SIMPLE's maps and searches on the host | 24.67 and 24.69 | 13.7 | 10.9 |
| the screen as rows of shifted particles (`refine=map_rows`) | 13.89 | 2.02 | 11.0 |
| and the searches as patches of shifted references (`refine=joint_rows`) | 9.18 | 2.88 | 5.90 |

| Disk, a first centring: 96 particles, 441 shifts | Pass | The screen | The searches |
| --- | --- | --- | --- |
| CPU route | 23.65 | 19.7 | 2.66 |
| the GPU's rows, SIMPLE's maps and searches on the host | 22.61 and 22.71 | 19.6 to 19.8 | 2.66 |
| the screen as rows of shifted particles (`refine=map_rows`) | 8.39 | 4.36 | 2.54 |
| with the searches as patches too (measured, not kept) | 7.63 | 5.70 | 1.96 |

The screen's rows make the pass 1.78 times faster on the window and 2.70 times on the disk. The searches' patches
make the window's pass 1.52 times faster again (13.90 and 13.96 s against 9.18 s), 2.7 times in all; on the disk
they gain 1.10 times, below the 1.30 a second form needs, so `refine=joint_rows` keeps the host's searches there.
Three processes hold 33 GB of MLX's memory at their peaks with the rows and 37 GB with the patches. The screen is
slower beside the patches (2.9 s against 2.0) because MLX's buffer cache is released between the two stages, which
keeps each process at 23 GB.

The polar continuous solves ([page 14](14_polar_continuous_solve.md)), three processes of ten threads, seconds per pass,
CPU route / with the GPU (the graph form at its tile) / ratio, and with the GPU's fused form where there is one. Here
the host route wins in every row but the view's at box 160: its thirty threads carry the solves faster than the one
GPU, which the three processes share.

| Solve, size | CPU route | With the GPU, graph | CPU / GPU | With the GPU, fused | CPU / GPU |
| --- | --- | --- | --- | --- | --- |
| `shift`, small (5,000 particles, ten solves each) | 0.199 | 2.71 | 0.07 | 1.02 | 0.19 |
| `shift`, box 160 (12,000 particles) | 1.43 | 7.56 | 0.19 | 1.69 | 0.85 |
| `joint`, small (20,000) | 0.250 | 0.916 | 0.27 | - | - |
| `joint`, box 160 (12,000) | 0.924 | 1.01 | 0.91 | - | - |
| `view`, small (1,000, three references each) | 0.971 | 4.27 | 0.23 | 1.13 | 0.86 |
| `view`, box 160 (800) | 6.97 | 11.7 | 0.59 | 3.56 | 1.96 |

The shift evaluation's kernel makes its GPU pass 4.2 times faster than the graph form's at three processes and 3.0
times at one (7.56 to 1.80 s, 17.1 to 5.73 s at box 160); the view's cut kernel makes its pass 3.3 times faster at
three processes and 2.7 at one (11.7 to 3.57 s, 16.4 to 5.99 s). Each form runs at its own tile: 64 and 256 entries for
the shift solve's graph and fused forms, 32 for the joint solve, 16 and 64 for the view's ([page 14](14_polar_continuous_solve.md),
"The tile, solve by solve"). With one tile of 16 for all three, an earlier measurement had the shift and joint rows at
13.5 and 1.54 s, and the cut kernel at 1.17 times at one process, below the 1.30 asked.

## What it means

**Filling the table gains most.** With the GPU the dense table fills 17 times faster at three processes, and the
whole pass 15 times (20 and 14 before the CPU route's rows took SIMPLE's single-precision distances and draw, which
made its fill 9 % slower), now that both modes memoize the particles with FFTW as SIMPLE does (the toy's direct
transform took a second a pass before, in both modes, and held the pass to 5.6 times). The CPU route's fill is a sound baseline: ten
threads make it 9.5 times faster than one, and it costs 12 to 14 thread-microseconds per pair, under the limit of
15 (three times the recorded 5). The memoization scales only 3.4 times, on a stage of 1 % of the CPU pass. With the GPU the
fill is still 86 % of the pass and the memoization, host work in both modes, 18 %: the next thing to gain from is
the fill's share of the one GPU, which three processes divide.

**The shift refinement gains from the GPU only in forms made for it.** Once the table's shift maps and searches
run, they are 97 % of the pass on the host. With SIMPLE's forms the GPU saves the half second of the rows (1.02
times), and its Fourier-Bessel maps, as they are, cost more than the host's because they compile graphs per
particle, not because of their arithmetic. A screen made of rows of shifted particles and a search made of a patch
of shifted references have one shape whatever the pool: they take the window's pass from 24.7 s to 9.2 s and the
disk's from 22.7 s to 8.4 s. They are not SIMPLE's arithmetic cell by cell, so each was admitted by what the
refinement ends with and not by agreement with SIMPLE's maps ([page 6](06_polar_matching.md)).

**Pose refinement gains four and a half times, more with more processes.** The CPU route refines 6,200 particles a
second on three processes of ten threads, the GPU 28,200 (5,100 and 26,100 before both solves took SIMPLE's stops at
3e-5 of the objective, which end them a pass or two sooner, and the CPU route SIMPLE's float32 sums). The CPU route
is not a weak baseline by its scaling: one process's ten threads refine 7.8 times as many
particles a second as one thread. With the GPU nearly all of the pass is still the
refinement, and it depends on how the threads are cut: one process of 30 threads takes 1.69 s for the 30,000
particles, three processes 1.07 s (six took 1.04 s in the first measurement). The likely reason, not measured
apart, is that each process
drives its batches' solves from one thread between the kernel's launches, so more processes keep the GPU busier.
At box 64 the gain is 2.4 times. These times are with the fused kernel as it is now, 256 threads per particle and
pose by default and no fused multiply-add ([page 8](08_pose_refinement.md)); before those two changes, with 512
threads, which this GPU accepts and an M2 Ultra's does not, the pass at three processes took 1.12 s (5.2 times).

**Reprojection gains six times, and the gather itself seventy.** Sampling the sections takes 0.73 s on the CPU
route, with the references' memoization, and 0.010 s with the GPU. What is left with the GPU is the transform of
the padded volume (41 % of its pass) and the memoization of the references (39 %), so a faster gather would gain
nothing more; the next bottleneck is those two. The CPU route's sections carry both flags: ten threads make them 5.6 times
faster than one, and they cost 52 thread-nanoseconds per sample with one thread, 93 with ten and 132 when three
processes of ten run at once, against the limit of 36 (three times the recorded 12). The stage holds more than the
gather: timed apart at three processes of ten, the gather is four fifths of it and the setting and memoization of
the references, whose copies one thread makes, one fifth. The rising cost per thread is therefore not the gather's
threads in each other's way: a standalone copy of the gather's loop is 8.4 times faster on ten threads than on one,
and past ten threads the machine's twenty slower cores join its ten fastest. The 5.8 is, if anything, generous to
the GPU: when the workflow was run again in a later session the same code took 0.665 s on the CPU route and 0.150 s
with the GPU, 4.4 times, and the reason for the CPU route's difference from the table is not known.

**The reconstruction's solve gains three to four times, its assembly little.** Two and five iterations run 3.1 and
3.6 times faster with the GPU against FFTW's threaded transforms on 30 threads (4.3 and 4.8 before the CPU route's
inner product became SIMPLE's float32 line sums, which made its iterations a quarter faster). The assembly is host
work on both routes (1.3 times), and with the GPU it becomes 42 % of the pass: it is the next bottleneck. The CPU
solves are a sound baseline by their scaling (6.7 and 6.9 times on ten threads); the
assembly is flagged (5.0), because the density's statistics and its divisions are not threaded. Two and
five iterations are a cost, not a converged map: the residual after five is 0.0045 of the right-hand side.

**The insertion did not gain from the GPU.** Three processes of ten threads inserted 24,600 plane copies a second
on the CPU route, by slabs of the volume with one owner each under SIMPLE's slab rule ([page
7](07_projection_and_insertion.md)); the one GPU they shared inserted 19,300, so the pass was 1.3 times faster
without the GPU, and more so at six processes and at box 64. One process of 30 threads, whose batches took 55 slabs
each, was 1.3 times faster than the same process with the GPU to itself (the first measurement had the GPU 1.2
times faster than 30 threads under the toy's earlier rule). The two routes gave the same sum bit for bit, so which
one inserted was a question of speed alone. The CPU route's insertion was flagged for its scaling (ten threads were
5.4 times faster than one thread of the plane by plane loop) but not for its cost: 0.85 thread-milliseconds per
plane copy, under a tenth of the limit of 9. The workflow left with SIMPLE's gridding reconstructor; the PCG
reconstruction accumulates its planes on the host ([page 9](09_pcg_reconstruction.md)).

**At 2D sizes the GPU gains less, and more with more processes.** Against a bank of 100 to 500 classes the GPU
makes a pass 2.7 to 7.2 times faster at three processes, more with a larger bank: the fill alone is 5.5 to 13
times faster, and the particles' memoization, host work in both modes, takes as long as the GPU's whole fill at
100 classes. One process does not keep the GPU busy here: three processes make the GPU's pass 2.2 times faster
than one, six 3.2 times at box 128. Scoring each particle's own short list on the GPU beats scoring every class
only below about 12 to 18 % of the bank; on the CPU route it is cheaper at every share up to half the bank. The
first improvement on the previous class is cheap on the CPU route already, since it stops early, and gains
little from the GPU.

**What does not move.** Small stages (gathering the planes, compressing and correcting a half, expanding the
transformed volume, assigning the best pair, setting the accumulators) are as fast or faster on the CPU route;
they are a few percent of a pass in either mode.

## What it does not mean

The CPU route is the toy's, written after SIMPLE's loops in single precision; it is not SIMPLE, and no time on this
page is SIMPLE's. Where a flag marks a stage, the ratio beside it flatters the GPU by as much as the baseline is
weak. The table is for the M5 Ultra at the built-in sizes; a smaller machine gets the `small` sizes (box 64), which
change the shares. The ratio is capacity added to a number of processes and threads; the third table shows how it
moves when the same threads are cut differently. The insertion's batch entry over slabs and its slab rule were
SIMPLE's; SIMPLE's own insertion was not measured here. The workflows are stages, not a job: an iteration that chains
reprojection, matching, insertion and the solve would weigh them as a job does, and was not run.

The workflows: [`src/test/bench/mlxf_bench_workflow.f90`](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/bench/mlxf_bench_workflow.f90) and its
submodules; the summary: [`scripts/workflow_summary.py`](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/scripts/workflow_summary.py); FFTW, linked to the test
executable only: [`src/test/framework/mlxf_test_fftw.f90`](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/framework/mlxf_test_fftw.f90).
