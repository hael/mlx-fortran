# 7. Projection and insertion in 3D Fourier space

A 2D projection of a 3D map is, by the central-section theorem, a central plane of the map's 3D Fourier
transform. SIMPLE makes its reference projections by sampling such planes (a gather), and builds its
reconstruction by adding particle planes back into a Fourier volume (a scatter, the gather's adjoint). The
gather has no write conflicts and maps naturally onto one thread per output; the scatter's whole difficulty is
that many planes write the same voxels. This page gives both: the gather, and the deterministic scatter that
reproduces SIMPLE's own sum bit for bit. The gather is the toy `projector` under
[`src/test/toys/projector/`](../../src/test/toys/projector/); the scatter is the gridding `reconstructor` with its
driver `calc_3Drec` under [`src/test/toys/recon/`](../../src/test/toys/recon/), timed by
[`src/test/bench/mlxf_bench_reconstructor.f90`](../../src/test/bench/mlxf_bench_reconstructor.f90); the first probe
of the scatter is [`src/test/bench/mlxf_bench_insert_probe.f90`](../../src/test/bench/mlxf_bench_insert_probe.f90).

## What the projection computes

The map of box N is padded to M = 2N, transformed (`mlx_rfftn`, a Hermitian half of (M/2 + 1, M, M) values,
scaled by 1/M³), and expanded on the device into the full cube SIMPLE reads: side E = M + 5, every logical
index from −(M/2 + 2) to M/2 + 2, the missing half filled by the conjugates of the Friedel mates, so that a
sample near any edge reads without a wrap or a branch.

Each output sample of a reference projection is indexed by a direction (a rotation R), a shell and an angle,
that is a polar point (h, k) of the plane. Its position in the cube is the padding factor times
h R(1, :) + k R(2, :). The sample reads the 27 voxels around it, three per axis from the base
`sign(t) floor(|t| + 0.5) − 1`, through a separable Kaiser-Bessel window of half-width 1.5, evaluated by a
15-term polynomial and normalised along each axis by its sum; the 27 weighted values are summed and multiplied
by the cube of the padding factor. About 480 flop and 27 reads a sample. No two outputs share a destination.

The output, followed by ring transforms, is the reference operand of the polar matching
([page 6](06_polar_matching.md)).

## How it is laid out on the GPU

**Two forms of the gather.**

- *The graph form* computes, for a tile of directions, every sample's 27 positions and weights as arrays, reads
  the values with one `mlx_take`, and sums. It is the reference and the CPU path.
- *The fused form* is one Metal kernel with **one thread per sample** (a polar point of one direction): it
  computes its own coordinates and weights, reads the 27 voxels and writes one complex value. There is nothing
  to synchronise and no reduction across threads.

**Two routes into polar matching.** On the host route the projected bank comes back to the host and enters the
calculator section by section, in double precision, as SIMPLE's does. On the device route the bank, its ring
transforms (float32 FFTs) and the resident reference tiles are made on the device and never leave it.

**What stays on the host:** the two real half-maps, the padded cube while it is staged for the transform, and
the window's 15 coefficients, computed in double precision and rounded once. The host waits for the transform,
for the expanded cube, for the projected bank and, on the device route, for the memos.

## What was measured

At SIMPLE's sizes: box 160 padded to 320, 182 angular bins, 61 shells, 2,500 directions, both halves of one
state, from the two host volumes to both banks evaluated on the device (SIMPLE's per-half loop of `new`,
`set_rmat`, `pad_fft`, `expand_cmat`, the projection, `kill`). Each form at its own configuration, frozen before
the verdict (graph: 64 directions a tile; fused: all 2,500 directions, 64 threads a group).

| Measure | Graph | Fused | Ratio |
| --- | --- | --- | --- |
| One process, the driver's median pass (two invocations) | 0.9765, 0.9652 s | 0.0397, 0.0395 s | 24.6, 24.4 |
| One process, go to the last exit | 5.437, 5.383 s | 1.620, 1.619 s | 3.36, 3.32 |
| Three processes, go to the last exit | 10.700, 12.696 s | 2.031, 2.014 s | 5.27, 6.30 |
| Six processes, go to the last exit | 21.061 s | 2.690 s | 7.83 |

In the fused driver the projection of 55.5 million samples takes 0.006 s; the pad and transform (0.019 s) and the
expansion (0.0095 s) are 73 % of the pass. The graph form's projection alone is 0.92 s. The times from go to the
last exit also hold the checksums the benchmark takes of every pass (5,000 copies of one section each), which
dominate the fused form's window, so the ratio of passes is the one that measures the projection.

**The device route** takes the chain from the evaluated banks to the reference tiles from 1.05 s to 0.03 s (32.5
and 35.1 times): the host route's 4.06e10 double-precision multiply-adds of the ring transforms become float32
FFTs on the device. The two routes' dense scores differ by at most 1.9e-7 of a row's largest distance.

**Memory,** one process: MLX's peak 1.94e9 bytes (fused) and 2.00e9 bytes (graph) for the reprojection; the
expanded cube is 274,625,000 bytes. To the reference tiles and a dense score, the process's peak footprint is
9.36e9 bytes on the host route and 12.69e9 bytes on the device route, of which 11.3e9 bytes is MLX's buffer cache.

**Against a CPU route.** The preparation of a state's references by the toy's own threaded CPU code (FFTW's
transform, the expansion and the gather on the host) and with the GPU, in the same processes and threads, is the
workflow `reproject` of [page 13](13_cpu_and_gpu.md).

## How it is judged

Against the double-precision projection oracle, by a sample's error over the sum of the moduli of its 27 terms:
the scale the sample's own rounding works at.

- On the small fixtures (a two-blob phantom on 6³ padded to 12³, a seeded cube, edge and boundary queries):
  1.503e-6, frozen on the calibration seed; the judged seeds at most 6.5e-7 against twice that number.
- At SIMPLE's sizes: 1.45e-5, judged seeds at most 1.35e-5. The larger error is the float32 coordinates: near
  124 their unit in the last place is 7.6e-6. The oracle here reads the device's own transform, so the number
  measures the gather, not the FFT.
- Through the polar dense score: 3.75e-7 (host route) and 4.17e-7 (device route) of a row's largest distance.
- The two forms differ by at most 4.8e-7 of a sample's terms. Every form, route and tile shape is bit for bit
  repeatable, and different tile shapes of one form give the same bits.

Nineteen planted defects (ten in the graph form, seven in the kernel's source, an exchange of the parities and a
bank that changes between passes) each fail the named check.

## Insertion: what it computes

Insertion is the adjoint of the projection, with weights. Each Fourier component (h, k) of each particle plane,
for every inserted pose and symmetry copy (a *plane copy*), adds a complex value (the CTF times the data) to a
numerator grid and a real weight (the CTF squared) to a density grid, at the 27 voxels around its rotated
position, each scaled by the product of three window weights. That is 81 float accumulations per sample, about
550 flop of which 58 % is the window's weights. Planes in different orientations overlap everywhere, most of all
at low frequency. SIMPLE inserts in batches of 500 planes, one state and one half at a time, and hands each half's
grids on in a packed Hermitian half.

SIMPLE's CPU code avoids races by colouring: it walks a plane's h lines in six colours (lines of one colour are six
apart, and a voxel hears from at most six consecutive lines), so two threads never add to one voxel, and for each
voxel the order of its additions is fixed: symmetry copy, then the colour of h, then k ascending. Its result is
identical at any thread count. SIMPLE also holds a GPU offload of this step that updates shared voxels unprotected.

## The probe of the protected update

Before choosing a deterministic form, a probe measured the simplest protected one: one thread per (pixel, plane)
with 81 atomic float32 additions per pixel, at n = 160, two batches of 500 planes, 2.84e8 deposits.

- **Speed.** 0.037 s per batch of 500 planes with seeded orientations. Plain, unprotected read-modify-write
  additions take 0.0042 s and lose 59 % of the density's mass (98 % with all planes in one orientation): the
  protection is not optional.
- **Accuracy.** Against the gridding oracle the atomic kernel is 1.07e-4 of a voxel's terms off (8.1e-5 with one
  orientation). The same deposits computed in double precision from the same float32 coordinates are 1.09e-4 and
  8.1e-5 off. So the error is not the additions: it is the rounding of h R(1, a) + k R(2, a) near 80, which moves
  the window's edge weights. Every form computed on float32 coordinates shares that floor
  ([page 11](11_precision.md)).
- **The additions themselves** are accurate (one million atomic additions of 0.1 sum within 3.5e-6 of the exact
  value), but their order changes from run to run: two runs differ by at most 2.4e-6, and their bits differ in
  49 % of the voxels (1.8 % with one orientation) ([page 12](12_determinism.md)).

The insertion therefore needed a deterministic form, with the atomic kernel as its speed reference.

## Three routes of one class

The `reconstructor` has three ways to insert, chosen by device:

- **The host route**, SIMPLE's loop in miniature: single precision, SIMPLE's colours under OpenMP, every
  `a·b + c` (the coordinate, the window's polynomial, each accumulation) written as one fused multiply-add so that
  its bits do not depend on the compiler's choices. It is the float32 comparator in SIMPLE's order, and the CPU
  side of the comparison on [page 13](13_cpu_and_gpu.md). A batch of planes is inserted by slabs, described
  below, to the same bits at any team size.
- **The graph form**, the reference and the CPU device's route: for a tile of plane copies, each pixel's data,
  coordinates, bases and normalised weights as arrays, the 27 terms per pixel, and `mlx_scatter_add` at their
  voxels.
- **The pull**, the GPU's form, kept: below.

## The host route's batch: slabs with one owner

The colours keep SIMPLE's loop free of races inside one plane, so its threads share one plane's lines: a parallel
region per plane copy and six short work-sharing loops inside it. On the M5 Ultra that team gave nothing: one
process inserted 6,000 planes at box 160 in 2.74 s with one thread and in 2.89 s with ten.

The batch entry, SIMPLE's `insert_planes_batch`, therefore threads across the batch. The volume is cut along its
second or third index into `min(n/3, 2 t)` slabs of equal thickness (n the layers of that index, t the team), and
each slab has one owner. The index is chosen per batch from the planes' normals: a plane's samples spread along the
index its normal points least along, so the rule estimates, for each index, the share of a plane the heaviest slab
holds, and takes the index where that share is smaller (the third on a tie). An owner walks the whole batch in
SIMPLE's order, plane, symmetry copy, colour of h, h, then k ascending, and adds only the terms that land in its
slab. A sample's coordinate along the cut index is linear in k, so the owner first cuts each line down to the k
that can reach its slab, then tests each remaining sample exactly, and computes the window's weights only for
those. Nothing is stored per sample. Every voxel belongs to one slab, so it receives its additions from one thread
in the order of the plane by plane loop: the bits are that loop's at one thread, at any team size. The tests hold
it to them with 1, 2, 3, 4, 10 and 30 threads, in both halves and in several batch splits, with the worker forced
on both indices and on unequal layouts, on near-top views, side views and batches the rule cannot balance, and at
box 64 and 160 of the workflow; walking the batch in reverse, planted, fails them.

A sample near a slab's face is prepared by both neighbours, so slabs pay only when each thread has enough planes to
itself. A team of fewer than two threads keeps the plane by plane loop, and so does a batch whose heaviest slab
would hold more than 1.5 times a thread's share of it. At the workflows' sizes, where the orientations are uniform,
every batch takes slabs at 8 and 10 threads (16 and 20 slabs), and at 30 threads it takes 55 slabs at box 160 and
the plane by plane loop at box 64. With 3 processes of 10 threads, the CPU route inserts a part's share of the
6,000 planes at box 160 in 0.256 s a pass, and one process of 30 threads the whole batch in 0.313 s
([page 13](13_cpu_and_gpu.md)). Storing each sample's weights in a pre-pass, as the pull below does on the GPU,
was slower than computing them again in a standalone trial of this loop on a Linux workstation, at every thread
count.

`insert_plane_oversamp`, the entry that inserts one plane, keeps SIMPLE's loop. SIMPLE has the same batch entry and
slab rule; its insertion was not measured here.

## The pull with its stencil pre-pass

The pull inverts the scatter: instead of each sample pushing into 27 voxels, each voxel pulls the terms that reach
it, adds them itself in SIMPLE's order, and is written once. Two kernels per batch:

1. **The stencil pre-pass**, one thread per pixel of the (2·nyq + 1) × 2·nyq square and plane copy (threadgroups of
   32 × 8 × 1), computes what the host route computes for that pixel: the coordinate as `fma(k, r2, h·r1)`, the
   base `round(loc) − 1` (half away from zero, as Fortran's `nint`), the window's polynomial with every `a·b + c` one
   rounding, the weights normalised through a correctly rounded reciprocal. It writes the 3 bases and 9 weights per
   pixel and copy. Computing the stencil once per pixel, instead of once per voxel that reads it, is what makes the
   pull fast.
2. **The pull**, one thread per voxel of the lattice, launched over the lattice's own extents with tiles of
   8 × 8 × 8 threads (512) as threadgroups. Each thread starts a register from the stored value and walks the batch's
   plane copies in order: first a test of the copy's slab against its tile's centre (taken alike by the whole
   tile, so nothing diverges), then against its own voxel, then the 6 × 6 pixels whose window can reach it, in
   SIMPLE's order (the colour of h, then k ascending), reading each pixel's bases and weights from the pre-pass
   and adding a term with one rounding. No threadgroup memory, no barrier, no atomics.

Sizes that change per batch (the number of plane copies, the tile's extents) are an int32 input; only the box is a
template constant, so one pair of kernel objects serves batches of 500, 250, 3 and 1 copies. A batch reads the
stored grids and writes new ones, so two batches add in the order of one batch of all their planes. The host packs
the next batch while the GPU inserts the current one.

**What stays on the host:** the planes, packed as SIMPLE packs them; the composite rotation of each copy (the
particle's rotation times the symmetry operator, in double precision, rounded once); the window's coefficients;
the waits, once per batch and once at the end of a half. Per half the device holds the two grids (28.1e6 bytes at
n = 160) and the kernel objects, and hands back the packed numerator and density.

## SIMPLE's sum, bit for bit

The pull equals the host route bit for bit: 0 of 6,174 voxels apart at n = 16 and 0 of 2,341,350 at n = 160, on
every fixture and seed. Repeatability alone was asked; identity came from two choices. Every `a·b + c` is pinned to
one rounding on both sides (an explicit `fma` in the kernel, Fortran's `ieee_fma` on the host, a correctly rounded
division in the kernel), so the terms are the same float32 numbers. And the terms are added in the same order. A
probe of a million coordinates confirmed the first premise: the kernel's explicit `fma` and the host's `ieee_fma`
agreed on all of them, MLX's Metal compilation honouring an explicit `fma` and never contracting a plain `a·b + c`
on its own (which differs from the fused form in 31 % of them).

So a GPU insertion can take the CPU route's bits as its acceptance test, and an integration in SIMPLE can do the
same. One planted defect shows what that identity guards that no other check sees: with the colour order reversed,
every accuracy check and the batch-split identity still pass, and only the identity with the host route moves (up
to 2,318 of 6,174 voxels).

## What was measured

One half of `calc_3Drec` at n = 160 (1,000 seeded planes in two batches of 500), median of 6 of 9 passes after 3
dropped, one process; two invocations:

| Form | seconds per batch of 500 | plane copies per second |
| --- | --- | --- |
| the pull with its pre-pass, GPU | 0.0367, 0.0369 (the insertion itself 0.0258, 0.0261) | 13,644, 13,538 |
| graph form, GPU | 0.432, 0.475 | 1,158, 1,052 |
| graph form, CPU device | 6.540, 6.727 | 76.5, 74.3 |
| the atomic kernel, GPU, the same session | 0.0375 | |
| an insertion that does nothing (the batch uploaded) | 0.0117, 0.0115 | |

The deterministic insertion is faster than the atomic one: its insertion takes 0.69 and 0.70 times the atomic
kernel's seconds of the same session. The estimates made before it was built did not hold in either direction:
extrapolated from small sizes the pull should have been 1.66 times slower, and a count of its arithmetic had
suggested 27 times (plain) to 3.5 times (with pre-pass and lists). The plain pull without the pre-pass measured 1.04
to 1.09 times the atomic kernel.

At several processes (10 and 5 threads each): 13,600 to 13,700 plane copies a second at one process, 21,600 to
22,600 summed at three and 23,000 to 27,600 at six, the GPU's share saturating; each process's footprint 4.2e9 to
4.4e9 bytes, MLX's peak 8.3e8 bytes. SIMPLE's own cost at this size has not been measured: a count from its
arithmetic gives about 0.05 s per batch on 30 threads at perfect scaling, an estimate only.

**What was tried and lost,** each against the form kept so far, at the 30 % rule:

| Variant | Kept form over the variant, two invocations | Verdict |
| --- | --- | --- |
| the pre-pass against the plain pull, one process | 1.339, 1.338 | kept |
| the same, three processes (time to the last exit) | 1.48, 1.52 | kept |
| tile lists made on the host (the copies whose slab meets each tile), with the pre-pass | 0.93, 0.92 | lost |
| tiles of 4 × 8 × 8, with the pre-pass | 1.13, 1.09 | lost |
| tiles of 4 × 4 × 4, with the pre-pass | 1.19, 1.21 | lost |
| a plain wait at each submission instead of an asynchronous one | 0.0418 and 0.0420 s a batch against 0.0367 and 0.0369 s | lost |

Every variant gave the pull's bits. The pull remakes its two kernel objects for every half; that construction is
2.6 % of a half, and with the objects' first evaluations an estimated 7 to 8 %.

## How it is judged

Every form is judged twice against double precision: against the gridding oracle, and against a double-precision
reference that deposits from the form's own float32 coordinates, which separates the arithmetic from the coordinate
floor. The errors sit at the float32 floor of the window's edge: the largest are in voxels at the lattice's outer
edge, all of whose terms come from taps at the window's edge, where one unit of a coordinate moves a weight about 14
times as much, on each of three axes. The ceilings, fixed in advance for each check, were set where float32 can
reach at that edge: 2e-5 of a voxel's terms against the oracle on the small fixtures (n = 8 and 16), for the packed
half and the corrected volume, and at n = 160 with seeded planes against the reference on the form's coordinates;
1e-5 for the small fixtures against that reference; 1e-4 with all planes in one orientation; 1e-5 for the adjoint
identity. Four of these ceilings were first guessed lower (1e-5, and 2e-6 for the small fixtures against the
form's coordinates), under twice what float32 gives at the edge, and were raised to the values above; the
one-orientation and adjoint ceilings stand as first set.

The tolerances were frozen on the calibration seed and the judged seeds held to twice them. At n = 160 the pull
measured, on its three seeds, 1.93e-6 to 2.29e-6 for the numerator and 2.62e-6 to 5.35e-6 for the density with seeded
planes, 1.95e-7 to 2.34e-7 and 9.69e-6 to 9.87e-6 with one orientation; against the oracle 8.8e-5 to 1.02e-4, the
coordinates' floor. The density sits higher than the numerator for a plain reason: its terms are all positive, so its
running sum grows with the count of terms (about 232 a voxel) and each addition rounds against a larger total, while
the numerator's terms have random phases and its running sum grows as the square root.

Two traps were met on the way, one in the compiler and one in Metal.

- **A reference that rounds once in double was contracted at `-O3`.** The test reference forms a coordinate as SIMPLE's
  CPU does, each product and the sum rounded once through double precision. GNU Fortran at `-O3` folded those
  round-once statements back to single precision and contracted the sum of two products into a fused multiply-add,
  so the graph form, whose coordinates are the two-rounding statement bit for bit, was judged against fma coordinates,
  one unit apart on some axes, which an edge voxel amplifies: the graph form looked about 50 float32 units off where
the host route agreed with its reference to 8 to 11. Declaring the
  reference's intermediates `volatile` fixed it; the graph form's error fell from 6.70e-6 to 1.21e-6 on the same
  fixture.
- **Metal's `threads_per_threadgroup` is smaller at the grid's edge.** On a grid that is not a multiple of the
  threadgroup, Metal reports the smaller size of an edge group, so a tile placed as "group index times group size"
  lands in the wrong place. The pull takes its tile's origin from `thread_position_in_grid −
  thread_position_in_threadgroup` and its size from an input. At n = 16 the misplacement (2 voxels) stayed inside the
  slab's margin and showed nothing; at n = 160 it gave errors of 1.0 in 4,864 voxels.
