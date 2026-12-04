# The toys after SIMPLE's PCG-only reconstruction, and the table fill as SIMPLE runs it (runs `mlxf_fill_*`, M5 Ultra)

Status, 2026-12-04: **ruled as recommended; Part A ready to run as `mlxf_fill_a`.** Drafted on the maintainer's
word in a SIMPLE session ("We should draft both"; on the shift searches: "I am not opposed to looking into
alternative ways of doing shift search on the GPU that we can transfer to the CPU side of SIMPLE before
integration so we can verify scientific correctness before integration"). Revised on 2026-12-04 for SIMPLE's
`ffe9b60a9`, the one commit of its master since the draft (section 2). On 2026-12-04 he ruled the 24 decisions of
section 3 in one word: "As recommended". Nothing is built.
This file is the only thing that session wrote in this repository: it was written from the SIMPLE checkout by his
choice ("Do it here"), against the rule of [the two repositories' note](mlxf_simple_crossings.md) that a session
edits one repository. The exception is his and covers this one file.

Base: `20c2cf1` (2026-12-03); every premise below was read there. SIMPLE was read at `3af1a77c8` (its master on
2026-12-03), at `ffe9b60a9` (2026-12-04) and at the mirror's pin `5cab4f524`, by file reads, `rg`, `git log`,
`git show` and `git diff`: SIMPLE is never edited. Supersedes: decision 5 of
[the catch-up](mlxf_toy_catchup.md) (decision 6 here), and the sentence of
[page 14](../../algorithms/14_polar_continuous_solve.md) that SIMPLE runs each shift solve with `lm`.
Depends on: SIMPLE's benchmark record of one `solve3D` run on PorF, given by the maintainer on 2026-12-03
(validated: no; by its labels its build is older than SIMPLE's `f2d47c6ac`, and the record names neither its
commit nor its machine); no uncommitted work of rank 5c's Blackwell session on the files Phase 1 deletes
(validated: no, the maintainer's to say).

## 1. Why

Two things happened since the pin of 2026-12-01. **SIMPLE reconstructs by PCG only.** Its `f2d47c6ac` removed the
gridding reconstructor and `bf3de7ae8` changed the order in which the PCG's accumulation deposits. Eleven toy
files (about 5,350 lines), the workflow `insert` and two of the six kept kernels (the pull and its pre-pass) now
model code SIMPLE does not have, and the PCG toy accumulates in the order SIMPLE left. **And a record of SIMPLE's
CPU code shows where a `solve3D` run spends its time** (*measured* by SIMPLE: 37,502 particles, box 240, 10 parts
of 8 threads, 156 iterations, 2,639 s of master wall time). The workers' table fill is 74 % of their wall time. Of
the fill's 91,735 thread-seconds, scoring every reference at every rotation takes 9.3 %; the other 90.7 % is the
shift refinement that follows it: the coarse shift maps 57.2 %, the solves in the maps' cells 33.5 %. The workflow
`match`, whose 13.4 times is the largest "GPU against CPU" number of
[page 13](../../algorithms/13_cpu_and_gpu.md), runs that 9.3 % and nothing else, about a twentieth of the run.
Scaled to the master's wall time the shift maps are about 31 % of the run, the solves in their cells 18 %, the
PCG's solves 6 % and the workers' accumulation 5 %. The toys measure the small half of matching, and integration
is designed on what the toys measure.

## 2. Contract

1. **The library does not change.** No public name of `mlxf`; no file under `src/core`, `src/defs` or `build/gen`,
   except the kernel-source records of the two deleted kernels in `src/core/fast/mlxf_fast_tester.f90`.
2. **A toy takes SIMPLE's form or declares the difference.** Every member the ledger calls mirrored has SIMPLE's
   name and dummy list at `ffe9b60a9`, or a comment of the ledger says what stays different and why. After
   Phase 4 the ledger's header names that one commit.
3. **No calibration is loosened to pass.** A frozen number moves only by decision 9 of the catch-up: measured on
   seed 1 as its line of `doc/policies/test_environment_policy.md` says, frozen before seeds 2 and 3, written
   into Progress with the old value, the new one and the error; more than 4 times the old value is a stop.
4. **No oracle's formula changes.** The new oracle entries are searches over a formula that exists (decision 17).
5. **The identities the toys have are kept,** with one replaced: the PCG's batch walk gives the bytes of the new
   serial reference (SIMPLE's `accumulate_fullrow`) at every team and every forced range layout, where it gave
   the bytes of the per-particle loop. A solve's result does not depend on its batch, tile or team where it does
   not today.
6. **Off state.** The project without MLX (`test/offstate/`) builds and runs, and each table it keeps equals the
   host backend's byte for byte. No host file gains an MLX name.
7. **The feature's own off state.** With `refine=none`, the default, the workflow `match` and the chain run the
   lines they run today and print the base's digests. No line of the refinement runs.
8. **The toy's CPU route claims nothing of SIMPLE's speed** (Hans, 2026-11-28). The toy has no L-BFGS-B
   (decision 10), so no ratio against SIMPLE's production solve is formed: a search's cost is reported in seconds
   and in units of one all-rotation scan on the same route.
9. **Nothing crosses as code, and no default changes.** A form that passes crosses as words (the report's "For
   SIMPLE"), is written into SIMPLE's CPU code by a SIMPLE plan and read there on real data before any device
   form of it is integrated.

### What the check found (2026-12-03, at `20c2cf1` and SIMPLE `3af1a77c8`; 2026-12-04, SIMPLE `ffe9b60a9`)

Read by the drafting session and three read-only readers. Phases 0, 10 and 20 repeat the check for every routine
their part edits, and a premise the code contradicts is a stop.

**SIMPLE since the pin, in code the toys carry** (29 commits, `5cab4f524..ffe9b60a9`):

| SIMPLE | Commits | What changed | Toy | Kind |
| --- | --- | --- | --- | --- |
| the gridding reconstructor and its driver's entries, `rec_backend` | `f2d47c6ac` | removed: `rg` finds none of `insert_planes_batch`, `insert_planes_slabs`, `insert_plane_oversamp`, `compress_exp`, `sampl_dens_correct`, `new_accumulator`, `calc_3Drec`, `init_state_half_rec`, `update_state_half_rec` | 11 files: `recon/mlxf_toy_reconstructor{,_mlx,_workspace,_workspace_graph,_workspace_pull,_tester}.f90`, `mlxf_toy_matcher_3drec.f90`, `mlxf_reconstructor_host_fixture.f90`, `bench/mlxf_bench_reconstructor.f90`, `mlxf_bench_insert_probe.f90`, `mlxf_bench_workflow_insert.f90` | obsolete |
| the PCG's names | `f2d47c6ac` | `simple_reconstructor_pcg.f90` is `simple_reconstructor.f90`: type `reconstructor`, extending `rec_lattice` of `simple_rec_lattice.f90`, which owns `set_window_sphere` and `mask_mul`; `volassemble` and `simple_pcg_lattice.f90` gone | every line of the ledger's PCG block, its header and comments | rename only |
| `accumulate_batch`, `walk_range` | `bf3de7ae8` | `accumulate_batch(self, y_batch, nb, ifrom, ranges_used, index_used)`: `nranges` removed, the per-particle slab loop removed. One sweep per particle and symmetry copy, rows ascending in h, samples ascending in k, wrapping windows deposited in place; an end range visits rim, range, rim and repeats no k | `recon/mlxf_toy_reconstructor_pcg_accum.f90`: `nranges`, the slab loop at `nranges=0`, the walk replaying the slab order through `walk_bufs` | signature; result-changing bytes |
| the half accumulators | `bf3de7ae8` | accumulators over `hlims` (margin rows, h >= 0, a mate row, a sink row), taps indexed through `hrow`, `fold_half_accum`; `get_raw_accum` returns a full-lattice copy, zero outside the half | full-lattice accumulators, the fold reading `full(wrap(h))` | layout; result-changing for `get_raw_accum`'s rows |
| `prepare_chunk`, `plane_values` | `bf3de7ae8` | a plane whole to one thread, one record `pv(3,k,h)` per sample (the weighted value and the squared transfer) | separate value and transfer arrays | performance only |
| `density_shell_sums`, `layer_shell_sums` | `bf3de7ae8` | double sums per layer in order k, h, the layers added in ascending signed m: the same at every team | serial over m, k, h (the catch-up's decision 5: a declared difference from sums that depended on the team) | result-changing, last bits of the scale, the prior and the floor |
| `apod_vecs_3d_fast` | `f903ce7e2` | separable Kaiser-Bessel factors, the weight `wx*(wy*wz)` | the toy's `kb_window_3d` computes that product | none |
| `rec_fft_measured` | `f903ce7e2` | transforms planned by measurement only at a padded box of 200 or more with a prime factor above 5 | measured whenever `params%l_fftw_measure` | performance; whether rounding moves is not verified |
| `PCG_RHO_SAMPLED_FRAC` | `f2d47c6ac` | moved to `simple_pcg_solver` (0.1, the rule unchanged) | a constant of `mlxf_test_defs` | the ledger's owner only |
| `pftc_shsrch_grad` | `cc9570196`, `80800cae2` | `set_limits` takes `lims(:,:)`; the joint solve keeps the angle when the angular domain is collapsed; temporaries removed | `polar/mlxf_toy_pftc_shsrch_grad.f90` | signature; behaviour |
| `strategy3D_matcher`, `strategy3D_utils`, `eul_prob_tab` | `cc9570196`, `80800cae2` | `refine=shift`; per-thread scratch arrays | trimmed | the pin only |
| the PCG's noise weights; the searches' scan counts | `ffe9b60a9` | production gives the accumulation no noise spectrum: `accumulate_rec_state_half` passes `prep_particles` no `inv_sig2`, under `objfun=euclid` too, and the raw artifact is version 5. `pftc_shsrch_grad` counts and times its all-rotation scans (`get_scan_profile`; the optimiser runs through `run_optimizer`), and `prob_fill_profile` and the fill's record carry them | the PCG toy's `prep_particles` never took `inv_sig2` and it has no raw artifact; the toy search object keeps no profile counters | none for the PCG toy: its trim is now production's call. Part B takes the counts (decision 10) |

Unchanged since the pin (empty diffs): `simple_polarft_calc` and its submodules, `simple_polarft_corr`,
`simple_polarft_shiftmap`, `simple_polar_shiftmap`, the projector, `simple_cartft_calc`, `simple_cartft_pose_opt`,
`simple_polarft_cont_calc`, `simple_lm_solver`, `simple_cartesian_fourier`. Already different at the pin and
staying so, declared: `new` without `smpd` and `fft_nthreads`; `prep_particles` without `use_ctf` and `inv_sig2`
(since `ffe9b60a9` an argument only SIMPLE's tests pass); `solve_accum` without `mres_at_exit`; the scale and the
prior computed in double and rounded.

**The record** (SIMPLE's `BENCH/` files of one `solve3D` run; every number *measured* by SIMPLE and summed by the
drafting session; stage 1 ran three times):

| What | Seconds | Share |
| --- | --- | --- |
| master wall, 156 iterations | 2,638.6 | 100 % |
| the matcher and its scheduling | 1,910.4 | 72.4 % |
| assembly and postprocessing (the PCG's solves about 150 of it) | 488.7 | 18.5 % |
| the reprojection model | 157.6 | 6.0 % |
| a worker's wall, mean part, summed: table fill 1,288.5 of 1,741.9; partial reconstruction 198.5; particle preparation 85.6; orientation search 82.8 | | fill 74.0 % |
| the fill's thread-seconds, all parts | 91,735 | 100 % |
| its score loop | 8,552 | 9.3 % |
| its maps: construction 19,920, cell selection 3,116, posterior reduction 29,392 | 52,428 | 57.2 % |
| its solves in the cells | 30,754 | 33.5 % |

Per particle in the dense stages: stage 5 (2,500 references, crop 130) builds 239.4 maps and starts 118.8 shift
searches; stage 3 (1,000 references, crop 108) 120.5 and 55.0. In the neighbourhood stages 6 to 8 (2,500 and
5,000 references, crop 140 to 160) about 10 maps and 10 searches. A map costs 0.52 ms to build, 0.07 ms to select
from and 0.70 ms to reduce at stage 5; a search 1.21 ms there and 1.5 to 2.3 ms in stages 6 to 8. A search counts
1,196 to 1,549 objective evaluations, where one all-rotation scan counts as `nrots`, and 13.2 to 18.6 gradient
evaluations, in 1.00 alternations. A search scans at its start, at every iterate L-BFGS-B accepts (its callback),
at its end unless that point was just scanned, and at the origin (*read*). The record logs neither the scans nor
`nrots`, so their number is not known from it. SIMPLE has the lines since `ffe9b60a9` (the scans, those inside
the solver, the rotations a scan, the scans' and the solver's thread-seconds), not yet in a run on real data.
One run of SIMPLE has them (*measured* by SIMPLE on the M5 at one thread, the `solve3D` of its
`simulated_workflow suite=6vxx`: 110 simulated particles, 76,176 searches): 5.1 scans a search, 3.0 of them the
callback's, and 8.7 gradient evaluations; of the 18.0 thread-seconds of scans and solver the scans take 10.8 and
the solver alone 7.2. Its dense stage of 2,500 references starts 132 to 136 searches and builds 295 to 304 maps
a particle, of the order of the record's stage 5. The particles are simulated: these are not PorF's numbers.

**The fill's refinement in SIMPLE** (`simple_eul_prob_tab.f90`, `finish_particle_map`; `simple_pftc_shsrch_grad.f90`):

- The pool: the origin row sorted, `npool = min(nrefs, max(2*projs_ns, screen_pool_size(...)))`, the smallest
  prefix holding `SCREEN_QUANTILE = 0.99` of the posterior at the origin.
- The screen: for each pooled reference `gen_shiftmap` on the band `kfrom` to `kscreen = max(kfrom+1, kto/2)`, then
  `shiftmap_mode`: the mode's cell, rotation and loss, and the posterior's width unless the loss is above the
  running cutoff (`update_screen_best`). The window map (radius `trs`, no prior) or, for a particle whose prior
  is wide or unset (`shift_needs_disk`), the disk map.
- The solves: the `nbest = min(projs_ns, npool)` lowest screen losses go to `minimize_in_cell(irot, xy_cell, step,
  cxy, l_cont_refined, disk_radius)`. It sets the box to the cell plus and minus one map step and calls
  `minimize` with `xy_in`, which turns the coarse grid and the grid fit off. Inside: one all-rotation scan at the
  cell; at most `max_evals = 5` alternations of a bounded solve and a scan at its solution, ending when the
  rotation stays; the disk's check; the cell scanned again when the refinement is rejected or gains nothing;
  **always one more scan at the origin**, whose maximum decides `l_cont_refined`.
- The solve is not at a fixed rotation throughout. After every iterate it accepts, the optimiser calls
  `grad_shsrch_update_discrete_angle`, which scans every rotation at that shift and moves the rotation there.
  The scan after the solve is read from a cache when the solve ended on the iterate just scanned.
- The solver: `SHSRCH_SOLVER = 'lbfgsb'` and `SHSRCH_JOINT_SOLVER = 'lbfgsb'`. SIMPLE measured `lm` in the shift
  mode and kept L-BFGS-B: on its fills bench the one-thread wall time under `lm` was 1.53 to 4.20 times
  L-BFGS-B's, because on noisy data the Gauss-Newton matrix lacks the residual's second-order term (*read*,
  SIMPLE's `lm_optimizer_report.md`, sections 1 and 6). The joint mode went back to L-BFGS-B in `9c17b8ca8`.
- `try_grid_fit`, a guarded quadratic step on the 3 by 3 stencil of the coarse grid, exists in the same module
  and runs only on the seeded path of multi-state tables, never on the map path.

**What the toys have of it:**

| SIMPLE | Toy | Gap |
| --- | --- | --- |
| the pool by `screen_pool_size` and the `2*projs_ns` floor | `finish_particle_map` on a candidate list its caller gives (`set_candidates`) | no pool rule |
| the running width cutoff | cutoffs its caller fixes per pair | not SIMPLE's rule |
| disk or window per particle | the window map with no prior unless a fixture selects one | no choice per particle |
| `nbest`, `minimize_in_cell`, the row's update, the refined entries | none: rows are never updated | the whole second half |
| `new_alternating`, the alternation of `minimize` | `new_fixed`: one solve at a fixed rotation under `lm`, no scan | the mode production runs |
| `gen_objfun_vals` at any shift | refuses a shift other than zero | no shifted scan on the host route |
| the workflow | `match` and the chain's `match` stage run the dense fill alone, on particles that are rotated only; maps run only in `bench_polar_table` | the 90.7 % is in no workflow |

**Other facts the plan rests on:**

- **L-BFGS-B cannot be mirrored as it stands.** SIMPLE's `simple_opt_lbfgsb.f90` is 3,406 lines with 37 `goto`;
  rule `layout` of `scripts/check_rules.py` refuses `goto`.
- **The maps on the GPU are a negative result so far.** [Page 6](../../algorithms/06_polar_matching.md): 7.46e4
  window and 1.99e4 screen maps a second against SIMPLE's 1.09e5 and 2.05e4 on 30 threads (0.683 and 0.971),
  construction 70 % of the GPU's time per map. Run `mlxf_kernel_k4` tried and removed a reference-side lattice
  (0.18 of the ceiling), a particle-side lattice (1.29 times, failed its decision-level test) and fused
  reductions (1.23 times, below 1.30). All three were judged as one stage beside its host form, never inside a
  fill whose host threads have the solves to do.
- **The fixed-rotation solve on the GPU lost.** In lockstep rounds the host is faster at three processes (1.2
  times with the fused kernel at the bench size, [page 14](../../algorithms/14_polar_continuous_solve.md)). The
  dense rows won (13.4 times). An all-rotation scan is a dense row of a shifted reference.
- **The origin's scan repeats the dense row** (*claimed*, read not measured). `score_block_posterior` computes
  the pair's score at every rotation at the stored shift and keeps the posterior-drawn rotation alone;
  `minimize_in_cell` scans the same row again to take its maximum. The two sum in different orders, so they
  agree to rounding and not to the bit.
- **The reduction costs more than the construction** in the record (0.70 against 0.52 ms a map), and the width it
  computes is read only for the references that are refined.
- **SIMPLE does not judge a shift search on synthetic particles.** Its polar guide: on the fills' synthetic
  particles the shift's Gauss-Newton matrix is about 23 times stiffer than the exact Hessian, on real data 1.1
  to 1.4 times, so a step, scale or stop rule is judged on a real `solve3D`. Every particle of a toy is
  synthetic.

**Not read, or not known:** the neighbourhood driver's fill in SIMPLE (`simple_eul_prob_tab_neigh.f90`), whether
it runs the same routine; whether the search objects' prior weight is zero on the map path (the origin's row
equals the scan only then); the record's commit, machine, `nrots`, `trs` and `shift_sigma`; whether the type
`builder` of `mlxf_test_defs` has a user once the family is gone; whether another transform plan moves the toy
PCG's rounding. Each is a named item of Phase 0, 10 or 20.

### The queue

- Ranks 2k to 2q are delivered; nothing else of this repository is queued on the M5. Rank 4 stays held.
- Rank 5c's Blackwell work is at the work site, on its own checkout. Phase 1 deletes the kernels K6 and the
  workflow `insert` that its sessions ran. Its dated records stay; the next session there starts from the commit
  that holds this plan's result.
- In SIMPLE the PCG worker's accumulation is under a plan of its own (`accumulation_x86.md`): its form may move
  again. Decision 7 takes the form at `ffe9b60a9` and no device form.

## 3. Decisions and rulings

Ruled by the maintainer on 2026-12-04, all 24: "As recommended". Each decision stands as its recommendation;
"the other way" of a decision is not taken.

**Scope and order**

1. **One plan in three parts.** Part A, the catch-up (Phases 0 to 4); Part B, the fill as SIMPLE runs it (Phases
   10 to 13); Part C, the shift searches (Phases 20 to 24). Each part starts from the tree the one before leaves.
   *Recommended:* two runs, Part A alone and then Parts B and C after the maintainer has read Part A's result,
   because Part A deletes a third of the reconstruction toys and Parts B and C build on what is left. *The
   other way:* one run of all three, as the catch-up was. *Ruled:* two runs, `mlxf_fill_a` (Phases 0 to 4,
   its report `doc/implementation_notes/completed/mlxf_toy_fill_catchup_a_report.md`) and `mlxf_fill_bc`
   (Phases 10 to 13 and 20 to 24), the second specified after the maintainer has read the first's result.
2. **The gridding family is deleted, not kept.** The eleven files of section 2's first row, their users' code,
   their suites, the workflow `insert`, the kernels of the pull and its pre-pass with their Metal and CUDA
   sources, and their lines of both ledgers. *Recommended.* The pull is the nearest thing this repository has to
   a device form of a windowed scatter; the report names `20c2cf1` as the commit to recover it from.
3. **Dated records stay as written:** `benchmarks/*.md`, the release notes and announcement, `completed/`,
   `rejected/`, `doc/history/`. Living text follows the code: the README, the how-tos, the policies, the pages of
   `doc/algorithms/`. Page 7's insertion sections shrink to what was learned (the GPU did not win the insertion:
   0.83) with no route described as present.
4. **The gridding oracle keeps what the PCG uses.** `oracle_grid_plane`, `_envelope`, `_reciprocal` and
   `_half_inverse` stay, with `oracle_grid_selfcheck` in a new tester of its own (`mlxf_oracle_gridding_tester`,
   sub-suite `oracle_gridding` kept). Entries the compiler shows without a user are deleted: expected
   `oracle_grid_correct`, `_volume`, `_transform`, `_map`, and of `mlxf_oracle_insert_fixture` everything but
   `seeded_case` and what it needs. *Recommended.*
5. **`bench_kernel_forms` loses what stood beside the deleted kernels.** Its suite `insert` sets alternative
   forms beside a kernel that no longer exists, and goes. Its suite `sizes` stays if Phase 0 finds it needs the
   probe's scatter alone: `probe_spec` and `window_coefficients` then move, unchanged, into
   `mlxf_bench_kernel_forms_src.f90`, which holds the probe's kernels already. Else it goes too. *Recommended.*

**Part A: the PCG toy**

6. **The PCG toy takes SIMPLE's accumulation at `ffe9b60a9`:** `accumulate_batch` without `nranges`; the one
   sweep of `walk_range` with its rim segments and its test of reach; the half accumulators with `hrow`, the
   mate and the sink rows, `fold_half_accum`, `get_raw_accum`'s zeros; `prepare_chunk`'s `pv` records; the
   shell sums in `layer_shell_sums`' order. The per-particle loop, the slab helpers and `walk_bufs` go. **This
   replaces decision 5 of the catch-up:** SIMPLE's shell sums no longer depend on the team, so the toy takes them
   and the declared difference is withdrawn.
7. **What stays trimmed, declared in the ledger:** `use_ctf`, `inv_sig2`, `mres_at_exit`, the tracked
   preconditioned residual, the raw artifact, `rec_samples`, the atomic prior, `get_plane_value_seconds`. **No
   device form of the accumulation** (it is 5 % of the record's run and SIMPLE's form is under a plan). Of the
   trims `inv_sig2` is no longer a difference from a run of SIMPLE: since `ffe9b60a9` production passes none
   (its solve is not invariant to a per-shell factor, and the stored spectra step at the ends of the matching
   band), so the toy's unit shell weights are production's, and the ledger's comment says so.
8. **The accumulation is judged as before, against a new reference.** Plane by plane against the double-precision
   lattice oracle at N = 8, 16 and 32 inside today's tolerance; the walk's bytes equal those of a serial
   reference written after SIMPLE's `accumulate_fullrow` (rows, then samples, wrapping windows in place, on the
   full lattice) at every team the tester runs today and at forced range layouts; the carried solve inside
   `RECON_PCG_TOLERANCES` at 2 and 5 iterations. The toy's accumulators change bytes once; Phase 0 keeps the old
   digests and Phase 2 reports the largest relative difference of the solved map (*reported, not gated*: SIMPLE
   measured a merged-map FSC of at least 0.999998 for its own change).
9. **The small items:** `rec_fft_measured`'s rule for the toy's plans; the ledger's owners and comments;
   `set_limits` with `lims(:,:)`; the joint solve keeping the angle in a collapsed angular domain. The header of
   the ledger names `ffe9b60a9`.

**Part B: the fill**

10. **The search object takes SIMPLE's frame, under the toy's `lm`.** New mirrored members with SIMPLE's dummy
    lists: `new_alternating`, the alternation of `minimize` (`max_evals = 5`, the cache of the last scan, the
    callback's scan and change of rotation at every accepted iterate), `minimize_in_cell`, and
    `get_scan_profile` with the counts and seconds SIMPLE keeps since `ffe9b60a9` (every scan, those inside the
    solver, the solver with them); `gen_objfun_vals` scores at any shift on the host route. The solve inside the
    frame is the toy's bounded `lm`, a declared difference: its answers agree with production's to the stop both
    share, its cost does not. *Recommended.* *The other way:* a restructured port of L-BFGS-B without `goto`,
    about 3,400 lines of test code, which this plan does not size.
11. **The driver takes SIMPLE's map path for one state:** the pool by `screen_pool_size` (`SCREEN_QUANTILE =
    0.99` under SIMPLE's name) with the `2*projs_ns` floor, the running cutoff, disk or window per particle,
    `nbest`, the row's update rule, the refined entries with `insert_pose_loss`. The split over several states is
    a declared trim. `set_candidates` stays as the toy's own entry for the map suites.
12. **The neighbourhood driver takes the same path only if Phase 10 finds SIMPLE's neighbourhood fill on the same
    routines.** If it is another routine, it is listed in the report and not built.
13. **One new key, `refine=none|map`,** on the workflow `match` and on the chain; `none` is the default (contract
    7). With `map` the stages are `memoize_ptcls`, `fill_tab`, `screen` (construction, selection and reduction
    timed apart, as the record splits them), `refine` (scans and solver timed apart, under the names of
    SIMPLE's record: `fill search scans`, `fill scans inside the solver`, `fill scans (thread-s)` and
    `fill solver alone (thread-s)`), `assign`. The particles of a `map` pass carry planted shifts drawn inside
    the window; `trs` and the prior's width are SIMPLE's `solve3D` defaults, read at `ffe9b60a9` in Phase 10 and
    written into Progress (*read*).
14. **Two cases, at the record's counts** (*measured* by SIMPLE): `dense`, the bench size's 2,500 references with
    `projs_ns = 119`, so at least 238 maps and 119 searches a particle (stage 5); `neigh`, 10 maps and 10
    searches a particle (stages 6 to 8), if decision 12 builds it. The particles of a pass are set so that a host
    pass at 3 parts of 10 threads takes 10 to 30 s (*chosen*), and recorded.
15. **Three layouts are timed,** in the brackets of the catch-up's decision 11 (base, candidate, base; a bracket
    whose bases differ by more than 5 % judges nothing), at 3 parts of 10 threads: L0, all on the host; L1, the
    rows on the device (today's GPU mode) with maps and solves on the host; L2, rows and maps on the device with
    the solves on the host, the existing map graphs as they are. Stages run in sequence. The report gives each
    stage's seconds, and what L2 would take if the device built the next batch's maps while the host refines
    (*derived*: the larger of the two stages in place of their sum). **No new map kernel.**
16. **A layout is the workflow's GPU mode only at 1.30 times the next simpler one** (rule T), on `dense`. The
    others are reported.

**Part C: the shift searches**

17. **The reference is an oracle of the cell.** For a pair and its cell: the largest score over every rotation and
    every shift of the solver's box (the cell plus and minus one map step, cut by the limits and the disk), in
    double precision: a grid of 1/64 of the map's step and a bounded local refinement at the grid's best three
    rotations (both *chosen*). It is a search over the score `mlxf_oracle_polar_objfun` computes; its self-check
    compares it with a grid four times finer at the small size.
18. **Four quantities are judged per search,** each against the oracle: S1, the loss above the oracle's in units
    of the draw's log-probability, counted when above 0.01 (*read*: SIMPLE's `SHSRCH_JOINT_LOGP_TOL`); S2, the
    distance of the shift from the oracle's, its 99th percentile in pixels; S3, whether the rotation is the
    oracle's; S4, whether `l_cont_refined` and the row's update are what the oracle's values give.
19. **The control is decision 10's search, and the bar is the control's own spread.** On three seeds, on noisy
    particles (decision 20), the control's S1 to S4 are measured in Phase 20 before any form is run. A form
    passes if each of its four is at most the control's mean plus twice the control's largest difference
    between seeds (the rule of SIMPLE's `prob_align_batch_pipeline`), and never less than one search of the
    set above the mean (*exact*: the set's resolution). The numbers are frozen in Progress in Phase 20 and never
    moved.
20. **The judged set:** three seeds, cases `dense` and `neigh`, 2,000 searches each (*chosen*; 12,000 in all), at
    the noise of the toy's noisy polar fixture if it has one and else at a signal-to-noise ratio of 0.05 a pixel
    (*guessed*; Phase 20 records which). Noise-free numbers are reported beside them and judge nothing: SIMPLE
    found noise-free fixtures flatter a Gauss-Newton step. **A pass here is a screen, not a verdict:** the set is
    synthetic, which SIMPLE's rule does not accept for a shift search, and the control's `lm` is flattered by it.
    The verdict is SIMPLE's read on real data (decision 24).
21. **The forms** (defined below) live where SIMPLE would hold them: in the search object's `minimize_in_cell`,
    in the driver's `finish_particle_map`, and for F0 in the block score. Each is an addition of the ledger.
    *Recommended:* F0 and F1 are built; of F2 and F3 the one decision 22 selects.
22. **The fixed-work form is selected by a model frozen before it is built.** From Phase 13's unit costs (a scan,
    a memo of a shifted reference, a map of a given band and order count, on the host and on the device at the
    fill's tile), Phase 20 writes each form's seconds a search on both routes. The form with the lower device
    figure is built. If neither device figure is below the control's measured host seconds a search, neither is
    built, and that is a result.
23. **Device forms are graphs.** No Metal or CUDA kernel source is added or changed. A device form is kept only
    at 1.30 times its own host form in the fill at 3 parts of 10 threads (rule T, decision 15's brackets); a
    form below it is deleted in Phase 23 and recorded with its mechanism.
24. **What crosses.** The report's "For SIMPLE" gives, for each form that passed: the form in words; the SIMPLE
    routines it maps to (`minimize_in_cell`, `finish_particle_map`, `score_block_posterior`) and the commit they
    were read at; S1 to S4 beside the control's; seconds a search and scans a search on both routes; what is not
    known. It proposes the ledger's lines: a catch-up (kind C) closed by Phase 4; a finding (B) that the fill's
    refinement was in no workflow, closed by Phase 13; a finding to SIMPLE (B) on the origin's scan; a request
    to SIMPLE for a record of a real run with the new lines, its build's commit and its machine; a lift (A) per
    passing form. SIMPLE's verification is a SIMPLE plan's:
    the form beside L-BFGS-B behind `minimize_in_cell`, an A/B on PorF reading the fill's refinement
    thread-seconds, the resolution, the orientation overlap and the scores, as its `lm` report did. Until
    that read every gain is the toy's and unmeasured in SIMPLE.

**Defaults taken without a question:** the run's name and this file's; the key `refine=` and its values; the
forms' labels F0 to F3 and the toy key `cell=control|origin|mapfit|stencil|localmap` that selects one in the
workflow; the stencil's half step; the oracle's grid; the names of new constants in `mlxf_test_defs`.

### The forms

One search is one pair handed to the refinement with the screen's cell, its rotation and the map's step h.
Today's search, the control, is: a scan at the cell; a bounded solve that scans again at every iterate it
accepts; a scan at the origin. In the record a solve takes 13 to 19 gradient evaluations; its scans are not
counted there yet. In SIMPLE's simulated run of section 2 a search is 5.1 scans and a solve that costs as much
as 3.4 more (*derived*: 7.2 over 10.8 thread-seconds, times 5.1), about 8.5 scans in all. On the host that puts
F0 near 0.88 of the control, a search F1 ends near 0.24 and F2 near 1.18 (*derived*, simulated particles; a
form's own measurement replaces each).

- **F0, the origin from the row.** The block pass keeps each pair's maximum over rotations beside the drawn
  rotation, and `minimize_in_cell` reads it in place of its scan at the origin. One scan fewer in every search,
  on both routes; no new search. It can change `l_cont_refined` only where the refined score and the origin's
  maximum agree to rounding: S4 counts the flips.
- **F1, the map's own step.** The quadratic step `try_grid_fit` takes on the coarse grid, taken on the screen
  map instead: at the mode's rotation, a least-squares quadratic over the mode's cell and its neighbours in
  radius and direction (the first ring's cells when the mode is the centre), kept at screen time. Its guards are
  `try_grid_fit`'s: an interior cell, a positive-definite curvature with an eigenvalue ratio of at least
  `FIT_MIN_CURV_RATIO = 0.01`, a step of at most one map step, a shift inside the limits and the disk, and one
  full-band scan at the fitted shift that must beat the cell's scan. Passing, the search is two scans and no
  solve. Failing, the control's alternations run from the cell as today. The map holds half the band, so the
  full-band scan is the judge of the step. The report gives the fraction that passed.
- **F2, the stencil of scans.** Full-band scans at the cell and at the eight points half a step from it in x and
  y. The offsets are the same for every search, so their phase ramps are tabulated once a fill. The best point
  and rotation over the nine; at that rotation the same guarded fit; one scan at the fit, kept if it beats the
  stencil's best. Ten scans, no solve and no alternation: every point is scored at every rotation, so a rotation
  that changes with the shift is found without iterating. The work is fixed, and each scan is a dense row.
- **F3, the local map.** The reference shifted to the cell (one ramp and one batch of ring transforms), then a
  Fourier-Bessel map of the full band about it, of radius h times the square root of 2 and step h/4 (*chosen*):
  about 16 orders at the map's tolerance (*derived*: the largest argument is near 4.4). Its mode over rotation
  and cell, the guarded fit on the mode's neighbours, one scan at the fit. The work is fixed: one memo, one
  small map, one scan, through the map routines the screen uses.

A Gauss-Newton step of fixed count is not a form: it is `lm`'s step, which SIMPLE measured slower on noisy
data. A curvature with the residual's second-order term is left to a later plan.

## 4. Not in this plan

- SIMPLE: nothing is edited there, no speed of SIMPLE's is measured or claimed, and no default of it is proposed.
- A new or changed Metal or CUDA kernel source; a fused form of a scan, a map or a form; any tile's value.
- A device form of the PCG's accumulation; `plane_batch`, raw-accumulator files, the noise spectrum.
- A port of L-BFGS-B; a curvature with the residual term; a change of `lm`'s engine.
- The split of the pool over several states; the seeded path (`refine_best_refs`); the 2D tables.
- A class-averager toy and a FLEX toy (decisions 6 and 8 of [the modes note](mlxf_modes_and_integration.md): no
  `REFINE2D` record and no FLEX stage seconds are in hand). The weight of continuous pose refinement: the record
  is a `solve3D` run and holds no `refine3D_auto` stage.
- The overlap of device and host stages in the chain; the planner's key `plan=`; the hybrid plan's Part B.
- Any oracle's formula; a tolerance changed otherwise than by contract 3.
- A measurement on x86 or on a CUDA card: every time is the M5's alone, and the report says so.
- The roadmap, the notes' index, the history and the crossings ledger: their text goes into the report.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts on both devices; the identity cases twice; the PCG's digests kept |
| 1 | deletion; tests-only for what stays | the retired names absent; every suite that stays passes with the base's counts; the off-state tables |
| 2 | result-changing bytes (the accumulation) | decision 8's three judgments and its plants; the chain's suites |
| 3 | result-changing within frozen numbers; signature; behaviour | the PCG host errors inside `RECON_PCG_TOLERANCES`; the solve the same at teams 1, 4 and 10; rule `mirror` |
| 4 | documents; the pin | the common gate; the ledger's header; Part A's record |
| 10 | measurement | the premises of Part B; today's `match` in a bracket; the map rates |
| 11 | new mirrored members, host | the shifted scan against the oracle inside the constants that judge the zero shift; `minimize_in_cell`'s cases |
| 12 | new mirrored members, host | the pool, the cutoff, `nbest` and the update rule against brute force; contract 7's digests |
| 13 | tests-only (the workflow, the chain); measurement | contract 7; the counts a particle; the unit costs; decision 15's brackets |
| 20 | new oracle entry; measurement | the oracle's self-check; the control's profile; the frozen bars and model |
| 21, 22 | new additions, host | decision 19 for each form; the planted forms fail |
| 23 | new additions, device; deletions | each device form against its host form; decision 23's brackets |
| 24 | documents; the report | the release gates; the report |

**The common gate,** at every phase's end that changed code: Debug and Release from scratch with warnings as
errors and no warning; the fast gate in both, with the GPU, every entry passing; `scripts/check_tree.sh`;
`scripts/restyle_fortran.py` and `scripts/format_use_blocks.py` on every Fortran file touched;
`scripts/check_toy_offstate.sh --exec`. A test run outside CTest has `MLX_ENABLE_TF32=0`. Phase 24 adds
`scripts/check_embed.sh`, `scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. **The deletion (Phase 1).** `rg` finds none of `insert_planes_batch`, `insert_planes_slabs`,
   `insert_plane_oversamp`, `compress_exp`, `new_accumulator`, `update_state_half_rec`, `mlxf_toy_reconstructor_`
   other than `_pcg`, `mlxf_bench_insert_probe`, `reconstructor_host` under `src`, `test`, `scripts`, the
   README, `doc/how2s`, `doc/policies` and `doc/algorithms`. The eleven files are gone. Every suite that stays
   passes with the assertion counts Phase 0 recorded for it. `scripts/run_workflow.sh all` runs no `insert`.
2. **The accumulation (Phase 2).** Decision 8. `rg` finds no `nranges=` and no `walk_bufs` under `src/test`.
3. **The sums and the small items (Phase 3).** The host route's dot, iterate, residual history and step inside
   their frozen values on seeds 1 to 3; the host solve the same at teams 1, 4 and 10; the two polar items pass
   their testers on both devices; rule `mirror` passes.
4. **The pin (Phase 4).** The ledger names `ffe9b60a9` once; `rg` finds neither `5cab4f524` nor
   `simple_reconstructor_pcg` in `scripts/toy_mirror.txt`.
5. **The search object (Phase 11).** The shifted scan inside the row calibrations at eight shifts of each of
   three seeds (*chosen*). `minimize_in_cell`: a result outside the disk is rejected and the cell stands; a search that
   gains nothing returns the cell at its best rotation; `l_cont_refined` is true for a planted off-origin shift
   and false for a particle planted at the origin; the alternation ends in at most 5 rounds.
6. **The driver (Phase 12).** The pool, the cutoff and `nbest` equal a brute-force replay of SIMPLE's rules on
   three seeds; a row changes exactly where the rule says. With `refine=none` the fill's digests are Phase 10's.
7. **The workflow (Phase 13).** With `refine=map`, `dense` prints at least 238 maps and exactly 119 searches a
   particle; the scans a search are reported beside SIMPLE's own count (5.1 in its simulated run of section 2).
   With `refine=none` the digests are Phase 10's. Decision 15's table is in Progress with its brackets.
8. **The forms (Phases 21 and 22).** Decision 19, on decision 20's set, with the bars Phase 20 froze.
9. **The device forms (Phase 23).** A device form's results equal its host form's inside the constants that
   judge the dense rows and the maps today; decision 23 decides what is kept.

**Planted violations,** each shown to fail its named check and removed: a range of the walk that visits its rim
after its range (acceptance 2's bytes); a tap at the lattice's lower edge sent to the sink row (the oracle); a
pool one reference short (acceptance 6); `minimize_in_cell` without its disk check (acceptance 5); a form that
returns the cell unrefined (it must fail S2); F1 without its scan at the fit (it must fail S1 or S2).

**Reported, not gated:** every time; the layouts' table; each form's seconds and scans a search; the fraction of
F1's fits that passed; the thread-seconds of the width for references that were not refined; the largest
difference of the solved map across Phase 2. **Reserved for the maintainer:** whether a form is offered to
SIMPLE; whether a form slower than the control on the host is worth a second path there; rank 5c's records;
the PCG accumulation's device form.

## 7. Common rules and stop conditions

- No file outside the table. A file the phase's own scope needs gets its row first, with the reason in Progress.
- No seed, fixture or count changed to pass. Git is read-only: nothing is committed or pushed.
- No new key but `refine=` and `cell=`. No new tester file but decision 4's.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.
- Every number carries its origin (*measured*, *derived*, *exact*, *read*, *chosen*, *guessed*).
- One heavy job of the run at a time; nothing else of the run's runs while a bracket is timed.
- The run starts from the commit that holds this plan with its rulings, and takes nothing from master while it
  runs.
- Where the base's accumulation and the new reference differ by more than the order of the sums, the oracle
  decides which is right, and a defect of the base is recorded and not restored.

**Stops** (what was found, its smallest case, the options and a recommendation):

- a premise of section 2 that the code contradicts, in either repository;
- an identity of contract 5 that an item cannot keep, or a digest that moves under `refine=none`;
- a calibration that would have to move by more than contract 3 allows, or an oracle's formula that would change;
- SIMPLE's form of a member that the toy cannot take without a member this plan trims;
- a deleted name that a file outside Phase 1's rows uses;
- the control failing its own cases of acceptance 5, or its S1 above 10 % of searches (*guessed*: the control
  would then be no reference, and the bar of decision 19 would pass anything);
- a kernel source that would have to change;
- for Parts B and C: a phase of the part before whose exit is not in Progress.

No ruling may waive: zero warnings in both builds; the off-state check; the walk's bytes against the serial
reference; contract 7's digests; the bars of decision 19 frozen before a form is run.

## 8. Phases

Time boxes are *guessed*; a box that is reached is written into Progress with what is left, and the run stops for
a ruling if what is left needs more than half the box again.

### Phase 0: the base (box: 2 h)

Build Debug and Release, run the common gate, record every suite's assertion count on both devices and keep the
Release executable. Read section 2's first table again at SIMPLE `ffe9b60a9` for the rows Part A edits. Record
the PCG's accumulator and solve digests at the tester's sizes, the chain's digests, the teams the PCG tester
runs and what `bench_kernel_forms suite=sizes` takes from the probe; run the identity cases twice. Run the
compiler probe for the users of `builder` and of each gridding oracle entry.

Exit: the gate's result, the counts, the digests and the probe's lists are in Progress; no premise failed.

### Phase 1: the gridding family leaves (box: 6 h)

Decisions 2 to 5. The eleven files; the section of `mlxf_toy_seam_tester.f90`; the type, the interfaces and the
case of `mlxf_bench_workflow.f90`; the two procedures `mlxf_bench_kernel_forms.f90` takes from the probe; the
records of `mlxf_fast_tester.f90`; the block of the off-state program and its CMake line; the registry's
benches and suites; the constants of `mlxf_test_defs` that lose their last user; both ledgers; the launcher,
the summary's comment and the off-state script; the three `.inf` files.

Exit: acceptance 1.

### Phase 2: the PCG toy accumulates as SIMPLE does (box: 8 h)

Decisions 6 to 8: the sweep, the half accumulators, the records, the serial reference in the tester, the
callers in the chain and its tester.

Exit: acceptance 2 and its two plants.

### Phase 3: the sums and the small items (box: 3 h)

Decisions 6 (the shell sums) and 9.

Exit: acceptance 3.

### Phase 4: Part A's record and the pin (box: 3 h)

The ledger's header and comments. The README's workflow table, `doc/how2s/how2run_workflows.md`, the toy
policy, pages 4, 5, 7, 9, 10, 11, 12 and 13 and the pages' index take the code as it is (decision 3). The code map
is regenerated. Progress takes Part A's record, and run `mlxf_fill_a` writes its report (decision 1).

Exit: acceptance 4; the common gate; rule `humandocs` passes.

### Phase 10: the base of the fill (box: 2 h)

On the tree Phase 4 leaves. Read SIMPLE's neighbourhood fill (decision 12), the search objects' prior weight on
the map path, and the defaults of `trs` and the prior's width (decision 13). Time today's `match` at the bench
size in one bracket, both modes, and `bench_polar_table suite=maps` on both devices.

Exit: the three readings, the bracket and the map rates are in Progress; the Release executable is kept.

### Phase 11: the search object (box: 6 h)

Decision 10, on the host route. The device backend refuses `minimize_in_cell` with its reason.

Exit: acceptance 5 and its plant.

### Phase 12: the driver's map path (box: 8 h)

Decisions 11 and 12.

Exit: acceptance 6 and its plant.

### Phase 13: the workflow, the chain and the unit costs (box: 6 h)

Decisions 13 to 16. The unit costs on both routes: one scan; one memo of a shifted reference; one map's
construction, selection and reduction at the screen's band and at the full band with 16 orders; the solve's
seconds a search in the control. The thread-seconds of the width for references that were not refined.

Exit: acceptance 7.

### Phase 20: the oracle of the cell, the control's profile and the model (box: 6 h)

Decisions 17 to 20 and 22. The oracle entry and its self-check. The control's S1 to S4 on the three seeds, the
bars frozen. The model's table and the form it selects.

Exit: the bars, the model and the selection are in Progress before any form's file is edited.

### Phase 21: F0 and F1 on the host (box: 5 h)

Exit: acceptance 8 for each, with the two planted forms failing; a form that fails is recorded with its S1 to S4
and removed.

### Phase 22: the selected fixed-work form on the host (box: 6 h)

Skipped, and said so, if decision 22 selected none.

Exit: acceptance 8.

### Phase 23: the device forms (box: 8 h)

For each form that passed: its graph on the fill's tiles, the agreement with its host form, decision 23's
bracket. F0's device form reads the row's maximum from the rows the device holds, if they are resident when the
screen runs; if not, F0 is the host's alone and the report says so.

Exit: acceptance 9; every form below 1.30 is gone from the tree, with its mechanism in Progress.

### Phase 24: the record (box: 5 h)

Pages 6, 13 and 14 (its first section's sentence on `lm`), the toy policy and the how-to take what is kept. The
code map is regenerated. The release gates. Write
`doc/implementation_notes/completed/mlxf_toy_fill_catchup_report.md` with "For SIMPLE" (decision 24), the text
for the roadmap's row, the history's entry and the crossings ledger, and a commit message.

Exit: every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_toy_fill_catchup.md` | Progress | all |
| `src/test/toys/recon/mlxf_toy_reconstructor.f90`, `mlxf_toy_reconstructor_mlx.f90`, `mlxf_toy_reconstructor_workspace.f90`, `mlxf_toy_reconstructor_workspace_graph.f90`, `mlxf_toy_reconstructor_workspace_pull.f90`, `mlxf_toy_reconstructor_tester.f90`, `mlxf_toy_matcher_3drec.f90`, `mlxf_reconstructor_host_fixture.f90`; `src/test/bench/mlxf_bench_reconstructor.f90`, `mlxf_bench_insert_probe.f90`, `mlxf_bench_workflow_insert.f90` | deleted | 1 |
| `src/test/oracles/mlxf_oracle_gridding_tester.f90` (new), `mlxf_oracle_gridding.f90`, `mlxf_oracle_insert_fixture.f90`, `oracles.inf` | the self-check's suite; entries without a user removed | 1 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | the reconstructor's section out | 1 |
| `src/test/bench/mlxf_bench_workflow.f90` | the `insert` case out (1); `refine=` and `cell=` (13, 21 to 23) | 1, 13, 21, 22, 23 |
| `src/test/bench/mlxf_bench_kernel_forms.f90`, `mlxf_bench_kernel_forms_src.f90` | the probe's two procedures | 1 |
| `src/core/fast/mlxf_fast_tester.f90` | the two kernels' source records out; nothing else | 1 |
| `test/offstate/CMakeLists.txt`, `test/offstate/mlxf_offstate_exec.f90`, `test/offstate/offstate.inf` | the reconstructor's table out | 1 |
| `src/test/framework/mlxf_test_registry.f90` | benches and suites out; the oracle's suite re-homed | 1 |
| `src/test/framework/mlxf_test_defs.f90` | constants without a user out (1); SIMPLE's constants of the fill, the sizes of `refine=map`, a calibration moved by contract 3 | 1, 2, 3, 11, 12, 13, 20 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` | the family's lines out; each item's lines; the pin in Phase 4 | 1, 2, 3, 4, 11, 12, 21, 22, 23 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py`, `scripts/check_toy_offstate.sh` | `insert` out; `refine=` passed on | 1, 13 |
| `src/test/toys/recon/recon.inf`, `src/test/bench/bench.inf` | the directories as they are | 1 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg.f90`, `mlxf_toy_reconstructor_pcg_accum.f90`, `mlxf_toy_reconstructor_pcg_tester.f90`, `mlxf_toy_reconstructor_pcg_tester_solve.f90` | the accumulation, the sums, the plan rule, their tests | 2, 3 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg_mlx.f90`, `mlxf_toy_reconstructor_pcg_workspace.f90` | `get_raw_accum`'s layout where the device route reads it, if needed | 2 |
| `src/test/toys/mlxf_toy_hybrid_cycle.f90`, `mlxf_toy_hybrid_cycle_tester.f90`, `src/test/bench/mlxf_bench_workflow_hybrid.f90` | `accumulate_batch`'s callers (2); the chain's `refine=` (13) | 2, 13 |
| `src/test/bench/mlxf_bench_workflow_pcg.f90`, `mlxf_bench_recon_pcg.f90` | a caller of a changed dummy list, if needed | 2 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90` | `set_limits`, the collapsed domain (3); the frame (11); the forms (21, 22) | 3, 11, 21, 22 |
| `src/test/toys/polar/mlxf_toy_polarft_corr.f90`, `mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_objfun_tester.f90` | the scan at a shift | 11 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90`, `mlxf_toy_eul_prob_tab_utils.f90`, `mlxf_toy_eul_prob_tab_tester.f90` | the map path; F0's read of the row | 12, 21 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab_neigh.f90`, `mlxf_toy_eul_prob_tab_neigh_tester.f90` | decision 12, if built | 12 |
| `src/test/toys/polar/mlxf_toy_polarft_block.f90`, `mlxf_toy_polarft_block_mlx.f90` | the row's maximum beside the draw (F0) | 21, 23 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap.f90`, `mlxf_toy_polarft_shiftmap_mlx.f90`, `mlxf_toy_polarft_shiftmap_tester.f90`, `mlxf_toy_polarft_workspace_shiftmap.f90`, `mlxf_toy_polarft_workspace_mapreduce.f90` | the mode's neighbours kept (F1); a map about a centre (F3) | 21, 22, 23 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_score.f90`, `mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lists.f90` | rows of shifted references as a graph (F2); the row's maximum (F0) | 23 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_fused.f90` and every other file with a kernel source | out of bounds | none |
| `src/test/bench/mlxf_bench_workflow_match.f90` | the stages of `refine=map`; the forms' key | 13, 21, 22, 23 |
| `src/test/bench/mlxf_bench_polar_table.f90` | a unit cost its suites do not time yet, if needed | 13 |
| `src/test/oracles/mlxf_oracle_polar_objfun.f90`, `mlxf_oracle_polar_tester.f90` | the oracle of the cell and its self-check | 20 |
| `src/test/toys/polar/polar.inf` | the directory as it is | 11, 12 |
| `README.md`, `doc/how2s/how2run_workflows.md`, `doc/policies/toy_example_policy.md`, `doc/policies/test_environment_policy.md` | the workflows and the forms as they are | 4, 24 |
| `doc/algorithms/04_compilation_and_kernels.md`, `05_reference_implementations.md`, `07_projection_and_insertion.md`, `09_pcg_reconstruction.md`, `10_kernel_forms.md`, `11_precision.md`, `12_determinism.md`, `13_cpu_and_gpu.md`, `doc/algorithms/README.md` | Part A | 4 |
| `doc/algorithms/06_polar_matching.md`, `13_cpu_and_gpu.md`, `14_polar_continuous_solve.md` | Parts B and C | 24 |
| `doc/code_base_map.md` | regenerated | 4, 24 |
| `doc/implementation_notes/completed/mlxf_toy_fill_catchup_a_report.md` (new) | run `mlxf_fill_a`'s report | 4 |
| `doc/implementation_notes/completed/mlxf_toy_fill_catchup_report.md` (new) | the report | 24 |

## Progress

(one entry per phase, written by the run)
