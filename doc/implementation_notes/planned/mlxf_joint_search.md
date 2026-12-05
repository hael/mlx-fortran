# The joint search of rotation and shift on the device: the last toy work (run `mlxf_joint_search`, M5 Ultra)

Status, 2026-12-05: **ruled ("Go as recommended": the 20 decisions of section 3 stand as written); run
`mlxf_joint_search` on the M5 Ultra, launched from the commit that holds this file.**
Drafted on the maintainer's word after the read of the second Blackwell visit. On the shift maps: "I thought
SIMPLE was doing a joint solve when the disc is on and unless we do that on the GPU we will not be able to port the
matching at all, so it feels like we need to get that in"; on bringing K4's particle-side lattice back: "Reopen,
draft plan" (the roadmap's decision 21). A first draft of the same day (`mlxf_screen_rows.md`, committed as
`aa95447`: 22 decisions, new oracle entries, a paired set in double precision, a host twin of the form) was
withdrawn and is replaced by this file on his answer: "I think we should stop with toys
and oracles. Once we get this dev sorted it will be integrations time and we will move into SIMPLE for
development of GPU code", and "We need to fix the joint search, though. We cannot move forward without it" (the
roadmap's decision 22). This plan is that exception, and the last of its kind.

Base: the commit that holds this file with its ruling, whose parent is `aa95447` (2026-12-05); between it and
`59b5f0b` only documents changed, and every premise below was read at `59b5f0b`. SIMPLE was read at
`3a4dbfd95` (its master on 2026-12-05) by file reads and `rg`; SIMPLE is never edited. Supersedes, for the
screen's form only: decision 2 of [K4](../completed/mlxf_kernel_k4.md) (the bound of its decision-level test);
K4's record stands as written.
Depends on: run `mlxf_fill_bc` committed (validated: yes, `d6bfb81` and `59b5f0b`); the M5 with no other run
(validated: yes on 2026-12-05).

## 1. Why

**Matching with the shift map on is four pieces in SIMPLE** (`shift_sigma > 0.01` under the Euclidean objective;
`simple_eul_prob_tab.f90`, `simple_strategy3D_srch.f90`): the dense rows at the stored shift; per particle a
coarse map of every rotation and shift for each reference of its pool (`gen_shiftmap`, `shiftmap_mode`: the disk
at a first centring or a wide prior, else the window); a search of rotation and shift in the cell of each of the
`projs_ns` best (`minimize_in_cell`); one joint solve a particle after the assignment (`minimize_joint`). The
second and third are the joint search, and they are nearly all of the time.

**Today's GPU mode does the first piece only.** *Measured* on the M5 (page 13: `match refine=map`, three parts of
ten threads, 480 particles, 1,466 maps and 119 searches a particle):

| Layout | Pass (s) | Rows | Screen | Searches |
| --- | --- | --- | --- | --- |
| L0, all on the host | 25.19, 25.51 | 0.589 | 13.7 to 14.0 | 10.9 to 11.0 |
| L1, the rows on the device | 24.75 | 0.053 | 13.7 to 14.0 | 10.9 |

The GPU gains 2 %, and with the maps on the device as they are (`refine=map_device`) the pass is 4.7 times
slower. Integration that carries only the rows carries nothing of matching.

**Both pieces can be rows of the dense score, with shifted copies made on the device.**

- *The screen.* K4 built the maps' cells from shifted copies of the particle, which every reference of its pool
  shares: 1.29 times the Fourier-Bessel graph at 16 candidates a particle. It was set aside because its cells
  turn with the in-plane rotation and it failed a test of start shifts by two counts in 2 of 12 rows of 32
  pairs, while summed it moved fewer than the control (98 against 108). Today's pools are 1,466 references, and
  a map is 43 rows (window) or 351 rows (disk).
- *The searches.* The fill plan's fixed-work forms were costed with shifted memos made on the host, and its
  local map (F3) missed the corners of the cell's box (the same 0.66792 pixels on every miss). A square patch of
  shifted copies of the reference, made on the device, covers the box with its corners at every rotation.

**What it should give** (*derived*; Phase 0 writes it again from its own numbers):

| Stage of the bench's pass | Host today (s, *measured*) | Device (s) | From |
| --- | --- | --- | --- |
| Screen, 3.0e7 rows | 13.85 | 1.3 to 3.6 | the fill's 1.2e6 rows in 0.053 s; K4's particle-side 1.2e-7 s a row at 16 candidates |
| Searches, 57,120 of 82 copies and rows | 10.9 | about 6.5 | K4's reference-side 6.8e-7 s a copy and row on half the band, doubled |

The pass would go from 24.75 s to between 7.8 and 10.1 s. The searches' figure is thin: Phase 3 measures the
unit cost before it builds the form and leaves Part B if the form cannot pass (decision 12).

## 2. Contract

1. **The library does not change.** No public name of `mlxf`; no file under `src/core`, `src/defs` or
   `build/gen`.
2. **No new toy, oracle, fixture module or host twin.** The work is two device submodules of the polar
   workspace, their dispatch, and extensions of files that exist. `src/test/oracles` is not touched.
3. **SIMPLE's forms stay.** The Fourier-Bessel maps and the host searches are not edited. With `refine=none`,
   `refine=map` and `refine=map_device`, and without the new keys, the workflows run the lines they run today
   and print the base's digests and counts.
4. **The device forms are additions, named for what they do,** and the mirror ledger says so. No SIMPLE code is
   copied or linked; SIMPLE's rates are context and no ratio against them is a gate.
5. **No calibration is loosened to pass.** `JUDGED_BARS` are the numbers frozen on 2026-12-04.
6. **One MLX strategy.** Both forms are MLX operations; no Metal or CUDA kernel source is added or changed, so
   they run on the CUDA backend as they stand. No environment variable is read.
7. **Off state.** The project without MLX builds and runs (`scripts/check_toy_offstate.sh --exec`); no host file
   gains an MLX name.
8. **Nothing crosses as code, and no default changes.** What is kept crosses as words (the report's "For
   SIMPLE"); its CPU forms, and its read on real data, are SIMPLE's at integration.

### What the check found (2026-12-05, at `59b5f0b` and SIMPLE `3a4dbfd95`)

| Premise | Where |
| --- | --- |
| The toy's screen is one particle at a time: the pool `min(nrefs, max(2 projs_ns, screen_pool_size))` in the order of the distances at the origin, `gen_shiftmap` and `shiftmap_mode` on the pool, and per pooled reference the mode's loss, width, rotation and shift; the `projs_ns` lowest losses are refined | `mlxf_toy_eul_prob_tab.f90`, `map_screen` |
| The refinement starts each search from the mode's rotation and shift and searches the cell plus and minus one map step in the reference's axes, cut by the limits and the disk, at every rotation; a row's entry changes when the search refined or beat the entry; the origin's best comes from the row | the same file, `map_refine`; `mlxf_toy_pftc_shsrch_grad.f90`, `minimize_in_cell` |
| A map's mode is the largest log mass (the cell's log area, the prior on its radius, the tempered loss), and the width is taken in one frame, each rotation's cells turned by that rotation | `mlxf_toy_polarft_shiftmap_host.f90`, `reduce` |
| The grids: window 4 radii by 14 directions (56 cells, 43 distinct shifts, the first radius being the origin), disk 11 by 35 (385 cells, 351 distinct shifts); the maps' band is shells 2 to 31 of 2 to 62; 364 rotations | [K4](../completed/mlxf_kernel_k4.md), decision 3; `setup_shiftmaps` |
| The bench's map path puts every particle on the window (`WORKFLOW_MATCH_SHSIG = 1` pixel, under a third of `WORKFLOW_MATCH_TRS`); no key selects the disk | `mlxf_test_defs.f90` |
| The dense score's device form: resident reference tiles `(4nk, 2rt, pftsz+1, tiles)`, one real product a tile pair over the bins, an inverse real transform to the rows; list tiles gather listed references from the resident ones | `mlxf_toy_polarft_workspace_score.f90`, `_lists.f90` |
| The host calculator scans every rotation at a shift (`gen_objfun_vals`); the device's continuous evaluations reach the workspace through a glue submodule | `mlxf_toy_polarft_grad.f90`, `mlxf_toy_polarft_grad_mlx.f90` |
| The judged set: the chain's noisy fixture at the bench's geometry, three seeds, cases `dense` and `neigh`, 2,000 searches each, the control and F0 beside the oracle of the cell, the frozen `JUDGED_BARS` | `mlxf_polar_judged_fixture.f90`, `mlxf_test_defs.f90` |
| K4's lattice submodule is not in the tree; its text is in run `mlxf_kernel_k4`'s `review/phase_1.diff`, outside the checkout. "The forms" below are the definitions, and the run needs nothing else | [K4's report](../completed/mlxf_kernel_k4_report.md) |

## 3. Decisions and rulings

Ruled together by the maintainer on 2026-12-05: "Go as recommended". Each stands as written; what the
plan reserves for him (section 6) is not ruled by it.

**Scope and yardsticks**

1. **One run, two parts:** Part A the screen (Phases 1 and 2), Part B the searches (Phases 3 and 4). The joint
   solve after the assignment stays on the host (one a particle against 119 searches).
2. **The yardsticks are what exists.** For the screen: SIMPLE's maps as the toy's host route runs them. For the
   searches: the judged set and `JUDGED_BARS`. For speed: rule T at 1.30. The verdict on real data is SIMPLE's.

**Part A, the screen**

3. **The screen by rows of shifted particles** (defined under "The forms"). Its points have SIMPLE's radii and
   SIMPLE's count of directions at every rotation; the directions are turned by each rotation's angle.
4. **Its cells are checked where the two lattices coincide.** At a rotation that is a whole number of direction
   steps the form's points are SIMPLE's cells: 14 rotations on the window (every 26th), 7 on the disk (every
   52nd) (*exact*). There the form's losses equal the host maps' cells inside the constants that hold the
   device's maps to the host's today. One inverse transform gives every rotation, so these rows stand for the
   rest, and the turn's sense is fixed by them. The mode and the width are checked against a plain loop over the
   form's own rows.
5. **Its decisions are judged after the refinement, against SIMPLE's maps.** The judged fixture's particles are
   filled twice, once with the host maps and once with the form, each to the end of the pass. Counted for the
   form against the maps:
   - pairs refined under both whose final loss is worse, and those where it is better, by more than 0.01 of
     the draw's log-probability (*read*: SIMPLE's `SHSRCH_JOINT_LOGP_TOL`);
   - particles whose row's summed posterior mass after the pass is lower, and those where it is higher, by more
     than 0.01 in its logarithm.
   The form is admitted on a grid if, for both counts, worse minus better is at most `2 sqrt(worse + better) + 1`
   (*derived*: if the two lattices are equally good, worse and better are exchangeable), pooled over the three
   seeds at 96 particles a seed (*chosen*). The rule is this sentence; no number is frozen later.
6. **Admitted per grid.** A grid that fails keeps SIMPLE's maps. If both fail, Part A ends with its record, its
   code is removed, and the run goes on to Part B.
7. **The disk case:** a first centring. Every particle on the disk under the map's prior, its shift drawn from
   that prior (a normal of `shift_sigma`, 4.84 pixels, cut at the disk's 14.52). It is a case of the judged
   fixture and a key of the bench (decision 16).
8. **The pool on the device: every resident reference is scored and the pool applied at the reduction.** A
   gathered form (list tiles of the pool) is built only if the screen stays, and is kept only at 1.30 times the
   dense form at the floor's pool of 238.
9. **Tiles by a byte budget:** a tile's rows take at most 1 GiB (*chosen*). Each part's peak MLX bytes are
   recorded at one and three parts; memory is reported and gates nothing.
10. **Widths for every pooled pair** in the tile's graph; the driver applies its running cutoff as today. Ties:
    the lowest radius, then the lowest rotation, then the lowest direction (*chosen*), tested on a planted tie.

**Part B, the searches**

11. **The search by a patch of shifted references** (defined under "The forms"): 9 by 9 nodes at a quarter of
    the map's step over the cell's box (*chosen*: F3's step, on a square that holds the corners F3 missed), every
    rotation at each node, a guarded quadratic fit about the best node, one more row at the fitted shift. 82
    copies and rows a search, no iteration, and what `minimize_in_cell` returns.
12. **The unit cost is measured before the form is built.** From Phase 2's bracket, the seconds a search that
    would make the layout with the searches on the device 1.30 times the layout before it (*derived* there). If
    82 copies and rows at three parts cost more, Part B ends with that number and builds nothing.
13. **It is judged by the judged set as it stands:** S1 to S4 inside `JUDGED_BARS` on every seed and both
    cases, the form run on every search beside the control and F0. The set's control must first reproduce its
    recorded lines.
14. **Nothing but the patch is built.** A two-level patch, a patch shared across a particle's searches and a
    fused form are reported as models from the unit costs, for SIMPLE's side.

**The workflow and the verdict**

15. **The device forms run under `mode=gpu` only.** They have no host route in the toys.
16. **Three keys of the workflow `match` at `size=bench`:** `refine=map_rows` (L3: rows and screen on the
    device, searches on the host); `refine=joint_rows` (L4: the searches on the device too, with the screen's
    form if it stayed and the host maps if not); `screen=window|disk`, default `window`, the disk case's
    particles set so that L0 takes 10 to 30 s at three parts of ten threads, and recorded.
    `bench_polar_table suite=maps` takes `form=fb|rows` and `pool=` for decision 18.
17. **Rule T decides what stays,** in brackets at three parts of ten threads (base, candidate, base; bases more
    than 5 % apart judge nothing), on each admitted grid: the screen's form if L3 is at least 1.30 times L1; the
    searches' form if L4 is at least 1.30 times the layout before it. A form that does not stay is removed in
    its part's last phase from the phase-start text; its numbers are the record.
18. **Reported:** maps a second at pools of 238, 1,466 and 2,500 on both grids at one and three parts; the
    seconds of a particle's copy, of a reference's copy and of a row; the profile's shares; the widths'
    differences from the maps'; each part's peak bytes.
19. **No default changes.** Whether a kept layout becomes the GPU mode's default, whether the chain takes it,
    and whether `refine=map_device` leaves, are the maintainer's at the read.
20. **The report is integration's brief for the joint search.** For each form that stayed: the form in words;
    the SIMPLE routines it would sit behind (`gen_shiftmap` and `shiftmap_mode` in `fill_tab_range`'s map path;
    `minimize_in_cell`) and the commit they were read at; its counts or S1 to S4 beside the control's; seconds
    on both grids; what is not known (real data, the neighbourhood modes, a CPU form's cost). For the card: what
    a visit would time, not measured here.

### The forms

**The screen.** For a particle with band spectra `X(k, m)` (the particle times its CTF; shells `k` of the maps'
band, bins `m` of the ring's transform) and a map's distinct shifts `u_j` (radius `rho_j`, direction `alpha_j`),
in the particle's axes:

- *Copies.* The ring samples of `X` (an inverse transform over the bins) are multiplied by the shift's phase at
  each ring angle `theta`, `exp(-i z sin(theta - alpha_j))` with `z = 2 pi k rho_j / box`, and taken back to
  bins. One copy a distinct shift, shared by every reference.
- *Rows.* A reference's weighted band terms against a copy give, by one inverse real transform over the bins, the
  cross term at every rotation. With the reference's power under the rotated CTF, which does not depend on the
  shift and is made once a pair, the loss is the maps' own: `1 + (refpow - cross) / ptclpow`.
- *Where a point is.* Row `j` at rotation `r` is the loss at the shift `u_j` turned by rotation `r`'s angle, in
  the reference's axes. The sign and the sense of the turn are pinned by decision 4, not by this text.
- *Mode and width.* The largest log mass over shift and rotation (the cell's log area and the prior at `rho_j`,
  minus the tempered loss); its loss, rotation and shift in the reference's axes. The width is SIMPLE's, at the
  physical temperature about the physical mode: its frame is the one the copies are shifted in, so a shift's
  weight is the sum of its row's weights, and the origin's counts once for each direction.

**The search.** For a pair handed over with the screen's rotation, its cell's shift `c` and the map's step `h`,
in the reference's axes and on the full band:

- *Nodes.* `c + (a, b) h/4` for `a, b` from -4 to 4, kept inside the limits and the disk.
- *Copies and rows.* The reference's ring samples times each node's phase, taken back to bins, against the
  particle's terms: one row a node, every rotation. The reference's power does not change under a shift.
- *The best node and rotation,* then at that rotation a least-squares quadratic over the node and its eight
  neighbours. It is taken when the curvature is positive definite, the step is at most `h/4`, and the point is
  inside the box, the limits and the disk; then one more copy and row at the fitted shift, at every rotation,
  kept if its best loss is below the node's.
- *The answer* is `minimize_in_cell`'s: the score, the shift, the rotation, and whether it beat the origin's
  best, which is read from the dense row.

## 4. Not in this plan

- Any oracle entry, fixture module, host twin of a device form, or new toy. After this run the toys and oracles
  are closed (the roadmap's decision 22).
- Any kernel source, fused form or change to the kept kernels.
- The neighbourhood modes, the chain `hybrid`, the 2D sizes, the joint solve after the assignment.
- Any measurement on a Blackwell card; the visit's open items are rank 5c's.
- Any change to SIMPLE. The CPU forms and the read on real data are integration's (rank 4).

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts on both devices; L0 and L1 in a bracket; section 1's table again |
| 1 | new addition, device | decision 4 on both MLX devices; the seam's cycles; the unit costs |
| 2 | tests-only (the fixture, the workflow); measurement; deletions | decision 5 and its plants; contract 3's digests; decision 17 for L3 |
| 3 | measurement; new addition, device | decision 12; the nodes against the host's scans; decision 13 and its plants |
| 4 | tests-only (the workflow); measurement; deletions | contract 3's digests; decision 17 for L4 |
| 5 | documents; the report | the release gates; the report |

**The common gate,** at every phase's end that changed code: Debug and Release from scratch with warnings as
errors and no warning; the fast gate in both, with the GPU, every entry passing; `scripts/check_tree.sh`;
`scripts/restyle_fortran.py` and `scripts/format_use_blocks.py` on every Fortran file touched;
`scripts/check_toy_offstate.sh --exec`. A test run outside CTest has `MLX_ENABLE_TF32=0`. Phase 5 adds
`scripts/check_embed.sh`, `scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. **The base (Phase 0).** The gate's counts; L0 and L1 on the window within 5 % of page 13's rows, or the
   difference explained; the fill's device seconds and rows; section 1's table from them.
2. **The screen's form (Phase 1).** Decision 4 on both grids, on the GPU and the CPU device; the mode and the
   width equal a plain loop over the form's rows inside the maps' constants; 100 cycles of the form in
   sub-suite `seam` with no handle left; decision 18's unit costs and maps a second in Progress.
3. **The screen's decisions (Phase 2).** Decision 5's four counts per seed and grid and its verdict per grid.
4. **The screen in the workflow (Phase 2).** Contract 3's digests and counts; with `refine=map_rows`, at least
   238 maps and exactly 119 searches a particle on the window; decision 17's brackets.
5. **The searches' form (Phase 3).** Decision 12's number first. Each node's row equals the host calculator's
   scan at that node's shift inside the constants that judge the dense rows; the fit equals a plain solve of the
   same nine values; a point outside the disk is refused and the node stands.
6. **The searches judged (Phase 3).** The control's and F0's lines as recorded; the form's S1 to S4 inside
   `JUDGED_BARS` on every seed and both cases.
7. **The searches in the workflow (Phase 4).** Contract 3's digests; exactly 119 searches a particle;
   decision 17's brackets.

**Planted violations,** each shown to fail its named check and removed: the turn's sense reversed (acceptance
2); the origin counted once in the width (acceptance 2); a screen whose every mode is put two map steps outward
(decision 5's pairs); a screen that keeps the `projs_ns` worst of its pool (decision 5's particles); a pool one
reference short (acceptance 4); a patch that returns the cell unrefined (it must fail S2); a fit without its
disk check (acceptance 5).

**Reported, not gated:** every time; decision 18's list; decision 14's models. **Reserved for the maintainer:**
decision 19's three questions; whether a form that stayed here is what integration builds first.

## 7. Common rules and stop conditions

- No file outside the table. A file the phase's own scope needs gets its row first, with the reason in Progress.
- No seed, fixture or count changed to pass. Git is read-only: nothing is committed or pushed.
- No new key but decision 16's. No kernel source. Nothing under `src/core` or `src/test/oracles`.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.
- Every number carries its origin (*measured*, *derived*, *exact*, *read*, *chosen*, *guessed*).
- One heavy job of the run at a time; nothing else of the run's runs while a bracket is timed.
- Phases 1 to 4 save the phase-start text of every file they touch under `scratch/keep/phase_start/<phase>/`
  before their first edit; a removal restores from it.
- The run starts from the commit that holds this plan with its rulings, and takes nothing from master while it
  runs.

**Stops** (what was found, its smallest case, the options and a recommendation):

- a premise of section 2 that the code contradicts, in either repository;
- a digest or a count of contract 3 that moves;
- a form outside its constants at a coinciding rotation, or at a node, for a reason other than rounding;
- the judged set's control not reproducing its recorded lines;
- a kernel source, an oracle or a file under `src/core` that would have to change.

Decision 6's "both grids fail", decision 12's exit and a form below 1.30 are results, not stops. So is a searches'
form outside `JUDGED_BARS`: recorded on every seed and case, removed, and Part B ends (taken by the controller at
the launch, stands as recommended, open to the review: the fill plan's F1 and F3 were handled so). No ruling may
waive: zero warnings in both builds; the off-state check; contract 3's digests; `JUDGED_BARS` as frozen;
decision 5's rule as written; SIMPLE unedited.

## 8. Phases

Time boxes are *guessed*; a box that is reached is written into Progress with what is left, and the run stops for
a ruling if what is left needs more than half the box again.

### Phase 0: the base (box: 2 h)

Build Debug and Release, run the common gate, record every suite's assertion count on both devices and keep the
Release executable. Run `match refine=map` at three parts of ten threads on both routes in a bracket and the
`refine=none` digests twice; run the judged sub-suite and compare the control's lines with the record. Write
section 1's table again from the fill's rows and seconds. Read section 2's table again.

Exit: the gate's result, the counts, the digests, the bracket and the table are in Progress; no premise failed.

### Phase 1: the screen's form (box: 10 h)

The calculator takes a form of its maps; `gen_shiftmap` and `shiftmap_mode` dispatch on it; the band tiles, the
tile's graph and its reductions in a device submodule of the workspace; the tile plan of decision 9; the unit
checks; the unit costs and the sweep of decision 18 through `bench_polar_table suite=maps`.

Exit: acceptance 2; the ledger's lines.

### Phase 2: the screen judged and in the workflow (box: 8 h)

The judged fixture's second fill and its disk case; decision 5 with its plants. The driver reads the modes'
shifts from the calculator and screens a block's particles through the form; `refine=map_rows` and `screen=`
in the workflow and in `scripts/run_workflow.sh`; the brackets on each admitted grid; decision 8's gathered form
if its condition holds. What does not stay is removed and the gate run again.

Exit: acceptances 3 and 4; the screen's verdict per grid; the tree holds what stays of Part A and nothing else.

### Phase 3: the searches' form (box: 10 h)

The seconds of 82 copies and rows at three parts, and decision 12. Then the patch, the fit and the fitted row
in a device submodule, reached through the continuous evaluations' glue; a batched entry of the search object
that takes a block's searches; the unit checks; the form in the judged set.

Exit: decision 12's number; acceptances 5 and 6, or Part B's exit with its record.

### Phase 4: the searches in the workflow (box: 6 h)

`refine=joint_rows`: the driver refines a block's screened best through the batched entry; the brackets on each
admitted grid; what does not stay is removed and the gate run again.

Exit: acceptance 7; the searches' verdict; the tree holds what stays and nothing else.

### Phase 5: the record (box: 4 h)

Pages 06 and 13 for what stays (a result that moves a measured number updates its page);
`doc/how2s/how2run_workflows.md` for the keys; the report `mlxf_joint_search_report.md` (decision 20, what is
reserved, the commit message with the new files by name); the release gates.

Exit: the report; the gates' results; Progress complete.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_joint_search.md` | Progress | each |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_shiftmap.f90`, `mlxf_toy_polarft_shiftmap_mlx.f90` | the maps' form and the dispatch of `gen_shiftmap` and `shiftmap_mode` | 1, 2 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lifecycle.f90`, `mlxf_toy_polarft_workspace_shiftmap.f90` | the device forms' interfaces, the band tiles' lifetime, the dispatch; their removal if a part leaves | 1, 2, 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftrows.f90` (new) | the screen's device form: band tiles, the tile's graph, its reductions | 1, 2 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_cellrows.f90` (new) | the searches' device form: the patch, the fit, the fitted row | 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_lists.f90` | the pool's list tiles on the band (decision 8); the patches' references | 2, 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_grad_mlx.f90`, `mlxf_toy_pftc_shsrch_grad.f90` | the searches' glue; the batched entry of the search object | 3, 4 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90`, `mlxf_toy_eul_prob_tab_tester.f90` | the screen reads the modes' shifts from the calculator; a block's particles screened, and its best refined, through the forms | 2, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90` | the forms' unit checks; the judged sub-suite's new lines | 1, 2, 3, 4 |
| `src/test/toys/polar/mlxf_polar_judged_fixture.f90` | the second fill, the disk case, the searches' form as a judged form | 2, 3, 4 |
| `src/test/framework/mlxf_test_defs.f90`, `mlxf_test_registry.f90` | the forms' codes and constants; a sub-suite's row if one is added | 1, 2, 3, 4 |
| `src/test/toys/mlxf_toy_seam_tester.f90`, `scripts/toy_seam.txt`, `scripts/toy_mirror.txt` | the forms' cycles; the new submodules' sides; the additions' lines | 1, 2, 3, 4 |
| `src/test/bench/mlxf_bench_workflow_match.f90`, `mlxf_bench_workflow.f90`, `mlxf_bench_polar_table.f90` | `refine=map_rows`, `refine=joint_rows`, `screen=`; `form=`, `pool=` | 1, 2, 3, 4 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | the keys and their refusals; the layouts' names | 2, 4 |
| `test/CMakeLists.txt` | the area's budget, if the new checks move it | 1, 2, 3, 4 |
| `test/offstate/mlxf_offstate_exec.f90` | the refusal of a new entry of a host file, built without MLX | 1, 2, 3, 4 |
| `doc/code_base_map.md` | regenerated | 1, 2, 3, 4 |
| `doc/algorithms/06_polar_matching.md`, `doc/algorithms/13_cpu_and_gpu.md`, `doc/how2s/how2run_workflows.md` | what stays, with its measured numbers; the keys | 5 |
| `doc/implementation_notes/completed/mlxf_joint_search_report.md` (new) | the report | 5 |

## Progress

Nothing yet: ruled on 2026-12-05; the run starts at Phase 0.
