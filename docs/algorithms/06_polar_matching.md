# 6. Polar matching

> **Historical study.** This page describes the retired prototypes. Code links point to
> the archive where applicable. See [SIMPLE's GPU implementation](../guides/simple_gpu.md)
> for current application code and [the binding tests](../../src/core/) for library checks.

SIMPLE's probabilistic orientation search compares every particle image with every reference projection
over all in-plane rotations, and draws each pair's rotation from its posterior; its classic strategies score the
same pairs and reduce them across references instead (the best pair, the best few, or the first improvement). The
computation is done in polar coordinates of the images' Fourier transforms, where an in-plane rotation is a cyclic
shift. This page gives the mathematics, how the work is laid out on the GPU, what stays on the host, how it is
judged, and what was measured. The implementation is the calculator `polarft_calc` and its drivers under
[`src/test/toys/polar/`](https://github.com/hael/mlx-fortran/tree/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/src/test/toys/polar).

## What it computes

A particle and a reference are sampled on rings: `pftsz` angular bins p (half the circle; 182 at SIMPLE's
sizes) on the shells k of a band (61 shells). SIMPLE memoises four ring transforms (FFTs over p): per particle
i, A = FFT(X·CTF) of the CTF-weighted image and C = FFT(CTF²); per reference j, B = FFT(R) and
D = conj(FFT(|R|²)). For each pair, two sums over the shells with weights w_k,

```
cross(p; i, j)  = Σ_k w_k A(p, k, i) conj(B(p, k, j))
refpow(p; i, j) = Σ_k w_k C(p, k, i) D(p, k, j)
```

and their inverse real transforms over p give cross(r) and refpow(r) at every one of the `nrots` rotations r.
The Euclidean objective, with w_k = k / σ²(k) and the particle's weighted power ptclpow(i), is the distance

```
d(r) = 1 + (refpow(r) − 2 cross(r)) / ptclpow(i)
```

The **posterior draw** then picks each pair's rotation: with the row's least valid distance d_min and the
particle's inverse temperature τ, the weights `exp(−(d(r) − d_min) τ)` (where valid and the exponent is below
80), their sum W, and the first rotation whose cumulative weight reaches max(u W, floor) for a keyed uniform
variate u. The pair's entry is the drawn rotation and its distance. Filled over all pairs, the entries are
SIMPLE's probability table (`eul_prob_tab`), from which orientations are assigned.

The **correlation objective** shares the same contraction with unit weights (w_k = 1) and keeps the two sums
apart, so it takes two inverse transforms where the Euclidean distance takes one. With ptclpow(i) the particle's
unweighted power, and up to a constant of the transforms' normalisation, it is SIMPLE's memoised correlation
(`gen_corrs`), the one its classic strategies reduce:

```
cc(r) = cross(r) / sqrt(refpow(r) ptclpow(i))
```

For the classic strategies the Euclidean distance becomes a score, `exp(−max(0, d(r)))`, so that both objectives
are maximised. Each pair's **in-plane best** is the first maximum over its rotations, and SIMPLE's per-particle
reductions read those bests across the references:

- the **best pair** (`strategy3D_greedy`, `extract_peak_ori`): the highest score, the lowest reference index among
  equals;
- the **best k** (`extract_peak_oris`, SIMPLE's `maxnloc`): the K highest in descending order, the lower index first
  among equals, with SIMPLE's K of 3 and 10;
- the **stochastic hill climb** (`strategy3D_shc`): the references in a random order with the previous one last,
  and the first whose in-plane best is strictly above the previous reference's in-plane best (clamped at 0); with none, the
  best pair.

A rotation where a power is not positive has no score, and a pair with no scored rotation is an invalid entry that
no reduction selects; SIMPLE divides without a guard there. Two differences from SIMPLE are declared: the hill
climb's order is keyed by a seed, the particle and the reference (SIMPLE draws it from each thread's random stream,
so an integration would change that stream), and the order among equal scores inside the best k is ascending index
(SIMPLE's heapsort leaves it undefined). The classic strategies are modelled on unshifted scores; the shift search
that follows their reduction in SIMPLE is not. The posterior table's shift refinement is ("Refining the shifts in
the table", below).

## How the work is laid out on the GPU

**The references are resident.** At the start of an iteration `memoize_refs` packs the reference memos into
tiles on the device, per parity (the even and odd halves of the data): real arrays holding the real and
imaginary parts side by side, so that the complex sums become one real matrix product. For SIMPLE's largest
benchmark case (10,000 references per half, 2,000 particles, 182 bins, 61 shells) that is 40 tiles of 244 by
500 by 183 single-precision values per parity, 7.14e9 bytes for both. They stay until the next
`memoize_refs` or `kill`: one iteration of a part process.

**A block is a graph of tiles.** For each tile of particles (64) against each tile of references (250):

1. every angular bin's sums over the shells are one real matrix product of the packed particle terms
   (64 × 244) with the packed reference tile (244 × 500), batched over the 183 bins;
2. one inverse real FFT over the bins gives each pair's row of `nrots` values;
3. the **tail** turns each row into the pair's entry: the distances, the row's minimum, the weights, the draw.

Tiles are always full (padded), so a pair's entry depends on its position in a tile only, never on the batch
or the order in which blocks are submitted. Each tile is queued with an asynchronous evaluation; the host
submits a block and returns while the GPU works, with one or two blocks in flight. What leaves the GPU is 8
bytes per pair, the drawn rotation and its distance: 163.8e6 bytes per pass of the largest case; the copy and the
host's part of the pass took 0.026 to 0.028 s.

**The tail, two forms.** The graph form is about twenty array operations over a tile's rows, compiled into one
function; it streams twelve row-sized temporaries per tile where the result is 8 bytes per pair. The fused form
is one Metal kernel per tile with **one thread per pair**, reading the pair's row in three sweeps: the
distances with the first minimum; the compensated sum W of the weights; and the cumulative sum again up to the
drawn rotation. It uses `metal::precise::exp` and a true `fma`, so it agrees with the compiled form to one unit
in the last place ([page 4](04_compilation_and_kernels.md)).

Why one thread per pair: the reduction runs over one row of a few hundred values and every pair is
independent, so a thread per pair needs no synchronisation and reduces its row in a fixed order. A later
measurement found a SIMD group per pair 3.28 times faster than this kernel in isolation
([page 10](10_kernel_forms.md)), but on the driver it cannot pay: with the kept tail replaced by a stage that
costs nothing, the whole driver ran at most 1.31 times faster at one process of the largest case and 1.27 at three
processes, below the 1.30 a second form needs, so the SIMD-group tail was not built and the one-thread kernel stays.

## Reference lists: scoring only the pairs that are needed

SIMPLE's neighbourhood modes score each particle against a list of references near its previous orientation:
a cone (`geom`) or the members of pooled cells (`state`). The driver `eul_prob_tab_neigh` fills these lists by
SIMPLE's rules, and the calculator scores any list in two ways:

- **The list route.** One gather reads the listed references' columns from the resident tiles (as a view,
  never copied) into list tiles of the same layout, and the dense graph scores them unchanged. Every reference
  in order is the dense route itself, so the dense results cannot move.
- **The pair-list kernel.** For sparse lists, a Metal kernel scores listed pairs only: **a SIMD group of 32
  lanes per (pair, angular bin)**, each lane summing every 32nd packed term of the particle against the
  reference's two packed columns, then `simd_sum`. No threadgroup memory and no atomics. The inverse transform
  and the tail follow on the listed rows only.

Why these two and not MLX's gathered or masked matrix products: four layouts were probed at the benchmark's
geometry. A generic gathered product came within 10 % of the gathered list tiles and lost to them; a sorted
single-column route was correct but reached 0.40 times their rate per listed pair; a masked tail was never
built because a free one could gain at most 1.15 and 1.21 times.

## Shift maps

For refinement with shifts, SIMPLE builds per pair a map of the posterior over in-plane shifts by a truncated
Fourier-Bessel expansion, and reduces it to its mode, width and evidence. The implementation builds them on the
host route, in SIMPLE's form: each map's construction, mode and width under the OpenMP team, FFTW's batched
two-dimensional inverse transform, and single-precision work with double-precision finishing. A team of four gives
the bits of a team of one.

The same maps were also built on the device, as an MLX graph from the resident tiles with the reductions as
compiled graphs. The host's maps were within 7.4e-7 of that graph's (losses 3.6e-7, log evidence 3.3e-6), inside
the maps' frozen caps of 1e-4. The graph was measured and then removed: on SIMPLE's grids it ran at about half the
rate of SIMPLE's 30 threads ("What was measured", below), and in the table's shift refinement, where every particle's
pool has its own size, it made a pass 4.7 times slower and held 85 GB in one process
([page 13](13_cpu_and_gpu.md)). A calculator on the device now makes one form of the screen, the rows of shifted
particles ("On the device", below), and refuses a map in any other form. Three alternatives to the graph were
built and measured while it was there, and none was kept:

- **A lattice of shifts on the reference side** reproduces SIMPLE's cells exactly, but needs one ring transform
  per reference and shift and shares nothing at the benchmark's candidates: it reached 0.18 of the
  Fourier-Bessel form's ceiling.
- **A lattice on the particle side** is the fast one (1.29 times the Fourier-Bessel graph on the canonical
  driver), but it samples SIMPLE's polar grid rotated by each rotation's angle, so it agrees with SIMPLE in
  distribution, not cell by cell. It failed a test frozen before any timing: its start shifts differed from
  SIMPLE's by more than one map step more often than those of a control lattice turned by half a direction
  step, by more than one pair, in 2 of 12 judged rows (although over all judged rows it moved fewer: 98 against
  108).
- **Fused map reductions** (four Metal kernels) reproduced the graph's losses bit for bit and its modes and
  evidence to 3.3e-7, and made the driver 1.23 times faster at one, three and six processes: below 1.30.

## Refining the shifts in the table

After the rows, SIMPLE refines each particle's shift on the table's map path. It sorts the particle's references by
their distance at the origin and pools the fewest that hold 0.99 of the posterior there, at least twice the number
of searches. It builds each pooled reference's shift map on half the band: a window over the stage's shift range,
or a disk under the shift prior for a particle not yet centred. It reduces each map to its mode, and keeps the width
only while the mode's loss is under a running cutoff. It then refines the references with the lowest losses, as
many as the stage's `projs_ns`, each in its map's cell.

A search in a cell (`minimize_in_cell`) goes as follows:
- it scans every rotation at the cell;
- it then alternates, at most five times, a bounded shift solve in the cell plus or minus one map step with a scan
  of every rotation at the solution, until the rotation stays;
- a result outside the disk, or one that gains nothing, returns the cell at its best rotation;
- a last scan at the origin decides whether the refined pose beats it.

The refined entries replace the row's, with the pose's loss for the insertion (`insert_pose_loss`).

The toy's driver `eul_prob_tab` and its search object `pftc_shsrch_grad` follow this path for one state, with
SIMPLE's names. The split of the pool over several states is left out. Two differences are declared:
- the solve is the toys' bounded Gauss-Newton `lm`, where SIMPLE runs L-BFGS-B; both stop on the same tolerances,
  so their answers agree to that stop and their costs do not;
- SIMPLE's search runs on the host route only, because the device makes no scan at one shift for one pair. With
  the GPU, the device fills the rows and the host makes SIMPLE's maps and searches; two device forms of the screen
  and of the search, which are not SIMPLE's, are described under "On the device" below.

The scan at a shift is held to the double-precision oracle at eight shifts on each of three seeds, inside the zero
shift's frozen tolerances: largest errors 3.2e-7 and 3.3e-7 against 4.98e-7 and 4.77e-7. A reference shifted the
wrong way fails them, with errors of 0.38 to 0.86.

**How a search is judged.** An oracle of the cell finds, in double precision, the least loss over every rotation
and every shift of the search's box. It scores a grid of 1/64 of the map step at every rotation, then refines
within bounds at the grid's three best rotations, and it is never worse than a grid four times finer. The judged
set is 2,000 searches a case and seed, on three seeds, in two cases: the screened best of a dense table, and ten
window maps a particle, as in SIMPLE's neighbourhood refinement. The particles are projected from a phantom with a
CTF, planted shifts, and noise at the signal's power a pixel. Four things are measured against the oracle:
- how often the search's loss lies above the oracle's by more than 0.01 of the draw's log-probability;
- the 99th percentile of the shift's distance from the oracle's;
- how often the rotation differs;
- how often the decision to replace the entry differs.

The toy's copy of SIMPLE's search misses the box's best in 7 to 38 % of searches. Nearly always it ends one
rotation step away: it stops where the shift is best for its rotation and the rotation is best for its shift, while
a neighbouring rotation with its own best shift lies lower. Its decisions differ from the oracle's in at most 0.3 %
of searches. An alternative form is kept only if, on every seed and case, none of the four exceeds a bar taken from
SIMPLE's search: its mean over the seeds plus twice its largest difference between seeds.

**What was tried.**
- *The origin's best from the row: kept.* The block keeps each pair's least distance over the rotations beside its
  draw, and the search reads it in place of its last scan. Every decision on all 24,000 searches equals the scan's,
  with one scan fewer of about five, at 0.92 to 0.95 of the thread-seconds. It runs on the host's fill only. The
  same reduction on the device's rows was exact, but the pass is the host's maps and searches: it made the workflow
  1.018 times faster, below the 1.30 a second form needs, so it was not kept.
- *The map's own step: removed.* A quadratic fitted on the screen map about its mode, under SIMPLE's guards,
  followed by one full-band scan. It cost about two thirds of the search, but on one seed in three it moved the
  shift beyond the bar (0.630 px against 0.626 on the dense case, 0.582 against 0.463 on the neighbourhood case).
- *A local full-band map about the cell: removed.* It beat SIMPLE's search on the neighbourhood case. On the dense
  case, on two seeds of three, it ended 0.668 px from the oracle's shift, beyond the bar, probably where the optimum
  lies at a corner of the cell's box, where the polar map has fewest points. It also cost about seven times SIMPLE's
  search on the host.
- *A stencil of nine scans and a fit: not built.* A model built from measured unit costs put it above SIMPLE's
  search on both routes.

**On the device: the screen as rows of shifted particles.** The Fourier-Bessel maps were slow as a graph on the
device because each particle's pool has its own size, and that graph is gone. The device's form of the screen has
no such shapes. For a
tile of particles it shifts each particle's ring to every distinct shift of the map's grid (43 on the window, 441 on
the disk at box 160), one copy a shift shared by every reference: the ring sample at angle theta of shell k is
multiplied by `exp(-i z sin(theta - beta))`, `z = 2 pi k rho / box`, for the shift of radius rho and direction beta
in the particle's axes. One product a bin against the references' resident tiles and one inverse transform then
give the loss of every reference at every rotation for that shift: a row. The row at rotation r is the loss at the
shift turned back by that rotation's angle in the reference's axes, so it lies on SIMPLE's polar cells only at the
rotations that are a whole number of direction steps. The mode, its loss and the width are read from the rows; every
resident reference is scored, and where a block's pools are at most a quarter of the references only that many
gathered references are.
- *Held to SIMPLE's maps where they coincide:* at every coinciding rotation (14 on the window's grid, 4 to 7 on the
  disk's) each cell of the host's map is the row's loss within 1e-6, against the maps' cap of 1e-4, on the GPU
  and on MLX's CPU device. Between them, sampled rows equal the direct residual at the row's shift to the same
  accuracy.
- *Judged by what the refinement ends with,* since its modes are not SIMPLE's cell by cell. Two fills of the same
  noisy particles, one screened by SIMPLE's maps and one by the rows, each refined to the end of the pass, on three
  seeds of 96 particles: the pairs whose final loss is worse under the rows by more than 0.01 of the draw's
  log-probability, less those that are better, must be at most twice the root of their sum plus one, and so must the
  particles whose row lost posterior mass less those that gained. On the window the pairs give -76 against 154 and
  the particles 10 against 14; on the disk (a first centring, the shifts drawn from the prior) -94 against 142 and
  5 against 16. A screen with every mode put two map steps outward, and one that keeps its pool's worst, fail the
  same counts.
- *Its cost:* 2.75e-8 s a row (a reference, a shift, 364 rotations) and 1.3e-6 s a particle's copy; 3.9 to 6.0 ms a
  particle on the window whatever its pool. It needs MLX's buffer cache bounded: gathers of a new shape for every
  tile filled it to 38 GB in 60 particles, so a block has one gather shape and the gathered form two sizes.

**On the device: the search as a patch of shifted references.** The cell's refinement has a device form too, kept on
the window. For a pair handed over with its cell `c` and the map's step `h`, in the reference's axes and on the full
band, it scores 81 nodes `c + (a, b) h/4`, `a` and `b` from -4 to 4, at every rotation: the reference's ring times
each node's phase, extended to the full ring and transformed, summed over shells against the particle's CTF terms,
the reference's power from the memos (a shift does not change it), and one inverse transform a node. Among the
nodes inside the limits and the disk it takes the best node and its rotation, fits a least-squares quadratic to
that node's nine neighbours at that rotation, and, when the curvature is positive definite, the step at most `h/4`
and the point inside the limits and the disk, scores one more row at the fitted shift and keeps it if its best
loss is lower. The answer is `minimize_in_cell`'s: score, shift, rotation, and whether it beat the origin's best,
which is read from the row or made by one more row at the stored shift. It is 83 rows a search at most and no
iteration; a block's searches go in tiles of 64.
- *Held to the host's scan:* every node's row is the host calculator's scan at that node's shift within 2.5e-7 on
  MLX's CPU device and 2.6e-7 on the GPU, in the dense rows' measure and inside their bound of 4.8e-7; the fit
  equals a plain solve of the same nine values; a fitted point outside the disk is refused and the node stands.
- *Judged as every search here is,* against the oracle of the cell on the three seeds and two cases. It is inside
  all four bars everywhere. Beside the toy's copy of SIMPLE's search it ends at another rotation less often (2 to
  19 % of searches against 8 to 42 %) and nearer the oracle's shift in five sets of six (99th percentile 0.23 to
  0.32 px against 0.30 to 0.42). Where the posterior is sharpest, in the dense table, it stops short of the minimum
  by more than the tolerance in 24 % of searches on every seed, where SIMPLE's search does so in 7 to 38 %: one
  quadratic step from a quarter-step grid does not always come within a loss of 5e-6.
- *Two things it taught.* The inverse transform must be the complex one, on the series' Hermitian extension: with
  MLX's real transform, which pairs columns, a search's last bits on the GPU depended on the batch it was in.
  And two device stages whose tiles differ in size hold each other's cached buffers: the calculator releases MLX's
  cache before and after a block's searches, which keeps a process at 23 GB in place of 33 and costs the screen
  half a second a pass.
- *On the disk it is not used:* there the searches are a third of the pass, and the patch made the pass 1.10 times
  faster, below the 1.30 a second form needs.

The cost of the path in the workflow `match` is on [page 13](13_cpu_and_gpu.md).

## The classic strategies, on the host and on the device

SIMPLE's classic strategies run one strategy object per particle inside a dynamically scheduled OpenMP loop, each
calling `gen_objfun_vals` once per reference. The reference implementation keeps that shape twice: a **host
route** in SIMPLE's form (`gen_objfun_vals` over the host memos, one strategy object per thread made before the
parallel region), and a **device route** in which a batch owner (`strategy3D_batch`) cuts the particles into
blocks of one half, submits each block with its reduction, and hands each particle's result to its strategy
object, which then assigns the orientation as on the host. Every step on the device is an MLX operation; no custom
kernel is used.

- **The correlation's own resident tiles.** Under the correlation each reference tile is held as two real tiles,
  one for the reference power's terms and one for the cross terms, in place of the Euclidean single tile: the same
  elements in two arrays, so the same bytes. The Euclidean layout and its arithmetic are untouched.
- **The pair stage.** Two matrix products and two inverse real FFTs under the correlation (one of each under the
  Euclidean objective), then a compiled function per tile: the score, rotations without a score set below every
  score, `maxloc` over the rotations for the first maximum, and `mlx_take_along_dim` for its value. The result is
  the block's **table** of in-plane bests, a float32 score and an int32 rotation per pair, with padded references
  and particles marked invalid.
- **The reductions over the table.** The best pair is `maxloc` over the references with `mlx_take_along_dim`. The
  best k is K rounds of `maxloc`, each round marking the chosen entry invalid by its position (a comparison with
  the references' index ramp), never by its value, so equal scores elsewhere stay selectable; the tie rule is
  then `maxloc`'s own, the first maximum, on both devices. The hill climb is decided on the device although SIMPLE
  stops at the first improvement: the block is scored in full, `merge` replaces each reference's rank in the
  particle's order by a large integer where its score is not strictly above the previous reference's, `minloc`
  finds the least surviving rank, and the best pair stands where none survives.
- **What crosses.** In: for the hill climb, each pair's rank as a 4-byte integer (8.19e7 bytes a pass of the
  largest case) and one previous reference per particle. Out: a few entries per particle (a reference, a rotation
  and a score per peak, and the number of references evaluated; 16 bytes a particle for the best pair and the hill
  climb), where the posterior draw returns 8 bytes per pair. The table itself is copied out only for the tests.
- **One scale for the cross terms.** Under the correlation the host divides each particle's cross terms by the root
  of twice its power, in double and rounded once, before the upload; the score does not depend on the particle's
  scale, and the stage then uses a particle factor of 1. MLX's inverse real FFT on the GPU errs relative to the
  largest rows of its batch, and without this a weak particle's correlation was 3.7e-5 off
  ([page 11](11_precision.md) gives the measurement and the recipe). The Euclidean rows are not rescaled.

With the Euclidean objective and no reduction requested, every existing polar result is byte for byte what it was
before the classic strategies were added.

## What stays on the host

- The one memo of the references (both parities, 3.57e9 bytes at the largest case) and the particles' memos;
  the setters stage 64 sections at a time.
- The keyed uniform variates of the draws, made on the host and handed in, so a draw is a function of its key.
- The block order, the driver's loop and, for the `state` fill, the peaks and pools chosen by SIMPLE's rule
  between the two stages.
- The host waits when the tiles are made, when a block's entries are collected, and when the modes of a block's
  rows of shifted particles are read.
- For the classic strategies: the particles' powers and the scaling of their cross terms, in double; the hill
  climb's ranks, made from each particle's keyed order of the references by a stable merge sort (0.40 s a pass
  of the largest case on one process, the part of the hill climb that several processes run in parallel); and
  the strategies' assignment of each particle's peaks.
- The table's shift refinement in SIMPLE's form: its searches, and on the host route its shift maps. The device
  refuses SIMPLE's search in a cell; its own forms of the screen and of the search are batched ("On the device",
  above).

A **host route** of the same calculator, a miniature of SIMPLE's block kernel in single precision run under
OpenMP, is the CPU route of the workflows on [page 13](13_cpu_and_gpu.md) and makes the table's shift maps and
searches. It is held to the same oracle and gives the same bytes from a team of one thread and of four.

## How it is judged

- Against the double-precision ring oracle, which computes the rows by direct DFTs. A row's error is measured
  relative to the row's largest distance. The fused tail's bound is twice its error on the calibration seed,
  2.38e-7, above the float32 floor of 2⁻²³; on the judged seed its error was 2.36e-7 on the fixture (bound
  4.79e-7) and 6.16e-7 on a 64,000-pair block at SIMPLE's sizes (bound 1.45e-6).
- The minimising rotation may differ from the oracle's in at most 1 pair of the fixture's 96 per seed and 5 of
  the block's 64,000; none differed on the fixture, and the fused and compiled forms differed in 2 of 64,000 on the
  block.
- The neighbourhood lists, pools, members and covers equal the lists oracle's exactly, on three seeds, both
  devices and the host backend.
- Listed entries equal the dense entries bit for bit on the host and on the CPU device on Apple's CPU, and
  within the tail's tolerance on the GPU ([page 12](12_determinism.md)).

The classic strategies are judged against the same independent oracle, extended by its correlation and its own
reductions, on a small fixture (40 references per half, 44 particles, 1,760 pairs) that plants the hard cases: two identical references, a
particle of zero power, a weak particle of a thousandth of the others' power, and particles whose previous
reference is their true one. Three gates, on the host route and on both devices:

- **The scores within a tolerance.** Scores are compared as absolute errors, since both lie in [−1, 1]. The
  tolerances, twice the largest error on the calibration seed, are 2 × 2.49e-7 (correlation) and 2 × 2.38e-7
  (Euclidean score) on the host route and 2 × 2.27e-7 and 2 × 3.45e-7 on the devices, 14 to 22 times under the
  ceiling of 1e-5 fixed in advance; on the judged seeds the largest errors were 3.68e-7 on the host route and
  4.17e-7 on the GPU. Rotations without a score and invalid pairs agree in kind with the oracle's.
- **The logic, exactly.** The oracle's reduction applied to the route's own table of scores gives the route's
  references, their order, rotations and count of evaluated references, with no tolerance: on the fixture for
  every K (1, 3, 10, 50), and on handmade tables with exact ties, invalid entries, a column with none valid, more
  peaks than references and negative scores under the hill climb's clamp. On the device the raw reductions are
  checked too, before the strategies filter them.
- **The decisions against the oracle's own,** exact except where the oracle's scores lie within twice the
  tolerance of each other. None needed that allowance: of 5,720 decisions of the best pair and the best k and 88
  of the hill climb per seed, none differed on any seed, route or device, so the number of admitted near-ties is
  frozen at 0.

## What was measured

**The dense score against SIMPLE.** On the largest case the GPU scores 1.76e7 pairs per second against
3.75e6 for SIMPLE's block scorer on all 30 cores: 4.69 times, with spreads of 0.33 % and 1.16 %; the other cases
gave 4.40 to 4.83. These are standalone rates, the GPU alone against the cores alone; SIMPLE's part processes
would share the GPU ([page 3](03_devices_and_threads.md)).

**The fused tail,** on the whole canonical driver (sums of the processes' median rates):

| Case | Processes | Graph tail | Fused tail | Ratio |
| --- | --- | --- | --- | --- |
| 10,000 references per half | 1 | 1.77e7 pairs/s (pass 1.133 s) | 3.18e7 (0.628 s) | 1.80 |
| 2,500 references per half | 1 | 1.79e7 (0.280 s) | 2.96e7 (0.169 s) | 1.65 |
| 2,500 references per half | 6 | 1.73e7 to 1.83e7 | 3.00e7 to 3.05e7 | 1.74 |
| 10,000 references per half | 3 | (processes drifted apart) | 2.97e7 to 3.05e7 | 1.52 to 1.59 on the time to the last exit |

A tail that cost nothing would make the driver 2.98 and 2.31 times faster at the judged cases: the compiled tail
is about 0.65 s of the 1.14 s pass. The fused form raises a process's MLX peak by about 6e9 bytes (10.26e9 to
16.71e9 at the largest case), because a cheap tail lets the host queue more tiles ahead of the device. It is
kept as a selectable form; memory is bought, or the number of parts lowered.

**Reference lists** (largest case, tiles of 64 particles by 64 references, fused tail):

| Fill | List route over dense fill with selection | Pair-list kernel over list route | Tile occupancy |
| --- | --- | --- | --- |
| `geom`, 10-degree cone | 2.49 (0.267 against 0.667 s) | 3.65 (0.073 against 0.266 s) | 5.3 % |
| `state` | 1.84 (0.368 against 0.676 s) | not built | 69 % |

At the 10-degree cone the list route runs at 5.7e5 listed pairs per second, below the dense rate of SIMPLE's
30 threads, and the pair-list kernel at about 2.1e6; the `state` fill runs at 7.1e6 to 7.5e6 listed pairs per
second, about twice the 30 threads' dense rate.

**Shift maps.** SIMPLE's maps as a graph on the GPU, measured while the implementation had that form, on SIMPLE's
two map grids (its window and screen grids), 32,000 maps per grid: 5.94e4 and 1.18e4 maps per second (the screen
grid at a tile of 4 particles; about 7.0e3 at 16), against SIMPLE's 1.09e5 and 2.05e4 on 30 threads, that is 0.55
and 0.58 of the cores' rate. Before the maps took SIMPLE's arithmetic (the cross term removed before rounding,
compensated sums, the moments about the mode) they ran at 7.84e4 and 2.02e4. A negative result, reported as one;
the graph has been removed, and the device's screen is the rows of shifted particles, whose cost is given with
them above. The host route's maps on ten threads make 2.35e4 window maps a second at the screen band and 4.48e3
disk maps, where the GPU's graph made 5.93e4 and 7.1e3.

**Memory.** A part process holds 19.03e9 bytes of peak footprint for all 2,000 particles of the largest case
(graph tail); three processes scoring maps as a graph shared the GPU at 6.6e10 bytes summed.

**The classic strategies** on the device route, on the canonical driver (tiles of 64 particles by 250 references,
one part's particles searched per pass, median of nine passes; pairs per second, the sum over the processes):

| Objective, reduction | 10,000 references per half, 1 process | the same, 3 processes | 2,500 references per half, 1 process |
| --- | --- | --- | --- |
| correlation, best pair | 1.84e7 | 1.67e7 | 1.75e7 |
| correlation, best k, K = 3 | 1.81e7 | 1.67e7 | 1.71e7 |
| correlation, best k, K = 10 | 1.75e7 | 1.66e7 | 1.64e7 |
| correlation, hill climb | 1.35e7 | 1.65e7 | 1.34e7 |
| Euclidean, best pair | 2.97e7 | 2.79e7 | 2.79e7 |
| Euclidean, best k, K = 3 | 2.90e7 | 2.75e7 | 2.73e7 |
| Euclidean, best k, K = 10 | 2.75e7 | 2.70e7 | 2.54e7 |
| Euclidean, hill climb | 1.86e7 | 2.51e7 | 1.88e7 |

One process saturates the GPU: splitting the work into processes adds no rate, except for the hill climb, whose
host side (the ranks of 10,000 references per particle, which add 0.40 s to a correlation pass: 1.49 s against
1.09 s) the processes run in parallel. Six processes of the smaller case gave 1.67e7 to 1.73e7 under the
correlation and 2.70e7 to 2.85e7 under the Euclidean objective, but their processes mostly drifted apart, and no
conclusion rests on them. The best k at K = 10 runs 5 to 9 % below the best pair, from the host's assignment of ten
peaks. A process of the largest case holds an MLX peak of 1.03e10 bytes under the correlation and 1.63e10 under the
Euclidean objective (footprints 1.93e10 to 1.98e10 and 2.50e10 to 2.54e10).

Where a pass goes (largest case, one process, seconds, with a barrier after every stage, which lengthens the pass):

| Objective, reduction | products | inverse transforms | pair stage | reduction | collection | pass, barriered | pass |
| --- | --- | --- | --- | --- | --- | --- | --- |
| correlation, best pair | 0.446 | 0.773 | 0.518 | 0.0026 | 0.006 | 1.769 | 1.089 |
| correlation, best k, K = 10 | 0.456 | 0.738 | 0.496 | 0.0050 | 0.056 | 1.773 | 1.140 |
| Euclidean, best pair | 0.485 | 0.419 | 0.449 | 0.0026 | 0.006 | 1.384 | 0.676 |

The products and the inverse transforms are the pass; the second inverse transform is why a correlation pass costs
1.61 times a Euclidean one (1.59 for the smaller case). The reductions take 0.0026 to 0.0092 s, under 1 % of a pass.

**No fused form of the classic strategies pays.** Each candidate's ceiling was measured before any kernel was
written, by replacing its stage with one that only reads its inputs (two invocations each; the last row is the
posterior draw's own driver, with its kept one-thread tail made free):

| Candidate kernel | 10,000 references per half, 1 process | 2,500 references, 1 process | 10,000 references, 3 processes |
| --- | --- | --- | --- |
| the correlation's pair stage, a SIMD group per pair | 1.276 / 1.274 | 1.210 / 1.210 | 1.215 / 1.221 |
| the same stage, Euclidean objective (reported only) | 1.415 / 1.416 | 1.379 / 1.376 | |
| the reduction, a SIMD group per particle (best k, K = 10) | 1.005 / 1.006 | 1.018 / 1.017 | |
| both fused in the pair launch (best k, K = 10) | 1.269 / 1.267 | 1.225 / 1.221 | |
| the posterior draw's tail, a SIMD group per pair | 1.312 / 1.313 | 1.268 / 1.267 | 1.268 / 1.267 |

The rule needs 1.30 at one process and at three, so none was built: the pair stage is about a fifth of the pass,
the reduction at most 2 %. The classic strategies' kept forms are MLX's own operations end to end, which port to
MLX's CUDA backend as they are. Should a later consumer need the reduction faster, the SIMD group per particle is
the form to build first: in isolation it was 2 to 4 times faster than the K rounds of `maxloc`
([page 10](10_kernel_forms.md)).

**The accelerated mode** (`MLX_ENABLE_TF32=1`, reduced-precision float32 products on the GPU's matrix units)
gained 1 % on the dense score and broke its frozen bounds: a block's row error of 4.2e-4 against the bound
1.45e-6.

**Against a CPU route.** The dense table filled by the toy's own threaded CPU code and with the GPU, in the same
processes and threads, is the workflow `match` of [page 13](13_cpu_and_gpu.md). With `refine=map` the same
workflow goes on to the shift refinement above.

## At 2D sizes: a bank of classes

SIMPLE's 2D search matches particles against a bank of class averages (100 to 500) on a small box, with the same
calculator. Its default geometry, read from SIMPLE's code at a pixel of 2.67 A: a box of 88 has a mask radius of
40 pixels and rings of 128 angular bins (256 rotations), a box of 128 a radius of 60 and rings of 192 bins (384
rotations); the band runs from shell 2 to shell 13 or 29 (box 88) and 17 or 43 (box 128), at the first and the last
low-pass limit of a 2D run. Every reference tile is the whole bank, and a row is short, so these sizes were measured
on their own rather than read off the 3D rates.

**The calculator is right there.** The block of 64 particles against 1,000 references, at each of the four rings
and bands, stays within the frozen bound against the double-precision oracle on the CPU and on the GPU (largest
row error 6.3e-7 against 1.45e-6, the minimising rotation the oracle's in every one of 64,000 pairs). The pair-list
kernel and the classic reductions accept a bank of 100 and lists of two classes.

**Five ways of filling a row,** each judged against the dense table on the toy's CPU route and on the GPU at 20,000
particles, at the smallest and the largest size: every class scored (the dense fill); every class scored and then a
prefix of each particle's classes kept in a keyed order with its previous class last, the rest marked invalid;
only that prefix scored (the pair-list kernel on the GPU, one particle and its list a block on the host); every
class reduced to the best pair; or to the first class in the keyed order that improves on the previous one. The
kept sets equal an independent count of the keyed variates exactly, a masked entry is the invalid entry exactly,
the listed entries are within 8.3e-7 of the dense rows (the bound is 9.6e-7), and the two routes' reductions make
the same choice for every particle.

**Where scoring every class wins.** On the GPU, scoring a particle's own list is faster than scoring the whole bank
and selecting afterwards only while the list is short: the two passes take as long at 17.6 % of the bank at box 88
with 200 classes, 11.9 % at box 128 with 200 and 16.5 % at box 88 with 500 (three processes of ten threads;
15.0, 11.3 and 14.0 % on the fill alone). The 3D rates predicted 7 %; at 2D sizes the dense fill is relatively
cheaper per pair, and the particles' memoization, the same in both, is a large part of a short pass. On the toy's
host route the opposite holds up to half the bank: scoring each particle's own list stays cheaper than the block
kernel on every class at every share measured, to 50 %.
