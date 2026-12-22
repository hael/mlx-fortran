# 7. Projection and insertion in 3D Fourier space

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

A 2D projection of a 3D map is, by the central-section theorem, a central plane of the map's 3D Fourier
transform. SIMPLE makes its reference projections by sampling such planes (a gather), and builds its
reconstruction by adding particle planes back into a Fourier volume (a scatter, the gather's adjoint). The
gather has no write conflicts and maps naturally onto one thread per output; the scatter's whole difficulty is
that many planes write the same voxels. This page gives the gather, which the toy `projector` under
[`src/test/toys/projector/`](https://github.com/hael/mlx-fortran/tree/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/toys/projector) carries, and what was learned of the scatter, whose toy
is gone.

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

## Insertion: what was learned

Insertion is the adjoint of the projection, with weights. Each Fourier component (h, k) of each particle plane,
for every pose and symmetry copy (a *plane copy*), adds a complex value (the CTF times the data) to a numerator grid
and a real weight (the CTF squared) to a density grid, at the 27 voxels around its rotated position, each scaled by
the product of three window weights: 81 float accumulations per sample. Planes in different orientations overlap
everywhere, so many threads write the same voxels.

The repository carried a miniature of SIMPLE's gridding reconstructor, which inserted planes so in batches of 500,
one half at a time, with a CPU route, a GPU route and a benchmark workflow. SIMPLE has since replaced that
reconstructor by its PCG reconstruction, and the miniature left with it; its code and records are in the
repository's history at commit `20c2cf1`. The PCG reconstruction accumulates its planes on the host
([page 9](09_pcg_reconstruction.md)). What the miniature showed:

- **The protection is not optional.** One thread per pixel and plane with atomic float32 additions took 0.037 s per
  batch of 500 planes at box 160. Plain read-modify-write additions took 0.0042 s and lost 59 % of the density's
  mass (98 % with all planes in one orientation).
- **Atomic additions are accurate but not repeatable.** Their order changes from run to run: two runs differed by at
  most 2.4e-6, and their bits in 49 % of the voxels ([page 12](12_determinism.md)).
- **The error floor is the coordinates, not the additions.** The atomic kernel was 1.07e-4 of a voxel's terms off
  the double-precision oracle, and the same deposits computed in double precision from the same float32
  coordinates 1.09e-4: the rounding of a coordinate near 80 moves the window's edge weights
  ([page 11](11_precision.md)).
- **A GPU insertion can have the CPU's sum bit for bit.** A *pull*, one thread per voxel adding the terms that
  reach it in SIMPLE's order after a pre-pass that computes each pixel's window once, equalled the CPU route on
  every fixture (0 of 2,341,350 voxels apart at box 160). Two choices gave the identity: every `a·b + c` pinned to
  one rounding on both sides (an explicit `fma` in the kernel, Fortran's `ieee_fma` on the host; MLX's Metal
  compilation never contracts a plain `a·b + c` on its own), and the same order of additions. Its insertion took
  0.69 to 0.70 times the atomic kernel's seconds.
- **On the CPU, a batch threads by slabs with one owner.** SIMPLE's loop, which colours a plane's lines so that its
  threads share one plane, gained nothing from ten threads. Cutting the volume into slabs, each owned by one thread
  that walks the whole batch in SIMPLE's order and adds only the terms that land in its slab, gives every voxel its
  additions in the serial order: the same bits at any team size.
- **The GPU did not win the insertion.** In the workflow (a part's share of 6,000 planes at box 160, three
  processes of ten threads on the M5 Ultra), the CPU route's time over the GPU's was 0.83: the deterministic kernel
  was fast, but the planes' packing, the waits and a GPU shared by the processes took the rest.
- **Two traps.** GNU Fortran at `-O3` folded a test reference's round-once-in-double statements back to single
  precision and contracted them into a fused multiply-add, so a form was judged against the wrong coordinates until
  the reference's intermediates were declared `volatile`. And Metal reports a smaller `threads_per_threadgroup` for
  a threadgroup at the grid's edge, so a tile placed as "group index times group size" lands in the wrong place: a
  kernel takes its tile's origin from `thread_position_in_grid − thread_position_in_threadgroup`.
