# The screen of shift maps as rows of shifted particles (run `mlxf_screen_rows`, M5 Ultra)

Status, 2026-12-05: **drafted; the 22 decisions of section 3 await the maintainer's ruling; not launched.**
Drafted on the maintainer's word after the read of the second Blackwell visit. On the shift maps: "I thought
SIMPLE was doing a joint solve when the disc is on and unless we do that on the GPU we will not be able to port the
matching at all, so it feels like we need to get that in". Then, on the proposal to bring K4's particle-side
lattice back and measure it at today's pools: "Reopen, draft plan". That word is the ruling the roadmap's
not-planned list asked for (its decision 21).

Base: `59b5f0b` (2026-12-05); every premise below was read there. SIMPLE was read at `3a4dbfd95` (its master on
2026-12-05) by file reads and `rg`; SIMPLE is never edited. Supersedes, for this form only: decision 2 of
[K4](../completed/mlxf_kernel_k4.md) (the bound of its decision-level test); K4's record stands as written.
Depends on: run `mlxf_fill_bc` committed (validated: yes, `d6bfb81` and `59b5f0b`); the M5 with no other run
(validated: yes on 2026-12-05).

## 1. Why

**Matching with the shift map on is four pieces in SIMPLE** (`shift_sigma > 0.01` under the Euclidean objective;
`simple_eul_prob_tab.f90`, `simple_strategy3D_srch.f90`): the dense rows at the stored shift; per particle a
coarse map of every rotation and shift for each reference of its pool (`gen_shiftmap`, `shiftmap_mode`: the disk
at a first centring or a wide prior, else the window); a search of rotation and shift in the cell of each of the
`projs_ns` best (`minimize_in_cell`); one joint solve a particle after the assignment (`minimize_joint`). The
second and third are a joint search of rotation and shift, and they are most of the time.

**Today's GPU mode does the first piece only.** *Measured* on the M5 (page 13: `match refine=map`, three parts of
ten threads, 480 particles, 1,466 maps and 119 searches a particle):

| Layout | Pass (s) | Rows | Screen | Searches |
| --- | --- | --- | --- | --- |
| L0, all on the host | 25.19, 25.51 | 0.589 | 13.7 to 14.0 | 10.9 to 11.0 |
| L1, the rows on the device | 24.75 | 0.053 | 13.7 to 14.0 | 10.9 |

The GPU gains 2 %. With the maps on the device as they are (`refine=map_device`) the pass is 4.7 times slower.
A port that leaves the screen and the searches on the host ports nothing of matching.

**The screen has a device form that was measured once and set aside.** K4 built the maps' cells from shifted
copies of the particle, which every candidate of that particle shares: 1.29 times the Fourier-Bessel graph (1.72
on the window, 1.21 on the disk), at 16 candidates a particle. It was not kept: its cells are not SIMPLE's (they
turn with the in-plane rotation), and it failed a decision-level test by two counts in 2 of 12 rows of 32 pairs
(4 against 2, 29 against 23), while summed over the rows it moved fewer start shifts than the control (98
against 108). The report left the test's meaning to the maintainer.

**Two things have changed since.** The pools are 1,466 references a particle (238 at the floor), not 16, and the
copies' cost is shared by all of them: a map is then 43 rows (window) or 351 rows (disk) of the dense score.
And the searches exist in the toys, so a screen can be judged by what SIMPLE keeps of it, after the refinement,
on a set large enough to tell a difference from noise.

**What it should give** (*derived* from the fill's measured device seconds, 1.2e6 rows in 0.053 s over three
parts; full band and with the draw, where the screen has half the shells and adds the copies and the
reductions):

| | Rows a map | Device, three parts (maps/s) | Host maps, three parts of ten (maps/s, *measured*) |
| --- | --- | --- | --- |
| Window | 43 | 5.3e5 | 7.05e4 |
| Disk | 351 | 6.4e4 | 1.34e4 |

On the bench's pass the screen would take about 1.3 s in place of 13.85 s, and the pass about 12.2 s against
L1's 24.75 s: 2.0 times. The searches are then 10.9 of 12.2 s, and the next plan's subject (section 4).
On the host the same form is expected near the Fourier-Bessel maps' cost or above it (*derived*: 43 and 351
scans of 1.10e-5 thread-seconds, 4.7e-4 and 3.9e-3 thread-seconds a map at the full band, against the maps'
4.3e-4 and 2.2e-3): it is built as the device form's reference and as the form SIMPLE could read on real data,
not for speed.

## 2. Contract

1. **The library does not change.** No public name of `mlxf`; no file under `src/core`, `src/defs` or
   `build/gen`.
2. **SIMPLE's maps stay.** The Fourier-Bessel maps, on the host and on the device, are not edited. With
   `refine=none`, `refine=map` and `refine=map_device`, and without the new keys, the workflows run the lines
   they run today and print the base's digests and counts.
3. **The form is an addition, named for what it does.** It has no counterpart in SIMPLE; the mirror ledger says
   so. No SIMPLE code is copied or linked; SIMPLE's rates are context and no ratio against them is a gate.
4. **No oracle's formula changes.** The new oracle entries are the existing loss of a map's band, evaluated at
   other points.
5. **No calibration is loosened to pass,** and the bars of decision 5 are frozen before the form's numbers are
   read.
6. **One MLX strategy.** The device form is MLX operations; no Metal or CUDA kernel source is added or changed,
   so the form runs on the CUDA backend as it stands. No environment variable is read.
7. **Off state.** The project without MLX builds and runs (`scripts/check_toy_offstate.sh --exec`); no host file
   gains an MLX name.
8. **Nothing crosses as code, and no default changes.** A kept form crosses as words (the report's "For SIMPLE").

### What the check found (2026-12-05, at `59b5f0b` and SIMPLE `3a4dbfd95`)

| Premise | Where |
| --- | --- |
| The toy's screen is one particle at a time: the pool `min(nrefs, max(2 projs_ns, screen_pool_size))` in the order of the distances at the origin, `gen_shiftmap` and `shiftmap_mode` on the pool, and per pooled reference the mode's loss, width, rotation and shift; the `projs_ns` lowest losses are refined | `mlxf_toy_eul_prob_tab.f90`, `map_screen` |
| The refinement starts each search from the mode's rotation and shift and searches the cell plus and minus one map step, cut by the limits and the disk; a row's entry changes when the search refined or beat the entry | the same file, `map_refine`; `mlxf_toy_pftc_shsrch_grad.f90`, `minimize_in_cell` |
| A map's mode is the largest log mass (the cell's log area, the prior on its radius, the tempered loss), and the width is taken in one frame, each rotation's cells turned by that rotation | `mlxf_toy_polarft_shiftmap_host.f90`, `reduce` |
| The grids: window 4 radii by 14 directions (56 cells, 43 distinct shifts, the first radius being the origin), disk 11 by 35 (385 cells, 351 distinct shifts); the maps' band is shells 2 to 31 of 2 to 62; 364 rotations | [K4](../completed/mlxf_kernel_k4.md), decision 3; `setup_shiftmaps` |
| The bench's map path puts every particle on the window (`WORKFLOW_MATCH_SHSIG = 1` pixel, under a third of `WORKFLOW_MATCH_TRS`); no key selects the disk | `mlxf_test_defs.f90` |
| The dense score's device form: resident reference tiles `(4nk, 2rt, pftsz+1, tiles)`, one real product a tile pair over the bins, an inverse real transform to the rows, K1's fused tail (a distance and a drawn rotation a pair; a variant writes every distance) | `mlxf_toy_polarft_workspace_score.f90`, `_tail.f90`, `_lists.f90` |
| K4's lattice submodule is not in the tree. Its text is in run `mlxf_kernel_k4`'s `review/phase_1.diff`, outside the checkout; "The form" below is the definition, and the run needs nothing else | [K4's report](../completed/mlxf_kernel_k4_report.md) |
| The fill plan's fixed-work search forms: F1 and F3 failed the frozen bars (F3 on S2, 0.6679 against 0.6265 pixels, at 7 times the control's host cost), F2 was not built | [its report](../completed/mlxf_toy_fill_catchup_report.md) |
| The judged set of the searches: the chain's noisy fixture at the bench's geometry, three seeds, `minimize_in_cell` as the control | `mlxf_polar_judged_fixture.f90` |

## 3. Decisions and rulings

Each is **recommended** as written unless it says otherwise; the maintainer rules them together.

**The form**

1. **The screen by rows of shifted particles** ("the rows form"; defined under "The form" below). Its points
   have SIMPLE's radii and SIMPLE's count of directions at every rotation; only the directions differ, turned by
   each rotation's angle. It is admitted by decisions 2 to 6 and kept by decision 17.

**What the form must agree with**

2. **Decisions after the refinement, paired with SIMPLE's cells.** K4 judged where the searches would start, in
   rows of 32 pairs, with a bound of the control plus one pair. Here the pass is run to its end (pool, modes,
   cutoff, the `projs_ns` best, `minimize_in_cell`, the row's update) on the same particles under each screen:
   - R, SIMPLE's cells;
   - R', SIMPLE's cells with every direction turned half a direction step: the lattice that differs most from
     R while being as good as R;
   - P, the rows form.
   The screens are double precision, from the oracle's loss on the maps' band; the searches are the toy's.
3. **Three quantities are judged,** each for a form F against R on the same particles:
   - G1, pairs refined under both: F's final loss above R's by more than 0.01 of the draw's log-probability
     (*read*: SIMPLE's `SHSRCH_JOINT_LOGP_TOL`). A lower loss is the better pose, so this counts harm.
   - G2, particles: the log of the row's summed posterior mass after the pass below R's by more than 0.01. It
     takes in the retention of references and the poses together.
   - G3, pairs with a width under both: widths differing by more than 10 % of R's (*chosen*).
4. **The set:** both grids; three seeds of the judged fixture with noise; 96 particles a seed and grid (*chosen*;
   288 particles and about 34,000 refined pairs a grid). The window case is the fixture's. The disk case is a
   first centring: every particle on the disk under the map's prior, its shift drawn from that prior (a normal
   of `shift_sigma`, 4.84 pixels, cut at the disk's 14.52). Phase 1 measures the seconds of one particle's
   screens and may lower the 96 to no fewer than 32 so that the set's screens take at most 3 h; below 32 is a
   stop.
5. **The bar is the control's count plus its sampling noise.** Per grid and quantity, pooled over the seeds, with
   c' the count of R' against R: P passes at `c' + 2 sqrt(2 c') + 1` or fewer (*derived*: two standard deviations
   of the difference of two such counts, and one item), and never fewer than a thousandth of the set (*chosen*).
   On no single seed may P exceed that seed's `c' + 3 sqrt(2 c') + 1`. The bars are computed from R and R'
   alone, written into Progress and into `mlxf_test_defs`, and then P is run; they are never moved.
6. **The form is admitted per grid.** A grid whose three bars P passes may use the form; a grid that fails keeps
   SIMPLE's maps. If both fail, the run ends with Phase 1's record and removes what it built.
7. **No oracle of the whole search domain.** The comparison is paired, and the loss itself says which of two
   poses is better. *Alternative:* a domain oracle (the cell oracle on the whole disk) would also say how often
   SIMPLE's own screen misses the best pose, a number for SIMPLE; about a day of the run. Not recommended here.
8. **Reported with them, judging nothing:** the counts where F is better than R; the overlap of the refined
   sets; the total variation between the rows' posteriors; the 99th percentile of the final shifts' distance
   and the rotations that differ; K4's T1 (start shifts more than a map step apart), for the line back to K4;
   the toy's host maps (SIMPLE's form in single precision) as a form against R; and P at half the directions,
   which shows how far the test tells lattices apart and whether SIMPLE's maps have slack.

**Building it**

9. **The host form first.** SIMPLE's precisions (single, the finishing sums in double), under the team, a
   particle's copies made once and scored against its pool by the block's kernel on the maps' band. It is the
   device form's reference and what SIMPLE could read on real data. Rule T does not gate it (decision 17 says
   when it stays).
10. **The device form is a graph on the resident tiles.** The band's part of the reference tiles is kept
    resident beside them for a reference generation; the copies, the product, the inverse transform and the
    reductions are MLX operations of one evaluation a tile. K1's tail is not changed and no kernel is added.
11. **The pool on the device: every resident reference is scored and the pool applied at the reduction.** A
    gathered form (list tiles of the pool) is built only if the dense form passes decision 17, and is kept only
    at 1.30 times the dense form at the floor's pool of 238 in the unit sweep.
12. **Tiles by a byte budget:** a tile's rows take at most 1 GiB (*chosen*). Each part's peak MLX bytes are
    recorded at one and three parts. Memory is reported and gates nothing.
13. **Widths for every pooled pair,** in the tile's graph; the driver applies its running cutoff as today. A
    second pass for the cutoff's survivors is built only if the profile puts the widths above 30 % of the
    screen's device seconds.
14. **Ties:** the lowest radius, then the lowest rotation, then the lowest direction (*chosen*; SIMPLE's
    radius-first order, which its cells no longer fix beyond the radius). An exact tie is planted and tested.
15. **The profile separates a copy's construction from a row's product and transform,** in seconds each: the
    inputs of a model for the searches (section 4).

**The workflow and the verdict**

16. **Two keys of the workflow `match` at `size=bench`.** `refine=map_rows`: the rows form's screen, on the
    host under `mode=cpu` (layout L0r) and on the device under `mode=gpu` (L3: rows and screen on the device,
    searches on the host). `screen=window|disk`, default `window`: the disk case is decision 4's, its particles
    set so that L0 takes 10 to 30 s at three parts of ten threads, and recorded. `bench_polar_table suite=maps`
    takes `form=fb|rows` and `pool=`.
17. **Rule T decides what is kept,** on each admitted grid, in brackets at three parts of ten threads (base,
    candidate, base; bases more than 5 % apart judge nothing):
    - the device form stays if L3 is at least 1.30 times L1;
    - the host form stays if the device form stays, or if L0r is at least 1.30 times L0 on a grid (a CPU
      finding for SIMPLE);
    - whatever does not stay is removed in Phase 4 from the phase-start text, and if nothing stays, so are the
      set, the tester and the oracle's new entries. The numbers are the record.
18. **The unit sweep** (reported): maps a second at pools of 238, 1,466 and 2,500, on both grids, at one and
    three parts, for the host maps, the host form and the device form.
19. **The workflow's pass is judged once more:** G1 and G2 of an L3 pass against an L1 pass of the same
    particles, against decision 5's bars scaled to the pass's counts. A failure here with Phase 3's passing is
    a stop (the form and its use disagree).
20. **`refine=map_rows` is no default.** Whether it becomes the GPU mode's default, and whether the chain takes
    it, is the maintainer's at the read.

**What follows**

21. **For SIMPLE:** the report gives the form in words; the routines it would sit behind (`gen_shiftmap` and
    `shiftmap_mode` in `fill_tab_range`'s map path) and the commit they were read at; G1 to G3 beside the
    control's; maps a second on both routes and grids; what is not known (real data; the neighbourhood modes).
22. **For the card:** nothing is measured there by this run. The report lists what a visit would time
    (`match refine=map_rows` on both grids at one part of 48 threads and at six of eight, each part's peak
    bytes against its share of the card).

### The form

For a particle with band spectra `X(k, m)` (the particle times its CTF; shells `k` of the maps' band, bins `m`
of the ring's transform) and a map's distinct shifts `u_j` (radius `rho_j`, direction `alpha_j`), in the
particle's axes:

- **Copies.** The ring samples of `X` (an inverse transform over the bins) are multiplied by the shift's phase
  at each ring angle `theta`, `exp(-i z sin(theta - alpha_j))` with `z = 2 pi k rho_j / box`, and taken back to
  bins. One copy a distinct shift, shared by every reference.
- **Rows.** For a reference `c`, its weighted band terms against a copy give, by one inverse real transform
  over the bins, the cross term at every rotation. With the reference's power under the rotated CTF, which does
  not depend on the shift and is made once a pair, the loss is `L(c, j, r) = 1 + (refpow(c, r) - cross(c, j, r))
  / ptclpow`, the maps' own.
- **Where a point is.** `L(c, j, r)` is the loss at rotation `r` and at the shift `u_j` turned by rotation `r`'s
  angle, in the reference's axes: SIMPLE's cell when that angle is a whole number of direction steps, and
  between SIMPLE's cells otherwise. The sign and the sense of the turn are pinned by the oracle (acceptance 2),
  not by this text.
- **Mode.** The largest log mass over `(j, r)`: the cell's log area and the prior at `rho_j`, minus the tempered
  loss; ties by decision 14. The screen returns its loss, its rotation and its shift in the reference's axes.
- **Width.** SIMPLE's, at the physical temperature about the physical mode. Its frame is the one the copies are
  shifted in, so a shift's weight is the sum of its row's weights, and the origin's weight counts once for each
  direction.

## 4. Not in this plan

- **The searches on the device.** They become the largest stage if this passes. A rows form of a search (a fine
  patch of copies about the mode) meets F3's record: it failed S2 on two seeds on the host. Decision 15's unit
  costs and that record are the next plan's start; `JUDGED_BARS` judges it.
- The joint solve after the assignment (one a particle; about 1 % of the searches' count).
- The neighbourhood modes, the chain `hybrid`, the 2D sizes.
- A fused reduction of the rows, or any kernel source. A change to K1's tail.
- Any measurement on a Blackwell card; the visit's open items (memory between stages, K1 and K3 at six parts,
  FFTW's plans) are rank 5c's.
- Any change to SIMPLE, and SIMPLE's integration (rank 4).

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts on both devices; L0 and L1 in a bracket; the model's inputs |
| 1 | new oracle entries; tests-only | the entries against direct evaluation; the replay against the driver; the bars frozen; the plants fail; decision 6 |
| 2 | new addition, host | the cells against the oracle; decision 5's bars with the host form; the team's bytes |
| 3 | new addition, device | the device form against the host form on both MLX devices; the bars again; the seam's cycles |
| 4 | tests-only (the workflow, the bench); measurement; deletions | contract 2's digests; the counts a particle; decisions 17 and 19 |
| 5 | documents; the report | the release gates; the report |

**The common gate,** at every phase's end that changed code: Debug and Release from scratch with warnings as
errors and no warning; the fast gate in both, with the GPU, every entry passing; `scripts/check_tree.sh`;
`scripts/restyle_fortran.py` and `scripts/format_use_blocks.py` on every Fortran file touched;
`scripts/check_toy_offstate.sh --exec`. A test run outside CTest has `MLX_ENABLE_TF32=0`. Phase 5 adds
`scripts/check_embed.sh`, `scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. **The base (Phase 0).** The gate's counts; L0 and L1 on the window within 5 % of page 13's rows, or the
   difference explained; the fill's device seconds and rows; the model of section 1 written again from them.
2. **The oracle's entries (Phase 1).** A table at R's points equals `map_cell`; at R' and P's points it equals
   the pair's loss evaluated one point at a time, to 1e-12 relative (*chosen*: double precision), on the
   oracle's fixtures of both grids; a turn of zero gives R's bytes. The widths under a turn of zero equal
   `map_width`.
3. **The replay (Phase 1).** With the toy's host maps as the screen, the replay's rows, refined entries and
   counts equal the driver's bytes on one seed and both grids.
4. **The controls and the bars (Phase 1).** R' against R on every seed and grid, the bars of decision 5 in
   Progress and in `mlxf_test_defs`, before P is run; then P's G1 to G3 and decision 6's verdict per grid.
5. **The host form (Phase 2).** Its cells inside `POLAR_MAP_CAP_L2`, `_LOG` and `_VAR` of the oracle's P table;
   G1 to G3 with it in P's place inside the frozen bars; the same bytes at teams of 1 and 10.
6. **The device form (Phase 3).** Against the host form inside the constants that hold the device's maps to the
   host's today, on the GPU and the CPU device; G1 to G3 through it inside the frozen bars; 100 cycles of the
   form in sub-suite `seam` with no handle left.
7. **The workflow (Phase 4).** Contract 2's digests and counts; with `refine=map_rows`, at least 238 maps and
   exactly 119 searches a particle on the window; decision 17's brackets and decision 19's counts in Progress.

**Planted violations,** each shown to fail its named check and removed: a table with the turn's sense reversed
(acceptance 2); a screen whose every mode is put two map steps outward (G1); a screen that keeps the `projs_ns`
worst of its pool (G2); widths times 1.5 (G3); a pool one reference short (acceptance 3); a device form whose
origin counts once in the width (acceptance 6).

**Reported, not gated:** every time; decision 8's quantities; the unit sweep; each part's peak bytes; the
profile's shares; P at half the directions. **Reserved for the maintainer:** whether the form is offered to
SIMPLE, and whether SIMPLE's CPU route would then run it or keep its maps; the default of the GPU mode and the
chain's use; a host form that is slower than the maps on the disk; the card's list.

## 7. Common rules and stop conditions

- No file outside the table. A file the phase's own scope needs gets its row first, with the reason in Progress.
- No seed, fixture or count changed to pass. Git is read-only: nothing is committed or pushed.
- No new key but decision 16's. No kernel source. Nothing under `src/core`.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.
- Every number carries its origin (*measured*, *derived*, *exact*, *read*, *chosen*, *guessed*).
- One heavy job of the run at a time; nothing else of the run's runs while a bracket is timed.
- Phases 1 to 4 save the phase-start text of every file they touch under `scratch/keep/phase_start/<phase>/`
  before their first edit; a removal restores from it.
- The run starts from the commit that holds this plan with its rulings, and takes nothing from master while it
  runs.

**Stops** (what was found, its smallest case, the options and a recommendation):

- a premise of section 2 that the code contradicts, in either repository;
- a digest or a count of contract 2 that moves;
- the control R' above 25 % of the pairs in G1 on a grid (*guessed*: the lattice would then be no detail, and
  decision 5's bar would pass anything);
- the set below 32 particles a seed and grid under decision 4's time limit;
- a host or device form outside its caps for a reason other than rounding;
- a kernel source, or a file under `src/core`, that would have to change;
- decision 19's failure.

Decision 6's "both grids fail" is an exit, not a stop. No ruling may waive: zero warnings in both builds; the
off-state check; contract 2's digests; the bars frozen before P is run; SIMPLE unedited.

## 8. Phases

Time boxes are *guessed*; a box that is reached is written into Progress with what is left, and the run stops for
a ruling if what is left needs more than half the box again.

### Phase 0: the base (box: 2 h)

Build Debug and Release, run the common gate, record every suite's assertion count on both devices and keep the
Release executable. Run `match refine=map` at three parts of ten threads on both routes in a bracket and the
`refine=none` digests twice. Record the fill's rows and device seconds, the host maps' rates on both grids, and
section 1's model from them. Read section 2's table again.

Exit: the gate's result, the counts, the digests, the bracket and the model are in Progress; no premise failed.

### Phase 1: the test, its controls and the form's admission (box: 8 h)

The oracle's entries (a map's table at points turned per rotation, its widths under the turn) with their
self-checks in `oracle_polar`. The paired set and the replay of the pass. The cost of one particle's screens and
decision 4's count. R' against R on every seed and grid; the bars frozen. The plants. Then P, P at half the
directions and the toy's host maps as forms; decision 6.

Exit: acceptances 2 to 4 and the plants in Progress; a verdict per grid. If both grids fail: the phase's files
restored, the report written from Progress, the run ends.

### Phase 2: the host form (box: 6 h)

The calculator takes a form of its maps (an addition); `gen_shiftmap` and `shiftmap_mode` dispatch on it; the
host route of the rows form; the driver reads the modes' shifts from the calculator, so it does not know the
form. Sub-suite `polar_shiftrows` (fast) and the judged sub-suite (named only).

Exit: acceptance 5; the ledger's lines; the host form's thread-seconds a map on both grids.

### Phase 3: the device form (box: 10 h)

The band tiles, the tile's graph and its reductions in a device submodule of the workspace; the tile plan of
decision 12; the profile of decision 15; the unit sweep of decision 18 through `bench_polar_table suite=maps`.

Exit: acceptance 6; the sweep's table and each part's peak bytes in Progress.

### Phase 4: the workflow and the verdict (box: 6 h)

`refine=map_rows` and `screen=` in the workflow and in `scripts/run_workflow.sh`; the driver screens a block's
particles through the form; the brackets of decision 17 on each admitted grid; decision 19; decision 11's
gathered form if its condition holds. Then what does not stay is removed, and the gate run again.

Exit: acceptance 7; decision 17's table; the tree holds what stays and nothing else.

### Phase 5: the record (box: 4 h)

Pages 06 and 13 for what stays (a result that moves a measured number updates its page);
`doc/how2s/how2run_workflows.md` for the keys; the report `mlxf_screen_rows_report.md` with "For SIMPLE"
(decision 21), "For the card" (decision 22), the next plan's unit costs (decision 15), what is reserved, and the
commit message with the new files by name; the release gates.

Exit: the report; the gates' results; Progress complete.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_screen_rows.md` | Progress | all |
| `src/test/oracles/mlxf_oracle_polar_shiftmap.f90`, `mlxf_oracle_polar_objfun.f90`, `mlxf_oracle_polar_tester.f90` | a map's table and widths at turned points; every rotation's loss at a shift, if no entry gives it; their self-checks | 1 |
| `src/test/toys/polar/mlxf_polar_screen_fixture.f90` (new) | the paired set, the three screens and the replay of the pass | 1 to 4 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftrows_tester.f90` (new) | sub-suites `polar_shiftrows` and `polar_shiftrows_judged` | 1 to 4 |
| `src/test/toys/polar/mlxf_polar_judged_fixture.f90` | the fixture's making shared with the paired set; the disk case | 1 |
| `src/test/framework/mlxf_test_defs.f90`, `mlxf_test_registry.f90` | the set's constants and frozen bars; the forms' codes; the sub-suites' rows | 1 to 4 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_shiftmap.f90`, `mlxf_toy_polarft_shiftmap_mlx.f90` | the form's selector and the dispatch of `gen_shiftmap` and `shiftmap_mode` | 2, 3 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftrows_host.f90` (new) | the host route of the rows form | 2 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lifecycle.f90`, `mlxf_toy_polarft_workspace_shiftmap.f90` | the device form's interfaces, the band tiles' lifetime, the dispatch | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftrows.f90` (new) | the device form: band tiles, the tile's graph, its reductions | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_lists.f90` | the pool's list tiles on the band, under decision 11 only | 4 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90`, `mlxf_toy_eul_prob_tab_tester.f90` | the screen reads the modes' shifts from the calculator; a block's particles screened through the form | 2, 4 |
| `src/test/toys/mlxf_toy_seam_tester.f90`, `scripts/toy_seam.txt`, `scripts/toy_mirror.txt` | the form's cycles; the new modules' sides; the additions' lines | 2, 3 |
| `test/offstate/mlxf_offstate_exec.f90` | the host form's entry, where the block's is | 2 |
| `src/test/bench/mlxf_bench_workflow_match.f90`, `mlxf_bench_workflow.f90`, `mlxf_bench_polar_table.f90` | `refine=map_rows`, `screen=`; `form=`, `pool=` | 3, 4 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | the keys and their refusals; the layouts' names | 4 |
| `test/CMakeLists.txt` | the area's budget, if the new sub-suite moves it | 2, 3 |
| `doc/code_base_map.md` | regenerated | 1 to 4 |
| `doc/algorithms/06_polar_matching.md`, `doc/algorithms/13_cpu_and_gpu.md`, `doc/how2s/how2run_workflows.md` | what stays, with its measured numbers; the keys | 5 |
| `doc/implementation_notes/completed/mlxf_screen_rows_report.md` (new) | the report | 1 (on the exit), 5 |

## Progress

Nothing yet: the plan is not ruled.
