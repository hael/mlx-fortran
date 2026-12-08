# The toys against SIMPLE before rank 4: the last cross-check

Asked by Hans on 2026-12-07 ("one last pass cross-comparing the toys vs. SIMPLE and check if there are any discrepancies
we should be closing before the integration work starts"). Read on the M5 at mlx-fortran `c623ce0` and SIMPLE
`origin/master` at `39b91ae44` (the local master equal to it), read-only in SIMPLE. No build or run: the check is of
code and records.

**Result.** No discrepancy in definition that changes an answer beyond float32 rounding stands between the toys and
SIMPLE in what rank 4 transcribes (the dense rows and the screen as rows). One gap is SIMPLE's own and shared by the
toys: a particle whose dense row has no valid distance still goes through the map path, with the whole bank as its pool
(section 3); closed in SIMPLE on Hans's word the same day (`45d64a3a0`) ("Yes, fix in SIMPLE"), with a test.
Records had gone stale, most from Hans's rebase of SIMPLE's master; fixed on both sides (section 5).

## 1. What SIMPLE changed since the mirror's pin

The mirror ledger (`scripts/toy_mirror.txt`) reads SIMPLE at `ffe9b60a9`. Since then 34 commits; 9 touch the files the
ledger names:

| SIMPLE commit | What | Toys |
| --- | --- | --- |
| `b66825d40` | a table row without a valid distance commits nothing (`unassign`) | the assignment is not modelled; nothing to take |
| `34fdc8275` | the PCG walk's sample location inline (`row_sample_loc`), plane_loc's expression word for word | the toy's `plane_loc` is the same expression; nothing to take |
| `9238515c3` | the toy's F0 in SIMPLE's dense map path (`dmins`, `origin_corr`) | the toy's own form, the patch identical to `a8b82df33`, which the rebase replaced |
| `8d97be19d`, `3a4dbfd95` | F0 in the 2D, neighbourhood and classic map paths (`gen_posterior_val`'s `dmin`, `note_origin_best`) | the toys' classic and neighbourhood drivers have no map path; nothing to take |
| `de5630b5b` | the dense table's screen as rows of shifted particles on the CPU (`simple_polarft_shiftrows.f90`) | the toy's device rows are that form; section 2 |
| `31071bf88`, `bd7f60c43`, `ca3a7ff00` | postprocessing, solve reports, spherical FSC (`zero_env_background`'s `usable`, `report_rec_solve`, `end_accum`'s `keep_rhs`, `same_window`, `insert_cone_from_fsc`'s arguments) | none of them mirrored or in rank 4; the toy's `end_accum` already omits the optional `d_raw` |

The projector, the Cartesian calculator, the PCG solver, the continuous solve beyond F0 and the classic strategies
beyond F0 did not change.

## 2. The toy's device rows against SIMPLE's CPU rows

Rank 4's decision 18 makes `simple_polarft_shiftrows.f90` the definition where the toy's rows differ, and asks for the
list in its Phase 0. Read line by line (`mlxf_toy_polarft_workspace_shiftrows.f90` against
`simple_polarft_shiftrows.f90` and `finish_particle_map` at `de5630b5b`):

| Item | SIMPLE (CPU) | Toy (device) | Verdict |
| --- | --- | --- | --- |
| The copies' grid | the origin once, then radius by radius every direction, `get_shift(ir, ia)` = rho (cos alpha, sin alpha), alpha = 2 pi (ia - 1) / nalpha; the lattice must start at the origin | the same distinct shifts; a first radius above zero also allowed | same |
| The band | the memos' rows 1..nkb and nk+1..nk+nkb, kfromto(1) to the map's kstop | `map_kstop(imap)`, the same rows | same |
| The loss | 1 + out rnorm, rnorm = 1 / (band power x 2 nrots), FFTW's unnormalised c2r | 1 - (cross - refpow) / band power, MLX's normalised irfft | same up to rounding |
| The mode | the largest ct - temp loss_min a row, ct = log area - prior_w rho^2, in double | the same log mass in float32 | rounding; a float32 near-tie may pick another cell |
| The mode among exact ties | the first copy (lowest radius, then lowest direction), then the first rotation in it | the lowest radius, then the first rotation, then the lowest direction | differs on exact ties at one radius only |
| The origin's weight | log nalpha in the width's mass, none in the mode | the row counted nalpha times in the width, once in the mode | same |
| The 40-nat cuts and the running peak | a row is dropped 40 nats below the running physical peak, a point 40 below its row's best | a point is dropped 40 nats below the pair's physical peak | SIMPLE keeps a superset; the points only SIMPLE keeps are each below e^-40 of the peak, at most nsh x nrots of them: under 1e-12 of the mass |
| The width | sqrt of the second moment less the squared mean, about the origin, in double | the same moments about the physical mode, in float32 | the same quantity; the toy's form is the better conditioned in float32 |
| The width budget | every pooled pair's width, dropped (-1) where its loss exceeds the state's worst best so far, in the pool's order | the same cutoff replayed in the pool's order | same |
| The frame turn | `shift_ptcl2ref(sh, get_rot(irot))` = rho (cos(alpha - rot), sin(alpha - rot)) in single precision | the same angle in double | same up to rounding |
| Temperatures | one tempered and one physical (tempered / prob_beta) a particle | a pair's own, here the particle's | same in use |
| A pair without a finite loss | stops (`shiftrows_screen`) | no check: the reductions take what the rows give | section 3 |

**Recommendation.** Nothing to change in the toys. In the transcription, take SIMPLE's order among exact ties (the best
direction of the radius first, then the first rotation in it), which costs nothing on the device and makes the two
routes agree on a degenerate pair; keep the device's single global cut and its moments about the mode, and write both
into the plan's "For mlx-fortran" list as permitted differences. The outcome check against the CPU rows should expect
the mode to move on float32 near-ties.

## 3. A gap in SIMPLE: the map path of a particle without a valid distance

`b66825d40` stops the assignment from committing a pose for a particle whose dense row has no valid distance (its
prepared image is broken: every distance non-finite or at the huge marker). The fill before it does not know: after the
dense rows, `fill_tab_range` calls `finish_particle_map` for every particle (`simple_eul_prob_tab.f90:525-526`) with no
test of the row. There `screen_pool_size` (`simple_eul_prob_tab_utils.f90:2785`) gets distances that are all equal or
not numbers: equal weights give 99 % of the bank (`SCREEN_QUANTILE`), a sum that is not a number the whole bank (with
several states, the pool is divided over the states' blocks). So the screen makes the particle's copies and scores
nearly every reference, `minimize_in_cell` refines the `projs_ns` best, and the assignment then discards all of it.
Where the memo holds a NaN, `shiftrows_screen` may stop the run ("no finite loss in a pair's rows") or reduce rows of no
meaning, depending on how the compiler's `min` treats a NaN. Read, not run: how often such particles occur is not known
here.

For the device route the whole bank as one particle's pool is the worst case of the tile budget (decision 29).
**Recommendation:** in SIMPLE, `finish_particle_map` returns at once when the particle's row has no valid distance (the
rows stay the dense rows; the assignment unassigns it as now), with a test beside `b66825d40`'s; the device route then
inherits the rule from the driver it shares (the pool is the host's, decision 19). The toys mirror the pool's rule and
would do the same, but take nothing under the stop on toy work.

**Closed** (2026-12-07, Hans: "Yes, fix in SIMPLE"; SIMPLE `45d64a3a0`): `finish_particle_map`
returns at once when no distance of the particle's row is finite and below the 0.1 huge marker (the test
`assign_rows` uses), so the particle gets no pool, screen or refinement and is not counted as a disk particle; the
dense rows stay the block's and the assignment unassigns it as before. `test_map_path_invalid_row` in
`simple_pftc_inplane_tester.f90` runs the dense table's fill on the map path (disk) on the phantom fixture: the valid
particle is screened and refined; with its prepared image a NaN every distance is invalid, and the fill makes no
screen, no minimisation and no refined entry. Without the guard the same test stops the executable in
`shiftrows_screen` ("no finite loss in a pair's rows", gfortran Release on the M5): a particle whose prepared image is
not a number stops a whole run today, not only a wasted pool. With it, in a Release build on the M5:
`unit_pftc_align2D3D` 8146 of 8146 assertions, SIMPLE's fast gate 15 of 15, no compiler warning. The refine3D policy, the probabilistic skill and rank 4's plan say so.

## 4. What stays apart, by earlier rulings

- SIMPLE's quadratic B-spline gather (`612a93509`, its centre coefficient subtracted) is production's gather since
  2026-12-01 and still not taken by the toys, waiting for Hans's check. Rank 4 does not move the gather to the
  device, so it does not block rank 4; it blocks any later class that does.
- The toys' host route still screens by maps (SIMPLE's form before `de5630b5b`), as the oracle of the device rows;
  the CPU rows exist only in SIMPLE and are rank 4's reference there (its decision 20). No toy or oracle is added
  for them (the stop of 2026-12-05).
- Several states and the seeded path are not modelled in the toys; rank 4's plan splits the pool over the states on
  the host and leaves the seeded path out.
- The patch on the window (crossing 17) is the device's only: SIMPLE dropped its CPU patch in `de5630b5b`; it is
  rank 4's held last phase.

## 5. Records gone stale

Hans pulls SIMPLE's master with a rebase, so hashes of commits that were local when cited no longer exist there.

| Record | Stale | Now | Status |
| --- | --- | --- | --- |
| `scripts/toy_mirror.txt`, header | `a8b82df33` (F0 in SIMPLE) | `9238515c3`, the same patch | fixed here |
| `scripts/toy_mirror.txt`, `set_screen_rows` and the map path's paragraph | SIMPLE's screen as `gen_shiftmap` and `shiftmap_mode` a pair | `shiftrows_copies` and `shiftrows_screen` since `de5630b5b` | fixed here |
| roadmap row 4, crossings rows 9 and 21 | rank 4's plan awaiting its commit; the pin `5cab4f524` | committed as `39b91ae44`; the pin `ffe9b60a9` | fixed here |
| SIMPLE's plan, header and the code check's heading | base `df6812bd8` | `5bc720ee1` with the guard of section 3; the citations of `finish_particle_map` moved by the guard; decision 18's list from section 2 | fixed in SIMPLE `45d64a3a0` |
| SIMPLE's plan, its history in mlx-fortran's records | `302f78766`, `4b52ced88` | `2b3e82860`, `39b91ae44` | cited in this repository's history only, which keeps what was true then |
