# CPU and GPU workflows, Part A report: the framework, `insert` and `match` (run `mlxf_workflows_a`)

Plan: [`planned/mlxf_cpu_gpu_workflows.md`](../planned/mlxf_cpu_gpu_workflows.md) (its Progress section holds every
number with its log). Machine: the M5 Ultra, in the session, 2026-11-28. Base: `da6a932` with the maintainer's
uncommitted formatter pass (31 files, ruling R1); nothing is committed, the change is the working tree. Diffs per
phase: `/Users/hael/agent_runs/mlxf_workflows_a/review/phase_N.diff`. Rulings (`spec/rulings.md`): R1 (the base), R2
(the idle condition: a load of at most 2.0), R3 (FFTW beside OpenMP, SIMPLE's precedent), R4 (`match`'s memoization is
the toy's), R5 (the reproduction of Phase 0's dense rate accepted as shown), R6 (a file-table row). This is the run's
one report: the run also wrote a shorter review report, `mlxf_cpu_gpu_workflows_report.md`, which repeated the
sections below and was removed after the commit that the message at the end names.

## What was learned

- **The dense table gains most with the GPU, against a sound baseline.** At three processes of ten threads, box 160,
  filling the table of 6,000 particles against 2,500 references per half is 26 times faster with the GPU (33 at one
  process). The toy's CPU route scales 9.9 times on ten threads and costs 12 to 14 thread-microseconds per pair,
  under the 15 of three times the recorded cost (*measured*, *derived*).
- **The whole `match` pass gains 5.6 times, 18 without the toy's memoization.** The toy memoizes its particles by a
  direct double-precision transform on the host in both modes (1.0 s of the GPU's 1.4 s pass); SIMPLE does it with
  FFTW. The GPU's pass also memoizes again every pass, as SIMPLE does each iteration, which costs its fill 4.6 % of
  the table benchmark's rate (R5).
- **The insertion gains 7.4 times against a CPU route that does not scale.** The host route is SIMPLE's loop with a
  parallel region per plane copy; ten threads are slower than one (0.93), so one process of one thread does all
  6,000 planes in about the time three processes of ten take for 2,000 each. The GPU's pull gives the CPU route's
  bits, at the reconstructor benchmark's speed (19,000 plane copies per second at three processes).
- **FFTW from Homebrew on arm64 has no SIMD codelets and its `fftw3f_omp` loads LLVM's OpenMP.** Linking
  `fftw3f_threads` first, as SIMPLE does, keeps one runtime (R3); alignment makes no difference to speed on this
  build (*measured*). FFTW makes the polar route's inverse transforms 2.86 to 2.89 times faster than the toy's direct
  sum on the fill, well over the 30 % rule.
- **The identity set reads the sub-suites' assertion counts.** Adding checks to `polarft_host` changed one of its 364
  lines; new checks of a route belong in a sub-suite the identity set does not read.
- **A host route with full rows kept is costly in memory**: `match`'s agreement at the bench size peaked at 1.25e11 B of
  footprint (both routes' rows); the gate runs it at `size=small` only.

## What changed, phase by phase

- **Phase 0** (`review/phase_0.diff`, the plan only): the base pinned and measured; the frozen spread 2.3 % and the
  base's rates; the stop for the idle load (R2).
- **Phase 1** (`review/phase_1.diff`, 18 files): FFTW's detection in `test/CMakeLists.txt` (`MLXF_HAVE_FFTW`, test
  executable only); `mlxf_test_fftw` with its stub and tester; `mlxf_test_bench_io` with its tester; the driver
  `mlxf_bench_workflow` with the `null` workflow; `scripts/run_workflow.sh`, `scripts/workflow_summary.py`; rule `fftw`
  in `scripts/check_rules.py`; the off-state program compiles the stub; registry rows, test definitions, `.inf` files,
  the code map.
- **Phase 2** (`review/phase_2.diff`, 7 files): the workflow `insert` (a new submodule), the driver's stage times and
  refusals, its sizes and reference cost.
- **Phase 3** (`review/phase_3.diff`, 18 files): R3 in `mlxf_test_fftw` and `test/CMakeLists.txt`; `l_fft` and the polar
  host route's FFTW transforms (calculator, core, block kernel, correlations); the checks of decision 9 in
  `polarft_objfun`; the workflow `match` (a new submodule); the off-state program's `l_fft` refusal; the toy policy's
  section 8, point 4.
- **Phase 4** (`review/phase_4.diff`): the protocol for both workflows and sizes; R4 in `workflow_summary.py`; the
  page `doc/algorithms/13_cpu_and_gpu.md` and its index entry; the README's section; the test policy's paragraph;
  this report and the run's review report.

In all, 19 files changed beside the base's, 2 of the base's formatter-pass files edited on top of it
(`mlxf_test_defs.f90`, `mlxf_test_registry.f90`), and 13 new, none under `src/core`, `src/defs` or `build/gen`.

## Decisions taken under delegation

Each is recorded with its reason in the Progress entry of its phase.

- Phase 0: all four base rates through `run_parts.sh` at ten threads; the dense case `2500_1` with 2,000 particles and
  the fused tail; the spread's measure fixed before the runs (the larger of go-to-exit and summed median rate).
- Phase 1: FFTW detected inline in `test/CMakeLists.txt` (no find module); plans `FFTW_ESTIMATE`; executions return a
  status (no string in a region); the testers as sub-suites of `fft` and `io`; the record's layout and the launcher's
  appended lines (peak resident size, invocation, load); the headline from the shared clock; a seed invocation for
  run_parts' guard; the executable from `MLXF_TEST_EXEC`; the workflow as an abstract type of stages, one submodule
  each.
- Phase 2: the planes' preparation is the batch's gathering (the toy has no images); `sampl_dens_correct` per half
  before the kill; identity asserted for the corrected halves too; the reproduction by Phase 0's definition (the
  summed median rate); the reference cost written at box 160 only.
- Phase 3: the assignment stage is the driver's best pair; synthetic data seeded per particle; the GPU's block a whole
  half at bench and 128 particles at small (footprint); the agreement on full rows with the draws checked on each
  route; the plans an allocatable member (no realignment of the class).
- Phase 4: R4's second headline from the profile stage times; the flags from Phases 2 and 3's one-part runs; the
  README's small-Mac command (`nparts=2 nthr=4`, *guessed*).

## Deviations from the plan

- Decision 6 named `fftw3f_omp` first; R3 put `fftw3f_threads` first and added the threads gate, FFTW's buffers and
  aligned row plans (Phase 3, before any transform was timed).
- Decision 12's idle condition: a load of at most 2.0, not under 1.0 (R2; the idle M5 holds 1.4 to 1.9).
- Phase 3's exit "the GPU pass at one part reproduces Phase 0's dense rate within the frozen spread" was not met
  (4.6 % under) and was accepted as shown (R5).
- `test/CMakeLists.txt` was edited in Phase 3 (R3 a; R6 added the phase to its row). The toy policy's sentence on the
  gridding route (Phase 2's change) was rewritten in Phase 3, the phase the table gives that file.
- A "rated" rate tried in Phase 2 was the wrong measure and was removed before the final build; a first version of
  Phase 3's checks sat in the identity set's sub-suite and was moved.
- Expected and not seen: none of the guessed `size=small` bounds failed.

## Evidence against the baseline

- Every phase: Debug and Release built from scratch with warnings as errors, zero warnings; the fast gate 13/13
  (Release 17.71 s at the base, 14.44 s at the end); `check_tree.sh` passed; the identity set byte for byte the base's
  (364 lines, SHA-256 `e2d65e88...33dba5`); `check_toy_offstate.sh --exec` passed.
- The planted violations of section 6 each failed and were removed: FFTW names and a binding outside its module, the
  definition in `src/core`, FFTW in the library's CMake, an MLX array in `mode=cpu`, a one-ulp weight in the
  insertion's host route (agreement fails), a 1e-3 perturbation of the polar FFTW path (the oracle's bounds fail).
- Decision 9 before timing: the polar host route with FFTW within `POLAR_SCORE_TOL`, `POLAR_CC_TOL` and the host
  route's e_cpu bound on three seeds; the insertion's host route the pull's bits.
- Decision 10: `insert` bit for bit at both sizes; `match` within the sum of the two routes' bounds at `size=small`.
- The table (decision 12, two invocations per mode, a third where needed), seconds per pass, CPU route / GPU:

  | `nparts=3 nthr=10` | `size=bench` | `size=small` |
  | --- | --- | --- |
  | `insert` | 2.385 / 0.322: **7.41** | 4.955 / 0.291: **17.0** |
  | `match` | 7.973 / 1.415: **5.63** | 1.643 / 0.354: **4.64** |
  | `match` without the toy's memoization | 6.933 / 0.383: **18.1** | 1.442 / 0.158: **9.1** |

  Spreads of a mode's invocations 0.18 % to 1.54 %, and 2.43 % over the three of `match`'s GPU at `size=small`.

## Left open for the maintainer

- **Reported, not gated**: every ratio; the flags (the insertion's "weak scaling" and "slow baseline", `assign`'s
  "weak scaling", `match`'s toy stage); the stage shares; the footprints; the count of minimising rotations that
  differ between `match`'s routes (48 and 61 of 1.8e7 pairs).
- **Follow-up runs**: Part B (`reproject`, `pose`, `pcg` and their host routes, R4's FFTW memoization of particles,
  the settings 1 x 30 and 6 x 5). The insertion's CPU route as written does not use its team; whether SIMPLE's does
  is not measured here.
- **For the hold**: the command's surface, the record's layout, the page's wording, the first table.
- **Proposals** (not applied: skills and CLAUDE.md are not this run's): the testing reference could say that the
  identity set reads sub-suites' assertion counts, and that a new check of an existing route goes to a sub-suite the
  identity set does not read.

## Commit message

```
CPU and GPU workflows, Part A: a toy's workflow on its CPU route and with the GPU, side by side (run mlxf_workflows_a)

scripts/run_workflow.sh runs a toy workflow twice in the same nparts x nthr
setting, on the toy's own CPU route (plain Fortran under OpenMP, FFTW in
single precision where it transforms, no MLX array) and with the GPU, and
prints the two stage by stage (scripts/workflow_summary.py), with flags for
a weak baseline. Records follow SIMPLE's benchmark report layout. FFTW is
found by test/CMakeLists.txt and linked to mlxf_test_exec only (rule fftw);
fftw3f_threads first, so one OpenMP runtime is loaded. Workflows: null (the
framework's check), insert (the gridding insertion, the CPU route's bits on
the GPU) and match (the dense polar table; the polar host route gains l_fft,
FFTW's inverse transforms in SIMPLE's plan shape, default off). On the M5
Ultra at 3 x 10, box 160: insert 7.4x against a CPU route that does not
scale, match 5.6x (18x without the toy's own particle memoization; the fill
26x). The identity set and the off-state check are the base's bytes.

New files:
  doc/algorithms/13_cpu_and_gpu.md
  doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_a_report.md
  doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_report.md
  scripts/run_workflow.sh
  scripts/workflow_summary.py
  src/test/bench/mlxf_bench_workflow.f90
  src/test/bench/mlxf_bench_workflow_insert.f90
  src/test/bench/mlxf_bench_workflow_match.f90
  src/test/bench/mlxf_bench_workflow_null.f90
  src/test/framework/mlxf_test_bench_io.f90
  src/test/framework/mlxf_test_bench_io_tester.f90
  src/test/framework/mlxf_test_fftw.f90
  src/test/framework/mlxf_test_fftw_tester.f90
```
