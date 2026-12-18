# The toys catch up with SIMPLE (run `mlxf_catchup` on the M5 Ultra)

Status, 2026-12-07: closed and moved to `completed/`; the result is in `c4b6c88`. Left to the maintainer: his check
of SIMPLE's `612a93509` (the gather's change), for which Phase 16 did not run; the mirror ledger declares the
difference, and the crossings ledger keeps the item (crossing 9).

Earlier status, 2026-12-01: drafted on the maintainer's word ("Yes, draft both", on the recommendations put to him that
day) and **ruled by him the same day ("Rule as recommended"): every decision of section 3 stands as written.**
**Run on the M5 on 2026-12-02** (run `mlxf_catchup`, 00:50 to 04:07, unattended, every phase of its list done:
Progress below and the [report](mlxf_toy_catchup_report.md)); rebuilt by the controller at the read;
committed in `c4b6c88`. **Amended on 2026-12-01 on his word ("M5, first";
decision 31):** dell2 goes to another plan of his, so the catch-up is one run on the M5 Ultra, ahead of the user
aids. Part A (Phases 0 to 5, the host routes) and Part B (Phases 10 to 17, the device forms, the timings and the
pin) keep their names and their phase numbers, and Part B's phases start from the tree Phase 5 leaves.

Base: the commit that holds this plan, a descendant of `36e828d`; every premise below was read at `36e828d`.
SIMPLE was read at `5cab4f524` (its master on 2026-12-01) and at the mirror's pins `28c753993` and `211c6a24d`,
through `git show`, `git log` and `git diff` only: SIMPLE is never edited. Supersedes: crossings 2 and 9 of
[the two repositories' note](../planned/mlxf_simple_crossings.md) as the description of the catch-up (both understate it).
Depends on: K9 Part C committed (validated: yes, `f9843fb`); for Phase 16 alone, the maintainer's own check of
SIMPLE's `612a93509` (validated: no). The [hybrid batch](../planned/mlxf_hybrid_workflow_batch.md), Part B, launches after
this plan's Part B is read and committed (its decisions 29 to 37).

## M2 host calibration follow-up (2026-12-02)

Base `bf8eb83`; the maintainer asks to fix the Cartesian host calibration failure without changing tolerances.
The existing safetensors work and the owner's staged files are outside this follow-up. This record extends
Phase 12; it does not reopen its calibration ruling or the deferred gather change.

1. Keep every calibration, ceiling, seed, oracle and existing fixture unchanged. Keep `CART_POSE_BLOCK = 64`,
   float32 per-pixel products and block sums, and double accumulation between blocks and at the centre pixel.
2. Compensate all 23 Euclidean host block sums in float32, resetting the correction at each block boundary.
   This replaces the toy's serial uncompensated sums. SIMPLE's pinned `euclid_pose_pass` uses an OpenMP SIMD
   reduction: the toy's compensation is an explicitly declared difference, not a claim of identical arithmetic.
   The shared host implementation changes on every platform; the graph, Metal and CUDA forms do not change.
3. Add a closed-form regression: a zero model gives objective one even when one observed pixel's squared
   amplitude is `2**24` and subsequent unit contributions would be lost by serial float32 additions. Judge
   it with the existing `CARTFT_OBJ_ERR`. Show it fails with the old summation and passes with the correction.
4. Exit: the existing three-seed Cartesian and pose-optimizer checks, the named box-64 checks, and the full
   fast gate pass in Debug and Release on the M2 with Metal required; zero compiler warnings and static gate
   clean. Stop on any changed tolerance or lost team-repeatability guarantee. Timings remain non-gating.

Evidence before editing, under `/tmp/mlxf_cartft_m2_fix_20261202`: the seed-1 host Euclidean objective is
`2.737370300e-7` in Debug against the frozen `2.718100659e-7` (Release `2.737370301e-7`). Particle 3, pose 3
has objective `2372.5041599469000`, oracle `2372.5048268912351`, and scale `2436.4417747692892`.
Adding exactly the same float32 pixel residual powers in double for diagnosis gives `2372.5043837770440`:
serial block rounding contributes `-0.0002238301442`, about one third of the discrepancy. This diagnostic is
not the proposed implementation. An isolated phase-table precision correction does not fix it (`2.756639942e-7`)
and is not retained. The compensated float32 probe passes all 411 checks, seed-1 objective `2.120741740e-7`.
FFTW 3.3.11 had already reproduced the original failure unchanged; no FFTW version change is needed.

| Phase | Files | Purpose |
| --- | --- | --- |
| Fix and regression | `src/test/toys/cartft/mlxf_toy_cartft_calc.f90`, `mlxf_toy_cartft_calc_tester.f90` beside it | Compensated Euclidean host blocks; exact zero-model regression in the existing suite |
| Record and validate | this note, `scripts/toy_mirror.txt`, `AI_notes/policies/toy_example_policy.md`, `docs/algorithms/08_pose_refinement.md`, `docs/algorithms/11_precision.md`, `AI_notes/history/2026-12.md` | State the arithmetic difference and measured validation without changing accuracy requirements |

**Validation complete:** Debug and Release rebuilt with `MLXF_WERROR=ON`, `MLXF_REQUIRE_GPU=ON`, no warnings,
MLX 0.32.4 and installed FFTW 3.3.10 on the M2 Ultra. Both full fast gates exit 0, 13 of 13 entries
(97.99 s Debug, 46.73 s Release); Debug reports the existing non-gating 60 s budget warning. In each build
`unit_kernels` passes 7,810 assertions, `cartft_calc` 414 and `cartft_pose_opt` 606, including CPU device,
Metal graph and fused forms, host seeds 1–3, and team-repeatability checks. Static gate and both formatters pass.
The closed-form regression fails with the original block sum (exit 1, alongside the old calibration failure)
and passes with compensation in both builds. No fixture or tolerance file was edited.

| Host Euclidean objective error | Before, Debug | After, Debug | Before, Release | After, Release |
| --- | --- | --- | --- | --- |
| Seed 1, fixed bound 2.718100659e-7 | 2.737370300e-7 | 2.120741740e-7 | 2.737370301e-7 | 1.504113180e-7 |
| Seed 2, fixed factor 2 | 2.819864603e-7 | 8.658497286e-8 | 2.146266900e-7 | 8.589151282e-8 |
| Seed 3, fixed factor 2 | 2.816265426e-7 | 2.039584733e-7 | 2.051720368e-7 | 1.456097654e-7 |

The named `cartft_calc_n64` suite passes all 182 assertions in each build on CPU and Metal, including the fused
form and the partial-count sweep. The rebuilt normal `build` fast gate also exits 0, 13 of 13 in 47.13 s.
Off-state Debug and Release builds pass with warnings as errors; their polar, neighbourhood, reconstructor and
strategy tables match the main executable byte for byte. The full pre-existing staged diff, `metrics.tsv` and
`pose_errors.tsv` retain their initial hashes. The original Cartesian fixture and all numerical definitions also
retain their hashes; the tester gains only the new closed-form check and its call.
Evidence and isolated negative probes are under `/tmp/mlxf_cartft_m2_fix_20261202`.
No M5 or CUDA run is claimed for this follow-up; the correction is in the common host code, with no platform branch.

## 1. Why

The mirror ledger says the toys were read from SIMPLE `28c753993` (2026-11-26; the continuous solve's modules from
`211c6a24d`). Since then SIMPLE changed 16 of the files the ledger names, in 11 commits (*read*, the table of
section 2). Seven of the changes are in code the toys carry, and they reach every stage of the connected benchmark
that the hybrid batch runs next: matching, pose refinement, insertion and the PCG. Several are the toys' own
device policy taken into SIMPLE's CPU code (float32 terms with partial sums added in double, compensated sums, the
batch insertion), so the toys' host routes are now the older form. A CPU route that is weaker than SIMPLE's makes
every "GPU against CPU" number of [page 13](../../../docs/algorithms/13_cpu_and_gpu.md) too kind to the GPU by an amount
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
   line of `AI_notes/policies/test_environment_policy.md` says (seed 1, the devices named there). A value the new form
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
    `docs/algorithms/` where they describe a changed sum, the slab rule or a stop, and the rows of page 13 for the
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
   `scripts/toy_mirror.txt`, and `REC_SLAB_THICK` nowhere under `src`, `scripts` or `docs/algorithms`.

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

The toy policy and `AI_notes/policies/test_environment_policy.md` describe the new host forms (the descriptions only:
the pages of `docs/algorithms/` and their numbers are Phase 17's). The code map is regenerated. Progress takes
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
`AI_notes/notes/completed/mlxf_toy_catchup_report.md` with the text for the roadmap's row, the history's
entry and the crossings ledger (crossings 2 and 9 closed, and the lift decision 5 offers), and a commit message.

Exit: acceptance 7; every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `AI_notes/notes/completed/mlxf_toy_catchup.md` | Progress | 0, 1, 2, 3, 4, 5, 10, 11, 12, 13, 14, 15, 16, 17 |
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
| `src/test/toys/polar/mlxf_toy_polarft_host_tester.f90` | a comment that still describes the host draw's old variate | 5 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` | the lines and comments of each item; the pin in Phase 17 | 1, 2, 3, 4, 12, 13, 14, 15, 16, 17 |
| `AI_notes/policies/toy_example_policy.md`, `AI_notes/policies/test_environment_policy.md` | the forms as they are | 1, 3, 5, 17 |
| `AI_notes/specification/code_base_map.md` | regenerated | 3, 5, 17 |
| `src/test/toys/cartft/mlxf_toy_cartft_calc.f90`, `mlxf_toy_cartft_workspace.f90`, `mlxf_toy_cartft_workspace_fused.f90`, `mlxf_toy_cartft_calc_tester.f90`, `mlxf_toy_cartft_pose_opt_tester.f90` | the residual form, the partial sums, the gather | 12, 16 |
| `src/test/toys/cartft/mlxf_toy_cartft_pose_opt.f90`, `mlxf_cartft_fixture.f90`, `src/test/oracles/mlxf_oracle_pose.f90` | the stops, in the toy, the fixture's reference solve and the oracle's solve (its two stop constants and the self-check that replays them) | 13 |
| `src/test/bench/mlxf_bench_workflow_pose.f90` | the stops' constant where the bench names the recovery numbers, if needed | 13 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90`, `mlxf_toy_polarft_shiftmap_tester.f90` | the maps' reduction | 14 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_shiftmap.f90` | the tile hands the reductions the construction's parts (the cross terms, the reference's and the particle's powers), so that the shared energy is removed before the loss is rounded | 14 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90` | the rim | 15 |
| `src/test/toys/projector/` (the files that gather), `src/test/toys/polar/mlxf_toy_polarft_cont_calc.f90` and its tester | the gather's centre | 16 |
| `docs/algorithms/07_projection_and_insertion.md`, `08_pose_refinement.md`, `09_pcg_reconstruction.md`, `11_precision.md`, `12_determinism.md`, `13_cpu_and_gpu.md`, `14_polar_continuous_solve.md`, `docs/algorithms/README.md` | the forms and the numbers | 17 |
| `AI_notes/notes/completed/mlxf_toy_catchup_report.md` (new) | the report | 17 |

## Progress

(one entry per phase, written by the runs)

### Phase 0: the base (2026-12-02, 00:51 to 01:05 EST, the M5 Ultra, run `mlxf_catchup`)

Base `8f3106c` (a descendant of `36e828d`), the working tree as the copy started (three documents of the controller's
modified, not this run's). SIMPLE read by commit only; `5cab4f524`, `28c753993` and `211c6a24d` are commits of
`~/src/SIMPLE` (*read*, `git cat-file -t`). Files changed: this Progress entry only. Evidence under
`/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase0/` (below `records/`).

**The machine and the builds.** Homebrew's GCC 16.2 (`gfortran`), CMake 4.5.1, MLX 0.32.4, mlx-c 0.8.0 and FFTW
3.3.11 from `/opt/homebrew`, as the maintainer's own tree uses them. Trees `scratch/build_base_{Debug,Release}`
configured `-DBUILD_TESTS=ON -DFORTLS=OFF -DMLXF_WERROR=ON -DCMAKE_INSTALL_PREFIX=<tree>`, built with `-j 24`
without a warning (`build_*.log`), installed. 30 cores; load 1.6 to 2.5 during the phase (*measured*, `uptime`),
nothing timed.

**Exit items.**

- *The gate on the base:* the fast gate 13 of 13 in Debug (46.7 s) and Release (19.8 s), the static gate first
  (`gate_Debug.log`, `gate_Release.log`); `mlxf_test_exec test=unit_core` reports `GPU devices: 1`.
  `scripts/check_toy_offstate.sh --exec` on the Release executable passes: Debug and Release without MLX, the host
  table (135 lines), the neighbourhood tables (402), the gridding reconstructor's host table (3,744) and the
  strategies' orientations (810) equal `mlxf_test_exec`'s byte for byte (`offstate_base.log`, `offstate/`).
- *The base's counts* (every unit area with `device=cpu` and `device=gpu`, both builds, two invocations each, the
  fast gate's environment: `counts/<build>_unit_<area>_<device>_<1|2>.log`, 96 runs, all passed; *measured*).
  Debug and Release give the same counts:

  | area | groups | assertions, CPU device | assertions, GPU |
  | --- | --- | --- | --- |
  | core | 9 | 198 or 199 | 198 or 199 |
  | array | 1 | 123 | 120 |
  | ops | 8 | 1,808 | 1,326 |
  | linalg | 5 | 440 | 280 |
  | fft | 3 | 148 | 141 |
  | compile | 1 | 32 | 32 |
  | transforms | 3 | 236 | 143 |
  | fast | 2 | 47 | 107 |
  | random | 1 | 244 | 242 |
  | io | 2 | 496 | 451 |
  | distributed | 1 | 28 | 28 |
  | kernels | 30 | 3,923 | 5,360 |

  `core` varies by one between invocations of the same build: the registry's check "the freed address was reused
  by a new object" adds an assertion only when the allocator reuses the address (*read*, the logs' diff). A later
  phase compares `core` as 198 or 199.
- *The identity cases twice:* the two invocations print the same digest lines (84 of `unit_kernels` on the CPU
  device, 137 on the GPU, in each build) and the same host tables (945 lines). The host tables
  (`base_table_<name>_release.txt`, SHA-256 below) are the base every later phase compares with byte for byte, in
  Release: the polar and strategy tables differ between Debug and Release builds on the base (129 of 135
  `polarft_host` lines, 280 of 402 `neigh_host`, 256 of 810 `strategy3D_host`; *measured*), the gridding
  reconstructor's host table does not (its products are pinned with `ieee_fma`). The off-state check compares
  Release with Release.
- *The base's executable:* `scratch/keep/exe/mlxf_test_exec_phase0_base_8f3106c_release`, SHA-256
  `bd8022e83d2fe64a721d61251ea67e15cc0a90b6e91fe5116ccfdfd76b8f3ecd` (`keep/exe/SHA256SUMS`); it links Homebrew's
  MLX, mlx-c, FFTW and libgomp, and the library statically.

**Section 2's table at `5cab4f524`, the rows Part A edits.** Each premise holds (*read*, both repositories, by
commit for SIMPLE). The dummy lists side by side:

| member | SIMPLE at `5cab4f524` | the toy at the base |
| --- | --- | --- |
| `reconstructor%insert_planes_batch` | `(self, se, os, fpls, ws, nslabs, axis)`; `class(sym)` and `class(ori)` inout, `ws` in, `nslabs`, `axis` optional out (`simple_reconstructor.f90`:641) | `(self, se, os, fpls)`, weights from `os(i)%w`; ledger line an `addition` |
| the worker | private `insert_planes_slabs(self, rmats, fpls, ws, axis, slab_lo)` (:725) | private `insert_host_slabs(self, rows, os, fpls)` |
| the slab rule | `REC_SLABS_PER_THR = 2`, `REC_SLAB_MAX_LOAD = 1.5_dp`, `REC_SLAB_MIN_THR = 2`, private parameters of the module (:23 to 25); `nsl = max(1, min(n/3, 2 nthr))`; axis 3 unless the load of axis 2 is smaller; the loop where the heaviest slab's share times `nthr` exceeds 1.5 (:670 to 719) | `REC_SLAB_THICK = 8`, `REC_SLAB_MIN_THR = 3` in `mlxf_test_defs`; slabs of 8 layers along the last index whenever `nthr >= 3` |
| `update_state_half_rec` | `(state, eo, build, nptcls, pinds, fplanes, recvol, weights, extra, shift_scale)`, through a `plane_batch` | `(state, eo, build, nptcls, pinds, recvol)`, calls the entry directly |
| `dot_real_volume` | `(self, a, b)`, float32 products summed along dimension 1 (`!$omp simd reduction`), the line sums added in double in line order (`simple_reconstructor_pcg.f90`:843) | `(self, a, b)`; the host route sums double products, the MLX route adds the device's float32 line sums in double |
| `solve_accum` | `(self, x, maxits, rtol, rel_res_hist, niters, outcome, start_max_rel_resid, mres_at_exit)` (:2663) | the same without `mres_at_exit` |
| `end_accum` | `(self, l_kernel, d_raw)` | `(self, l_kernel)` |
| `update_lambda_from_density`, `finalize_density_accum` | `(self, rho_accum)`, `(self, rho_accum, l_kernel)`; per-thread shell sums reduced in thread order | the same dummy lists; serial loops in the order `m, k, h` |
| `prep_particles` | `(self, orientations, use_ctf, inv_sig2, weights)` (:689) | none |
| `begin_accum` | `(self)` (:1117) | none |
| `accumulate_batch` | `(self, y_batch, nb, ifrom, nranges, ranges_used, index_used)` (:1156) | none; `set_raw_accum(self, b, d)` an addition |
| `accumulate_walk` | private, `(self, y_batch, nb, ifrom, nranges, idx_force, bounds_force, chunk_max, nr_used, idx_used)` (:1698) | none |
| `range_layout` | private, `(self, nc, ifc, wc, ac, nr, idx, bounds)` (:1777) | none |
| `walk_range` | private, `(self, nc, ifc, wc, ac, idx, lo, hi, bh, bk, bloc, bacc, dacc)` (:1891) | none |
| `row_k_interval` | private pure procedure of `simple_pcg_lattice.f90` (:641), `(self, h, rot, idx, flo, fhi, klo, khi)` | none |
| `euclid_dists_from_crvec` | `(n, r, norm, dists)`, float32, `rnorm = real(1/norm, sp)` once (`simple_polarft_corr.f90`:331) | private `(r, norm, dists)`, in double, clamped to `POLAR_DIST_MAX` |
| `draw_posterior_row` | public `(n, dists, temp, w, u, which, dist)`, float32 weights through `exp_neg_array`, `sum_compensated`, `cumsum_compensated`, `tgt = real(u) wsum` (`simple_eul_prob_tab_utils.f90`:1791) | private `(dists, temp, w, u, which)`, weights rounded from double, sums and variate in double |
| `exp_neg_array`, `sum_compensated`, `cumsum_compensated` | `(n, x, y)`, `(x)`, `(x, prefix)` (`simple_math.f90`:68, 34, 49) | none |

What this means for the phases, recorded and not a stop: the ledger's line for `insert_planes_batch` says "SIMPLE has
no such loop at the pin", true at `28c753993` and false at `5cab4f524` (Phase 1 makes it mirrored); the ledger's
comment that SIMPLE adds the dot's products in double is stale (Phase 2); `end_accum` lacks `d_raw` and
`update_state_half_rec` keeps its trimmed list, as the ledger declares today. The two polar procedures are private,
so the ledger has no line for them; decision 22 takes their arithmetic, and Phase 4 decides their dummy lists
(SIMPLE's carry `n`, and the draw returns `dist`). SIMPLE's line sums carry `!$omp simd reduction(+:s)`, so the
order of a line's float32 additions is the compiler's: the toy's sequential order is one of the orders SIMPLE
permits (*read*; Phase 2). Decision 19's premise holds on the host engine (`mlxf_toy_pcg_solver.f90`): every exit
leaves before the preconditioner. The device engine applies it at an exit by `rtol` or `xtol`, in the wait it
shares with the tests (no output depends on it); at the fixed iterations of production (2 and 5) neither engine
applies it at the exit, which is SIMPLE's `mres_at_exit = .false.`.

*The count of section 1:* by the ledger's names, 15 of the SIMPLE files the ledger names changed between
`28c753993` and `5cab4f524`; four more that the toys carry code of without the ledger naming them changed too
(`simple_math`, `simple_polarft_shiftmap`, `simple_defs_cartft`, `simple_cartesian_fourier`). The commits over
those 19 files are 11, as the plan says (*read*, `git log`). The plan's 16 counts the files differently. No decision
rests on the count. The base's commits since `36e828d` change no premise: the test definitions gain only the
derivatives' constants and comments, and the oracles lose `pure` on three functions and thread the 3D transform
(*read*, `git diff 36e828d..8f3106c`).

**Does SIMPLE's accumulation deposit what `oracle_recon_lattice` deposits?** Yes, settled before Phase 3 (*read*,
SIMPLE's `simple_pcg_lattice.f90` and `simple_reconstructor_pcg.f90` at `5cab4f524` against
`mlxf_oracle_recon_pcg.f90`, both read twice, once by a reader and once by this session for the fold):

- the full disc, `h^2 + k^2 <= (n/2)^2` over both signs of `h` (SIMPLE's `sqlp`; the oracle's loop);
- each Friedel mate its own pixel with its own value, no conjugate point built;
- windows wholly below the fold skipped by the same predicate: SIMPLE's `win_below_fold`,
  `i0(1) + wdim - 1 < 0 .and. i0(1) > wlims(1)` with `wlims(1) = -m/2`, and the oracle's
  `all(tap(:,1) > -m/2 .and. tap(:,1) < 0)` over the taps `i0` to `i0 + 2`;
- the wrap: SIMPLE's `cyci_1d` into `[-m/2, m/2 - 1]` and the oracle's `1 + modulo(q, m)` are the same residue
  classes;
- the numerator `8 t exp(-i phi) w y / s2` (SIMPLE's `padsc = padf^3 = 8`) and the density `t^2 w / s2`, the tap
  weight applied once; the Kaiser-Bessel window of three taps per axis, normalised per axis, padding 2.

One plane at N = 8, the identity rotation, by hand (*derived*, one-dimensional weights 0.15468, 0.69065, 0.15468 at
an integer location):

| (h, k) | location | taps along the first index | both codes |
| --- | --- | --- | --- |
| (1, 2) | (2, 4, 0) | 1, 2, 3 | 27 voxels, the same values |
| (-1, -2) | (-2, -4, 0) | -3, -2, -1 | skipped (wholly below the fold) |
| (0, 2) | (0, 4, 0) | -1, 0, 1 | kept (it straddles the fold) |
| (4, 0) | (8, 0, 0) | 7, 8, 9: SIMPLE's slots 7, -8, -7, the oracle's 7, 8, 9 modulo 16 | the same classes |
| (-4, 0) | (-8, 0, 0) | -9, -8, -7 | kept by both (`i0 = -9` is not above -8); the Nyquist mates share slots |

A stdlib emulation of the two rules (`records/phase0/lattice_emu.py`) gives the same voxels and weights to 1e-14
over the identity and 200 random rotations at N = 8 (*measured*). The rule differs only where SIMPLE runs without
a transfer (`use_ctf = .false.`: `y` deposited with density 1, no weight, no noise variance, no shift), a mode
neither the oracle nor the toy carries: Phase 3 declares it with decision 20's trims. Rounding (float32 against
double, SIMPLE's float32 Bessel polynomial) is not a difference of rule.

**Decision 10's table, before** (seeds 1 to 3, Release, `pcg_errors_release.txt`, `polar_rows_release.txt`;
*measured*; the gate in brackets, *read*). The PCG at n = 8, the largest of the three seeds per route:

| constant (`RECON_PCG_TOLERANCES`) | host | CPU device | GPU |
| --- | --- | --- | --- |
| window (4.768e-7) | 2.67e-8 | 2.67e-8 | 2.67e-8 |
| envelope (4.768e-7) | 9.94e-8 | 9.94e-8 | 9.94e-8 |
| kernel (4.768e-7) | 6.22e-8 | 5.77e-8 | 6.10e-8 |
| spectrum (4.768e-7) | 9.16e-8 | 9.16e-8 | 9.16e-8 |
| ridge (4.768e-7) | 2.05e-8 | 2.05e-8 | 2.05e-8 |
| rhs (4.768e-7) | 9.10e-8 | 8.74e-8 | 1.22e-7 |
| operator (8.077e-7) | 1.51e-7 | 1.89e-7 | 2.90e-7 |
| symmetry (4.768e-7) | 5.92e-9 | 4.79e-9 | 8.30e-9 |
| precond (9.889e-7) | 9.35e-8 | 9.62e-8 | 2.05e-7 |
| dot (4.768e-7) | 0 | 1.48e-8 | 1.38e-8 |
| iterate, E and F5 (1.673e-5) | 2.58e-6 | 2.09e-6 | 4.04e-6 |
| residual history, E and F5 (4.768e-7) | 5.05e-8 | 2.62e-8 | 8.33e-8 |
| step, E (7.425e-7) | 2.28e-7 | 1.56e-7 | 3.71e-7 |

Per seed (host, CPU device, GPU): the dot 0, 1.47657e-8, 1.38112e-8 on each seed; the iterate E 2.57942e-6,
1.99192e-6, 4.04248e-6 (seed 1), 2.29278e-6, 2.08981e-6, 2.19446e-6 (seed 2), 1.89666e-6, 1.69113e-6, 2.34528e-6
(seed 3); the residual history E 3.89562e-8, 2.40550e-8, 5.38573e-8 (seed 1), 5.05084e-8, 2.38276e-8, 6.54095e-8
(seed 2), 9.27781e-9, 2.09912e-8, 8.33169e-8 (seed 3); the step E 1.90769e-7, 1.38615e-7, 3.71262e-7 (seed 1),
2.27542e-7, 1.56226e-7, 2.12641e-7 (seed 2), 1.74913e-7, 1.21381e-7, 2.37117e-7 (seed 3). Every row of the file
carries its seed. In Debug the host route's iterates differ in the last digits (the iterate E 2.50157e-6,
2.54489e-6, 1.81053e-6; `pcg_errors_debug.txt`), every device row is the same.

The polar rows (the host route, the CPU device, the GPU; seeds 1, 2, 3):

| what (gate) | host | CPU device | GPU |
| --- | --- | --- | --- |
| `polarft_host` rows against the ring oracle (2 x `POLAR_FIXTURE_ERR_CPU` = 4.794e-7) | 2.264e-7, 2.321e-7, 2.770e-7 | | |
| the fill's two branches, host against the device (4.794e-7) | | 2.819e-7, 2.845e-7, 3.164e-7 | 2.819e-7, 2.825e-7, 2.825e-7 |
| the polar table's fixture rows (4.794e-7; seed 1 per half, then seed 2) | | 1.603e-7, 2.358e-7; 2.358e-7 | 1.603e-7, 2.358e-7; 2.358e-7 |
| the lists against the memo oracle (2 x `POLAR_NEIGH_ERR_CPU` = 3.948e-7) | 2.197e-7, 2.238e-7, 2.805e-7 | 1.974e-7, 1.777e-7, 2.030e-7 | graph 2.496e-7, 1.872e-7, 2.473e-7; fused 2.165e-7, 1.735e-7, 1.921e-7 |
| `polarft_objfun` gate S, Euclidean table, host (`POLAR_SCORE_TOL` 4.768e-7) | 2.393e-7, 2.980e-7, 3.678e-7 | | |
| the same with FFTW, host | 2.601e-7, 2.531e-7, 3.456e-7 | | |
| gate S, Euclidean, the device (6.908e-7) | | 2.980e-7, 2.697e-7, 2.727e-7 | 3.454e-7, 3.383e-7, 4.172e-7 |
| gate S, correlation, host (4.978e-7) | 2.489e-7, 2.702e-7, 2.353e-7 | | |

No minimising rotation differs from the oracle's on any row above, and no drawn rotation differs between the
branches (*measured*).

**Which bit identities between the host route and the CPU device hold today: none is asserted.** Every bitwise
identity of the polar testers compares two results of one backend (*read*, the testers; a reader and this session):
on the host, the list route against the dense route (`eul_prob_tab_neigh`, entries, rows and the neighbourhood's
digest), a team of 4 or 24 against one thread (`polarft_host`, `eul_prob_tab_neigh`, `polarft_objfun` with FFTW,
`strategy3D`), a direct call against the fill (`polarft_host`), the Euclidean scores against `exp(-max(0, d))` of the
rows (`polarft_objfun`); on the CPU device the list route against the dense route bit for bit where
`cpu_matmul_shape_exact()` holds (it holds here: 0 entries differ on each seed), and the queued calls against the
synchronous one. Host against a device is judged within tolerances only (`test_branches` of `polarft_host`, gate D of
`strategy3D`); digests of the two backends are printed and never compared. Acceptance 4 therefore holds Phase 4 to
these within-backend identities, the host ones above all, and to the tables of the two invocations.

**Decisions taken under delegation.** None.

**What it means, in short.** The base is sound on the M5: both builds clean, 13 of 13 with the GPU, the off-state
project equal byte for byte, every count and digest recorded twice and repeatable. Every premise of the rows Part A
edits holds at `5cab4f524`, and the PCG's lattice accumulation deposits exactly what its oracle deposits, so
Phase 3 can be judged by that oracle as planned.

### Phase 1: the gridding reconstructor's batch entry (2026-12-02, 01:05 to 01:20 EST, the M5 Ultra)

Base `8f3106c` with Phase 0's entry. SIMPLE read at `5cab4f524`: `simple_reconstructor.f90` (`insert_planes_batch`,
`insert_planes_slabs`, the constants) and its plan `batch_threaded_plane_insertion.md` (the equal-thickness layout
kept, ruling R6's equal-work layout not adopted, the worker given the slabs' first layers; the load estimate and the
tie as decision 14 has them). Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase1/`.

**Files changed.** `src/test/framework/mlxf_test_defs.f90` (`REC_SLABS_PER_THR = 2`, `REC_SLAB_MAX_LOAD = 1.5`,
`REC_SLAB_MIN_THR = 2`, *read* from SIMPLE; `REC_SLAB_THICK` deleted; the record `slab_layout`);
`src/test/toys/recon/mlxf_toy_reconstructor.f90` (the entry with SIMPLE's dummy list, SIMPLE's slab rule, the public
worker `insert_planes_slabs`, SIMPLE's line cut, the records' checks shared by the entry and the worker);
`mlxf_toy_matcher_3drec.f90` (the caller hands the orientations' weights); `mlxf_toy_reconstructor_tester.f90`
(decision 17's cases); `mlxf_reconstructor_host_fixture.f90` (the slab rule's batches; the host table's planes made
by the same code as before); `src/test/bench/mlxf_bench_reconstructor.f90` and `mlxf_bench_workflow_insert.f90`
(the entry's callers; the insert workflow's record gains a line per half with each batch's slabs and axis) and
`mlxf_bench_workflow.f90` (the record's field); `scripts/toy_mirror.txt`; `AI_notes/policies/toy_example_policy.md` and
`AI_notes/policies/test_environment_policy.md` (the paragraph and the sub-suite's line). No file under `src/core`,
`src/defs` or `build/gen`; no rule, tester file or sub-suite added.

**The dummy lists after the phase** (*read*):

| member | SIMPLE at `5cab4f524` | the toy |
| --- | --- | --- |
| `insert_planes_batch` | `(self, se, os, fpls, ws, nslabs, axis)` | `(self, se, os, fpls, ws, nslabs, axis)`; the ledger's line mirrored |
| `insert_planes_slabs` | private, `(self, rmats, fpls, ws, axis, slab_lo)` | public, `(self, rmats, fpls, ws, layout)`, `layout` holding `axis` and `slab_lo` (decision 16) |
| `update_state_half_rec` | `(state, eo, build, nptcls, pinds, fplanes, recvol, weights, extra, shift_scale)` | unchanged, `(state, eo, build, nptcls, pinds, recvol)`; it hands `os(:)%w` as `ws` |

**Exit items** (acceptance 1 and its two plants).

- *Decision 17's cases pass in both builds:* `unit_kernels suite=reconstructor_host` 323 of 323 in Release
  (`reconstructor_host_release_1.log`), and in both builds and on both devices inside the counts below. The worker
  forced on the second and the third index with 1, 2, 3, 7 and 21 slabs (n = 21 layers at box 16, so `max(3, n/6)`
  = 3 and `n/3` = 7, *derived*) and the two unequal layouts (one-layer slabs at both ends; one-layer slabs in the
  middle) gives the bits of the plane by plane loop at one thread; the batch in reverse on an unequal layout
  differs on both axes; the worker refuses the first index, slabs that leave a layer out, a slab without a layer
  and weights of another count, and adds nothing. Through the entry, at the seeded fixture (n = 16, a twofold
  axis, both halves, one batch and batches of seven) every team of 1, 2, 3, 4, 10 and 30 has the loop's bits. The
  slab rule's cases (*measured*, each as derived beforehand from SIMPLE's estimate with a margin of 5 % or more):

  | batch (8 planes) | team 1 | team 2 | team 3 | team 4 | team 10 | team 30 |
  | --- | --- | --- | --- | --- | --- | --- |
  | near-top views (within 10 degrees), box 16 | 0 | 4 slabs, axis 2 | 6, axis 2 | 7, axis 2 | 0 | 0 |
  | side views, box 16 | | 4, axis 3 | 6, axis 3 | 7, axis 3 | 0 | 0 |
  | normals alternately along the second and the third index, box 16 | | 4, axis 3 | 0 | 0 | | |
  | the same, 30 degrees off the two indices, box 8 | | 0 | | | | |
  | near-top and side views, box 32 | | | | | 12, axis 2 and 12, axis 3 | |
  | near-top and side views, box 96 | | | | | | 33, axis 2 and 33, axis 3 |

  `nslabs` is `min(n/3, 2 team)` wherever slabs run and 0 at team 1 and where the loop ran; every team above one
  meets both branches, and every batch has the loop's bits. On the seeded fixture the rule takes 4, 6 and 7 slabs
  at teams 2, 3 and 4 (axis 2 for the even half, 3 for the odd one) and the loop at teams 10 and 30, as section 2
  derived; the reversed batch is inserted at team 4, by slabs (asserted).
- *The host tables are the base's byte for byte:* the `reconstructor_host` table (3,744 lines) in Release and in
  Debug, and the polar, neighbourhood and strategy tables in Release, equal Phase 0's files
  (`counts/release_unit_kernels_cpu_1.log` against `records/phase0/base_table_*`); `scripts/check_toy_offstate.sh
  --exec` passes, its log byte for byte Phase 0's (`offstate.log`, SHA-256 `619c1a29...`).
- *The ledger's line is mirrored and rule `mirror` passes:* `scripts/check_tree.sh` passes (rules `mirror` and
  `arity`: the entry's seven dummies are exempt as a mirrored member). The section's comment declares what stays the
  toy's (decision 15) and the worker's record (decision 16); it names `5cab4f524` for these two members, which
  Phase 17 folds into the header's one commit.
- *The two plants* (a scratch copy of the tree, Release, `plants/plants.diff`, `plants/plant_run.log`; removed):
  a slab that also adds the next layer's voxels on the third index fails decision 17's bytes in every case that
  runs slabs on that index (the worker's five layouts on index 3, the entry's teams 2 to 4 on the odd half, the side
  views at boxes 16, 32 and 96; the cases on index 2 pass, as they must); `nslabs = 1` reported for a batch the loop
  took fails the rule's assertions at team 1 and in the eight loop cases. 47 of 323 failed.
- *The common gate:* Debug and Release built with warnings as errors; the only line with "warning" in either log is
  the linker's note that `mlxf_libc_lstat.c.o` was built for macOS 27.2 and linked for 27.0, present identically in
  the base's logs (Phase 0) and not a compiler diagnostic. The fast gate 13 of 13 in both, with the GPU (Debug
  49.7 s, Release 19.9 s; `gate_*.log`), installed; `scripts/check_tree.sh` passes; both formatters ran on the eight
  Fortran files. Every unit area on both devices in both builds (`counts/`, one invocation each) passes; the counts
  equal the base's except `unit_kernels`, 4,063 on the CPU device and 5,500 on the GPU (the base 3,923 and 5,360: the
  host sub-suite's 140 new assertions run in both invocations), and `core` at 199 (the base's 198 or 199).

**What SIMPLE's rule does at the workflows' sizes** (reported, not gated; the insert workflow at one part, untimed,
`workflow_slabs/`, *measured* by the entry's `nslabs` and `axis`): at `small` (box 64, 24 batches of 500 planes)
every batch takes 16 slabs at 8 threads and 20 at 10, axis 2 or 3 by batch (axis 2 in 3 of 12 even and 5 of 12 odd
batches at 8 threads), and the per-plane loop at 30 threads; at `bench` (box 160, 12 batches) every batch takes 16,
20 and 55 slabs at 8, 10 and 30 threads (axis 2 in 3 or 4 of 6 per half). The orientations are uniform, so the
axis follows each batch's draw.

**Decision 10's table.** No constant of section 2's list is read by this phase's code (the insertion's tolerances
`REC_INS_TOLERANCES` judge the device forms, which did not change); the PCG and polar rows are Phase 0's.

**Decisions taken under delegation.**

1. *The slab rule's cases at teams 10 and 30 use boxes 32 and 96, and team 2's loop case box 8.* Decision 17 asks
   that every team of `SLAB_TEAMS` meet both branches, with side views at box 16 where the rule sends a team to
   the loop. At box 16 that cannot hold: the lightest share a plane can put into the heaviest slab is `2t / (pi R)`
   = 0.239 at 7 slabs (t = 3, R = 8), so at teams 10 and 30 every batch at box 16 exceeds 1.5 and takes the loop;
   and at team 2 no batch at box 16 exceeds it (*derived*). The cases take the smallest boxes with a margin of at
   least 5 %, so that each team meets both branches as the decision intends.
2. *The record `slab_layout` lives in `mlxf_test_defs`* (the class and its tester share it: rule `defs`).
3. *The worker takes SIMPLE's `rmats(3, 3, nsym, nrec)`*, made once by the entry's checks (the particle's matrix
   times the operator in double precision, rounded once, as before); the per-plane loop reads its first two rows
   and the device's glue receives them as the rows it had before, so no device byte moves.
4. *The line cut is SIMPLE's* (the line's coordinate range over its k range against the slab's reach, the margin
   0.75, no cut under a slope of 1e-3) in the place of the toy's span test: a superset filter on which no byte
   depends.
5. *The tests enter the existing tester,* which grows to about 1,100 lines: decision 12 forbids a new tester file in
   Part A, so it is not split.

**For Phase 17, the pages' sentences this phase makes stale:** `docs/algorithms/07_projection_and_insertion.md`,
section "The host route's batch: slabs with one owner" (slabs of 8 voxels along the last index; the thicknesses
tried; the toy's own rule under three threads), and `docs/algorithms/12_determinism.md`, the row "Insertion, the
host route" (teams 1, 2, 3, 10 and 30; now 1, 2, 3, 4, 10 and 30, with the forced layouts and the rule's cases).

**What it means, in short.** The toy's batch entry is now SIMPLE's: the same dummy list, the same slab rule, and a
public worker the tests force onto both axes and onto unequal layouts. The bytes are still those of the plane by
plane loop at every team and layout tried, and the host tables are the base's. On uniform orientations SIMPLE's
rule takes slabs at 8 and 10 threads at both workflow sizes, and at 30 threads it falls back to the loop at box 64
and keeps slabs at box 160.

### Phase 2: the PCG's host sums and the ledger (2026-12-02, 01:20 to 01:30 EST, the M5 Ultra)

Base `8f3106c` with Phases 0 and 1. SIMPLE read at `5cab4f524`: `dot_real_volume` and `solve_accum` of
`simple_reconstructor_pcg.f90`, `pcg_solver_options` of `simple_pcg_solver.f90`, and the plan
`float32_kernels_and_pcg_precond.md` (its decision 11: line partials summed under `!$omp simd`, added serially in
double in line order, parallel over lines; its decision 10: `mres_at_exit`). Evidence under
`/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase2/`.

**Files changed.** `src/test/toys/recon/mlxf_toy_reconstructor_pcg.f90` (the host backend's `dot_real_volume`: each
line of the first dimension summed in float32 in index order by one thread, the (box, box) line sums added in
double in line order); `mlxf_toy_reconstructor_pcg_tester.f90` (the host dot against a plain-Fortran reference of
that arithmetic, bit for bit, at teams of one and four); `scripts/toy_mirror.txt` (the PCG section's comment).
`mlxf_toy_reconstructor_pcg_tester_solve.f90` and `mlxf_test_defs.f90` did not need a change: no frozen number moved.

**The three ledger changes** (decisions 18, 19 and 5): the comment no longer says the toy has no host route, and
says that the host `dot_real_volume` is SIMPLE's at `5cab4f524` (the toy sums a line in index order, one of the
orders SIMPLE's simd reduction permits); `mres_at_exit` is a declared trim (`solve_accum` keeps its dummy list; the
toy's engines track no preconditioned residual and the host engine leaves before the exit iteration's preconditioner
application, which is SIMPLE's `mres_at_exit = .false.`); the density statistics stay serial in the order `m, k, h`,
declared beside SIMPLE's per-thread partial sums. The same comment declares `end_accum`'s missing `d_raw`, a
difference the ledger had not named (SIMPLE has had it since before `28c753993`).

**Exit items** (acceptance 2 and its plant).

- *The four host errors are inside their frozen values on seeds 1 to 3* (*measured*, `pcg_errors_release.txt`,
  `pcg_errors_debug.txt` against Phase 0's; `unit_kernels suite=reconstructor_pcg` 274 of 274 in Release and
  Debug). Decision 10's table for the host route, before and after (Release; Debug in brackets where it differs):

  | constant (frozen) | seed 1 before, after | seed 2 before, after | seed 3 before, after |
  | --- | --- | --- | --- |
  | dot (4.768e-7) | 0, 1.38112e-8 | 0, 1.38112e-8 | 0, 1.38112e-8 |
  | iterate E (1.673e-5) | 2.57942e-6, 2.57713e-6 (2.50157e-6, 2.21002e-6) | 2.29278e-6, 2.28028e-6 (2.54489e-6, 2.38793e-6) | 1.89666e-6, 1.88496e-6 (1.81053e-6, 1.82902e-6) |
  | iterate F5 (1.673e-5) | 1.81276e-6, 1.81344e-6 | 2.05635e-6, 2.06131e-6 | 1.50483e-6, 1.51485e-6 |
  | residual history E, F5 (4.768e-7) | unchanged: 3.89562e-8, 3.94514e-8 | unchanged: 5.05084e-8, 4.45839e-8 | unchanged: 9.27781e-9, 8.85720e-9 (F5 in Debug 6.21834e-9, 5.88427e-9) |
  | step E (7.425e-7) | unchanged: 1.90769e-7 (Debug 1.08812e-7, 1.38615e-7) | unchanged: 2.27542e-7 | unchanged: 1.74913e-7 |

  The dot's error is the same on the three seeds because its two vectors are fixed volumes, not the seed's; it is
  the GPU's own (1.38112e-8), 35 times under the frozen value. The device rows (CPU device, GPU) are byte for byte
  Phase 0's. No number moved by decision 9.
- *The host solve is the same at teams 1 and 4:* `test_host_backend` (five iterations' map, bit for bit) passes, and
  the new check holds the host dot to the reference at teams 1 and 4.
- *The plant* (scratch copies of the tree, Release, `plants/`; removed). The plan's form, the double fold over the
  lines in reverse order, passes every check (`plant1_fold_reversed_run.log`): at n = 8 the 64 float32 line sums add
  exactly in double, so the reversed fold gives the same bits and nothing can catch it (*measured*: the bitwise
  check passes on it). The order that can change a bit is that of the float32 additions: the sums taken along the
  second dimension instead of the first (`plant2_dim2_lines.diff`) are caught by the new bitwise check alone (1 of
  274 failed). Neither check the plan names catches it: the team identity holds (each line still has one thread),
  and the dot's error, 7.14523e-9, stays 67 times inside its frozen value.
- *The common gate:* Debug and Release rebuilt with warnings as errors (the logs' only "warning" line is the linker's
  macOS version note, the base's too); the fast gate 13 of 13 in both with the GPU (Debug 45.5 s, Release 19.7 s),
  installed; `scripts/check_tree.sh` passes; both formatters on the two Fortran files; every unit area on both
  devices in both builds passes (`counts/`), the counts Phase 1's with one more in `unit_kernels` (the new check:
  4,064 and 5,501) and `core` at 198 or 199; `scripts/check_toy_offstate.sh --exec` passes (`offstate.log`).

**Decisions taken under delegation.**

1. *The host dot gains a bitwise check against a reference of SIMPLE's arithmetic* (in `test_host_backend`, at teams
   of one and four), because neither the team identity nor the error can see a changed order of the float32
   additions, and acceptance 2's plant has to fail a named check.
2. *The toy's line sum carries no `!$omp simd` directive:* with it, the order of a line's additions would be the
   compiler's choice of vector lanes and no plain-Fortran reference could hold the bits; the sequential order is one
   SIMPLE's directive permits, declared in the ledger.

**For Phase 5:** `AI_notes/policies/toy_example_policy.md` still says the host route's inner product is the sum of the
double products (section 4, the PCG reconstruction's item).

**What it means, in short.** The PCG toy's host inner product is now SIMPLE's float32 line sums added in double. It
is accurate to about 1e-8 against the double sum, the solve's iterates move only in the last digits and stay well
inside every frozen value, and the result still does not depend on the team. The ledger now says what the toy keeps
different in the PCG: no `mres_at_exit`, no `d_raw`, and serial density statistics.

### Phase 3: the PCG toy accumulates (2026-12-02, 01:27 to 01:50 EST, the M5 Ultra)

Base `8f3106c` with Phases 0 to 2. SIMPLE read at `5cab4f524`: `simple_reconstructor_pcg.f90` (`prep_particles`,
`set_sym`, `begin_accum`, `accumulate_batch`, `accumulate_rhs_density`, `accumulate_walk`, `range_layout`,
`walk_range`, `prepare_fused_planes`, `get_raw_accum`, `PCG_ACC_CHUNK_BYTES`), `simple_pcg_lattice.f90` (the slab and
range helpers, `row_k_interval`, the four scatters, `rim_row_start`), `simple_kbinterpol.f90` (`apod_fast`,
`apod_mat_3d_fast`), its tester submodule and the plan `pcg_batch_accumulation.md` that `d1354c82f` cites (the
ownership by ranges, the order replayed, the chunk's bytes, the layout by equal work with one range per thread).
Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase3/`.

**Files changed.** `src/test/toys/recon/mlxf_toy_reconstructor_pcg_accum.f90` (new: the accumulation, a host
submodule); `mlxf_toy_reconstructor_pcg.f90` (the lattice's members, the particles, the open accumulators, the
bindings and the interfaces; `end_accum` folds the open accumulators first, `set_raw_accum` drops them);
`mlxf_toy_reconstructor_pcg_tester.f90` and `_tester_solve.f90` (the tests); `src/test/framework/mlxf_test_defs.f90`
(`PCG_ACC_CHUNK_BYTES` and the window polynomial's coefficients, *read* from SIMPLE; the gate `accumulators`; the
fixture's plane record); `src/test/oracles/mlxf_oracle_recon_fixture.f90` (its plane j handed out, no formula
changed); `src/test/toys/recon/recon.inf`; `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` (the submodule a host
file); `test/offstate/mlxf_offstate_exec.f90` (the refusal of `begin_accum` without a reconstructor; the project takes
the new file from the seam ledger); `AI_notes/policies/toy_example_policy.md` and `AI_notes/policies/test_environment_policy.md`
(the accumulation; the toy policy's sentence on the host inner product, stale since Phase 2, corrected with it);
`AI_notes/specification/code_base_map.md` (regenerated).

**The dummy lists** (*read*; the ledger's lines mirrored, the differences declared in its comment):

| member | SIMPLE at `5cab4f524` | the toy |
| --- | --- | --- |
| `prep_particles` | `(self, orientations, use_ctf, inv_sig2, weights)` | `(self, orientations, weights)`: `ori` records; no `use_ctf`, no noise spectrum (decision 20) |
| `set_sym` | `(self, pgrpsyms)` | the same, the toy's `sym` record |
| `begin_accum` | `(self)` | the same; refused on the MLX backend |
| `accumulate_batch` | `(self, y_batch, nb, ifrom, nranges, ranges_used, index_used)` | the same; `y_batch` the toy's prepared `fplane_type` planes |
| `accumulate_walk` | private, `(self, y_batch, nb, ifrom, nranges, idx_force, bounds_force, chunk_max, nr_used, idx_used)` | public, the same list |
| `get_raw_accum` | `(self, b, d)` | the same; refuses with a message where SIMPLE stops |
| `range_layout` | private, `(self, nc, ifc, wc, ac, nr, idx, bounds)` | a submodule procedure, `(self, ch, nr, idx, bounds)`, the chunk a record |
| `walk_range` | private, `(self, nc, ifc, wc, ac, idx, lo, hi, bh, bk, bloc, bacc, dacc)` | `(self, ch, rng, buf, acc)`: the chunk, the range `[idx, lo, hi]`, a thread's buffers, the accumulators |
| `row_k_interval` | `(self, h, rot, idx, flo, fhi, klo, khi)` | `(self, h, rc, f, kr)`: the column's two rows, the interval, the result; SIMPLE's margin |

**Exit items** (acceptance 3 and its plant).

- *The oracle at N = 8, 16 and 32* (`refrozen_release.log`; the per-particle loop's packed accumulators against
  `oracle_recon_lattice` fed the same planes, the largest difference over the largest magnitude of the numerator and
  of the density; *measured*): N = 8: 5.92221e-7, 4.95264e-7, 4.11038e-7 on seeds 1, 2, 3; N = 16: 7.14609e-7,
  5.31522e-7, 1.01660e-6; N = 32: 1.50666e-6, 1.40568e-6, 1.49785e-6.
- *The gate's calibration and its move by decision 9.* `RECON_PCG_TOLERANCES` had no bound for the accumulators, so
  one was measured at N = 8 on seed 1 (5.92221e-7 in Release and in Debug, `calib_release.log`, `calib_debug.log`),
  set by the list's rule to max(2 x 5.92221e-7, the float32 floor 4.76837e-7) = 1.18445e-6 under a ceiling of 1e-5
  (*chosen*, ten times the floor of an accumulation of float32 deposits), and frozen before N = 16 ran. N = 8 and 16
  then passed on every seed; N = 32 missed on all three (`frozen_release.log`): the error grows with the box, as
  float32 sums of more deposits per voxel do (at N = 32 every one of the 128 planes passes through the lattice's
  centre, where the largest magnitude lies). Decision 9: calibrated again by the same rule at the box that missed,
  on seed 1: 2 x 1.50666e-6 = 3.0134e-6, 2.54 times the first value (under 4) and under the ceiling; every box and
  seed passes it, with a margin of 2.0 at N = 32. The order was not decision 9's in one respect: seeds 2 and 3 at
  N = 32 had already run against the first value (both missed it) when the second was set; no number of theirs
  enters it, which is seed 1's alone by the rule. The constant's comment states the rule: twice seed 1's largest
  error over the boxes 8, 16 and 32.
- *The walk's bytes equal the loop's* (`refrozen_release.log`, test `test_accum_walk`, n = 16, 64 planes, c1 and d2):
  at teams of 1, 2, 4 and 16 (the gate caps a team at 4 threads) the loop is the bytes of one thread; the walk over
  forced ranges along both indices (one range, three equal ones, 32 one-layer ranges, one-layer ranges at both ends,
  and in the middle) with chunks of 1, 3, 7 and 64 particles; the walk by its rule with its own range count and with
  three, reporting its ranges and index; the batch given in two calls: every case word for word the loop's. The batch
  walked in reverse differs. The refusals (no open accumulators, a batch outside the particles, ranges that leave a
  layer out, the first index) add nothing.
- *The carried solve*: the fixture's planes accumulated by the walk under its rule, then `end_accum` and the solves,
  against the oracle given its own double accumulators, seeds 1 to 3 (*measured*, frozen values in brackets):
  iterate E 2.31745e-6, 2.17785e-6, 1.97318e-6 and F5 2.09902e-6, 1.91439e-6, 1.83627e-6 (1.673e-5); residual
  history E 5.45369e-8, 4.69522e-8, 7.24258e-8 and F5 4.01823e-8, 4.10062e-8, 6.76070e-8 (4.768e-7); step E
  2.64548e-7, 2.62638e-7, 3.56102e-7 (7.425e-7); start and ship 7.57704e-7, 5.92494e-7, 4.60574e-7 (1.673e-5);
  production's two and five iterations run exactly. Inside the tolerances the solve has today, nothing moved.
- *The device backend refuses with its reason* (`test_accum_refused`, on the CPU device and the GPU): `begin_accum`
  says the accumulation is the host backend's and the MLX backend takes summed accumulators.
- *Every count of the PCG suites not lower:* `reconstructor_pcg` 445 assertions (274 before); every other row of
  `RECON_PCG_TOLERANCES` byte for byte Phase 2's in the log. Every unit area on both devices in both builds passes
  (`counts/`): `unit_kernels` 4,234 on the CPU device and 5,671 on the GPU (Phase 2: 4,064 and 5,501), the rest equal
  (`core` 198 or 199).
- *The plant* (a scratch copy, Release, `plants/`; removed): every range of the walk skipping its wrapping windows
  fails decision 21's bytes in all 104 walk cases (80 forced layouts, 16 by the rule, 8 batches in two calls), and
  the carried solve's gates fail with it (124 of 445 failed).
- *The ledgers and the off-state project:* the submodule is a host file in the seam ledger, which the off-state
  project reads; `scripts/check_toy_offstate.sh --exec` passes (`offstate.log`, its tables byte for byte Phase 0's)
  with the new refusal checked; the mirror ledger's six new lines are mirrored, with the trims declared; rules
  `mirror`, `seam`, `arity` and `defs` pass in `scripts/check_tree.sh`.
- *The common gate:* Debug and Release from the configuration with the new file, warnings as errors (the logs' one
  "warning" line the linker's macOS note, the base's too); the fast gate 13 of 13 in both with the GPU, installed;
  both formatters on the seven Fortran files. `unit_kernels` takes 26.6 s of the Release gate (19.8 s at the base)
  and 52.7 s in Debug (46.7 s), the accumulation's checks at N = 32 the largest part; the gate stays inside its
  60 s budget.

**Decision 10's table.** The PCG's constants are Phase 2's on every route (the host route's errors byte for byte
the same lines); the new gate's numbers are above.

**Decisions taken under delegation.**

1. *`accumulate_walk` is public* (mirrored, SIMPLE's ten dummies, exempt from rule `arity`): the tester forces ranges
   and chunks through it as SIMPLE's tester submodule does; the toy's PCG tester is a module, and decision 12 forbids a
   new tester file. Decision 16 made the same choice for the gridding worker.
2. *`set_sym` and `get_raw_accum` enter as mirrored members* beside decision 20's list: the symmetry copies are part
   of SIMPLE's accumulation (the toy's `sym` record), and the tests read the open accumulators as SIMPLE's do.
3. *The walk's helpers carry their dummies above five in records* (the chunk, a thread's buffers, a window's deposit,
   a range as `[index, lo, hi]`), as rule `arity` asks of a procedure the ledger does not list; they keep SIMPLE's
   names and statements.
4. *The weight multiplies each prepared value once* where SIMPLE splits its square root over the transfer and its
   conjugate: the toy's planes arrive with the transfer applied (decision 20), so the split has nothing to act on.
5. *The gate's measure and ceiling:* the largest difference over the largest magnitude, per accumulator (the
   fixture's own self-check's measure), ceiling 1e-5 (*chosen*).
6. *The oracle is fed through its public interface:* the fixture hands out plane j (rotation, shift, weight, sample
   and CTF) and its record moves to `mlxf_test_defs` (rule `defs`); the toy's prepared planes are made from it in the
   tester, and the oracle given the accumulated fixture is its own double accumulation, not a float32 copy.
7. *SIMPLE's chunk bytes and window polynomial are constants of `mlxf_test_defs`* (mirrored constants), taken as they
   are; the chunk was not tuned.
8. *A sample with both values zero is skipped by `abs(...) > 0` tests* in the place of SIMPLE's `==` on reals (the
   house rule); they differ only for a NaN.
9. *The accessor's record is allocated by the caller before the call,* which silences a false `-Wuninitialized` of
   GCC 16 in Release on its descriptor.
10. *The accumulated solve runs on all three seeds and both systems* (the engine's rules and production's two and five
    iterations), not on one half alone.

**What it means, in short.** The PCG toy now accumulates as SIMPLE's workers do: the per-particle loop over slabs and
the batch walk over ranges, the two equal byte for byte at every team, layout and chunk tried. What it deposits
agrees with the double-precision lattice oracle to about 1.5e-6 at N = 32 and less at the smaller boxes, and a half
accumulated this way solves to the oracle within the tolerances the solve already had. The one number this phase
froze moved once by decision 9, from 1.18e-6 to 3.01e-6, because the error grows with the box.

### Phase 4: the polar host rows (2026-12-02, 01:51 to 01:58 EST, the M5 Ultra)

Base `8f3106c` with Phases 0 to 3. SIMPLE read at `5cab4f524`: `euclid_dists_from_crvec`
(`simple_polarft_corr.f90`), `draw_posterior_row` and `posterior_weights` (`simple_eul_prob_tab_utils.f90`),
`exp_neg_array`, `sum_compensated` and `cumsum_compensated` (`simple_math.f90`), and the plan
`float32_kernels_and_pcg_precond.md` (the probability tables' single-precision conversion, the array exponential).
Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase4/`.

**Files changed.** `src/test/toys/polar/mlxf_toy_polarft_block.f90` (the distances and the draw in SIMPLE's float32
arithmetic; `posterior_weights`, `exp_neg_array`, `sum_compensated`, `cumsum_compensated`);
`mlxf_toy_polarft_calc.f90` (the interface of `euclid_dists_from_crvec`, SIMPLE's dummy list `(n, r, norm, dists)`);
`mlxf_toy_polarft_corr.f90` (its caller); `scripts/toy_mirror.txt` (the polar calculator's comment). The testers did
not need a change: their gates and identities already hold the rows and the draws.

**What changed.** The distances: `1 + r rnorm` in float32 with `rnorm = real(1 / norm)` rounded once, the invalid
marker above `real(POLAR_DIST_MAX)` (it was `1 + r / norm` in double, clamped, then rounded). The draw: the weights
`exp(-temp (d - dmin))` in float32 by SIMPLE's `exp_neg_array` (an argument of 80 for an invalid distance or beyond
the cap, which gives exactly 0), their compensated total and prefixes, the variate rounded to float32 (they were
double exponentials rounded to float32, summed in double, against a double variate).

**Exit items** (acceptance 4).

- *The host rows and the host draw inside their gates on seeds 1 to 3* (*measured*, `kernels_release_cpu.log`,
  `kernels_release_gpu.log`, `counts/`; `unit_kernels` 4,234 of 4,234 on the CPU device and 5,671 of 5,671 on the GPU,
  in both builds). Decision 10's table for the polar rows, before (Phase 0) and after, seeds 1, 2, 3 (Release):

  | what (gate) | before | after |
  | --- | --- | --- |
  | `polarft_host` rows against the ring oracle (4.794e-7) | 2.264e-7, 2.321e-7, 2.770e-7 | 2.486e-7, 2.430e-7, 2.770e-7 |
  | the fill's branches, host against the CPU device (4.794e-7) | 2.819e-7, 2.845e-7, 3.164e-7 | 2.819e-7, 2.845e-7, 2.825e-7 |
  | the same against the GPU | 2.819e-7, 2.825e-7, 2.825e-7 | unchanged |
  | the host lists against the memo oracle (3.948e-7) | 2.197e-7, 2.238e-7, 2.805e-7 | 2.426e-7, 2.238e-7, 2.805e-7 |
  | `polarft_objfun` gate S, Euclidean, host (4.768e-7) | 2.393e-7, 2.980e-7, 3.678e-7 | 2.980e-7, 2.980e-7, 3.678e-7 |
  | the same with FFTW | 2.601e-7, 2.531e-7, 3.456e-7 | 3.074e-7, 2.787e-7, 3.456e-7 |
  | the block through FFTW (`test_block_fft`) | 2.039e-7, 1.776e-7, 2.066e-7 | 1.977e-7, 2.204e-7, 2.066e-7 |
  | gate S, correlation, host (4.978e-7) | 2.489e-7, 2.702e-7, 2.353e-7 | unchanged |

  The device rows are unchanged. No minimising rotation differs from the oracle's, every host draw lies in its
  rotation's cumulative interval of the host's row (the testers' draw check), and no drawn rotation differs between
  the branches. The largest host error, 3.678e-7, is the base's own; no number moved by decision 9.
- *The bit identities hold where they held on the base* (Phase 0's list: none between the host and the CPU device,
  all within one backend): the host's list route against its dense route (entries, rows, the neighbourhood's
  digest), a team of 4 or 24 against one thread, the direct call against the fill, the Euclidean scores against
  `exp(-max(0, d))` of the rows, all asserted and passing. The host tables changed, as the arithmetic must
  (`polarft_host` 114 of 135 lines, `neigh_host` 212 of 402, `strategy3D_host` 109 of 810; the gridding table is the
  base's), are the same bytes over two invocations, and are the off-state program's byte for byte
  (`scripts/check_toy_offstate.sh --exec` passes, `offstate.log`). The new tables are kept as the base of later
  phases (`table_<name>_release.txt`).
- *The common gate:* Debug and Release with warnings as errors (the linker's macOS note only); the fast gate 13 of
  13 in both with the GPU (Release 22.9 s, Debug 52.8 s), installed; `scripts/check_tree.sh` passes; both formatters
  on the three Fortran files.

**Decisions taken under delegation.**

1. *SIMPLE's three `simple_math` procedures are private procedures of the block submodule, under SIMPLE's names,
   dummy lists and arithmetic, declared in the ledger's comment without ledger lines.* Rule `mirror` gives a line
   only to a public member of a toy module standing beside `simple_<stem>`; a toy module beside `simple_math` would be
   a source file of its own, which decision 12 rules out in Part A, and an `addition` line would misname them.
2. *`euclid_dists_from_crvec` takes SIMPLE's dummy list `(n, r, norm, dists)`; `draw_posterior_row` keeps the toy's
   `(dists, temp, w, u, which)`* (SIMPLE's adds `n` and the drawn `dist`, seven dummies): rule `arity` holds a
   procedure the ledger does not list to five, the size comes from the array, and the caller reads `dists(which)`.
   `posterior_weights` takes `(dists, temp, dmin, w)` with SIMPLE's `invalid` as `POLAR_DIST_VALID` (0.1 huge, the
   same value).

**What it means, in short.** The polar host route now converts its rows to distances and draws its rotations with
SIMPLE's single-precision arithmetic, compensated sums and fast exponential. Every row stays inside the gate it had,
the draws stay correct, and every bit identity the host route had still holds; the host tables change in the last
bits, and the build without MLX writes the same new tables.

### Phase 5: Part A's record (2026-12-02, 01:58 to 02:02 EST, the M5 Ultra)

Base `8f3106c` with Phases 0 to 4. Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase5/`.

**Files changed.** `AI_notes/policies/toy_example_policy.md` (the polar calculator's host distances and draw; the
gridding entry, the PCG's inner product and accumulation were written in Phases 1 and 3 as they landed);
`src/test/toys/polar/mlxf_toy_polarft_host_tester.f90` (one comment that still said the host draws with a double
variate: added to the file table's row of this phase first, since describing the forms as they are is this phase's
scope); this Progress entry. `AI_notes/policies/test_environment_policy.md` and `AI_notes/specification/code_base_map.md` needed nothing
further (both current since Phase 3; the generator rewrites nothing).

**Exit items.**

- *The common gate:* Debug and Release rebuilt with warnings as errors (the linker's macOS note only); the fast gate
  13 of 13 in both with the GPU (Release 22.8 s, Debug 53.0 s; `gate_*.log`), installed; `scripts/check_tree.sh`
  passes; both formatters on the one Fortran file; `scripts/check_toy_offstate.sh --exec` passes (`offstate.log`).
- *Part A's record:* below.

**Part A, what changed** (Phases 1 to 4; each phase's entry above has its evidence):

1. The gridding reconstructor's batch entry is SIMPLE's `insert_planes_batch(self, se, os, fpls, ws, nslabs, axis)`
   with SIMPLE's slab rule and constants (`REC_SLABS_PER_THR = 2`, `REC_SLAB_MAX_LOAD = 1.5`, `REC_SLAB_MIN_THR = 2`);
   the worker `insert_planes_slabs` is public with a `slab_layout` record. The bytes are the plane by plane loop's
   at every team and layout tried, and the host tables are the base's.
2. The PCG toy's host inner product is SIMPLE's float32 line sums added in double; the ledger declares
   `mres_at_exit`, `d_raw` and the serial density statistics.
3. The PCG toy accumulates prepared planes on the host route (the new submodule
   `mlxf_toy_reconstructor_pcg_accum`): SIMPLE's per-particle loop and batch walk, equal word for word, within the
   lattice oracle at N = 8, 16 and 32, and an accumulated half solves within today's tolerances.
4. The polar host rows' distances and draw are SIMPLE's float32 arithmetic with its fast exponential and
   compensated sums.

**Every number Part A moved by decision 9:** one. The accumulators' gate of `RECON_PCG_TOLERANCES` (new in Phase 3,
not a number of the base): frozen at 1.18445e-6 from N = 8 (twice seed 1's 5.92221e-7), missed at N = 32 (1.50666e-6
on seed 1), calibrated again by the same rule to 3.0134e-6 (2.54 times). No frozen number of the base moved: every
row of decision 10's table stayed inside its value (the PCG's host dot rose from 0 to 1.38e-8 against 4.77e-7, the
polar host rows' largest error is the base's 3.678e-7).

**For Phase 17: the sentences of the pages that Part A made stale** (by page and line at this tree):

- `07_projection_and_insertion.md`, lines 151 to 152: "The volume is cut along its last index into slabs of 8
  voxels" → SIMPLE's rule: the second or third index chosen per batch from the planes' normals, `min(n/3, 2 team)`
  slabs of equal thickness, the plane by plane loop under two threads or where the heaviest slab is estimated above
  1.5 times a thread's share.
- the same page, lines 157 to 159: "with 1, 2, 3, 10 and 30 threads" → 1, 2, 3, 4, 10 and 30, plus the worker forced
  on both axes and unequal layouts, and the rule's cases (near-top views, side views, batches it cannot balance).
- the same page, lines 161 to 168: "A team of one or two threads therefore keeps the plane by plane loop, and teams
  from three threads use slabs ... 8 voxels was the fastest" → the measurements of the toy's former rule; the rule is
  now SIMPLE's, and at the workflow sizes it takes slabs at 8 and 10 threads and at 30 threads for box 160, the plane
  by plane loop at 30 threads for box 64 (Phase 1's entry). The timing sentences take Phase 17's measurements.
- `12_determinism.md`, line 52 (the row "Insertion, the host route"): "teams of 1, 2, 3, 10 and 30 threads" → 1,
  2, 3, 4, 10 and 30, the forced layouts and the rule's cases; and a new row for the PCG accumulation (the walk
  against the loop word for word at teams 1, 2, 4 and 16, forced ranges, chunks, the rule, two calls, c1 and d2; the
  batch in reverse as the control).
- `13_cpu_and_gpu.md`, line 256: "The insertion's batch loop over slabs is the toy's: SIMPLE inserts plane by plane,
  and its insertion was not measured" → SIMPLE has the same batch entry and slab rule since `5cab4f524`; its time is
  still not measured here. Line 229 ("26,000 plane copies a second on the CPU route") and the `insert` and `pcg` rows
  take Phase 17's measurements.
- `09_pcg_reconstruction.md`, line 17: "The inputs are the master process's raw packed accumulators" → also the host
  route's own accumulation of prepared planes (the per-particle loop and the batch walk, folded at `end_accum`),
  judged against the lattice oracle (the gate and its numbers above).
- `11_precision.md`, lines 31 to 32: "against SIMPLE's own arithmetic (the host's double sum of double products ...)"
  → SIMPLE's host inner product is now the float32 line sums added in double, which the toy's host route has (error
  1.38e-8 on the small fixture against the double sum); the measurement's reference is the double sum, not SIMPLE's
  arithmetic. Line 6 ("inner products ... in double on purpose") needs the same nuance.
- the same page, line 213: "the PCG oracle receives the accumulators rounded once to float32" → still so where the
  accumulators are handed over; an accumulated half is judged against the oracle's own double accumulation.
- the same page, around line 163 (the polar host route at the float32 floor): unchanged in substance; the host
  route's distances are now float32 throughout with the reciprocal rounded once, which the sentence may name.
- Outside Phase 17's pages: `06_polar_matching.md` (the posterior draw, lines 30 to 33) describes the draw without
  its precision and needs no change; it is not in the file table.

**Decisions taken under delegation.** The tester comment above, added to this phase's row.

**What it means, in short.** Part A is complete: the host routes of the gridding insertion, the PCG (its inner
product and now its accumulation) and the polar rows take SIMPLE's forms at `5cab4f524`, every identity the toys had
holds, no frozen number of the base moved, and the policies describe the forms as they are. The pages of
`docs/algorithms/` wait for Phase 17, with the sentences listed here.

### Phase 10: the base of the device forms (2026-12-02, 02:02 to 02:30 EST, the M5 Ultra)

Base `8f3106c` with Part A (Phases 0 to 5). No file changed but this Progress entry. Evidence under
`/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase10/`.

**The executable after Part A:** the Release tree as Phase 5 left it, kept as
`scratch/keep/exe/mlxf_test_exec_phase10_partA_release`, SHA-256
`6057d18faeeea26dfccc380b1594b99f3f1f514c4434180a31ba429798c900b7` (`keep/exe/SHA256SUMS`, beside Phase 0's).

**Decision 10's table for every constant of section 2** (*measured* with that executable, `unit_kernels` on the CPU
device and on the GPU, 4,234 and 5,671 assertions passed; `kernels_cpu.log`, `kernels_gpu.log`). The full table, one
row per suite, route, quantity and seed, is `errors_before_partB.tsv` (815 rows; `keep/scripts/extract_errors.py`
makes it from the logs) and, condensed, `partB_table_before.txt`; this is the "before" of Phases 12 to 15. The
PCG's rows are Phase 3's line for line and the polar rows Phase 4's (compared, the same). The constants Part B can
touch, the largest of seeds 1, 2, 3 per route (each seed is in the files):

| constant | host | CPU device | GPU graph | GPU fused |
| --- | --- | --- | --- | --- |
| `CARTFT_OBJ_ERR` (Euclidean; correlation) | 1.621e-7; 4.411e-8 | 2.012e-7; 7.268e-8 | 2.897e-7; 8.243e-8 | 3.083e-7; 9.041e-8 |
| `CARTFT_GRAD_ERR` | 1.162e-7; 5.161e-8 | 1.038e-7; 1.003e-7 | 1.753e-7; 1.383e-7 | 1.688e-7; 1.463e-7 |
| `CARTFT_MAT_ERR` (the matrix; its scale) | 6.797e-7; 5.317e-7 | 1.004e-6; 8.670e-7 | 1.329e-6; 1.044e-6 | 1.443e-6; 1.141e-6 |
| `CARTFT_PRED_ERR` (local; global) | 1.496e-6; 2.021e-7 | 3.145e-6; 3.948e-7 | in the files | in the files |
| `CARTFT_REC_ROT`, `_SHIFT` (Euclidean recovery) | 2.144e-7, 1.748e-7 | 2.179e-7, 2.170e-7 | 4.502e-7, 3.838e-7 | 4.939e-7, 4.918e-7 |
| `CARTFT_CEIL_REC_CC` (correlation recovery: rotation, shift) | 3.323e-4, 2.754e-4 | 1.372e-4, 1.904e-4 | 7.081e-5, 2.559e-5 | |
| `CARTFT_NOISY_` (Euclidean, correlation; rotation and shift) | 1.062e-7, 8.572e-8; 3.821e-8, 6.472e-8 | 1.025e-7, 1.236e-7; 1.102e-7, 1.122e-7 | 1.134e-7, 2.673e-7; 2.345e-7, 2.052e-7 | 1.193e-7, 2.870e-7; 1.631e-7, 2.092e-7 |
| `POLAR_MAP_CAP_VAR`, `_LOG` (shift maps: variance; log evidence) | | 5.827e-7; 1.715e-6 | 6.768e-7; 1.677e-6 | |
| `POLAR_CONT_SECT_ERR` (section; tilt derivatives) | 4.622e-7; 5.690e-7 | 4.787e-7; 5.359e-7 | 4.949e-7; 7.637e-7 | 4.949e-7; 7.637e-7 |
| `POLAR_CONT_TERM_ERR` (the three solves' terms, largest) | 3.208e-7 | 3.491e-7 | 5.651e-7 | 5.651e-7 |
| the joint and view solves' recovery (shift, rotation) | 1.348e-4, 3.728e-4 | 6.304e-5, 6.168e-5 | 3.809e-4, 6.511e-4 | 9.346e-5, 2.398e-4 |

**Section 2's rows that Part B edits, against SIMPLE at `5cab4f524`** (*read*, by a reader and checked against the
toy's files by this session; every premise holds, two with a precision):

- *The Cartesian calculator (`pose_normal_terms`, `df7810e2f`, `0d09faf75`).* SIMPLE's Euclidean route sums 23
  float32 terms per pixel in blocks of `CART_POSE_BLOCK = 64` pixel-table entries, each block added in double, in
  passes of at most `CART_POSE_CHUNK = 256` pixels; the DC pixel and the finaliser in double. Its correlation route
  is the residual form of SIMPLE's plan `cont_cc_residual_kernel.md` (ruled, implemented by `0d09faf75`): a first pass
  of the model's power in 64-pixel float32 blocks added in double; the model and the observation each scaled to unit
  power by a reciprocal rounded once; 27 sums of the residual r = n - x and of n (|r|^2, Re(J_a^* r), the shift's
  two, Re(J_a^* n), the 15 Gauss-Newton entries, three weighted cross and power terms), corrected in double for the
  rounded scales; the objective |r|^2 / 2, the gradient and matrix from it. The toy has the same member name and
  dummies (`self` intent(inout), `shell_residual` assumed-shape) and the naive correlation form (`1 - x.m /
  sqrt(power m2)`) on all three routes, with 27 sums of another set. *Precision on the premise:* "the Euclidean sums as
  float32 partials per 64 pixels" is SIMPLE's; the toy has three other forms of the sums: the host adds each
  pixel's float32 terms into double at once (no block), the graph sums `CARTFT_PARTIALS = 32` partials of npix / 32
  pixels in float32 and adds them in double, and the fused kernel keeps a compensated float32 sum per thread over
  strided pixels, reduced by SIMD group into one float32 partial. Phase 12 gives the host SIMPLE's 64-pixel blocks
  (decision 24); the graph's and the fused form's partials are their own and are kept.
- *The stops (`289afa538`).* `CARTFT_LM_RELATIVE_TOL = 3e-5` (`simple_defs_cartft.f90`) is set as both
  `predicted_tol` and `accepted_tol` of the LM options in SIMPLE's `refine_shift` and `refine_joint`: relative changes
  of the objective (a predicted reduction below it ends the solve unevaluated; an accepted step whose relative
  reduction is below it ends it); the first-order stop (1e-8) and the engine's defaults (1e-6) do not move. The toy's
  `refine_pose_batch` inherits the defaults 1e-6 from `lm_options` of `mlxf_test_defs`, the fixture's reference solve
  too, and the oracle's `pose_solve` (`mlxf_oracle_pose.f90`) has its own `PRED_STOP` and `REL_STOP` of 1e-6.
  *Precision:* the toy has one solve (`refine_pose`/`refine_pose_batch`, the shift and the joint by the active mask)
  where SIMPLE has two members; the stop goes where the toy's solve sets its options.
- *The shift maps (`shiftmap_draw`, `df7810e2f`, `54ce3e098`).* SIMPLE removes each rotation's largest cross term
  and the smallest row loss before rounding to float32 (the cells hold small non-negative differences), takes the
  maximum per magnitude and the first cell equal to it as the mode, weights by `exp_neg_array` with a cut at 40,
  sums rows with `sum_compensated` and adds the rows in double, takes the width's moments about the physical mode
  (centred), and restores the removed constant only in the log evidence. The toy's three graphs build the full loss
  in float32, subtract one maximum, sum uncompensated float32 weights and moments about the origin (the uncentred
  variance), and take `logsumexp` for the evidence; the toy has no draw.
- *The rim of the disk (`minimize_joint`, `fbd0050ed`).* SIMPLE's joint solve is valid when finite and inside the
  box; a solution at or beyond the disk's rim (`shift_pinned_at_disk`, relative tolerance 1e-3) is not improved and
  returns the seed; its tester asserts both. The toy (same twelve dummies) still makes an out-of-disk solution
  invalid (`joint_end`), and its tester asserts that.

**Decision 11's first bracket** (*measured*; `bracket1/`, its command line in `command.txt`, every invocation's
records, summaries and the machine's state before and after in `<workflow>_<arm>.state`, the files' SHA-256 in
`bracket1_SHA256SUMS`). Each workflow by `scripts/run_workflow.sh` at its defaults (3 parts of 10 threads, `size=bench`,
9 passes), `mode=cpu`: Phase 0's executable, this one, Phase 0's again, back to back. Seconds per pass, the median of
two invocations each:

| workflow | base | after Part A | base again | bases apart | after Part A over the bases' mean |
| --- | --- | --- | --- | --- | --- |
| `insert` | 0.2266 | 0.2578 | 0.2291 | 1.1 % | 1.131 |
| `pcg` | 0.7653 | 0.6035 | 0.7655 | 0.03 % | 0.789 |
| `match` | 6.960 | 7.581 | 6.960 | 0.0 % | 1.089 |
| `pose` | 5.847 | 5.811 | 5.840 | 0.1 % | 0.994 |

Every bracket judges (its bases within 5 %). Where the time went (the profile pass's stages): `pcg`'s solves, 0.1887
and 0.4423 s at 2 and 5 iterations on the base against 0.1373 and 0.3278 s (the host inner product's lines summed by
the team, where the base summed double products on one thread); `insert`'s `insert_planes_batch`, 0.2047 and 0.1995
s against 0.2199 s (SIMPLE's slab rule: at a part's 10 threads 20 slabs on the axis its estimate picks, where the
former rule cut 21 slabs of 8 layers along the last index, plus the rule's estimate over the batch); `match`'s
`fill_tab`, 6.922 and 6.858 s against 7.519 s (the draw's float32 weights of every rotation by the fast exponential,
the compensated total and prefixes, where the former draw took an exponential only of weights inside the cut).
`pose` is the same code before and after and agrees to 0.6 %. The load was the run's own; macOS's
`mediaanalysisd` took 1.6 to 1.9 cores at most step boundaries of both arms alike (recorded, not waited out); no
thermal or performance warning was recorded. The GPU forms are unchanged by Part A and were not timed here. Times
pass or fail nothing.

**Decisions taken under delegation.** The bracket ran `mode=cpu`: Part A changed host routes only, and the GPU arms
would time unchanged code; Phase 17 times both modes.

**What it means, in short.** The base of Part B is recorded: the after-Part-A executable is kept, every constant
Part B can touch has its errors on seeds 1 to 3 on every route and form, and the four rows Part B edits read as the
plan says. Part A's host forms make the PCG solve about a fifth faster, and the insertion and the polar fill 13 %
and 9 % slower on the M5 at three parts of ten threads; the slower two are the price of SIMPLE's forms, which the
toy now has.

### Phase 11: the pull against the slabs (2026-12-02, to 02:32 EST, the M5 Ultra)

Base `8f3106c` with Part A and Phase 10. Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase11/`.

**Files changed.** `src/test/toys/recon/mlxf_toy_reconstructor_tester.f90`: in `test_batch_split` (sub-suite
`reconstructor_n16`, the pull on the GPU) the host route's comparison, printed and not judged before, now runs the
host batch with a team of `REVERSE_TEAM` = 4 threads, prints the slabs and the index the entry reports, asserts that
it took slabs, and asserts that 0 words differ from the pull.

**Exit items** (acceptance 5 with its plant).

- *The size and team take slabs* (*measured*, `n16_gpu.log`): the seeded fixture at n = 16 (seed 1, half 0, a
  twofold axis) with a team of 4: "the host route's batch with a team of 4 takes 7 slabs on index 2" (the rule's
  `min(n/3, 2 team)` = 7, as Phase 1 measured for this case), asserted.
- *The pull's bytes are the host route's through slabs:* 0 voxels of 6,174 differ (numerator and density), asserted;
  `reconstructor_n16` 257 of 257 on the GPU. The graph form, which is not held to it, differs in 2,990 (reported).
- *The plant* (a scratch copy, Release, `plant/`; removed): the pull's largest density word moved by one unit in the
  last place (`nearest`) after the copy to the host fails exactly the new assertion ("voxels whose bits differ from
  it: 1"; 1 of 257 failed).
- *`mode=agree` for `insert` and `pcg` at `nthr=10`* (`agree/agree_insert.log`, `agree/agree_pcg.log`; the bench's
  default for the mode, `size=small`, one part): `insert`, "words whose bits differ: stored halves 0, corrected
  halves 0, of 811008", 4 of 4; `pcg`, 4 of 4 (its line on `IEEE_UNDERFLOW_FLAG` as the policy says). At this size,
  team and part every batch of the host route takes 20 slabs (Phase 1's `workflow_slabs/small_n10.slabs.txt`, the same
  setting), so the agreement holds through slabs.
- *The common gate:* Debug and Release with warnings as errors (the linker's note only); the fast gate 13 of 13 in
  both with the GPU (Release 22.6 s, Debug 53.4 s), installed; `scripts/check_tree.sh` passes; both formatters on
  the tester; every unit area on both devices passes in Release (`counts/`), `unit_kernels` on the GPU 5,673 (two
  more: the new assertions run where the pull runs), the rest as in Phase 4 (`core` 198 or 199);
  `scripts/check_toy_offstate.sh --exec` passes.

**For Phase 17:** `AI_notes/policies/test_environment_policy.md`'s line on `reconstructor_n16` ("the pull's batch splits
and tile shapes") can name the pull held to the host route's batch by slabs, word for word.

**Decisions taken under delegation.** The team of the host batch is `REVERSE_TEAM` (4), the tester's constant for a
team the rule gives slabs at n = 16, so that one constant states it.

**What it means, in short.** The GPU's pull is now asserted to give, word for word, what the host route's batch
gives when it runs by slabs under SIMPLE's rule; a one-unit change of one word is caught, and both workflow
agreements hold at ten threads with slabs.

### Phase 12: the Cartesian calculator (2026-12-02, 02:32 to 02:50 EST, the M5 Ultra)

Base `8f3106c` with Part A, Phases 10 and 11. Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase12/`.
Read first: `pose_normal_terms` and its helpers at `5cab4f524`, with `df7810e2f` and `0d09faf75` (*read*).

**Files changed** (all in the phase's rows of the file table).

- `src/test/toys/cartft/mlxf_toy_cartft_calc.f90`: the host sums rewritten. The Euclidean route sums its 23 terms
  in float32 partials per `CART_POSE_BLOCK` = 64 in-band pixels of the half plane (the toy's loop order), each block
  doubled and added in double; the centre pixel in double. The correlation route is SIMPLE's residual form: the
  model's power first (float32 per 64-pixel block, added in double, the centre in double), the two scales
  `real(1/sqrt(P))` and `real(1/sqrt(power))` rounded once, then the 27 residual sums per 64-pixel block, SIMPLE's
  correction for the rounded scales in double, and the residual finaliser (`finalize_cc_residual_terms`, which
  replaces the normal-form finaliser for the host and the device forms). The device's 29 sums are corrected on the
  host by `cc_device_layout`; the entries' rows gain a ninth, the observation's scale. `NSUM_CC` 27 to 29.
- `src/test/toys/cartft/mlxf_toy_cartft_workspace.f90`: the graph's correlation tile in the residual form (the
  model's scale `1/sqrt(sum |M|^2 w)` on the device, the observation's from row 9), sums 28 (the model's power)
  and 29 (the model's scale, carried by the first pixel alone).
- `src/test/toys/cartft/mlxf_toy_cartft_workspace_fused.f90`: the entry stride 9 in both heads; a first pass
  (`POWER`, `CUDA_POWER`) for the model's power, reduced by SIMD group (warp) and one thread, the scale rounded once;
  the correlation branch in the residual form in the Metal and CUDA sources; sources `HEAD//POWER//PIXEL//TREE`
  and `CUDA_HEAD//CUDA_POWER//CUDA_PIXEL//CUDA_TREE`.
- `src/test/framework/mlxf_test_defs.f90`: `CART_POSE_BLOCK` = 64 (SIMPLE's); three calibrations moved by
  decision 9 (below); the tolerances' comment names the host route among the forms whose seed-1 maximum is frozen.
- `scripts/toy_mirror.txt`: a comment in the Cartesian calculator's section: the residual form, the host's blocks,
  the two gathers of the host's correlation, the device forms' two passes and layout.

**Order and judgement of each step** (decision 24's order; each judged before the next began).

1. *Host* (`host_step_cartft_calc.log`, `host_step_cartft_pose_opt.log`): every correlation check passed; the
   Euclidean host objective missed its frozen bound on seed 1 (2.718e-7 against 2.372e-7), left to decision 9 after
   the last form.
2. *Graph* (`graph_step_calc_cpu.log`, `graph_step_calc_gpu.log`): the correlation passed on both devices; the
   fused correlation failed, as expected before its step.
3. *Fused, Metal* (`fused_build_release.log`, `fused_step_calc_gpu.log`): the fused correlation passed on the GPU
   (objective 6.735e-8, gradient 1.111e-7, matrix 7.212e-7, scale 5.147e-7 on seed 1); the only failure left was
   step 1's.
4. *Fused, CUDA* (not compiled here, decision 24): read line by line against the Metal source (the same terms, a
   warp shuffle for `simd_sum`, `__syncthreads` for the barriers, `1.0f / sqrtf`, every multiply feeding an add or
   subtract `__fmul_rn`); `scripts/check_tree.sh` passes, rule `kcontract` included (`check_tree_fused.log`).

**Decision 9** (*measured*, seed 1, Release, `errors_after.tsv` from `final_*.log`; the rule of the constants'
line: the largest seed-1 error over both devices and both objectives, the host route included because the tester
holds it to the numbers themselves). Frozen from the seed-1 values alone. The suites print seeds 2 and 3 in the
same invocation, but those were judged only by the rerun after the freeze (`final2_*`).

| constant | old | measured (where) | new | ratio |
| --- | --- | --- | --- | --- |
| `CARTFT_OBJ_ERR` | 2.371977086e-7 | 2.718100659e-7 (host, Euclidean) | 2.718100659e-7 | 1.146 |
| `CARTFT_MAT_ERR` | 1.004261184e-6 | 1.004509048e-6 (CPU graph, correlation) | 1.004509048e-6 | 1.0002 |
| `CARTFT_NOISY_ROT` | 1.102257080e-7 | 1.259594049e-7 (CPU graph, correlation) | 1.259594049e-7 | 1.143 |

Met and kept: `CARTFT_PRED_ERR`, `_PRED_GLOBAL_ERR`, `_GRAD_ERR` (largest 1.264699384e-7, the GPU graph's
Euclidean, unchanged), `_SCALE_ERR` (8.670418560e-7, the CPU graph's correlation, the same as Phase 10's: the
tenth digit is the print's rounding, not this phase's), `_N64_ERR` and `_N64_GLOBAL_ERR` (8.797353025e-6 and
7.884616913e-7, equal to the frozen values; `final_cartft_calc_n64_*.log`), `_BENCH_ERR` and `_BENCH_GLOBAL_ERR`
(`suite=accuracy` seed 1 on both devices, base and current: the folded measure is the prediction's, unchanged,
2.378e-5 and 1.777e-6; the correlation's objective 1.715e-7 to 1.826e-7 on the GPU, 1.435e-7 to 1.931e-7 on the CPU;
`bench_acc_*.log`), `_REC_ROT`, `_REC_SHIFT` (Euclidean, unchanged), `_NOISY_SHIFT` (2.673065558e-7, unchanged).
No value moved by more than 4 times; none stopped.

**Decision 10's table after the phase** (*measured*, Release, `unit_kernels` suites `cartft_calc`, `cartft_pose_opt`
on both devices; the largest of seeds 1, 2, 3 per route; per seed in `table_d10.txt`, against Phase 10's
`errors_before_partB.tsv`):

| constant | host | CPU device | GPU graph | GPU fused |
| --- | --- | --- | --- | --- |
| `CARTFT_OBJ_ERR` (Euclidean; correlation) | 2.718e-7; 1.181e-7 | 2.012e-7; 6.552e-8 | 2.897e-7; 8.427e-8 | 3.083e-7; 1.344e-7 |
| `CARTFT_GRAD_ERR` | 1.233e-7; 9.461e-8 | 1.038e-7; 9.898e-8 | 1.753e-7; 1.351e-7 | 1.688e-7; 1.311e-7 |
| `CARTFT_MAT_ERR` (Euclidean; correlation) | 6.086e-7; 1.225e-6 | 7.535e-7; 1.005e-6 | 1.329e-6; 9.669e-7 | 1.443e-6; 1.333e-6 |
| `CARTFT_SCALE_ERR` (Euclidean; correlation) | 5.999e-7; 1.140e-6 | 3.119e-7; 8.670e-7 | 1.044e-6; 6.781e-7 | 1.141e-6; 1.058e-6 |
| `CARTFT_PRED_ERR` (local; global) | 1.496e-6; 2.021e-7 | 3.145e-6; 3.948e-7 | 4.682e-6; 4.541e-7 | in the files |
| `CARTFT_REC_ROT`, `_SHIFT` (Euclidean recovery) | 1.187e-7, 1.141e-7 | 2.179e-7, 2.170e-7 | 4.502e-7, 3.838e-7 | 4.939e-7, 4.918e-7 |
| `CARTFT_CEIL_REC_CC` (correlation recovery: rotation, shift) | 9.395e-8, 7.401e-8 | 8.307e-8, 1.535e-7 | 1.223e-7, 2.403e-7 | 8.776e-8, 1.979e-7 |
| `CARTFT_NOISY_` (Euclidean; correlation: rotation, shift) | 8.940e-8, 1.008e-7; 7.177e-8, 1.028e-7 | 1.025e-7, 1.236e-7; 1.260e-7, 1.858e-7 | 1.134e-7, 2.673e-7; 1.088e-7, 2.251e-7 | 1.193e-7, 2.870e-7; 8.917e-8, 1.628e-7 |

The correlation's recovery line does not name its form, so `extract_errors.py` merges the GPU's graph and fused
runs; the fused column is read from the log, and Phase 10's GPU numbers for it (6.070e-4, 8.621e-4 on seed 1) were
the fused form's. The device forms' Euclidean rows are Phase 10's digit for digit (their arithmetic did not change). The host's
Euclidean terms grew by up to 3.3 times (scale on seed 1, 1.836e-7 to 5.999e-7): float32 partials of 64 pixels
where the toy summed in double, which is SIMPLE's arithmetic. The correlation's noise-free recovery error, as
large as 8.6e-4 in Phase 10's files (the fused form's shift on seed 1), is at most 2.4e-7 on every route and seed:
the residual form removes the cancellation of `1 - cc` that the fixed ceiling of 1e-3 was set for.

**Exit items** (acceptance 6).

- *The suites on both devices, the fused forms on the GPU* (`final2.txt`): `cartft_calc`, `cartft_pose_opt` and the
  named `cartft_calc_n64` pass on the CPU device and the GPU in Release and in Debug (12 of 12 invocations, rc 0).
- *Every calibration met or moved by decision 9:* the table above; the host's assertions on seed 1 pass with the
  moved numbers (`d9_check_calc_cpu.log`, 209 of 209).
- *The solves' repeatability gates unchanged:* no repeatability check was edited; they pass in the runs above
  (the fused digests are printed, `cc 02FC7644F09D2B51` on the GPU).
- *The common gate:* `scripts/check_tree.sh` passes (`check_tree_final.log`); both formatters on the four Fortran
  files; Debug and Release built with 0 warnings; the fast gate 13 of 13 in both with the GPU (Release 23.1 s,
  Debug 53.3 s), installed (`gate_*.log`); every unit area on both devices passes in Release (`counts/`),
  `unit_kernels` 4,234 on the CPU and 5,673 on the GPU (Phase 11's counts); `scripts/check_toy_offstate.sh --exec`
  passes (`offstate.log`).

**For Phase 17:** `AI_notes/policies/toy_example_policy.md`'s host sentence on `pose_normal_terms` ("the 23 or 27 sums
in double precision, SIMPLE's finalisers") is now SIMPLE's float32 partials per 64 pixels added in double, the
correlation in the residual form; `docs/algorithms/08_pose_refinement.md` and `11_precision.md` likewise, and the
correlation's recovery numbers above.

**Decisions taken under delegation.**

- The device forms get the observation's scale as a ninth row of the entries and compute the model's power and
  scale themselves, returned as two more sums (the power with the pixel's weight, the scale on the first pixel
  only); the host applies SIMPLE's correction for the rounded scales to them. The device's pixel table holds the
  centre with weight one, so the model at unit norm has a weighted power of one there.
- The host's correlation gathers each pixel twice (the power, then the sums) instead of keeping a per-thread
  buffer of the first pass: the team's loop allocates nothing. Recorded in the mirror ledger's comment.
- Decision 9's maximum includes the host route, because the tester holds the host to the frozen numbers themselves
  on seed 1; the constants' comment says so.
- The device forms' partials stay their own (one partial per SIMD group or tile, as before); only the host takes
  SIMPLE's 64-pixel blocks.

**Proposals (not applied).** The correlation's noise-free recovery now sits near 1e-7 on every route; the owner may
freeze it as the Euclidean's is, in place of the fixed ceiling 1e-3 (an owner's ruling, not this run's).

**What it means, in short.** The Cartesian calculator's correlation now uses SIMPLE's residual form on the host, in
the graph and in the fused kernel (Metal run, CUDA written and checked by reading), and the host's sums are SIMPLE's
float32 blocks of 64 pixels. Every suite passes on both devices. Three frozen numbers moved by at most 1.15 times,
and the correlation's largest pose-recovery error fell from 8.6e-4 to 2.4e-7.

### Phase 13: the stops (2026-12-02, 02:50 to 02:57 EST, the M5 Ultra)

Base `8f3106c` with Part A and Phases 10 to 12. Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase13/`.
Read first: SIMPLE's `289afa538` and its two files at `5cab4f524` (unchanged since): `CARTFT_LM_RELATIVE_TOL =
3e-5` (`simple_defs_cartft.f90`) set as `predicted_tol` and `accepted_tol` in `refine_shift` and `refine_joint` (*read*).

**Files changed.**

- `src/test/framework/mlxf_test_defs.f90`: `CARTFT_LM_RELATIVE_TOL = 3e-5` under SIMPLE's name, with its reason; the
  engine's defaults in `lm_options` (1e-6) stay.
- `src/test/toys/cartft/mlxf_toy_cartft_pose_opt.f90`: `refine_pose_batch` sets both tolerances to the constant,
  where the toy's one solve sets its options (SIMPLE's two members are the shift and the joint by the active mask).
- `src/test/toys/cartft/mlxf_cartft_fixture.f90`: the reference solve (SIMPLE's rules fed the oracle's terms, which
  selects the recovery starts) sets the same two tolerances.
- `src/test/oracles/mlxf_oracle_pose.f90`, the ruled oracle change: `PRED_STOP` and `REL_STOP` are the constant
  (1e-6 before); the self-check that replays the solve's rules on its trace reads `PRED_STOP` where it had the
  literal 1e-6 (a comment and two comparisons). No formula changes. The file is added to the table's row for this
  phase: the oracle's solve is in it, and its self-check replays the stop.
- `scripts/toy_mirror.txt`: a comment in the optimizer's section: the stops, where the toy sets them, and the two
  reference solves that take them.

**What the stops do** (*measured*, `step1_*.log` against Phase 12's `final2_Release_*.log`): every noisy solve of
`cartft_pose_opt` and many noise-free ones end one or two passes earlier (for example the noisy Euclidean host
solves on seed 1, passes 5 6 4 5 to 5 5 4 4); every transaction still commits. The noise-free recoveries are the same
to every printed digit on every route, seed and objective: near a zero residual the predicted and the accepted
reductions are of the objective's own size, so neither relative stop can end the solve. The oracle's 33 self-checks
print the same numbers as before (`step1_oracle_pose_cpu.log`).

**Decision 9** (*measured*, seed 1, both devices, both objectives, the graph forms, as the constants' line says;
`errors_step1.tsv`, confirmed by `errors_after_final.tsv`):

| constant | frozen | seed 1 now (where) | outcome |
| --- | --- | --- | --- |
| `CARTFT_REC_ROT`, `_REC_SHIFT` | 1.526873134e-7, 2.637782925e-7 | the same values (GPU graph, Euclidean) | met, kept |
| `CARTFT_NOISY_ROT` | 1.259594049e-7 | 7.648577725e-8 (GPU graph, Euclidean) | met, kept |
| `CARTFT_NOISY_SHIFT` | 2.673065556e-7 | 1.797936420e-7 (GPU graph, Euclidean) | met, kept |
| `CARTFT_CEIL_REC_CC` (fixed, not frozen) | 1e-3 | 2.323e-7 (largest, GPU graph shift) | met |

Nothing moved. Seeds 2 and 3 pass at `CARTFT_POSE_FLOOR_FACTOR` (*derived*: among the noisy pair the largest ratio
to the frozen number is the GPU graph's Euclidean rotation on seed 3, 1.768e-7, 1.40 times; the largest of all is
the unchanged fused Euclidean recovery on seed 3, 4.939e-7, 3.23 times, as before this phase).

**Decision 10's table after the phase** (*measured*, Release; largest of seeds 1 to 3 per route; per seed in
`errors_after_final.tsv`). The calculator's rows are Phase 12's line for line (compared: identical); the solver's:

| constant | host | CPU device | GPU graph | GPU fused |
| --- | --- | --- | --- | --- |
| `CARTFT_REC_ROT`, `_SHIFT` (Euclidean recovery) | 1.187e-7, 1.141e-7 | 2.179e-7, 2.170e-7 | 4.502e-7, 3.838e-7 | 4.939e-7, 4.918e-7 |
| `CARTFT_CEIL_REC_CC` (correlation recovery: rotation, shift) | 9.395e-8, 7.401e-8 | 8.307e-8, 1.535e-7 | 1.223e-7, 2.403e-7 | 8.776e-8, 1.979e-7 |
| `CARTFT_NOISY_` (Euclidean; correlation: rotation, shift) | 4.682e-8, 1.008e-7; 7.177e-8, 1.028e-7 | 1.025e-7, 1.236e-7; 1.019e-7, 1.858e-7 | 1.768e-7, 2.137e-7; 6.672e-8, 2.251e-7 | 1.564e-7, 2.236e-7; 1.581e-7, 1.964e-7 |

**Exit items** (acceptance 6).

- *The recovery suites on both devices, the fused forms on the GPU* (`final.txt`): `oracle_pose`, `cartft_calc`,
  `cartft_pose_opt` and the named `cartft_calc_n64` pass on the CPU device and the GPU in Release and in Debug (16 of
  16 invocations, rc 0).
- *Every calibration met or moved by decision 9:* all met (above).
- *The solves' repeatability gates unchanged:* no repeatability check was edited and all pass; the tester's
  `test_solve_alone` (the engine with the oracle's options against the oracle's solve) still takes the oracle's
  accepted steps and ends within 1e-10, without a change to the tester.
- *The pose workflow's agreement* (`agree/agree_pose.log`; `bench_workflow suite=pose mode=agree size=small`): 1,000
  transactions, none refused; rotations recovered within 1.419e-8 (CPU) and 6.160e-8 (GPU) rad, shifts within
  9.261e-8 and 6.625e-7 pixels, against bounds 6.107e-7 and 1.055e-6; the two modes agree. Phase 10's executable on
  the same command (`agree/agree_pose_phase10exe.log`) gives 1.450e-8, 6.160e-8; 8.700e-8, 6.625e-7. The bench
  names the frozen recovery numbers, which did not move, so its file is not edited.
- *The common gate:* `scripts/check_tree.sh` passes; both formatters on the four Fortran files; Debug and Release
  with 0 warnings; the fast gate 13 of 13 in both with the GPU (Release 23.0 s, Debug 53.2 s), installed; every unit
  area on both devices passes in Release (`counts/`; `unit_kernels` 4,234 on the CPU, 5,673 on the GPU);
  `scripts/check_toy_offstate.sh --exec` passes (`offstate.log`).

**For Phase 17:** `docs/algorithms/08_pose_refinement.md` can name the solves' stops (3e-5 of the objective for the
predicted and the accepted reduction) and the passes they save; `AI_notes/policies/test_environment_policy.md`'s line on
`oracle_pose` holds as written.

**Decisions taken under delegation.**

- The oracle takes the constant from `mlxf_test_defs` (oracles already import it) rather than a literal of its own,
  so that the toy and its reference cannot drift apart; its two names `PRED_STOP` and `REL_STOP` stay.
- The fixture's reference solve takes the stops too: it is SIMPLE's solve on the oracle's terms, and it selects the
  noise-free starts the toy is asked to recover.
- `test_solve_alone` was not given the stops: it passes as it stands, since the oracle fixture's solve has a zero
  residual, where neither relative stop can act.

**What it means, in short.** The Cartesian pose solves now stop where SIMPLE's do, at 3e-5 of the objective, in the
toy, in the tester's reference solve and in the oracle's own solve. Noisy solves end a pass or two sooner, the
noise-free recoveries are unchanged, and every frozen number holds.

### Phase 14: the shift maps (2026-12-02, 02:57 to 03:10 EST, the M5 Ultra)

Base `8f3106c` with Part A and Phases 10 to 13. Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase14/`.
Read first: `shiftmap_draw` with its helpers (`cells_max`, `shiftmap_mass`, `shiftmap_row_weights`) at `5cab4f524`
(*read*; `df7810e2f` and `54ce3e098` made it).

**Files changed.** Two files were added to the table's row for this phase before their edit, with this reason: the
first of the four steps removes the shared energy before the loss is rounded, and the toy rounded the loss in the
construction, so the reductions need the construction's parts.

- `src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90`: the three compiled graphs take SIMPLE's steps in
  its order. (1) The log mass from the parts, `cp - t (row_loss - common) + t 2/(nrots pp) (gout - crossbase)`, with
  each rotation's largest cross term and the smallest row loss removed before anything is rounded near one (the
  rows' differences formed as differences of the parts). (2) The mode by the two-pass maximum: each magnitude's
  largest log mass, the first magnitude holding the largest, its first cell in Fortran order. (3) The width about
  the physical mode: each row's shifts about the mode's place in that row's frame, the row's moments turned into
  the particle's frame, the variance `w2/w0 - |mean|^2` of the centred moments. (4) Sums compensated: a pairwise
  tree of error-free sums, per row and over the rows. The evidence restores the removed constant:
  `-t common + max + log(mass) - lse_prior`. The returned loss and maps are L as before.
- `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`: the tile type carries the parts (`gout`, `rp`, `pp`).
- `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftmap.f90`: the construction hands the parts to the tile and
  releases them with it.
- `scripts/toy_mirror.txt`: a comment above the shift maps' lines: what was read, the steps, and what stays the
  device's.

The tester (`mlxf_toy_polarft_shiftmap_tester.f90`, in the row) needed no change.

**Whether the compensation survives compilation** (*measured*, `twosum/twosum_check.log`, a standalone program built
against the Release tree; source kept beside the log): the same pairwise error-free sum inside an `mlx_compile`d
graph, on 2^24, 1023 ones and -2^24 (exact sum 1023): compensated 1023.0 on both devices; the plain float32 sum
896.0 on the CPU, 1020.0 on the GPU. MLX builds its kernels without fast math, so the error terms are kept.

**Decision 9** (*measured*, `polar_shiftmap` on both devices, `step1_*.log` and `final_Release_*.log`, against Phase
13's `counts/release_unit_kernels_*_1.log`). The caps are fixed (1e-4 each, the policy's line); the new form meets
them, so they stay:

| measure (largest per case) | CPU before | CPU after | GPU before | GPU after | cap |
| --- | --- | --- | --- | --- | --- |
| variance error, evidence cases 1, 2, 3 | 4.347e-7, 4.650e-7, 3.276e-7 | 1.698e-7, 2.845e-7, 3.276e-7 | 6.359e-7, 4.157e-7, 7.367e-8 | 1.852e-7, 2.582e-7, 3.276e-7 | 1e-4 (times max(1, rho^2)) |
| log evidence error, evidence cases 1, 2, 3 | 1.075e-6, 9.147e-7, 9.537e-7 | 1.153e-6, 1.271e-6, 1.954e-14 | 8.315e-7, 9.542e-7, 1.954e-14 | 1.320e-6, 1.391e-6, 1.954e-14 | 1e-4 |
| width cutoff seeds 1, 2, 3: variance | 4.686e-7, 3.717e-7, 5.827e-7 | 1.883e-7, 1.286e-7, 1.790e-7 | 6.768e-7, 4.993e-7, 5.794e-7 | 2.408e-7, 1.182e-7, 2.346e-7 | 1e-4 |
| width cutoff seeds 1, 2, 3: log evidence | 7.574e-7, 1.482e-6, 1.715e-6 | 1.648e-6, 1.984e-6, 1.715e-6 | 1.171e-6, 1.359e-6, 1.677e-6 | 1.648e-6, 2.205e-6, 1.702e-6 | 1e-4 |

The variance errors fell 2 to 3 times (centred moments). The log evidence moved within about one float32 unit of
the evidence's own size (*derived*: the restored term `t common` reaches 27 at the tester's largest temperature,
whose unit in the last place is 1.9e-6); the largest is 2.205e-6, 45 times under the cap. The map and loss errors
(`POLAR_MAP_CAP_L2`) do not change: L and the loss are formed as before. Decision 10's rows for the maps, after:
`POLAR_MAP_CAP_VAR`, `_LOG` (variance; log evidence, largest of seeds 1 to 3) CPU 1.883e-7; 1.984e-6, GPU 2.408e-7;
2.205e-6 (Phase 10: CPU 5.827e-7; 1.715e-6, GPU 6.768e-7; 1.677e-6).

**Exit items** (acceptance 6).

- *The shift-map suites on both devices* (`final.txt`): `polar_shiftmap`, its consumers `eul_prob_tab` and
  `eul_prob_tab_neigh`, and `oracle_polar` pass on the CPU device and the GPU in Release and in Debug (16 of 16).
  The maps have no fused form.
- *Every calibration met:* above; nothing moved.
- *The solves' repeatability gates unchanged:* none edited; all pass.
- `bench_workflow suite=match mode=agree size=small` agrees (`agree/agree_match.log`).
- *The common gate:* `scripts/check_tree.sh` passes; both formatters on the three Fortran files; Debug and Release
  with 0 warnings; the fast gate 13 of 13 in both with the GPU (Release 27.1 s, Debug 58.0 s), installed; every unit
  area on both devices passes in Release (`counts/`; `unit_kernels` 4,234 on the CPU, 5,673 on the GPU);
  `scripts/check_toy_offstate.sh --exec` passes (`offstate.log`).

**For Phase 17:** `docs/algorithms/11_precision.md` and `14_polar_continuous_solve.md` (or the page that describes
the maps) can say that the maps' reductions remove the shared energy before rounding, find the mode in two passes,
take the width about the physical mode and sum with compensation, with the errors above.

**Decisions taken under delegation.**

- The tile carries the construction's parts, adding two files to this phase's row, because the first step cannot be
  taken on an already rounded L; the returned maps and the loss stay L.
- The physical map for the width is built from the parts at the physical temperature rather than as SIMPLE's
  affine image of the tempered map (`tphys / temp`): the same map in exact arithmetic, defined when the tempered
  temperature is zero, a case the tester exercises.
- SIMPLE adds the rows' compensated sums in double; the GPU has no double, so both levels are a pairwise compensated
  float32 tree, its result rounded once. MLX's exponential stays where SIMPLE has `exp_neg_array`. Both are written
  in the mirror ledger's comment.
- The rows' loss differences are formed from differences of the parts at the smallest row, so that they keep their
  bits on a device without double.

**What it means, in short.** The shift maps' mode, width and evidence on the GPU and the CPU device are now reduced
the way SIMPLE's `shiftmap_draw` does it: the shared energy removed before rounding, the mode in two passes, the
width about the mode, and compensated sums. The width's error fell two to three times; every suite passes on both
devices and nothing frozen moved.

### Phase 15: the rim of the disk (2026-12-02, 03:10 to 03:18 EST, the M5 Ultra)

Base `8f3106c` with Part A and Phases 10 to 14. Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase15/`.
Read first: `fbd0050ed` and `minimize_joint` with `shift_pinned_at_disk` at `5cab4f524` (unchanged since; *read*).

**Files changed.**

- `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90`: the end of a joint or view solve (`joint_end`) no longer
  makes a solution outside the disk invalid; after the box bounds' test, an improvement whose shift lies at or
  within `JOINT_BOUND_TOL` (1e-3, *read*, SIMPLE's) of the diameter from the disk's rim, or beyond it, is demoted to
  the seed, as SIMPLE does. SIMPLE's `shift_pinned_at_disk` is a private function of the module under its name and
  dummy list. `shift_inside_disk`, which had no other caller (the compiler builds without it), is deleted; the
  header comment of `minimize_joint` says the new rule.
- `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad_tester.f90`: in `test_transaction`, the disk's case now asserts a
  valid solve that is not improved and returns the seed's cell, shift and score bit for bit; a new assertion before
  it shows that the same solve without the disk improves, so that the rim is what returns the seed.
- `scripts/toy_mirror.txt`: a comment in the searches' section: what was read, and that SIMPLE's profile counter of
  these demotions has no counterpart (the toy keeps no profile counters).

**Exit items** (acceptance 6 with its plant).

- *The solver's suites on both devices, the fused forms on the GPU* (`final.txt`): `pftc_shsrch_grad`,
  `pftc_shsrch_grad_device`, `pftc_shsrch_grad_fused` and the named `pftc_shsrch_grad_n64` pass on the CPU device
  and the GPU in Release and in Debug (16 of 16).
- *The plant* (`plant/plant.diff`, `plant/plant_run.log`; a scratch copy of the source, Release, removed after):
  a rim solution reported invalid as well as unimproved fails exactly the new assertion ("a solution at or beyond the
  disk's rim is valid and not improved: the seed returns"; 1 of 149 failed).
- *The solver's repeatability gates unchanged* (*measured*): every digest the three suites print (joint, view and
  shift solves; host and device; ten lines a device) is Phase 10's (`../phase10/kernels_{cpu,gpu}.log`) on both
  devices, and every one of the 84 numbers `extract_errors.py` reads from them is Phase 10's to the printed digit
  (`errors_step1.tsv`). No fixture's solve ends at the rim except the tester's handmade case.
- *Every calibration met:* nothing changed (above); decision 9 moves nothing.
- The workflows' agreement modes (`agree/`): `joint`, `view` and `shift` at `size=small` agree.
- *The common gate:* `scripts/check_tree.sh` passes; both formatters on the two Fortran files; Debug and Release
  with 0 warnings; the fast gate 13 of 13 in both with the GPU (Release 23.3 s, Debug 54.7 s), installed; every unit
  area on both devices passes in Release (`counts/`; `unit_kernels` 4,235 on the CPU and 5,674 on the GPU, one more
  each: the new assertion); `scripts/check_toy_offstate.sh --exec` passes (`offstate.log`).

**Decision 10's table:** unchanged for every constant of section 2 (the solver's rows are Phase 10's; the other
rows are not touched by this phase).

**For Phase 17:** `docs/algorithms/14_polar_continuous_solve.md` can say that a joint or view solve whose shift ends
at the disk's rim is valid and returns its seed, as one pinned to a box bound does.

**Decisions taken under delegation.**

- `shift_inside_disk` is deleted rather than kept unused: its one caller was the validity test SIMPLE removed, and
  the toy's shift-cell path has no disk test (SIMPLE keeps the function for its cell refinement's rejection, which
  the toy's searches do not model).
- The tester gains one assertion (the same solve improves without the disk) beside the rewritten one, so that the
  case proves the rim's rule and not another reason for keeping the seed.

**What it means, in short.** A joint or view solve that runs to the edge of its allowed disk is now treated as
SIMPLE treats it: a valid solve that is not an improvement, so the seed returns. The tester asserts exactly that and
fails when the old rule is planted back; no other solve and no number changes.

### Phase 17: the pin, the pages, the timings and the report (2026-12-02, 03:17 to 04:15 EST, the M5 Ultra)

Base `8f3106c` with Part A and Phases 10 to 15. Evidence under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/phase17/`
(every file's SHA-256 in `../phase17_SHA256SUMS`); the final Release executable
`keep/exe/mlxf_test_exec_phase17_final_release`, SHA-256
`ccb191e70d40f2a686974f10a7264df35011a0c1c1885e969f35c754d86aabae` (`keep/exe/SHA256SUMS`). No code changed in
this phase.

**Files changed.** `scripts/toy_mirror.txt` (the header names `5cab4f524` alone, with every file read; the earlier
pins and the second pin of the continuous solve gone; the gather's difference declared; the comments of the items
say "read at the header's commit"); the pages `doc/algorithms/07`, `08`, `09`, `11`, `12`, `13`, `14` and
`README.md` (the slab rule, the PCG's inner product and accumulation, the residual correlation and the 64-pixel host
blocks, the stops, the maps' reduction, the rim, determinism rows, and the new times); the policies
`AI_notes/policies/toy_example_policy.md` (the Cartesian host sums) and `AI_notes/policies/test_environment_policy.md`
(`reconstructor_n16`'s pull against the slabs, the rim's branch, the pose suites' stops and host route);
`AI_notes/specification/code_base_map.md` regenerated (no change); this entry; the report.

**Exit items.**

- *Acceptance 7* (*exact*): `rg -c 5cab4f524 scripts/toy_mirror.txt` gives 1; `rg` finds neither `28c753993` nor
  `211c6a24d` there, and `REC_SLAB_THICK` nowhere under `src`, `scripts` or `docs/algorithms`; `check_rules.py`:
  every rule holds (rule `mirror` included).
- *Decision 25* (*measured*, `d25/`, `d25/d25_table.md`; `bench_cartft suite=time` through `run_parts.sh`, each
  form at its own tile, graph, fused, graph in one window, one process and three of ten threads, both objectives):

  | objective, processes | graph, evaluations/s | fused | graph | graphs differ | fused / graph |
  | --- | --- | --- | --- | --- | --- |
  | correlation, 1 x 10 | 10,163 | 84,531 | 10,150 | 0.1 % | 8.32 |
  | correlation, 3 x 10 | 12,833 | 212,402 | 12,876 | 0.3 % | 16.52 |
  | Euclidean, 1 x 10 | 9,149 | 49,856 | 9,180 | 0.3 % | 5.44 |
  | Euclidean, 3 x 10 | 11,449 | 86,882 | 11,595 | 1.3 % | 7.54 |

  No ratio is below 1.30; nothing is reported for deletion. The other fused forms' objectives did not change.
- *Decision 11's last bracket* (*measured*, `bracket2/`, `bracket2_table.md`; `keep/scripts/bracket.sh` as in Phase
  10: `run_workflow.sh` `mode=cpu`, 3 x 10, `size=bench`; Phase 10's executable, the final one, Phase 10's again):

  | workflow | Phase 10 | final | Phase 10 | bases differ | final / Phase 10 |
  | --- | --- | --- | --- | --- | --- |
  | `insert` | 0.2562 | 0.2589 | 0.2613 | 2.0 % | 1.001 |
  | `pcg` | 0.6065 | 0.6197 | 0.6071 | 0.1 % | 1.021 |
  | `match` | 7.593 | 7.583 | 7.614 | 0.3 % | 0.997 |
  | `pose` | 5.827 | 4.842 | 5.829 | 0.0 % | 0.831 |

  Every bracket judges (bases within 5 %). With Phase 10's first bracket, base to final on the CPU route (*derived*,
  the product of the two ratios): `insert` 1.13, `pcg` 0.80, `match` 1.09, `pose` 0.83.
- *Page 13's rows* (*measured*, `page13/`, `run_workflow.sh` at its defaults, both modes, the final executable;
  `runs_3x10/BENCH/WORKFLOW_SUMMARY.*` and `runs_1x30/...`): 3 x 10 (`pcg` one process of 30), CPU route / GPU /
  ratio: `insert` 0.2563 / 0.3257 / 0.79, `match` 7.591 / 0.5098 / 14.9, `pose` 4.840 / 1.071 / 4.5, `pcg` 0.6137
  / 0.2532 / 2.4; one process of 30: `insert` 0.3132 / 0.4101 / 0.76, `match` 7.736 / 0.6824 / 11.3, `pose` 4.514 /
  1.690 / 2.7. Spreads 0.06 % to 2.8 %. The page's stage rows take these; `reproject`, the six-process column and
  the small sizes keep the first measurement, and the page says so.
- *Machine state:* every timed step's `.state` (load, `pmset -g therm`, processes above 5 %). The system's
  `mediaanalysisd` used 1.6 to 1.9 cores during the timings (recorded, not stopped); nothing else of this run ran.
- *The release gates* (`gates/`): `scripts/release_gate.sh --allow-dirty` passed ("RELEASE GATE PASSED:
  8f3106c-dirty ... Debug and Release, on Apple M5 Ultra, 173 s"): Debug and Release from scratch with warnings as
  errors, the fast gate 13 of 13 in each with the GPU (62.2 s and 30.6 s), `check_install.sh --require-gpu`,
  `check_embed.sh` and `check_toy_offstate.sh` inside it; `scripts/check_toy_offstate.sh --exec` on the run's
  Release tree passed; `scripts/check_tree.sh` passes. The gate's build directory was moved out of the checkout and
  deleted after its log was kept.
- *The report:* `AI_notes/notes/completed/mlxf_toy_catchup_report.md`.

**Decision 10's table:** no code changed in this phase; the tables of Phases 12 to 15 are the final ones.

**Decisions taken under delegation.**

- Decision 25 timed both objectives, the correlation (whose form changed) and the Euclidean (the canonical
  driver's), at one process of ten threads and at three, so that the one-process setting matches the three-process
  threads; the earlier verdict's one process had 30 threads.
- The ledger's in-body comments say "read at the header's commit", so that the hash appears once as acceptance 7
  asks.
- Page 13 keeps the rows that were not timed again and says which are which; the flags keep the first
  measurement's one-thread runs.

**What it means, in short.** The toys now mirror one SIMPLE commit, the pages describe the forms as they are with
the new times, the fused pose kernel stays well above its bar in both objectives, and the release gate passes on
the M5.
