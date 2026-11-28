# Review report of run `mlxf_workflows_a` (CPU and GPU workflows, Part A)

For the review of the raw diff. The plan's report, in the how-to's order and with the commit message, is
[`mlxf_cpu_gpu_workflows_a_report.md`](mlxf_cpu_gpu_workflows_a_report.md); every number with its log is in the plan's
Progress ([`planned/mlxf_cpu_gpu_workflows.md`](../planned/mlxf_cpu_gpu_workflows.md)). Base: `da6a932` plus the
maintainer's uncommitted formatter pass (R1), which the diff contains and which is not this run's work (31 files: the
`git status` of Phase 0, `scratch/keep/phase0/base_status.txt`). Machine: the M5 Ultra, 2026-11-28.

## What changed, phase by phase

| Phase | Diff | What |
| --- | --- | --- |
| 0 | `/Users/hael/agent_runs/mlxf_workflows_a/review/phase_0.diff` | the plan's Progress only: the base measured, the frozen spread 2.3 %; one stop (idle load), answered by R2 |
| 1 | `.../review/phase_1.diff` | the framework: FFTW's detection (test executable only), `mlxf_test_fftw`, `mlxf_test_bench_io`, `mlxf_bench_workflow` with `null`, `run_workflow.sh`, `workflow_summary.py`, rule `fftw`, the off-state stub |
| 2 | `.../review/phase_2.diff` | the workflow `insert` |
| 3 | `.../review/phase_3.diff` | R3 (FFTW beside OpenMP), `l_fft` and the polar host route's FFTW transforms with their checks, the workflow `match`, the toy policy's section 8; one stop (the dense rate's reproduction), answered by R5 |
| 4 | `.../review/phase_4.diff` | the table (both workflows, both sizes), R4 in the summary, the page `doc/algorithms/13_cpu_and_gpu.md`, the README's and the test policy's sections, the reports |

Files outside the base's formatter pass: 19 changed, 13 new (the commit message lists them); two of the formatter
pass's files (`mlxf_test_defs.f90`, `mlxf_test_registry.f90`) were edited on top of it. Nothing under `src/core`,
`src/defs` or `build/gen`; the library, its package files and its install never name FFTW.

## Decisions taken under delegation

Listed in the plan's report (section "Decisions taken under delegation") and each in its phase's Progress entry with
its reason. The ones worth a reviewer's look: the record's layout and the lines `run_workflow.sh` appends to it
(Phase 1); the seed invocation `run_workflow.sh` runs for `run_parts.sh`'s memory guard (Phase 1); "the planes'
preparation" and "the assignment" as the drivers' own stages, since the toys have neither (Phases 2, 3); the GPU
block of 128 particles at `size=small` for the footprint (Phase 3); R4's second headline from the stage times
(Phase 4).

## Deviations from the plan, and why

- R2: the idle condition is a load of at most 2.0 (the idle M5 holds 1.4 to 1.9).
- R3: `fftw3f_threads` before `fftw3f_omp` (Homebrew's `_omp` loads LLVM's OpenMP), SIMPLE's threads gate, FFTW's
  buffers, aligned row plans; R6 gave `test/CMakeLists.txt` to Phase 3 for it.
- R5: `match`'s GPU dense rate at one part is 4.6 % under Phase 0's frozen range, the cost of memoizing particles
  every pass; accepted as shown (Phase 0's benchmark rerun on the build, and the fill without the second
  memoization, both in range or above).
- R4: `match`'s ratio is given with and without the toy's memoization stage.
- The toy policy's sentence on the gridding route, Phase 2's change, was rewritten in Phase 3 (the phase the table
  gives the file).

## Evidence against the baseline

Every phase: both builds from scratch without a warning, the fast gate 13/13, `check_tree.sh`, the identity set (364
lines) byte for byte the base's, the off-state check. The planted violations of section 6 each failed and were
removed. The host routes were judged before they were timed (decision 9) and agree with the GPU's (decision 10:
`insert` bit for bit, `match` within the routes' bounds). The table at `nparts=3 nthr=10`, CPU route / GPU, seconds per
pass: `insert` 2.385 / 0.322 (7.4) at box 160 and 4.955 / 0.291 (17) at box 64; `match` 7.973 / 1.415 (5.6), 18 without
the toy's memoization, and 1.643 / 0.354 (4.6), 9.1 without it. Logs: `/Users/hael/agent_runs/mlxf_workflows_a/scratch/keep/phase{0..4}/`.

## Left open for the maintainer

- The hold: the command's surface (`run_workflow.sh` and its keys), the record's layout, the page's wording, the
  first table.
- The insertion's CPU route does not use its team (ten threads slower than one); the flags report it, the page says
  what it means for the ratio. Whether SIMPLE's loop behaves the same is not measured.
- Part B, as planned, and R4's part of it (FFTW for the particle memoization under `l_fft`).
- A proposal for the testing skill (not applied): the identity set reads sub-suites' assertion counts, so a new check
  of an existing route belongs in a sub-suite the identity set does not read.
