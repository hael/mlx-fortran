# 14. The polar continuous solve

After the discrete search, SIMPLE can refine a particle's pose without leaving the polar representation: it cuts a
central section out of the Cartesian reference at the trial orientation, resamples it on the particle's polar grid,
and compares the two as a sum over the samples. Three solves use it: the shift alone (two unknowns, at a fixed
rotation), the shift with the in-plane rotation (three), and the full view (five: two tilts, the in-plane rotation
and two shifts). SIMPLE runs each with a damped Gauss-Newton solver (`lm`) that takes one particle through its whole
solve on one thread. This page explains how the toys do the same solves on the host and on the GPU, how the GPU
route advances many solves in step, what the two routes measured, and what that says about where the GPU pays.
The code is the polar toys under [`src/test/toys/polar/`](../../src/test/toys/polar/) and the benchmark
[`src/test/bench/mlxf_bench_polar_solve.f90`](../../src/test/bench/mlxf_bench_polar_solve.f90).

## What one evaluation computes

For a trial pose the section's samples are the reference's values on the particle's polar grid: 182 angles by the
shells of the band at the bench size. The objective is the Euclidean distance between the particle's ring and the
reference's, each weighted by the CTF, with the shift entering as a phase. The shift is expanded in the angular
harmonics of the ring, so that for a given section one inverse transform per ring gives the objective, and its two
derivatives with respect to the shift, over all 364 in-plane rotations at once. A joint or view solve adds the
derivatives of the section itself: the two tilt derivatives are two more sections cut at the same time, and the
frame that turns the Cartesian gradient into the polar one is applied after the cut.

Every evaluation returns the objective, its gradient and, when the solver asks for it, the matrix of the damped
Gauss-Newton step. The solver, the bounds, the prior on the shift and every decision of the iteration stay in
double precision on the host.

## The host route

The host route is plain Fortran, in double precision where it decides and in single where SIMPLE's is. One thread
carries one solve to its end; a team of threads carries many. The cut of a view evaluation (a 27-voxel gather for
every sample, three times) costs about 0.48 ms on one thread, the evaluation itself 0.45 ms, 0.65 ms with its matrix.
At box 160 on 30 threads the host solves about 190,000 shift, 11,000 joint and 1,160 view solves a second.

## The GPU route: the evaluations in a graph, the solves in step

The GPU cannot be given one solve at a time: a round is bound by launching a graph, not by the arithmetic. So the
route inverts the loop as the pose refinement does ([page 8](08_pose_refinement.md)). The host advances every active
solve of a batch to the point where it needs an evaluation; all those trial points go to the device in one round, in
tiles of 16 entries (a round is padded with its last entry, so that an entry's bits never depend on the round it
rode in); the device returns, for each entry, the series coefficients of the objective in float32; and the host
finishes the objective, the gradient, the matrix and the prior in double and answers every solve. A solve that has
converged leaves the batch and takes no further part.

On the device the rings of the references and the particles' own terms stay resident. A round does the cut on the
Cartesian bank, forms the products, makes the transforms in a batch and sums over the samples. The transforms are
complex even for real data: MLX's real transform on the GPU pairs two columns, which makes a column's bits depend on
its neighbour, and that breaks the repeatability the batch relies on. The tile of 16 entries was chosen by sweeping
1 to 256 on the view solve, whose tile's time grows faster than its entries above 16 (the cut's gathers), and the
three solves share it. It is not the best tile of the other two: see "The tile, solve by solve" below.

## Two kernels, one kept

Two hand-written kernels were built, each only because the graph's pass left room for 1.30 times, and each kept
only if it made its workflow's pass 1.30 times faster at one process of thirty threads and at three processes of ten:

- **The cut** (view solve): one threadgroup an entry, its threads over the samples of a section, the stencil of the
  pose kernel, and the three sections written. At three processes it makes the view workflow 2.14 times faster; at
  one process 1.17 times. It missed the rule and was deleted: with thirty host threads carrying the solves, the cut is
  a smaller share of the pass.
- **The shift evaluation** (shift solve): one threadgroup an entry, the graph's per-sample arithmetic with
  compensated sums per thread and a fixed order of summation. It makes the shift workflow 1.69 times faster at three
  processes and 1.57 times at one, and it is kept. The joint solve has no fused form.

Both reproduced the graph form's accuracy. The kept kernel is bit-repeatable over rounds, tiles, batches and teams;
its bits are not the graph form's, because its sums are compensated. Off the GPU, or when MLX refuses the source, the
tile runs the graph form.

## Where the time goes

A round of one tile of 16 is bound by launches: the host's own part is under 0.2 % of it. The shift round takes 0.33
ms with nothing in it but products and sums. The joint round takes 0.38 ms, and a half of it is the transforms (0.68
when its matrix is on). The view round takes 2.0 ms, and 86 % of that is the cut; the transforms are 19 % of it. The
matrix costs the device 1.09 times the evaluation in the shift solve, 1.96 times in the joint and 1.24 times in the
view solve; the host's are 1.38, 1.13 and 1.44. That the joint matrix is dearer on the device follows from its
per-sample terms, which need two more transforms in every round where the host forms them once a solve.

## The tile, solve by solve

The tile was swept again when the result was checked, for the shift and the joint solve, whose rounds have no cut.
One pass of 1,920 solves at box 160 on the GPU, one invocation each:

| Tile | 16 | 64 | 256 | 1024 |
| --- | --- | --- | --- | --- |
| Shift pass (s) | 0.260 | 0.129 | 0.103 | 0.130 |
| Joint pass (s) | 0.646 | 0.323 | 0.318 | 0.492 |
| Shift, one entry of a full tile (us) | 21 | 8.1 | 5.2 | 5.8 |
| Joint, one entry of a full tile (us) | 25 | 13 | 11 | 10 |

A shift tile of 64 costs little more than one of 16 (0.56 against 0.48 ms), so at 16 the shift round is mostly
launches; at 256 it is arithmetic, 5 microseconds an entry. With a tile of 256 the device's shift pass is 2.5 times faster and its
joint pass 2.0 times faster than in the table below, which was measured with 16 for all three. On one process of
thirty threads the host then still solves ten times as many shift solves a second as the device (192,000 against
18,700) and 1.8 times as many joint solves (11,000 against 6,000). The workflows' table and the two kernels' verdicts
have not been measured again with a tile per solve.

## How it is judged

Each evaluation's terms are held to a double-precision oracle (the sections within 6e-7, the shift and view terms
within a few 1e-7 on the middle fixture), the solves to the oracle's own solve from the planted pose (1e-3 px,
1e-3 cells, 1e-4 rad, the objective within 1e-6 of its minimum), and the batch for its bits: a solve gives the same
bits in a round of 64, alone, on a team of one or four, and in any invocation. The device's terms on three seeds are
held at four times the first seed's frozen values.

SIMPLE's interpolated objective is not the in-frame model: at its own minimum the two differ by 1.6e-6 to 5.3e-4 in
the objective, 8 to 2,600 times the float32 error, and the minimisers by up to 3e-2 px. The oracle's solves are
therefore taken from SIMPLE's own definition, and the in-frame minimiser is reported beside.

## What was measured

Three processes of ten threads, the graph form, seconds a pass, CPU route and GPU route (box 160 for the bench size):

| Workflow, size | CPU route | GPU route | CPU / GPU |
| --- | --- | --- | --- |
| shift, small | 0.188 | 6.74 | 0.03 |
| shift, bench | 1.44 | 13.5 | 0.11 |
| joint, small | 0.250 | 1.56 | 0.16 |
| joint, bench | 0.921 | 1.54 | 0.60 |
| view, small | 0.940 | 3.91 | 0.24 |
| view, bench | 6.98 | 11.7 | 0.59 |

On a 30-core machine the host's threads are faster than the one GPU, which three processes share, at every row,
by 1.7 times (joint and view at the bench size) to 33 times (shift at the small size). A shift solve is a few
thousand samples of arithmetic: the host does it in microseconds, and a tile of the device costs a third of a
millisecond however few entries ride in it. Of the three, the solve that gains most from the device is the one
with the heaviest evaluation, the view's, and the one whose evaluation is lightest, the shift's, gains least.
The shift and joint rows are those of a tile of 16; a tile of 256 would take a factor of about 2.5 and 2.0 off their
GPU column (the section above), which leaves the host faster for the shift solve and brings the joint solve at
box 160 near parity.

## What it means

The device route is correct, repeatable and bit-stable over batches, and a hand-written kernel is worth its
place only for the shift evaluation. The GPU does not pay for these three solves where a multicore CPU is at hand;
it pays where the CPU is not, and for the view solve it is the cut and the launches, not the transforms, that
decide. What carries to SIMPLE's CPU route, whatever the device does: the batch of solves in step with one
evaluation round is a structure the host can use too (one thread a solve is already that); the shifted row over all 364
rotations, which the alternating mode asks for, is half (0.51) of a shift evaluation's time on the device, and a view
solve spends its evaluation on the cut.
The measured costs and the solver's counts are the numbers to choose a solver for each polar mode with.

## What it does not mean

The toys' CPU route is not SIMPLE's, and no time here is SIMPLE's. The table was measured with one tile size, the
view solve's, for the three solves; the shift and joint rows and the kernels' verdicts are not the device's best.
The cut's kernel in particular was judged with the graph form's tile, though its cost grows with the entries and
not faster. The table runs three processes of ten threads
on one machine; the GPU's share is the capacity left to three processes sharing it, and the rows of one process of
thirty and six of five were run for the kernels' verdicts only. The workflows are the solves, not a refinement
iteration: no particle is set or memoized in a pass. The CUDA source of the kept kernel was written and checked by
the rule on contraction but has not been run.
