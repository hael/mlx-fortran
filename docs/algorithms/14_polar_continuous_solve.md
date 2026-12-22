# 14. The polar continuous solve

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

After the discrete search, SIMPLE can refine a particle's pose without leaving the polar representation: it cuts a
central section out of the Cartesian reference at the trial orientation, resamples it on the particle's polar grid,
and compares the two as a sum over the samples. Three solves use it: the shift alone (two unknowns, at a fixed
rotation), the shift with the in-plane rotation (three), and the full view (five: two tilts, the in-plane rotation
and two shifts). SIMPLE runs the shift and joint solves with L-BFGS-B; on its fill's bench its damped Gauss-Newton
solver `lm` was 1.53 to 4.20 times slower there. The toys run all three solves with a bounded `lm` that takes one
particle through its whole solve on one thread; it stops on L-BFGS-B's tolerances, so its answers agree with
SIMPLE's to that stop and its costs do not. This page explains how the toys do the same solves on the host and on the GPU, how the GPU
route advances many solves in step, what the two routes measured, and what that says about where the GPU pays.
The code is the polar toys under [`src/test/toys/polar/`](https://github.com/hael/mlx-fortran/tree/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/toys/polar) and the benchmark
[`src/test/bench/mlxf_bench_polar_solve.f90`](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/bench/mlxf_bench_polar_solve.f90).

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
double precision on the host. A joint or view solve ends as SIMPLE's does: it is valid when its costs are finite,
its point inside the box and its cost not materially negative, and it improves on its seed only when the cost fell
materially and the solution is pinned neither to a bound of the box nor to the rim of the disk that bounds the
shift's increment (within a thousandth of the diameter, or beyond it); otherwise the seed's cell, shift and score
return bit for bit. A solution at the rim is thus a valid solve that did not improve, not an invalid one.

## The host route

The host route is plain Fortran, in double precision where it decides and in single where SIMPLE's is. One thread
carries one solve to its end; a team of threads carries many. The cut of a view evaluation (a 27-voxel gather for
every sample, three times) costs about 0.48 ms on one thread, the evaluation itself 0.45 ms, 0.65 ms with its matrix.
At box 160 on 30 threads the host solves about 190,000 shift, 11,000 joint and 1,160 view solves a second.

## The GPU route: the evaluations in a graph, the solves in step

The GPU cannot be given one solve at a time: a round is bound by launching a graph, not by the arithmetic. So the
route inverts the loop as the pose refinement does ([page 8](08_pose_refinement.md)). The host advances every active
solve of a batch to the point where it needs an evaluation; all those trial points go to the device in one round, in
tiles (a round is padded with its last entry, so that an entry's bits never depend on the round it rode in); the
device returns, for each entry, the series coefficients of the objective in float32; and the host finishes the
objective, the gradient, the matrix and the prior in double and answers every solve. A solve that has converged leaves
the batch and takes no further part.

On the device the rings of the references and the particles' own terms stay resident. A round does the cut on the
Cartesian bank, forms the products, makes the transforms in a batch and sums over the samples. The transforms are
complex even for real data: MLX's real transform on the GPU pairs two columns, which makes a column's bits depend on
its neighbour, and that breaks the repeatability the batch relies on.

A tile is one launch, and its size is a matter of time only: a solve's bits are the same at every tile (checked from
4 to 1,024 entries). Each solve and each form has its own, because a round has two costs that pull the other way. A
launch costs about the same however few entries ride in it, so a small tile wastes it; the arithmetic of a tile grows
with its entries, and past some size a tile costs more an entry than a smaller one (the view solve's cut gathers 27
voxels for every sample, three times, and its tile is the smallest of the three). The tiles are 64 for the shift
solve's graph form, 256 for its fused form, 32 for the joint solve, 16 for the view solve's graph form and 64 for its
fused form ("The tile, solve by solve").

## Two kernels, both kept

Two hand-written kernels were built, each only because the graph's pass left room for 1.30 times, and each kept
only if it made its workflow's pass 1.30 times faster at one process of thirty threads and at three processes of ten,
each form at its own tile:

- **The cut** (view solve): one threadgroup an entry, its threads over the samples of a section, the stencil of the
  pose kernel, and the three sections written. It makes the view workflow 3.3 times faster at three processes (11.74
  to 3.57 seconds a pass at box 160) and 2.7 times at one (16.4 to 5.99 s). An earlier measurement, with the graph
  form and the kernel both at a tile of 16, found 2.1 and 1.17 and removed the kernel; at its own tile of 64 the kernel
  is the faster by far, because a tile of 16 left it launch-bound and the graph form's gathers cost more an entry as the
  tile grows.
- **The shift evaluation** (shift solve): one threadgroup an entry, the graph's per-sample arithmetic with
  compensated sums per thread and a fixed order of summation. It makes the shift workflow 4.2 times faster at three
  processes (7.56 to 1.80 s) and 3.0 times at one (17.1 to 5.73 s). The joint solve has no fused form.

Both reproduced the graph form's accuracy. Both are bit-repeatable over rounds, tiles, batches and teams. The cut gives
the graph form's bits exactly; the shift evaluation's are not the graph form's, because its sums are compensated. Off
the GPU, or when MLX refuses the source, the tile runs the graph form.

## Where the time goes

A round of one tile is bound by launches for the shift solve and by the cut for the view solve; the host's own part is
under 0.2 % of the round at the graph tiles. At the graph tiles, one process, box 160: the shift round (64 entries)
takes 0.50 ms with nothing in it but products and sums, and 0.56 ms with its matrix. The joint round (32 entries)
takes 0.51 ms, and 37 % of it is the transforms; with the matrix 0.94 ms and 55 %. The view round (16 entries) takes
1.97 ms, and 86 % of that is the cut; the transforms are 18 % of it. The matrix costs the device 1.12 times the
evaluation in the shift solve, 1.85 times in the joint and 1.24 times in the view solve; the host's are 1.38, 1.13 and
1.44. That the joint matrix is dearer on the device follows from its per-sample terms, which need two more transforms in
every round where the host forms them once a solve. The fused forms: the shift's round (256 entries) takes 0.26 ms and
the matrix costs nothing measurable (0.97 times), and the view's (64 entries) 2.55 ms and 3.39 with the matrix (1.33).

An entry of a full tile costs 7.8 microseconds in the shift solve's graph form and 0.96 in its fused form, 16 in the
joint solve, 124 in the view solve's graph form and 39 in its fused form. One pass of 1,920 solves of the bench
fixture on 30 threads takes 0.14 s (graph) or 0.055 s (fused) for the shift solves, 0.42 s for the joint and 3.5 s
(graph) or 1.3 s (fused) for the view. A pass pads its last tile and every round to the tile: the entries evaluated over
the entries asked are 1.00 for the shift (graph), 1.07 (fused), 1.02 for the joint, 1.02 for the view's graph form and
1.09 for its fused form.

## The tile, solve by solve

Each pair was run at the tiles 4 to 512 on the workflow of its solve: box 160, three processes of ten threads, the GPU
route, two invocations, seconds a pass (the median; the tiles above the view's graph form's 64 were not run, its time
having doubled twice):

| Tile | 4 | 8 | 16 | 32 | 64 | 128 | 256 | 512 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Shift, graph | 70.6 | 37.7 | 21.4 | 10.5 | 7.90 | 8.03 | 14.1 | 24.3 |
| Shift, fused | 42.5 | 21.3 | 11.1 | 4.51 | 3.09 | 2.00 | 1.80 | 1.84 |
| Joint, graph | 6.49 | 4.26 | 1.94 | 0.973 | 0.960 | 1.22 | 1.95 | 3.34 |
| View, graph | 18.0 | 13.4 | 12.6 | 42.1 | 52.1 | - | - | - |
| View, fused | 18.9 | 9.85 | 6.09 | 3.83 | 3.56 | 4.00 | 4.65 | 6.70 |

(The cells from 4 to 16 and two at 64 were measured while another job of the machine's owner was running and are
slower than a quiet machine gives: a second run of the view's graph form at 16 and 8 took 11.8 and 11.9 s, and of the
shift's at 64 7.54 s.) The tile chosen is the smallest within 3 % of the fastest. The sweep was run at the size and
setting the workflows' table uses; at the small size, or on one process, a larger tile is faster for several pairs (the
joint solve at the small size takes 0.36 s at 256 and 0.88 s at its 32), so one constant does not serve every setting.
The graph forms of the shift and joint solves are 2.7 and 2.0 times faster at their tile than at 16, and the fused shift
evaluation 6 times.

## How it is judged

Each evaluation's terms are held to a double-precision oracle (the sections within 6e-7, the shift and view terms
within a few 1e-7 on the middle fixture), the solves to the oracle's own solve from the planted pose (1e-3 px,
1e-3 cells, 1e-4 rad, the objective within 1e-6 of its minimum), and the batch for its bits: a solve gives the same
bits in a round of 64, alone, on a team of one or four, in any invocation and at any tile; a round that crosses the
edge of a tile twice gives each entry the bits it has alone. The device's terms on three seeds are held at four times
the first seed's frozen values, the largest over the GPU and the CPU device of Apple silicon and of x86-64: MLX's CPU
sum is serial on x86-64 ([page 11](11_precision.md)), which leaves the middle fixture's shift terms within 1.6e-6
there, against 2.7e-7 on a Mac's two devices.

SIMPLE's interpolated objective is not the in-frame model: at its own minimum the two differ by 1.6e-6 to 5.3e-4 in
the objective, 8 to 2,600 times the float32 error, and the minimisers by up to 3e-2 px. The oracle's solves are
therefore taken from SIMPLE's own definition, and the in-frame minimiser is reported beside.

## What was measured

Three processes of ten threads, seconds a pass, CPU route and GPU route (box 160 for the bench size). The GPU route is
the graph form at its tile and, where a kernel exists, the fused form; the rows loaded by another job of the machine's
owner were run again, and the quiet run is shown:

| Workflow, size | CPU route | GPU, graph | CPU / graph | GPU, fused | CPU / fused |
| --- | --- | --- | --- | --- | --- |
| shift, small | 0.199 | 2.71 | 0.07 | 1.02 | 0.19 |
| shift, bench | 1.43 | 7.56 | 0.19 | 1.69 | 0.85 |
| joint, small | 0.250 | 0.916 | 0.27 | - | - |
| joint, bench | 0.924 | 1.01 | 0.91 | - | - |
| view, small | 0.971 | 4.27 | 0.23 | 1.13 | 0.86 |
| view, bench | 6.97 | 11.7 | 0.59 | 3.56 | 1.96 |

On a 30-core machine the host's threads are faster than the one GPU, which three processes share, in every row but
one. The graph form is slower than the host by 1.1 times (the joint solve at the bench size) to 14 times (the shift at
the small size). The fused forms narrow it: the shift evaluation to 1.2 times at the bench size, and the view's cut
puts the GPU 2.0 times ahead of the host at the bench size, the one row where it is. A shift solve is a few thousand
samples of arithmetic: the host does it in microseconds, and a tile of the device costs a quarter of a millisecond
however few entries ride in it. Of the three, the solve that gains most from the device is the one with the heaviest
evaluation, the view's, and the one whose evaluation is lightest, the shift's, gains least. On one process of thirty
threads the host's lead is larger (the graph rows are 2.3 to 30 times slower; the view's fused row at the bench size is
1.5 times faster than the host's second run, 1.1 times its first).

## What it means

The device route is correct, repeatable and bit-stable over batches and tiles, and both hand-written kernels are worth
their place once each is given its own tile. The tile is the largest single lever of the device route: it is a factor of
2 to 6 in a pass. The GPU does not pay for the shift and joint solves where a multicore CPU is at hand; it pays for the
view solve at the bench size, with the cut's kernel. What carries to SIMPLE's CPU route, whatever
the device does: the batch of solves in step with one evaluation round is a structure the host can use too (one thread a
solve is already that); the shifted row over all 364 rotations, which the alternating mode asks for, is 0.31 of a graph
shift evaluation's time on the device and 0.91 of a fused one's; and a view solve spends its evaluation on the cut.
The measured costs and the solver's counts are the numbers to choose a solver for each polar mode with.

## What it does not mean

The toys' CPU route is not SIMPLE's, and no time here is SIMPLE's. The tiles were chosen for the bench size with three
processes sharing the GPU; the small size and one process prefer a larger tile for several solves, and the table does not
claim the device's best in those settings. The table runs three processes of ten threads on one machine; the GPU's share
is the capacity left to three processes sharing it, and the rows of one process of thirty were run for the kernels'
verdicts and a check of the tile. The workflows are the solves, not a refinement iteration: no particle is set or
memoized in a pass. Both CUDA kernels passed the polar solve tests on Blackwell. The timings and tile
choices above describe the M5 Ultra.
