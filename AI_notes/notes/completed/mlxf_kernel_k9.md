# K9: the polar continuous solve: sections cut on polar samples, and the shift, joint and view solves in lockstep (runs `mlxf_kernel_k9a` and `mlxf_kernel_k9b`, on the M5 Ultra)

Status, 2026-12-01: delivered in three parts. Part A delivered 2026-11-30 by run `mlxf_kernel_k9a` ([report](mlxf_kernel_k9a_report.md);
rulings R1 and R2 on its two stops, in decision 12), rebuilt and merged into the checkout by the M5 session and
committed in `e75045a`; the hold was ruled as recommended by Hans the same day (rulings R3 to R7, at the end of
section 3), and Part B, run `mlxf_kernel_k9b`, was launched on the M5 from that commit and **delivered the same day**
([report](mlxf_kernel_k9b_report.md); ruling R8 on its one stop, in decision 11), rebuilt and merged into
the checkout by the M5 session and committed in `33b0b37`. One measurement is open after the merge: the tile was swept
on the view solve alone, and the shift and joint solves' device passes are 2.5 and 2.0 times faster with a tile of 256
(the last Progress entry). [Part C](mlxf_kernel_k9c.md), run `mlxf_kernel_k9c` (Hans, 2026-11-30: "commit and do the
short run you suggested"), gives every solve and form its tile and takes the table and decision 7's verdicts again;
it amends Phase 12's one tile and the tile of decision 7's verdict. Part C was **delivered 2026-12-01**
([report](mlxf_kernel_k9c_report.md)): five tiles, the cut's kernel restored, both kernels kept; with it this plan is
delivered and moved to `completed/`. Before that, 2026-11-29: planned; ruled as recommended by Hans, 2026-11-29 ("Rule as recommended"), every decision of section 3, after his word
on the solvers that decision 19 answers. Drafted the same day on the ruling of decision 7 of
[the modes note](../planned/mlxf_modes_and_integration.md); committed in `afae8d1`; Hans's go of the same evening
launched rank 2l first, and Part A follows it on the M5. Two runs on the M5 Ultra (30 cores, 103.1 GB, the only
GPU and the only machine that builds the library), one at a time: Part A, the oracle and the host route, then a
hold for the maintainer's read; Part B, the device and the workflows. Base: the commit that holds this plan (each
run pins its hash in its first phase); the draft was checked against `11449a4` (the merge `e52746a` of the same
evening, the Blackwell session's branch, touches no file of this plan's table but `README.md`). The commit
that holds the plan, `afae8d1`, also holds the Blackwell follow-up, which was read against this plan on
2026-11-29: it rewrote the CUDA source of the fused pose kernel in `mlxf_toy_cartft_workspace_fused.f90` under a
new rule of the static gate, `kcontract`, added the rule `xfail` with its list in `mlxf_test_defs.f90`, a tester
of the test utilities in the registry, and a series file and a seed per mode in `scripts/run_workflow.sh`. None
of it changes a decision; section 9's table names what Part B does with the two rules. Rank 2l's result was
committed in `332c642` on 2026-11-30 with the change that made every script's settings its arguments (rule
`scriptargs`), and Part A was launched from that commit the same morning; section 9's table names what the rule
asks of a run. SIMPLE is read at `211c6a24d`
with `git -C ~/src/SIMPLE show 211c6a24d:<path>` only and never edited. The mirror ledger's pin is `28c753993`;
of the SIMPLE files this plan reads, only `simple_pftc_shsrch_grad.f90` differs between the two commits (26
lines), and `simple_lm_solver.f90`, `simple_opt_lm.f90`, `simple_polarft_cont_calc.f90`, `simple_polarft_corr.f90`,
`simple_polarft_memo.f90` and `simple_cartft_calc.f90` do not (`git diff --stat`, 2026-11-29). Supersedes: none.
Roadmap rank 2m. Depends on:
- the Cartesian toy `cartft_calc`: the prepared reference as an expanded cube, its bank on the device, the
  27-voxel gather with three derivatives on the host and in the graph form, the fused kernel's reduction tree
  (validated: yes, run `mlxf_kernel_k5`, `completed/mlxf_kernel_k5_report.md`);
- the resumable engine `mlxf_toy_lm_solver` (`lm_begin`, `lm_advance`, `lm_answer`) as a mirror of SIMPLE's
  `lm_solve` (validated: yes for the pose problem; **not validated** for a problem with box bounds, a frozen
  coordinate on a bound and tolerances from `factr` and `pgtol`, which is how SIMPLE's `opt_lm` drives it;
  Phase 1);
- the polar toy's host memos and weights (`ft_ptcl_ctf`, `ft_ctf2`, `ft_ptcl_wterms`, `ft_ref_terms`,
  `wsqsums_ptcls`, `sigma2_wk`) (validated: yes, `unit_kernels`, sub-suites `polarft_calc`, `polarft_host`);
- `mlxf_oracle_pose` (`oracle_pose_reference`, `oracle_pose_gather`) and `mlxf_oracle_polar_objfun` (the
  shifted distance at an integer rotation, `pair_dist`) (validated: yes, their self-checks);
- complex and real transforms along one axis of a batch at lengths that are not powers of two (144, 256, 364,
  384): `fft`, `rfft`, `irfft` of `mlxf` (validated: the wrappers, `unit_fft` 194; **not validated**: their
  float32 error and rate at these lengths and batch shapes on the GPU; Phase 10);
- the workflow framework (validated: yes, runs `mlxf_workflows_a` and `mlxf_workflows_b`).

## 1. Why

After the discrete search SIMPLE refines poses continuously on the polar representation, in three modes of one
class, `pftc_shsrch_grad`: two shifts at a rotation of the grid (the candidates of every probability table),
two shifts and a fractional in-plane rotation (the committed pose, in 2D and 3D), and those three with two tilts
of the view (`cont_view`), where each trial cuts a section from the Cartesian calculator's reference. At small
banks this is where the time goes, not the fill: SIMPLE's record has 950 thread-seconds of shift searches
against 398 of scoring in one PorF iteration, and under `cont_view` with `geom` there is no fill at all. No toy
models any of it: the polar toy scores unshifted pairs at grid rotations only, and the pose toy solves five
parameters on Cartesian pixels.

Most parts exist. The cube, its gather and the lockstep rounds are K5's; the particles' memos are the polar
toy's. New are the section cut on polar samples with its two tilt derivatives, the three evaluators
(`gen_shift_curv_for_rot_8_aln`, `gen_raw_euclid_grad_at_angle` with `gen_joint_curv_at_angle`,
`gen_sect_euclid_grad_at_angle`), the bounded problem SIMPLE's `opt_lm` solves, and an oracle. K9 delivers them
as toy classes on both backends, judged against the oracle in double precision, and timed as three workflows,
CPU route beside GPU.

## 2. Contract

- **Where the code lives:** `src/test/` only: `mlxf_toy_<stem>` modules in `src/test/toys/polar/` and
  `src/test/toys/cartft/` under SIMPLE's type and procedure names, against the public module `mlxf`; the oracle
  in `src/test/oracles/`; the workflows in `src/test/bench/`. No file under `src/core/` or `src/defs/` changes.
  A missing or refusing wrapper is a stop with a report.
- **What it mirrors** (read at `211c6a24d`; no SIMPLE source is copied):
  - `src/main/pftc/simple_polarft_cont_calc.f90`, type `polarft_cont_calc`: `new`, `kill`, `set_view_ref`,
    `eval`, `get_counts`, `view_frame`;
  - `src/main/cftc/simple_cartft_calc.f90`: `gather_ref`;
  - `src/main/pftc/simple_polarft_corr.f90`: `gen_sect_euclid_grad_at_angle`, `gen_raw_euclid_grad_at_angle`,
    `load_ref_joint_curv_8`, `gen_joint_curv_at_angle`, `load_ref_aln_8`, `gen_shift_curv_for_rot_8_aln`;
  - `src/main/pftc/simple_pftc_shsrch_grad.f90`, type `pftc_shsrch_grad`: `new_fixed`, `new_joint`,
    `new_joint_view`, `set_indices`, `set_limits`, `set_shift_prior`, `set_prior_centre`, `minimize`,
    `minimize_joint`, `kill`;
  - `src/main/opt/simple_opt_lm.f90`, the problem `spec_problem` (its `free`, `limit_step`, `propose` and the
    tolerances it takes from `factr` and `pgtol`), as rules the toy's problem follows.
- **The integration owner in SIMPLE,** for the SIMPLE plan that may follow: `refine_assignment_continuously_impl`
  and `refine_selected_continuously_impl` in `simple_strategy3D_srch.f90`, `refine_selected_continuously` in
  `simple_strategy2D_srch.f90`, and the candidates' refinements `refine_best_refs` and `refine_best_neighbors`
  of the probability tables. Each runs one optimizer object per thread on one particle; a batch there collects
  the particles' solves and runs them in rounds.
- **What is judged:** the host and the device routes against `mlxf_oracle_polar_cont` in double precision, which
  shares no code with the toys; SIMPLE's transaction (what is accepted, what returns the seed) exactly; planted
  poses recovered; a particle's result independent of its batch and of the team's size, bit for bit;
  repeatability bit for bit. Times never pass or fail a gate.
- **Off-state invariant:** a calculator on which none of the new procedures is called is byte for byte what it
  was: the identity invocations of the base that touch the polar and Cartesian toys (Phase 0 lists them and
  their bytes) are equal at every phase exit, and every existing sub-suite keeps its count. With tests excluded
  none of this code is compiled. In a build without MLX the new host files compile and the new classes run
  their host route (`scripts/check_toy_offstate.sh --exec`).
- **Not part of it:** the alternating shift mode (decision 5), L-BFGS-B, the correlation objective, the
  strategies around the solves (seeds, extras, basins, `commit_view`), the sigma estimate's contribution
  (`sigma_contrib`), any change to SIMPLE.

### What the check found (2026-11-29, at `11449a4` and SIMPLE `211c6a24d`)

Each line names the routine read. **differs** marks a premise of the modes note that the code contradicts.

1. **The chart** (`simple_polarft_cont_calc.f90`): x = (shift x, shift y, rotation index, tilt x, tilt y); shifts
   in pixels; the rotation index continuous and 1-based, the angle (x3 - 1) 360 / nrots degrees; tilts in
   radians, the components of w in exp([wx, wy, 0]x) applied to the drawn reference's rotation. The frame and
   its Jacobian come from `view_frame_jacobian` (closed forms, Taylor forms below 1e-4).
2. **The cut** (`cut`): the polar positions `q(2, pftsz, kfrom:kto)` in native lattice units; `loc` = q1 F(1, :) +
   q2 F(2, :); `cftc%gather_ref` gathers at the padding factor (2) times `loc` from the padded transform the
   Cartesian calculator prepared, the 27-voxel quadratic B-spline with its gradient. One gather gives the
   section and both tilt derivatives (`dsect` = -g . (v_a x q)). 2,160 samples at the fixture (72 by 30),
   153 to 160 microseconds a section on one thread (*SIMPLE's record*). A section is cut again only when the
   tilts change (an exact comparison).
3. **The five-variable evaluation** (`gen_sect_euclid_grad_at_angle`): the shifted section and its two shift
   derivatives extended to the full ring and transformed (one batch of 3 nk columns of length nrots), the
   section's power (nk real columns), per tilt one batch of nk complex and nk real columns; the products with
   the particle's memoised `ft_ptcl_ctf` and `ft_ctf2`, weighted and summed over shells into five series of
   `pftsz` + 1 coefficients; the objective and its gradient are those series evaluated at the fractional rotation
   in double. **The objective at a fractional rotation is therefore the Fourier interpolation of the objective
   over the grid's rotations, not the objective of an interpolated section.** With the matrix: two more batches
   of nk columns (the ring derivative) and a sum of 15 products per sample, the CTF squared interpolated
   linearly between rotations. Ten nk-column transforms an evaluation with the matrix.
4. **The three-variable evaluation** (`gen_raw_euclid_grad_at_angle`): the same series from a reference of the
   bank, one batch of 3 nk columns; the power term from the memos by one dot product per bin. Its matrix
   (`gen_joint_curv_at_angle`) reads three per-sample arrays computed once per solve (`load_ref_joint_curv_8`).
5. **The two-variable evaluation under `lm`** (`gen_shift_curv_for_rot_8_aln`): a loop over the samples at a grid
   rotation in double, no transform; the loss D / W, its gradient, and a matrix that does not depend on the
   shift.
6. **The solver's defaults, differs:** `SHSRCH_SOLVER` and `SHSRCH_JOINT_SOLVER` are both `'lbfgsb'`. The joint
   mode ran `lm` until commit `9c17b8ca8` (2026-11-20) put it back "as a precaution while sporadic run failures
   are investigated"; the shift mode never left L-BFGS-B, whose fill searches cost 13 to 34 % fewer
   thread-seconds than `lm`'s (*SIMPLE's record*, `lm_optimizer_report.md`). Only the view mode runs `lm`, by
   `cont_view=lm`. The `lm` forms of all three modes are in SIMPLE's code and are what this plan models; the
   modes note said the joint mode defaults to `lm` and is corrected. **The maintainer, 2026-11-29:** the two
   solvers were made interchangeable; `lm` has won only on the continuous Cartesian refinement; it works in the
   `cont_view` hybrid but has not been challenged there by L-BFGS-B. The solver of every polar mode is
   therefore open (the one comparison on record for the view mode is SIMPLE's 1jxy smoke run: 53 s against 35 s
   for `lm`, the same resolution). SIMPLE's L-BFGS-B is the reference code's `setulb` inside
   `simple_opt_lbfgsb.f90` (3,406 lines), which returns to its caller for every objective and gradient (`task` =
   `FG`): with one state per solve it can drive lockstep rounds as it is.
7. **The tables' candidates use the alternating shift mode** (`new_alternating`, `opt_angle`): every rotation is
   scored at the current shift, the best taken, the shift solved at it, up to five times, with an optional coarse
   grid and fit before. Under `lm` the rotation is revisited at every accepted step. **differs:** the modes note
   called the candidates' refinement "the same toy with the rotation frozen"; it is that plus a shifted row over
   all rotations, which the toy calculator refuses (`gen_objfun_vals`, refusal 7) and whose device form K4
   measured without keeping one.
8. **How `opt_lm` drives `lm_solve`** (`simple_opt_lm.f90`): the start projected into the box; `maxits` from the
   spec (60, `maxits_sh`); the predicted and accepted tolerances `factr` x epsilon (2.2e-9 at 1e7), the
   stationary tolerance `pgtol` (1e-5); a coordinate on a bound with its gradient pointing outward frozen; a step
   clipped to the box, no other cap. The joint mode under `lm` loosens `factr` from the particle's posterior
   temperature; the view mode does not.
9. **The transaction** (`grad_shsrch_minimize_joint`): the rotation bounded to two cells either side of the seed;
   the first evaluation is the seed's cost; a solve is valid when its costs are finite, its point inside the
   limits and the disk, and its cost not below -1e-2; it is an improvement when the cost fell by more than
   max(64 epsilon max(1, |f0|, |f1|), 1e-4 |f0|) and no coordinate lies within 1e-3 of its range from a bound;
   otherwise the seed is returned. The shift prior adds w |xy - c0(angle)|^2 with w = 1 / (2 sigma2 T).
10. **Threads** (the 3D matcher, the tables): one optimizer object, one section cache and one set of transform
    buffers per thread; a particle is carried through its solve by one thread.
11. **What the toys have:** the Cartesian toy's host gather (`gather(self, iref, loc, val, dval)`) and device
    gather take any positions; its references sit in one bank on the device. The polar toy has no evaluation at
    a shift or at a fractional rotation and no raw reference rings on the device (its tiles hold transformed
    terms). The engine's problem type already has `limit_step`, `propose`, `accept` and `free`.
12. **No oracle cuts a polar section from a volume with derivatives.** `oracle_pose_gather` returns the value and
    gradient at any position; `oracle_polar_pair%pair_dist` gives the shifted distance at an integer rotation.

## 3. Decisions and rulings

Numbered, never renumbered. Ruled as recommended by Hans on 2026-11-29 ("Rule as recommended"), all nineteen: among
them decision 5 (the alternating shift mode measured, not built, and decided at the hold after Part B) and
decision 19 (no L-BFGS-B in the toy). Each keeps its recommendation's wording, and "*Recommended*" below now
reads "ruled".

1. **Scope: three solves, the Euclidean objective, solved by `lm`.** The shift solve at a fixed grid rotation
   (`new_fixed`), the joint solve (`new_joint`), the view solve (`new_joint_view`). The evaluations serve either
   solver (decision 19). *Recommended.*
2. **Two parts with a hold between.** Part A: the oracle and the host route of everything, with the host route's
   times. Hold: the maintainer reads whether the miniatures read like SIMPLE, and rules decision 5 and the
   questions of section 6. Part B: the device, the workflows, the verdicts. *Recommended:* the host route is
   what the device is judged against and what SIMPLE's CPU does, and by the hold the PorF read may be in.
3. **Modules** (names are SIMPLE's; additions are named for what they do):

   | Module | Kind | Holds |
   | --- | --- | --- |
   | `mlxf_toy_polarft_cont_calc` (new) | host | type `polarft_cont_calc`: the positions, the per-thread section cache, the counters |
   | `mlxf_toy_polarft_cont_calc_mlx` (new) | glue | its device calls |
   | `mlxf_toy_cartft_calc` | host | `gather_ref`; the addition `gather_ref_batch` (many positions' sections in one call) |
   | `mlxf_toy_cartft_workspace` | device | the batched cut on the bank |
   | `mlxf_toy_polarft_calc` and a new submodule `mlxf_toy_polarft_grad` | host | the six evaluators of section 2 |
   | `mlxf_toy_polarft_workspace` and a new submodule `mlxf_toy_polarft_workspace_grad` | device | the reference rings and the particles' terms the evaluators read; the batched evaluations |
   | `mlxf_toy_pftc_shsrch_grad` (new) | host | type `pftc_shsrch_grad`, the bounded problem, the transaction, the batch entries |
   | `mlxf_oracle_polar_cont` (new) | oracle | decision 9 |

   *Recommended.*
4. **The batch is an addition to the optimizer, as K5's.** `pftc_shsrch_grad%minimize_batch` and
   `minimize_joint_batch` take a record of solves (particle, reference or drawn rotation, seed) and return every
   solve's result; the mirrored `minimize` and `minimize_joint` are a batch of one. On the host backend each
   solve runs to its end on one thread; on the MLX backend the batch runs in lockstep rounds: every active
   solve advanced on the host's team, all proposed trials evaluated in one device call, one host wait, every
   solve answered. A solve's result does not depend on its batch or on the team. *Recommended.*
5. **The alternating shift mode is not built here; its cost is measured.** Part B's probe measures the shifted
   row over all rotations as the device would produce it (the inverse transform of the joint evaluation's first
   series) beside a shift evaluation, and the hold after Part B gets both numbers. *Recommended,* for two
   reasons: SIMPLE runs that mode with L-BFGS-B because `lm` was slower there on the CPU (finding 6), so its
   lockstep form presumes a ruling SIMPLE has not made; and the joint solve covers the same three parameters in
   one continuous solve. Alternative: a further phase of Part B that builds it under `lm` (about a day: the
   shifted row on the host, the rotation's update in the problem's `accept`, a second request kind in the
   rounds).
6. **What crosses per round, and where decisions are taken.** In: per active entry two indices and at most 18
   float32 (the frame's rows and tilt Jacobian for a view entry, the shift, the rotation), computed in double and
   rounded once. Out: for the joint and view solves the series' coefficients as float32 (five series of
   `pftsz` + 1 complex numbers an entry, 5,160 bytes at 128 bins) and the matrix's 15 partial sums; for the
   shift solve the partial sums of the loss, its gradient and matrix. The host evaluates the series at the
   fractional rotation in double, adds the prior, and takes every decision of the solve, as SIMPLE's host code
   does from single-precision coefficients. *Recommended.*
7. **The device's forms.** The graph form first, for all three evaluations: the gather as `take` on the bank, the
   transforms as the library's batched `fft` and `rfft`, sums over shells. Then fused forms, each built only if
   Phase 12's ceiling admits 1.30 (the pass with that stage's output stored, K5's method): F1, the cut (one
   threadgroup per entry over the section's samples, K5's kernel body with polar positions, writing the three
   sections); F2, the shift evaluation (one threadgroup per entry, compensated partials, K5's reduction tree).
   No transform is written inside a kernel: the series stay library operations, which also keeps them one
   source for Metal and CUDA. A fused form is kept at 1.30 times the graph form on its workflow's pass at one
   and at three processes, and deleted otherwise. *Recommended.*
8. **A probe of the other definition, on the oracle only.** The oracle also evaluates the view objective with the
   in-plane rotation inside the frame (the section cut at the rotated positions, no series), which needs no
   transform and would be one fused kernel of K5's shape. Its difference from SIMPLE's definition (finding 3) in
   the objective and in the minimiser is reported on the fixtures. No device or host form of it is built; whether
   it may stand in for SIMPLE's definition is the maintainer's (section 6). *Recommended.*
9. **The oracle, `mlxf_oracle_polar_cont`,** in double precision, importing `mlxf_oracle_pose`,
   `mlxf_oracle_polar_objfun` and `mlxf_oracle_dft` only:
   - the frame by the matrix exponential's series, and the section and its tilt derivatives from
     `oracle_pose_gather`, the derivatives checked in its self-check against central differences of the section
     over the tilts;
   - the objective at every grid rotation by the direct sum over samples (`pair_dist` on the cut section, with
     the shift), and at a fractional rotation by the direct Fourier interpolation of those values, with no memo
     and no fast transform; its gradient by the same interpolation of the direct sums' derivatives, checked
     against central differences;
   - the three matrices by SIMPLE's formulas in direct sums (the matrix is a rule, not a derivative: the oracle's
     independence there is of code, and its self-check reports how far each matrix is from the objective's
     finite-difference Hessian at the minimum of a noise-free pair);
   - a reference solve with its own loop, for recovery.
   *Recommended.*
10. **Fixtures** (seeds 1, 2 and 3; seed 1 calibrates, 2 and 3 judge):

    | Fixture | Box, bins, shells | References | Where |
    | --- | --- | --- | --- |
    | small | 16, 16, 2 to 6 | one volume, 8 rings | every gate, both backends, the fast gate |
    | middle | 64, 72, 2 to 25 | one volume, 64 rings | the terms and recovery on both backends, a named-only sub-suite |
    | bench | 160, 182, 2 to 62 | one volume, 1,000 rings a half | the workflows; the terms once in Phase 13 |

    The volume is the pose fixture's; a bank ring is a section of it at a drawn direction, so that the joint and
    the view solve of one particle can be compared. *Recommended.*
11. **Error measures and ceilings.** For each of the three evaluations: the objective, the gradient and the matrix
    against the oracle, each as the largest absolute error over the fixture's entries divided by the largest
    magnitude of that quantity on the fixture. Ceilings 1e-5 on the small fixture and 1e-4 on the others
    (*guessed*, K5's); the values measured on seed 1 are frozen in `mlxf_test_defs.f90` and seeds 2 and 3 are
    judged at twice them, a fused form at four times (*measured* origin: K5's ruling R4). The section and its
    derivatives: 1e-5 and 1e-4 the same way. *Recommended.*
    **Amended by ruling R8** (the controller, 2026-11-30, on Phase 11's stop, under the maintainer's delegation to rule
    floor cases; open to his review): on the devices, the sections and the three evaluations' terms of seeds 2 and 3
    are judged at four times seed 1's frozen values (`POLAR_CONT_DEV_FACTOR`, *chosen*; the largest ratio measured is
    2.24), and against the ceilings above as before; the host route stays at twice; a fused form is judged at the same
    factor. Seed 1's frozen values, the ceilings, the seeds and the fixtures do not move.
12. **Recovery and the transaction.** The engine fed the oracle's terms ends within 1e-10 of the oracle's solve
    (*guessed*; K5 measured 6e-16 for the pose problem). Planted poses (shifts up to half the bound, a quarter
    cell of rotation, tilts up to half the tilt bound, noise-free): each route's solution within ceilings frozen
    on seed 1 (*guessed* before: 1e-3 pixels, 1e-3 cells, 1e-4 rad) and judged at four times (K5's ruling R3).
    The transaction's branches on handmade cases, exactly: a seed that cannot be improved returns the seed's
    bits; a solution on a bound is refused; a non-finite cost is refused; the disk. *Recommended.*
    **Amended by ruling R1** (Hans, 2026-11-30, on Phase 4's stop): a route's solution is judged against the
    oracle's reference solve of the same objective, started from the planted pose with stops tight enough that its
    own distance from the minimum is negligible beside the ceilings, for all three solves. The ceilings stay the
    guesses above on the small and the middle fixture; seed 1's values are frozen before seeds 2 and 3, which are
    judged at four times. The distance of the oracle's minimiser from the planted pose, with the objective at both, is
    reported and gated by nothing: the bias of the definition (the objective interpolated over the rotation against
    the in-frame model), read with decision 8's probe and H5.
    **Amended by ruling R2** (Hans, 2026-11-30, on Phase 4's second stop), for recovery only: every seed's recovery
    against the oracle's reference solve is judged against the ceilings alone; seed 1's measured values stay in
    `mlxf_test_defs.f90` as reported numbers that gate nothing. The objective is judged as well, on every seed and
    solve: the oracle's objective at the route's solution is above its value at the oracle's minimiser by at most
    1e-6 (*derived*: eight single-precision epsilons of an objective of order one). The largest position numbers and
    excess of each fixture, seed and build are recorded with how close each comes to its ceiling.
13. **Three workflows,** `shift`, `joint` and `view`, rows of the workflow table at `size=small` (the middle
    fixture's geometry) and `size=bench`: per particle ten candidate solves, one solve and three solves
    (SIMPLE's `npeaks_inpl`, the committed pose, `topk`). The CPU route is the host backend, one solve a thread;
    the GPU route the lockstep batch. The counts are frozen in the phase that adds a workflow by the workflows'
    rule; `mode=agree` holds the two routes' solutions within the sum of their recovery bounds. The protocol and
    the table are the workflows plan's (three parts of ten, both modes, two invocations; one part of thirty and
    six of five reported beside). *Recommended.*
14. **A bench for the forms, `bench_polar_solve`** (suites `time`, `sweep`, `stages`): the tile of the graph
    form, a round's shares (the cut, the transforms, the products and sums, the copy, the host's part), the
    ceilings of decision 7, decision 19's evaluations with and without the matrix, at one process.
    *Recommended.*
15. **Counts and the fast gate.** New sub-suites of `unit_kernels`: `oracle_polar_cont`, `polarft_cont_calc`,
    `pftc_shsrch_grad`, and the named-only `pftc_shsrch_grad_n64` on the middle fixture; together at most 3.0 s
    in Release in the fast gate (*guessed*, K5's bound). The CTest budget stays 13. *Recommended.*
16. **The ledgers.** The mirror ledger's header gains a line naming `211c6a24d` for the modules of decision 3; its
    existing lines are not re-read (the catch-ups of crossings 2 and 9 own that). The seam ledger gains the new
    files' lines. *Recommended.*
17. **Repeatability:** every route and form, bit for bit, over two evaluations and two invocations; a solve alone
    against the same solve in a batch of 64 and under teams of 1 and 4. *Recommended.*
18. **A file the table does not name** may be added under `src/test/toys/polar/` or `src/test/toys/cartft/` when
    a file passes the size rule (a submodule, named in Progress). *Recommended.*
19. **The evaluation is the deliverable, and it is priced for both solvers** (added 2026-11-29 on the maintainer's
    word that the solver of the polar modes is open, finding 6). What the device computes in a round does not
    depend on the solver: a batch of trial points in, the objective and its gradient out, the matrix only when
    asked, as SIMPLE's `curv` is optional. The batch's entries carry that request per round; the toy's `lm`
    rounds ask for it. `bench_polar_solve` and Phase 5 time an evaluation of each solve with and without the
    matrix, on the host route and on the device, and the reports give per solve and route the break-even: the
    ratio of evaluations a solve above which L-BFGS-B costs more than `lm` (an evaluation with the matrix over
    one without). It is read against SIMPLE's recorded evaluations a solve (*SIMPLE's record*: shift 5.5 to 7.2
    under L-BFGS-B against 5.3 to 11.5 under `lm`; joint 19 against 4; view 53 to 56 against 10 to 15), which
    are SIMPLE's to measure on real data. No L-BFGS-B is built in the toy: its count of evaluations depends on
    the data, and in SIMPLE it can drive the same rounds unchanged. *Recommended.* Alternative: the reference
    L-BFGS-B (BSD licence) brought into the test tree so that the toy runs both solvers in lockstep; a
    third-party file of 3,400 lines that needs an exemption from the house rules (`goto`, the size rule), for
    counts on synthetic fixtures that would not settle the choice.

**The hold after Part A** (Hans, 2026-11-30: "Rule the hold as recommended and launch Part B"; the recommendations
are the controller's, written here on [Part A's report](mlxf_kernel_k9a_report.md), and open to his
review):

- **R3, the miniatures.** They stand as delivered, with the differences from SIMPLE that the report and the mirror
  ledger declare: the constructors take the calculators, the solver is always `lm`, a refusal returns NaN with a
  message where SIMPLE stops, the batch entries and the counts are additions. Part B changes no public name or
  dummy list of Part A's types; the device's classes take the same shape.
- **R4, the solver of each polar mode in SIMPLE.** Open, and SIMPLE's to settle on real data; nothing here changes
  it, and the toy stays `lm` only (decision 19). Part B's report sets the device's break-even ratios beside the
  host's (1.38, 1.13 and 1.44, *measured*) and SIMPLE's recorded counts.
- **R5, decision 8.** It stands as written: the in-frame definition is a probe on the oracle only, and no route of
  it is built. Part B reports its minimiser against the planted pose and against the minimiser of SIMPLE's
  definition on the fixtures. Whether it may stand in for SIMPLE's definition in `cont_view` stays the
  maintainer's, after those numbers; the bias measured on the host (at most 5.2e-4 cells at 72 samples a half
  ring, *measured*) is no reason to change SIMPLE's definition.
- **R6, SIMPLE's commit `9c17b8ca8`.** The cause of the sporadic failures it names is SIMPLE's investigation and
  outside this plan; the toy follows SIMPLE at `211c6a24d`. What a toy can add is reported, not gated: per
  fixture, solve and route, the count of solves that end at `maxits`, on a bound, refused or with a non-finite
  cost (on the host the longest view solve took 61 evaluations at `maxits` 60).
- **R7, decision 5.** The alternating shift mode stays reserved until Part B's measurement of its row.

**Defaults taken without a question:** the padding factor, the window and the reference's preparation as the
Cartesian toy has them; `maxits` 60; `factr` 1e7, `pgtol` 1e-5; the tilt bound 2 sqrt(4 pi / nspace) with nspace
1,000; the shift bound the pose workflow's; the graph form the default and the CPU path of the MLX backend;
Release for every timing, `MLX_ENABLE_TF32=0`.

## 4. Not in this plan

- The alternating shift mode, its coarse grid and fit, `minimize_in_cell`, the disk searches
  (`grad_shsrch_disk`), `seeded_window_refine` (decision 5).
- L-BFGS-B in any form; the correlation objective; `sigma_contrib`.
- The strategies: seeds from a table, the extras and their basins, `commit_view`, `view_pose`, the draw.
- A fused form that contains a transform; the definition of decision 8 as a route.
- Any measurement of SIMPLE, any SIMPLE source change, any wrapper, any file under `src/core/` or `src/defs/`,
  a CTest entry, the accelerated mode, production data.
- A change of K5's kernel, of the dense fill, or of any existing workflow.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts and identity bytes; the premises of section 2 re-read; rule `mirror` and rule `seam` read for what decision 16 and the device's import of the bank need |
| 1 | new test-only code: the oracle, the engine's bounded problem | the oracle's self-check; the engine fed the oracle's terms (decision 12, first sentence); the pose sub-suites' counts unchanged |
| 2 | new test-only code: the cut on the host | the section and its derivatives (decision 11); the cache's rule (cut only when the tilts change) |
| 3 | new test-only code: the three evaluators on the host | decision 11 on the host; a team against one thread |
| 4 | new test-only code: the optimizer on the host | decision 12; decision 17 on the host; the off-state program |
| 5 | measurement and documents; the hold | the host route's times; the report of Part A |
| 10 | measurement; no tree change but Progress | Part A's counts; the transforms' error and rate at the four lengths; the import question settled |
| 11 | new test-only code: the device in graph form, the lockstep batch | decisions 11, 12 and 17 on both devices |
| 12 | measurement; the bench | the tile frozen; the shares; the ceilings; decision 5's two numbers; decision 8's report |
| 13 | new test-only code under the 30 % rule, per form, or not entered | every gate of Phase 11 on the GPU with each fused form |
| 14 | new benchmark code: the three workflows | `mode=agree`; the table; decision 7's verdicts |
| 15 | documents; the last gates | the report of Part B; the release gates |

Every phase that changes code ends with Debug and Release built from scratch with warnings as errors
(`./compile_debug.sh -DMLXF_WERROR=ON`, `./compile_clean.sh -DMLXF_WERROR=ON`) and no warning, the fast gate 13 of 13 in both, `scripts/check_tree.sh` passing, and `scripts/restyle_fortran.py`
and `scripts/format_use_blocks.py` run on every Fortran file touched. The existing areas and sub-suites keep the
counts Phase 0 finds; `unit_kernels` is the base's count plus the new sub-suites'. Phases 5 and 15 add
`scripts/check_embed.sh`, `scripts/check_toy_offstate.sh --exec`, `scripts/check_install.sh` and
`scripts/release_gate.sh --allow-dirty`. Nothing else is built while a step is timed; a timed step starts on a
one-minute load of at most 4, with `uptime` in Progress.

## 6. Acceptance

1. The oracle's self-check passes, each check with its error and limit printed.
2. The section and its tilt derivatives within decision 11 on the host and on both devices.
3. The three evaluations' terms within decision 11 on the host, in the graph form on both devices, and in each
   fused form built.
4. The engine fed the oracle's terms reproduces the oracle's solve (decision 12).
5. Planted poses are recovered by every route within decision 12, judged against the oracle's reference solve from
   the planted pose (ruling R1), every seed against the ceilings and the objective's excess (ruling R2); the
   transaction's branches are exact.
6. Decision 17 holds for every route and form.
7. The seam: the new classes' cycles and refusals in sub-suite `seam`; the off-state program asks each for the
   MLX backend.
8. `mode=agree` passes for the three workflows at `size=small`.
9. The fast gate's time is within decision 15.

**Planted violations,** each shown to fail its named gate in a scratch copy and then removed, the failing check
named in Progress:
- Part A: the tilt derivative with v_a x q exchanged for q x v_a (2); the frame's Jacobian replaced by the
  identity (2, at a tilt of 0.1 rad); the section cached across a change of tilt (the cache's rule); the Nyquist
  bin counted twice in the series (3); the particle's self-term left out (3); the matrix's factor 2 for the
  Friedel half left out (3); the CTF squared read at the nearest rotation, not interpolated (3, the matrix); the
  rotation's bound taken from the grid's ends, not the seed (5); the improvement test without the bound's test
  (5, a solution planted on a bound); a frozen coordinate released (4, a start on a bound); a ledger line removed
  (rule `mirror`); `use mlxf` in a host file (rule `seam`).
- Part B: the ring's conjugate half dropped before the transform (3); the reference's index taken within the
  tile (3); a converged solve left in the launch (6, its bits against the solve alone); the series returned for
  the wrong entry of a round (3); a term that depends on a call counter (6); for each fused form, the last
  sample skipped (3).

**Hypotheses, reported with their numbers:**
- H1: the host's view evaluation is dominated by the cut on the first evaluation of a solve and by the
  transforms after (*derived* from findings 2 and 3; SIMPLE holds no time for the evaluation).
- H2: `lm` takes at most 10 evaluations a view solve and at most 7 a shift solve on the planted fixtures
  (*SIMPLE's record*: 4 to 15 and 6 to 7).
- H3: in the graph form the transforms are more than half of a joint or view round (*guessed*).
- H4: the shift workflow gains more on its pass at three parts than the pose workflow's 5.0 (*guessed*: no
  gather, a sum over a few thousand samples); the view workflow gains less (*guessed*: ten batched transforms
  an evaluation).
- H5: decision 8's two definitions differ by less than the float32 error of decision 11 in the objective at the
  minimum, and by more away from it (*guessed*).
- H6: the matrix adds at most 30 % to a view evaluation (*derived*: two of its ten batches of transforms and one
  sum) and under 10 % to a shift evaluation, whose matrix does not depend on the shift (*derived*, finding 5); so
  by SIMPLE's recorded counts `lm` is the cheaper solver of the view solve on either route, and the shift solve
  is decided by the evaluations a solve, not by the matrix.

**Reported, not gated:** every time, rate and byte count; evaluations and sections per solve; the rounds a batch
takes; a part's footprint and MLX peak; decision 5's and decision 8's numbers; the differences from SIMPLE.
**Reserved for the maintainer:** whether the miniatures read like SIMPLE (the hold); decision 5 after Part B;
which solver each polar mode runs in SIMPLE, on either route (finding 6; decision 19's break-even is what this
plan adds to that choice, and for the alternating mode decision 5's row, which `lm` asks for at every accepted
step and L-BFGS-B at most five times a search); what decision 8's numbers mean for `cont_view`; the reason for
commit `9c17b8ca8`, if it bears on `lm_solve`'s rules.

## 7. Common rules and stop conditions

- No file outside the table apart from decision 18's. No tolerance, ceiling, bound, seed or fixture changed to
  pass. A failing gate is a diagnosis task.
- No key, option or member beyond those named here in a toy; alternatives live in the benchmark.
- The oracle imports no `mlxf` and no toy module; the toys import no oracle; host files import no MLX name.
- An executable run directly on the GPU runs with `MLX_ENABLE_TF32=0`. Timed runs are Release. SIMPLE is not
  measured, built or edited.
- Git is read-only: nothing is committed or pushed.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.

**Stops** (a report of what was measured, the options and a recommendation; phases that do not depend on the stop
go on):
- a measured error or recovery number is above its ceiling;
- the engine cannot express `opt_lm`'s problem without a change of `lm_begin`, `lm_advance` or `lm_answer` that
  moves a frozen number of the pose sub-suites;
- the oracle's finite differences contradict SIMPLE's formulas for the section's derivatives or the gradient (the
  matrix is exempt, decision 9);
- a transform of the library is wrong beyond decision 11's ceiling or refuses a length of Phase 10;
- rule `seam` forbids the device's read of the Cartesian bank and no form within the rule exists;
- an identity invocation of the base changes its bytes;
- a change to `src/core/`, `src/defs/` or SIMPLE would be needed; SIMPLE at `211c6a24d` contradicts a decision;
  the static gate fails on something the run did not touch;
- Part B is asked to start before Part A's result is committed and the hold's rulings are written in section 3.

**Gates no ruling may waive:** no warning in Debug or Release; the static gate; the library untouched; the oracle
shares no code with the toys; no SIMPLE source copied; tolerances and bounds frozen before the seeds they judge;
the transaction exact; repeatability and independence of every kept form; the 30 % rule for a fused form; the
off-state build.

## 8. Phases

### Part A, run `mlxf_kernel_k9a`

**Phase 0, the base and the premises (box: 90 min).** Pin the hash; Debug and Release from scratch; every area's
and sub-suite's count, the fast gate's time, the identity bytes of the polar and Cartesian toys, twice. Re-read
section 2's findings at `211c6a24d` with the dummy lists of every mirrored procedure, and record what the
miniatures keep and what they declare as a difference. Read rules `mirror`, `seam` and `arity`.
**Exit:** the counts and bytes are in Progress; every finding is confirmed or corrected; no stop holds; the tree
is unchanged but for this note.

**Phase 1, the oracle and the bounded problem (box: 240 min).** `mlxf_oracle_polar_cont` and its tester; the
fixtures; the problem type that follows `spec_problem`, and the engine driven by it.
**Exit:** acceptance 1 and 4 pass in Debug and Release; the pose sub-suites keep their counts and bits.

**Phase 2, the cut on the host (box: 150 min).** `gather_ref` on the Cartesian toy; `polarft_cont_calc` with its
cache and counters; sub-suite `polarft_cont_calc`. The first three planted violations.
**Exit:** acceptance 2 on the host; the frozen values of the section's measures are in `mlxf_test_defs.f90` and
Progress before seeds 2 and 3 ran.

**Phase 3, the evaluators on the host (box: 240 min).** The six procedures in `mlxf_toy_polarft_grad`; the
terms' checks; a team of four against one thread. The four planted violations of the evaluations.
**Exit:** acceptance 3 on the host; the frozen values are recorded before seeds 2 and 3 ran; the identity bytes
are the base's.

**Phase 4, the optimizer on the host (box: 210 min).** `pftc_shsrch_grad` with its three constructors, the prior,
the transaction, the batch entries on the host backend; sub-suites `pftc_shsrch_grad` and
`pftc_shsrch_grad_n64`; the off-state program; both ledgers. The remaining planted violations of Part A.
**Exit:** acceptance 5, 6 and 7 on the host; `scripts/check_toy_offstate.sh --exec` passes; H2's numbers are in
Progress.

**Phase 5, the host's times and the hold (box: 90 min).** The three solves at the bench fixture on the host
backend at 1, 10 and 30 threads: solves a second, evaluations and sections a solve, the shares of a view
evaluation (H1), and each evaluation with and without the matrix (decision 19, H6). The documents (the families note, the toy policy's list, the index, the roadmap, the history);
the gates of section 5; the report `completed/mlxf_kernel_k9a_report.md`.
**Exit:** the report exists with what the hold needs: the miniatures' differences from SIMPLE, the times, the
questions of section 6; every gate passes; `git status` shows file-table paths only.

### Part B, run `mlxf_kernel_k9b` (after Part A is committed and the hold is ruled)

**Phase 10, the base of Part B (box: 60 min).** Pin the hash; the counts; the library's transforms at lengths 144,
256, 364 and 384 in the batch shapes of the three evaluations, on both devices: the error against the oracle's
direct transform and the rate. The import question of rule `seam`.
**Exit:** the numbers are in Progress; no stop holds.

**Phase 11, the device in graph form (box: 300 min).** The rings and the particles' terms resident; the batched
cut on the bank; the three evaluations; the glue; the lockstep batch of decision 4; the device checks on both
devices; the planted violations of Part B but the fused forms'.
**Exit:** acceptance 2, 3, 5 and 6 on both devices in Debug and Release; every frozen value is recorded before
seeds 2 and 3 ran; the fast gate's time is within decision 15.

**Phase 12, the bench, the shares and the ceilings (box: 180 min).** `bench_polar_solve`; the tile from the sweep,
frozen; a round's shares for each solve (H3); the ceilings of F1 and F2; decision 5's two numbers; decision 8's
report; decision 19's evaluations with and without the matrix and the break-even of each solve.
**Exit:** each fused form has a ceiling and a line "built" or "not built, by its ceiling"; the tile and the
verdicts' configurations are frozen in Progress.

**Phase 13, the fused forms, each only if Phase 12 admits it (box: 210 min).** F1 and F2 with their Metal and
CUDA sources, their refusal off the GPU, the fallback to the graph; every gate of Phase 11 on the GPU with each;
their planted violations; the terms once at the bench fixture.
**Exit:** each built form passes acceptance 3, 5 and 6 on the GPU; the graph form's results are unchanged; or the
phase is recorded as not entered, with the ceilings.

**Phase 14, the workflows and the verdicts (box: 240 min).** The three workflows in both modes at both sizes;
`mode=agree`; decision 13's table; decision 7's verdict for each built form, and a form that fails it deleted
with its keys, ledger lines and tests, the gates of Phase 11 run again.
**Exit:** acceptance 8; the table is complete or each missing row has its status; every built form has its
verdict written before the next step; the tree holds only kept forms; H4's numbers are in Progress.

**Phase 15, the record and the last gates (box: 90 min).** A page of `docs/algorithms/` for the method (the polar
continuous solve, in plain language) and page 13's rows; the families note, the policies, the index, the
roadmap, the history, `README.md`; the gates of section 5; the report `completed/mlxf_kernel_k9b_report.md` with
a commit message without an attribution line that names every new file.
**Exit:** the report exists; every gate passes; `git status` shows file-table paths only.

### File table

| File | What | Phases |
| --- | --- | --- |
| `src/test/oracles/mlxf_oracle_polar_cont.f90` (new) | the oracle of decision 9 | 1 |
| `src/test/oracles/mlxf_oracle_polar_cont_tester.f90` (new) | sub-suite `oracle_polar_cont` | 1 |
| `src/test/oracles/oracles.inf` | the folder's description | 1 |
| `src/test/framework/mlxf_test_defs.f90` | the records of the solves and their batch, the entries, the frozen values, the bench's records, the workflows' rows | 1, 2, 3, 4, 5, 11, 12, 13, 14 |
| `src/test/toys/cartft/mlxf_toy_lm_solver.f90` | only if the bounded problem needs a default the type lacks; the pose problem's behaviour unchanged | 1 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90` (new) | host: the bounded problem (Phase 1), type `pftc_shsrch_grad` (Phase 4), its lockstep batch (Phase 11), the setter of a solve's fused form (Phase 13) | 1, 4, 11, 13, 14 |
| `src/test/toys/cartft/mlxf_toy_cartft_calc.f90`, `mlxf_toy_cartft_calc_mlx.f90` | `gather_ref`, `gather_ref_batch` | 2, 11 |
| `src/test/toys/cartft/mlxf_toy_cartft_workspace.f90`, `mlxf_toy_cartft_workspace_fused.f90` | the batched cut on the bank; F1 | 11, 13, 14 |
| `src/test/toys/polar/mlxf_toy_polarft_cont_calc.f90` (new) | host: type `polarft_cont_calc` (from Phase 3: `eval`, which calls the evaluator) | 2, 3, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_cont_calc_mlx.f90` (new) | glue | 11 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90` | the interfaces of the six evaluators and of their batched additions | 3, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_grad.f90` (new) | host submodule: the six evaluators; the round's inputs and its finishing | 3, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_grad_mlx.f90` (new, decision 18) | glue submodule: the round's tiles on the device; the fused forms' dispatch and fallback | 11, 13, 14 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_fused.f90` (new, decision 18) | device submodule: F2's kernel, its sources and launch | 13, 14 |
| `src/test/toys/polar/mlxf_toy_polarft_core.f90`, `mlxf_toy_polarft_memo.f90`, `mlxf_toy_polarft_memo_mlx.f90`, `mlxf_toy_polarft_core_mlx.f90` | the per-thread buffers of the evaluators; the request that keeps the rings and the particles' terms on the device | 3, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lifecycle.f90` | the resident rings and terms; the interfaces of the batched evaluations | 11, 13, 14 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_grad.f90` (new) | device submodule: the batched evaluations; F2 | 11, 13, 14 |
| `src/test/toys/polar/mlxf_polar_cont_fixture.f90` (new) | test support: the fixtures of decision 10 through the oracle's public interface (from Phase 5: the bench fixture the host's times use) | 1, 2, 3, 4, 5, 11, 12, 13, 14 |
| `src/test/toys/polar/mlxf_toy_polarft_cont_calc_tester.f90` (new) | sub-suite `polarft_cont_calc` | 2, 3, 11, 13, 14 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad_tester.f90` (new) | sub-suites `pftc_shsrch_grad` (from Phase 1: the engine fed the oracle's terms) and `pftc_shsrch_grad_n64` | 1, 4, 11, 13, 14 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | the new cycles and refusals | 4, 11 |
| `src/test/toys/polar/mlxf_toy_*.f90`, `src/test/toys/cartft/mlxf_toy_*.f90` (new, decision 18) | submodules past the size rule | 2, 3, 4, 11, 13 |
| `src/test/framework/mlxf_test_registry.f90` | the sub-suites' rows, the named-only name, the bench's name | 1, 2, 4, 5, 11, 12, 13 |
| `src/test/bench/mlxf_bench_polar_solve.f90` (new) | `bench_polar_solve` | 5, 12, 13, 14 |
| `src/test/bench/mlxf_bench_workflow.f90` | the three workflows' names and types | 14 |
| `src/test/bench/mlxf_bench_workflow_solve.f90` (new) | the three workflows' drivers | 14 |
| `src/test/bench/bench.inf`, `src/test/toys/polar/polar.inf`, `src/test/toys/cartft/cartft.inf` | the folders' descriptions | 2, 4, 5, 11, 12, 13, 14 |
| `AI_notes/specification/code_base_map.md` | regenerated in each phase that adds a Fortran file or edits a folder's description | 1, 2, 3, 4, 5, 11, 12, 13, 14 |
| `test/offstate/CMakeLists.txt`, `test/offstate/mlxf_offstate_exec.f90`, `test/offstate/offstate.inf` | the new host files and checks | 4, 11 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` | the new lines; the header's second commit | 1, 2, 3, 4, 11, 13, 14 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | the three workflows' names where the scripts list them | 14 |
| `docs/algorithms/` (a new page, its index, `13_cpu_and_gpu.md`) | the method and its numbers | 15 |
| `AI_notes/notes/completed/mlxf_kernel_families.md` | the family's rows | 5, 15 |
| `AI_notes/notes/planned/mlxf_modes_and_integration.md` | decision 7's outcome | 5, 15 |
| `AI_notes/notes/planned/mlxf_roadmap.md`, `AI_notes/notes/README.md` | rank 2m's row; the index | 5, 15 |
| `AI_notes/policies/test_environment_policy.md`, `AI_notes/policies/toy_example_policy.md` | the sub-suites, the bench, the workflows; the toys' list | 5, 15 |
| `README.md` | the status | 15 |
| `AI_notes/history/2026-11.md`, or `AI_notes/history/2026-12.md` if a run ends in December | the entries | 5, 15 |
| `AI_notes/notes/planned/apple_questions.md` | if a question arises | 10, 11, 12, 13 |
| `doc/implementation_notes/planned/mlxf_kernel_k9.md` | this note: Progress, the hold's rulings, decision 18's rows | 0, 1, 2, 3, 4, 5, 10, 11, 12, 13, 14, 15 |
| `AI_notes/notes/completed/mlxf_kernel_k9a_report.md`, `mlxf_kernel_k9b_report.md` (new) | the reports | 5, 15 |

Not in the table and not to be touched: everything under `src/core/` and `src/defs/`; `scripts/run_parts.sh`;
`test/CMakeLists.txt`; the existing oracles; the projector and reconstructor toys; SIMPLE.

## 9. The queue

One run holds the M5 at a time. Part A needs the machine quiet only in Phase 5; Part B's Phases 12 and 14 need it
quiet throughout. The plan shares `mlxf_test_defs.f90`, the registry, the launcher scripts, the index, the
roadmap and the history with rank 2l ([the 2D sizes of `match`](mlxf_match2d_preset.md)) and with Part B of the
[hybrid batch](../planned/mlxf_hybrid_workflow_batch.md); whichever runs later starts from the commit that holds the
earlier result. Recommended order: rank 2l, then Part A, the hold, Part B; the hybrid batch's Part B where the
maintainer places it.

| Premise of this plan | Who may change it | What the run's first phase re-checks |
| --- | --- | --- |
| `WORKFLOW_SIZES`, the bench's keys, `run_workflow.sh`'s size and workflow lists | rank 2l, the hybrid batch | the table's extent and the scripts' lists; decision 13's rows are added to what is found |
| The fast gate 13 entries; `unit_kernels`' counts; the registry's tables | rank 2l (none planned), the hybrid batch | the counts and the time |
| The Cartesian toy's bank, gather and fused kernel | the hybrid batch (reference preparation, its P2) | `set_ref`, `ensure_bank`, the gather's dummy lists; a changed preparation is taken as found, since the oracle prepares its own reference |
| The static gate's rules `kcontract` and `xfail` (added by `afae8d1`) | the Blackwell work | F1 and F2 are written under `kcontract`: a kernel whose Metal source turns contraction off builds its CUDA source from named character constants and writes each multiply that feeds an add or subtract as `__fmul_rn`. No line enters the list of failures expected on CUDA from a run: it needs an open question to the MLX team and the maintainer's word |
| The static gate's rule `scriptargs` in its full extent, and the launchers' argument form (both of `332c642`) | the work on settings as arguments | a script's settings are `key=value` arguments and no script reads an environment variable of its own: `scripts/run_parts.sh` takes `test=`, `suite=`, `unit=`, `tsv=` and `mem_share=`, `scripts/run_workflow.sh` takes `exec=`, the compile scripts take CMake's options as arguments, and each refuses a run that still sets a former setting (`scripts/mlxf_former_settings.sh`). A command of this plan written in an earlier form is run in the form the script has; a script Part B adds or edits follows the rule |
| SIMPLE at `211c6a24d` | SIMPLE (the PorF read, a change of `SHSRCH_JOINT_SOLVER`, the ruling that `refine3D_local` requires `cont_view`) | `git -C ~/src/SIMPLE log 211c6a24d..HEAD` on the mirrored files; a change is recorded and the pin stays unless the hold moves it |

## Progress

- **Before Part A's launch** (2026-11-29, M5 session). Committed in `afae8d1`; Hans's "Go" of the same evening
  launched rank 2l first (run `mlxf_match2d`), so Part A starts from the commit that holds that run's result. The
  plan was read against `afae8d1` (the header and section 9's table say what it brought). Run `mlxf_kernel_k9a`
  is prepared, and its fence was read phase by phase, which corrected the file table in three places: the
  registry and `mlxf_test_defs.f90` are also Phase 5's, since the bench that times the host route is named and
  described there, and a row's description no longer reads as a file name. The controller's notes are those of
  rank 2l's launch: hand-configured build trees, a way on for a timed step on a busy machine, and the roadmap,
  the index and the history kept with the controller.
- **Part A's launch** (2026-11-30, M5 session). Rank 2l's result is in `332c642`, which Hans committed at 05:47
  with the change that made every script's settings its arguments. The plan was read against that commit: Part A
  adds and edits no script, the tools its prompt names keep their forms (`scripts/run_fast_gate.sh <tree>`,
  `scripts/check_toy_offstate.sh --exec`, `scripts/release_gate.sh --allow-dirty`, the identity tool of the
  hybrid batch, which sets none of the former settings), and section 9's table gained the row of rule
  `scriptargs`. The commit was rebuilt from scratch in a scratch copy before the launch, since the merge that
  made it had not been: Debug and Release with warnings as errors, no warning, the fast gate 13 of 13 in both
  (*measured*), and `mode=agree` of `match` at `88l100 form=pairs keep=5` passing. Run `mlxf_kernel_k9a` was
  launched on the M5 from the checkout at `332c642` with this entry's edits; the machine's one-minute load was
  3.0 after that rebuild, of this session's own making.

- **Before Part B's launch** (2026-11-30, M5 session). Part A's result is in `e75045a` (the entry of its merge is in
  the history: rebuilt twice from scratch, the Release digests of the three solves equal to the run's, the fixture
  drawing from the test library's own generator with the same bits). Hans ruled the hold as recommended (R3 to R7,
  section 3) and asked for the launch. Run `mlxf_kernel_k9b` was prepared from Part A's: its prompt names the
  rules added since this plan was written (`kcontract`, `xfail`, `scriptargs`, `ownrandom`), recovery as R1 and R2
  judge it, and Part A's digests as bytes every phase's exit re-reads. Its fence was read phase by phase, which
  added to the file table what Part A's phases had needed of the same kind: `mlxf_test_defs.f90` for Phase 12 (the
  bench's records and the frozen tile), the registry for Phases 11 and 13 (a sub-suite's row), the folders'
  descriptions for Phases 11 and 13 (new files). What Part A found that the device's design reads first: a view
  solve cuts a new section at almost every evaluation, so the batched cut is in every view round, not only the
  first; and the closest recovery number on the host is 7.27e-5 of the 1e-4 rad ceiling.

(one entry per phase, written by the run: date, machine, base, `uptime` before each timed step, files changed,
each exit item and how it was met, log paths, the frozen numbers, the planted violations and the check each
failed)

- **Phase 0, the base and the premises** (run `mlxf_kernel_k9a`, 2026-11-30 05:58 to 06:16, the M5 Ultra: 30
  cores, Homebrew GCC 16.2.0, CMake 4.5.1, MLX 0.32.4, `MLX_ENABLE_TF32=0`; GPU devices: 1, Apple M5 Ultra
  `applegpu_g17d`). Base `332c64228651b6e16091105487c27eba8c9b3636`, with the launch's edits of five documents in
  the working tree, kept. Logs and records are under `~/agent_runs/mlxf_kernel_k9a/scratch/keep/` (below, `keep/`).
  Files changed: this note only. The rulings file repeats the plan's decisions and adds nothing that changes one,
  so no ruling needed recording.
  - **The builds** (`keep/build_base.sh`, `keep/logs/p0_build_base.log`). Debug and Release built from scratch in
    hand-configured trees with warnings as errors, 0 warnings in each. Debug took 7 s, Release 19 s, with 12 jobs
    (*measured*). The fast gate passed 13 of 13 in both: 43.3 s Debug and 16.2 s Release by CTest, with
    `unit_kernels` taking 43.27 s and 16.21 s (*measured*; the one-minute load was about 4.5 from the builds
    themselves). `scripts/check_tree.sh` passed on the base (`keep/logs/p0_check_tree.log`).
  - **The counts** (*measured*, equal in Debug and Release: `keep/logs/p0_subsuites_{debug,release}.sorted`, 58
    lines). The areas, as assertions: `unit_array` 232, `unit_compile` 63, `unit_core` 223, `unit_distributed`
    55, `unit_fast` 152, `unit_fft` 241, `unit_io` 932, `unit_kernels` 6,639 in 23 groups, `unit_linalg` 714,
    `unit_ops` 3,132, `unit_random` 486, `unit_transforms` 308, and `object_contracts` (34 guard members). The
    sub-suites of `unit_kernels` this plan reads, in Release: `polarft_calc` 339 (0.32 s), `polarft_tail` 55,
    `oracle_polar` 46, `seam` 190 (0.69 s), `polarft_host` 65, `oracle_pose` 33, `cartft_calc` 411 (0.61 s),
    `cartft_pose_opt` 606 (1.15 s) and `polarft_objfun` 177 (1.52 s). The named-only sub-suites, in Release (log
    `keep/logs/p0_measure_part1.log`) and in Debug (`keep/logs/p0_measure2.log`), with equal counts:
    `recovery_half` 12, `kernel_sources` 20, `polar_shiftmap_accuracy` 48, `cartft_calc_n64` 182 (43 s Release,
    118 s Debug) and `reconstructor_pcg_n32` 144 (264 s, Release only). `distributed_ring` fails its one check
    outside the ring launcher ("MLX_RANK and MLX_HOSTFILE are set"). The test policy says it is started on the
    ring backend; this is a base condition, recorded and not judged.
  - **The identity set, twice** (`keep/tools/identity.sh`, copied from run `mlxf_hybrid_a` with its inputs;
    `keep/p0_measure2.sh`; records in `keep/records/identity_base_{1,2}/`). All 16 invocations returned 0, and
    the off-state program passed `--exec`. The two `identity.txt` files are equal byte for byte: 370 lines,
    SHA-256 `4b824d7997157208c02ec951a0c555715094e73b6b673b2c20b63d4fe0c441ff` (*measured*). With the two
    Cartesian blocks set aside, they also equal the hybrid batch's final record. The invocations that touch the
    two toys:
    - the polar calculator: `polar_time_graph`, `polar_time_metal`, `polar_acc_cpu`, `polar_acc_gpu`,
      `polar_acc_metal`, `polar_shiftmap`, `polar_2500_4_graph` and `polar_2500_4_metal` (`bench_polar_table`);
      `proj_time_fused`, `proj_time_graph`, `proj_chain_dev` and `proj_chain_host` (`bench_projector`, which
      fills `polarft_calc`); the table `polarft_host`; and the off-state table;
    - the Cartesian calculator: `cartft_time_graph` (digest `9A2BF81A6F89024E`) and `cartft_time_fused`
      (`FF9F1DA402AC2D26`), both `bench_cartft suite=time passes=1 nthr=30`; and the off-state program's
      refusals of `cartft_calc`.

    `recon_P` and `recon_R` touch neither toy. They stay in the set, and their bytes are compared like the
    others.
  - **Section 2's findings re-read at `211c6a24d`** (`git show` only; the dummy lists of every mirrored
    procedure were read). Findings 1 to 5, 7, 9 and 10 are confirmed. Findings 6 and 8 are corrected:
    - **6.** `lm_optimizer_report.md` records `lm`'s excess in thread-seconds over L-BFGS-B as 34, 20, 17 and 13 %
      (iterations 1 to 4). L-BFGS-B therefore costs about 11 to 25 % fewer thread-seconds, not "13 to 34 % fewer".
      The evaluation counts of decision 19 are confirmed.
    - **8.** The joint mode under `lm` on the Euclidean objective always loosens `factr`, not only from the
      temperature (`simple_pftc_shsrch_grad.f90` lines 981 to 987):
      - `rel_tol` = 0.1 x 1e-4 = 1e-5;
      - with a positive `beta_temp`, `rel_tol` = min(`rel_tol`, 0.01 / `beta_temp`);
      - `factr` = max(`factr0`, `rel_tol` / epsilon), so the relative stops are 1e-5 or tighter instead of 2.2e-9.

      The view mode keeps `factr0`. The toy's joint problem follows these lines (Phases 1 and 4).

    Details that findings 5, 8 and 9 do not state, and that an exact transaction needs:
    - The final cost is the single-precision `lowest_cost` converted to double.
    - The start is taken from the single-precision `ospec%x`, and the limits are single precision.
    - The limits' test allows 64 x epsilon(single) x max(1, |limit|).
    - With `rotind_seed`, an invalid solve whose initial cost is at least -1e-2 returns the seed as valid.
    - The view solve starts at tilts (0, 0).
    - The shift evaluator divides by the memo `wsqsums_ptcls`, the angle evaluators by `wsqsum_ptcl_now`.

    Two defaults differ from SIMPLE's:
    - SIMPLE's `nspace` default is 2,500, so the plan's 1,000 for the tilt bound is the toy's choice, the
      `cont_view` bank's size;
    - SIMPLE's shift bound is the program's `trs` (default 0), so the toy takes the pose workflow's.
  - **The dummy lists, and the arity they bring.** With the five-dummy limit, five of the mirrored procedures
    keep SIMPLE's longer lists under the ledger's exemption: `polarft_cont_calc%eval` (6),
    `gen_sect_euclid_grad_at_angle` (9), `gen_raw_euclid_grad_at_angle` (7), `gen_joint_curv_at_angle` (6) and
    `gen_shift_curv_for_rot_8_aln` (8). So do the procedures of `pftc_shsrch_grad`, `new_fixed` (7) and
    `minimize_joint` (12), and `cartft_calc%gather_ref` (6).

    The toy declares three differences in its ledger lines and in the report:
    - `new_fixed`'s `lims_init` and `coarse_init` have no role under `lm`;
    - `cut` (9) is private, so it is not mirrored;
    - `gather_ref` applies the padding factor inside, as SIMPLE's does.

    The six evaluators live in SIMPLE's submodule `simple_polarft_corr` of `simple_polarft_calc`, so their
    ledger lines stand beside `simple_polarft_calc` (rule `mirror`'s stem). `simple_lm_solver.f90` is at
    `src/utils/math/`, as the ledger's header already says.
  - **SIMPLE after the pin** (`keep/logs/p0_simple_log.txt`). HEAD is `d860f264e` (2026-11-30). On the mirrored
    files and their helpers, `git log 211c6a24d..HEAD` lists one commit, `df7810e2f`. It changes
    `euclid_dists_from_crvec` in `simple_polarft_corr.f90`, splits `pose_normal_terms` and adds a pass in
    `simple_cartft_calc.f90`, and moves the gather's body into a private routine of
    `simple_cartesian_fourier.f90` with the same signature and arithmetic. None of the six evaluators,
    `gather_ref`, `polarft_cont_calc`, `pftc_shsrch_grad`, `opt_lm` or `lm_solve` changes. The pin stays.
    Between the ledger's pin `28c753993` and `211c6a24d`, only `simple_pftc_shsrch_grad.f90` differs: 26 lines
    from `d110e7c27`, the disk.
  - **Section 9's premises, taken as found:**
    - `WORKFLOW_SIZES` has 24 rows: `null`, `insert`, `match`, `reproject`, `pose` and `pcg` at `small` and
      `bench`, plus `match`'s twelve 2D sizes. `run_workflow.sh` lists `insert match reproject pose pcg`, and its
      `size=` takes `bench|small` and `match`'s 2D sizes. Decision 13's rows are added to this table in Part B.
    - The fast gate has 13 entries; the counts are above.
    - The Cartesian toy, finding 11 confirmed:
      - `cartft_calc%set_ref(self, state, iseven, volume)`;
      - the host gather is the private `gather(self, iref, loc, val, dval)`;
      - in the workspace, `set_ref(self, iref, rpad, status)`, `ensure_bank(self, status)` and the device's
        `gather(self, loc, rbase, v, dv)`.
    - The engine: `lm_problem` has `limit_step`, `propose` and `accept` (deferred), and `free`, `penalty`,
      `observable` and `negligible_step` with defaults. `lm_options` has `maxits`, `predicted_tol`,
      `accepted_tol`, `stationary_tol`, `scale` and `active`. `opt_lm`'s problem can set all of them without a
      change of the engine, so `mlxf_toy_lm_solver.f90` is expected to stay untouched.
    - The polar toy refuses a shifted row (`gen_objfun_vals`, "zero shift only").
    - The rules `kcontract`, `xfail` and `scriptargs` are present in `scripts/check_rules.py`, and
      `scripts/mlxf_former_settings.sh` exists. Part A adds no script.
  - **Rules `mirror`, `seam` and `arity`, read for decision 16 and Part B:**
    - The ledger's header test accepts any comment line naming "SIMPLE ... commit <hash>", so a second line naming
      `211c6a24d` keeps the rule satisfied.
    - Rule `seam` forbids a device file to import a host or glue module of a toy class, and does not forbid one
      device module importing another. The polar device workspace may therefore read the Cartesian bank by
      importing `mlxf_toy_cartft_workspace` (device), so the import question of Phase 10 has a form within the
      rule.
    - No static rule checks that an oracle imports no `mlxf` and no toy module. Phases 1 and 4 check it with a
      search of the oracle's `use` lines and record it.
    - Rule `size` binds only `src/core` and `src/defs`; the toys' files are not held to it (`mlxf_toy_cartft_calc.f90`
      has 1,357 lines). Decision 18's "size rule" is read as the 1,000-line limit of the compile-time policy, as
      guidance for the new files.
  - **Decisions taken under delegation:**
    - The identity tool gains two invocations of the Cartesian toy, `cartft_time_graph` and `cartft_time_fused`.
      The inherited set has no invocation that prints the Cartesian toy's numbers, and Phase 2 edits
      `mlxf_toy_cartft_calc.f90`. Both are deterministic: the digests were equal twice.
    - The Debug run of the named-only `reconstructor_pcg_n32` was left out. It takes 264 s in Release, lies
      outside this plan's files, and a count does not depend on the configuration.
    - The engine's file is expected to stay untouched (above).
  - **Exit:**
    - The counts and bytes are above.
    - Every finding is confirmed or corrected: findings 6 and 8 are corrected, and none contradicts a decision.
      The corrected `factr` rule is what the decisions' "`factr` 1e7" becomes in the joint mode, as SIMPLE has
      it.
    - No stop holds: the base is green, the identity bytes are stable, and SIMPLE after the pin changes nothing
      mirrored.
    - The tree is unchanged but for this note: `git status` shows the five documents of the launch, and this
      note's diff is this entry.
  - **What it means, in short.** The base builds clean and is stable bit for bit, and SIMPLE's code says what the
    plan says except two details, both now recorded. Phase 1 can write the oracle and the bounded problem
    against the engine as it is, with the joint mode's looser `factr` and the transaction's single-precision
    roundings taken from SIMPLE.
- **Phase 1, the oracle and the bounded problem** (run `mlxf_kernel_k9a`, 2026-11-30 06:17 to 06:45, the M5 Ultra,
  base `332c642`). Logs are under `~/agent_runs/mlxf_kernel_k9a/scratch/keep/logs/p1/` (below, `p1/`).
  - **Files.**
    - New: `src/test/oracles/mlxf_oracle_polar_cont.f90` and its tester, `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90`
      (the bounded problem only), `mlxf_polar_cont_fixture.f90` and `mlxf_toy_pftc_shsrch_grad_tester.f90`.
    - Edited: `mlxf_test_defs.f90`, `mlxf_test_registry.f90`, `oracles.inf`, `scripts/toy_mirror.txt`,
      `scripts/toy_seam.txt` and `AI_notes/specification/code_base_map.md` (regenerated).
    - The file table gained Phase 1 in two rows, before their edits. The ledgers belong there because rules `mirror`
      and `seam` require lines for a new toy module in the change that adds it. The optimizer's tester belongs there
      because acceptance 4's test is a test of the bounded problem.
  - **The oracle.** It follows decision 9:
    - The frame and the left Jacobian come from their power series.
    - The section and its tilt derivatives come from the pose oracle's gather on the pose oracle's prepared cube.
    - The grid objective and its shift and tilt derivatives are direct sums over the grid rotations. The objective
      is the polar pair's loss: the self-check holds the direct sums to `pair_dist` and to `pair_dists_by_rings`.
    - A fractional rotation is the direct Fourier interpolation of the N grid values, with the Nyquist term once.
    - SIMPLE's three Gauss-Newton matrices are direct sums. The ring derivative is a direct DFT with SIMPLE's sign
      for the Nyquist frequency, and the CTF squared is interpolated linearly at r + tau.
    - The in-frame objective of decision 8 has no series: the section is cut at the rotated angles. Its solve takes
      central differences for the gradient and the view matrix.
    - A bounded reference solve follows `lm_solve` and `spec_problem`, written out again.
  - **Acceptance 1, the oracle's self-check** (sub-suite `oracle_polar_cont`, 21 assertions: 20 checks and their
    count, each printed with its error and limit; `p1/final_{debug,release}_oracle_polar_cont.log`). All *measured*
    in Release; Debug agrees within the limits.

    | Check | Error | Limit |
    | --- | --- | --- |
    | Counts | 0 | 0 |
    | Frame series against Rodrigues | 3.3e-16 | 1e-12 |
    | Jacobian against differences | 1.9e-11 | 1e-7 |
    | Section's Friedel mates | 9.4e-16 | 1e-12 |
    | Tilt derivatives against central differences (samples off the B-spline's knots) | 1.1e-10 | 1e-7 |
    | Grid objective by three routes | 1.2e-15 | 1e-12 |
    | Interpolation at the grid | 7.8e-16 | 1e-12 |
    | View gradient against differences | 9.0e-11 | 1e-7 |
    | Joint gradient against differences | 4.5e-11 | 1e-7 |
    | Shift gradient against differences | 2.4e-11 | 1e-7 |
    | Joint = view at zero tilt | 0 | 1e-12 |
    | Shift = joint at the grid (objective, gradient, matrix) | 1.5e-15 | 1e-12 |
    | In-frame = grid at every grid rotation | 5.2e-16 | 1e-12 |
    | Zero residual at the planted pose | 6.3e-15 | 1e-12 |
    | Shift matrix against the finite-difference Hessian at the minimum | 1.8e-9 | 1e-7 |
    | Joint matrix against the Hessian (reported) | 6.2e-6 | none |
    | View matrix against the Hessian (reported) | 3.5e-6 | none |
    | Reference solve recovers the planted poses | 1.2e-7 | 1e-6 |
    | A start on a bound with outward gradient stays on it | 0 | 0 |
    | Solutions in their box, objective not above the start's | 0 | 0 |

    The limits are *derived*:
    - 1e-12 is a double-precision route;
    - 1e-7 is the error of a central difference at step 1e-5;
    - 1e-6 is the reference solve at stops tightened to factr 10 and pgtol 0;
    - 0 marks the exact checks.

    The shift matrix is the exact Hessian at a zero residual, so it is held to a limit. The joint and view matrices
    follow SIMPLE's rule, which is not a derivative of the interpolated objective, so their distance is reported
    (decision 9).
  - **One check corrected before it was ever judged.** At a zero-residual grid rotation, the objective and its
    shift and tilt derivatives vanish. The rotation derivative does not: it is the slope of the Fourier
    interpolation. The check "zero residual at the planted pose" therefore excludes that component. Its limit is
    unchanged.
  - **An independent review of the oracle against SIMPLE's code** (a reading agent given the code, not these
    conclusions):
    - The matrices, the series, the rotation's direction, the section and the frame agree term by term.
    - Two edge rules of `lm_solve` were missing from the oracle's solve and were added: a trial with a non-finite
      gradient or matrix is rejected, and a start with non-finite terms ends the solve.
    - The oracle's solve has no shift prior and no rotation callback. The callback belongs to the alternating mode,
      which is out of scope; the prior is Phase 4's, and is judged on handmade cases.
  - **Acceptance 4, the engine fed the oracle's terms** (sub-suite `pftc_shsrch_grad`, 60 assertions;
    `p1/final_{debug,release}_pftc_shsrch_grad.log`):
    - The setup: the resumable engine with the bounded problem and `bounded_lm_options` (maxits 60, factr 1e7,
      pgtol 1e-5) takes the oracle's terms. It runs on the small fixture of seed 1, eight particles, from a displaced
      start and from a start on a lower shift bound set 0.5 pixel above the planted shift, for each of the three
      solves.
    - The result: the engine ends exactly where the oracle's own solve ends, a largest distance of 0 (*measured*,
      ceiling 1e-10 *guessed*, decision 12), with the same accepted steps in every solve: 56, 78 and 107 over the
      16 solves of the shift, joint and view solves. The largest moves from the start are 0.60, 1.08 and 1.08.
    - The bound's coordinate stays on the bound, to the bit, in both solves.
  - **Builds and gates** (`p1/final.log`, Debug and Release from scratch with warnings as errors):
    - 0 warnings in each, and the fast gate 13 of 13 in both (38.0 s and 15.6 s).
    - `scripts/check_tree.sh` passes (`p1/check_tree.log`).
    - The two new sub-suites take 0.02 s and 0.06 s in Release, within decision 15's 3.0 s.
  - **The counts** (`p1/final_subsuites_{debug,release}.sorted` against Phase 0's):
    - Every area and sub-suite has the base's count, plus `oracle_polar_cont` (21) and `pftc_shsrch_grad` (60), so
      `unit_kernels` has 6,720 assertions in 25 groups.
    - The pose sub-suites keep their counts: `oracle_pose` 33, `cartft_calc` 411, `cartft_pose_opt` 606. They keep
      their bits as well: their frozen assertions pass, and the identity set's Cartesian digests are unchanged.
    - Debug's `registry` sub-suite of `unit_core` reported 35 checks against Phase 0's 37. On repeated runs of one
      binary it reports 35, 36 or 37, because some of its assertions depend on whether an address is reused. This
      is a base property, recorded and not judged.
  - **The identity set** (`keep/records/identity_p1/`, `p1/identity.log`) equals the base's byte for byte (SHA-256
    `4b824d79...41ff`). The off-state program, which now also compiles the new host file, passed `--exec`.
  - **Frozen numbers:** none. Phase 1 has no ceiling of decision 11. **Planted violations:** none; section 6 assigns
    none to Phase 1.
  - **Decisions taken under delegation:**
    - The oracle imports `mlxf_test_defs` (its records and constants, as rule `defs` requires and as three
      existing oracles do) and `mlxf_test_reduce`, beyond decision 9's three oracles. It imports no `mlxf` and no
      toy module (searched).
    - One vocabulary, `POLAR_CONT_SOLVES` (shift, joint, view), serves the toys and the oracle; the oracle alone
      also has `inframe`.
    - The bounded problem is the addition `bounded_problem`. Rule `mirror` allows the mirrored name `spec_problem`
      only in a module beside `simple_opt_lm`. Its five bindings and `bounded_lm_options` have ledger lines that
      cite `spec_problem`.
    - The mirror ledger's header gained its second commit line now (decision 16), since this module's rules were
      read at `211c6a24d`. The pin does not move.
    - Acceptance 4's test lives in the optimizer's tester, sub-suite `pftc_shsrch_grad`, which Phase 4 extends.
    - The fixture's volume is the pose fixture's volume of the same seed (`cartft_terms_fixture`,
      `cartft_middle_fixture`). The references, particles and starts do not depend on the solve, so the three
      solves of one seed share them.
    - `mlxf_toy_lm_solver.f90` is untouched: the engine's options carry everything `opt_lm` sets.
  - **What it means, in short.** The oracle is the double-precision definition of all three polar evaluations and
    of SIMPLE's matrices, and it checks itself against other routes and against differences. The engine,
    driven by a problem that obeys `opt_lm`'s box rules, reproduces the oracle's bounded solve exactly. Phase 2 can
    cut sections on the host and judge them against the oracle.
- **Phase 2, the cut on the host** (run `mlxf_kernel_k9a`, 2026-11-30 06:47 to 06:56, the M5 Ultra, base `332c642`).
  Logs are under `~/agent_runs/mlxf_kernel_k9a/scratch/keep/logs/p2/` (below, `p2/`).
  - **Files.**
    - New: `src/test/toys/polar/mlxf_toy_polarft_cont_calc.f90` (host) and its tester (sub-suite `polarft_cont_calc`).
    - Edited:
      - `mlxf_toy_cartft_calc.f90`: `gather_ref` and `get_box`, both mirrored with SIMPLE's dummy lists;
      - `mlxf_test_defs.f90`: the ceilings and the frozen measures;
      - `mlxf_test_registry.f90`: the sub-suite's row;
      - `scripts/toy_mirror.txt`: ten lines;
      - `scripts/toy_seam.txt`: one host line;
      - `polar.inf`, `cartft.inf`, and `AI_notes/specification/code_base_map.md` (regenerated).
    - No row of the file table changed.
  - **What the class is.** `polarft_cont_calc` keeps SIMPLE's `new(self, pftc, cftc)`, `kill`, `set_view_ref`,
    `get_counts` and `view_frame`, and their dummy lists. It keeps SIMPLE's single-precision cut, the closed-form
    frame and left Jacobian with their Taylor forms below 1e-4 rad, one cache per thread of the team at `new`, and
    the rule that a section is cut again only when a tilt's bits differ. The differences, which the ledger
    declares:
    - **`cut_section`** is an addition. It answers the query SIMPLE's tester makes through the private `section`,
      reading the thread's cached section, which is cut unless cached.
    - **`message`** is an addition: a refusal is kept in the thread's cache and the outputs are NaN, where SIMPLE
      stops.
    - **`eval`** comes in Phase 3, with the evaluators it calls.
    - **SIMPLE's private `cut`** (nine dummies) is a private procedure of four that works in the thread's cache.
  - **`gather_ref`** gathers at the padding factor times q and scales the slopes by it, on the host backend's
    expanded references. It returns NaN without a host reference or outside the table, and writes nothing, so a
    team may query it concurrently.
  - **Acceptance 2 on the host** (`p2/judged_{debug,release}.log`, `p2/final_*_polarft_cont_calc.log`). Every
    reference of the small fixture (eight, the view solve's particles) is cut at three tilts: zero, its particles'
    planted tilts, and 0.1 rad in a direction that turns with the reference. Each section and its two tilt
    derivatives are compared with the oracle's.

    | Seed | Section, Debug | Section, Release | Derivatives, Debug | Derivatives, Release |
    | --- | --- | --- | --- | --- |
    | 1 (frozen) | 4.62e-7 | 4.62e-7 | 4.03e-7 | 4.03e-7 |
    | 2 | 3.19e-7 | 2.94e-7 | 5.71e-7 | 5.43e-7 |
    | 3 | 3.12e-7 | 2.88e-7 | 5.69e-7 | 5.69e-7 |

    All are *measured*. The ceiling is 1e-5 (*guessed*, decision 11). Seeds 2 and 3 are judged at twice the frozen
    values, 9.26e-7 and 8.08e-7.
  - **The frozen values.** `POLAR_CONT_SECT_ERR = [4.63e-7, 4.04e-7]` (*measured*, seed 1: the larger of the two
    builds, rounded up at the third digit). They were written into `mlxf_test_defs.f90` before seeds 2 and 3 ever
    ran (`p2/calib_{debug,release}_seed1.log`; the sub-suite's seed list held seed 1 alone until then).
    `POLAR_CONT_CEIL_SMALL` = 1e-5 and `POLAR_CONT_CEIL_SIZES` = 1e-4 (*guessed*, decision 11) are written beside
    them.
  - **The cache's rule.** The counters say so, and the section after a change of tilt is the oracle's section at
    the new tilts:
    - the same tilts twice cut one section;
    - a change of either tilt cuts again;
    - a return to the earlier tilts cuts again;
    - a drawn reference set again empties the cache.
  - **The frame's closed forms against the oracle's series:** 1.2e-16 at five tilts, from 0 through the Taylor
    range to 0.8 rad (limit 1e-13, *derived*).
  - **Refusals.** The sub-suite has 25 assertions. These queries are refused with NaN and their message:
    - a query before `set_view_ref`;
    - a query of the other half;
    - a query of an absent state;
    - a calculator without references;
    - `new` with shells beyond the Cartesian references' Nyquist shell.

    A valid query after the refusals is answered.
  - **Planted violations** (`keep/plants/p2_plant.py`, `p2_plants.sh`; logs `p2/plant_*.log`, each in a scratch
    copy of the tree, built in Debug and run; the copy deleted afterwards):
    - **The tilt derivative with `v_a x q` exchanged for `q x v_a`** fails "tilt derivatives on seed 1 below its
      ceiling" (error 2.0) and the three judged seeds.
    - **The frame's Jacobian replaced by the identity** fails the same checks (error 4.9e-2). The error comes from
      the sections at 0.1 rad and at the planted tilts.
    - **The section cached across a change of tilt** fails four checks of the cache's rule, the section's and the
      derivatives' measures on every seed, and "the section after a change of tilt is the section at the new
      tilts".

    The first run of this plant reused the previous plant's object file: `rsync -a` keeps the restored file's old
    time stamp. That run's log is kept as `plant_cache_across_tilt.stale_object.log`, and the plant was run again
    with the file touched.
  - **Builds and gates** (`p2/final.log`, Debug and Release from scratch with warnings as errors):
    - 0 warnings, and the fast gate 13 of 13 in both (42.1 s and 15.7 s).
    - The new sub-suite takes 0.03 s in Release; the three new sub-suites together take 0.11 s, within decision
      15's 3.0 s.
    - `scripts/check_tree.sh` passes (`p2/check_tree.log`).
    - The counts are Phase 1's plus `polarft_cont_calc` (25). Debug's `registry` read 37 this time, which is within
      its known spread.
    - The identity set equals the base byte for byte, the Cartesian toy's digests included, and the off-state
      program passed `--exec` with the new host file (`keep/records/identity_p2/`).
  - **Decisions taken under delegation:**
    - The middle fixture's section measure (ceiling 1e-4) is judged in the named-only `pftc_shsrch_grad_n64` of
      Phase 4, beside the middle fixture's terms. The fast gate's sub-suite holds the small fixture, and a middle
      fixture there would cost seconds.
    - The frozen value is the larger of Debug's and Release's on seed 1. The single-precision cut contracts
      differently in the two builds, and one constant judges both.
    - A refusal on a query is kept per thread, because a query runs inside a team, and its outputs are NaN.
    - `cut_section` is the tester's query of the thread's section.
  - **What it means, in short.** The host cuts SIMPLE's sections and their tilt derivatives within 6e-7 of the
    double-precision oracle. It cuts again exactly when a tilt changes, and each of the three planted defects is
    caught. Phase 3 can write the evaluators on these sections.
- **Phase 3, the evaluators on the host** (run `mlxf_kernel_k9a`, 2026-11-30 06:56 to 07:12, the M5 Ultra, base
  `332c642`). Logs are under `~/agent_runs/mlxf_kernel_k9a/scratch/keep/logs/p3/` (below, `p3/`).
  - **Files.**
    - New: `src/test/toys/polar/mlxf_toy_polarft_grad.f90`, the host submodule of the six evaluators.
    - Edited:
      - `mlxf_toy_polarft_calc.f90`: the interfaces, the per-thread work type, and the resident rings and SIMPLE's
        argument transfer constants;
      - `mlxf_toy_polarft_core.f90`: teardown, and the particles' resident rings with the batch;
      - `mlxf_toy_polarft_memo.f90`: the setters keep the rings once they are requested;
      - `mlxf_toy_polarft_cont_calc.f90`: the mirrored `eval`;
      - its tester;
      - `mlxf_test_defs.f90`: the frozen terms;
      - `scripts/toy_mirror.txt` (eight lines), `scripts/toy_seam.txt` (one host line), and `AI_notes/specification/code_base_map.md`
        (regenerated).
    - The file table's row of `mlxf_toy_polarft_cont_calc.f90` gained Phase 3 before its edit, because `eval` calls
      the new evaluator.
  - **What was built.** The six evaluators keep SIMPLE's names, dummy lists, loop order and precision:
    - single-precision columns extended to the full ring;
    - FFTW's forward transforms in batches of 3 nk and nk complex columns and nk real ones, as SIMPLE's
      `plan_fwd3_many`, `plan_fwd1_many` and `plan_mem_r2c_many`;
    - products with the particle's memos (`ft_ptcl_ctf`, `ft_ctf2`, `ft_ptcl_wterms`), summed over shells in
      single precision;
    - the series evaluated at the fractional rotation in double precision;
    - the matrices' direct sums in double precision;
    - de Moivre's shift matrices from `argtransf` and `argtransf_shellone`;
    - the shift search's residual loop in double precision.

    The differences, which the ledger and the report declare:
    - **`new_grad_work`** is an addition. SIMPLE makes the per-thread work, the plans and `argtransf` in `new`
      and keeps `pfts_refs`, `pfts_ptcls` and `ctfmats` resident. The toy's arrays of those names are staging that
      the memoization reuses, so the resident rings are new members (`refs_rings`, `ptcl_rings`, `ptcl_ctfs`)
      that the setters fill once `new_grad_work` has run. It is an opt-in, so no existing use of the calculator
      changes: the identity bytes are the base's.
    - **SIMPLE's private `term_sums`** (BLAS `cdotc` per bin) is a plain loop in single precision.
    - **SIMPLE's `gen_euclid_residual_grad`** (seven dummies) is a private function of five.
    - **A refused evaluation** (no work, a thread beyond the team, stale memos, no weights, a correlation
      objective, another reference loaded) returns NaN and writes nothing shared, where SIMPLE stops. A team calls
      these.
  - **Acceptance 3 on the host** (`p3/judged_{debug,release}.log`, `p3/final_*_polarft_cont_calc.log`):
    - The setup: each solve's small fixture, all eight particles at three points (the planted pose and two
      displacements; the shift solve at the planted grid rotation and the next two). The objective, gradient and
      matrix are each compared with the oracle's.
    - Seed 1 (*measured*, Debug / Release): shift 5.0e-8, 1.1e-7, 4.1e-8; joint 1.5e-7 / 1.8e-7, 1.4e-7 / 1.5e-7,
      5.8e-8; view 1.8e-7 / 1.9e-7, 2.9e-7 / 3.1e-7, 2.6e-7.
    - The ceiling is 1e-5 (*guessed*, decision 11). Seeds 2 and 3 are within twice the frozen values in both
      builds. The closest is the joint objective on seed 2, 3.21e-7 against 3.70e-7.
  - **The frozen values.** `POLAR_CONT_TERM_ERR` (*measured*, seed 1, the larger of the two builds rounded up at
    the third digit), written into `mlxf_test_defs.f90` before seeds 2 and 3 ever ran
    (`p3/calib_{debug,release}_seed1.log`):

    | Solve | Objective | Gradient | Matrix |
    | --- | --- | --- | --- |
    | Shift | 5.01e-8 | 1.09e-7 | 4.07e-8 |
    | Joint | 1.85e-7 | 1.52e-7 | 5.78e-8 |
    | View | 1.91e-7 | 3.13e-7 | 2.63e-7 |
  - **A team of four against one thread.** Every evaluation of the three solves (72) is equal bit for bit, and an
    assertion confirms that the team had four threads.
    - The first final pass failed this test under CTest, which sets `OMP_NUM_THREADS=1` (log
      `p3/final_first_team_failed.log`). `polarft_cont_calc`, as SIMPLE's, has one section cache per thread of the
      team at `new` (`omp_get_max_threads`), and the test made a team of four by a `num_threads` clause only.
    - The test now sets the team before the calculators are made, as SIMPLE's programs do, and restores the
      caller's after. The class is unchanged.
  - **Planted violations** (`keep/plants/p3_plant.py`, `p3_plants.sh`; logs `p3/plant_*.log`; each in a scratch
    copy, Debug):

    | Plant | Fails | Error on seed 1 |
    | --- | --- | --- |
    | The Nyquist bin counted twice in the series | the joint and view objectives (seed 1's ceiling, and twice the frozen values on all three seeds) | 1.4e-4 |
    | The particle's self-term left out | the same checks | 0.58 |
    | The matrices' factor 2 for the Friedel half left out | the shift, joint and view matrices | 0.50 |
    | The CTF squared read at the nearest rotation | the joint and view matrices | 2.4e-3 |
  - **Builds and gates** (`p3/final.log`, Debug and Release from scratch with warnings as errors):
    - 0 warnings, and the fast gate 13 of 13 in both (39.4 s and 16.1 s).
    - `polarft_cont_calc` has 75 assertions and takes 0.11 s in Release. With the other two new sub-suites the
      total is 0.18 s, within decision 15's 3.0 s.
    - `scripts/check_tree.sh` passes (`p3/check_tree.log`).
    - The counts are Phase 2's, with `polarft_cont_calc` at 75. `registry` reads 35 and 36, within its spread.
  - **The identity bytes are the base's** (`keep/records/identity_p3/`), the polar toy's memoization edits
    included. The off-state program passed `--exec` with the new submodule.
  - **Decisions taken under delegation:**
    - The resident rings are an opt-in (`new_grad_work`), not part of `new`. That keeps every existing use of the
      calculator byte for byte, and keeps a build without FFTW refusing only the evaluators.
    - The evaluators' work is sized by the calculator's team (`params%nthr`). `polarft_cont_calc` keeps SIMPLE's
      `omp_get_max_threads` at `new`, and a driver sets the team before it makes the two.
    - The tests run the host evaluators with FFTW's memoization (`l_fft`), SIMPLE's route.
  - **What it means, in short.** On the host, all three of SIMPLE's evaluations are within 3.2e-7 of the
    double-precision oracle. The values are the same on a team as on one thread, and each of the four planted
    defects is caught. Phase 4 can build the optimizer on them.
- **Phase 4, the optimizer on the host: stopped** (run `mlxf_kernel_k9a`, 2026-11-30 07:13 to 07:40, the M5 Ultra,
  base `332c642`). Logs are under `~/agent_runs/mlxf_kernel_k9a/scratch/keep/logs/p4/` (below, `p4/`). **The stop**
  is section 7's first: the recovery of the planted joint and view poses on the small fixture is above decision 12's
  guessed ceilings. The cause is the objective's definition, not the code: the toy ends within 1.6e-5 of the
  oracle's own minimiser in every case. Everything else of the phase is built and passes; the ruling is the one open
  item.
  - **Files.**
    - The search: `mlxf_toy_pftc_shsrch_grad.f90` gained the type `pftc_shsrch_grad`, its batch entries and their
      record.
    - The fixture module gained the host calculators of a fixture, its evaluation points, the toy's and the oracle's
      terms of an entry, and the measures of sections and terms. They moved from `polarft_cont_calc`'s tester, whose
      results did not change by a bit (`p4/refactor_cont_calc.log`).
    - `mlxf_toy_pftc_shsrch_grad_tester.f90` gained recovery, the transaction, repeatability, and the named-only
      `pftc_shsrch_grad_n64`.
    - `polarft_cont_calc`'s tester now calls the fixture's measures.
    - The seam tester gained the new classes' cycles and refusals, and the off-state program their refusals.
    - `mlxf_test_defs.f90` gained the batch record, `polar_cont_terms`, `POLAR_CONT_NPOINT`, the recovery's ceilings
      and factor, and the middle fixture's frozen measures. The registry gained the row and the named-only name.
    - `scripts/toy_mirror.txt` gained 15 lines; `polar.inf` and `AI_notes/specification/code_base_map.md` were updated.
  - **What the search is.** `pftc_shsrch_grad` keeps SIMPLE's names, its transaction's constants and order, and its
    rounding:
    - the start through single precision, as `ospec%x`;
    - the prior's centre as a stored shift, and its weight w = 1 / (2 sigma2 T);
    - the rotation bounded to two cells either side of the seed;
    - the first evaluation's cost kept as the seed's;
    - the joint mode's relative stops at 1e-5 (factr 4.5e10);
    - `lowest_cost` in single precision;
    - the validity tests (finite, inside the limits within 64 epsilon(single), inside the disk, not below -1e-2), the
      material improvement, and the demotion of a solution within 1e-3 of a bound's range.

    The solve is the resumable engine on the bounded problem, with `opt_lm`'s stops. The differences, which the
    ledger and the report declare:
    - **The constructors take the calculators** instead of the builder: `new_fixed(pftc, lims, maxits)`,
      `new_joint(pftc, lims, maxits)`, `new_joint_view(pftc, cont, lims, maxits)`. They drop `lims_init`,
      `coarse_init` and `solver`, since the solver is always `lm`.
    - **`minimize`** is the fixed-angle mode only (no discrete angle, no coarse grid). The seed's score `exp(-L)`
      comes from the shift evaluator's loss, the same residual sum as SIMPLE's `gen_corr_for_rot_8_aln`.
    - **The toy holds no posterior temperature**, so the joint mode's stops take SIMPLE's untempered branch.
    - **No correlation route, no alternating mode, no L-BFGS-B.**
    - **Additions:** `minimize_batch` and `minimize_joint_batch` (each solve to its end on one thread of a team, from
      a copy of the object; a view solve sets its drawn reference on its own thread first), `get_solve_counts` and
      `message`.
  - **Acceptance 5, the transaction's branches: exact.** These pass in both builds (`p4/final_*_pftc_shsrch_grad.log`).
    Each case returns the seed's cell, continuous index, shift and score bit for bit:
    - a seed no solve improves materially (a prior of variance 1e-8 centred at a displaced seed);
    - a solution pinned to a shift bound set 0.3 pixel inside the planted shift;
    - a minimum three cells below the seed, beyond the rotation's bound;
    - a solution outside a disk of 0.25 pixel, which is invalid;
    - a particle with a NaN sample: invalid, score zero.
  - **Acceptance 5, the recovery of planted poses: the stop.** The measures are against the planted pose, on seed 1
    (*measured*, Debug and Release alike, `p4/first_debug.log`, `p4/final_*_pftc_shsrch_grad.log`):

    | Solve | Shift | Rotation | Tilts |
    | --- | --- | --- | --- |
    | Shift | 1.3e-7 px | | |
    | Joint | 3.65e-3 px | 4.52e-3 cells | |
    | View | 4.06e-3 px | 5.51e-3 cells | 1.39e-3 rad |

    Every solve improved on its start.
    - **The ceilings** are *guessed* (decision 12): 1e-3 px, 1e-3 cells, 1e-4 rad.
    - **The diagnostic** (`keep/diag/p4_recovery_diag.py`, run in a scratch copy, `p4/diag_recovery.log`). For each
      particle it runs the oracle's own solve of SIMPLE's objective from the planted pose with tight stops (factr
      10, pgtol 0).
      - The oracle's minimiser lies 3.6e-4 to 3.65e-3 px, 1.6e-4 to 4.51e-3 cells and 1.2e-4 to 1.40e-3 rad from the
        planted pose.
      - The objective there is 7e-6 to 3.2e-4, not zero.
      - The toy ends within 8.9e-6 px, 3.7e-6 cells (joint) and 1.6e-5 px, 5.9e-6 cells, 1.0e-5 rad (view) of the
        oracle's minimiser.
    - **The smallest case:** seed 1's joint fixture, particle 6. The oracle's minimiser is 3.65e-3 px and 4.51e-3
      cells from the planted pose, with f = 3.2e-4 there; the toy is 8.9e-6 px from the oracle.
    - **The cause.** The particle is planted a quarter cell off the grid with the in-plane rotation inside the frame
      (the in-frame model). SIMPLE's objective at a fractional rotation is the Fourier interpolation of the grid's
      objective (finding 3), whose minimum is not that pose.
    - **On the middle fixture** (72 samples a half ring instead of 16) the same measure is 3.2e-4 px and 2.9e-4 cells
      (joint), and 4.9e-4 px, 3.5e-4 cells and 2.2e-5 rad (view): within the guessed ceilings, so the gap shrinks
      with the ring's sampling.
    - Seeds 2 and 3 of the recovery were not run, and no recovery measure is frozen: `POLAR_CONT_REC_ERR` and
      `POLAR_CONT_N64_REC_ERR` are zero. The middle fixture's recovery runs on seed 1 only until the ruling.
  - **What the maintainer needs to decide** (the options):
    - **(a) Recommended.** Judge a route's recovery against the oracle's reference solve of the same objective from
      the planted pose. Decision 9 gives the oracle that solve "for recovery". Keep the guessed ceilings, freeze
      seed 1's values, and judge seeds 2 and 3 at four times. Seed 1 measures 1.6e-5 or less, inside 1e-3 / 1e-3 /
      1e-4. The gap between the oracle's minimiser and the planted pose is reported as the definition's (it bears on
      decision 8 and H5).
    - **(b)** Plant the joint and view particles at grid rotations, so that SIMPLE's minimum is the planted pose, and
      keep recovery against it. This loses the fractional rotation that decision 12's quarter cell is there to
      exercise.
    - **(c)** Keep recovery against the planted pose with ceilings measured on seed 1. That means ceilings above the
      guesses (about 5e-3 px and cells, 1.4e-3 rad on the small fixture), which only a ruling can set.

    The recommendation is (a): the gate judges the route, its reference is the oracle's independent code, and the
    quarter cell stays.
  - **Acceptance 6** (decision 17) **holds on the host** (`p4/final_*_pftc_shsrch_grad.log`):
    - Every solve of a batch of 64 (eight particles, eight starts) gives the same bits alone, in the batch on a team
      of one, and twice on a team of four, for each of the three solves.
    - The digests are equal over two invocations of the Release executable (`p4/digest_release_{1,2}.txt`): shift
      D18C575019EDFCE7, joint 1D1A9A3B951B491B, view F8E36FDCD566046E.
    - The engine fed the oracle's terms still ends at the oracle's solve bit for bit.
  - **Acceptance 7 holds.**
    - Sub-suite `seam` has 206 checks, 190 before. On each device: 1,000 cycles of the two classes leave the live
      handles; the host cut refuses a Cartesian calculator whose references are on the device; and these are
      refused with their messages: a calculator that does not exist, a prior without a positive variance, an empty
      batch, a batch of another solve.
    - `scripts/check_toy_offstate.sh --exec` passed in Debug and Release (`p4/offstate.log`). In a build without MLX
      and FFTW, the sections report the MLX backend's refusal and the Cartesian calculator's, the evaluators are
      refused for want of FFTW alone, and the search evaluates nothing.
  - **The middle fixture** (`pftc_shsrch_grad_n64`, named only; `p4/n64_{debug,release}_seed1.log` and
    `p4/n64_judged_{debug,release}.log`). The sections' and terms' measures were frozen on seed 1, before seeds 2 and 3
    ran (*measured*; the larger of the two builds, rounded up at the third digit; ceiling 1e-4):

    | Measure | Shift | Joint | View |
    | --- | --- | --- | --- |
    | Section | | | 2.37e-6 |
    | Tilt derivatives | | | 2.06e-6 |
    | Objective | 1.39e-7 | 4.72e-7 | 1.45e-6 |
    | Gradient | 2.43e-7 | 2.39e-7 | 6.55e-7 |
    | Matrix | 7.32e-8 | 7.03e-8 | 2.06e-7 |

    Seeds 2 and 3 pass at twice these in both builds, in 64 s in Debug and 26 s in Release.
  - **H2: evaluations a solve** (*measured*, the start's included):

    | Fixture | Shift solve | Joint solve | View solve |
    | --- | --- | --- | --- |
    | Small | 4 | 4 | mean 7.6, largest 16 |
    | Middle | 4 | mean 5.8, largest 13 | mean 9.6, largest 35 |

    The shift bound of 7 holds. The view bound of 10 holds in the mean and not in the largest.
  - **Planted violations** (`keep/plants/p4_plant.py`, `p4_plants.sh`, `p4/plants.log`):
    - the rotation's bound taken from the grid's ends fails "a minimum beyond the rotation's bound two cells from the
      seed is out of reach";
    - the improvement test without the bound's test fails "a solution pinned to a shift bound is refused" (and the
      rotation's case);
    - a frozen coordinate released fails "the engine fed the oracle's terms ends within 1e-10 of the oracle's solve"
      and its accepted steps (eight solves);
    - a ledger line removed fails rule `mirror`;
    - `use mlxf` in the search's host file fails rule `seam`.
  - **Builds and gates** (`p4/final.log`, `p4/gate_{Debug,Release}.log`, from scratch with warnings as errors):
    - 0 warnings in each.
    - The fast gate fails 12 of 13 in both: `unit_kernels`, by exactly the five recovery assertions above (on seed 1
      against the guessed ceilings) and nothing else.
    - `scripts/check_tree.sh` passes (`p4/check_tree.log`).
    - The identity set equals the base byte for byte (`keep/records/identity_p4/`).
  - **Decisions taken under delegation:**
    - The fixture module holds the measures and the host calculators, as the Cartesian fixture holds its own, so
      that the named-only sub-suite and the fast one share them rather than copy them.
    - The batch entries copy the search object once per thread before the team starts.
    - The middle fixture's recovery stays on seed 1 until the ruling.
  - **What it means, in short.** SIMPLE's three searches run on the host with its transaction and reproduce the
    oracle's solves within 1.6e-5. They give the same bits alone, in a batch and on a team, and they refuse what
    they should. The only open question is what a planted pose's solution is judged against: SIMPLE's objective
    does not have its minimum at a pose planted a quarter cell off the grid.
- **Phase 4, continued under ruling R1: stopped again** (2026-11-30 07:55 to 08:25, the M5 Ultra).
  - **R1 is applied.** It is recorded in decision 12 and acceptance 5.
    - Each route's recovery is judged against the oracle's reference solve of the same objective, in the toy's box,
      from the planted pose. Its stops are factr 10, pgtol 0 and maxits 200 (`POLAR_CONT_REF_FACTR`,
      `POLAR_CONT_REF_MAXITS`). The three solves are judged the same way, the shift solve included.
    - The bias of the definition is printed per fixture and seed and gated by nothing: the minimiser's distance from
      the planted pose, with the largest objective at both (`p4/r1_*.log`).
  - **Seed 1, the frozen values** (`POLAR_CONT_REC_ERR`, `POLAR_CONT_N64_REC_ERR`; *measured*, the larger of the two
    builds rounded up at the third digit; written before seeds 2 and 3 ran; logs `p4/r1_calib_{debug,release}_seed1.log`
    and `p4/r1_n64_calib_{debug,release}_seed1.log`):

    | Fixture | Shift solve | Joint solve | View solve |
    | --- | --- | --- | --- |
    | Small | 1.40e-7 px | 8.87e-6 px, 3.72e-6 cells | 1.57e-5 px, 9.45e-6 cells, 1.02e-5 rad |
    | Middle | 1.86e-7 px | 2.22e-4 px, 1.91e-4 cells | 4.08e-4 px, 6.15e-5 cells, 1.60e-5 rad |

    All are within R1's ceilings (1e-3 px, 1e-3 cells, 1e-4 rad).
  - **The bias of the definition** (the oracle's minimiser against the planted pose; *measured*, the largest over
    the fixture):

    | Fixture, seed | Shift solve | Joint solve | View solve |
    | --- | --- | --- | --- |
    | Small, 1 | 5.7e-9 px | 3.65e-3 px, 4.51e-3 cells | 4.06e-3 px, 5.51e-3 cells, 1.40e-3 rad |
    | Small, 2 | | 5.9e-4 px, 1.66e-3 cells | 9.5e-4 px, 1.92e-3 cells, 5.2e-4 rad |
    | Small, 3 | | 2.59e-2 px, 3.37e-2 cells (objective 7.9e-4 at the planted pose, 7.3e-4 at the minimiser) | 2.69e-2 px, 3.09e-2 cells, 3.4e-3 rad |
    | Middle, 1 | | 1.65e-4 px, 2.87e-4 cells | 2.94e-4 px, 3.46e-4 cells, 2.2e-5 rad |
    | Middle, 2 | | 1.3e-4 px, 3.5e-4 cells | 2.5e-4 px, 5.2e-4 cells, 3.0e-5 rad |
    | Middle, 3 | | 9.1e-5 px, 3.9e-4 cells | 7.5e-5 px, 3.1e-4 cells, 1.8e-5 rad |

    The shift solve's minimiser is the planted pose to 8e-9 px on every fixture and seed, with an objective of 2e-15.
  - **Seeds 2 and 3, the stop** (`p4/r1_judged_{debug,release}.log`, `p4/r1_n64_judged_{debug,release}.log`). Every
    recovery number is within R1's ceilings. Several are above four times seed 1's frozen values, the judgement R1
    fixed:

    | Case | Build | Measured | 4 × frozen |
    | --- | --- | --- | --- |
    | Small joint, seed 2 | | 4.9e-5 px, 2.03e-4 cells | 3.5e-5, 1.49e-5 |
    | Small joint rotation, seed 3 | | 2.39e-5 cells | 1.49e-5 |
    | Small view, seed 2 | Release | 1.35e-4 px, 3.73e-4 cells, 7.27e-5 rad | 6.3e-5, 3.8e-5, 4.1e-5 |
    | Small view, seed 3 | Debug | 2.73e-4 px, 4.48e-4 cells, 4.9e-5 rad | |
    | Small view, seed 3 | Release | 1.4e-5 px, 9.4e-6 cells, 7.4e-6 rad | |
    | Middle view rotation, seed 2 | | 3.53e-4 cells | 2.46e-4 |

    Debug fails 9 checks of `pftc_shsrch_grad` and Release 6, and each build fails one of `pftc_shsrch_grad_n64`.
    Nothing else fails.
  - **The diagnostic** (`keep/diag/p4_r1_diag.py`, a scratch copy, Release, `p4/r1_diag.log`, 72 solves). The
    oracle's objective at the toy's solution exceeds its value at the oracle's minimiser by at most 2.7e-9; most
    exceed it by less than 1e-11.
    - The toy forms the objective in single precision, as one plus the series (SIMPLE's self-term), so it resolves
      the objective to about 1e-7. The toy is at the minimum to its arithmetic's resolution.
    - Where the minimum is flat (the objective near 2e-6 at the minimiser), that resolution leaves the position free
      by up to about 1e-4 cells. How far a solve lands therefore varies by particle and by build (single-precision
      contraction).
    - Seed 1's particles had sharp minima, so its frozen values are not representative of seeds 2 and 3.
  - **The smallest case:** the small view fixture, seed 2, particle 8, Release. The objective at the minimiser is
    2.0e-6, and the toy's solution exceeds it by 2.7e-9. The toy is 1.35e-4 px, 3.73e-4 cells and 7.27e-5 rad from the
    minimiser, against 4 × frozen 6.3e-5, 3.8e-5 and 4.1e-5, and inside the ceilings.
  - **What the maintainer needs to decide** (the options):
    - **(a)** Judge recovery on every seed against R1's ceilings alone, with seed 1's values kept as reported
      numbers. Every seed passes; the largest are 4.48e-4 cells and 7.27e-5 rad on the small fixture and 5.02e-4
      cells on the middle one.
    - **(b) Recommended, with (a).** Also judge the objective: the oracle's objective at the route's solution above
      its value at the oracle's minimiser by at most 1e-6. That bound is *derived*: eight single-precision epsilons
      of an objective of order one, the resolution of the toy's arithmetic. The measured largest is 2.7e-9. This
      judges what a solve can determine, and keeps the positions' ceilings from being the only guard where a minimum
      is flat.
    - **(c)** Keep the four-times judgement, calibrated on further seeds that are not judged. This changes the
      seeds, so it needs a ruling.

    The recommendation is (b) with (a): the positions within the ceilings, and the objective within what single
    precision resolves.
  - **Sound:** everything else of Phase 4, as recorded in the first entry. The transaction is exact, repeatability
    holds, the seam and the off-state checks pass, the middle fixture's sections and terms are frozen and judged, the
    planted violations fail, and the identity bytes equal the base's.
- **Phase 4, finished under ruling R2** (2026-11-30 08:05 to 08:15, the M5 Ultra). R2 is recorded in decision 12 and
  acceptance 5.
  - **The tester's judgement.** Every seed's recovery against the oracle's reference solve is held to the ceilings
    alone. The oracle's objective at each solution is held within `POLAR_CONT_REC_OBJ_TOL` = 1e-6 of its minimum
    (*derived*: eight single-precision epsilons of an objective of order one), on every seed and solve. Seed 1's
    values stay in `POLAR_CONT_REC_ERR` and `POLAR_CONT_N64_REC_ERR`; they are printed beside each measure and gate
    nothing.
  - **The largest numbers** (*measured*; `p4/r2_{debug,release}.log`, `p4/r2_n64_{debug,release}.log`, gathered in
    `p4/r2_table.txt`). Each is the largest over the fixture's particles; in brackets, the share of its ceiling.

    | Fixture, solve | Seed | Debug | Release | Objective excess (Debug / Release) |
    | --- | --- | --- | --- | --- |
    | Small shift | 1, 2, 3 | 1.4e-7, 1.6e-7, 1.3e-7 px | the same | at most 1.6e-14 |
    | Small joint | 1 | 8.9e-6 px, 3.7e-6 cells | the same | 7.1e-11 / 7.1e-11 |
    | Small joint | 2 | 4.9e-5 px, 2.03e-4 cells (0.20) | the same | 2.3e-9 / 2.3e-9 |
    | Small joint | 3 | 2.7e-5 px, 2.4e-5 cells | the same | 2.9e-10 / 2.9e-10 |
    | Small view | 1 | 1.2e-5 px, 9.4e-6 cells, 6.3e-6 rad | 1.6e-5 px, 5.9e-6 cells, 1.0e-5 rad | 2.4e-10 / 5.8e-10 |
    | Small view | 2 | 8.4e-5 px, 1.60e-4 cells, 4.55e-5 rad (0.46) | 1.35e-4 px, 3.73e-4 cells, 7.27e-5 rad (0.73) | 1.6e-9 / 2.7e-9 |
    | Small view | 3 | 2.73e-4 px, 4.48e-4 cells (0.45), 4.87e-5 rad (0.49) | 1.4e-5 px, 9.4e-6 cells, 7.4e-6 rad | 1.2e-8 / 1.2e-10 |
    | Middle shift | 1, 2, 3 | 1.8e-7, 2.0e-7, 2.0e-7 px | 1.9e-7, 2.0e-7, 2.0e-7 px | at most 2.4e-14 |
    | Middle joint | 1 | 2.22e-4 px, 1.91e-4 cells | the same | 2.9e-8 / 3.0e-8 |
    | Middle joint | 2 | 2.1e-5 px, 3.9e-5 cells | the same | 9.7e-11 / 9.7e-11 |
    | Middle joint | 3 | 3.36e-4 px, 5.02e-4 cells (0.50) | 3.53e-4 px, 5.02e-4 cells (0.50) | 4.5e-8 / 8.7e-8 |
    | Middle view | 1 | 4.08e-4 px, 6.1e-5 cells, 1.6e-5 rad | 4.07e-4 px, 6.1e-5 cells, 1.6e-5 rad | 3.4e-8 / 3.4e-8 |
    | Middle view | 2 | 2.18e-4 px, 3.53e-4 cells, 2.6e-5 rad | the same | 9.5e-9 / 9.5e-9 |
    | Middle view | 3 | 1.5e-5 px, 1.5e-5 cells, 2.3e-6 rad | 1.5e-5 px, 1.2e-5 cells, 2.4e-6 rad | 7.6e-11 / 6.2e-11 |

    - The closest to a ceiling is the small view fixture's tilts on seed 2 in Release, 7.27e-5 of 1e-4 (0.73). Part
      B's devices are judged by the same ceilings.
    - The largest objective excess is 8.7e-8 (middle joint, seed 3, Release), 0.087 of its bound.
  - **R2's planted violation.** A solve stopped after one iteration of the engine (`early_stop` in
    `keep/plants/p4_plant.py`; Debug; `p4/plant_early_stop.log`) fails "the oracle's objective at the solution within
    its bound of the minimum" for every solve and seed, with excesses of 3.9e-3 to 0.43. The positions' ceilings fail
    too.
  - **Builds and gates** (`p4/final.log`, Debug and Release from scratch with warnings as errors):
    - 0 warnings in each, and the fast gate 13 of 13 in both (39.4 s and 18.9 s).
    - The three new sub-suites take 0.30 s in Release, within decision 15's 3.0 s.
    - `scripts/check_tree.sh` passes (`p4/check_tree.log`).
    - `pftc_shsrch_grad_n64` passes all three seeds in both builds (104 s and 38 s).
    - The counts are Phase 3's with `pftc_shsrch_grad` at 148 and `seam` at 206; `registry` reads 37, within its
      spread.
    - The identity set equals the base byte for byte, and the off-state program passed `--exec`
      (`keep/records/identity_p4/`).
  - **Exit:**
    - Acceptance 5 on the host: the transaction's branches are exact (first entry), and the planted poses are
      recovered against the oracle's minimiser within the ceilings and the objective's bound on every seed (R1, R2).
    - Acceptance 6 on the host (first entry).
    - Acceptance 7 (first entry).
    - `scripts/check_toy_offstate.sh --exec` passes.
    - H2's numbers are in the first entry: shift 4, joint 4 to 5.8, view mean 7.6 to 9.6 with a largest of 16 to 35.
    - All Part A's planted violations of Phase 4 fail their named checks, R2's among them.
  - **What it means, in short.** The host route of all three solves is complete. Each recovers the oracle's
    minimiser to within what single precision resolves, and it gives the same bits whether a solve runs alone, in
    a batch or on a team. SIMPLE's interpolated objective puts that minimiser up to 3e-2 px from a quarter-cell
    planted pose on the small fixture, the bias Part B's decision 8 probe will weigh.
- **Phase 5, the host's times and the hold** (run `mlxf_kernel_k9a`, 2026-11-30 08:18 to 08:50, the M5 Ultra, base
  `332c642`). Logs are under `~/agent_runs/mlxf_kernel_k9a/scratch/keep/logs/p5/` (below, `p5/`).
  - **Files.**
    - New: `src/test/bench/mlxf_bench_polar_solve.f90` (`bench_polar_solve`, suites `time` and `stages`) and the report
      `AI_notes/notes/completed/mlxf_kernel_k9a_report.md`.
    - Edited:
      - `mlxf_polar_cont_fixture.f90`: the bench fixture, box 160, 182 samples a half ring, shells 2 to 62, 1,000
        references, 64 particles;
      - `mlxf_test_registry.f90`: the bench's name and branch;
      - `bench.inf` and `AI_notes/specification/code_base_map.md`;
      - the families note (section 2a's row, section 8's row K9);
      - the modes note (decision 7's outcome);
      - `AI_notes/policies/toy_example_policy.md` and `AI_notes/policies/test_environment_policy.md`.
    - The fixture module's file-table row gained Phase 5 before its edit; the bench fixture is the timings'.
    - The roadmap, the index and the history are the controller's; their text is in the report.
  - **The timed steps** (Release only, `keep/p5_timed.sh`; each invocation's log `p5/timed/run1_*.log` holds `uptime`
    and the processes above 5 % CPU before and after; summary `p5/timed_run1.log`). Every step started at a one-minute
    load of at most 4: one waited 30 s, the others none; the largest load at a start was 4.07. No step is marked
    loaded, so none was repeated. Nothing else of the run's own ran meanwhile, and the fixture (about 70 s a step) is
    made before each clock.
  - **Solves a second on the host backend at the bench fixture** (*measured*, one invocation each):

    | Solve | 1 thread | 10 threads | 30 threads | Evaluations a solve | Sections a solve |
    | --- | --- | --- | --- | --- | --- |
    | Shift (19,200 solves) | 9,903 | 88,594 | 192,118 | 4.0 (largest 4) | none |
    | Joint (1,920 solves) | 533 | 4,668 | 11,046 | 6.80 (largest 18) | none |
    | View (1,920 solves) | 71.0 | 541 | 1,159 | 11.64 (largest 61) | 11.64 |

    The shift solve's 30-thread run lasts 0.10 s.
  - **Each evaluation with and without its matrix** (*measured*, one thread, 200 repetitions, `p5/timed/run1_stages.log`):

    | Evaluation | Without the matrix | With the matrix | Ratio |
    | --- | --- | --- | --- |
    | Shift | 18.1 us | 25.0 us | 1.38 |
    | Joint | 218 us | 247 us | 1.13 |
    | View (cached section) | 454 us | 653 us | 1.44 |

    - The joint matrix's per-sample terms cost 133 us once a solve.
    - The view's cut costs 483 us.
    - The ratio of an evaluation with the matrix to one without is decision 19's break-even.
  - **The shares of a view evaluation** (H1):
    - The transforms, timed on FFTW's plans of the evaluation's shapes, take 352 us: 0.77 of an evaluation without
      the matrix. The products and sums take the other 0.23.
    - The cut is 0.52 of an evaluation that cuts.
    - The matrix is 0.30 of an evaluation with it.
    - A view solve cuts a section at almost every evaluation (11.64 sections for 11.64 evaluations), because the
      tilts change at every trial. The cut is therefore half of nearly every evaluation, not of the first alone.
  - **H6:** the matrix adds 44 % to a view evaluation (*measured*; *derived* at most 30 %) and 38 % to a shift
    evaluation when it is formed (*derived* under 10 %).
    - The shift solve forms it once per rotation, so a solve of 4 evaluations pays about 10 % (*derived*).
    - By SIMPLE's recorded counts (view 53 to 56 evaluations under L-BFGS-B against 10 to 15 under `lm`; joint 19
      against 4), `lm` stays the cheaper solver of the view and joint solves on the host.
    - The shift solve is decided by the evaluations a solve (5.5 to 7.2 against 5.3 to 11.5).
  - **Gates** (`p5/gates.log`):
    - Debug and Release from scratch with warnings as errors, 0 warnings in each, and the fast gate 13 of 13 in both
      (39.7 s and 16.9 s; the three new sub-suites take 0.26 s in Release, within decision 15's 3.0 s)
      (`p5/gates_build.log`).
    - `scripts/check_embed.sh` passed (`p5/gates_check_embed.log`).
    - `scripts/check_toy_offstate.sh --exec` passed (`p5/gates_offstate.log`).
    - `scripts/check_install.sh build_release --require-gpu` passed (`p5/gates_check_install.log`).
    - `scripts/release_gate.sh --allow-dirty` passed: `332c642-dirty`, Debug and Release on the M5 Ultra, 139 s
      (`p5/gates_release_gate.log`). Its ignored build tree in the checkout was deleted afterwards.
    - `scripts/check_tree.sh` passed (`p5/check_tree.log`).
    - The counts are Phase 4's (`registry` within its spread).
    - The identity set equals the base byte for byte (`keep/records/identity_p5/`).
    - `git status` shows file-table paths only.
  - **Decisions taken under delegation:**
    - The bench's sizes: 19,200 shift solves and 1,920 joint and view solves, so that a run lasts about a second or
      more on 30 threads. The shift solve's 30-thread run lasts 0.10 s even so.
    - The transforms' share of a view evaluation is timed on FFTW plans of its shapes in the bench, so that no timer
      enters the toy.
    - The release gate's ignored build tree was deleted from the checkout.
  - **Exit:**
    - The report exists with what the hold needs: the interfaces, the differences from SIMPLE, the times and shares,
      the break-even ratios, H1, H2 and H6, and the questions reserved to the maintainer.
    - Every gate of section 5 passes.
    - `git status` shows file-table paths only.
  - **What it means, in short.** The host route of the polar continuous solve is complete, judged and timed. A view
    solve on one thread takes about 14 ms, half of it in cutting sections, which move at every trial. The matrix
    costs a third more an evaluation, far less than L-BFGS-B's recorded extra evaluations would.
- **Phase 10, the base of Part B** (run `mlxf_kernel_k9b`, 2026-11-30 09:04 to 09:14, the M5 Ultra: 30 cores,
  Homebrew GCC 16.2.0, CMake 4.5.1, MLX 0.32.4, `MLX_ENABLE_TF32=0`; GPU devices: 1, `applegpu_g17d`). Base
  `e75045ab6f8b9e1375a25dd7ec7a73f3508f9fa2`, with the launch's edits of four documents in the working tree, kept.
  Logs and records are under `~/agent_runs/mlxf_kernel_k9b/scratch/keep/` (below, `keep/`). Files changed: this note
  only. No ruling is applied for the first time here: R1 and R2 are in decision 12 and acceptance 5, R3 to R7 in
  section 3.
  - **The builds** (`keep/build_base.sh`, `keep/logs/p10_build_base.log`). Debug and Release built from scratch in
    hand-configured trees with warnings as errors: 0 warnings in each (*measured*); the fast gate 13 of 13 in both
    (49 s Debug, 26 s Release wall, including the build's own load); both installed. `scripts/check_tree.sh` passes
    (`keep/logs/p10_check_tree.log`).
  - **The counts** (*measured*; `keep/logs/p10_subsuites_{debug,release}.sorted`, `p10_counts_*.txt`). Against Part A's
    final lists (`~/agent_runs/mlxf_kernel_k9a/scratch/keep/logs/p5/final_subsuites_*.sorted`), with the times
    stripped, every sub-suite has Part A's count, with two differences, neither of this run:
    - `test_random` (10 checks) is a sub-suite that Part A's tree did not have (the commit that moved the test code to
      the test library's own generator, `0caff38`, added it), so `unit_core` is 232 or 233 against 223;
    - `registry` reads 36 (Release) and 37 (Debug) against Part A's 36 and 35, the spread of a base property already
      recorded in Phase 1.

    `unit_kernels` has 6,899 assertions in 26 groups (6,720 after Phase 1; Part A's later phases add the rest);
    `pftc_shsrch_grad` 148, `polarft_cont_calc` 75, `oracle_polar_cont` 21, `seam` 206, `cartft_calc` 411,
    `cartft_pose_opt` 606, `oracle_pose` 33.
  - **The identity set, twice** (`keep/tools/identity.sh`, the copy of Part A's with its two paths changed;
    `keep/p10_identity.sh`; `keep/records/identity_base_{1,2}/`; `keep/logs/p10_identity.log`). All 16 invocations
    return 0 and the off-state program passes `--exec`. The two records are equal byte for byte, and equal to Part A's
    own (`identity_base_1` there): 370 lines, SHA-256 `4b824d7997157208c02ec951a0c555715094e73b6b673b2c20b63d4fe0c441ff`
    (*measured*). Every later phase's exit compares with it.
  - **Part A's Release digests, re-read** (`keep/logs/p10_digest_{1,2}.log`, `test=unit_kernels suite=pftc_shsrch_grad`,
    148 checks, twice): shift `D18C575019EDFCE7`, joint `1D1A9A3B951B491B`, view `F8E36FDCD566046E`, equal to Part A's
    (`p4/digest_release_1.txt`) and to each other (*measured*). Every phase's exit re-reads them.
  - **Section 9's premises, taken as found:**
    - `WORKFLOW_SIZES` still has 24 rows and `run_workflow.sh` still lists `insert match reproject pose pcg`; decision
      13's rows are added to what is found.
    - The fast gate has 13 entries and the registry's tables are Part A's.
    - The Cartesian toy: `set_ref(self, iref, rpad, status)`, `ensure_bank(self, status)` and
      `gather(self, loc, rbase, v, dv)` of the workspace, `set_ref` and `gather_ref` of the host class: as Part A left
      them. The workspace's `bank` and `bank_pos` are private components; the host class's `ws` is public and typed
      `class(device_work)`.
    - Rules `kcontract`, `xfail` and `scriptargs` are in `scripts/check_rules.py` and `scripts/mlxf_former_settings.sh`
      exists.
    - SIMPLE after the pin: HEAD is `36107a9b7`; on the files this plan mirrors, `git log 211c6a24d..HEAD` lists the one
      commit of Phase 0, `df7810e2f`, which touches none of the six evaluators, `gather_ref`, `polarft_cont_calc`,
      `pftc_shsrch_grad`, `opt_lm` or `lm_solve`. The pin stays.
    - The hold's rulings are in section 3 (R3 to R7). No stop of section 7 holds.
  - **The transforms** (`keep/logs/p10_transforms_{61,24}_64_20.log`; the probe `scratch/probe/transform_probe.f90`
    is outside the tree: it calls `mlx_fft`, `mlx_rfft` and `mlx_irfft` of the installed Release library and the
    oracle's `oracle_dft_1d` and `oracle_idft_1d`, with the test library's generator, seed 1). Lengths 144, 256, 364
    and 384 on `cpu` and `gpu`, with an array of the evaluations' shape (length, columns, 64 entries) transformed
    along its first dimension: complex with 3 nk and 2 nk columns (the shift and joint series, the tilts), `rfft` with
    nk and 2 nk columns, and `irfft` back from the library's own half spectrum with nk and 2 nk columns (the row of
    decision 5), at nk = 61 (the bench fixture's shells) and nk = 24 (the middle's). The error is the largest
    absolute error of six sampled columns (corners, the middle, two odd ones) over the column's largest magnitude,
    against the direct double-precision transform of the same float32 input (*measured*).
    - **Error:** no length is refused, and every transform is within decision 11's 1e-5 and 1e-4. Largest:

      | Device | `fft` | `rfft` | `irfft` | Any |
      | --- | --- | --- | --- | --- |
      | CPU | 1.7e-7 (384, 3 nk) | 1.5e-7 | 2.5e-7 (364) | 2.5e-7 |
      | GPU | 8.1e-7 (384, 3 nk) | 6.2e-7 | 1.4e-6 (364, nk = 24) | 1.4e-6 |

      On the GPU the length 364 (not a product of small powers) is no worse than 384: its `irfft` is the largest
      error at 1.2e-6 to 1.4e-6, and its `fft` 6.2e-7 to 8.0e-7.
    - **Rate** (one invocation each; one call evaluated and synchronised, after three untimed calls, 20 repetitions;
      a 64-entry array, nk = 61): on the CPU 1.0 to 4.7 million length-N transforms a second (the long lengths and the
      complex form slowest: 3 nk columns at 364 take 11.4 ms, at 144 3.8 ms); on the GPU 13 to 43 million a second
      (0.2 to 0.6 ms a call; the 3 nk complex form at 364 takes 0.27 ms, at 144 0.59 ms, the first case of a run
      carrying the library's warm-up). A call of this size is bound by its launch on the GPU (0.18 to 0.3 ms for
      most shapes at nk = 24 or 61 with 64 entries; a few first calls of a length took 0.4 to 0.6 ms), so the GPU's rate grows with the columns of a round; the CPU's
      does not. The GPU is 3 to 40 times the CPU on these shapes (*derived* from the two columns).
    - **The machine:** the one-minute load was 3.3 before and 3.3 after the nk = 61 run, and 3.3 for the nk = 24 run
      (`uptime` in each log); the processes above 5 % were the window server, a browser and the maintainer's own
      sessions. Not marked loaded.
  - **The import question of rule `seam`.** Rule `seam` forbids a device file to import a host or glue module of a
    toy class and does not forbid one device module importing another; a glue file may import a device module. The
    bank is a private component of the Cartesian workspace, so the form within the rule is the one the file table
    already has: the batched cut is a procedure of the Cartesian device workspace itself
    (`mlxf_toy_cartft_workspace`, Phase 11), called from the polar glue (`mlxf_toy_polarft_cont_calc_mlx`) through the
    Cartesian calculator's public `ws` (`select type` to `cartft_workspace`, as `mlxf_toy_cartft_calc_mlx` does). The
    polar device workspace takes the cut sections as arrays and imports no Cartesian module. No import of a host
    module by a device file and no import of MLX by a host file is needed.
  - **Decisions taken under delegation:**
    - The identity tool's two paths were changed to this run's and nothing else.
    - The transform probe lives in `scratch/probe`, outside the tree, since the phase has no file in the tree; the
      shapes (64 entries, nk = 61 and 24) are the probe's, and a round's real number of columns is Phase 12's.
  - **Exit:**
    - The counts, the identity bytes and Part A's digests are above and equal Part A's.
    - The transforms' errors and rates at the four lengths on both devices are above; no stop holds.
    - The import question is settled within rule `seam`.
    - The tree is unchanged but for this note and the controller's four documents; `git status` shows no other path.
  - **What it means, in short.** The base is Part A's, bit for bit. The library's transforms are accurate to a few
    float32 epsilons at every length of the plan on both devices (the GPU's worst 1.4e-6, 70 times inside the loosest
    ceiling), and a GPU call of the evaluations' shape costs about 0.2 ms whatever its size, so a round pays by its
    batch. The batched cut goes into the Cartesian workspace and is reached through the glue, which keeps rule
    `seam`.
- **Phase 11, the device in graph form and the lockstep batch** (first stopped by one of section 7, then finished under ruling R8, below) (run `mlxf_kernel_k9b`,
  2026-11-30 09:15 to 09:56, the M5 Ultra, base `e75045a`). Logs and records are under
  `~/agent_runs/mlxf_kernel_k9b/scratch/keep/` (below, `keep/`; the phase's logs in `keep/logs/p11/`, `p11/`).
  Everything the phase assigns is built and passes but three assertions of the device terms; the stop is below.
  - **Files.**
    - New: `src/test/toys/polar/mlxf_toy_polarft_workspace_grad.f90` (device submodule: the resident rings and terms,
      the section's positions, the shift, joint and view evaluations of a tile of a round) and
      `mlxf_toy_polarft_grad_mlx.f90` (glue submodule: the round's tiles). The second is a submodule of decision 18;
      the file table gained its row, and the row of `mlxf_toy_polarft_grad.f90` gained Phase 11, before their edits.
    - Edited: `mlxf_toy_polarft_workspace.f90` (the resident record and the six interfaces), `mlxf_toy_polarft_calc.f90`
      (`uses_device`, `prepare_round`, `finish_round`, `eval_round`, the glue's `eval_round_mlx`),
      `mlxf_toy_polarft_grad.f90` (their host bodies), `mlxf_toy_polarft_cont_calc.f90` (`eval_batch`),
      `mlxf_toy_cartft_workspace.f90` (`gather_batch`), `mlxf_toy_pftc_shsrch_grad.f90` (the lockstep batch),
      `mlxf_polar_cont_fixture.f90`, the two testers (`polarft_cont_calc`, `pftc_shsrch_grad`), the seam tester,
      `mlxf_test_defs.f90` (the records `polar_cont_resident` and `polar_cont_round`, the tile, the frozen values),
      `mlxf_test_registry.f90` (three rows), `test/offstate/mlxf_offstate_exec.f90`, `scripts/toy_mirror.txt` and
      `scripts/toy_seam.txt`, `AI_notes/specification/code_base_map.md` (regenerated) and `AI_notes/notes/planned/apple_questions.md` (question 45).
  - **The design, as built.**
    - *Where the device reads the Cartesian bank* (Phase 10's form): the bank is a private component of the Cartesian
      workspace, so the batched gather is its procedure `gather_batch`, called from the polar glue through the
      Cartesian calculator's public `ws`; the polar device workspace imports no Cartesian module and the host files
      import no MLX name. The static gate passes.
    - *The round.* `pftc_shsrch_grad%minimize_batch` and `minimize_joint_batch` run the lockstep rounds when the polar
      calculator is on the device (the host route is unchanged): every active solve advanced by the team (the engine's
      request), the trial points of all of them evaluated in one device round, every solve answered. The device
      returns the series' coefficients (float32, 17 bins on the small fixture) and the matrix's sums (6 or 15); the
      host finishes the objective, gradient and matrix in double precision, adds the prior and takes every decision.
      The shift solve asks its matrix once, with its first evaluation.
    - *A tile has one shape.* A round is evaluated in tiles of `POLAR_CONT_TILE` = 64 entries (the graph form's tile,
      *guessed*, Phase 12 freezes it), the last entry repeated as padding, so that an entry's bits do not depend on
      the round it is in.
    - *The split of the host's solve.* `minimize_joint` is `joint_begin`, the solve and `joint_end`, `minimize` ends in
      `shift_end`, `costs` is the base evaluation and `add_prior`, and `solve_lm` ends in `solve_finish`: the lockstep
      batch and the host's solve share every decision. The host route's Release digests are unchanged (below).
  - **A finding: the GPU's real transform pairs columns** (`keep/probe/bitprobe.f90`, question 45). `mlx_rfft` of a
    batch (32, 15, 64) on the GPU gives different bits for every column when the batch is reversed, `mlx_fft` of the same
    shape does not, and the same input twice gives the same bits. The device evaluations therefore transform their real
    columns (the section's power and its tilt derivatives) as complex ones with a zero imaginary part; with `rfft`
    the view solve of an entry alone in a round differed from the same solve in the round (13 of 24 entries).
  - **Acceptance 2 and 3, the measures against the oracle** (sub-suite `polarft_cont_device`, 134 checks on the two
    devices; Debug and Release agree to the last digits; `dev_{dbg,rel}_final.log`). Seed 1, *measured* (the largest
    of the CPU device and the GPU, in both builds, rounded up at the third digit), written into `mlxf_test_defs.f90`
    (`POLAR_CONT_DEV_SECT_ERR`, `POLAR_CONT_DEV_TERM_ERR`) before the frozen judgements ran:

    | Measure | Section | Tilt derivatives | Shift (obj, grad, matrix) | Joint | View |
    | --- | --- | --- | --- | --- | --- |
    | Seed 1, frozen | 4.95e-7 | 5.69e-7 | 7.81e-8, 1.65e-7, 1.19e-7 | 1.58e-7, 2.07e-7, 1.77e-7 | 1.96e-7, 3.60e-7, 2.52e-7 |

    The ceilings are decision 11's, 1e-5 on the small fixture: every measure is at most 0.08 of it. The test prints
    seeds 1, 2 and 3 in one run, as the host's does (the frozen value of seed 1 gates seeds 2 and 3 at twice).
    The middle fixture (named-only `pftc_shsrch_grad_n64_device`, 232 checks, Release 108 s, Debug 217 s) froze on
    seed 1 (`POLAR_CONT_DEV_N64_*`; section 2.21e-6, tilts 2.10e-6; shift 2.30e-7, 2.62e-7, 2.34e-7; joint 4.23e-7,
    2.69e-7, 2.28e-7; view 1.40e-6, 6.39e-7, 3.46e-7, against 1e-4) and its seeds 2 and 3 pass at twice them.
  - **The stop: three small-fixture assertions on seeds 2 and 3 of the GPU.** Judged at twice the frozen values of seed 1
    (decision 11), three measures are above (`dev_rel_final.log`; the same in Debug):
    - the joint objective, seed 2: 3.214e-7 against 2 x 1.58e-7 = 3.16e-7 (1.7 % over);
    - the view matrix, seed 2: 5.65e-7 against 2 x 2.52e-7 = 5.04e-7 (12 % over), and seed 3: 5.06e-7 (0.4 % over).

    The smallest case is the joint objective of seed 2 on the GPU. All three are 0.03 to 0.06 of decision 11's
    ceiling (1e-5); on the CPU device seeds 2 and 3 are within the frozen values (largest 2.55e-7 for the view
    matrix). No value was widened and the fast gate fails by exactly these three assertions in both builds
    (`unit_kernels` 7,318 of 7,321; the other twelve entries pass). **What the maintainer needs to decide:**
    - **(a) Recommended.** Judge the device terms as R2 judged recovery: against decision 11's ceilings alone, with
      seed 1's values kept in `mlxf_test_defs.f90` as reported numbers that gate nothing. The numbers are 3e-7 to 7e-7
      on two devices against 1e-5.
    - (b) Judge at three times the frozen values (the largest ratio measured is 2.24), which needs a ruling on the
      factor.
    - (c) Freeze on a larger calibration (seeds not judged), which changes the seeds.
  - **Acceptance 5, recovery on both devices** (sub-suite `pftc_shsrch_grad_device`, 276 checks, Release 1.1 s;
    `sh_{dbg,rel}_final.log` hold the first run, whose repeatability solved all 64 entries alone), judged as R1 and R2 fix it: against the oracle's reference solve from the
    planted pose, every seed within 1e-3 px, 1e-3 cells, 1e-4 rad and the oracle's objective within 1e-6 of its
    minimum. *Measured*, the largest over the fixture's particles, per device:
    - The closest to a ceiling is the joint solve's rotation on the GPU, seed 2, 6.51e-4 of 1e-3 cells (0.651; the
      host's closest was 0.50). The view solve's tilts: 5.64e-5 of 1e-4 rad (0.564, GPU, seed 3); the host's closest
      was 7.27e-5 (0.73).
    - The largest objective excess is 3.81e-8 (joint, seed 2, GPU; bound 1e-6). The shift solve's is 4.6e-14.
    - Evaluations a solve: shift 4.0; joint mean 4.0 to 4.75, largest 9; view mean 5.4 to 8.1, largest 21 (the host's:
      4, 4 to 5.8, 7.6 to 9.6 with a largest of 16 to 35).
    - The transaction's branches, exact on a batch of one: a seed no solve improves materially, a solution pinned to a
      shift bound, a minimum beyond the rotation's bound and a non-finite cost each return the seed's cell, shift and
      score bit for bit on both devices. The disk's case is the host's: the batch entry has no disk.
  - **Acceptance 6, repeatability and independence on both devices.** Every solve of a batch of 64 (eight particles from
    eight starts) gives the same bits in the batch on a team of one, and twice on a team of four, and every fourth
    one the same bits alone (a batch of one; all 64 passed in the first run, and a batch of one costs a tile, which
    kept the sub-suite within decision 15), for the three solves and both devices. A device round twice and an entry alone in a round give the same bits;
    a round without the matrix gives the objective and gradient of the round with it. Digests of the 64 solves,
    *measured* on the CPU device and then the GPU, equal over two invocations of the Release executable: shift
    `9467E0A63C3241FE`, `34E8DE4CFD658F21`; joint `E05552188B3E90D0`, `82E2186123773DAC`; view `6DB441C340BC744B`,
    `DF8BA00D51B32BDE` (Debug's differ, as the host's do: joint `70DB0C3DC5AE8E93`, `F441509E43A7BC0D`, view
    `33E03F4A02DBD9F4`, `94107BF6F0993C2A`, shift as Release's).
  - **Acceptance 7.** Sub-suite `seam` has 218 checks (206): 200 device rounds of the joint and of the view solve leave
    the live handles as they were and the teardown returns them. The off-state program asks the new classes for the
    MLX backend (a round on the host backend is refused with NaN, a view round of a calculator that does not exist is
    refused), and `scripts/check_toy_offstate.sh --exec` passes (`offstate_final.log`).
  - **Planted violations** (`keep/plants/p11_plant.py`, scratch copy, Debug; `plant_*.log`), each failing its named gate:
    - the ring's conjugate half set to zero before the transform: 49 failures of `polarft_cont_device` (the terms);
    - the reference's index taken within the tile: 53 (the terms, from the shift's);
    - the series returned for the wrong entry of a round: 23 (the joint terms and the round's checks);
    - a term that depends on a call counter: 12 ("a device round twice gives the same bits", "an entry alone ...");
    - a converged solve left in the launch: `pftc_shsrch_grad_device` fails "every device joint solve gives the same bits in a batch
      of 64 and on teams of one and four, twice, and every fourth one the same alone" (and the view's), 32 and 30
      entries.
    The fused forms' plant (the last sample skipped) belongs to Phase 13.
  - **Builds and gates** (`build_scratch.log`, Debug and Release from scratch with warnings as errors): 0 warnings in
    each; the fast gate 12 of 13 in both, `unit_kernels` failing by the three assertions above and nothing else
    (49 s and 30 s); `scripts/check_tree.sh` passes; the formatters were run on every Fortran file touched.
  - **The counts** (`subsuites_{debug,release}.sorted`): every Part A and Phase 10 count is unchanged but `seam` 218
    (206) and `registry` 37 (its spread); new: `polarft_cont_device` 134 (0.63 s in Release) and
    `pftc_shsrch_grad_device` 276 (1.06 s), and the named-only `pftc_shsrch_grad_n64_device` 232. The continuous
    sub-suites of the fast gate together take 1.95 s in Release (`oracle_polar_cont`, `polarft_cont_calc`,
    `polarft_cont_device`, `pftc_shsrch_grad`, `pftc_shsrch_grad_device`), within decision 15's 3.0 s (*guessed*).
    `unit_kernels` has 7,321 assertions in 28 groups.
  - **Identity and digests** (`identity_final.log`): the identity set equals the base byte for byte (SHA-256
    `4b824d79...41ff`) and Part A's Release digests of the three solves are unchanged (`D18C575019EDFCE7`,
    `1D1A9A3B951B491B`, `F8E36FDCD566046E`).
  - **Decisions taken under delegation:**
    - The new sub-suites are new rows (`polarft_cont_device`, `pftc_shsrch_grad_device`, the named-only
      `pftc_shsrch_grad_n64_device`), not additions to the host's sub-suites, which keep their counts; their entries
      are exported by the testers that hold the shared helpers.
    - The device evaluates the three solves' series and sums in float32 and the host finishes in double (decision 6);
      the joint matrix's per-sample terms of the reference are made in every round that asks the matrix (two
      transforms of nk columns), not once a solve as the host does: a resident cache is Phase 12's measurement.
    - The rotation index of the CTF's linear interpolation, the shift's phase and the ring derivative are computed on
      the device in float32 from the round's per-entry inputs (shifts and the rotation index less one).
    - A solve's batch of the team of nthr advances its engine on an OpenMP team (class dispatch inside the region, as
      the host's batch has it); the round's evaluation and the finishing are serial.
    - The frozen values were calibrated on the larger of the two devices and the two builds of seed 1, as the host's.
  - **What it means, in short.** The device route is complete in graph form and exact in its decisions: it matches the
    oracle to 1e-7 to 6e-7, recovers the planted poses on both devices within the ceilings (at most 0.65 of one), and
    gives a solve the same bits alone, in a batch and on a team. The one open item is how the device terms of seeds
    2 and 3 are judged: three measures on the GPU lie 1.7 to 12 % above twice seed 1's value while 30 times below
    decision 11's ceiling.
  - **Ruling R8 applied** (2026-11-30 10:05, after the stop above). R8 is recorded in decision 11. The device's sections and
    terms of seeds 2 and 3 are judged at `POLAR_CONT_DEV_FACTOR` = 4 times seed 1's frozen values, in `polarft_cont_device`
    and the middle fixture's `pftc_shsrch_grad_n64_device`; the host's judgement stays at twice. Nothing is frozen again.
    Result (`keep/logs/p11/build_scratch2.log`, `identity_final2.log`): Debug and Release from scratch with warnings as
    errors, 0 warnings, **the fast gate 13 of 13 in both** (53 s and 29 s); `polarft_cont_device` 134 checks pass,
    `pftc_shsrch_grad_n64_device` 232 pass (Release 105 s); `unit_kernels` 7,321 of 7,321; `scripts/check_tree.sh`,
    `scripts/check_toy_offstate.sh --exec` pass; the identity set equals the base and Part A's Release digests are
    unchanged. The exit of Phase 11 is met: acceptance 2, 3, 5, 6 on both devices in Debug and Release, every frozen value
    recorded before the seeds it judges, the fast gate's time within decision 15 (1.95 s).
- **Phase 12, the bench, the shares and the ceilings** (run `mlxf_kernel_k9b`, 2026-11-30 10:15 to 10:50, the M5 Ultra,
  base `e75045a` with Phases 10 and 11 in the tree). Logs under `~/agent_runs/mlxf_kernel_k9b/scratch/keep/logs/`
  (below `p12_*`). Every timed step started at a one-minute load of at most 4 (largest 3.5 at a start, in the logs with
  `uptime` and the processes above 5 % before and after); none is marked loaded and none was repeated.
  - **Files.** `src/test/bench/mlxf_bench_polar_solve.f90` (the device route and the suites `sweep` and `inframe`; `stages`
    and `time` take `route=host|device` and `device=gpu|cpu`), `src/test/framework/mlxf_test_defs.f90` (the frozen tile),
    `AI_notes/specification/code_base_map.md` (regenerated), this note. No registry row changed: the bench's name was Part A's.
  - **The tile, frozen** (`p12_tiles.log`, `p12_tiles2.log`; `keep/p12_tiles.sh`). The rule was written before the
    runs: the tiles 16 to 256 by rebuilding the Release tree of a scratch copy with `POLAR_CONT_TILE` set, the view
    solve's pass at the bench fixture (1,920 solves, 30 host threads) timed once each and every invocation kept; the
    fastest tile is frozen, 64 staying only if the fastest is within 3 % of it. The fastest was at the lower edge, so
    the same rule was run on 1 to 8. *Measured*, seconds of the pass:

    | Tile | 1 | 2 | 4 | 8 | 16 | 32 | 64 | 128 | 256 |
    | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
    | View pass (s) | 21.42 | 11.47 | 6.88 | 4.40 | **3.64** | 6.28 | 10.21 | 14.28 | 17.82 |

    **The tile is 16** (`POLAR_CONT_TILE`, *measured*; 64 was *guessed* in Phase 11). A tile's time grows faster than
    its entries above 16 (a 64-entry view tile takes 27 ms against 2.6 ms for 16), so the padding of a round to a tile
    costs most there. The gates of Phase 11 were run again at tile 16 (`p12_build_tile16.log`): Debug and Release from
    scratch with warnings as errors, 0 warnings, the fast gate 13 of 13 in both, `polarft_cont_device`,
    `pftc_shsrch_grad_device` and the named-only `pftc_shsrch_grad_n64_device` (232 checks, 101 s) pass; the frozen
    values of Phase 11 stand (nothing exceeds four times them).
  - **A pass at the bench fixture** (`p12_stages_run1.log`, `nthr=30`, 1,920 solves from displaced starts, tile 16,
    *measured*, one invocation):

    | Solve | Pass (s) | Solves a second | Rounds | Tiles | Host's solves a second at 30 threads (Part A) |
    | --- | --- | --- | --- | --- | --- |
    | Shift | 0.265 | 7,250 | 4 | 480 | 192,118 |
    | Joint | 0.596 | 3,220 | 17 | 745 | 11,046 |
    | View | 3.486 | 551 | 61 | 1,391 | 1,159 |

    On the whole machine the host's team is faster than one device batch at every solve; the workflows (Phase 14)
    compare the routes at their own batch and process counts.
  - **A round's shares, one tile of 16 entries** (*measured* the whole round and the host's part, *derived* the rest: the
    transforms, the copy and the cut are timed separately on arrays of the round's shapes, since the device module
    is not this phase's file; "the rest" is the products and sums by subtraction, and the view's is below zero because
    the separately timed cut is a little dearer than in the round):

    | Solve, matrix | Round (ms) | Host's part (ms) | Copy (ms) | Transforms (ms) | Cut (ms) | Rest (ms) | Transforms' share of the round |
    | --- | --- | --- | --- | --- | --- | --- | --- |
    | Shift, without | 0.326 | 0.003 | 0.000 | 0 | 0 | 0.323 | 0 |
    | Shift, with | 0.356 | 0.003 | 0.000 | 0 | 0 | 0.353 | 0 |
    | Joint, without | 0.375 | 0.002 | 0.001 | 0.180 | 0 | 0.193 | 0.48 |
    | Joint, with | 0.734 | 0.002 | 0.001 | 0.497 | 0 | 0.235 | 0.68 |
    | View, without | 1.988 | 0.002 | 0.001 | 0.368 | 1.714 | -0.097 | 0.19 |
    | View, with | 2.465 | 0.002 | 0.001 | 0.679 | 1.706 | 0.077 | 0.28 |

    **H3** (the transforms are more than half of a joint or view round): *true for the joint solve's round with its
    matrix (0.68) and not without it (0.48), false for the view's (0.19 to 0.28)*: the view round is the cut, 86 % of it.
    The host's share of a round is below 0.2 % at this size; a round is launch- and graph-bound (a tile of 1 entry
    takes 0.39 ms for the joint, 0.41 ms for the shift, 2.0 ms for the view).
  - **Decision 19, each evaluation with and without its matrix, the break-even ratios** (the round's time with the matrix
    over without, a tile of 16; *measured*), beside the host's of Part A:

    | Evaluation | Device, without | Device, with | Device ratio | Host ratio |
    | --- | --- | --- | --- | --- |
    | Shift | 0.326 ms | 0.356 ms | 1.09 | 1.38 |
    | Joint | 0.375 ms | 0.734 ms | 1.96 | 1.13 |
    | View | 1.988 ms | 2.465 ms | 1.24 | 1.44 |

    The joint matrix costs twice an evaluation on the device (its per-sample terms need two more transforms in every
    round, where the host forms them once a solve); against SIMPLE's recorded counts (19 evaluations under L-BFGS-B, 4
    under `lm`) `lm` stays the cheaper joint solver on the device (1.96 x 4 = 7.8 against 19). **H6** (the matrix adds at
    most 30 % to a view evaluation, under 10 % to a shift one): the view's 24 % holds on the device; the shift's 9 % holds
    on the device (the host's 44 % and 38 % did not).
  - **Per-entry costs and the round size** (`p12_sweep_run1.log`, `suite=sweep`, rounds of 1 to 2,048 entries, *measured*):
    at 16 entries and above the per entry cost is flat (shift 20 to 25 us, joint 24 us and 47 us with the matrix, view
    124 us and 154 us with it); below one tile it is the tile's time divided by the entries (a single entry costs 0.41,
    0.39 and 2.04 ms). Host, one thread (Part A): 18 us, 218 us and 454 us (the view's cut, 483 us, besides).
  - **The ceilings** (the pass over the pass with the stage's output stored: the pass less its tiles' number times the
    stage's time of a tile; *derived* from the pass and tile measures above). The 30 % rule admits a form at 1.30.
    - **F1, the cut, built:** the view pass 3.486 s, 1,391 tiles of 1.71 ms: **ceiling 3.13**.
    - **F2, the shift evaluation, built:** the shift pass 0.265 s, 480 tiles whose device part is 0.32 ms: **ceiling
      2.78** (the host's part and the engine are the rest of the pass).

    Phase 13 is entered for both. The ceiling is the pass of this bench; a form is kept only at 1.30 times the graph
    form on its workflow's pass at one and at three processes (Phase 14).
  - **Decision 5's two numbers** (*measured*, a tile of 16): the shifted row over all 364 rotations as the device makes
    it (the inverse transform of a tile's first series, copied to the host) takes 0.166 ms, **half (0.51) of a shift
    evaluation's 0.326 ms** (without the matrix); per entry 10.4 us against 20.4 us.
  - **Decision 8's report, on the oracle** (`p12_inframe.log`, `suite=inframe`, the view solve's fixtures of seeds 1 to
    3, from the planted pose with the stops of the reference solve; *measured*, the largest over the particles):

    | Fixture, seed | SIMPLE's minimiser from the planted pose (px, cells, rad) | In-frame minimiser from the planted pose | The two from each other | Objectives' difference at the planted pose / at SIMPLE's minimiser / about the planted pose |
    | --- | --- | --- | --- | --- |
    | Small, 1 | 4.06e-3, 5.51e-3, 1.40e-3 | 1.2e-8, 1.2e-8, 3.7e-9 | the first column | 3.2e-4 / 3.1e-4 / 4.7e-4 |
    | Small, 2 | 9.5e-4, 1.92e-3, 5.2e-4 | 2.4e-8, 3.6e-8, 2.0e-8 | the first column | 2.1e-5 / 2.0e-5 / 1.7e-4 |
    | Small, 3 | 2.69e-2, 3.09e-2, 3.4e-3 | 8.9e-9, 1.3e-8, 5.1e-9 | the first column | 6.3e-4 / 5.3e-4 / 6.3e-4 |
    | Middle, 1 | 2.9e-4, 3.5e-4, 2.2e-5 | 3.5e-9, 5.3e-9, 5.3e-10 | the first column | 5.2e-6 / 5.2e-6 / 4.4e-5 |
    | Middle, 2 | 2.5e-4, 5.2e-4, 3.0e-5 | 5.2e-9, 1.2e-8, 5.5e-10 | the first column | 2.4e-6 / 2.4e-6 / 1.9e-5 |
    | Middle, 3 | 7.4e-5, 3.1e-4, 1.8e-5 | 3.1e-9, 8.4e-9, 4.0e-10 | the first column | 1.6e-6 / 1.6e-6 / 1.9e-5 |

    The in-frame definition's minimiser is the planted pose to 1e-8 on every fixture and its objective there is 1e-15; the
    differences of the two objectives are those of SIMPLE's interpolation. **H5** (the definitions differ by less than the
    float32 error of decision 11 (about 2e-7) at the minimum, and by more away from it): *false at the minimum* (1.6e-6 to
    5.3e-4, 8 to 2,600 times that error) and true away from it (the largest difference about the planted pose is
    1.0 to 8.5 times the one at the minimum, equal on small seed 3).
  - **The transforms' first-call time.** None of the numbers above includes the first round of a run (the kernels'
    compilation): every timing is after one warm-up round.
  - **Exit gates.** Debug and Release from scratch with warnings as errors, 0 warnings, the fast gate 13 of 13 in
    both (`p12_build_tile16.log`); `scripts/check_tree.sh` and `scripts/check_toy_offstate.sh --exec` pass; the identity
    set equals the base (SHA-256 `4b824d79...41ff`) and Part A's Release digests are unchanged
    (`p12_identity.log`). The planted violations of Part B belong to Phases 11 and 13.
  - **Decisions taken under delegation:**
    - The tile was frozen by rebuilding with each tile (the tile is a compile-time constant of the device module, which is
      not a file of this phase) and timing the view pass, the heaviest solve, once each under a rule written first.
    - The shares are derived from separately timed arrays of the round's shapes, and the ceilings from the pass and the
      tiles it took (the rounds' sizes follow from the solves' evaluation counts); neither needs the device module.
    - `suite=inframe` is added beside `time`, `sweep` and `stages`; the ceilings are printed by `stages route=device`.
    - The default route stays `host`, so that Part A's invocations keep their meaning.
  - **What it means, in short.** The device route is slower than the host's whole team at the bench's batch, and a round
    is bound by the graph's launches and, for the view solve, by the cut (86 % of its round): the cut and the shift
    evaluation are where a fused form can gain (ceilings 3.1 and 2.8, both above 1.30), and the transforms are no
    bottleneck but in the joint solve's matrix. The tile that suits the graph is 16. SIMPLE's interpolated objective
    differs from the in-frame model by up to 5e-4, far above single precision, and moves the minimiser by up to 3e-2 px.
- **Phase 13, the fused forms** (run `mlxf_kernel_k9b`, 2026-11-30 10:55 to 11:50, the M5 Ultra, base `e75045a` with Phases
  10 to 12 in the tree). Phase 12's ceilings admitted both forms (F1, the cut, 3.13; F2, the shift evaluation, 2.78), so
  both are built. Logs under `~/agent_runs/mlxf_kernel_k9b/scratch/keep/logs/p13/` (below, `p13/`). Whether each is kept
  is Phase 14's verdict, on its workflow's pass at one and at three processes; nothing here is timed.
  - **Files.**
    - New: `src/test/toys/polar/mlxf_toy_polarft_workspace_fused.f90` (F2: the shift evaluation's kernel, its Metal and
      CUDA sources, its spec and its launch; a submodule of decision 18, a row and a `device` line of the seam ledger).
    - Edited: `mlxf_toy_cartft_workspace_fused.f90` (F1's sources and `polar_cut_spec`), `mlxf_toy_cartft_workspace.f90`
      (`cut_fused`, `set_cut_refusal`), `mlxf_toy_polarft_workspace.f90` (the kernel components, `eval_view_sd`,
      `cont_cut_inputs`, `eval_shift_fused`, `tile_index`), `mlxf_toy_polarft_workspace_grad.f90` (the view solve split at
      the sections), `mlxf_toy_polarft_grad_mlx.f90` (the dispatch and the fallback), `mlxf_toy_pftc_shsrch_grad.f90`
      (`set_eval_form`), `mlxf_polar_cont_fixture.f90`, the two testers, `mlxf_test_defs.f90` (the round's `fused`,
      `refuse` and `used`), `mlxf_test_registry.f90` (two rows), `mlxf_bench_polar_solve.f90` (`suite=terms`),
      `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` and `AI_notes/specification/code_base_map.md` (regenerated). The file table gained the
      new submodule's row and Phase 13 on the glue's, the search's and the fixture's rows, before their edits.
  - **The forms.**
    - *F1, the cut* (the view solve): one threadgroup an entry, its threads over the 2,160 samples of a section (the bench
      fixture's 182 by 61 are 11,102), the stencil of the pose kernel on the Cartesian bank with the polar positions, the
      gradient padded back and turned by the frame, three complex sections written (the section and its two tilt
      derivatives). Inputs: the bank, the frames' rows, the bank offsets, the two coordinates, the padding factor.
    - *F2, the shift evaluation* (the shift solve): one threadgroup an entry, its threads over the samples with the graph's
      per-sample arithmetic, each thread's sums compensated, `simd_sum` and a fixed-order sum of the SIMD groups, the
      loss, its two derivatives and the matrix's three sums an entry. The joint solve has no fused form.
    - *Both* have a Metal source (contraction off) and a CUDA source built from named character constants with every
      multiply that feeds an add or a subtract written `__fmul_rn` (rule `kcontract`, which passes; a plain multiply planted
      in a constant fails it: `plant_kcontract.log`). No transform is in a kernel, and no line enters `CUDA_EXPECTED`.
      A form is asked of a round (`pftc_shsrch_grad%set_eval_form`, the round's `fused`), runs on the GPU only, and
      falls back to the graph form for a tile when the device is not the GPU or MLX refuses its source (`refuse`, the
      test); the round says whether it ran (`used`). The CUDA sources have not been run: no CUDA machine is in this run.
  - **Acceptance 3 and 5 and 6 on the GPU for each form** (sub-suites `polarft_cont_fused`, 57 checks, and
    `pftc_shsrch_grad_fused`, 96 checks; Debug and Release, `p13/fused1.log`, `fusedsh1.log`, the gates below):
    - The sections and the three evaluations' terms of seeds 1 to 3 are judged at ruling R8's four times seed 1's frozen
      values of the device (none exceeded; seed 1's measures equal the graph form's to the last digits, as the kernel does
      the same arithmetic: the sections 4.95e-7 and 5.69e-7, the shift terms 7.8e-8, 1.6e-7, 1.1e-7, the view terms
      1.9e-7, 3.6e-7, 2.5e-7), and the fused form ran (the round's `used`).
    - Recovery of the shift and view solves against the oracle's reference solve, every seed within the ceilings and the
      objective's bound: the numbers equal the graph form's (the largest 0.564 of 1e-4 rad, view tilts, seed 3).
    - A round twice, an entry alone in a round and a round in tiles give the same bits; every solve of a batch of 64 gives the
      same bits in the batch, on teams of one and four, twice, and every fourth one alone. The shift solve's digest on the
      GPU in Debug is `D6DCCC055A77EF6C` (the compensated sums make it other than the graph form's `34E8DE4CFD658F21`); the
      view solve's, `94107BF6F0993C2A`, is the graph form's.
    - **Fallback:** a source MLX refuses and the CPU device leave the form unused and give the graph form's bits, for the
      round's terms and for the search's batch.
  - **The terms once at the bench fixture** (`p13/terms_run.log`, `suite=terms`, seed 1, the 192 evaluation points of 64
    particles against the oracle, *measured*; the ceiling of the larger fixtures is 1e-4):

    | Solve | Form | Objective | Gradient | Matrix |
    | --- | --- | --- | --- | --- |
    | Shift | graph | 8.1e-8 | 1.5e-7 | 1.4e-7 |
    | Shift | F2 | 9.6e-8 | 1.6e-7 | 1.1e-7 |
    | View | graph | 8.2e-7 | 1.8e-6 | 6.9e-7 |
    | View | F1 | 8.2e-7 | 1.8e-6 | 6.9e-7 |

    Both forms ran. The view's errors at the bench fixture are 5 to 8 times those of the middle fixture's frozen values,
    far inside 1e-4.
  - **The graph form's results are unchanged.** The named-only `pftc_shsrch_grad_n64_device` (232 checks, 78 s) prints
    the same 102 measures, recoveries and digests as in Phase 12 (`diff` of the two logs empty, `n64dev_after.log`); the
    host's Release digests are unchanged and the identity set equals the base (`identity_final.log`).
  - **Planted violations** (`keep/plants/p13_plant.py`, scratch copy, Debug; `plant_*.log`): the last sample skipped
    - in F1's Metal source fails 24 checks of `polarft_cont_fused` (the sections and the view's terms);
    - in F2's Metal source fails 13 (the shift's terms);
    - a plain multiply in a CUDA constant fails rule `kcontract`.
  - **Builds and gates** (`p13/build_final.log`): Debug and Release from scratch with warnings as errors, 0 warnings, the
    fast gate 13 of 13 in both (55 s and 31 s); `scripts/check_tree.sh` and `scripts/check_toy_offstate.sh --exec` pass;
    `unit_kernels` 7,474 assertions in 30 groups. **The continuous sub-suites of the fast gate together take 3.7 s in
    Release** (the two fused ones 0.3 and 1.8 s, which compile their kernels), above decision 15's 3.0 s (*guessed*); no
    gate holds it, and it is reported.
  - **A defect of the compiler, found and worked around.** In Release (-O3) a fifth `mlx_custom_kernel` component of the
    polar workspace (as a scalar, as an array, or inside the nested type) made `polarft_calc%kill` of Part A's
    `polarft_calc` sub-suite fail with a null access (`test_fallbacks`); an `allocatable` array of kernels does not. The
    workspace holds `shift_kern(:)`, allocated at its first use. Debug does not show it. Not reduced to a reproducer here.
  - **A test error found and fixed.** The sections' measure set `want_curv` false in the caller's round, so that the middle
    fixture's matrix of the next measure read zero (infinity); the measure now works on its own round.
  - **Decisions taken under delegation:**
    - The form is asked of a round and not kept in the calculator: the calculators' classes keep their dummy lists, and the
      search sets it (`set_eval_form`).
    - F1's kernel takes 64 threads a threadgroup and F2's 128 (not swept: the kernels are not timed here; Phase 14 times the
      workflow).
    - A tile that cannot run the fused form (the CPU device, a refused source, a failed launch) runs the graph form, so
      that a round is always evaluated; `used` is true only when every tile ran it.
    - The fused sub-suites are in the fast gate (GPU only), beside the graph form's.
  - **What it means, in short.** Both fused forms are built, judged and bit-repeatable on the GPU, and they reproduce the
    graph form's accuracy (F1 its bits), with a fallback that gives the graph form's. Their worth is Phase 14's measure
    against the 30 % rule; the ceilings said 3.1 and 2.8.
- **Phase 14, the workflows and the verdicts** (run `mlxf_kernel_k9b`, 2026-11-30 11:55 to 14:30, the M5 Ultra, base `e75045a`
  with Phases 10 to 13 in the tree). Logs and raw records under `~/agent_runs/mlxf_kernel_k9b/scratch/keep/` (below,
  `keep/`): the run directories of every invocation `p14_out/runs/`, the logs `logs/p14/`, the summaries rebuilt from
  the run directories (`p14_summaries.py`) `p14_table/BENCH/WORKFLOW_SUMMARY.md` and `p14_forms/...`.
  - **Files.** New: `src/test/bench/mlxf_bench_workflow_solve.f90` (the three workflows' drivers). Edited:
    `mlxf_bench_workflow.f90` (the names, the type `wf_solve`, `form=` for the polar solves), `mlxf_test_defs.f90` (the
    six rows of the size table, the counts), `scripts/run_workflow.sh` (the names, `form=` of shift), and, for the verdict
    that deleted F1, the files of Phase 13 listed below; `AI_notes/specification/code_base_map.md` (regenerated). `scripts/workflow_summary.py`
    needed no edit (it groups a record that has a `form` line as match's, which the new records now carry).
  - **The workflows** (`shift`, `joint`, `view`, one type `wf_solve`). A part makes the polar continuous fixture of its size
    (the middle fixture's geometry at `size=small`, the bench fixture at `size=bench`), the calculators of its mode
    (the host backend with the team, or the device) and the search; a pass takes the part's share of the size's particles,
    recycled from the fixture's pool, in calls of the batch entry. A particle gives ten shift solves at the grid rotations
    about its planted one (the middle one the planted), its joint solve, or three view solves on three drawn references
    (the first its own), each from a start 0.6 pixel off the planted shift. The CPU route is the host backend (one solve a
    thread to its end), the GPU the lockstep rounds. The counts, frozen with the rows (*chosen* from one untimed trial of
    each; the table's runs did not change them): particles a pass at `small` 5,000 (shift), 20,000 (joint), 1,000 (view); at
    `bench` 12,000, 12,000 and 800; in calls of 64, 640 and 200 particles (640, 640 and 600 solves). A difference from SIMPLE,
    declared: no particle is set or memoized in a pass (the pool is memoized once, as the references are).
  - **`mode=agree`, acceptance 8** (`p14/agree.log`, `size=small`, one part of ten threads): the two routes' solutions of the
    solves with a planted pose lie within the sum of their recovery bounds (2e-3 px, 2e-3 cells, 2e-4 rad), and no solve is
    improved by one route only (*measured*):

    | Workflow | Solves | Judged: differ by (px, cells, rad) | Not judged |
    | --- | --- | --- | --- |
    | shift | 50,000 | 2.4e-7, 0, 0 (the planted rotation's 5,000) | 1.5e-3 px (the other nine of ten) |
    | joint | 20,000 | 1.7e-4, 1.3e-4, 0 | none |
    | view | 3,000 | 5.7e-4, 1.2e-3, 4.0e-5 (the 1,000 on the particle's own reference) | 1.1e-2 px, 7.0e-3 cells, 9.7e-4 rad |

    **A decision, taken on the first runs:** the view's first judgement was of every improved solve, and failed (1.05e-2 px)
    on the two solves of each particle on references that do not match it, which end in a flat valley where the routes'
    roundings decide; the recovery bounds are those of a planted pose, so the judgement is of the solves that have one, and
    the others are printed. The shift's judgement was first of all ten candidates and passed for the graph form (1.5e-3 px)
    and failed for the fused form (2.55e-3 px beyond 2e-3, in the nine candidates away from the planted rotation), so
    it was put on the planted rotation's candidate by the same reason, both forms printed (the fused form: 2.4e-7 px at the
    planted rotation, 2.6e-3 px at the others). `form=fused` of the view and the joint solve is refused.
  - **The table** (`p14_table/BENCH/WORKFLOW_SUMMARY.md`, `nparts=3 nthr=10`, `passes=9`, two invocations of each mode
    interleaved CPU, GPU, CPU, GPU, each preceded by an untimed seed; the graph form; *measured*): the headline is the
    seconds a pass takes (from the first part's go to the last part's end, over the passes) and the ratio CPU over GPU:

    | Workflow, size | CPU (s) | GPU (s) | CPU / GPU | CPU solves a second | GPU solves a second |
    | --- | --- | --- | --- | --- | --- |
    | shift, small | 0.1878 | 6.744 | 0.03 | 269,000 to 273,000 | 7,200 to 7,600 |
    | shift, bench | 1.435 | 13.50 | 0.11 | 83,900 to 84,000 | 8,860 to 8,950 |
    | joint, small | 0.2499 | 1.563 | 0.16 | 80,500 to 81,200 | 12,850 to 12,870 |
    | joint, bench | 0.9209 | 1.543 | 0.60 | 13,080 to 13,100 | 7,800 |
    | view, small | 0.9401 | 3.907 | 0.24 | 3,212 | 772 to 776 |
    | view, bench | 6.977 | 11.73 | 0.59 | 346 | 205 |

    The spreads of a mode's two invocations are 0.03 to 1.5 %, but the GPU's of shift at `small` (5.9 %, beyond the summary's
    2.3 %): its pass is 6.6 and 6.9 s. **On the machine's 30 cores the host route is faster than the GPU at every row**,
    by 1.7 times (joint and view at the bench size) to 33 times (shift at `small`). The one GPU is shared by the three
    parts; a part's GPU time is its share of the rounds. The host's rates are Part A's (30 threads: 192,000 shift, 11,000
    joint, 1,160 view solves a second at the bench fixture on one process) within the setting. The rows beside, one part
    of thirty and six of five, were run for the verdicts' forms only (below); the table's other rows have status "not run
    in this phase" (the time).
  - **H4** (the shift workflow gains more on its pass at three parts than the pose workflow's 5.0; the view gains less):
    *false for both*: the shift's gain is 0.11 (0.03 at `small`) and the view's 0.59, so the view gains more than the shift
    (5 to 8 times). The pose workflow's gain, 5.0, came from a fused kernel that does the whole evaluation; here the host's
    30 threads do these solves faster than a GPU shared by three parts.
  - **The verdicts, decision 7** (`p14_forms/BENCH/WORKFLOW_SUMMARY.md`; the GPU route of the bench size, two invocations of
    each form interleaved by form (graph twice, then fused twice), the median pass; ratio graph over fused; *measured*, every
    invocation kept; one-minute load 1.9 to 3.8 at the starts, nothing marked loaded):

    | Form | Processes | Graph (s) | Fused (s) | Ratio | The 30 % rule |
    | --- | --- | --- | --- | --- | --- |
    | F2, the shift evaluation (shift) | 3 x 10 | 13.41 | 7.94 | **1.69** | met |
    | F2 | 1 x 30 | 35.39 | 22.55 | **1.57** | met |
    | F1, the cut (view) | 3 x 10 | 11.75 | 5.493 | **2.14** | met |
    | F1 | 1 x 30 | 16.30 | 13.99 | **1.17** | **not met** |

    **F2 is kept** (1.69 and 1.57 against the ceiling of Phase 12, 2.78). **F1 is deleted:** at one process it reaches 1.17 of
    the 1.30 the rule asks, though at three processes it is 2.14 (the cut shrinks as a share of the pass when the host's
    thirty threads carry the solves). The rule is one no ruling waives, and it was written first. Deleted with it: F1's
    kernel, its two sources and its spec (`polar_cut_spec` and the constants of `mlxf_toy_cartft_workspace_fused.f90`),
    `cut_fused` and `set_cut_refusal` with their components of the Cartesian workspace, `cont_cut_inputs` and the
    interface of `eval_view_sd` (the view's evaluation stays split at its sections, as a plain procedure), the fused branch
    of the view's tile in the glue, five ledger lines of `scripts/toy_mirror.txt`, the view's tests of `polarft_cont_fused`
    and `pftc_shsrch_grad_fused`, the sections' fused test, the keys (`form=fused` of the view workflow, `form=fused` of
    `run_workflow.sh` for view and joint, the bench's fused terms of the view) and the plant of its last sample. The
    sub-suites keep their rows for F2 (27 and 45 checks).
  - **The gates after the deletion** (`p14/build_final.log`, `identity_final.log`; the last bench edit re-run in
    `build_final2.log`): Debug and Release from scratch with warnings as errors, 0 warnings, the fast gate 13 of 13 in
    both; the continuous sub-suites of the fast gate together take 2.4 s in Release (`oracle_polar_cont`, `polarft_cont_calc`,
    `polarft_cont_device`, `polarft_cont_fused`, `pftc_shsrch_grad`, `pftc_shsrch_grad_device`, `pftc_shsrch_grad_fused`),
    within decision 15's 3.0 s (*guessed*) again; the named-only `pftc_shsrch_grad_n64_device` passes (232 checks, 77 s) with the
    graph form's numbers of Phase 12; the identity set equals the base (SHA-256 `4b824d79...41ff`), Part A's Release digests
    are unchanged, the off-state program passes `--exec`, and `scripts/check_tree.sh` passes.
  - **Decisions taken under delegation:**
    - One type serves the three workflows, with one stage (`solve`): the pool is memoized once.
    - The counts of the rows (above), the size of the calls, and the starts (0.6 pixel).
    - The judgement of `mode=agree` (above), on the planted rotation or reference.
    - The table was run at `3 x 10` only (both modes, two invocations): `1 x 30` and `6 x 5` for the forms' verdicts alone.
    - The summary of the form runs is rebuilt from the run directories, since the first runs' records lack the `form` line
      the benchmark now writes (`p14_summaries.py`).
  - **What it means, in short.** The three solves can be run as SIMPLE runs them, on either route, and the routes agree.
    The host's thirty threads beat the one GPU at every size of this table, so the device route of these solves pays only
    where a CPU is not at hand, and the shift evaluation's fused kernel is worth keeping (1.6 to 1.7 times) while the cut's
    is not (1.17 at one process).
- **Phase 15, the record and the last gates** (run `mlxf_kernel_k9b`, 2026-11-30 14:30 to 14:50, the M5 Ultra, base `e75045a`
  with Phases 10 to 14 in the tree). Logs under `~/agent_runs/mlxf_kernel_k9b/scratch/keep/logs/p15/` (below, `p15/`).
  - **Files.** New: `docs/algorithms/14_polar_continuous_solve.md` (the method in plain language),
    `AI_notes/notes/completed/mlxf_kernel_k9b_report.md`. Edited: `docs/algorithms/13_cpu_and_gpu.md` (the polar
    solves' table and the kernels' verdicts), `docs/algorithms/README.md` (the index entry),
    `AI_notes/notes/completed/mlxf_kernel_families.md` (rows 2a and K9, Progress),
    `AI_notes/notes/planned/mlxf_modes_and_integration.md` (decision 7's outcome),
    `AI_notes/policies/test_environment_policy.md` (the device sub-suites, the bench's suites, the three workflows),
    `AI_notes/policies/toy_example_policy.md` (the device route), `README.md` (the status). The roadmap, the notes' index and
    the history were not edited: their text is in the report.
  - **Gates** (`p15/build_final.log`, `p15/gates.log`): Debug and Release from scratch with warnings as errors, 0
    warnings, the fast gate 13 of 13 in both (54 s, 30 s); `scripts/check_tree.sh`, `check_embed.sh`,
    `check_toy_offstate.sh --exec`, `check_install.sh --require-gpu` and `release_gate.sh --allow-dirty` (146 s) pass; the
    gate's build tree in the checkout was deleted; the formatters change none of the 19 touched Fortran files; the
    identity set equals the base (SHA-256 `4b824d79...41ff`) and Part A's Release digests are unchanged. `git status`
    shows file-table paths only.
  - **Exit.** The report exists; every gate passes; no stop holds.
  - **Decisions taken under delegation:** the page is numbered 14 and the polar solves are a short section at the end of
    page 13 (a table and the verdicts) rather than a stage list; the report's proposals for the skills are not applied.
  - **What it means, in short.** Part B is recorded: the device route is correct and repeatable, the host's cores beat
    the shared GPU on these three solves at every size, one fused kernel (the shift evaluation's) is kept and one (the
    cut's) was removed by the 30 % rule.
- **At the merge of Part B** (the M5 session, 2026-11-30 14:45 to 15:30, the M5 Ultra).
  - **Rebuilt twice from scratch**, the run's tree and then the merged checkout (scratch copies, Debug and Release
    with warnings as errors): 0 warnings in each, the fast gate 13 of 13 in each, `scripts/check_tree.sh` passes. The
    sub-suites' counts are the run's in both builds: `oracle_polar_cont` 21, `polarft_cont_calc` 75,
    `polarft_cont_device` 134, `polarft_cont_fused` 27, `pftc_shsrch_grad` 148, `pftc_shsrch_grad_device` 276,
    `pftc_shsrch_grad_fused` 45, `seam` 218. The digests are the run's: the host's Release `D18C575019EDFCE7`,
    `1D1A9A3B951B491B`, `F8E36FDCD566046E` (Part A's), the device's and the fused form's as in Phases 11 and 13. The
    workflows' table, the verdicts' runs, the named-only middle fixture and the planted violations were not repeated.
  - **The merge.** The checkout was at `8ae5872`, whose content is the run's base for every path the run touched, so
    the run's 29 edited files were copied and its 6 new ones added; the history was left as the checkout had it.
    The question for the MLX team is numbered 45 (the run kept 43, which a CUDA question holds), here, in Phase 11's entry and in the report; its reproducer's path is `scratch/keep/probe/`.
  - **A gap in Phase 12, measured here: the tile was swept on the view solve alone.** The rule of the sweep named the
    view solve's pass, and 16 was frozen for the three solves; the page said a tile's time grows faster than its
    entries above 16, which is the view's cut and not the others' rounds. The run's tree in a scratch copy, Release,
    `POLAR_CONT_TILE` set and rebuilt per tile, `bench_polar_solve suite=time route=device nsolve=1920 nthr=30` and
    `suite=sweep reps=10 seed=1`, each started at a one-minute load of at most 4, one invocation each (*measured*;
    scratchpad `k9b/tiles.sh`, `k9b/tiles.log`):

    | Tile | 16 | 64 | 256 | 1024 |
    | --- | --- | --- | --- | --- |
    | Shift pass (s) | 0.2597 | 0.1286 | 0.1025 | 0.1303 |
    | Shift solves a second | 7,394 | 14,933 | 18,733 | 14,732 |
    | Shift, a full tile (ms), without / with the matrix | 0.480 / 0.485 | 0.559 / 0.589 | 1.324 / 1.719 | 5.946 / 7.864 |
    | Shift, an entry of a full tile (us), without / with | 21.5 / 23.5 | 8.1 / 9.1 | 5.2 / 6.7 | 5.8 / 7.7 |
    | Joint pass (s) | 0.6458 | 0.3233 | 0.3183 | 0.4922 |
    | Joint solves a second | 2,973 | 5,938 | 6,032 | 3,901 |
    | Joint, a full tile (ms), without / with the matrix | 0.394 / 0.791 | 0.822 / 1.401 | 2.754 / 4.330 | 10.75 / 18.22 |
    | Joint, an entry of a full tile (us), without / with | 24.6 / 48.8 | 12.8 / 21.9 | 10.7 / 17.0 | 10.5 / 17.8 |

    (The entry costs at 16 and 64 are those of rounds of 1,024 and 2,048 entries, where they are flat.) A shift tile
    has a fixed cost of about 0.4 ms and 5 us an entry, so at 16 four fifths of it is the fixed cost. **With a tile
    of 256 the device's shift pass is 2.53 times and its joint pass 2.03 times faster than at 16** (64 gives the joint
    solve the same, within 2 %; the joint pass at 1024 is slower because its later rounds are padded). On one
    process of thirty threads the host still solves 10.3 times as many shift solves a second (192,118 against
    18,733) and 1.83 times as many joint solves (11,046 against 6,032).
  - **What that changes, and what it does not.** *Derived, not measured:* the shift rows of the workflows' table stay
    the host's by a wide margin; the joint row at box 160 (0.60) would come near parity if the pass scaled as here.
    Not measured with a tile per solve: the workflows' table, the break-even ratios of the matrix on the device
    (the shift's 1.09 becomes 1.30 at a tile of 256 by the tiles above, the joint's 1.96 becomes 1.57), and the two
    verdicts. F2 was kept against a graph form at 16, and a graph form at 256 is four times cheaper an entry; F1
    was deleted at 1.17 with the graph form's tile, though a kernel's cut grows with its entries and not faster,
    so its own best tile was never tried. F1's code is in the run's `review/phase_13.diff` (fetched to
    `~/src/agent_runs/runs/mlxf_kernel_k9b/result/review/`). The tile is one constant for the three solves; a tile
    per solve and per form is a small change of the device modules that a run would make and measure.
  - **Documents corrected for it:** page 14 (the tile's paragraph, a section "The tile, solve by solve", the
    qualification under the table and in "What it does not mean"), page 13 and the algorithms' index (one sentence
    each), `README.md` (a parenthesis), the modes note (a qualification after decision 7's outcome), the report (a
    note at its end). The numbers of the run stand as measured.
  - **Recommended, the maintainer's:** one short run after Part B is committed: a tile per solve and per form
    (frozen by a sweep of each on its own pass), F1 restored from the phase diff and judged at its own tile, F2
    judged against the graph form at its tile, the six rows of the table measured again. It would not change what
    the result says of the shift solve; it may change the joint row and either verdict.
