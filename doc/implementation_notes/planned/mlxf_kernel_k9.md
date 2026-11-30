# K9: the polar continuous solve: sections cut on polar samples, and the shift, joint and view solves in lockstep (runs `mlxf_kernel_k9a` and `mlxf_kernel_k9b`, on the M5 Ultra)

Status, 2026-11-29: planned; ruled as recommended by Hans, 2026-11-29 ("Rule as recommended"), every decision of section 3, after his word
on the solvers that decision 19 answers. Drafted the same day on the ruling of decision 7 of
[the modes note](mlxf_modes_and_integration.md); committed in `afae8d1`; Hans's go of the same evening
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
12. **Recovery and the transaction.** The engine fed the oracle's terms ends within 1e-10 of the oracle's solve
    (*guessed*; K5 measured 6e-16 for the pose problem). Planted poses (shifts up to half the bound, a quarter
    cell of rotation, tilts up to half the tilt bound, noise-free): each route's solution within ceilings frozen
    on seed 1 (*guessed* before: 1e-3 pixels, 1e-3 cells, 1e-4 rad) and judged at four times (K5's ruling R3).
    The transaction's branches on handmade cases, exactly: a seed that cannot be improved returns the seed's
    bits; a solution on a bound is refused; a non-finite cost is refused; the disk. *Recommended.*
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
5. Planted poses are recovered by every route within decision 12; the transaction's branches are exact.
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

**Phase 15, the record and the last gates (box: 90 min).** A page of `doc/algorithms/` for the method (the polar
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
| `src/test/framework/mlxf_test_defs.f90` | the records of the solves and their batch, the entries, the frozen values, the bench's records, the workflows' rows | 1, 2, 3, 4, 5, 11, 13, 14 |
| `src/test/toys/cartft/mlxf_toy_lm_solver.f90` | only if the bounded problem needs a default the type lacks; the pose problem's behaviour unchanged | 1 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90` (new) | host: the bounded problem (Phase 1), type `pftc_shsrch_grad` (Phase 4), its lockstep batch (Phase 11) | 1, 4, 11 |
| `src/test/toys/cartft/mlxf_toy_cartft_calc.f90`, `mlxf_toy_cartft_calc_mlx.f90` | `gather_ref`, `gather_ref_batch` | 2, 11 |
| `src/test/toys/cartft/mlxf_toy_cartft_workspace.f90`, `mlxf_toy_cartft_workspace_fused.f90` | the batched cut on the bank; F1 | 11, 13 |
| `src/test/toys/polar/mlxf_toy_polarft_cont_calc.f90` (new) | host: type `polarft_cont_calc` | 2, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_cont_calc_mlx.f90` (new) | glue | 11 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90` | the interfaces of the six evaluators and of their batched additions | 3, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_grad.f90` (new) | host submodule: the six evaluators | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_core.f90`, `mlxf_toy_polarft_memo.f90`, `mlxf_toy_polarft_memo_mlx.f90`, `mlxf_toy_polarft_core_mlx.f90` | the per-thread buffers of the evaluators; the request that keeps the rings and the particles' terms on the device | 3, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lifecycle.f90` | the resident rings and terms; the interfaces of the batched evaluations | 11, 13 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_grad.f90` (new) | device submodule: the batched evaluations; F2 | 11, 13 |
| `src/test/toys/polar/mlxf_polar_cont_fixture.f90` (new) | test support: the fixtures of decision 10 through the oracle's public interface | 1, 2, 3, 4, 11 |
| `src/test/toys/polar/mlxf_toy_polarft_cont_calc_tester.f90` (new) | sub-suite `polarft_cont_calc` | 2, 3, 11, 13 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad_tester.f90` (new) | sub-suites `pftc_shsrch_grad` and `pftc_shsrch_grad_n64` | 4, 11, 13 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | the new cycles and refusals | 4, 11 |
| `src/test/toys/polar/mlxf_toy_*.f90`, `src/test/toys/cartft/mlxf_toy_*.f90` (new, decision 18) | submodules past the size rule | 2, 3, 4, 11, 13 |
| `src/test/framework/mlxf_test_registry.f90` | the sub-suites' rows, the named-only name, the bench's name | 1, 2, 4, 5, 12 |
| `src/test/bench/mlxf_bench_polar_solve.f90` (new) | `bench_polar_solve` | 5, 12, 13 |
| `src/test/bench/mlxf_bench_workflow.f90` | the three workflows' names and types | 14 |
| `src/test/bench/mlxf_bench_workflow_solve.f90` (new) | the three workflows' drivers | 14 |
| `src/test/bench/bench.inf`, `src/test/toys/polar/polar.inf`, `src/test/toys/cartft/cartft.inf` | the folders' descriptions | 2, 4, 5, 12, 14 |
| `doc/code_base_map.md` | regenerated in each phase that adds a Fortran file or edits a folder's description | 1, 2, 3, 4, 5, 11, 12, 13, 14 |
| `test/offstate/CMakeLists.txt`, `test/offstate/mlxf_offstate_exec.f90`, `test/offstate/offstate.inf` | the new host files and checks | 4, 11 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` | the new lines; the header's second commit | 2, 3, 4, 11, 13 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | the three workflows' names where the scripts list them | 14 |
| `doc/algorithms/` (a new page, its index, `13_cpu_and_gpu.md`) | the method and its numbers | 15 |
| `doc/implementation_notes/completed/mlxf_kernel_families.md` | the family's rows | 5, 15 |
| `doc/implementation_notes/planned/mlxf_modes_and_integration.md` | decision 7's outcome | 5, 15 |
| `doc/implementation_notes/planned/mlxf_roadmap.md`, `doc/implementation_notes/README.md` | rank 2m's row; the index | 5, 15 |
| `doc/policies/test_environment_policy.md`, `doc/policies/toy_example_policy.md` | the sub-suites, the bench, the workflows; the toys' list | 5, 15 |
| `README.md` | the status | 15 |
| `doc/history/2026-11.md`, or `doc/history/2026-12.md` if a run ends in December | the entries | 5, 15 |
| `doc/collaboration/apple_questions.md` | if a question arises | 10, 11, 12, 13 |
| `doc/implementation_notes/planned/mlxf_kernel_k9.md` | this note: Progress, the hold's rulings, decision 18's rows | 0, 1, 2, 3, 4, 5, 10, 11, 12, 13, 14, 15 |
| `doc/implementation_notes/completed/mlxf_kernel_k9a_report.md`, `mlxf_kernel_k9b_report.md` (new) | the reports | 5, 15 |

Not in the table and not to be touched: everything under `src/core/` and `src/defs/`; `scripts/run_parts.sh`;
`test/CMakeLists.txt`; the existing oracles; the projector and reconstructor toys; SIMPLE.

## 9. The queue

One run holds the M5 at a time. Part A needs the machine quiet only in Phase 5; Part B's Phases 12 and 14 need it
quiet throughout. The plan shares `mlxf_test_defs.f90`, the registry, the launcher scripts, the index, the
roadmap and the history with rank 2l ([the 2D sizes of `match`](../completed/mlxf_match2d_preset.md)) and with Part B of the
[hybrid batch](mlxf_hybrid_workflow_batch.md); whichever runs later starts from the commit that holds the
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

(one entry per phase, written by the run: date, machine, base, `uptime` before each timed step, files changed,
each exit item and how it was met, log paths, the frozen numbers, the planted violations and the check each
failed)
