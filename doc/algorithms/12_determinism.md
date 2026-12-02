# 12. Determinism and repeatability

SIMPLE's CPU code gives the same result at any thread count: its insertion colours lines so that no two threads
add to one voxel, and its reductions run in a fixed order. A GPU port that gives different bits on every run
would make every later comparison (a regression test, a change of tile size, a second machine) a statistical
question. This page says what the reference implementations promise bit for bit, how they obtain it, and
where they do not.

## Two separate questions

Agreement with the double-precision reference and repeatability are judged apart. Agreement asks whether a
result is right within a tolerance ([page 11](11_precision.md)). Repeatability asks whether the same program on
the same GPU configuration gives the same bits: two evaluations in one process, and two invocations of the test
executable, compared through checksums of the results' bits. A form that is accurate but not repeatable is not
kept.

## How a fixed order is obtained

- **No two threads write one element, and nothing is atomic.** Each kept kernel writes each output from one
  thread (a pair's entry, a sample, an entry's sums), so no write depends on scheduling.
- **Every reduction has a fixed order.** The polar tail's thread reduces its row from the first rotation to the
  last. The pose kernel's threads walk their pixels in a fixed stride, `simd_sum` reduces within a SIMD group,
  and one thread adds the SIMD groups' sums in a fixed order. A fixed tree of this kind was measured
  bit-repeatable over runs and processes.
- **Work does not depend on how it is batched.** The polar tiles are always full (padded), so a pair's entry
  depends on its position in a tile only, never on which block or slot carried it. In pose refinement a particle's
  evaluation is the same whether its batch holds one particle or 1,500, and converged particles leave the launch
  through a list without changing the others' arithmetic.
- **Random draws are functions of keys.** The polar posterior draws use keyed variates made on the host, and MLX's
  own generator is counter-based: a sample depends on its key and shape only. The hill climb's random order of the
  references is keyed the same way (a seed, the particle, the reference), so it is the same on the host and the
  device and for any team of threads, where SIMPLE's comes from each thread's own stream.
- **Reductions across references are positional.** The best pair, the best k and the hill climb use `maxloc` and
  `minloc`, which take the first extremum, and mark a chosen entry by its position, never its value; no sort whose
  stability MLX does not document is involved (the host's ranks come from a stable merge sort of its own).
- **Decisions are taken on the host, in double, in a fixed order:** the PCG's scalars and stops, the pose solver's
  every step.

## What is bit for bit

| Implementation | Bit for bit across |
| --- | --- |
| Polar dense score | blocks, slots, outer batches and repeated fills; the fused tail as well, in one and two slots and with a calculator made again |
| Polar host route | a team of 1 thread and of 4; the build without MLX writes the same table byte for byte |
| Polar classic strategies, host route | a team of 4 threads against 1, for both objectives and the three reductions; a batch of every other particle in reverse gives each particle the orientation of the whole batch; the build without MLX writes the same 810 lines (3 seeds, 2 objectives, 3 reductions) byte for byte |
| Polar classic strategies, device | a search repeated in one invocation and one block queued twice on one calculator; two invocations of the test executable (72 digest lines); every part's digest over two invocations at benchmark size (16 configurations of the largest case, alone and as three processes: 32 digests); two identical references give every particle the same score and rotation bits, in one tile and in two, on both devices |
| Polar reference lists | listed entries equal the dense entries in any list, block and team on the host and on the CPU device (on Apple's CPU); repeats, slots, teams and invocations on the GPU for a fixed list, order and tile plan |
| Projection | repeats and invocations, for every form and route; different tile shapes of one form give the same bits |
| Pose refinement | a particle alone against its batch; one thread against a team of four; two evaluations; two invocations; both forms |
| PCG reconstruction | passes and invocations, maps and residual histories, at N = 160 and 256; on the host route, a team of 4 threads against 1 (the inner product's line sums are added in line order) |
| PCG accumulation, the host route | the batch walk, each thread owning a range of layers for a whole chunk of the batch, against the per-particle loop word for word at teams of 1, 2, 4 and 16, at forced ranges and chunks, through the rule's choice and over two calls; the batch in reverse as the control that differs |
| Insertion, the pull | repeats from fresh objects, invocations, batch splits of 500, 250 and 1 plane copies, and tile shapes of 8 × 8 × 8, 4 × 8 × 8 and 4 × 4 × 4: one checksum at n = 160; and the host route's bits, SIMPLE's order of summation, at n = 16 and 160, also against the host route's batch inserted by slabs (a team of 4, 7 slabs, at n = 16) |
| Insertion, the host route | a team of 4 threads against 1; a batch inserted by slabs with teams of 1, 2, 3, 4, 10 and 30 threads against the planes inserted one by one by one thread, the slabs forced on both indices and on unequal layouts, near-top views, side views and batches the slab rule cannot balance, with the batch in reverse order as the control that differs; the build without MLX writes the same table byte for byte |

## Where bits move, and what is promised instead

**On the GPU, bits move with the tile's shape.** A listed pair's bits move with the tile's width and with
how particles are grouped into a tile (not with a reference's position in a tile). So the GPU's promise for a pair
scored in different tile shapes is the tail's tolerance, and repeatability holds for a fixed list, order, tile plan,
device and build.

**So do the CPU device's off Apple.** On Apple's CPU, MLX's products go through Accelerate and a listed pair equals
the dense entry bit for bit. On Linux they go through OpenBLAS, which blocks its products by shape: on a
CPU-only Linux build 96 bit-identity checks of the neighbourhood suite failed while every check against the oracle
passed. The test executable therefore asks for bit identity on the CPU device only where it is built on Apple, and
holds other builds to the frozen tolerances.

**Atomic additions are not repeatable.** The insertion probe deposits 2.84e8 atomic float32 additions; two runs
differ by at most 2.4e-6, and their bits differ in 49 % of the voxels with seeded orientations (1.8 % with one
orientation). The values are accurate (one million atomic additions sum within 3.5e-6 of the exact value); the order
is not fixed. MLX's own `mlx_scatter_add` behaves the same way on the GPU and not on the CPU device: on the CPU three
runs and two invocations gave one checksum (at n = 16 with 64 planes and at n = 160 with 500), while on the GPU 2,529
to 2,569 of 6,174 voxels (n = 16) and, at n = 160, 1,158,499 to 1,163,270 of 2,341,350 in the probe and 1,172,303
to 1,172,677 through the insertion's graph form differed between runs, every checksum different. The documentation does not say so; the question is recorded for the MLX team. So the insertion's
graph form, built on `mlx_scatter_add`, is the CPU device's route and only a test reference on the GPU.

The insertion's GPU form is therefore the pull ([page 7](07_projection_and_insertion.md)): each voxel is written by one
thread, which adds its terms in SIMPLE's fixed order (symmetry copy, colour of the h line, k ascending), every term
formed with pinned roundings. It is bit for bit repeatable, independent of how the planes are batched and of the tile
shape, equal to the CPU host route, and faster than the atomic kernel.

**An undocumented order is not relied on.** MLX 0.32.4's `argpartition` resolved every planted tie to the lower
index, but MLX does not document that its partition and sort are stable, so a selection built on it repairs
ties itself, as the measured form of the selection of the best candidates does ([page 10](10_kernel_forms.md)).

**Across devices nothing is promised bit for bit.** The CPU and the GPU round differently. Even MLX's random
samplers, given one key, agreed to the last bit on the two devices for the uniform, normal and Laplace
distributions but differed by one or two units for the Gumbel and truncated normal ones; the library promises
determinism per device.
