# 13. The CPU and the GPU, side by side

The pages before this one time each GPU kernel against the same computation written as MLX operations. This page
asks the question a user of SIMPLE asks: a job that runs today with a number of processes and threads on the CPU,
how much faster does it get when the same processes also have the GPU? It answers it for two of the toys'
workflows, run as SIMPLE runs them, once on the toy's own CPU route and once with the GPU, in the same setting. The
command is [`scripts/run_workflow.sh`](../../scripts/run_workflow.sh); the README says how to run it on your own
machine.

## What is compared

Each workflow is a toy's calls in SIMPLE's order, with SIMPLE's split of the work among processes:

- **`insert`** reconstructs a part's share of 6,000 particle planes at box 160 into its two halves of the Fourier
  volume ([page 7](07_projection_and_insertion.md)): per half the planes gathered in batches of 500, the
  insertion, the compression of the stored half and its density correction.
- **`match`** fills the dense table of a part's share of 6,000 particles against 2,500 references per half
  ([page 6](06_polar_matching.md)): the particles set and memoized, the table filled (every pair's posterior draw
  over 364 in-plane rotations, shells 2 to 62), and each particle's best pair taken.

The **CPU route** is plain Fortran in single precision under OpenMP, written after SIMPLE's loops: the insertion
adds a batch of planes in SIMPLE's order with each thread owning slabs of the volume
([page 7](07_projection_and_insertion.md)), the table is SIMPLE's block kernel, one block of particles
per thread, with FFTW's inverse transforms of a particle's tile of rows. It makes no MLX array (its record would be
refused). The **GPU route** is the toys' kept forms: the deterministic pull for the insertion, which gives the CPU
route's bits; the fused tail for the table, whose rows agree with the CPU route's within the two routes' bounds.

Both runs use the same `nparts` processes of `nthr` threads, here 3 of 10 on a 30-core M5 Ultra, gated on one go
file so that the processes work at once. The GPU run adds the one GPU, shared by the three processes. A number on
this page is therefore capacity added to that CPU allocation, not the GPU alone against all the cores.

## How it is measured

A process makes its data, runs a warm pass, waits for the go file, then runs nine timed passes and one profile
pass in which every stage ends evaluated, so that each stage's seconds are its own. A mode's time is the seconds
from the first process's go to the last process's end of its timed passes, over the passes. Each mode runs twice,
interleaved, CPU, GPU, CPU, GPU. The scripts start immediately and record load before and after; the user controls
the machine's state. The measurements reported here used an idle machine with a one-minute load at most 2.0.
The two runs of a mode differed by at most 1.6 % here, under the 2.3 % that would call for a third, except the
GPU's runs of `insert` at box 160 (2.4 %), for which a third was run; its time is the median of the three. A stage's
seconds are the slowest process's in the profile pass. Every process writes its record in SIMPLE's benchmark
report layout.

A baseline is shown not to be a strawman by two flags. *Weak scaling*: with one process, ten threads make the stage
less than six times faster than one thread. *Slow baseline*: the stage's thread-seconds per unit of work exceed
three times a cost recorded elsewhere (for the insertion, 5.7 Mflop per plane copy at 1.9 GFLOP/s per thread; for
the table, 5 thread-microseconds per pair). A stage that is the toy's own work rather than SIMPLE's carries a third
flag.

## What the M5 Ultra measured

Box 160, 3 processes of 10 threads, seconds per pass:

| Workflow, stage | CPU route | With the GPU | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| `insert`: gathering the planes | 0.0078 | 0.0106 | 0.73 | weak scaling (not threaded) |
| `insert`: inserting them | 0.200 | 0.282 | 0.71 | weak scaling (5.4 times, see below) |
| `insert`: compression, correction | 0.018 | 0.039 | 0.47 | weak scaling (not threaded) |
| **`insert`, the whole pass** | **0.228** | **0.325** | **0.70** | |
| `match`: memoizing the particles | 1.040 | 1.032 | 1.0 | the toy's own transform |
| `match`: filling the table | 6.898 | 0.265 | 26 | |
| **`match`, the whole pass** | **7.973** | **1.415** | **5.6** | |
| `match`, the pass without the memoization | 6.933 | 0.383 | 18 | |

At the `small` sizes, for a 16 GB Mac (box 64; `insert` 12,000 planes, `match` 18,000 particles against 1,000
references per half on rings of 144 rotations, shells 2 to 25), measured on the same machine and setting:

| Workflow | CPU route | With the GPU | CPU / GPU |
| --- | --- | --- | --- |
| `insert`, the whole pass | 0.128 | 0.285 | 0.45 |
| `match`, the whole pass | 1.643 | 0.354 | 4.6 |
| `match`, the pass without the memoization | 1.442 | 0.158 | 9.1 |

At box 64 the three processes' CPU threads insert 95,000 plane copies a second against the shared GPU's 43,000, so
the CPU route leads by more than at box 160; the
table is smaller, so its fill gains less (9 times) and the toy's memoization weighs more. The GPU's runs of `match`
there differed by 2.4 %, so a third was run; the time is the median of the three. The rows of `match` on this page
were measured before the insertion's CPU route was threaded over the batch, and were not measured again.

## What it means

**The table fill gains most, against a sound baseline.** Filling the dense table is 26 times faster with the GPU at
three processes, 33 times at one. The CPU route there is not weak: ten threads make it 9.9 times faster than one,
and it costs 12 to 14 thread-microseconds per pair, under the 15 of three times the recorded cost. FFTW makes its
inverse transforms 2.9 times faster than the direct sum the toy used before.

**The whole match pass gains less, because of the toy, not of SIMPLE.** The toy memoizes its particles by a direct
transform in double precision on the host, in both modes; it takes a second a pass, three quarters of the GPU's
pass. SIMPLE memoizes with FFTW plans, so the ratio a SIMPLE user can expect lies between the whole pass's 5.6 and
the 18 of the pass without that stage, nearer the second. The GPU's pass also memoizes its particles again each
time, as SIMPLE does each iteration; the fill that follows then rebuilds the device's particle inputs, which costs
it about 5 % of the table benchmark's rate.

**The insertion does not gain from the GPU in this setting, once the CPU route keeps its threads busy.** The first
measurement of this workflow gave the GPU 7.4 times, against a CPU route that was SIMPLE's loop with a parallel
region per plane copy: its team made it no faster than one thread (2.39 s a pass for three processes of ten
threads; one process inserted its 6,000 planes in 2.72 s with one thread and in 2.93 s with ten). The CPU route now
inserts a batch by slabs of the volume, one owner each, to the same bits ([page 7](07_projection_and_insertion.md)).
One process of ten threads then inserts the 6,000 planes in 0.49 s, 5.4 times faster than one thread of the plane
by plane loop (the weak scaling flag asks for 6; against the slab loop's own one thread it is 9.1 times), and the
cost per plane copy fell from 11.8 to 1.0 thread-milliseconds, under the recorded cost's limit of 9. Three
processes of ten threads insert 26,900 plane copies a second on the CPU route; the one GPU they share inserts
19,400, the reconstructor benchmark's speed, so the pass is 1.4 times faster without the GPU (0.228 s against
0.325 s). A process that has the GPU to itself was measured at 14,800 plane copies a second with the first
measurement, against 11,400 for its ten threads now: there the GPU still leads, by 1.3 times. The two routes give
the same sum bit for bit, so which one inserts is a question of speed alone.

**What does not move.** Small stages (gathering the planes, compressing and correcting a half, assigning the best
pair) are as fast or faster on the CPU route; they are a few percent of a pass in either mode.

## What it does not mean

The CPU route is the toy's, written after SIMPLE's loops in single precision; it is not SIMPLE, and no time on this
page is SIMPLE's. The table is for the M5 Ultra at the built-in sizes; a smaller machine gets the `small` sizes
(box 64), which change the shares. The ratio is capacity added to three processes of ten threads; with more
processes sharing one GPU, or fewer, it changes. The insertion's batch loop over slabs is the toy's: SIMPLE inserts
plane by plane, and its insertion was not measured. Reprojection, pose refinement and the PCG reconstruction have no
CPU route in the toys yet, so they are not here.

The workflows: [`src/test/bench/mlxf_bench_workflow.f90`](../../src/test/bench/mlxf_bench_workflow.f90) and its
submodules; the summary: [`scripts/workflow_summary.py`](../../scripts/workflow_summary.py); FFTW, linked to the test
executable only: [`src/test/framework/mlxf_test_fftw.f90`](../../src/test/framework/mlxf_test_fftw.f90).
