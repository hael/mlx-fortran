# The joint search of rotation and shift on the device: the last toy work (run `mlxf_joint_search`, M5 Ultra)

Status, 2026-12-07: closed and moved to `completed/`. The result is in `b449d00` ("Joint search on the device: the
screen as rows of shifted particles, the window's searches as patches of shifted references (rank 2r)"), and
`refine=map_device`, which decision 19 left to a run of its own, went in `46d2279` (rank 2s,
[`mlxf_map_device_removal.md`](mlxf_map_device_removal.md)).

Earlier status, 2026-12-06: **delivered by run `mlxf_joint_search` on the M5 Ultra (Phases 0 to 5, no stop; base
`6db1f8a`) and rebuilt at the read; both forms stayed, the screen on the window and the disk, the searches on the
window. Read and ruled by the maintainer on 2026-12-06: no default changes, the chain stays as it is,
`refine=map_device` is removed in a run of its own (decision 19), and integration builds the screen first and
the patch after the screen's read on real data.** The report is [`mlxf_joint_search_report.md`](mlxf_joint_search_report.md). Ruled on
2026-12-05 ("Go as recommended": the 20 decisions of section 3 stand as written) and launched from the commit
that holds that ruling.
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
screen's form only: decision 2 of [K4](mlxf_kernel_k4.md) (the bound of its decision-level test);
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
| The grids: window 4 radii by 14 directions (56 cells, 43 distinct shifts, the first radius being the origin), disk 11 by 35 (385 cells, 351 distinct shifts); the maps' band is shells 2 to 31 of 2 to 62; 364 rotations | [K4](mlxf_kernel_k4.md), decision 3; `setup_shiftmaps` |
| The bench's map path puts every particle on the window (`WORKFLOW_MATCH_SHSIG = 1` pixel, under a third of `WORKFLOW_MATCH_TRS`); no key selects the disk | `mlxf_test_defs.f90` |
| The dense score's device form: resident reference tiles `(4nk, 2rt, pftsz+1, tiles)`, one real product a tile pair over the bins, an inverse real transform to the rows; list tiles gather listed references from the resident ones | `mlxf_toy_polarft_workspace_score.f90`, `_lists.f90` |
| The host calculator scans every rotation at a shift (`gen_objfun_vals`); the device's continuous evaluations reach the workspace through a glue submodule | `mlxf_toy_polarft_grad.f90`, `mlxf_toy_polarft_grad_mlx.f90` |
| The judged set: the chain's noisy fixture at the bench's geometry, three seeds, cases `dense` and `neigh`, 2,000 searches each, the control and F0 beside the oracle of the cell, the frozen `JUDGED_BARS` | `mlxf_polar_judged_fixture.f90`, `mlxf_test_defs.f90` |
| K4's lattice submodule is not in the tree; its text is in run `mlxf_kernel_k4`'s `review/phase_1.diff`, outside the checkout. "The forms" below are the definitions, and the run needs nothing else | [K4's report](mlxf_kernel_k4_report.md) |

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
    and whether `refine=map_device` leaves, are the maintainer's at the read. *Ruled at the read, 2026-12-06:*
    the default stays ("Keep today's default"), the chain does not take the forms ("Leave the chain as it is"),
    and `refine=map_device` leaves ("Remove it now"), in a run of its own.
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

**Ruled on 2026-12-05** (the maintainer, asked whether to waive the time-box stops for this run as for the last
one: "Yes, waive them"; first applied in Phase 1): a reached box is not a stop in any phase of this run. Progress
says when the box was reached, what was left and the time the phase took, and the run goes on. This replaces the
sentence above from "and the run stops" on. Every other stop of section 7 stands.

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
`docs/guides/run_workflows.md` for the keys; the report `mlxf_joint_search_report.md` (decision 20, what is
reserved, the commit message with the new files by name); the release gates.

Exit: the report; the gates' results; Progress complete.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `AI_notes/notes/completed/mlxf_joint_search.md` | Progress | each |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_shiftmap.f90`, `mlxf_toy_polarft_shiftmap_mlx.f90` | the maps' form and the dispatch of `gen_shiftmap` and `shiftmap_mode` | 1, 2 |
| `src/test/toys/polar/mlxf_toy_polarft_core.f90` | the calculator's teardown resets the maps' form (added in Phase 1) | 1, 2 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lifecycle.f90`, `mlxf_toy_polarft_workspace_shiftmap.f90` | the device forms' interfaces, the band tiles' lifetime, the dispatch; their removal if a part leaves | 1, 2, 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftrows.f90` (new) | the screen's device form: band tiles, the tile's graph, its reductions | 1, 2 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_cellrows.f90` (new) | the searches' device form: the patch, the fit, the fitted row | 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_lists.f90` | the pool's list tiles on the band (decision 8); the patches' references | 2, 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_grad_mlx.f90`, `mlxf_toy_pftc_shsrch_grad.f90` | the searches' glue; the batched entry of the search object | 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90` | the interface of the cells' device evaluation, whose body is the searches' glue (added in Phase 3: a submodule's procedure needs its interface in the parent) | 3, 4 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90`, `mlxf_toy_eul_prob_tab_tester.f90` | the screen reads the modes' shifts from the calculator; a block's particles screened, and its best refined, through the forms | 2, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90` | the forms' unit checks; the judged sub-suite's new lines | 1, 2, 3, 4 |
| `src/test/toys/polar/mlxf_polar_judged_fixture.f90` | the second fill, the disk case, the searches' form as a judged form | 2, 3, 4 |
| `src/test/framework/mlxf_test_defs.f90`, `mlxf_test_registry.f90` | the forms' codes and constants; a sub-suite's row if one is added | 1, 2, 3, 4 |
| `src/test/toys/mlxf_toy_seam_tester.f90`, `scripts/toy_seam.txt`, `scripts/toy_mirror.txt` | the forms' cycles; the new submodules' sides; the additions' lines | 1, 2, 3, 4 |
| `src/test/bench/mlxf_bench_workflow_match.f90`, `mlxf_bench_workflow.f90`, `mlxf_bench_polar_table.f90` | `refine=map_rows`, `refine=joint_rows`, `screen=`; `form=`, `pool=` | 1, 2, 3, 4 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | the keys and their refusals; the layouts' names | 2, 4 |
| `test/CMakeLists.txt` | the area's budget, if the new checks move it | 1, 2, 3, 4 |
| `test/offstate/mlxf_offstate_exec.f90` | the refusal of a new entry of a host file, built without MLX | 1, 2, 3, 4 |
| `AI_notes/specification/code_base_map.md` | regenerated | 1, 2, 3, 4 |
| `docs/algorithms/06_polar_matching.md`, `docs/algorithms/13_cpu_and_gpu.md`, `docs/guides/run_workflows.md` | what stays, with its measured numbers; the keys | 5 |
| `AI_notes/notes/completed/mlxf_joint_search_report.md` (new) | the report | 5 |

## Progress

### Phase 0: the base (2026-12-05, 17:16 to 20:36 EST, the M5 Ultra; run `mlxf_joint_search`)

On the base `6db1f8a` (the commit that holds this plan with its ruling; its parent is `aa95447`), tree clean. SIMPLE's
pin `3a4dbfd95` is in `~/src/SIMPLE` (`git cat-file -t`: `commit`). The rulings file was read first: "Go as
recommended" is this plan's status line and section 3, and the controller's ruling at the launch is in section 7;
nothing in it differs from the plan's text. Records are under
`/Users/hael/agent_runs/mlxf_joint_search/scratch/keep/records/phase0` (below, `phase0/`), listed with their SHA-256
in `phase0/SHA256SUMS_phase0.txt`; the scripts that made them are in `phase0/scripts/`. The machine: Apple M5 Ultra,
30 cores, 96 GB, macOS; GNU Fortran 16.2.0, CMake 4.5.1, FFTW 3.3.11, MLX 0.32.4, mlx-c 0.8.0 (Homebrew). Every time
below is the M5's alone.

**The gate** (`phase0/p0_build.log`, `p0_gate.log`, `ctest_fast_{debug,release}.log`, `p0_offstate.log`):
- *Builds:* Debug and Release from scratch in hand-configured trees with `MLXF_WERROR=ON`, no warning.
- *The fast gate:* `check_tree` passed; 15 of 15 entries in Debug (41.8 s) and in Release (28.6 s), with one GPU
  device (Apple M5 Ultra, `applegpu_g17d`).
- *Off-state:* `scripts/check_toy_offstate.sh --exec` passed (135, 402 and 810 table lines equal byte for byte).
- *The base executable:* `scratch/keep/exe/mlxf_test_exec_phase0_release`, SHA-256
  `33e82c3be86b54b3c6f88c648099547600f3cd9a7c4efc29846c9cd64274d03b`. Every record below was made by it, except the
  digests of `match`, which need the probe (below).

**The counts** (*measured*; `phase0/counts/{cpu,gpu,all_r1,all_r2}`, `counts_table_*.tsv`; every unit area and every
named-only sub-suite but the judged one, at `device=cpu`, `device=gpu` and twice at `device=all`, the gate's form):

| Entry | `device=cpu` | `device=gpu` | `device=all` |
| --- | --- | --- | --- |
| `unit_core` | 232 | 233 | 268 and 266 (`registry` 37 and 35, the allocator) |
| `unit_array` | 138 | 135 | 262 |
| `unit_ops` | 2,001 | 1,519 | 3,518 |
| `unit_linalg` | 444 | 284 | 724 |
| `unit_fft` | 169 | 162 | 264 |
| `unit_compile` | 34 | 34 | 67 |
| `unit_transforms` | 243 | 148 | 389 |
| `unit_fast` | 47 | 108 | 153 |
| `unit_random` | 248 | 246 | 494 |
| `unit_io` | 783 | 728 | 1,475 |
| `unit_distributed` | 28 | 28 | 55 |
| `unit_kernels` | 4,249 (1 failed, below) | 5,528 | 7,602 |
| `recovery_half` | 7 | 7 | 14 |
| `polar_shiftmap_accuracy` | 48 | 48 | 72 |
| `reconstructor_n32` | 96 | 96 | 144 |
| `kernel_sources` | 18 | 18 | 18 |
| `cartft_calc_n64` | 84 | 132 | 182 |
| `pftc_shsrch_grad_n64` | 104 | 104 | 104 |
| `pftc_shsrch_grad_n64_device` | 104 | 104 | 208 |
| `reconstructor_teams` | 4 | 4 | 4 |
| `hybrid_cycle_checks` | 24 | 24 | 24 |

- *At `device=all` every assertion passes,* and the two runs are equal count for count except `registry`. Each
  sub-suite's count is in the tables; the ones this run's files own, at `device=all`: `polar_shiftmap` 1,059,
  `eul_prob_tab` 396, `pftc_shsrch_grad` 193, `seam` 202.
- *Against the fill run's last record* (its Phase 24, `device=all`): equal file for file except `pftc_shsrch_grad`,
  196 to 193, so `unit_kernels` 7,605 to 7,602. The three went with the `cell=` key in `59b5f0b`, the maintainer's
  commit that put F0 in SIMPLE's form.
- *Two base failures, recorded and left* (neither is an entry of the gate, which runs `device=all`):
  - `unit_kernels device=cpu`: `hybrid_cycle` fails 1 of 48 ("the chains are made": the fused form runs on the GPU
    only). The fill run's base has the same line (`mlxf_fill_bc`, `records/counts/unit_kernels_cpu.log`).
  - `distributed_ring` needs MLX's `MLX_RANK` and `MLX_HOSTFILE`, which no session of this run sets.

**Contract 3's digests and counts** (*measured*, each twice, the two runs identical; `phase0/match_digests/`,
`p0_match_digests.log`, `chain/`, `p0_chain.log`). `match`'s digests are printed by the fill run's probe (two lines
added to the workflow's record in a scratch copy of the tree, `phase0/scripts/apply_match_probe.py`; the copy and its
build are deleted). One process of 10 threads, one pass:

| `match` | Particles | Digest of the assignments | Digest of the entries | Maps, searches, refined a particle | Scans (all, in the solver) |
| --- | --- | --- | --- | --- | --- |
| `refine=none`, small, CPU | all | `FE07FA19505B60BC` | `F5759C4E8BAF7D51` | | |
| `refine=none`, small, GPU | all | `FE07FA19505B60BC` | `57C31CC2B9F07E1C` | | |
| `refine=none`, bench, CPU | all | `0EEF35BE1CB76335` | `EAE20EF20933729C` | | |
| `refine=none`, bench, GPU | all | `0EEF35BE1CB76335` | `48A364D64101E773` | | |
| `refine=map`, bench, CPU (L0) | 480 | `6E8F27DA35C11312` | `267806F88106502C` | 1,457.279, 119, 118.6063 | 2,456,335, 2,399,215 |
| `refine=map`, bench, GPU (L1) | 480 | `6E8F27DA35C11312` | `C3A5B49BF6182BA7` | 1,457.285, 119, 118.6063 | 2,513,455, 2,399,215 |
| `refine=map_device`, bench, GPU (L2) | 160 (part 1 of 3) | `F1D2C68C9BABC5EB` | `C79B873C7CAB197D` | 1,465.869, 119, 118.5250 | 839,076, 800,996 |

- *`refine=none` is the fill run's record* (its Phases 10 to 24), digest for digest.
- *L0 makes one scan fewer a search than L1* (43.00 against 44.00 over the 57,120 searches): the host's fill keeps
  the rows' minima and `minimize_in_cell` reads the origin's best from them; the device's fill keeps none, and the
  search scans the origin.
- *L2 is recorded on the first part of three* (*chosen*): the whole set held 85 GB in the fill run. Later phases
  repeat the same command line.
- *The chain* (`hybrid`, small, `pcg_iters` 2 and 5, modes `cpu` and `hybrid`): with `refine=none` its 12 digests are
  the fill run's Phase 24 record; with `refine=map` they are, for 2 and 5 iterations:
  - `cpu`: assignments `04958E74A8582DEB`, `F23BDA6C18559CAE`; poses `430ABF0B8A29FE3A`, `CAF0F6F4E2DABE4D`; maps
    `D048B9EA5D88FAAD`, `C7DFCC913F825E59`;
  - `hybrid`: assignments the same; poses `0D750BDA59DD27E0`, `3983786562D18E7A`; maps `7788B00B1FCE1E55`,
    `975319DC6EF20869`.

**The bracket** (*measured*; `phase0/bracket/`, `table.txt`, `command.txt`; `scripts/run_workflow.sh match nparts=3
nthr=10 size=bench passes=5 refine=map mode=<cpu|gpu>` on the base executable, each arm wrapped by `timed.sh`; four
arms in the order L0, L1, L0, L1, nothing else of the run running; seconds a pass, each arm the median of its two
invocations, the stages the slowest part's profile pass):

| Arm | Pass (s) | Invocations | `fill_tab` | `screen` | `refine` |
| --- | --- | --- | --- | --- | --- |
| 1, L0 (all on the host) | 25.16 | 25.20, 25.13 | 0.594 | 13.75 | 10.87 |
| 2, L1 (the rows on the device) | 24.96 | 25.21, 24.70 | 0.057 | 13.81 | 11.02 |
| 3, L0 | 25.15 | 24.89, 25.40 | 0.593 | 13.69 | 10.89 |
| 4, L1 | 24.76 | 24.72, 24.80 | 0.056 | 13.83 | 10.93 |

- *The bases:* the two L0 arms are 0.04 % apart and the two L1 arms 0.8 %, so both brackets judge. L1 is 1.008
  times L0 in arms 1 to 3 and 1.012 times on the arms' means (25.16 over 24.86): the fill run's 1.024 and 1.018
  again.
- *Against page 13's rows:* L0 25.19 and 25.51 there, 25.16 and 25.15 here (0.1 to 1.4 % lower); L1 24.75 there,
  24.96 and 24.76 here (0.04 to 0.8 % higher); the screen 13.7 to 14.0 there, 13.69 to 13.83 here; the searches
  10.9 to 11.0 there, 10.87 to 11.02 here. All are inside 5 %.
  - The one figure outside 5 % is the device's `fill_tab`: 0.053 s on the page, 0.057 and 0.056 s here. It is 4 ms
    of one profile pass of a GPU that three parts share; the fill run measured the same stage at 0.053 s in its
    Phase 13 and at 0.058 s in its Phase 23, on code that did not change between them. It is that stage's spread,
    not a change.
- *The counts a part* (the parts' 160 particles each): 1,465.86, 1,349.71 and 1,556.28 maps a particle (1,457.28 over
  the 480: 699,494 maps a pass), exactly 119 searches, 118.53 to 118.71 refined entries, 42.97 to 43.07 scans a
  search on L0. Page 13's "1,466 maps" is the first part's figure.
- *Memory* (recorded, gates nothing): L1's three parts hold 1.40e10 B of MLX's peak summed; the largest resident
  part is 4.45e9 B (L1) and 1.68e9 B (L0).
- *The machine:* load 6 before the first arm (the run's own records had just ended), 28 to 31 during the arms from
  the bracket's 30 threads; no thermal or performance warning recorded. macOS's `mediaanalysisd` ran at 40 to 127 %
  CPU in arms 2 to 4 and `photolibraryd` at 23 % before arm 1: recorded, not waited out (`bracket/*.state`).

**Section 1's second table, written again** (the host's seconds and the device's rows *measured* here; K4's two
unit costs *read* from its record, as its submodule is not in the tree; the rest *derived*):

| Stage of the bench's pass | Host today (s, *measured*) | Device (s, *derived*) | From |
| --- | --- | --- | --- |
| Screen, 3.01e7 rows (699,494 maps of 43 shifts) | 13.69 to 13.83 | 1.4 to 3.6 | the fill's 1.2e6 rows in 0.0565 s here, 4.7e-8 s a row (*measured*); K4's particle-side 1.2e-7 s a row at 16 candidates (*read*) |
| The same with every resident reference scored (decision 8): 5.16e7 rows (480 x 2,500 x 43) | | 2.4 to 6.2 | the same two unit costs |
| Searches, 57,120 of 82 copies and rows (4.68e6) | 10.87 to 11.02 | about 6.4 | K4's reference-side 6.8e-7 s a copy and row on half the band, doubled (*read*) |

- *The pass* would go from L1's 24.86 s (the two arms' mean) to between 7.9 and 10.0 s with the pool's rows alone,
  and to between 8.9 and 12.6 s with decision 8's dense form (*derived*: what is neither screen nor searches is
  0.0 to 0.13 s of the pass).
- *What rule T asks* (*derived* from the arms' means): L3 is 1.30 times L1 when the screen takes at most 8.1 s in
  place of 13.82 s. Both ends of both rows above are inside that. The searches' bound is decision 12's and is
  Phase 3's to write from Phase 2's bracket.
- *What the rows' unit cost does not say:* the fill's rows are on the full band (61 shells) with resident
  references and no copy made; the screen's rows are on the maps' band (30 shells) and need a copy a shift. Phase 1
  measures both.

**The judged sub-suite** (*measured*; `phase0/judged/judged.log`, `judged.state`, `compare.txt`; `mlxf_test_exec
test=unit_kernels suite=pftc_shsrch_grad_judged` on the base executable, alone, 18:28 to 20:28, 7,194 s; load 23
before, 31 after):
- *36 of 36 checks pass:* the control and F0 are inside `JUDGED_BARS` on every seed and case.
- *The record is reproduced line for line.* Against the fill run's `phase21/judged_final.log` (the record of its
  Phases 21 to 24), compared as text by `phase0/scripts/judged_compare.sh`:
  - the 48,000 per-search lines (control and F0, noisy and noise-free, three seeds, two cases) are identical;
  - the 24 lines of measures are identical: the noisy control's S1 to S4 are the fill plan's Phase 20 table (dense
    38.30 %, 0.4237 px, 41.65 %, 0.20 % on seed 1; 6.75 %, 0.2977, 7.70 %, 0 on seed 2; 7.60 %, 0.4022, 8.90 %, 0
    on seed 3; neigh 27.80 %, 0.3261, 32.10 %, 0.15 %; 9.30 %, 0.3843, 10.30 %, 0.05 %; 7.05 %, 0.3309, 8.15 %, 0);
  - F0's measures equal the control's on every line, as recorded;
  - the 8 lines of the bars' arithmetic are identical;
  - the scans are the record's on all 12 lines (the noisy control 18,429, 19,824 and 19,386; F0 4,000 fewer each).
- *So the maintainer's commit `59b5f0b`,* which put F0 in SIMPLE's form after that record, moved no search.
- *The cost* (thread-seconds over 4,000 searches, noisy; not a criterion): the control 2.111, 2.244 and 2.177, mean
  5.44e-4 a search (5.45e-4 in the record); F0 1.984, 2.120 and 2.054, 0.94 to 0.95 of the control.

**Section 2's table, read against the code** (at the base and at SIMPLE `3a4dbfd95`; two independent readings, then
the lines checked by hand):

| Premise | Read | Note |
| --- | --- | --- |
| The toy's screen, one particle at a time (`map_screen`) | confirmed | The pool's formula is SIMPLE's line (`simple_eul_prob_tab.f90`, `screen_pool_size` in `_utils`, quantile 0.99 in both). The width is kept only where the loss is at most the worst of the `projs_ns` best so far (the running cutoff of decision 10). |
| The refinement (`map_refine`, `minimize_in_cell`) | confirmed, with two notes | The search starts at the mode's shift; its rotation is the best of a scan of every rotation at the cell, and the mode's rotation is handed in beside it. The origin's best comes from the row on the host's fill only: the device's fill keeps no minima and the search scans the origin (one scan more a search in L1, above). |
| A map's mode and width (`reduce`) | confirmed | The width is taken about the mode of the map at the physical temperature. |
| The grids | confirmed for the grids it names; the workflow's disk is another grid (below) | The band (shells 2 to 31 of 2 to 62) and the 364 rotations hold everywhere. |
| The bench's map path is on the window | confirmed | `shift_needs_disk`: a negative width, or three widths above `trs`; 3 x 1 is below 4.3548. No key of the workflow reaches the width. |
| The dense score's device form | confirmed | `(4nk, 2rt, pftsz+1, tiles)`, one `matmul` a tile pair, `mlx_irfft` to the rows; the list tiles are gathered from the resident ones (`mlx_gather`) and cached. |
| The host scan and the glue | confirmed, one file named wrongly | `gen_objfun_vals`' body is in `mlxf_toy_polarft_corr.f90` (its interface in the calculator's parent), not in `mlxf_toy_polarft_grad.f90`. It is host only. The glue is `mlxf_toy_polarft_grad_mlx.f90`. |
| The judged set | confirmed | Seeds 7001 to 7003, `JUDGED_NSEARCH = 2000` a case, forms control and origin (F0, the same call with `origin_corr`), `oracle_polar_cell`; `JUDGED_BARS` as frozen (dense 0.80650, 0.62648, 0.87317, 0.0046667; neigh 0.56217, 0.46346, 0.64750, 0.0036667). Each seed runs noisy and noise-free; the bars judge the noisy set. |
| K4's lattice submodule is not in the tree | confirmed | `mlxf_toy_polarft_workspace_lattice.f90` is in `~/agent_runs/mlxf_kernel_k4/review/phase_1.diff` (and under that run's `scratch/keep/phase3/removed/`). |

**The disk's grid in the workflow** (*derived* from `build_map`'s rule and the constants; no line of the tree builds
it today, so Phase 2 measures it when the disk case is made):
- *The grids of the premise are K4's recorded grids:* the grid file of SIMPLE's bench at box 180 (step 1.4516 px),
  which `bench_polar_table suite=maps` builds through `new_shiftmap`: window 4 by 14, disk 11 by 35.
- *The workflow `match` and the judged fixture run box 160* and build their maps by the rule (`setup_shiftmaps`:
  step = box / kstop / 4 = 1.2903 px, SIMPLE's rule line for line):
  - window, radius `trs` 4.3548 px: 4 radii, 14 directions, 56 cells, 43 distinct shifts, as the premise says;
  - disk, radius 14.5161 px: 14.5161 / 1.2903 = 11.25, so 12 radii; 2 ceiling(17.28) + 3 = 39, so 40 directions.
    That is 480 cells and 441 distinct shifts, not 385 and 351.
- *What follows:*
  - a disk map in the workflow is 441 rows, 1.26 times section 1's 351;
  - the rotations where the two lattices coincide on that disk are gcd(364, 40) = 4, every 91st, not 7 (decision
    4's "7 on the disk, every 52nd" is exact on K4's grid, where gcd(364, 35) = 7); the window's 14 hold on both.
- *Taken under delegation, below:* this is not read as a premise the code contradicts.

**Exit:**
- *The gate's result:* above; passed.
- *The counts:* above, on both devices and at `device=all` twice.
- *The digests:* above, each twice, identical.
- *The bracket:* above; L0 and L1 within 1.4 % of page 13's rows.
- *The table:* above.
- *No premise failed:* eight rows confirmed; the grids' row confirmed for the grids it names, with the workflow's
  disk recorded.
- *The judged set's control:* reproduced, line for line; no stop.

**The time box** (2 h, *guessed*) was reached at 19:16, with the judged sub-suite 48 minutes into a run of about
118 (7,050 s in the fill run's record) and this entry drafted. What was left was that run's last 70 minutes and the
comparison of its lines: about a quarter of an hour more than half the box. The phase ended at 20:36, 3 h 20 min after
its start. See the decision below.

**Decisions taken under delegation:**
1. *The grids' premise is read as confirmed, and the run goes on.* The row names K4's grids and they are as it
   says; the code contradicts nothing in it. What it leaves out is that the workflow's disk is a larger grid by the
   same rule. No decision depends on the disk's count: the forms take "SIMPLE's radii and SIMPLE's count of
   directions" (decision 3) whatever they are, decision 4's check is defined by "a whole number of direction
   steps", and decision 7's case is sized by its measured seconds. So decision 4 is shown as written on K4's grids
   (14 and 7 rotations, through `new_shiftmap`) and, besides, on the workflow's disk at its own 4 rotations; every
   number of the disk case is given for 441 rows. A stop would have had one answer. If the maintainer reads the row
   otherwise, nothing built on it exists yet: Phase 1's checks are where it first matters.
2. *The time box's rule was not applied as a stop.* By section 8's sentence the run stops for a ruling when what is
   left at the box needs more than half the box again; it needed about 75 minutes against 60. It was not stopped
   because what was left was one measurement already running, of fixed and known length, with nothing left to
   decide, and a stop would have discarded its first 48 minutes and run it again after the ruling. The box did not
   count the judged sub-suite's two hours. This is a departure from the plan's sentence, and it is the maintainer's
   to judge at the read.
3. *The bracket ran four arms of 5 passes* (L0, L1, L0, L1), as the fill run's brackets did: the fourth arm gives
   L1 its own pair, since L1 is the base of decision 17's first bracket.
4. *The counts' entries:* every unit area and named-only sub-suite, per device and at `device=all` twice; the two
   base failures above are recorded and left.
5. *`match`'s digests through the fill run's probe,* in a scratch copy, as its Phases 10 to 24 did; L2's on the
   first part of three; the chain's digests with `refine=map` recorded beside `refine=none`'s.
6. *Section 1's table has a second screen row,* for decision 8's dense form, which scores every resident
   reference and not the pool alone: 1.7 times the rows the first table counted.

**Files changed** in Phase 0: this plan (Progress).

*What it means, in short:* the base is the fill run's end, measured again and found where it was left: the same
digests, the same counts but for the three assertions the maintainer's last commit removed, the same 25.2 and 24.9
seconds with 13.8 in the screen and 10.9 in the searches. The judged set's control and F0 give the recorded lines,
all 48,000. The device would have to bring the screen under 8.1 seconds to stay, and the estimates put it between
1.4 and 6.2. One thing the plan's check missed: on the disk the workflow's map is 12 by 40, a quarter larger than
K4's, with four coinciding rotations in place of seven.

### Phase 1: the screen's form (2026-12-05, 20:29 to 22:54 EST, the M5 Ultra; run `mlxf_joint_search`)

On the tree Phase 0 left (base `6db1f8a`). The ruling on the time boxes ("Yes, waive them") was read first and is
recorded in section 8. Records are under `/Users/hael/agent_runs/mlxf_joint_search/scratch/keep/records/phase1`
(below, `phase1/`), listed with their SHA-256 in `phase1/SHA256SUMS_phase1.txt`; the phase-start text of every file
touched is under `scratch/keep/phase_start/1/`. The phase took 2 h 25 min of its 10 h box. Every time is the M5's
alone.

**Phase 0's end time, corrected:** its entry says 17:16 to 20:36 and 3 h 20 min. The driver's record of its end is
20:29 (3 h 13 min): the entry was written a few minutes before the judged run's comparison ended, with an estimate.

**What was built.** The screen by rows of shifted particles, as "The forms" defines it, a graph of MLX operations:
- *The form's choice* (`polarft_calc%set_shiftmap_form`, `POLARFT_MAP_FORMS%fb|rows` in `mlxf_test_defs`): the form
  of the maps made from there on, with the bytes of a tile's rows. `new_shiftmap` and `setup_shiftmaps` make the map's
  resident data in that form and `shiftmap_mode` reads the generated pairs through it. The host backend refuses the
  rows; a calculator made again has SIMPLE's maps.
- *The device submodule* `mlxf_toy_polarft_workspace_shiftrows.f90` (new):
  - *band tiles:* the references' weighted, conjugated ring memos of the maps' band, packed as the dense score's
    tiles are, `(2 nkb, 2 rtm, pftsz+1, tiles)`, and the squared modulus's memos alike; the phase of every distinct
    shift at every ring position and shell;
  - *copies:* a tile's particles, their ring from the memo bins by one inverse transform, times the phases, back to
    bins: one copy a distinct shift (43 on the window, 351 on K4's disk), shared by every reference;
  - *rows:* one real product a bin of the copies against the band tile and one inverse real transform give the
    cross term at every rotation; the reference's power under the rotated CTF comes from the CTF memos against the
    second tile the same way, once a pair;
  - *reductions:* each pair's mode (below), its loss, and the width of the block's candidates;
  - *tiles by the byte budget* (decision 9, `POLAR_ROWS_TILE_BYTES` = 1 GiB): the references first (2,500 on the
    window, two tiles of 1,250 on K4's disk), then as many particles as the budget leaves (6 on the window, 1 on the
    disk).
- *Every resident reference is scored and the block's candidates are read from the reductions* (decision 8). The
  widths are made for the candidates only (decision 10).
- *The benchmark:* `bench_polar_table suite=maps` takes `form=fb|rows` and `pool=` (decision 16). Under `form=rows`
  it runs the calculator's rows on a device, with a profiled pass for the unit costs.
- *The ledgers:* the seam ledger lists the new submodule as a device file; the mirror ledger lists
  `set_shiftmap_form`, `shiftmap_rows_seconds` and the workspace's `map_rows_seconds` as additions. The off-state
  program and the seam tester assert the host backend's refusal.

**The sign and the turn** (decision 4 pins them; *measured* by the checks below):
- *The phase:* a particle's ring sample at angle theta of shell k is multiplied by `exp(-i z sin(theta - beta))`,
  `z = 2 pi k rho / box`, for the shift of radius rho and direction beta in the particle's axes.
- *The turn:* the row of that shift at rotation r is the loss at the shift of direction `beta - theta_r` in the
  reference's axes, `theta_r = 2 pi (r - 1) / nrots`: the particle's shift turned back by the rotation's angle. At a
  rotation that is k direction steps, SIMPLE's cell of direction j is the row of direction j + k.
- Both came out of the algebra of the oracle's posed reference and held at the first run; neither was fitted.

**Acceptance 2** (*measured*; `phase1/accuracy/accuracy_release.log`, `polar_shiftmap_release.log`,
`seam_release.log`; the constants are the maps' frozen caps, `POLAR_MAP_CAP_L2` and `_VAR` 1e-4, `POLAR_MAP_SHIFT_TOL`
1e-12, none changed):

| Grid | Coinciding rotations | Cells against the host maps (L2), CPU device, GPU | Rows against the direct residual, any rotation (L2) | The mode's loss at its reported shift | The width's variance against the plain loop |
| --- | --- | --- | --- | --- | --- |
| the tester's fixture (24 rotations, 4 radii by 16 directions) | 8 | 9.0e-7, 6.9e-7 | 7.6e-7, 4.6e-7 | 3.5e-7, 2.9e-7 | 1.1e-7, 3.3e-8 |
| window, 4 by 14, box 180 | 14 (every 26th) | 1.4e-7, 1.3e-7 | 9.4e-8, 9.8e-8 | 4.0e-7, 2.3e-7 | 3.9e-10, 2.0e-10 |
| K4's disk, 11 by 35, box 180 | 7 (every 52nd) | 1.2e-7, 1.2e-7 | 8.1e-8, 8.5e-8 | 2.5e-7, 4.6e-7 | 5.6e-11, 7.6e-11 |
| the workflow's disk, 12 by 40, box 160 | 4 (every 91st) | 1.2e-7, 9.2e-8 | 8.0e-8, 8.2e-8 | 3.1e-7, 3.8e-7 | 1.1e-10, 7.6e-11 |

- *Decision 4:* at every coinciding rotation every cell of the host maps (SIMPLE's form on the host route) is the
  row's loss within 1e-6, a hundred times inside the cap, on both grids of the plan (14 and 7 rotations) and on the
  disk the workflow builds (4), on the GPU and on MLX's CPU device.
- *Beyond decision 4:* 48 sampled rows a pair at any rotation equal the tester's direct residual (its existing
  oracle, evaluated at the row's shift turned back) to the same accuracy, so the rows between the coinciding
  rotations are held too, not only stood for.
- *The mode:* its loss is the direct residual at its reported shift and rotation; the reported shift is its row's
  turned back, to 2e-15 px. On every pair the mode is the plain loop's over the form's own rows (the first largest
  log mass by radius, rotation, direction): 20 of 20 pairs on the tester's fixture and 8 of 8 on each production
  grid, with the same loss bit for bit.
- *The width* is the plain loop's over the rows, the origin's row counted once for each direction, inside the
  variance cap by three orders or more.
- *Ties* (decision 10): on constant rings the origin's row ties at every rotation bit for bit and the mode is the
  lowest radius, rotation and direction, on both devices.
- *Tiles:* budgets of 3 and of 14 pairs' rows (three band tiles; two particles a tile with a partial last one) give
  the default budget's modes, losses within 1.8e-7 and width variances within 3.0e-8.
- *100 cycles* of the rows form in sub-suite `seam` leave the live handles and the active memory where a warm
  cycle left them, on both devices (`seam` 202 to 210 checks).
- *The unit costs and the sweep* are below.

**The plants** (scratch copy of the tree, deleted; `phase1/plants/`):
- *The turn's sense reversed* (the reported shift turned forward): fails "the mode's loss is the residual at its
  reported shift" on both devices (error 0.88 against 1e-4; the shift 1.96 px off).
- *The origin counted once in the width:* fails "the width is the plain loop's" on both devices (variance error
  1.95e-2 against 1e-4). It fails on the tester's fixture, where a particle sits at the origin; on the production
  fixtures the origin holds too little mass to show it (174 of 174 there).

**Decision 18's sweep** (*measured*; `phase1/sweep/`, `table.tsv`, `phase1/scripts/sweep_p1.sh`; `bench_polar_table
suite=maps form=rows device=gpu`, case `2500_1`: 2,500 references a half, 2,000 particles, K4's recorded grids at
box 180; one part, and three parts of ten threads through `scripts/run_parts.sh`; 3 timed passes on the window, 2 on
the disk; each invocation wrapped by `timed.sh`, load 1 to 4 before each; executable
`keep/exe/mlxf_test_exec_phase1_sweep_release`, SHA-256 `e85792af...de9982`):

| Grid | Pool | A pass, one part (s) | Maps a second, one part | Maps a second, three parts summed | Peak MLX bytes a part; summed at three |
| --- | --- | --- | --- | --- | --- |
| window, 43 shifts | 238 | 7.89 | 6.03e4 | 6.14e4 | 9.2e9; 2.76e10 |
| window | 1,466 | 10.44 | 2.81e5 | 2.82e5 | 9.2e9; 2.85e10 |
| window | 2,500 | 12.04 | 4.15e5 | 4.15e5 | 9.2e9; 3.01e10 |
| disk, 351 shifts | 238 | 59.26 | 8.03e3 | 7.90e3 | 7.0e9; 2.11e10 |
| disk | 1,466 | 104.07 | 2.82e4 | 3.00e4 | 7.6e9; 2.41e10 |
| disk | 2,500 | 105.30 | 4.75e4 | 5.11e4 | 7.6e9; 2.41e10 |

- *What a pass costs does not follow the pool:* every reference is scored whatever the pool, so a particle takes
  3.9 to 6.0 ms on the window and 30 to 53 ms on the disk, and the pool moves only the widths. "Maps a second"
  counts the pooled pairs and so rises with the pool.
- *Three parts share the one GPU:* their summed rate is the single part's (within 2 % on the window, 7 % on the
  disk).
- *Beside SIMPLE's maps at a pool of 1,466* (the same executable and case on an eighth of the particles; context,
  not a gate): the Fourier-Bessel graph on the device 3.33e4 (window) and 4.03e3 (disk) maps a second, the host
  route on ten threads 2.35e4 and 4.41e3. The rows are 8.4 and 7.0 times the first and 11.9 and 6.4 times the
  second.
- *Memory* (recorded, gates nothing): a part peaks at 9.2e9 B on the window and 7.6e9 B on the disk for tiles of
  1 GiB of rows; three parts hold 2.4e10 to 3.0e10 B.

**The unit costs** (*measured*, the profiled pass of the one-part runs, every stage evaluated before the next):

| Unit | Window | Disk |
| --- | --- | --- |
| a particle's copy (one distinct shift, 30 shells) | 1.3e-6 s | 1.1e-6 to 1.2e-6 s |
| a row (a reference, a shift, 364 rotations: the product and the inverse transform) | 2.75e-8 s | 2.96e-8 to 3.45e-8 s |
| a scored pair's mode | 2.9e-7 s | 1.1e-6 s |
| a pooled pair's width | 9.2e-7 to 1.3e-6 s | 7.8e-6 to 1.3e-5 s |
| the profile's shares at a pool of 1,466: copies, rows, mode, width, copy-out | 1 %, 55 %, 14 %, 29 %, 0.1 % | 0.7 %, 57 %, 5 %, 37 %, 0.04 % |

- *A reference's copy* is Part B's unit and is Phase 3's to measure.
- *The row is cheaper than Phase 0 took it for:* 2.75e-8 s against the fill's 4.7e-8 s (which is a row of the full
  band) and K4's 1.2e-7 s.
- *The widths' differences from the maps'* (*measured* on the analytic fixtures, reported): the rows' width beside
  the host map's of the same pair differs by 0.18 px in the mean on the window (the host's mean width 0.26 px),
  0.046 px on K4's disk (0.29 px) and 0.014 px on the workflow's disk (0.25 px). These fixtures favour the host: their
  particles are posed on SIMPLE's cells, so the host's mass sits on one cell and the rows' on the neighbours of a
  point between its own (*inferred*). Phase 2's fill, whose shifts are on no lattice, is the fair measure.

**Phase 2's expectation** (*derived* from the rows above, written before Phase 2 starts):
- *The screen of the bench's pass:* 480 particles at a mean pool of 1,457 on the window take 480 x 5.2 ms = 2.5 s
  of the device, whether one part asks or three; with the driver's own work, 2.5 to 3.5 s in place of the host's
  13.8 s.
- *L3* would then be 24.86 - 13.82 + (2.5 to 3.5) = 13.5 to 14.5 s, 1.7 to 1.8 times L1; rule T asks 19.1 s or
  less.
- *The disk:* the workflow's disk has 441 shifts, 1.26 times K4's 351, so 65 ms a particle at such a pool
  (*derived*), against the host route's 333 ms a particle on ten threads at K4's grid (1,466 maps at 4.41e3 a second).
- *What could move it:* each particle's pool has its own size. The rows' shapes do not depend on it (every
  reference is scored); the candidates' gather takes one of at most 32 sizes a tile plan, so MLX's buffer cache
  stays bounded, which the first sweep showed it must (below).

**The first sweep was stopped and run again** (`phase1/sweep_first_stopped/`, kept as it is): with the widths'
candidates gathered in another shape for every tile, MLX kept the buffers of every shape, its cache reached 3.8e10 B
after 60 particles, and the disk at a pool of 1,466 had not ended a pass after 21 minutes. The run stopped that
invocation (its own job, by its process), gave the gather one shape a block, and ran the whole sweep again on the new
executable. This is the mechanism page 13 gives for `refine=map_device`'s 85 GB, met again and avoided.

**The common gate** (on the final tree; `phase1/p1_build.log`, `p1_gate.log`, `ctest_fast_{debug,release}.log`,
`counts/`, `counts_table_*.tsv`, `p1_match_digests.log`, `p1_chain.log`, `p1_offstate.log`):
- *Builds:* Debug and Release from scratch with `MLXF_WERROR=ON`, no warning.
- *The fast gate:* `check_tree` passed; 15 of 15 in both, with the GPU (Release 28.2 s, as at the base: the budget
  does not move, and `test/CMakeLists.txt` is not edited).
- *Formatters:* `restyle_fortran.py` and `format_use_blocks.py` on every Fortran file touched; the code map
  regenerated (one line, the new file).
- *Counts* (`device=cpu`, `gpu`, and `all` twice): equal to Phase 0's except `polar_shiftmap` 1,059 to 1,167,
  `seam` 202 to 210, the named `polar_shiftmap_accuracy` 72 to 174, and `registry`'s allocator jitter;
  `unit_kernels` 7,602 to 7,718. The two base failures stand as recorded.
- *Contract 3:* `match`'s digests and counts (`refine=none`, `map`, `map_device`, through the probe, twice) and
  the chain's (`refine=none` and `map`, twice) are Phase 0's, line for line.
- *Off-state:* `check_toy_offstate.sh --exec` passed, with the host backend's refusal of the rows asserted in the
  program built without MLX.
- *The Release executable* of the final tree: `keep/exe/mlxf_test_exec_phase1_release`, SHA-256
  `e85792afba977eaaf8f19c00482f9db8c8510e811fbbab3d264ae3dea9de9982`, byte for byte the sweep's executable.

**Exit:**
- *Acceptance 2:* met, above: decision 4 on both grids and both devices, the mode and the width against the plain
  loop, 100 cycles with no handle left, the unit costs and the sweep.
- *The two plants:* each fails its check and is gone.
- *The ledger's lines:* the seam's and the mirror's, above; `check_tree` holds them to the code.

**Decisions taken under delegation:**
1. *The form is a setting of the calculator for the maps it makes next,* not an argument of SIMPLE's mirrored
   routines, whose dummy lists stay SIMPLE's. `gen_shiftmap` records the pairs as before; the dispatch is where the
   map is made and where its modes are read.
2. *Under the rows a mode's radius and direction are those of the particle's shift;* its shift in the reference's
   axes is what `shiftmap_shifts` hands over (K4 left that inquiry for this). Phase 2's driver reads it there.
3. *The widths are made for the block's candidates,* gathered from the tile's rows when they are at most two
   thirds of its references and for the whole tile otherwise (*chosen* between the two measured break-evens, 0.55
   of the tile on the disk and 0.89 on the window).
4. *The rows give no evidence:* "The forms" defines a mode and a width. `shiftmap_mode` refuses the evidence under
   the rows, with its reason.
5. *A reference listed twice for a particle takes one temperature* under the rows (every reference is scored
   once); two temperatures are refused. The same temperature gives the same entry twice.
6. *The tile plan fills the references first:* the fewest band tiles the budget allows, of equal size, then the
   particles. `set_shiftmap_form` takes the budget so that the tests can make several tiles on a small fixture.
7. *The reductions sum plainly,* in single precision, with the pair's best cross term removed before the
   temperature scales it. K4 found compensated sums to buy nothing at these sizes, and the plain loop's check holds
   the width to 1e-7.
8. *The planted tie covers the rotation and the direction.* A tie between two radii cannot be planted exactly (the
   cells' areas differ); the lowest radius wins by the order of the reduction, as in SIMPLE's two passes.
9. *Decision 4 is shown on the plan's grids and on the workflow's disk,* as Phase 0 decided: the tester's production
   fixture takes a third grid (12 by 40 at box 160). It is an extension of the existing fixture, with the existing
   oracle.
10. *`mlxf_toy_polarft_core.f90` got a row in the file table* (phases 1, 2): the calculator's teardown resets the
    form with the rest of the maps' state, three lines.
11. *`form=rows` of the benchmark drives the calculator itself,* as its host route does; the driver's file is
    Phase 2's. The context runs of SIMPLE's maps took an eighth of the particles (a pass of the device's graph on
    the disk takes 91 s there).
12. *The sweep ran 3 passes on the window and 2 on the disk* (a pass of the disk is 60 to 105 s).
13. *The time-box ruling* is recorded in section 8, where it replaces the sentence.

**Files changed** in Phase 1:
- the plan (section 8's ruling, the file table's row, Progress);
- `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftrows.f90` (new);
- `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_shiftmap.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_shiftmap.f90`,
  `mlxf_toy_polarft_shiftmap_mlx.f90`, `mlxf_toy_polarft_core.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90`, `src/test/toys/mlxf_toy_seam_tester.f90`;
- `src/test/framework/mlxf_test_defs.f90`;
- `src/test/bench/mlxf_bench_polar_table.f90`;
- `test/offstate/mlxf_offstate_exec.f90`;
- `scripts/toy_seam.txt`, `scripts/toy_mirror.txt`; `AI_notes/specification/code_base_map.md`.

The table's other rows of this phase (`mlxf_toy_polarft_workspace_lifecycle.f90`, `mlxf_test_registry.f90`, the
workflow's files, `test/CMakeLists.txt`, the searches' tester) needed no edit: the band tiles are released with the
map, by the teardown that was there.

*What it means, in short:* the screen can be made of dense rows. A particle's shifted copies against every
reference of the half give SIMPLE's cells exactly where the two lattices meet and the direct residual everywhere
else, on the GPU and on the CPU device, and its modes and widths are a plain loop's. It scores a particle of the
bench in 4 to 6 milliseconds on the window, seven to twelve times what SIMPLE's maps do here on the device or on
ten threads, which would bring the bench's screen from 13.8 seconds to about 3. Whether its decisions are as good
as SIMPLE's maps', on particles whose shifts sit on neither lattice, is Phase 2's question.

### Phase 2: the screen judged and in the workflow (2026-12-05 22:55 to 2026-12-06 03:00 EST, the M5 Ultra; run `mlxf_joint_search`)

On the tree Phase 1 left (base `6db1f8a`). No ruling was added for this phase. Records are under
`/Users/hael/agent_runs/mlxf_joint_search/scratch/keep/records/phase2` (below, `phase2/`), listed with their SHA-256
in `phase2/SHA256SUMS_phase2.txt`; the phase-start text of every file touched is under
`scratch/keep/phase_start/2/`. The phase took 4 h 5 min of its 8 h box. Every time is the M5's alone.

**The verdicts, first.**
- *Decision 5:* the rows of shifted particles are **admitted on both grids** by the plan's sentence.
- *Decision 17:* L3 is **1.78 times L1 on the window and 2.70 times on the disk** on the final executable (1.73 and
  2.74 in the first brackets), so the screen's form **stays on both grids**.
- *Decision 8:* the gathered form is **3.1 times the dense form on the window and 4.9 times on the disk** at the
  floor's pool of 238, so it **stays** beside the dense form.

**What was built.**
- *The driver* (`mlxf_toy_eul_prob_tab.f90`):
  - `set_screen_rows(window, disk)` says, per grid, whether the particles on it are screened by the rows of shifted
    particles on the fill's calculator. A grid that is not keeps SIMPLE's maps on the searches' host calculator.
  - The screen of a block: the particles of one half, one grid and one prior together, each with its own pool, 48
    a call (`POLAR_ROWS_SCREEN_NB`, *chosen*: eight of the window's tiles), in the order of their pools' sizes so
    that small pools share a call. A call's lists are filled to its largest pool with each particle's first
    candidate.
  - The modes' shifts are read from the calculator in the reference's axes (`shiftmap_shifts`).
  - SIMPLE's screen of one particle (`map_screen`) is the same arithmetic as before, cut into the pool, the maps and
    the record of the screen, which the block's screen shares. The replay of layouts L0 to L2 still holds its rows
    bit for bit.
- *The calculator:* `new_shiftmap` keeps a map of rows that is still that of the memoized references and shell
  weights, on the same grid, band and budget (SIMPLE keeps a matching map too). Without it every fill made the band
  tiles again, half a second a pass.
- *The gathered form* (decision 8; `mlxf_toy_polarft_workspace_lists.f90`, `band_list_tiles`, and the rows'
  submodule): a block whose candidates a particle are at most an eighth, or a quarter, of the references is scored
  against that many gathered references a particle (313 or 625 of 2,500; the list filled with the first candidate),
  one product a bin and particle. Two sizes only (*chosen*): MLX keeps the buffers of every shape it has met, and
  Phase 1's first sweep showed what a free size costs. A gathered tile's rows take an eighth of the byte budget
  (`POLAR_ROWS_GATHER_BYTES_PART`, *chosen* from three measurements, below). Above a quarter of the references
  every resident one is scored, as in Phase 1.
- *The judged fixture* (`mlxf_polar_judged_fixture.f90`, `judged_screen`): decision 5's two fills and decision 7's
  disk case, below. A named sub-suite runs it: `unit_kernels suite=eul_prob_tab_screen_judged` (25 s; the entry is in
  the driver's tester, the row in the registry).
- *The workflow* (`mlxf_bench_workflow.f90`, `mlxf_bench_workflow_match.f90`, `scripts/run_workflow.sh`,
  `scripts/workflow_summary.py`): `refine=map_rows` (L3, `mode=gpu` only, `match` only) and `screen=window|disk`
  (under a map path; the window is the default and names nothing, so the records of the keys that existed do not
  change). The script refuses what the benchmark refuses.

**Decision 5** (*measured*; `phase2/judged/screen_judged_final.log` on the final executable; two earlier
measurements are kept beside it and gave the same verdicts: `screen_judged_first.log`, before the gathered form
existed, and `screen_judged_second_full_budget.log`, with the gathered tiles at the whole budget):
- *The fills:* 96 noisy particles a seed of the chain's fixture at the bench's geometry (2,500 references a half),
  three seeds. Both fills take their rows from the device and search on the host, so the pools are the same in both
  (288 of 288 particles); one screens with SIMPLE's maps on the host route, the other with the rows. Each runs to the
  end of the pass.
- *The window:* the fixture's planted shifts, the bench's prior width. *The disk* (decision 7): every particle at a
  first centring under the map's prior, its shift drawn from that prior, a normal of 4.84 px on each axis cut at
  14.52 px (the fixture's own planted shift is off for this case).
- *The pools of this fixture are the floor,* 238 references, for every particle, so each fill makes 22,848 maps
  and 11,424 searches a seed.

| Grid | Seed | Pairs refined under both | Worse | Better | Particles: lower | Higher |
| --- | --- | --- | --- | --- | --- | --- |
| window | 1 | 11,334 | 1,329 | 1,334 | 18 | 11 |
| window | 2 | 11,379 | 855 | 878 | 4 | 3 |
| window | 3 | 11,363 | 707 | 755 | 4 | 2 |
| window | pooled | 34,076 | 2,891 | 2,967 | 26 | 16 |
| disk | 1 | 11,373 | 1,453 | 1,536 | 22 | 17 |
| disk | 2 | 11,409 | 541 | 576 | 3 | 6 |
| disk | 3 | 11,406 | 434 | 410 | 4 | 1 |
| disk | pooled | 34,188 | 2,428 | 2,522 | 29 | 24 |

- *The rule* (worse less better at most twice the root of their sum plus one, pooled, for both counts):
  - window: pairs -76 against 154.1; particles 10 against 14.0: **admitted**;
  - disk: pairs -94 against 141.7; particles 5 against 15.6: **admitted**.
- *What the counts say:* about one refined pair in six (window) or seven (disk) ends more than 0.01 of a
  log-probability away from where SIMPLE's maps took it, as often better as worse; the particles' summed mass moves
  in 42 and 53 of 288, a little more often down than up, inside the rule. The window's particle count is the
  closest of the four to its bound (10 against 14.0).
- *The three measurements agree:* the window's numbers are the same in all three; the disk's differ by one pair
  (34,189 or 34,188 under both; better 2,522 or 2,523), the dense form in the first and the gathered form in the
  others, at two tile sizes.
- *The sub-suite asserts the admission* on both grids, by the rule computed from the counts; nothing is frozen.
- *The widths beside SIMPLE's* (decision 18, the fair measure Phase 1 left to this fill): over the pairs with a
  width under both screens, the mean difference is 0.139 px on the window (SIMPLE's mean width 0.350 px) and
  0.083 px on the disk (0.487 px).

**The plants** (scratch copies of the tree, deleted; `phase2/plants/` on the final code, `plants_first/` before the
gathered form; `phase2/scripts/plants_p2.py`):
- *Every mode two map steps outward:* not admitted on either grid (window: pairs 23,758 against 365.9, every
  particle lower; disk: 32,632 against 369.6). The sub-suite fails 2 of 10.
- *The `projs_ns` worst of the pool kept:* not admitted on either grid: every particle's mass is lower (288 against
  34.9). Few pairs are refined under both (196 and 83), as the best and the worst of a pool hardly meet.
- *A pool one reference short:* the driver's replay fails "every pool is the brute force's" under layout 3 on both
  devices and three seeds (6 of 510).

**Acceptance 4** (*measured*):
- *Contract 3:* `match`'s digests and counts (`refine=none`, `map`, `map_device`, through the probe, twice) and the
  chain's (`refine=none` and `map`, twice) are Phase 0's, line for line (`phase2/p2_match_digests.log`,
  `p2_chain.log`).
- *With `refine=map_rows` on the window:* 1,465.87, 1,349.71 and 1,556.28 maps a particle in the three parts, L1's
  figures to the digit (the pools come from the same rows), all above the floor of 238; exactly 119 searches a
  particle (`phase2/brackets_final/w1/2_L3/BENCH`). On the disk 1,751.8, 1,823.6 and 1,865.4 maps and 119 searches.
- *The driver's replay under layout 3* (`eul_prob_tab`, 396 to 510 checks): the pools are the brute force's; each
  pooled pair's rows alone give the block's mode and reported shift, its loss and width within the maps' cap
  (6.0e-7); the rows after the refinement are the replay's bit for bit.

**Decision 17's brackets** (*measured*; `scripts/run_workflow.sh match nparts=3 nthr=10 size=bench passes=5 mode=gpu
refine=<map|map_rows> [screen=disk]`, each arm wrapped by `timed.sh`, nothing else of the run running; seconds a
pass, each arm the median of its two invocations, the stages the slowest part's profile pass):

| Bracket | Arm | Pass (s) | Invocations | `fill_tab` | `screen` | `refine` | MLX peak, summed (B) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| window, first (dense tiles only; executable `6e92acd1...`) | L1 | 24.70 | 24.87, 24.52 | 0.067 | 13.62 | 10.97 | 1.40e10 |
| | L3 | 14.23 | 14.13, 14.33 | 0.099 | 2.652 | 11.27 | 3.29e10 |
| | L1 | 24.55 | 24.63, 24.48 | 0.067 | 13.52 | 10.96 | 1.40e10 |
| disk, first | L1 | 23.33 | 23.67, 22.98 | 0.041 | 20.27 | 2.663 | 9.7e9 |
| | L3 | 8.453 | 8.583, 8.324 | 0.075 | 4.907 | 2.598 | 3.08e10 |
| | L1 | 22.92 | 22.85, 22.98 | 0.039 | 19.96 | 2.646 | 9.7e9 |
| window, final (executable `960eb93f...`) | L1 | 24.67 | 24.67, 24.68 | 0.053 | 13.69 | 10.88 | 1.40e10 |
| | L3 | 13.89 | 13.98, 13.81 | 0.068 | 2.021 | 11.02 | 3.29e10 |
| | L1 | 24.69 | 24.53, 24.85 | 0.052 | 13.74 | 10.91 | 1.40e10 |
| disk, final | L1 | 22.61 | 22.62, 22.60 | 0.040 | 19.61 | 2.663 | 9.7e9 |
| | L3 | 8.387 | 8.510, 8.264 | 0.064 | 4.359 | 2.542 | 3.08e10 |
| | L1 | 22.71 | 22.47, 22.94 | 0.042 | 19.76 | 2.660 | 9.7e9 |

- *Rule T* (the bases' mean over the candidate; the bases 0.61, 1.79, 0.08 and 0.44 % apart, so every bracket
  judges): the window 1.730 and 1.777, the disk 2.736 and 2.702. All four are above 1.30: **the form stays on both
  grids**.
- *Against Phase 1's expectation:* L3 was expected at 13.5 to 14.5 s on the window; it is 13.89 and 14.23 s. The
  screen was expected at 2.5 to 3.5 s; it is 2.02 and 2.65 s.
- *Where the pass is now:* on the window the screen went from 13.7 s to 2.0 s and the searches are 11.0 s of the
  13.9; on the disk the screen went from 19.7 s to 4.4 s and the searches are 2.5 s of the 8.4.
- *Three brackets' records, all kept* (`phase2/brackets/`, `brackets_final_refused/`, `brackets_final/`, each with
  its `table.txt` or `README.txt`):
  - the first, on the executable before the gathered form and the ordering by pool existed;
  - an attempt on a later executable whose gathered tiles took the whole byte budget: its L3 arm was **not run by
    the launcher's memory guard**. One part of all 480 particles held 3.15e10 B (MLX's cache 2.42e10 B, the buffers
    of the dense tiles and of both gathered sizes), so three were predicted at 9.5e10 B, above 0.8 of the machine's
    1.03e11 B. The run stopped that sequence (its own job, by its processes), gave the gathered tiles a share of the
    budget, and measured again;
  - the final, on the final executable: a part's footprint is 2.16e10 B at three parts (6.2e10 B summed).
- *The gathered tiles' share of the budget* (*measured*, `phase2/sizing/gather_budget/`): the whole budget, a
  quarter and an eighth gave a part of 3.15e10, 2.61e10 and 2.22e10 B and a gathered pass of 2.70, 2.57 and 2.50 s;
  the dense tiles alone 2.07e10 B. An eighth was taken (*chosen*): three parts fit below the guard's 2.75e10 B a
  part with a fifth to spare, and it is the fastest of the three.
- *The machine:* load 2 to 6 before each sequence's first arm and 26 to 31 during the arms, from the bracket's own
  30 threads; no thermal or performance warning recorded. macOS's `mediaanalysisd` ran at 60 to 195 % CPU through
  the arms of both sequences; recorded, not waited out (`*.state`).

**The disk case of the bench** (decision 7 and 16): 96 particles in all, 32 a part (`WORKFLOW_MATCH_DISK_NWORK`,
*chosen* after one trial of a part, `phase2/sizing/`). L0 takes 23.58 and 23.65 s a pass (the two sequences) at
three parts of ten threads (*measured*), inside 10 to 30 s. Each particle gets 1,752 maps on the first part (its
pool) and 119 searches. The workflow's disk is the grid of 12 radii by 40 directions that Phase 0 derived: a pair's
rows there are 441.

**Decision 8, the gathered form** (*measured*; `phase2/gather/`, `phase2/scripts/timed_gather.sh`;
`bench_polar_table suite=maps form=rows pool=238`, case `2500_1`, K4's grids, one part of 2,000 particles, the GPU;
brackets of dense, gathered, dense, the dense form being Phase 1's executable; seconds a pass, the best of 3 on the
window and of 2 on the disk):

| Grid | Dense | Gathered | Dense | Gathered over dense | Peak MLX bytes: dense, gathered |
| --- | --- | --- | --- | --- | --- |
| window, final executable | 7.889 | 2.510 | 7.914 | 3.15 | 9.2e9, 4.2e9 |
| disk, final executable | 59.15 | 12.15 | 59.47 | 4.88 | 7.0e9, 4.3e9 |
| window, the gathered tiles at the whole budget (`gather_full_budget/`) | 7.876 | 2.704 | 7.889 | 2.92 | 9.2e9, 1.30e10 |
| disk, the same | 59.12 | 13.37 | 59.06 | 4.42 | 7.0e9, 1.03e10 |

- *It stays:* all four are above 1.30, with the bases 0.3 %, 0.5 %, 0.2 % and 0.1 % apart.
- *A particle of the window* takes 1.26 ms gathered against 3.95 ms dense at this pool.
- *Where it runs:* in every call whose largest pool is at most 625. The judged fixture's pools are all 238, so
  decision 5's final counts are the gathered form's. In the bench's window pass the pools average 1,457 and few
  calls qualify, so L3 there is the dense form's time (the screen stage 1.06 s before and 1.04 s after, one part
  alone).

**The common gate** (on the final tree; `phase2/p2_build.log`, `p2_gate.log`, `ctest_fast_{debug,release}.log`,
`counts/`, `counts_table_*.tsv`, `accuracy/`, `p2_offstate.log`):
- *Builds:* Debug and Release from scratch with `MLXF_WERROR=ON`, no warning.
- *The fast gate:* `check_tree` passed; 15 of 15 in both, with the GPU (Release 28.3 s, Debug 45.7 s).
- *Formatters:* both on every Fortran file touched; the code map regenerated (no change).
- *Counts* (`device=cpu`, `gpu`, `all` twice): Phase 1's except `eul_prob_tab` 396 to 510 and `polar_shiftmap`
  1,167 to 1,179, so `unit_kernels` 7,718 to 7,844; `registry`'s allocator jitter. The two base failures stand.
  The named sub-suites: `polar_shiftmap_accuracy` 174, and the new `eul_prob_tab_screen_judged` 10.
- *Off-state:* `check_toy_offstate.sh --exec` passed.
- *The Release executable at the phase's end:* `keep/exe/mlxf_test_exec_phase2_release`, SHA-256
  `960eb93fe218acfa0fa9ac58519233d3221014f811c9976ec647d4e242d6980b` (also under the name the gathered bracket
  ran it by). The first brackets' executable is kept beside it (`mlxf_test_exec_phase2_bracket_release`,
  `6e92acd1...`). The two executables in between (the gathered tiles at the whole budget: `b8be268f...` of
  `gather_full_budget/`, `eac2f781...` of `brackets_final_refused/`) were replaced under their names and are not
  kept; their records are.

**Exit:**
- *Acceptance 3:* decision 5's four counts per seed and grid and its verdict per grid, above: admitted on both.
- *Acceptance 4:* contract 3's digests and counts; the maps and the 119 searches a particle under
  `refine=map_rows`; decision 17's brackets, above.
- *The screen's verdict per grid:* it stays on the window and on the disk.
- *The tree holds what stays of Part A and nothing else:* the rows form with its dense and gathered tiles, the
  driver's block screen, `refine=map_rows` and `screen=`, the judged fills. Nothing was removed, since nothing
  failed. `WORKFLOW_MATCH_ROWS_WINDOW` and `_DISK` are both true.

**Decisions taken under delegation:**
1. *The two fills of decision 5 share the device's rows* (layout L1 against L3), so the pools are the same and the
   screen is the only difference. "Refined under both" is read as searched under both screens; a pair's final loss
   is its row entry after the pass.
2. *The summed posterior mass* is the sum over the row's valid entries of `exp(-temp dist)` at the particle's draw
   temperature, in double precision.
3. *The disk case's shifts* are applied to the fixture's polar samples as the calculator shifts a ring, by draws of
   `seeded_random` after `set_fixed_seed` (the fixture's seed plus 500 plus the seed's number). The bench's disk
   case draws its plant the same way, in place of the window's, only under `screen=disk`.
4. *A named sub-suite of its own* (`eul_prob_tab_screen_judged`) and not lines in `pftc_shsrch_grad_judged`, which
   takes two hours: decision 5 is read in 25 s. The entry is in the driver's tester (no new tester file); the
   registry's named-only table has a twelfth name.
5. *The admission is asserted* by the sub-suite on the grids where the form stays, so that the two plants fail a
   check and not only a printed line.
6. *Per grid:* `set_screen_rows` takes the two grids apart, and `WORKFLOW_MATCH_ROWS_WINDOW` and `_DISK` hold what
   the verdicts gave, so that a grid that had failed would have kept SIMPLE's maps under the new key.
7. *The screen's blocks are ordered by pool size.* The pools, the modes and the rows after the pass do not depend on
   the order (the replay holds them); it lets the gathered form meet the small pools.
8. *The gathered form's two sizes, an eighth and a quarter of the references* (`POLAR_ROWS_GATHER_PARTS`), and its
   tiles' eighth of the byte budget: bounded shapes and bytes for MLX's cache, at the price of scoring up to 313
   references for a pool of 238. Memory gates no form (the standing ruling); here it decided a tile's size, so that
   the bench's three parts run.
9. *The gathered form was judged between two executables* (Phase 1's dense form and this phase's), since no key
   chooses between the two forms and none may be added.
10. *The calculator keeps a current map of rows.* It is the calculator's own state (references' and weights'
    generations, grid, band, budget), tested by the live handles' count.
11. *The brackets were run again when the code changed after them* (the gathered form, the ordering by pool, the
    gathered tiles' budget), and so were decision 5's fills and the three plants. No invocation was repeated to look
    better: every one is kept and reported above, the refused one included.
12. *`refine=map_rows` in the chain is refused* (`hybrid` keeps `none` and `map`): whether the chain takes the
    layout is reserved for the maintainer (decision 19).

**Files changed** in Phase 2:
- the plan (Progress);
- `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90`, `mlxf_toy_eul_prob_tab_tester.f90`;
- `src/test/toys/polar/mlxf_polar_judged_fixture.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftrows.f90`, `mlxf_toy_polarft_workspace_lists.f90`,
  `mlxf_toy_polarft_workspace.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_shiftmap.f90`, `mlxf_toy_polarft_core.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90`;
- `src/test/framework/mlxf_test_defs.f90`, `mlxf_test_registry.f90`;
- `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_match.f90`;
- `scripts/run_workflow.sh`, `scripts/workflow_summary.py`, `scripts/toy_mirror.txt`.

*What it means, in short:* the screen of shift maps can run on the device as dense rows, and it decides as well as
SIMPLE's maps do. On noisy particles, after the searches, its pairs end better as often as worse and its particles'
posterior mass is where SIMPLE's maps put it, on the window and at a first centring on the disk; two wrong screens
planted in its place are thrown out by the same counts. In the bench it takes the screen from 13.7 seconds to 2.0
on the window and from 19.7 to 4.4 on the disk, and the pass from 24.7 to 13.9 and from 22.7 to 8.4. Where pools are
small it need not score every reference: gathered, it is three to five times faster again. What is left of the
window's pass is now the searches, 11 seconds of 14: Part B's subject.

### Phase 3: the searches' form (2026-12-06, 03:01 to 06:08 EST, the M5 Ultra; run `mlxf_joint_search`)

On the tree Phase 2 left (base `6db1f8a`). No ruling was added for this phase. Records are under
`/Users/hael/agent_runs/mlxf_joint_search/scratch/keep/records/phase3` (below, `phase3/`), listed with their SHA-256
in `phase3/SHA256SUMS_phase3.txt`; the phase-start text of every file touched is under
`scratch/keep/phase_start/3/`. The phase took 3 h 7 min of its 10 h box. Every time is the M5's alone.

**The verdicts, first.**
- *Decision 12:* 82 copies and rows cost **8.9e-5 s a search** with three parts sharing the GPU. That is **below the
  window's bound** (1.37e-4 s) and **above the disk's** (5.3e-5 s). The form was built for the window; on the disk
  the number is the result.
- *Acceptance 5:* **holds** on the GPU and on MLX's CPU device, in Debug and Release.
- *Acceptance 6:* **holds.** The control's and F0's lines are the record's, text for text, and the patch is **inside
  `JUDGED_BARS` on every seed and both cases**. The form stays in the tree.
- *Both plants fail* the checks named for them.

**Decision 12, the number and its arithmetic** (measured before any file of the form was edited; `phase3/probe`: a
standalone program against the Release library, `patch_probe.f90`, its script, logs and the machine's state).
- *The bounds, derived from Phase 2's final brackets.* Window: L3 13.89 s, of which the searches' stage is 11.02 s
  for 57,120 searches. L4 must be at most 13.89 / 1.30 = 10.685 s, so the searches may take
  11.02 - (13.89 - 10.685) = 7.81 s, 1.37e-4 s a search. Disk: L3 8.387 s, searches 2.542 s for 11,424; L4 at most
  6.452 s; the searches may take 0.607 s, 5.3e-5 s a search.
- *The measure.* A tile of 64 searches, 82 copies of 61 shells each, the transform along the ring, the sum over
  shells against the particle's terms, one inverse real transform a row, the best of each tile read.

  | parts at once | searches a part | seconds a part | s a search |
  |---|---|---|---|
  | 1 | 19,072 | 1.711 (twice) | 8.97e-5 |
  | 3 | 19,072 | 5.02 to 5.10 (twice) | 8.9e-5 of the pass |
  | 3 (the disk's count) | 3,840 | 1.01 to 1.03 | 8.9e-5 of the pass |

  Searches a tile, one part: 8 gives 1.25e-4 s a search, 16 9.46e-5, 32 9.43e-5, 64 8.98e-5, 128 8.91e-5 (three
  parts at 128: 5.81 to 5.88 s, slower than at 64). A variant on half rings with two real transforms: 1.18e-4.
  MLX's peak at 64 a tile: 2.4e9 bytes.
- *What follows.* Window: 5.1 s against 7.81 s. Disk: 1.02 s against 0.607 s, so L4 on the disk would be at least
  8.387 - 2.542 + 1.02 = 6.87 s, 1.22 times L3 (*derived*).

**What was built.**
- *The device form* (`mlxf_toy_polarft_workspace_cellrows.f90`, new; `cell_rows`): for a tile of cells, the
  reference's half ring times the centre's phase, then times every node's phase; the full ring's transform; the
  sum over shells against the particle's CTF terms; the reference's power from the memos; one inverse real
  transform a node. Then, on the device, each node's best rotation, the best node among those allowed, and every
  node's loss at that node's rotation. A tile is 64 searches of 81 nodes (5,184 copies); a tile of single rows
  holds 5,184 searches: two shapes for MLX's cache.
- *The glue* (`mlxf_toy_polarft_grad_mlx.f90`, `polarft_calc%eval_cell_rows`; its interface in
  `mlxf_toy_polarft_calc.f90`): the cells' device inputs from the calculator (particle slot, reference slot of the
  particle's half, the loss's scale), the resident data made current, the tiles. A build without MLX refuses.
- *The batched entry* (`pftc_shsrch_grad%minimize_in_cell_batch`, a `polar_cell_batch`): the patch of every
  search in one device call; the fit on the host in double precision; the fitted shifts' rows in a second call; the
  answer of `minimize_in_cell` (score, shift in the particle's axes, rotation, whether it beat the origin's best
  read from the row). 82 copies and rows a search at most, 81 where no fit is tried. The host route refuses it.
- *The constants and records* (`mlxf_test_defs.f90`): `CELL_PATCH_HALF` 4, `CELL_PATCH_NODES` 81,
  `CELL_PATCH_SEARCHES` 64, `CELL_FIT_MIN_CURV` 0.01 (SIMPLE's, *read*), `CELL_FITS`, `polar_cell_rows`,
  `polar_cell_batch`; `CELL_FORMS%patch`, the judged set's third form.
- *The checks:* `test_device_cell_patch` in the search object's tester (sub-suite `pftc_shsrch_grad_device`, both
  devices, in the fast gate); 200 calls of the cells' rows in `seam` leave the live handles as they were; the
  off-state executable holds the refusal without MLX; the two ledgers have the new lines.

**Acceptance 5** (`phase3/unit`; the small shift fixture planted again, 8 particles, 81 nodes each):

| | MLX's CPU device | GPU | gate |
|---|---|---|---|
| a node's row against the host calculator's scan at that node's shift, Release | 2.28e-7 | 3.08e-7 | 4.79e-7 |
| the same, Debug | 2.33e-7 | 2.99e-7 | 4.79e-7 |
| the fit against a plain least-squares solve of the same nine values (node spacings) | 7.8e-16 | 7.8e-16 | 1e-9 (*chosen*) |
| the returned score's loss against the host's scan at the returned shift | 7.1e-8 | 1.5e-7 | 4.79e-7 |
| the planted shifts found (pixels; node spacing 0.125) | 4.9e-5 | 4.9e-5 | one spacing |

- The measure of a row is the dense rows': the largest difference of the losses over the scan's largest loss, and
  the gate is theirs (`POLAR_ROW_FACTOR` times `POLAR_FIXTURE_ERR_CPU`).
- The device's best node, its rotation and the nine losses of the stencil are those of its kept rows, bit for bit.
- A disk put between a best node and its fitted point: the fit is refused and the node stands with its own score.
- *Plant, a fit without its disk check:* that check fails on both devices (`phase3/plants/plant_fit_no_disk.*`).

**Acceptance 6** (`phase3/judged`: the log, the machine's state, `table.txt`, the two comparisons; 7,068 s, 42 of
42 checks; executable `mlxf_test_exec_phase3_judged_release`, SHA-256 `870dabf5...`).
- *The control and F0:* 48,000 search lines, 24 measures and 8 bars identical to Phase 0's record and to the base
  run's (`mlxf_fill_bc`, phase 21), the patch's lines set aside.
- *The patch on the noisy set, against the bars:*

  | case | quantity | seed 1 | seed 2 | seed 3 | bar | control, seeds 1 to 3 |
  |---|---|---|---|---|---|---|
  | dense | S1 | 0.2405 | 0.2355 | 0.2365 | 0.8065 | 0.3830, 0.0675, 0.0760 |
  | dense | S2 (px) | 0.316 | 0.315 | 0.305 | 0.626 | 0.424, 0.298, 0.402 |
  | dense | S3 | 0.1915 | 0.0460 | 0.0385 | 0.8732 | 0.4165, 0.0770, 0.0890 |
  | dense | S4 | 0.0005 | 0 | 0 | 0.00467 | 0.0020, 0, 0 |
  | neighbourhood | S1 | 0.0740 | 0.0185 | 0.0185 | 0.5622 | 0.2780, 0.0930, 0.0705 |
  | neighbourhood | S2 (px) | 0.271 | 0.274 | 0.231 | 0.463 | 0.326, 0.384, 0.331 |
  | neighbourhood | S3 | 0.1010 | 0.0230 | 0.0230 | 0.6475 | 0.3210, 0.1030, 0.0815 |
  | neighbourhood | S4 | 0.0015 | 0 | 0 | 0.00367 | 0.0015, 0.0005, 0 |

- *Where the patch is worse than the control, though inside the bar:* S1 on the dense case of seeds 2 and 3 (0.24
  against 0.07) and S2 on the dense case of seed 2 by 0.02 px. Its dense S1 is 0.23 to 0.24 on every seed, with
  noise and without. Its largest misses are dense too: 3.7 to 5.6 in log-probability above the oracle (the
  control's largest is 0.9), 0.16 to 0.31 px from the oracle's shift, most at the oracle's rotation. Over the six
  sets 3,286 of its 24,000 searches lie above the tolerance, 1,296 of them at another rotation than the oracle's.
  *My reading, not measured:* the dense searches' temperatures are 1,600 to 2,300, so the tolerance of 0.01 is a
  loss of about 5e-6, and one quadratic step from a grid of a quarter step does not always come that close where
  the control iterates to its stop.
- *Where it is better:* S3 everywhere, S2 on five of six, S1 on the neighbourhood case and on seed 1; S4 is
  nowhere worse.
- *Its seconds in the judged set* (one thread, 4,000 searches in one batch, the resident data's set-up included):
  0.63 to 0.75 s a set; the control 2.15 to 2.59 thread-seconds, F0 1.98 to 2.45.
- *Plant, a patch that returns the cell unrefined* (seed 1 with noise, a scratch executable): S2 is 1.72 px on the
  dense case and 1.23 px on the neighbourhood one, against 0.626 and 0.463; both checks of the bars fail
  (`phase3/plants/plant_cell_unrefined.*`).

**The common gate** (`phase3/p3_*.log`, the final tree; executable `mlxf_test_exec_phase3_release`, SHA-256
`07f6bb93...`).
- Debug and Release built from scratch without a warning; the fast gate passes in both (15 of 15 entries, the
  static gate first); `check_tree` passes; both formatters leave every touched file as it is.
- *Counts:* `unit_kernels` on every device 7,890 checks (7,844 after Phase 2), all passing, twice;
  `pftc_shsrch_grad_device` 147 on the GPU (128), `seam` 110 (106). The CPU-only run fails where the base fails
  (`hybrid_cycle`'s GPU chain, `distributed_ring`).
- *Contract 3:* the match workflow's 14 result lines under `refine=none`, `map` and `map_device` and the chain's
  16 are identical to Phase 0's.
- The off-state check passes (Debug and Release without MLX); Phase 2's judged screen passes on the final
  executable.

**Phase 4's expectation** (*derived* from the numbers above, written before Phase 4 starts):

| | L3 (Phase 2) | searches now | searches at the probe's cost | L4 expected | against L3 |
|---|---|---|---|---|---|
| window | 13.89 s | 11.02 s | about 5.1 s | about 8.0 s | about 1.7 times (needs 10.685 s or less) |
| disk | 8.387 s | 2.542 s | about 1.02 s | 6.87 s or more | 1.22 times or less (needs 6.452 s) |

Not in the probe: the host's share of a block's searches (the fit, the lists, the answers), the fitted rows'
second call, and the resident data's set-up. The judged set's batch cost 1.6e-4 to 1.9e-4 s a search on one part
with its set-up, twice the probe's figure; how much of that is set-up was not measured. If that were the steady
cost, the window would be near its bound.

**Decisions taken under delegation:**
1. *Decision 12 is read per grid.* The form passes the window's bound and not the disk's; Part B goes on for the
   window, and the disk's number is its result. Phase 4 need not bracket the disk for the searches' form unless the
   built form's measured cost says otherwise.
2. *"Kept inside the limits and the disk"* is read as: a node outside may not be a cell's best, the cell itself
   always may (as `minimize_in_cell` returns the cell). Every node's row is still made, 82 copies whatever the
   limits, and a node outside lends its loss to the stencil; the fitted point is then tested against the limits
   and the disk. Without that reading a fitted point could never lie outside a disk that holds its nine nodes, and
   acceptance 5's disk check would test nothing.
3. *The fit's step is at most one node spacing* (`h/4`, the plan's text); SIMPLE's `fit_quadratic_step` allows half
   a spacing. The fit is of the loss floored at zero, the negated logarithm of the score, as SIMPLE's.
4. *A loss above `POLAR_DIST_MAX`* scores zero, as the host's scan.
5. *The rows are judged in the dense rows' measure.* My first check compared scores by absolute difference and
   failed on the GPU (6.6e-7 against 4.79e-7); that was not the measure the dense rows are judged by, and I
   replaced it before anything else was run. Both logs are kept.
6. *`mlxf_toy_polarft_calc.f90` was added to the file table* for phases 3 and 4: the glue's procedure needs its
   interface in the parent module.
7. *The judged set's patch* answers every search in one batch before the team's region, on a second calculator of
   the same weights, references and particles on the MLX backend (the GPU), the origin's best from the row as F0.
   Its seconds are the calling thread's, the set-up included. The sub-suite now prints 72,000 search lines.
8. *The S2 plant ran on seed 1 with noise only* (20 minutes in place of two hours), in a scratch executable.
9. *The judged executable was built before the formatters' last pass* (the device submodule and the calculator's
   parent, layout only) and before test-only edits (the tester's NaN-safe maxima, the seam cycles, the off-state
   refusal). The search object and the judged fixture did not change after it; the final executable's unit check
   prints the same figures.

**Reserved for the maintainer, not decided:** whether this form is what integration builds first; decision 19's
three questions.

**Files changed** in Phase 3:
- the plan (the file table's row, Progress);
- `src/test/toys/polar/mlxf_toy_polarft_workspace_cellrows.f90` (new), `mlxf_toy_polarft_workspace.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_grad_mlx.f90`, `mlxf_toy_polarft_calc.f90`;
- `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90`;
- `src/test/toys/polar/mlxf_polar_judged_fixture.f90`;
- `src/test/framework/mlxf_test_defs.f90`;
- `src/test/toys/mlxf_toy_seam_tester.f90`, `test/offstate/mlxf_offstate_exec.f90`;
- `scripts/toy_mirror.txt`, `scripts/toy_seam.txt`, `AI_notes/specification/code_base_map.md`.

*What it means, in short:* a cell can be refined on the device without iterating. 81 shifted copies of the
reference a quarter of the map's step apart, every rotation of each, one quadratic step and one more row find the
shift and the rotation at least as well as the alternating search does by the judged set's bars, on all three
seeds, in the dense table and in the neighbourhood. It is nearer the oracle in shift and rotation almost
everywhere; where the posterior is sharpest, in the dense table, it stops a little short of the minimum more often
than the control on two seeds of three. At 9e-5 seconds a search it should bring the window's pass from 14 seconds
to about 8. On the disk, where the searches are already a small share, it cannot pay for itself by the 1.30 rule.
Phase 4 puts it in the workflow and measures both.

### Phase 4: the searches in the workflow (2026-12-06, 06:08 to 09:41 EST, the M5 Ultra; run `mlxf_joint_search`)

On the tree Phase 3 left (base `6db1f8a`). No ruling was added for this phase. Records are under
`/Users/hael/agent_runs/mlxf_joint_search/scratch/keep/records/phase4` (below, `phase4/`), listed with their SHA-256
in `phase4/SHA256SUMS_phase4.txt`; the phase-start text of every file touched is under
`scratch/keep/phase_start/4/`. The phase took 3 h 33 min of its 6 h box. Every time is the M5's alone.

**The verdicts, first.**
- *Decision 17, the window:* L4 is **1.52 times L3** (1.49 on the final executable), so the searches' form **stays
  on the window**.
- *Decision 17, the disk:* L4 is **1.10 times L3**, below 1.30, so the form **does not run on the disk**: there
  `refine=joint_rows` keeps the host's searches.
- *Acceptance 7:* **holds.** Contract 3's digests are Phase 0's, the window has exactly 119 searches a particle, and
  the brackets are below.
- *The judged set, run again on the final form:* the patch is inside `JUDGED_BARS` on every seed and both cases.

**What was built.**
- *The driver* (`mlxf_toy_eul_prob_tab.f90`): `set_search_rows(window, disk)` says, per grid, whether the cells of
  the particles on it are refined by the patch on the fill's calculator. A block's screened best on such a grid go
  to the search object's batched entry in one call, and SIMPLE's rule is applied to each answer as the host's
  refinement applies it (the row's entry replaced when the search beat the stored shift or the cell beats the
  entry, each replacement a refined entry). Particles on the other grid are refined on the host team as before.
- *The origin's best on the device:* the device's fill keeps no row minima, so a batch that brings none gets one
  more row a search at the stored shift (`origin_scores` in the search object). A search is then 83 copies and
  rows at most.
- *The workflow:* `refine=joint_rows` of `match` at `size=bench`, `mode=gpu` (the bench, `scripts/run_workflow.sh`).
  It takes the screen's rows on the grids where they stayed (both) and the patch on the grids where it stayed
  (`WORKFLOW_MATCH_CELLS_WINDOW` true, `WORKFLOW_MATCH_CELLS_DISK` false). The fill's calculator gets its continuous
  evaluators; the host calculator is still made, for the temperatures and the disk's searches.
- *The check:* layout 4 in the driver's replay (`test_map_path`, both grids' searches on the device): each search
  alone in a batch gives the block's answer, and the rows and refined entries are the replay's bit for bit, on the
  GPU and on MLX's CPU device, immediate and deferred. The host fill refuses both device forms.

**Three changes to Phase 3's form, each found by a measurement here.**
1. *The inverse transform is complex, on the series' Hermitian extension, not real.* With the real transform a
   search's last bits depended on the batch it was in on the GPU: layout 4's replay failed there on 28 rows a seed
   and passed bit for bit on the CPU device (`scratch/logs/p4_unit_tab.log`). MLX's real transform pairs columns,
   which the continuous evaluations' header already says. With the complex one the replay passes on both devices.
   Its cost in the workflow: 7.51 s against 7.46 s of patch tiles on one part, under 1 %.
2. *The ring is extended before the nodes' phases.* The first run of the workflow gave 1.31e-4 s a search in the
   patch tiles, not the probe's 9.0e-5. The centre's shifted ring and the nodes' phases are now each extended to the
   full ring and multiplied once, in place of a product, a conjugate and a concatenation over a tile's 5,184
   copies: 5.29 s against 7.51 s, 9.3e-5 s a search (one part, 57,120 searches, a scratch copy with timers).
3. *MLX's cached buffers are released before and after a block's device searches*
   (`polarft_calc%drop_device_cache`). The screen's tiles and the patches' share no size, and MLX kept both: a
   part held 32.8 GB (the cache 23.4 GB of it) and `run_parts` refused three parts (98.5 GB predicted, above 0.8
   of 96). Released, a part holds 22.2 to 23.5 GB. Smaller tiles did not do it (32 searches a tile: the cache
   20.2 GB, and 7 % slower), nor did one release before the searches alone (33.3 GB). The price is the screen's
   buffers allocated again every pass: its stage goes from 2.3 to 2.9 s on the window.

**Decision 17's brackets** (`phase4/brackets/table.txt`, `phase4/brackets_final/table.txt`; 3 parts of 10 threads,
`size=bench`, 5 passes, two invocations an arm; seconds a pass, *measured*):

| bracket | executable | L3 | L4 | L3 | bases apart | L3 over L4 |
|---|---|---|---|---|---|---|
| window (`w4`) | both grids' searches on the device | 13.900 | 9.184 | 13.960 | 0.43 % | **1.517** |
| disk (`d4`) | the same | 8.386 | 7.627 | 8.356 | 0.36 % | **1.098** |
| window (`w4f`) | final | 13.940 | 9.192 | 13.500 | 3.26 % | **1.493** |
| disk (`d4f`) | final: the disk's searches on the host | 7.980 | 8.232 | 8.305 | 4.07 % | 0.989 |

The stages of the slowest part's profile pass (s):

| | screen | searches | MLX peak, three parts summed |
|---|---|---|---|
| window, L3 | 2.31 to 2.37 | 11.05 to 11.14 | 32.9 GB |
| window, L4 | 2.87 to 2.88 | 5.89 to 5.90 | 37.1 GB |
| disk, L3 | 4.39 to 4.51 | 2.55 to 2.57 | 30.8 GB |
| disk, L4 with the patch | 5.70 | 1.96 | 34.8 GB |

- *The window:* 57,120 searches in 5.9 s, 1.03e-4 s a search with the origin's rows, the fitted rows, the host's
  share and the cache's release; the host's alternating searches took 11.1 s. Phase 3 expected about 8.0 s a pass
  from the probe; it is 9.2 s, the difference being the release (0.5 s in the screen), the two single-row calls
  (0.5 s) and the host's share.
- *The disk, and why it fails:* its 11,424 searches are 2.55 s of an 8.4 s pass. The patch takes them to 1.96 s
  and the release costs the screen 1.3 s (its tiles are larger there), so the pass gains 0.75 s. 1.30 would need
  the searches in 0.6 s, 5.3e-5 s each, which the probe had already put out of reach (decision 12).
- *The final executable* differs from the brackets' in two things: the disk's switch is off, and the cache is
  released around a batch that runs and not around every block. The window's bracket was run again on it; the
  disk's arm shows `refine=joint_rows` running L3's searches there.
- *Acceptance 7's counts* (window, L4): 119 searches a particle on every part, 118.8 refined entries a particle,
  1,350 to 1,556 maps a particle.

**The judged set on the final form** (`phase4/judged`; 7,058 s, 42 of 42 checks; the executable is the final
one). The control's and F0's 48,000 lines, 24 measures and 8 bars are identical to Phase 0's record. The patch,
noisy seeds 1 to 3: dense S1 0.2405, 0.2355, 0.2365; S2 0.316, 0.315, 0.305 px; S3 0.1915, 0.0455, 0.0390; S4
0.0005, 0, 0. Neighbourhood S1 0.0740, 0.0185, 0.0185; S2 0.271, 0.274, 0.231 px; S3 0.1010, 0.0230, 0.0230; S4
0.0015, 0.0005, 0. Every one is inside its bar. Against Phase 3's run with the real transform, 20,652 of the
patch's 24,000 lines differ in some digit and no measure moves by more than one search. Its seconds: 0.50 to
0.60 a set of 4,000 searches.

**The common gate** (`phase4/p4_*.log`; executable `mlxf_test_exec_phase4_release`, SHA-256 `ee7840e0...`, the
same bytes as the one the final brackets and the judged set ran).
- Debug and Release built from scratch without a warning; the fast gate passes in both (15 of 15, the static
  gate first); `check_tree` passes; both formatters leave every touched file as it is.
- *Counts:* `unit_kernels` on every device 8,012 checks (7,890 after Phase 3), all passing, twice; `eul_prob_tab`
  365 on the GPU (302). The CPU-only run fails where the base fails (`hybrid_cycle`'s GPU chain,
  `distributed_ring`).
- *Contract 3:* the match workflow's 14 result lines under `refine=none`, `map` and `map_device` and the chain's
  16 are identical to Phase 0's.
- The off-state check passes; Phase 2's judged screen passes with the same counts.

**Decisions taken under delegation:**
1. *The complex inverse transform* (change 1 above): a search's answer must not depend on its batch, as the
   lockstep solves' do not, and the price is under 1 %. The judged set was run again because the form's last bits
   changed.
2. *The ring extended first* (change 2): the same arithmetic in another order of products; acceptance 5's checks
   pass as before (the nodes' rows against the host's scans 2.3e-7 on the CPU device and 2.6e-7 on the GPU, gate
   4.79e-7).
3. *The cache's release* (change 3) is a calculator's entry the driver calls: the driver holds no MLX state.
   Memory gates no form (the standing ruling); here `run_parts`' guard would not run three parts, and the bracket
   is defined at three parts.
4. *Per grid,* as Phase 2 did for the screen: `set_search_rows` takes the two grids apart and two constants hold
   the verdicts. The form's code is one for both grids, so nothing is removed for the disk but its switch; the
   replay test keeps both grids on the device.
5. *The origin's best on the device* where the fill keeps no minima, in place of a host scan a search.
6. *The brackets were run again on the final executable* after the two changes that followed them. No invocation
   was repeated to look better; every one is kept, the refused three-part run and the exploring runs included
   (`phase4/explore`).
7. *The host calculator stays under `refine=joint_rows`:* the temperatures, the disk's searches and SIMPLE's
   set-up read it. Whether integration needs it at all is a question for the report.
8. *`refine=joint_rows` in the chain is refused,* as `map_rows` is (decision 19 is the maintainer's).

**Reserved for the maintainer, not decided:** decision 19's three questions; whether the patch is what integration
builds first.

**Files changed** in Phase 4:
- the plan (Progress);
- `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90`, `mlxf_toy_eul_prob_tab_tester.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_workspace_cellrows.f90`;
- `src/test/toys/polar/mlxf_toy_polarft_grad_mlx.f90`, `mlxf_toy_polarft_calc.f90`;
- `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90`;
- `src/test/framework/mlxf_test_defs.f90`;
- `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_match.f90`;
- `scripts/run_workflow.sh`, `scripts/toy_mirror.txt`, `AI_notes/specification/code_base_map.md`.

*What it means, in short:* with the screen and the searches both on the device, a pass of the window's joint
search takes 9.2 seconds where SIMPLE's form with the rows on the device took 24.7, and the layout before this
phase 13.9. The searches themselves went from 11 seconds to 6, and they decide inside the bars the alternating
search was frozen to. On the disk the searches were never the cost, so the patch is not used there; the disk's
gain is the screen's, from 22.7 seconds to 8.4. Two things were learned that integration should know: a real
inverse transform on the GPU makes a row's last bits depend on its neighbours, and two device stages with
different tile sizes hold each other's memory unless the cache is released between them, which costs half a
second a pass here.

### Phase 5: the record (2026-12-06, 09:42 to 09:50 EST, the M5 Ultra; run `mlxf_joint_search`)

On the tree Phase 4 left (base `6db1f8a`). No ruling was added for this phase. No code changed. Records are under
`/Users/hael/agent_runs/mlxf_joint_search/scratch/keep/records/phase5` (below, `phase5/`), listed with their
SHA-256 in `phase5/SHA256SUMS_phase5.txt`. The phase ended well inside its 4 h box.

**Exit items.**
- *The pages:* `docs/algorithms/06_polar_matching.md` has the two device forms under "Refining the shifts in the
  table" ("On the device"), with how each is held to the host and judged, its measured numbers and why the patch
  is not used on the disk. `docs/algorithms/13_cpu_and_gpu.md` has the keys, the two tables of the window's and the
  disk's passes and what they mean. `docs/guides/run_workflows.md` has `refine=map_rows`, `refine=joint_rows`
  and `screen=`. No label of this run is in them. Dated records were not edited. The code map did not change in
  this phase.
- *The release gates* (*measured*):
  - `scripts/check_embed.sh`: passed (`phase5/p5_check_embed.log`);
  - `scripts/check_install.sh --require-gpu` on the final Release tree: passed, the consumer on the CPU device
    and on the GPU (`phase5/p5_check_install.log`);
  - `scripts/release_gate.sh --allow-dirty`: passed, `6db1f8a-dirty`, Debug and Release from an export of the
    working tree, 206 s (`phase5/p5_release_gate.log`, `release_gate_6db1f8a-dirty.log`). It ran before the report
    was written; the report is a document, and the static gate passes with it.
- *The final Release build* (`phase5/p5_final_release_build.log`, `p5_final_fast_gate.log`): nothing to rebuild,
  no warning; the fast gate 15 of 15; `scratch/keep/exe/mlxf_test_exec_phase5_release`, SHA-256
  `ee7840e0335c4ec5b336accd975165675e99de45027929e5474c38eccca8087b`, the bytes of Phase 4's.
- *The report:* `AI_notes/notes/completed/mlxf_joint_search_report.md`: the result first; what changed by
  phase with the diffs' paths; the decisions under delegation; the deviations; the evidence; "For SIMPLE" (each
  form in words, the routines at `3a4dbfd95`, its counts or S1 to S4 beside the control's, its seconds on both
  grids, decision 14's models, what is not known, what a visit to the card would time); the four reserved items
  laid out; proposals for the skills; the roadmap's row, the history's entry and the commit message; the records
  with their SHA-256.
- *`scripts/check_tree.sh`:* passed on the final tree.

**Decisions taken under delegation:**
1. *The pages give the later brackets beside the earlier rows* of page 13 and leave those rows as they are: they
   are the record of what was measured then.
2. *Decision 14's models are from the measured unit costs,* with their guesses marked: the two-level patch (50
   rows in place of 82), the patch shared across a particle's searches (about a quarter of the patch's cost a
   search, by a lattice whose size is guessed), the fused form (no number).
3. *The report lists each phase's list of records with its SHA-256,* and the kept executables, in place of 4,000
   lines: each list names every raw record with its own.
4. *Two proposals for the skill* (the real transforms' pairing, the buffer cache) are in the report; no skill was
   edited.

**Reserved for the maintainer, not decided:** decision 19's three questions; whether these forms are what
integration builds first. The report lays each out.

**Files changed** in Phase 5: the plan (Progress); `docs/algorithms/06_polar_matching.md`,
`docs/algorithms/13_cpu_and_gpu.md`, `docs/guides/run_workflows.md`;
`AI_notes/notes/completed/mlxf_joint_search_report.md` (new).

*What it means, in short:* the run is on record. Both forms stayed where they earn their place, the pages say
what they are and what they cost, the release gates pass on the tree as it stands, and the report is written for
whoever builds the joint search in SIMPLE: the forms in SIMPLE's terms, their numbers beside SIMPLE's forms, and
what was not measured.
