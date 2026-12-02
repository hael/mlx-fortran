# The toys catch up with SIMPLE (run `mlxf_catchup` on the M5 Ultra)

Status, 2026-12-01: drafted on the maintainer's word ("Yes, draft both", on the recommendations put to him that
day) and **ruled by him the same day ("Rule as recommended"): every decision of section 3 stands as written.**
Not launched. **Amended the same day on his word ("M5, first"; decision 31):** dell2 goes to another plan of
his, so the catch-up is one run on the M5 Ultra, ahead of the user aids. Part A (Phases 0 to 5, the host routes)
and Part B (Phases 10 to 17, the device forms, the timings and the pin) keep their names and their phase numbers,
and Part B's phases start from the tree Phase 5 leaves.

Base: the commit that holds this plan, a descendant of `36e828d`; every premise below was read at `36e828d`.
SIMPLE was read at `5cab4f524` (its master on 2026-12-01) and at the mirror's pins `28c753993` and `211c6a24d`,
through `git show`, `git log` and `git diff` only: SIMPLE is never edited. Supersedes: crossings 2 and 9 of
[the two repositories' note](mlxf_simple_crossings.md) as the description of the catch-up (both understate it).
Depends on: K9 Part C committed (validated: yes, `f9843fb`); for Phase 16 alone, the maintainer's own check of
SIMPLE's `612a93509` (validated: no). The [hybrid batch](mlxf_hybrid_workflow_batch.md), Part B, launches after
this plan's Part B is read and committed (its decisions 29 to 37).

## 1. Why

The mirror ledger says the toys were read from SIMPLE `28c753993` (2026-11-26; the continuous solve's modules from
`211c6a24d`). Since then SIMPLE changed 16 of the files the ledger names, in 11 commits (*read*, the table of
section 2). Seven of the changes are in code the toys carry, and they reach every stage of the connected benchmark
that the hybrid batch runs next: matching, pose refinement, insertion and the PCG. Several are the toys' own
device policy taken into SIMPLE's CPU code (float32 terms with partial sums added in double, compensated sums, the
batch insertion), so the toys' host routes are now the older form. A CPU route that is weaker than SIMPLE's makes
every "GPU against CPU" number of [page 13](../../algorithms/13_cpu_and_gpu.md) too kind to the GPU by an amount
nobody has measured, and integration is designed on toys that look like SIMPLE (the toy policy). The connected
benchmark would otherwise be built on four stale forms and measured twice.

## 2. Contract

1. **The library does not change.** No file under `src/core`, `src/defs` or `build/gen`; no public name of `mlxf`.
2. **A toy takes SIMPLE's form or declares the difference.** Every member the ledger calls mirrored has SIMPLE's
   name and dummy list at `5cab4f524`, or a comment of the ledger says what stays different and why. After Part B
   the ledger's header names one commit.
3. **No calibration is loosened to pass.** A frozen number moves only by decision 9's rule, with its old value,
   its new value and the measurement in Progress.
4. **The oracles do not change,** except where SIMPLE changed the rule a solve stops by (decision 23): an oracle
   is the independent double-precision reference, and a toy that takes a new summation order is judged by the same
   oracle as before.
5. **The identities the toys have are kept:** the host batch insertion gives the bytes of the plane by plane loop
   at every team; the device pull gives the host route's bytes; a solve's result does not depend on its batch,
   tile or team where it does not today. An item that would break one is a stop.
6. **Off state.** The project without MLX (`test/offstate/`) builds and runs, and its table equals the host
   backend's byte for byte. No host file gains an MLX name.
7. **The toy's CPU route claims nothing of SIMPLE's speed** (Hans, 2026-11-28). Timings are the toys' own, on the
   M5, reported and not gated.

### What the check found (2026-12-01, at `36e828d` and SIMPLE `5cab4f524`)

Read by this session and four read-only readers; a line marked *verified* was read twice. Phase 0 and Phase 10
repeat the check for every routine their part edits, and a premise the code contradicts is a stop.

| SIMPLE file | Commits | What changed in code a toy carries | Toy | Kind |
| --- | --- | --- | --- | --- |
| `volume/simple_reconstructor.f90`, `search/simple_matcher_3Drec.f90` | `7c54d3599`, `d416d2898`, `5cab4f524` | `insert_planes_batch(self, se, os, fpls, ws, nslabs, axis)` with its private worker `insert_planes_slabs`; `update_state_half_rec` calls it through a `plane_batch` (*verified*: the constants `REC_SLABS_PER_THR = 2`, `REC_SLAB_MAX_LOAD = 1.5`, `REC_SLAB_MIN_THR = 2`) | `recon/mlxf_toy_reconstructor.f90` (`insert_planes_batch(self, se, os, fpls)`, an `addition` of the ledger; `REC_SLAB_THICK = 8`, `REC_SLAB_MIN_THR = 3`, the last index always) | identical bytes, another partition |
| `volume/simple_reconstructor_pcg.f90`, `opt/simple_pcg_solver.f90` | `df7810e2f` | `dot_real_volume`: float32 products summed per line of dimension 1, the lines added in double; `solve_accum` gains `mres_at_exit`; vector updates and operators threaded | `recon/mlxf_toy_reconstructor_pcg.f90` (host dot sums in double; no `mres_at_exit`; the engine already leaves the exit's preconditioner out) | result-changing (the dot), structural (the rest) |
| `volume/simple_reconstructor_pcg.f90`, `volume/simple_pcg_lattice.f90` | `d1354c82f` | `accumulate_batch(self, y_batch, nb, ifrom, nranges, ranges_used, index_used)` with the batch walk (`accumulate_walk`, `range_layout`, `walk_range`), the wider margin of `row_k_interval` | none: the toy takes summed accumulators through its addition `set_raw_accum` (*verified*) | new mirrored members |
| the same, at the pin already | (before `28c753993`) | `update_lambda_from_density` and `finalize_density_accum` sum the shells in per-thread partial sums reduced in thread order (*verified*) | the toy's two traversals are serial, in the order `m, k, h` (*verified*) | undeclared difference |
| `pftc/simple_polarft_corr.f90` | `df7810e2f` | `euclid_dists_from_crvec` in float32 with the norm's reciprocal rounded once | `polar/mlxf_toy_polarft_block.f90` (host rows) | result-changing, last bits |
| `probabilistic/simple_eul_prob_tab_utils.f90`, `utils/math/simple_math.f90` | `df7810e2f`, `fbd0050ed`, `54ce3e098` | `draw_posterior_row`: float32 weights by `exp_neg_array`, compensated sum and prefix, a float32 variate | `polar/mlxf_toy_polarft_block.f90` (host draw; the device tail has this policy already) | result-changing, host draws |
| `pftc/simple_polarft_shiftmap.f90` | `df7810e2f`, `54ce3e098` | `shiftmap_draw`: the shared energy removed before float32 rounding, a two-pass maximum, centred moments, compensated sums | `polar/mlxf_toy_polarft_workspace_mapreduce.f90` (three device graphs, an uncentred float32 variance) | result-changing, device |
| `cftc/simple_cartft_calc.f90` | `df7810e2f`, `0d09faf75` | `pose_normal_terms`: float32 kernels, the Euclidean sums as float32 partials per 64 pixels, the correlation in residual form (1 - cc = \|m - x\|²/2) with its own 27 sums | `cartft/mlxf_toy_cartft_calc.f90` (`host_sums`), `mlxf_toy_cartft_workspace.f90`, `mlxf_toy_cartft_workspace_fused.f90` | result-changing, host and device |
| `cftc/simple_cartft_pose_opt.f90`, `defs/simple_defs_cartft.f90` | `289afa538` | both solves stop at `CARTFT_LM_RELATIVE_TOL = 3e-5` of the objective (*verified*); the engine's default stays 1e-6 | `cartft/mlxf_toy_cartft_pose_opt.f90` (1e-6 from `mlxf_test_defs`) | result-changing, the stops |
| `pftc/simple_pftc_shsrch_grad.f90` | `fbd0050ed` | `minimize_joint`: a solution at the disk's rim or beyond is valid and not improved (`shift_pinned_at_disk`), where it was invalid | `polar/mlxf_toy_pftc_shsrch_grad.f90` (invalid; its tester asserts it) | behaviour |
| `interp/simple_cartesian_fourier.f90` | `612a93509` | the B-spline gather subtracts the centre coefficient before the weighted sums; its subject says "Hans to double check" | `cartft/mlxf_toy_cartft_calc.f90`, the workspace, four kernel sources, the polar cut | result-changing; Phase 16 only |

Unchanged since the pins (empty diffs): `simple_polarft_calc` and its submodules, `simple_polarft_cont_calc`,
`simple_polar_shiftmap`, `simple_projector`, `simple_projector_pft_batch`, `simple_image`, `simple_image_fft`,
`simple_lm_solver`, `simple_linalg`, `simple_opt_lm`, `simple_type_defs`, the greedy and `shc` strategies,
`simple_strategy3D_utils`, `simple_cartft_pose_opt_system`. Changed in code the toys trim, so that only the pin
moves: `simple_eul_prob_tab` and `_neigh` (the disk's radius and readout), `simple_strategy3D_srch` and `_matcher`
(continuous refinement), `simple_rnd` (`unset_run_seed`), `PCG_WEIGHT_THRESHOLD`, the threading of the PCG
engine's vector updates and of the operators, `begin_reduction`, the benchmark timers of `5cab4f524`.

Other facts the plan rests on:

- **The fused multiply-adds.** The toy's insertion pins every `a b + c` with `ieee_fma`; SIMPLE writes plain
  expressions and leaves fusion to the compiler (its plan `batch_threaded_plane_insertion.md`, code check 5). The
  device pull reproduces the toy's host bytes because of the pinned form.
- **Where the pull is held to the host route.** The insertion tester prints the count of differing voxels as
  "reported, not judged"; the assertion is in the workflow's `mode=agree` (`insert_agree`), which reaches slabs
  only when `nthr` is given.
- **SIMPLE's load rule at the tester's sizes.** By arithmetic for uniformly drawn orientations (*derived*, not
  run), a batch at box 16 takes slabs at teams 2 to 4 and the loop at teams 10 and 30. The tester's teams
  (`SLAB_TEAMS`: 1, 2, 3, 10, 30) would then exercise slabs at two of five.
- **The frozen numbers a changed sum can touch** are constants of `src/test/framework/mlxf_test_defs.f90`:
  `RECON_PCG_TOLERANCES` (dot, iterate, residual history, step; the host route's error is exactly zero today),
  `POLAR_ROW_FACTOR` times the CPU device's row calibrations, `POLAR_MAP_CAP_VAR` and `_LOG`, `CARTFT_OBJ_ERR`,
  `_GRAD_ERR`, `_MAT_ERR`, `_PRED_ERR`, `CARTFT_CEIL_REC_CC`, `CARTFT_REC_ROT`, `_SHIFT`, the `CARTFT_NOISY_`
  pair, `POLAR_CONT_SECT_ERR` and `_TERM_ERR` with their device forms. No digest is frozen: digests are printed
  and compared between invocations.
- **The M5** holds SIMPLE at `5cab4f524` with both pins in its history (`~/src/SIMPLE`, the maintainer's
  checkout, whose working files may differ from any commit): the run reads it by commit with `git show`,
  `git log` and `git diff`, as this session did, and never from its working files. dell2 has a CUDA compiler
  and the M5 has none (decision 24).

### The queue

- The M5 runs this plan first (decision 31), and nothing else of this repository runs on a machine beside it.
- `mlxf_user_aids` and then `mlxf_safeguards` follow on the M5, each from the commit that holds the result
  before it. The user aids' Phase 5 rewrites calls of `mlx_slice` under `src/test`, in files this plan edits
  too: its Phase 0 reads the calls again at its base. `scripts/check_rules.py` and
  `src/test/framework/mlxf_test_registry.f90` are the user aids' to change, and decision 12 keeps Part A out of
  them, so that plan's premises hold at its new base.
- The hybrid batch's Part B edits the reconstruction toys and the workflow bench after this plan, in the place
  its decision 29 gives it unless the maintainer moves it up.

## 3. Decisions and rulings

Numbered, never renumbered. Decisions 1 to 30 were ruled by Hans on 2026-12-01 ("Rule as recommended"), as
written here; "as recommended" on a decision marks one that had an alternative put beside it. Decision 31, of
the same day, moves the work to one machine and says what it changes in decisions 2, 7, 10, 11 and 24, whose
text is kept as it was ruled.

**Scope and order**

1. (Hans, 2026-12-01, on the recommendation: "Yes, draft both") **The catch-up comes before the hybrid batch's
   Part B.** Otherwise the connected benchmark times host routes SIMPLE no longer has.
2. (as recommended) **Every item the toys carry, to one commit:** the rows of section 2's table, the pin at
   `5cab4f524`, in two runs: the host routes on dell2, the device forms on the M5. Alternative: the reconstructor
   and the PCG only, which leaves matching and pose refinement on the old forms.
3. (as recommended) **The gather's change `612a93509` is taken only after the maintainer's own check of it in
   SIMPLE.** Phase 16 is in Part B's list of phases only if `rulings.md` holds his confirmation at launch. Without
   it the ledger records the difference with its reason, and the pin still moves.
4. (as recommended) **A calibration moves only by decision 9,** and the hybrid batch captures its ledger again at
   its new base.
5. (as recommended) **The PCG's density statistics stay serial in the toy, as a declared difference.** SIMPLE's
   per-thread partial sums make the bytes depend on the team; the toy's order does not. The hybrid plan's
   decision 2 (an order-preserving assembly) stands, and what it builds is offered to SIMPLE as a lift.
   Alternative: mirror SIMPLE's sums, give up the team identity of `end_accum`, and drop the statistics from the
   hybrid plan's Phase 1.
6. (as recommended) **The padded-lattice entry of the hybrid plan's decision 21 is built here, as the mirror of
   `reconstructor_pcg%accumulate_batch` on the PCG toy,** and not as a second entry of the gridding toy. It is
   what SIMPLE has, it needs no GPU, and the connected benchmark then calls a mirrored member.
7. **Part A's phases run 0 to 5 and Part B's 10 to 17,** each run from the commit that holds the previous
   verified result. Part B's Phase 16 is conditional (decision 3).
8. **What only moves the pin is listed, not built:** the trimmed and byte-neutral changes of section 2. Threading
   SIMPLE added to code whose toy form is a whole-array expression is not copied.

**Numbers**

9. **How a frozen number moves.** After an item's last edit, every calibration it can touch is measured as its
   line of `doc/policies/test_environment_policy.md` says (seed 1, the devices named there). A value the new form
   meets stays as it is, even where the new form is far inside it. A value the new form misses is calibrated
   again by that line's own rule, frozen before seeds 2 and 3 are run, and written into Progress with the old
   value, the new one and the measured error. A new value more than 4 times the old (*chosen*, the factor the
   policy already allows seeds 2 and 3) is a stop: that is a defect to diagnose, not a calibration.
10. **Before and after, on the same seeds.** Phase 0 and Phase 10 record, for every constant of section 2's list,
    the measured error on seeds 1 to 3 on each device the constant is judged on. Each later phase reports the same
    table after its edit.
11. **Timings are measured on the M5 only, in brackets.** Phase 10 builds two Release executables, one at the
    commit before Part A and one at Part B's base, and Phase 17 a third at the end; a comparison is base,
    candidate, base in one window, and a bracket whose two base invocations differ by more than 5 % judges
    nothing (the hybrid plan's decision 23). dell2's times are recorded with `uptime` and compared with nothing.

**Part A: the host routes**

12. **No new tester file, sub-suite or rule in Part A;** its tests enter the existing testers of the files it
    edits. A new host file gets its lines in both ledgers and in the off-state project.
13. **The gridding reconstructor's batch entry takes SIMPLE's dummy list:** `insert_planes_batch(self, se, os,
    fpls, ws, nslabs, axis)`, the weights in `ws` and no longer read from `os(i)%w` by this entry, `nslabs` and
    `axis` optional outputs that are 0 where the loop ran. The ledger's line becomes a mirrored one, which is what
    exempts its seven dummies from rule `arity`.
14. **The slab rule is SIMPLE's,** with its constants in `mlxf_test_defs` under SIMPLE's names:
    `REC_SLABS_PER_THR = 2`, `REC_SLAB_MAX_LOAD = 1.5`, `REC_SLAB_MIN_THR = 2`; `REC_SLAB_THICK` is deleted. The
    slab count is `max(1, min(n/3, REC_SLABS_PER_THR * nthr))` of equal thickness; the axis is 2 or 3 by SIMPLE's
    load estimate from the planes' normals, 3 on a tie; the loop runs under `REC_SLAB_MIN_THR` threads and where
    the estimate exceeds `REC_SLAB_MAX_LOAD`.
15. **What stays the toy's, declared in the ledger:** every `a b + c` pinned with `ieee_fma` and the toy's own
    apodization (the pull's identity rests on them); the team from `self%nthr` with `num_threads`; a refusal with a
    message where SIMPLE stops; the toy's `sym` and `ori` records. `plane_batch` is not mirrored: the toy has no
    extra poses and no pooled planes, and its `update_state_half_rec` keeps its trimmed dummy list.
16. **The worker is public and listed,** `insert_planes_slabs`, with SIMPLE's layout arguments carried in one
    record so that it keeps to five dummies: the tester forces axes and layouts through it, as SIMPLE's tester
    does through its submodule. Alternative: a private worker tested through the entry alone, which cannot force
    an axis.
17. **The tests of the entry are SIMPLE's cases at the toy's sizes:** bytes against the plane by plane loop at
    one thread for the worker forced on axes 2 and 3 with 1, 2, `max(3, n/6)`, `n/3` and `n` slabs and two unequal
    layouts; a reversed batch differs; through the entry at teams 1, 2, 3, 4, 10 and 30, with `nslabs` and `axis`
    asserted (0 at team 1; `min(n/3, 2 * team)` where slabs run); near-top views give axis 2, side views axis 3,
    and a batch the rule cannot balance gives 0. Where SIMPLE's load rule sends a team of the tester to the loop at
    box 16, a batch of side views at that team runs slabs, so every team of `SLAB_TEAMS` meets both branches.
18. **The PCG's host dot product is SIMPLE's:** float32 products summed along dimension 1, the line sums added in
    double in line order. The ledger's comment is corrected (the toy has a host route since rank 2k's Phase 0).
19. **`mres_at_exit` is a declared trim:** the toy's engine tracks no preconditioned residual and already exits
    without that application, which is SIMPLE's `mres_at_exit = .false.`. `solve_accum` keeps its dummy list.
20. **The PCG toy accumulates.** New mirrored members on the host route: `begin_accum`, `prep_particles`,
    `accumulate_batch` with its two forms (the particle by particle loop at `nranges = 0` and the batch walk, with
    `accumulate_walk`, `range_layout` and `walk_range` as SIMPLE has them and `row_k_interval`'s margin). They go
    into a submodule of their own beside the class. What the toy trims is declared: the planes arrive prepared
    (the transfer times the particle, and the squared transfer, in the toy's `fplane_type`) instead of SIMPLE's
    `y_batch` with `build_transfer`; no noise spectrum, no raw-accumulator files, no symmetry beyond the toy's
    `sym` record. `set_raw_accum` stays, for the tests that hand over oracle accumulators.
21. **The accumulation is judged three ways:** plane by plane against the double-precision lattice oracle
    (`oracle_recon_lattice`) at N = 8, 16 and 32, within the bound the PCG's accumulators already have in
    `RECON_PCG_TOLERANCES` (a missing bound is measured at N = 8, written into Progress with its margin and frozen
    before N = 16 is run); the walk's bytes against the loop's at teams 1, 2, 4 and 16 and at forced ranges, as
    SIMPLE's tester does; and one accumulated half carried through `end_accum` and a solve of 2 and of 5
    iterations, within the tolerances the solve has today. It is a host route only: on the device backend the
    entry is refused with its reason.
22. **The polar host rows take SIMPLE's arithmetic:** `euclid_dists_from_crvec` in float32 with the reciprocal
    rounded once, and `draw_posterior_row` with float32 weights from `exp_neg_array`, compensated sums and a
    float32 variate. `exp_neg_array`, `sum_compensated` and `cumsum_compensated` enter as mirrored procedures of
    the toy's host module that needs them.

**Part B: the device forms**

23. **Both continuous Cartesian solves stop at `CARTFT_LM_RELATIVE_TOL = 3e-5`,** a constant of `mlxf_test_defs`
    under SIMPLE's name, set where SIMPLE sets it; the engine's default stays. The oracle's own solve takes the
    same two stops, which is the one change to an oracle this plan makes: a rule a solve stops by is part of what
    is mirrored.
24. **The correlation objective of the Cartesian calculator is SIMPLE's residual form** on the host, in the graph
    and in the fused kernel, and the Euclidean route's host sums are float32 partials per 64 pixels. The Metal
    source and the CUDA source of the kernel change together; the CUDA source is written here and compiled on
    dell2 by the controller at the read, since the M5 has no CUDA compiler.
25. **A kept fused form is timed against its graph form again** after its objective changed, at its own tile, at
    one process and at three. A ratio below 1.30 is reported for the maintainer; nothing is deleted in this run.
26. **The shift maps' reduction is SIMPLE's `shiftmap_draw`** in the three device graphs: the shared energy
    removed before rounding, a two-pass maximum, centred moments, compensated sums.
27. **A joint shift solve that ends at the disk's rim is valid and not improved,** as `fbd0050ed` has it; the
    tester's assertion of an invalid solve becomes the assertion of this.
28. **The pull is held to the host route in the insertion tester,** at a size and team where the entry reports
    slabs: 0 words differ, and a planted difference of one word is shown to fail it. This is the hybrid plan's
    decision 28, carried out here because Part A changes where slabs run.
29. **The header of the ledger names one commit,** `5cab4f524`, and the lines of the continuous solve lose their
    second pin. Every difference this plan declares has its comment there.
30. **The pages take the new forms and the new numbers together** in Phase 17: pages 7, 8, 9, 11, 12, 13 and 14 of
    `doc/algorithms/` where they describe a changed sum, the slab rule or a stop, and the rows of page 13 for the
    workflows whose timed stages hold changed code (`match`, `pose`, `insert`, `pcg`) at three processes of ten
    threads and at one process, as the page's rows were made. `reproject` and the three polar solves are not
    timed again unless Phase 16 ran. The dated records under `benchmarks/` are history and are not edited.

**The machine (amendment of 2026-12-01)**

31. (Hans, 2026-12-01, on the recommendation: "M5, first") **Both parts run on the M5 Ultra, as one run
    (`mlxf_catchup`), before `mlxf_user_aids` and `mlxf_safeguards`.** dell2 goes to another plan of his, and the
    dell fails float-sensitive assertions the other machines pass. What this changes in the decisions above, and
    nothing else of them:
    - *Decision 2:* one run on the M5 instead of two runs on two machines; the scope is as written.
    - *Decision 7:* the phase numbers stand (0 to 5, then 10 to 17, with 16 by decision 3). Phase 10 starts from
      the tree Phase 5 leaves, and the commit between the parts falls away: the controller reads the whole
      result once, at the run's end.
    - *Decision 10:* Phase 0 records its table on the host route, the CPU device and the GPU where a constant
      is judged there, and Phase 10 for every constant of section 2, as written.
    - *Decision 11:* Phase 0 keeps the base's Release executable, Phase 10 builds one from the tree Phase 5
      leaves and runs the first bracket with the two, and Phase 17 builds the third. No time of another machine
      is recorded.
    - *Decision 12* stands as written, for the reason the queue now gives.
    - *Decision 24:* the CUDA source is still written here and compiled at the read, on dell2 once its project
      is read or on another machine with a CUDA compiler that the maintainer names; until then the report says
      that it has not been compiled.
    - *The common gate* is the M5's from Phase 0 on: 13 of 13 with the GPU, on both devices.
    - *One report,* at Phase 17; Phase 5 writes Part A's record into Progress.

**Defaults taken without a question:** the name of the run, of the new submodule
(`mlxf_toy_reconstructor_pcg_accum`) and of the layout record; the teams of decisions 17 and 21; the time boxes.

## 4. Not in this plan

- Any file under `src/core`, `src/defs`, `build/gen`; any public name; any rule of `scripts/check_rules.py`.
- SIMPLE: nothing is edited there, and no speed of SIMPLE's is measured or claimed.
- `plane_batch`, extra poses, pooled planes, raw-accumulator files, the noise spectrum, `build_transfer`.
- The hybrid chain, its driver, `suite=hybrid`, the planner's key `plan=`: the hybrid plan's.
- A device form of the PCG's accumulation, or a pull for the padded lattice (a second code path, proposed after
  the hybrid batch's Part B under the 1.30 rule).
- New oracles, and any change to an oracle's formula. A tolerance changed otherwise than by decision 9.
- Deleting a fused kernel; a tile's value; the Blackwell record.
- The roadmap, the notes' index, the history and the crossings ledger: their text goes into the reports.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts on both devices; decision 10's table; the identity cases twice |
| 1 | identical (bytes of the plane by plane loop) | decision 17's cases; the reconstructor's host table byte for byte the base's |
| 2 | result-changing within frozen numbers; ledger | the four PCG host errors inside `RECON_PCG_TOLERANCES`; team identity; decision 9 |
| 3 | new mirrored members, host only | decision 21's three judgments; every count of the PCG suites not lower |
| 4 | result-changing within frozen numbers | the host rows inside `POLAR_ROW_FACTOR` times the calibrations; decision 9 |
| 5 | documents; the last gates of Part A | the common gate; the off-state project; Part A's record in Progress |
| 10 | measurement; no tree change but Progress | decision 10's table for every constant; decision 11's first bracket |
| 11 | tests-only | decision 28 with its plant; the PCG's and the insertion's `mode=agree` |
| 12 | result-changing, host and device | the Cartesian calculator's suites on both devices and the fused form; decision 9 |
| 13 | result-changing, the stops | the recovery suites; decision 9 |
| 14 | result-changing, device | the shift-map suites on both devices; decision 9 |
| 15 | behaviour | the solver's suites on both devices; bit repeatability over rounds, tiles, batches and teams as today |
| 16 | result-changing, host and device (conditional) | every suite of a toy that gathers; decision 9 |
| 17 | documents, timings, the pin | the release gates; decision 25; the report |

**The common gate,** at every phase's end that changed code: Debug and Release from scratch with warnings as errors
and no warning; the fast gate 13 of 13 in both, with the GPU; `scripts/check_tree.sh`;
`scripts/restyle_fortran.py` and `scripts/format_use_blocks.py` on every Fortran file touched;
`scripts/check_toy_offstate.sh --exec`. A test run outside CTest has `MLX_ENABLE_TF32=0`. Phase 17 adds
`scripts/check_embed.sh`, `scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. **The entry (Phase 1).** Decision 17's cases pass in both builds; the host table of `suite=reconstructor_host`
   and the off-state table are byte for byte the base's; the ledger's line is mirrored and rule `mirror` passes.
2. **The PCG's sums (Phase 2).** The host route's dot, iterate, residual history and step are inside their frozen
   values on seeds 1 to 3; the host solve is the same at teams 1 and 4; the three ledger changes are in.
3. **The accumulation (Phase 3).** Decision 21: the oracle at N = 8, 16 and 32; the walk's bytes equal the loop's
   at four teams and at forced ranges; the carried solve inside today's tolerances at 2 and 5 iterations; the
   device backend refuses with its reason.
4. **The polar rows (Phase 4).** The host rows and the host draw are inside their gates on seeds 1 to 3, and the
   dense route's bit identities between the host and the CPU device hold where they hold on the base (Phase 0
   lists which do; one that the new arithmetic cannot keep is a stop).
5. **The pull and the agreement modes (Phases 10 and 11).** Decision 10's table holds every constant on both
   devices and the fused forms; the pull's bytes are the host route's through slabs; `mode=agree` passes for
   `insert` and `pcg` at `nthr=10`.
6. **The device forms (Phases 12 to 16).** Each item's suites pass on the CPU device and the GPU, the fused forms
   on the GPU; every calibration is met or moved by decision 9; the solves' repeatability gates are unchanged.
7. **The pin (Phase 17).** The ledger names `5cab4f524` once; `rg` finds neither `28c753993` nor `211c6a24d` in
   `scripts/toy_mirror.txt`, and `REC_SLAB_THICK` nowhere under `src`, `scripts` or `doc/algorithms`.

**Planted violations,** each shown to fail its named check and removed: a slab that adds a voxel it does not own
(decision 17's bytes); `nslabs` reported for a batch the loop took; a dot product that sums the lines in another
order (acceptance 2's team identity or its error, whichever catches it: say which); a range of the walk that skips
its wrapping windows (decision 21's bytes); one word of the pull changed (decision 28); a rim solution reported
invalid (decision 27).

**Reported, not gated:** every time; decision 25's ratios; decision 10's tables; what SIMPLE's load rule does at
the workflows' sizes (which batches take slabs, on which axis). **Reserved for the maintainer:** the check of
`612a93509`; whether a fused form under 1.30 is deleted; any calibration decision 9 stops on; the lift of an
order-preserving assembly to SIMPLE.

## 7. Common rules and stop conditions

- No file outside the table. A file the phase's own scope needs gets its row first, with the reason in Progress.
- No seed, fixture or count changed to pass. Git is read-only: nothing is committed or pushed.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.
- Every number carries its origin (*measured*, *derived*, *exact*, *read*, *chosen*).
- One heavy job of the run at a time; nothing else of the run's runs while a bracket is timed.

**Stops** (what was found, its smallest case, the options and a recommendation):

- a premise of section 2 that the code contradicts, in either repository;
- an identity of contract 5 that an item cannot keep;
- a calibration that would have to move by more than decision 9 allows, or an oracle's formula that would have to
  change;
- SIMPLE's form of a member that the toy cannot take without a member this plan trims (decision 15 and 20 list
  the trims; a further one is a stop, not a default);
- a file under `src/core` or a rule that would have to change;
- for Part B: a phase of Part A whose exit is not in Progress, or another open run on the M5.

No ruling may waive: zero warnings in both builds, the off-state check, the pull's identity, the plane by plane
loop's bytes, and the measurement of decision 10 before a calibration moves.

## 8. Phases

Time boxes are *guessed*; a box that is reached is written into Progress with what is left, and the run stops for
a ruling if what is left needs more than half the box again.

### Phase 0: the base (box: 2 h)

Build Debug and Release, run the common gate, and record the base's counts on both devices. Keep the Release
executable for decision 11's brackets. Re-read section 2's table against SIMPLE at `5cab4f524` for the rows
Part A edits. Record decision 10's table for the PCG's and the polar rows' constants, and which bit identities
between the host route and the CPU device hold today. Run the identity cases twice.

Exit: the gate's result on the base, the table and the list of identities are in Progress; the base's
executable is kept; no premise failed.

### Phase 1: the gridding reconstructor's batch entry (box: 4 h)

Decisions 13 to 17: the entry, the worker and its record, the constants, the caller in `update_state_half_rec`,
the two bench callers, the tests, the ledger's lines, the policy's paragraph.

Exit: acceptance 1 and its two plants.

### Phase 2: the PCG's host sums and the ledger (box: 2 h)

Decisions 18, 19 and 5: the dot product, the two declared lines, the corrected comment.

Exit: acceptance 2 and its plant.

### Phase 3: the PCG toy accumulates (box: 8 h)

Decisions 20 and 21: the submodule, its lines in both ledgers and in the off-state project, the tests.

Exit: acceptance 3 and its plant.

### Phase 4: the polar host rows (box: 3 h)

Decision 22.

Exit: acceptance 4.

### Phase 5: Part A's record (box: 2 h)

The toy policy and `doc/policies/test_environment_policy.md` describe the new host forms (the descriptions only:
the pages of `doc/algorithms/` and their numbers are Phase 17's). The code map is regenerated. Progress takes
Part A's record: what changed, every number moved by decision 9, and the sentences of the pages that Phase 17
must change, by page and line.

Exit: the common gate; the record.

### Phase 10: the base of the device forms (box: 2 h)

On the tree Phase 5 leaves: keep its Release executable, record decision 10's table for every constant of
section 2 on both devices and the fused forms, re-read section 2's table against SIMPLE for the rows Part B
edits, and run decision 11's first bracket for `insert`, `pcg`, `match` and `pose` (Phase 0's executable, this
one, Phase 0's again).

Exit: the table and the bracket are in Progress; no premise failed.

### Phase 11: the pull against the slabs (box: 1 h)

Decision 28; `mode=agree` for `insert` and `pcg` at `nthr=10`.

Exit: acceptance 5 with its plant.

### Phase 12: the Cartesian calculator (box: 8 h)

Decision 24: the host sums, the graph, the fused kernel's two sources, the finaliser; decision 9 for its constants.

Exit: acceptance 6 for the calculator's and the pose solver's suites.

### Phase 13: the stops (box: 2 h)

Decision 23, in the toy and in the oracle's solve; decision 9 for the recovery numbers.

Exit: acceptance 6 for the recovery suites.

### Phase 14: the shift maps (box: 4 h)

Decision 26.

Exit: acceptance 6 for the shift-map suites.

### Phase 15: the rim of the disk (box: 1 h)

Decision 27.

Exit: acceptance 6 for the solver's suites, with its plant.

### Phase 16: the gather (conditional; box: 4 h)

Only under decision 3: the centre coefficient subtracted in the host gather, the graph, the four kernel sources
and the polar cut.

Exit: acceptance 6 for every toy that gathers.

### Phase 17: the pin, the pages, the timings and the report (box: 5 h)

Decisions 29, 30, 25 and 11's last bracket. The release gates. Write
`doc/implementation_notes/completed/mlxf_toy_catchup_report.md` with the text for the roadmap's row, the history's
entry and the crossings ledger (crossings 2 and 9 closed, and the lift decision 5 offers), and a commit message.

Exit: acceptance 7; every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_toy_catchup.md` | Progress | 0, 1, 2, 3, 4, 5, 10, 11, 12, 13, 14, 15, 16, 17 |
| `src/test/toys/recon/mlxf_toy_reconstructor.f90`, `mlxf_toy_reconstructor_mlx.f90`, `mlxf_toy_reconstructor_tester.f90`, `mlxf_toy_matcher_3drec.f90` | the entry, the worker, the caller, the tests | 1, 11 |
| `src/test/bench/mlxf_bench_workflow_insert.f90`, `mlxf_bench_reconstructor.f90`, `mlxf_bench_workflow.f90` | the entry's two callers; the comment on the team | 1 |
| `src/test/framework/mlxf_test_defs.f90` | the slab constants; `CARTFT_LM_RELATIVE_TOL`; a calibration moved by decision 9 | 1, 2, 3, 4, 12, 13, 14, 16 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg.f90`, `mlxf_toy_reconstructor_pcg_tester.f90`, `mlxf_toy_reconstructor_pcg_tester_solve.f90` | the dot product; the accumulation's bindings and tests | 2, 3 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg_accum.f90` (new), `src/test/toys/recon/recon.inf` | the accumulation | 3 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg_mlx.f90` | the refusal on the device backend, if needed | 3 |
| `src/test/oracles/mlxf_oracle_recon_fixture.f90` | planes and poses for the accumulation's tests, if the fixture lacks them; no formula | 3 |
| `src/test/toys/recon/mlxf_reconstructor_host_fixture.f90` | the batches decision 17 needs (near-top views, side views, a batch the rule cannot balance), if the fixture lacks them | 1 |
| `test/offstate/CMakeLists.txt`, `test/offstate/mlxf_offstate_exec.f90` | the new host file; nothing else | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_block.f90`, `mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_corr.f90`, `mlxf_toy_polarft_host_tester.f90`, `mlxf_toy_eul_prob_tab_tester.f90` | the distances and the draw, with the mirrored sums they need; their tests | 4 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` | the lines and comments of each item; the pin in Phase 17 | 1, 2, 3, 4, 12, 13, 14, 15, 16, 17 |
| `doc/policies/toy_example_policy.md`, `doc/policies/test_environment_policy.md` | the forms as they are | 1, 3, 5, 17 |
| `doc/code_base_map.md` | regenerated | 3, 5, 17 |
| `src/test/toys/cartft/mlxf_toy_cartft_calc.f90`, `mlxf_toy_cartft_workspace.f90`, `mlxf_toy_cartft_workspace_fused.f90`, `mlxf_toy_cartft_calc_tester.f90`, `mlxf_toy_cartft_pose_opt_tester.f90` | the residual form, the partial sums, the gather | 12, 16 |
| `src/test/toys/cartft/mlxf_toy_cartft_pose_opt.f90`, `mlxf_cartft_fixture.f90` | the stops, in the toy and in the oracle's solve | 13 |
| `src/test/bench/mlxf_bench_workflow_pose.f90` | the stops' constant where the bench names the recovery numbers, if needed | 13 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90`, `mlxf_toy_polarft_shiftmap_tester.f90` | the maps' reduction | 14 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90` | the rim | 15 |
| `src/test/toys/projector/` (the files that gather), `src/test/toys/polar/mlxf_toy_polarft_cont_calc.f90` and its tester | the gather's centre | 16 |
| `doc/algorithms/07_projection_and_insertion.md`, `08_pose_refinement.md`, `09_pcg_reconstruction.md`, `11_precision.md`, `12_determinism.md`, `13_cpu_and_gpu.md`, `14_polar_continuous_solve.md`, `doc/algorithms/README.md` | the forms and the numbers | 17 |
| `doc/implementation_notes/completed/mlxf_toy_catchup_report.md` (new) | the report | 17 |

## Progress

(one entry per phase, written by the runs)
