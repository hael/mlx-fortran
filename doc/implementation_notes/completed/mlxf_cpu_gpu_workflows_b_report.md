# CPU and GPU workflows, Part B report: three host routes, `reproject`, `pose`, `pcg` and the full table (run `mlxf_workflows_b`)

Plan: [`planned/mlxf_cpu_gpu_workflows.md`](../planned/mlxf_cpu_gpu_workflows.md) (its Progress section holds every
number with its log). Machine: the M5 Ultra, in the session, 2026-11-28 22:55 to 2026-11-29. Base: `dff8010` (ruling
R6); nothing is committed, the change is the working tree. Diffs per phase:
`/Users/hael/agent_runs/mlxf_workflows_b/review/phase_N.diff`. Evidence:
`/Users/hael/agent_runs/mlxf_workflows_b/scratch/keep/phase<N>`. Rulings applied (`spec/rulings.md`): R2 (the idle
load of at most 2.0), R3 (FFTW beside OpenMP), R4 (the memoization through FFTW), R5 (this is the run's one report;
`mlxf_cpu_gpu_workflows_report.md` is not written), R6 (the base, Phase 10's references, the insertion not decided),
R7 (Phase 10's ratios within 4.6 %). Part A's report is
[`mlxf_cpu_gpu_workflows_a_report.md`](mlxf_cpu_gpu_workflows_a_report.md).

## What was learned

- **Every toy class now has a CPU route, and each is at least as close to its reference as the GPU route.** The
  projector, the Cartesian calculator and the PCG reconstructor run on host arrays in SIMPLE's loop order with FFTW;
  each met the bound frozen for the device on the first attempt, nothing tuned (*measured*: sections 7.65e-07 of a
  gate of 3.006e-06; pose objective 1.62e-07 of 2.372e-07; PCG operator 1.51e-07 of 8.077e-07). No `new` answers
  "the toy has no host route" any more.
- **With the GPU added to three processes of ten threads, at box 160** (*measured*, seconds per pass, CPU route /
  GPU): `match` 6.99 / 0.498, **14.0** times; `reproject` 0.841 / 0.145, **5.8**; `pose` 5.85 / 1.12, **5.2**; `pcg`
  (one process of 30 threads) 0.769 / 0.250, **3.1**; `insert` 0.228 / 0.326, **0.70**: the CPU route leads.
- **Where the gain is and where it stops.** The table's fill gains 19.6 times, the sections' gather about 70, the
  pose refinement 5.4, the PCG solves 4.3 and 4.8. What the GPU leaves is host work: the padded volume's transform
  and the references' memoization in `reproject` (80 % of the GPU's pass), the assembly in `pcg` (44 %), the
  particles' memoization in `match` (19 %).
- **The particle memoization was the toy's artifact** (R4): through FFTW it went from 1.04 s to 0.087 s a pass in
  both modes, and `match`'s ratio from 5.6 to 14.
- **How the threads are cut matters for the GPU.** `pose` with the GPU takes 1.82 s in one process of 30 threads,
  1.12 s in three of ten and 1.01 s in six of five, for the same 30,000 particles; `match` 0.70, 0.50 and 0.49 s.
  `insert` gains only when one process has the GPU to itself (1.21).
- **Two CPU baselines are flagged.** `reproject`'s sections cost 52 thread-nanoseconds per sample with one thread and
  132 at three processes of ten, against a limit of 36, and scale 5.6 times on ten threads; `pcg`'s assembly scales
  5.0 times. Both ratios are, if anything, generous to the GPU there. `match`'s fill is sound
  (9.5 times on ten threads, 12 to 14 thread-microseconds per pair against a limit of 15), `pose` scales 7.8 times,
  the PCG solves 6.7 and 6.9.
- **`CARTFT_SOLVE_TOL` (1e-10) cannot be the agreement of two single-precision routes** (Phase 12): the routes end
  6e-07 pixels apart, the GPU route's own floor. And without FFTW `pose` has no CPU pass, against decision 6's
  list.

## What changed, phase by phase

- **Phase 10** (`review/phase_10.diff`, the plan only): the base `dff8010` built and gated; Phase 0's three GPU rates
  inside their frozen ranges; the ratios of `insert` (0.710 against R6's 0.701) and `match` (5.61 against 5.63)
  reproduced.
- **Phase 11** (`review/phase_11.diff`): the projector's host route (`pad_fft`, `expand_cmat`, the gather of
  `fproject_polar_batch_opt`, `vol_pad2ref_pfts_opt` into the calculator's host route); R4 (`l_fft` governs the
  memoization of particles and of the host route's references, on both backends; forward row transforms in
  `mlxf_test_fftw`); the workflow `reproject` (new submodule); the seam's and the off-state program's refusals
  became cycles; the toy policy.
- **Phase 12** (`review/phase_12.diff`): the Cartesian calculator's host route (`set_ref`, `predict`,
  `pose_normal_terms`, `pose_normal_terms_batch`) and the optimizer's team loop (one particle per thread, each solve
  to its end); the workflow `pose` (new submodule); the summary's scaling flag by rate.
- **Phase 13** (`review/phase_13.diff`): SIMPLE's host engine in `mlxf_toy_pcg_solver` (`pcg_operator`,
  `pcg_solve`); the reconstructor's host route (the five operator procedures, `set_raw_accum`, `end_accum`,
  `solve_accum`); the workflow `pcg` (new submodule), run as one process (decision 2); six lines of the mirror
  ledger.
- **Phase 14** (`review/phase_14.diff`): the full table (five workflows, two sizes at 3 × 10, 1 × 30 and 6 × 5 at
  the bench size, the one-part scaling runs); the page `doc/algorithms/13_cpu_and_gpu.md` rewritten for five
  workflows; one pointing line in pages 06 to 09 and the index's section; the README's section; the test policy's
  paragraph; the toy policy's section 8, point 4, with its lead paragraph; one sentence of
  `scripts/workflow_summary.py`; this report.

Files changed against `dff8010`, none under `src/core`, `src/defs` or `build/gen`:
`doc/algorithms/06_polar_matching.md`, `07_projection_and_insertion.md`, `08_pose_refinement.md`,
`09_pcg_reconstruction.md`, `13_cpu_and_gpu.md`, `README.md` (the index); `README.md`; `doc/code_base_map.md`;
`doc/implementation_notes/planned/mlxf_cpu_gpu_workflows.md`; `doc/policies/toy_example_policy.md`,
`test_environment_policy.md`; `scripts/run_workflow.sh`, `workflow_summary.py`, `toy_mirror.txt`;
`src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_match.f90`; `src/test/framework/mlxf_test_defs.f90`,
`mlxf_test_fftw.f90`, `mlxf_test_fftw_tester.f90`; `src/test/toys/cartft/mlxf_toy_cartft_calc.f90`,
`mlxf_toy_cartft_calc_tester.f90`, `mlxf_toy_cartft_pose_opt.f90`, `mlxf_toy_cartft_pose_opt_tester.f90`;
`src/test/toys/mlxf_toy_seam_tester.f90`; `src/test/toys/polar/mlxf_toy_polarft_calc.f90`,
`mlxf_toy_polarft_core.f90`, `mlxf_toy_polarft_memo.f90`; `src/test/toys/projector/mlxf_toy_projector.f90`,
`mlxf_toy_projector_pft_batch.f90`, `mlxf_toy_projector_tester.f90`; `src/test/toys/recon/mlxf_toy_pcg_solver.f90`,
`mlxf_toy_reconstructor_pcg.f90`, `mlxf_toy_reconstructor_pcg_tester.f90`,
`mlxf_toy_reconstructor_pcg_tester_solve.f90`; `test/offstate/mlxf_offstate_exec.f90`. New:
`src/test/bench/mlxf_bench_workflow_reproject.f90`, `mlxf_bench_workflow_pose.f90`, `mlxf_bench_workflow_pcg.f90`,
and this report.

## Decisions taken under delegation

Each is recorded with its reason in the Progress entry of its phase.

- Phase 10: "run once" is one call of `run_workflow.sh all`; the reproduction criterion written before the runs; the
  workflows run a second time with every go at an idle load, the first run kept and reported.
- Phase 11: the host projector plans at `new` and is refused there without FFTW; `cmat_exp` public as SIMPLE's; R4
  taken wider than its letter (the references too, both backends, the GPU mode sets `l_fft`), so the summary's
  toy-stage flag is empty; `mode=agree` of `reproject` judged with `PROJ_BENCH_ERR`'s gate after the fixtures' bound
  failed at the workflow's geometry; `size=small` frozen at 2,000 directions with passes under 0.2 s (the footprint
  bound taken as binding).
- Phase 12: `mode=agree` of `pose` asserts the sum of the two routes' frozen recovery bounds, not
  `CARTFT_SOLVE_TOL`; without FFTW the CPU pass of `pose` is refused; the host evaluation's precision split; one
  slot per band on the host; no switch in `cartft_pose_opt`; a part refines its own batches; the summary's scaling
  flag compares rates.
- Phase 13: `get_pcg_operator` stays refused on the host backend (its vectors are device arrays); SIMPLE's engine
  names kept and renamed on import; centre embedding as SIMPLE's; plans at `new`; the raw accumulators kept until
  `end_accum` succeeds; the workflow's system and iterations; `end_accum`'s weak scaling left as measured. (That
  `pcg` runs as one process is decision 2's and a ruled default, not a decision of the run, although Phase 13's
  entry lists it.)
- Phase 14: the two side settings run by one call of the command each (two invocations per mode, more than the
  "one invocation each" of the phase's text, with no new key); `pcg` not run again in them (it is one process of 30
  threads in all three); decision 11's one-part runs all measured again on the final build; the one-thread run of
  `match` with `passes=3`; the release gate with `--allow-dirty`.

## Deviations from the plan

- **Phase 12's exit names `CARTFT_SOLVE_TOL` for the agreement; it is not met to the letter** (the bound used is
  decision 10's sum of the routes' bounds). No existing bound was widened.
- **Decision 6 lists `pose` among the workflows that run without FFTW; its CPU pass is refused there** (decision 7
  forbids a direct sum for the new host routes).
- Phase 11's `mode=agree` uses the bench geometry's frozen error, not the fixtures'; its `size=small` does not meet
  decision 3's lower bound of 0.2 s a pass (*guessed* bounds).
- Phase 10 ran the workflows twice (the timing script had capped the idle wait).
- Phase 14 ran two invocations per mode in the side settings where the text asks for one, and its timing took
  longer than the phase's box (the idle-load waits after every 30-thread invocation).
- Expected and not seen: no host route missed its bound; the identity set and the off-state check never moved; the
  fast gate grew by 0.82 s in Release (2.0 s allowed).

## Evidence against the baseline

- Every phase with code (11 to 13): Debug and Release built from scratch with warnings as errors, zero warnings; the
  fast gate 13/13 (Release 14.58, 14.65, 15.47 s); `check_tree.sh` passed; the identity set byte for byte the base's
  (364 lines, SHA-256 `e2d65e88...33dba5`, *exact*); `check_toy_offstate.sh --exec` passed. `MLXF_CTEST_BUDGET` is 13.
- Decision 9 before timing, each on the first attempt: the tables in the entries of Phases 11 to 13. Planted
  violations of 1e-3 in each host route fail (9 and 6 checks; the pose ceilings; 18 of 273) and were removed.
- Decision 10: `mode=agree` passes for the five workflows at `size=small` on the final tree
  (`scratch/keep/phase14/logs/agree_*.log`); `insert` bit for bit; the PCG maps repeat bit for bit on both routes.
- Team independence: the sections at 1, 2 and 4 threads, a particle's refined pose at 4 threads against 1, and the
  PCG map at 4 against 1, all bit for bit.
- The table (decision 12; two invocations per mode, a third where the spread asked; every go at a one-minute load of
  at most 2.0), seconds per pass, CPU route / GPU: ratio, *measured*, `scratch/keep/phase14/workflows/BENCH`:

  | Workflow | bench, 3 × 10 | small, 3 × 10 | bench, 1 × 30 | bench, 6 × 5 |
  | --- | --- | --- | --- | --- |
  | `insert` | 0.2283 / 0.3256: **0.70** | 0.1281 / 0.2859: 0.45 | 0.4972 / 0.4115: 1.21 | 0.2245 / 0.3366: 0.67 |
  | `match` | 6.988 / 0.4983: **14.0** | 1.492 / 0.2030: 7.35 | 7.128 / 0.7043: 10.1 | 7.017 / 0.4915: 14.3 |
  | `reproject` | 0.8411 / 0.1446: **5.82** | 0.08402 / 0.01275: 6.59 | 0.3608 / 0.06733: 5.36 | 1.554 / 0.2772: 5.61 |
  | `pose` | 5.846 / 1.120: **5.22** | 0.9342 / 0.3875: 2.41 | 5.636 / 1.816: 3.10 | 5.989 / 1.007: 5.95 |
  | `pcg` (one process of 30) | 0.7694 / 0.2499: **3.08** | 1.100 / 0.2530: 4.35 | the same run | the same run |

- On the final tree: `scripts/release_gate.sh --allow-dirty` passed (the working tree exported, Debug and Release
  from scratch with warnings as errors, the fast gate 13/13 in each, no skip, 1 GPU device, the consumer, embed and
  off-state checks; 132 s); `scripts/check_tree.sh` passed and `check_rules.py` reports every rule holding
  (`scratch/keep/phase14/logs`).

## Left open for the maintainer

- **To rule:** the agreement bound of `pose` (decision 10's sum, in place of `CARTFT_SOLVE_TOL`); decision 6's
  bullet on `pose` without FFTW; the agreement bound of `reproject` (`PROJ_BENCH_ERR`'s gate); R4's wider reading;
  `reproject`'s `size=small` under 0.2 s a pass.
- **The insertion in the comparison is not decided** (R6). With processes sharing the GPU the CPU route's slabs lead
  (0.70 at 3 × 10, 0.67 at 6 × 5, 0.45 at box 64); one process with the GPU to itself gains 1.21. The pages state
  the measurement and promise no gain.
- **Flags, reported and not gated:** `reproject`'s sections (weak scaling 5.57; slow baseline 1.45 of the limit with
  one thread, 2.59 with ten, 3.67 at 3 × 10, 4.90 at 1 × 30); `reproject`'s `pad_fft` (5.68) and `memoize_refs`
  (5.10, a stage of 0.2 ms); `pcg`'s `end_accum` (5.00) and `set_raw_accum` (1.00, a serial copy); `insert`'s
  insertion (5.43 against one thread of the plane by plane loop) and its three small stages (not threaded).
  `match`'s `memoize_ptcls` (3.39, 1 % of the CPU pass) and `assign` (1.02, a stage of 2 ms); its fill has none
  (9.48; 11.9 thread-microseconds per pair at one part, 13.8 at three, *derived*). `pose` has no flag (7.8 on ten threads). The spread went beyond 2.3 % and a third invocation ran
  for `reproject` at bench (CPU 2.79 %, GPU 4.22 %), `insert`'s GPU at small (2.37 %) and `match`'s GPU at 6 × 5
  (0.699, 0.492, 0.489 s: the first is an outlier, kept and reported).
- **Not diagnosed:** why the CPU gather of `reproject` costs more per sample with more threads at work (52, 93, 132,
  176 thread-ns); why `pose` with the GPU is slower in one process of 30 threads than in six of five (the likely
  cause, one driving thread per process, was not measured apart); why `pose` gains only 2.4 times at box 64.
- **Follow-up, not started:** threading the density statistics of the PCG assembly (host code of both routes, the
  next bottleneck of `pcg` with the GPU); a chained iteration, which the plan excludes; the hold's items of Part A
  (the command's surface, the record's layout, the page's wording), released by the launch and still open to the
  review (R6).
- **Proposals** (not applied: skills and `CLAUDE.md` are not this run's): a reconstructor's `msg` survives `kill`
  and `new` and could be cleared by `new`; the Cartesian calculator's form setters on a host calculator answer with
  the wording of "no calculator"; the projector's tester labels the host form with the device's name; the test
  rules could say that a fresh executable of a hand-configured tree is `test/mlxf_test_exec` until the install
  copies it, and that a timing script must not set `RUN_PARTS_LOAD_WAIT`.

## Commit message

```
CPU and GPU workflows, Part B: every toy class on the host, the workflows reproject, pose and pcg, and the full table (run mlxf_workflows_b)

The projector, the Cartesian calculator with its pose optimizer and the PCG
reconstructor gain host routes in SIMPLE's loop order, single precision under
OpenMP, with FFTW (test executable only); each is held to its oracle at the
bound frozen for the device route, and no toy answers "no host route" any
more. mlxf_toy_pcg_solver is SIMPLE's host engine (pcg_operator, pcg_solve)
beside the device one. Under l_fft the polar calculator memoizes particles and
host references with FFTW on both backends (default off; the identity set and
the off-state check are the base's bytes). scripts/run_workflow.sh all now
runs insert, match, reproject, pose and pcg (pcg as one process with all the
threads). On the M5 Ultra at 3 x 10, box 160, CPU route over GPU: match 14.0,
reproject 5.8, pose 5.2, pcg 3.1, insert 0.70 (the CPU route's slabs lead
when three processes share the GPU). doc/algorithms/13_cpu_and_gpu.md has the
table in three settings and two sizes, the stage shares, the flags of a weak
baseline and the next bottleneck of each workflow.

New files:
  doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_b_report.md
  src/test/bench/mlxf_bench_workflow_pcg.f90
  src/test/bench/mlxf_bench_workflow_pose.f90
  src/test/bench/mlxf_bench_workflow_reproject.f90
```
