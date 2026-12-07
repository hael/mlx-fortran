# The joint search of rotation and shift on the device: report

Run `mlxf_joint_search`, 2026-12-05 17:16 to 2026-12-06, on the M5 Ultra, from commit `6db1f8a`. The plan is
`doc/implementation_notes/completed/mlxf_joint_search.md`; its Progress section holds every number with its log.
Nothing is committed: the change is the working tree against `6db1f8a`. Every time here is the M5 Ultra's alone,
and none is SIMPLE's.

## The result, first

Both device forms stayed.

- **The screen of shift maps as rows of shifted particles** stays on both grids. It decides as SIMPLE's maps do by
  the plan's counts, and it makes the pass 1.78 times faster on the window and 2.70 times on the disk.
- **The search in a cell as a patch of shifted references** stays on the window, where it is inside the frozen
  bars on every seed and case and makes the pass 1.52 times faster again. On the disk it gained 1.10 times, below
  1.30, and is switched off there.

| `match`, `size=bench`, 3 processes of 10 threads, seconds a pass (*measured*) | window | disk |
| --- | --- | --- |
| L0, all on the host | 25.2 | 23.7 |
| L1, rows on the device, SIMPLE's maps and searches on the host | 24.7 | 22.7 |
| L3, `refine=map_rows`: the screen on the device | 13.9 | 8.4 |
| L4, `refine=joint_rows`: the window's searches on the device too | 9.2 | 8.4 (L3's searches) |

Contract 3 held at every phase's end: with `refine=none`, `map` and `map_device` the workflows print Phase 0's
digests and counts. The library, the oracles and SIMPLE's forms in the toys did not change, and no kernel source
was added.

## What changed, phase by phase

The diffs are `/Users/hael/agent_runs/mlxf_joint_search/review/phase_N.diff`.

- **Phase 0** (`phase_0.diff`): the plan's Progress only. The base was measured again: the fast gate, the counts,
  contract 3's digests, L0 and L1 (25.16 and 24.96 s), and the judged set's control and F0, whose 48,000 lines
  equal the earlier run's.
- **Phase 1** (`phase_1.diff`): the screen's device form. New submodule
  `mlxf_toy_polarft_workspace_shiftrows.f90`; the calculator's `set_shiftmap_form`; the form's checks in the shift
  maps' tester; `form=` and `pool=` of `bench_polar_table suite=maps`.
- **Phase 2** (`phase_2.diff`): the screen in the driver (`set_screen_rows`), the gathered form for small pools,
  the judged fills (`judged_screen`, sub-suite `eul_prob_tab_screen_judged`), `refine=map_rows` and `screen=`.
- **Phase 3** (`phase_3.diff`): the searches' device form. New submodule
  `mlxf_toy_polarft_workspace_cellrows.f90`; the glue `polarft_calc%eval_cell_rows`; the batched entry
  `pftc_shsrch_grad%minimize_in_cell_batch`; the patch as the judged set's third form.
- **Phase 4** (`phase_4.diff`): the searches in the driver (`set_search_rows`), `refine=joint_rows`, the origin's
  best made on the device, the complex inverse transform, the cache's release
  (`polarft_calc%drop_device_cache`).
- **Phase 5:** pages 06 and 13, `doc/how2s/how2run_workflows.md`, this report, the release gates.

New files: `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftrows.f90`,
`src/test/toys/polar/mlxf_toy_polarft_workspace_cellrows.f90`, and this report. No file was deleted.

## Decisions taken under delegation

Each is recorded in the plan's Progress entry of its phase, under "Decisions taken under delegation", with its
reason. The ones that shape the result:

| Phase | Decision |
| --- | --- |
| 0 | The plan's check missed that the workflow's disk at box 160 is 12 by 40 (441 shifts, 4 coinciding rotations), not K4's 11 by 35. Read as confirmed for the grids the plan names; every disk number is given for 441 shifts. |
| 0 | The time box was passed while the two-hour judged set ran. The maintainer then waived the boxes (section 8). |
| 1 | The form is a setting of the calculator, not an argument of SIMPLE's mirrored routines. |
| 1 | The rows give a mode and a width, no evidence; `shiftmap_mode` refuses the evidence under them. |
| 1 | The widths are made for a block's candidates only; tiles are cut by a byte budget of 1 GiB of rows. |
| 2 | Decision 5's two fills share the device's rows, so the screen is the only difference between them. |
| 2 | The gathered form has two sizes only (an eighth and a quarter of the references) and an eighth of the byte budget, so that MLX's buffer cache stays bounded and three processes fit. |
| 2 | Per grid: `set_screen_rows(window, disk)` and two constants hold the verdicts. |
| 3 | Decision 12 is read per grid: the patch passed the window's bound and not the disk's, and was built for the window. |
| 3 | "Kept inside the limits and the disk": a node outside may not be the best, but its row is made and enters the fit's stencil; the fitted point is tested. Otherwise the disk check on the fit could never fire. |
| 3 | The fit's step is at most one node spacing (the plan's `h/4`); SIMPLE's `fit_quadratic_step` allows half. |
| 4 | The inverse transform is complex, so that a search's bits do not depend on its batch; the judged set was run again on that form. |
| 4 | MLX's cache is released before and after a block's device searches, so that three processes fit. |
| 4 | Per grid again: the disk's switch is off; the code is one for both grids, so nothing else is removed. |
| 2, 4 | Brackets were run again whenever the code changed after them. No invocation was repeated to look better; every one is kept, the two refused by the memory guard included. |

## Deviations from the plan

- **The disk's grid** is larger than the plan says (above). No decision depended on its count.
- **Time boxes:** Phase 0 ran 3 h 13 min against 2 h; ruled waived. The other phases ended inside theirs.
- **Decision 12's exit was taken per grid,** not for Part B as a whole. The plan's sentence would have ended Part B
  only if the cost were above the bound; it was below on the window and above on the disk.
- **The patch is 83 rows a search at most, not 82:** on the device's fill, which keeps no row minima, the origin's
  best is one more row.
- **The form judged in Phase 3 is not bit for bit the form that stayed.** Phase 4 replaced the real inverse
  transform by the complex one and reordered a product. The two-hour judged set was run again on the final
  executable; no measure moved by more than one search.
- **A file added to the table** in Phase 1 (`mlxf_toy_polarft_core.f90`) and in Phase 3
  (`mlxf_toy_polarft_calc.f90`), each for a few lines in the phase's own scope.
- **Phase 1's first sweep was stopped** (its own job) when MLX's cache grew without bound, the cause fixed and the
  sweep run again; the stopped records are kept.

## The evidence against the base

Records are under `/Users/hael/agent_runs/mlxf_joint_search/scratch/keep/records/phase<N>`, each phase's files
listed with their SHA-256 in its `SHA256SUMS_phase<N>.txt`. The list of those lists, and the kept executables, are
at the end.

- **The gate, at the end of every phase that changed code:** Debug and Release from scratch with warnings as
  errors and none; the fast gate 15 of 15 in both; the static gate; the off-state check.
- **Contract 3:** `match`'s 14 result lines and the chain's 16, identical to Phase 0's at the end of Phases 1 to 4.
- **Counts:** `unit_kernels` on every device went from the base's to 8,012 checks, all passing. The CPU-only run
  fails where the base fails (`hybrid_cycle`'s GPU chain, `distributed_ring`).
- **The judged set's control and F0:** 48,000 lines, 24 measures and 8 bars identical to the record, in Phases 0,
  3 and 4.
- **The release gates** (Phase 5): `check_embed.sh`, `check_install.sh --require-gpu` and
  `release_gate.sh --allow-dirty` all passed (the last on an export of the working tree, Debug and Release from
  scratch, 206 s). The final Release executable has the bytes of Phase 4's.
- **The planted violations,** each shown to fail its named check and removed: the turn reversed; the origin
  counted once in the width; every mode two steps outward; the pool's worst kept; a pool one reference short; a
  fit without its disk check; a patch that returns the cell unrefined.

## For SIMPLE

SIMPLE was read at commit `3a4dbfd95`. Nothing of it was copied.

### The screen: rows of shifted particles

**Where it would sit.** Behind `gen_shiftmap` and `shiftmap_mode` (`src/main/pftc/simple_polarft_shiftmap.f90`) as
`fill_tab_range`'s map path calls them (`src/main/strategies/search/probabilistic/simple_eul_prob_tab.f90`): a
particle's pool from `screen_pool_size`, a map a pooled pair, the mode's rotation and shift, its loss and its
width. The form answers the same questions for a block of particles at once.

**The form in words.**
1. *The shifts* are the map's own grid: SIMPLE's radii and SIMPLE's count of directions, as distinct points in the
   particle's axes (43 on the window, 441 on the disk at box 160).
2. *A copy:* the particle's ring, taken back from its memo bins by one inverse transform, is multiplied at angle
   theta of shell k by `exp(-i z sin(theta - beta))`, `z = 2 pi k rho / box`, for the shift of radius rho and
   direction beta, and transformed again. One copy a shift, shared by every reference.
3. *A row:* the copy's bins against the references' weighted, conjugated ring memos on the maps' band, one real
   product a bin over a tile of references and one inverse transform: the cross term of every reference at every
   rotation. The reference's power under the rotated CTF comes from the CTF memos the same way, once a pair.
4. *The turn:* the row of that shift at rotation r is the loss at the shift of direction `beta - theta_r` in the
   reference's axes. At a rotation that is k direction steps, SIMPLE's cell of direction j is the row of
   direction j + k. Between such rotations the rows sample other shifts than SIMPLE's cells.
5. *The reductions:* the mode is the largest log mass over shift and rotation (the cell's log area and the prior
   at its radius, less the tempered loss; the first by radius, rotation, direction on a tie), with its loss, its
   rotation and its shift in the reference's axes. The width is SIMPLE's, at the physical temperature about the
   physical mode, in the frame the copies are shifted in: a shift's weight is the sum of its row's weights, and
   the origin's row counts once for each direction.
6. *Tiles* are cut by bytes (1 GiB of rows): the references first, then the particles. Every resident reference
   is scored; where a block's pools are at most an eighth or a quarter of the references, that many gathered
   references are (3.1 times faster on the window and 4.9 on the disk at a pool of 238).

**Its agreement with SIMPLE's maps.** At the coinciding rotations every cell of the host's map is the row's loss
within 1e-6 (cap 1e-4), on the GPU and on MLX's CPU device (*measured*). Elsewhere it is a different sampling, so
it was judged by what the refinement ends with:

| Decision 5, three seeds of 96 noisy particles pooled (*measured*) | window | disk |
| --- | --- | --- |
| pairs refined under both screens | 34,076 | 34,188 |
| final loss worse / better under the rows (beyond 0.01 of a log-probability) | 2,891 / 2,967 | 2,428 / 2,522 |
| worse less better, against twice the root of their sum plus one | -76 against 154.1 | -94 against 141.7 |
| particles whose posterior mass is lower / higher | 26 / 16 | 29 / 24 |
| lower less higher, against the same bound | 10 against 14.0 | 5 against 15.6 |
| mean difference of the widths; SIMPLE's mean width (px) | 0.139; 0.350 | 0.083; 0.487 |

The window's particle count is the closest to its bound. The widths are not SIMPLE's: they differ by a third of
SIMPLE's mean on the window.

**Its seconds** (*measured*): the screen's stage goes from 13.7 s to 2.0 s on the window (480 particles, mean pool
1,457) and from 19.6 s to 4.4 s on the disk (96 particles). Unit costs on the M5's GPU: a particle's copy on 30
shells 1.3e-6 s, a row 2.75e-8 s, a mode 2.9e-7 s a scored pair, a width about 1e-6 s a pooled pair on the window
and 1e-5 s on the disk. A particle takes 3.9 to 6.0 ms on the window whatever its pool, and 30 to 53 ms on K4's
disk. Three processes share the one GPU: their summed rate is one process's.

### The search: a patch of shifted references

**Where it would sit.** Behind `minimize_in_cell` (`src/main/pftc/simple_pftc_shsrch_grad.f90`), for a block's
searches at once. Its fit is the form of `fit_quadratic_step`; `try_grid_fit` is its nearest relative in SIMPLE.

**The form in words.** For a pair with its cell `c` and the map's step `h`, in the reference's axes on the full
band:
1. *Nodes:* `c + (a, b) h/4`, `a` and `b` from -4 to 4: 81 shifts.
2. *A row a node:* the reference's half ring times the cell's phase and the node's phase (SIMPLE's
   `exp(i (argtransf_x sx + argtransf_y sy))`), extended to the full ring by its conjugate, transformed along the
   ring; then, bin by bin, the sum over shells of the shell weight times the particle's CTF term times the
   conjugate of that transform, doubled and taken from the reference's power sums (the memos' first rows against
   the particle's weighted CTF-squared terms; a shift does not change them); one inverse transform; the loss is
   one plus that row over twice the particle's weighted power. This is `gen_objfun_vals` at a shift, for 81
   shifts and every rotation.
3. *The best node and rotation* among the nodes inside the limits and the disk (the cell itself always may be).
4. *The fit:* a least-squares quadratic over the node and its eight neighbours at that rotation, of the loss
   floored at zero. Taken when the curvature is positive definite with a ratio of at least 0.01, the step is at
   most one node spacing, and the point is inside the limits and the disk.
5. *One more row* at the fitted shift, at every rotation, kept if its best loss is below the node's.
6. *The answer* is `minimize_in_cell`'s: the score, the shift in the particle's axes, the rotation, and whether it
   beat the origin's best. The origin's best is read from the dense row where the fill keeps it, else it is one
   more row at the stored shift.

**Two things to carry over.**
- *The inverse transform must be complex,* on the Hermitian extension of the series. MLX's real inverse transform
  pairs columns on the GPU, and a search's last bits then depend on the batch it is in. The complex one costs
  under 1 % more.
- *Extend the ring before multiplying by the nodes' phases.* A product, a conjugate and a concatenation over a
  tile's copies cost 1.31e-4 s a search; the extension first, one product after, 9.3e-5 s.

**Against the oracle of the cell, beside the control** (the toy's copy of SIMPLE's alternating search; noisy
seeds 1, 2, 3; *measured* on the final form):

| Case | Quantity | Patch | Control | Bar |
| --- | --- | --- | --- | --- |
| dense | S1, loss above the oracle's beyond tolerance | 0.2405, 0.2355, 0.2365 | 0.3830, 0.0675, 0.0760 | 0.8065 |
| dense | S2, 99th percentile of the shift's distance (px) | 0.316, 0.315, 0.305 | 0.424, 0.298, 0.402 | 0.626 |
| dense | S3, another rotation | 0.1915, 0.0455, 0.0390 | 0.4165, 0.0770, 0.0890 | 0.8732 |
| dense | S4, another decision | 0.0005, 0, 0 | 0.0020, 0, 0 | 0.00467 |
| neighbourhood | S1 | 0.0740, 0.0185, 0.0185 | 0.2780, 0.0930, 0.0705 | 0.5622 |
| neighbourhood | S2 (px) | 0.271, 0.274, 0.231 | 0.326, 0.384, 0.331 | 0.463 |
| neighbourhood | S3 | 0.1010, 0.0230, 0.0230 | 0.3210, 0.1030, 0.0815 | 0.6475 |
| neighbourhood | S4 | 0.0015, 0.0005, 0 | 0.0015, 0.0005, 0 | 0.00367 |

It finds the oracle's rotation more often than the control everywhere. Its weak point is dense S1: about 24 % on
every seed, with noise and without, against the control's 7 % on two seeds of three. Its largest misses are 3.7 to
5.6 in log-probability, 0.16 to 0.31 px from the oracle, mostly at the oracle's rotation. My reading, not
measured: at the dense searches' temperatures the tolerance is a loss of about 5e-6, and one quadratic step from a
quarter-step grid does not always reach it.

**Its seconds** (*measured*): on the window the searches' stage goes from 11.1 s to 5.9 s for 57,120 searches,
1.03e-4 s a search all told; the patch tiles alone are 9.3e-5 s a search (1.15e-6 s a copy and row on 61 shells).
On the disk the searches go from 2.55 s to 1.96 s and the pass gains 1.10 times, so the form is off there.

### Decision 14's models (not built; from the unit costs)

- **A two-level patch** (*derived*): 25 nodes at `h/2`, then 25 at `h/8` about the best, 50 rows in place of 82.
  At 1.15e-6 s a row that is about 5.8e-5 s a search, 3.3 s for the window's searches in place of 5.3, and a finer
  last grid, which is what dense S1 lacks. Not known: whether a grid of `h/2` finds the right basin and rotation;
  the fill plan's stencil forms missed when the grid was too coarse.
- **A patch shared across a particle's searches** (*derived*, with one guess): shift the particle, not each
  reference, over one lattice that covers all its cells, and score all its 119 references against each copy. A
  copy on the full band is about 2.6e-6 s and a row 5.5e-8 s; with a lattice four times a patch (324 nodes,
  *guessed*) a particle costs about 3 ms, 2.5e-5 s a search, a quarter of the patch. The lattice is in the
  particle's axes, which is where the stored shift lives, but the cell's box is in the reference's: the form's
  agreement with `minimize_in_cell`'s box would have to be judged, as the screen's was.
- **A fused form** (*guessed*): the patch tile is memory traffic over arrays of 364 by 61 by 81 by 64 complex
  numbers. A kernel that keeps a search's nodes in registers would not make them. The toys' fused shift
  evaluation gained 3.0 to 4.2 times over its graph; nothing was measured for the patch, and this run added no
  kernel by contract.

### What is not known

- **Real data.** Every number is on synthetic particles: random rings with planted shifts in the bench, a
  phantom's noisy projections in the judged sets.
- **The neighbourhood modes.** The judged set has a neighbourhood case for the search; the workflow ran the dense
  table's map path only.
- **Several states.** The pool's split over states is not in the toy.
- **A CPU form's cost.** Neither form has a host route; whether rows of shifted particles would beat the
  Fourier-Bessel maps on SIMPLE's threads was not measured.
- **The solver.** The control is the toy's bounded Gauss-Newton where SIMPLE runs L-BFGS-B; the bars were frozen
  from it.
- **The first centring's range.** The disk case draws shifts from the map's prior; particles far outside it were
  not tried.

### What a visit to the card would time

Not measured here. On an NVIDIA card with MLX's CUDA backend, in this order:
1. the screen's sweep (`bench_polar_table suite=maps form=rows device=gpu`, pools 238, 1,466 and 2,500 on both
   grids), for the row's and the copy's seconds there;
2. `match` with `refine=map`, `map_rows` and `joint_rows` on both grids in brackets, at the process count the
   card's memory allows (a process peaks at 12.4 GB of MLX memory here, 23 GB of footprint);
3. the sub-suites `polar_shiftmap`, `eul_prob_tab` and `pftc_shsrch_grad_device`, which hold the forms to the
   host's maps and scans and replay the driver bit for bit: they would show whether the card's transforms pair
   columns as Metal's real transform does;
4. what the cache's release costs there, and whether the tile sizes (1 GiB of rows; 64 searches a patch tile)
   are the card's best.

## Reserved for the maintainer

Nothing below was decided. Each is laid out with what the run measured.

1. **Whether a kept layout becomes the GPU mode's default** (decision 19). L3 and L4 are faster than L1 on both
   grids (table at the top) and passed their admissions. Against: they are not SIMPLE's arithmetic cell by cell,
   the widths differ from SIMPLE's by 0.08 to 0.14 px in the mean, and they hold more of MLX's memory (33 and
   37 GB summed over three processes at their peaks, against 14 GB for L1). `refine=map` is the form whose digests contract 3 pins.
2. **Whether the chain (`hybrid`) takes it.** The chain refuses `map_rows` and `joint_rows` today. Its device
   reference route makes no host memos; the rows read the device's resident tiles and the patch reads the
   continuous evaluations' resident rings, so each would need its inputs made on that route. Not tried.
3. **Whether `refine=map_device` leaves.** It is 4.7 times slower than the host's maps and one process holds
   85 GB (page 13). The rows do on the device what it was meant to do. It is still the only device form of
   SIMPLE's own Fourier-Bessel arithmetic, and the tests hold it to the host's maps.
4. **Whether these forms are what integration builds first.** For: the screen is the larger share of both
   grids' passes, it stayed on both, and its admission is by outcome. For the patch: it halves the window's
   searches and finds the rotation more often than the alternating search. Against the patch as it is: its dense
   S1, and decision 14's shared patch, which by the model would cost a quarter. The host calculator is still made
   under `joint_rows` (temperatures, the disk's searches); integration would decide whether it needs one.

## Proposals for the skills and the instructions (not applied)

- `mlxf-modern-fortran`, "Traps": MLX's real transforms (`mlx_rfft`, `mlx_irfft`) pair columns on the GPU, so an
  entry's bits depend on its neighbours; use the complex transform where an entry must not depend on its batch.
- The same place: MLX caches the buffers of every size it has met; a device stage whose tile sizes vary without
  bound, or two stages with different sizes, need bounded shapes or a release of the cache.

## Text for the controller's records

**The roadmap's row (rank 2r):** Done, 2026-12-06 (`mlxf_joint_search`, report in
`completed/mlxf_joint_search_report.md`). The screen as rows of shifted particles stays on the window and the
disk (pass 1.78 and 2.70 times faster; admitted by decision 5's counts). The search as a patch of shifted
references stays on the window (1.52 times again; inside `JUDGED_BARS`), not on the disk (1.10). `match` at
`size=bench` takes `refine=map_rows`, `refine=joint_rows` and `screen=`. Last toy work; decision 19's questions
and integration's first form are open.

**The history's entry (2026-12):** *The joint search on the device (run `mlxf_joint_search`, from `6db1f8a`).*
Two device forms of SIMPLE's map path were built as graphs of MLX operations and both stayed. The screen: each
particle shifted to every point of the map's grid, one copy a shift shared by all references, a row of every
rotation a reference and shift; equal to the host's maps within 1e-6 at the coinciding rotations, admitted on
both grids by what the refinement ends with (pairs -76 against 154 and -94 against 142; particles 10 against 14
and 5 against 16); the window's pass 24.7 to 13.9 s, the disk's 22.7 to 8.4 s. The search: 81 shifted copies of
the reference at a quarter of the map's step, every rotation, one guarded quadratic step and one more row;
inside the frozen bars on three seeds and two cases; the window's pass 13.9 to 9.2 s; on the disk 1.10 times,
not used. Negative results: the patch on the disk; tiles of free shape (MLX's cache grew to 38 GB in 60
particles). Found on the way: MLX's real inverse transform makes a row's bits depend on its batch on the GPU;
two stages of different tile sizes hold each other's cached buffers; the workflow's disk at box 160 is 12 by 40.
Open: decision 19; what integration builds first.

**The commit message:**

```
Joint search on the device: the screen as rows of shifted particles, the window's searches as patches of shifted references (rank 2r)

Two device forms of SIMPLE's map path in the toys, as graphs of MLX operations; SIMPLE's forms, the library
and the oracles unchanged.

The screen (refine=map_rows): a particle's ring shifted to every point of the map's grid, one copy a shift
shared by every reference, one row of every rotation a reference and shift. Equal to the host's maps within
1e-6 at the coinciding rotations on the GPU and on MLX's CPU device; admitted on the window and the disk by
the pairs' and particles' counts after the refinement. The pass at three processes of ten threads: 24.7 to
13.9 s on the window, 22.7 to 8.4 s on the disk.

The search (refine=joint_rows): 81 shifted copies of the reference a quarter of the map's step apart at every
rotation, a guarded quadratic fit, one more row; minimize_in_cell's answer for a block's searches at once.
Inside JUDGED_BARS on every seed and case. The window's pass: 13.9 to 9.2 s. On the disk it gains 1.10 times
and is not used.

New: src/test/toys/polar/mlxf_toy_polarft_workspace_shiftrows.f90,
src/test/toys/polar/mlxf_toy_polarft_workspace_cellrows.f90,
doc/implementation_notes/completed/mlxf_joint_search_report.md. No file deleted.

Keys: refine=map_rows, refine=joint_rows and screen=window|disk of the workflow match at size=bench; form= and
pool= of bench_polar_table suite=maps. New named sub-suite eul_prob_tab_screen_judged. Pages 06 and 13 and
how2run_workflows.md updated. Plan and Progress: doc/implementation_notes/planned/mlxf_joint_search.md.
```

## The records

Under `/Users/hael/agent_runs/mlxf_joint_search/scratch/keep`. Each phase's list names every raw record of the
phase with its SHA-256 (digests, counts, unit costs, decision 5's counts per seed and grid, S1 to S4 per search,
the brackets' per-part and summary files, command lines, machine states).

| File | What | SHA-256 |
| --- | --- | --- |
| `records/phase0/SHA256SUMS_phase0.txt` (521 files) | the base: gate, counts, digests, the L0/L1 bracket, the judged control | `3b2fa6a92173226cd14083cf7bad42c04d72eb3674a82c8648e1fa52488ac6b8` |
| `records/phase1/SHA256SUMS_phase1.txt` (613 files) | the rows against the maps, the plants, the sweep and unit costs | `6ab001bbd46b8e1944edb99542a87ec5e876d9d331d48e2f306e5f2fb89b01a3` |
| `records/phase2/SHA256SUMS_phase2.txt` (1442 files) | decision 5's counts, the plants, the brackets for L3, the gathered form | `0129ef89690cb827d14cd7920f23ee100beb8dc6555db26d425532246f853e0a` |
| `records/phase3/SHA256SUMS_phase3.txt` (260 files) | decision 12's probe, acceptance 5, the judged set with the patch, the plants | `093f8a5c489c4fbcfe0c76b218383eabd54f2f6e7f85b0559f8193bd0ebb9657` |
| `records/phase4/SHA256SUMS_phase4.txt` (1165 files) | the brackets for L4, the judged set on the final form, the exploring runs | `c035fa44c217f7ca4311e7cd0d184b37b2f967cc2515c45fafda1910455a5fd2` |
| `records/phase5/SHA256SUMS_phase5.txt` (8 files) | the release gates, the final build | `d7f1fd81985263550ff99d12676ff09188528ef41ba56940f234befb9200f751` |
| `exe/mlxf_test_exec_phase0_release` | the base | `33e82c3be86b54b3c6f88c648099547600f3cd9a7c4efc29846c9cd64274d03b` |
| `exe/mlxf_test_exec_phase1_sweep_release` | Phase 1's sweep | `e85792afba977eaaf8f19c00482f9db8c8510e811fbbab3d264ae3dea9de9982` |
| `exe/mlxf_test_exec_phase2_release` | the end of Phase 2 (the final brackets for L3) | `960eb93fe218acfa0fa9ac58519233d3221014f811c9976ec647d4e242d6980b` |
| `exe/mlxf_test_exec_phase3_judged_release` | Phase 3's judged run | `870dabf537a0efd4513a96c84942a3a169de6b6b22070a0c5f0359a036c6635b` |
| `exe/mlxf_test_exec_phase4_bracket_release` | Phase 4's first brackets (both grids' searches on the device) | `945d8a562d58b4c72d4f3c5ca4df47938d88fad9286b382847fcd94c96752aeb` |
| `exe/mlxf_test_exec_phase4_release` | the end of Phase 4 (final brackets, the judged set) | `ee7840e0335c4ec5b336accd975165675e99de45027929e5474c38eccca8087b` |
| `exe/mlxf_test_exec_phase5_release` | the final tree (the same bytes) | `ee7840e0335c4ec5b336accd975165675e99de45027929e5474c38eccca8087b` |
