# K9, Part B: the polar continuous solve on the device, and the workflows (run `mlxf_kernel_k9b`)

Report of the run that carried out Part B of [the plan](../planned/mlxf_kernel_k9.md), Phases 10 to 15, on the M5
Ultra, 2026-11-30, from base `e75045a` (Part A). The plan's Progress section holds the detail of every phase; this
report is what the maintainer reads. Nothing is committed: each phase's change is in
`~/agent_runs/mlxf_kernel_k9b/review/phase_N.diff` (`full_after_N.diff` has the whole tree), and the logs are under
`~/agent_runs/mlxf_kernel_k9b/scratch/keep/`.

## What changed, phase by phase

- **Phase 10, the base** (`phase_10.diff`; Progress only). Part A's counts, identity bytes (SHA-256 `4b824d79...41ff`)
  and Release digests re-read and equal. The library's transforms at lengths 144, 256, 364 and 384 on both devices:
  every error within 1.4e-6 on the GPU (2.5e-7 on the CPU), a call of a round's shape about 0.2 ms whatever its size.
  The import question of rule `seam` settled: the batched cut is a procedure of the Cartesian device workspace,
  reached through the glue.
- **Phase 11, the device in graph form and the lockstep batch** (`phase_11.diff`).
  - New: `mlxf_toy_polarft_workspace_grad.f90` (the resident rings and terms, the three evaluations as graphs) and
    `mlxf_toy_polarft_grad_mlx.f90` (the glue that answers a round of trial points).
  - Edited: the polar and Cartesian workspaces, the search (`joint_begin`, `joint_end`, the lockstep driver), the
    fixture and the testers (sub-suites `polarft_cont_device`, `pftc_shsrch_grad_device`, named-only
    `pftc_shsrch_grad_n64_device`), the seam tester, the off-state program, the registry, the defs, the two ledgers.
  - The sections and the three evaluations on both devices within four times seed 1's frozen values (ruling R8);
    planted poses recovered within the host's ceilings; every solve the same bits alone, in a batch and on any team.
    Stopped once on three GPU assertions above twice the frozen values, finished under R8.
- **Phase 12, the bench, the shares and the ceilings** (`phase_12.diff`). `bench_polar_solve` takes the device route
  and the suites `sweep`, `inframe` and (Phase 13) `terms`. The tile frozen at 16 by a sweep of 1 to 256; a round's
  shares; each evaluation with and without its matrix on the device; the two ceilings (3.13 and 2.78); decision 5's
  and decision 8's numbers.
- **Phase 13, the fused forms** (`phase_13.diff`). New: `mlxf_toy_polarft_workspace_fused.f90` (the shift
  evaluation's kernel, Metal and CUDA sources). The view's cut kernel in the Cartesian fused module. Both judged on
  the GPU at R8's values, bit-repeatable, with a fallback to the graph form; planted last-sample skips failed 24 and
  13 checks, a plain multiply in a CUDA constant failed rule `kcontract`.
- **Phase 14, the workflows and the verdicts** (`phase_14.diff`). New: `mlxf_bench_workflow_solve.f90` (the three
  workflows, one type). `mode=agree` and the 3 x 10 table; the verdicts: the shift evaluation's kernel kept (1.69 and
  1.57), the cut's kernel deleted (2.14 and 1.17) with its sources, keys, ledger lines, tests and plant.
- **Phase 15, the record** (this report; `phase_15.diff`). The algorithm page
  [`14_polar_continuous_solve.md`](../../algorithms/14_polar_continuous_solve.md), page 13's rows, the algorithms'
  index entry, the families note, the modes note (decision 7's outcome), the two policies, `README.md`; the gates.
- **A compiler defect, worked around.** In Release a fifth `mlx_custom_kernel` component of the polar workspace made
  `polarft_calc%kill` fail with a null access; the kernels are an allocatable array (`shift_kern(:)`). Not reduced to
  a reproducer.

## Rulings applied

- **R1, R2** (Part A): recovery judged against the oracle's reference solve; ceilings of 1e-3 px, 1e-3 cells and
  1e-4 rad, the objective within 1e-6 of its minimum, on every seed.
- **R3 to R7** (the hold): as in the plan's section 3; no change here.
- **R8** (Phase 11): the device's terms on seeds 2 and 3 are judged at four times seed 1's frozen values
  (`POLAR_CONT_DEV_FACTOR`); no value exceeded it afterwards, and the fused form's seed 1 values equal the graph form's.

## Decisions taken under delegation

All are recorded in the plan's Progress, in the phase's entry:
- The tile frozen at 16 by a rule written before the runs (Phase 12); the shares derived from separately timed
  arrays; `suite=inframe` and `suite=terms` added.
- Real columns transformed as complex, since MLX's real transform on the GPU pairs columns (Phase 11; apple question
  45).
- A form is asked of a round and not kept in the calculator, so the calculators' dummy lists stay; a tile that cannot
  run it runs the graph form (Phase 13).
- One type serves the three workflows; the counts, the calls' sizes and the start (0.6 pixel) (Phase 14).
- `mode=agree` judges the solves with a planted pose (the shift's planted rotation, the view's own reference) and
  prints the others, after the first judgement of all failed on the valley solves (Phase 14).
- The table at 3 x 10 only; 1 x 30 and 6 x 5 for the verdicts' forms alone (Phase 14).
- The form was deleted by the rule, without asking (Phase 14).

## Deviations from the plan

- **The continuous sub-suites' time:** 3.7 s in Release after Phase 13 (above decision 15's guessed 3.0 s), 2.4 s
  after the cut's kernel was deleted; no gate holds it.
- **The table's rows 1 x 30 and 6 x 5** exist only for the forms' verdicts; the other rows have the status "not run in
  this phase".
- **`mode=agree` of the shift solve** judges the planted rotation's candidate; the nine others agree to 1.5e-3 px
  (graph) and 2.6e-3 px (fused), printed.
- **The CUDA source** of the kept kernel was not run: no CUDA machine was in the run.
- **Doc ownership:** the roadmap, the index and the history were not edited (the controller's); their text is below.

## Evidence against the baseline

- **Builds and gates:** see "The last gates" below.
- **Identity and digests:** the identity set equals the base byte for byte at every phase's exit; Part A's Release
  digests are unchanged (shift `D18C575019EDFCE7`, joint `1D1A9A3B951B491B`, view `F8E36FDCD566046E`).
- **Planted violations:** each of Part B's failed its named check in a scratch copy (`keep/plants/`).
- **Accuracy:** the terms at the bench fixture against the oracle: shift 8.1e-8, 1.5e-7, 1.4e-7 (graph) and 9.6e-8,
  1.6e-7, 1.1e-7 (fused); view 8.2e-7, 1.8e-6, 6.9e-7.

## For the maintainer

### The three workflows, the host beside

Three processes of ten threads, the graph form, seconds a pass (CPU route / with the GPU), box 160 where "bench":

| Workflow, size | CPU (s) | GPU (s) | CPU / GPU |
| --- | --- | --- | --- |
| shift, small | 0.188 | 6.74 | 0.03 |
| shift, bench | 1.44 | 13.5 | 0.11 |
| joint, small | 0.250 | 1.56 | 0.16 |
| joint, bench | 0.921 | 1.54 | 0.60 |
| view, small | 0.940 | 3.91 | 0.24 |
| view, bench | 6.98 | 11.7 | 0.59 |

The host route is faster than the GPU at every row, by 1.7 to 33 times. At the bench fixture on 30 threads and one
process the host solves 192,000 shift, 11,000 joint and 1,160 view solves a second, the device in one batch 7,250,
3,220 and 551. The rows of one process of thirty and six of five exist for the kernels only.

### Each fused form, its ceiling and its verdict

| Form | Ceiling (Phase 12) | 3 x 10 | 1 x 30 | Verdict |
| --- | --- | --- | --- | --- |
| The view's cut | 3.13 | 2.14 | 1.17 | deleted (1.30 asked) |
| The shift evaluation | 2.78 | 1.69 | 1.57 | kept |

### A round's shares (a tile of 16)

| Solve, matrix | Round (ms) | Transforms | Cut | Transforms' share |
| --- | --- | --- | --- | --- |
| Shift, without / with | 0.326 / 0.356 | 0 | 0 | 0 |
| Joint, without / with | 0.375 / 0.734 | 0.180 / 0.497 | 0 | 0.48 / 0.68 |
| View, without / with | 1.99 / 2.47 | 0.368 / 0.679 | 1.71 | 0.19 / 0.28 |

The host's part is under 0.2 % of a round. A round is launch-bound; a tile of one entry costs 0.41, 0.39 and 2.0 ms.

### Each evaluation with and without its matrix; the break-even beside the host's

| Evaluation | Device without | Device with | Device ratio | Host ratio (Part A) |
| --- | --- | --- | --- | --- |
| Shift | 0.326 ms | 0.356 ms | 1.09 | 1.38 |
| Joint | 0.375 ms | 0.734 ms | 1.96 | 1.13 |
| View | 1.988 ms | 2.465 ms | 1.24 | 1.44 |

Against SIMPLE's recorded counts (19 evaluations of L-BFGS-B, 4 of `lm` a joint solve), `lm` stays the cheaper joint
solver on the device (1.96 x 4 = 7.8 against 19).

### Decision 5 and decision 8

- **Decision 5** (the shifted row over all 364 rotations, the alternating shift mode): the device makes it, the
  inverse transform of a tile's first series and its copy to the host, in 0.166 ms, **half (0.51) of a shift
  evaluation's 0.326 ms** (10.4 us an entry against 20.4 us). The mode's cost is therefore decided by how many times
  `lm` asks for it (at every accepted step) against L-BFGS-B (at most five times a search).
- **Decision 8** (SIMPLE's interpolated objective against the in-frame model): the in-frame minimiser is the planted
  pose to 1e-8 on every fixture; SIMPLE's minimiser from the planted pose lies 7e-5 to 2.7e-2 px away. The two
  objectives differ by 1.6e-6 to 5.3e-4 at the minimum (8 to 2,600 times the float32 error), and by up to 8.5 times
  as much about the planted pose.

### The hypotheses

- **H3** (the transforms are more than half of a joint or view round): true for the joint round with its matrix
  (0.68), not without (0.48); false for the view (0.19 to 0.28), whose round is 86 % the cut.
- **H4** (the shift workflow gains more than the pose workflow's 5.0 on its pass at three parts; the view less):
  false for both. The shift's gain is 0.11 (0.03 at `small`), the view's 0.59: the view gains more.
- **H5** (the two definitions differ by less than the float32 error at the minimum, more away from it): false at the
  minimum (8 to 2,600 times that error), true away from it.
- H6 (reported besides): the view's matrix costs 24 % and the shift's 9 % on the device, within the hypothesis; the
  joint's 96 % is outside it.

### What would carry to SIMPLE's CPU route as a toy's finding

- The lockstep batch is the structure SIMPLE's thread team already has (one solve a thread); nothing about the device
  changes the solver's decisions, which stay in double on the host and give the same bits in any batch or team.
- The view evaluation's cost is the cut (a new section at almost every evaluation): any saving there pays on the host
  as much as on the device, and the in-frame model (cut once for a pose, shifted in frame) is a different objective
  whose minimiser is the planted pose, which SIMPLE's interpolated one is not.
- The matrix's break-even: 1.38, 1.13 and 1.44 on the host; `lm` against L-BFGS-B is decided by the evaluations a solve.
- The shifted row costs half a shift evaluation.

None of these is SIMPLE's time; the toy's CPU route is not SIMPLE.

### The questions reserved for the maintainer (section 6)

- Whether the miniatures read like SIMPLE (the interfaces of Part A's report and this run's device submodules).
- Decision 5, now that the shifted row is half a shift evaluation on the device.
- Which solver each polar mode runs in SIMPLE, on either route; the break-evens above are what this plan adds.
- What decision 8's numbers mean for `cont_view`: a minimiser of SIMPLE's objective at a pose a quarter cell off the
  grid lies up to 3e-2 px from that pose; the in-frame model's does not.
- The reason for SIMPLE's commit `9c17b8ca8`, if it bears on `lm_solve`'s rules.
- Whether the device route of these three solves is wanted at all where cores are at hand; the result says it is
  not at three processes of ten threads on this machine; a machine with fewer cores was not measured.

### Proposals for the skills and CLAUDE.md (not applied)

- **`mlxf-modern-fortran`:** an `mlx_custom_kernel` component count in one derived type can crash `kill` in Release;
  hold kernels in an allocatable array.
- **`mlxf-binding`:** MLX's GPU `rfft` pairs columns, so a column's bits depend on its neighbour (question 45);
  where batch independence is a rule, transform real data as complex.
- **The testing reference:** a measure that needs a derivative the caller's round turned off must work on its own round.

## The last gates

Run on 2026-11-30 from the final tree (`~/agent_runs/mlxf_kernel_k9b/scratch/keep/logs/p15/`):

- Debug and Release from scratch in hand-configured trees with warnings as errors: 0 warnings in each; the fast gate
  13 of 13 in both (54 s and 30 s).
- `scripts/check_tree.sh`, `scripts/check_embed.sh`, `scripts/check_toy_offstate.sh --exec`,
  `scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty` (146 s; its build tree in the
  checkout deleted afterwards) pass; the formatters report 0 of 19 touched Fortran files needing a change.
- The identity set equals the base's byte for byte (SHA-256 `4b824d79...41ff`); Part A's Release digests are unchanged
  (shift `D18C575019EDFCE7`, joint `1D1A9A3B951B491B`, view `F8E36FDCD566046E`).
- `git status` shows file-table paths only; the six new files are those in the commit message.

## For the roadmap, the index and the history (the text to paste)

- **Roadmap, rank 2m:** "K9 Part B delivered 2026-11-30 (run `mlxf_kernel_k9b`, report
  `completed/mlxf_kernel_k9b_report.md`, ruling R8): the device route and the three workflows. The graph form is
  within four times seed 1's frozen terms on both devices and the solves of a lockstep batch (tiles of 16) are
  bit-repeatable over batches and teams. At three processes of ten threads the host route is faster than the GPU
  at every workflow and size (1.7 to 33 times). The shift evaluation's kernel is kept (1.69 and 1.57 times the graph
  form's pass at three and one processes), the view's cut kernel was deleted (2.14 and 1.17). Break-evens of the
  matrix on the device 1.09, 1.96 and 1.24 (host 1.38, 1.13, 1.44); the shifted row is half a shift evaluation.
  Rank 2m is closed; what remains is the maintainer's choice of solver and of route."
- **Notes' index:** "`planned/mlxf_kernel_k9.md`: delivered (`completed/mlxf_kernel_k9a_report.md`,
  `completed/mlxf_kernel_k9b_report.md`); the plan moves to completed/ with the roadmap's update."
- **History, 2026-11-30:** "K9 Part B (run `mlxf_kernel_k9b`, Phases 10 to 15 on the M5 Ultra): the polar continuous
  solve on the device and its three workflows.
  - The graph form with resident rings, a batched cut and a lockstep batch of tiles of 16; ruling R8 (the device's
    terms on seeds 2 and 3 at four times seed 1's frozen values) after the first stop.
  - Two fused kernels built under the 30 % rule; the shift evaluation's kept (1.69, 1.57), the cut's deleted
    (2.14 at three processes, 1.17 at one).
  - Negative result: the host's 30 threads beat the GPU shared by three processes at every workflow and size, by
    1.7 to 33 times; a device round is launch-bound (0.33 ms for a shift tile) and the view's is 86 % the cut.
  - Negative result: SIMPLE's interpolated objective differs from the in-frame model by up to 5e-4 and its minimiser
    lies up to 3e-2 px from the planted pose.
  - A compiler defect worked around: a fifth kernel component of a derived type crashes `kill` in Release."

## The commit message

```
K9 Part B: the polar continuous solve on the device, and its three workflows

The device route of SIMPLE's shift, joint and view searches under lm: the evaluations as a
graph on resident rings, the solves of a batch advanced in lockstep rounds of tiles of 16, one
fused kernel for the shift evaluation, the benchmark of the device route and the three solves as
workflows (rank 2m, Part B; ruling R8).

- polarft_calc's three evaluations on the device (submodule mlxf_toy_polarft_workspace_grad) and
  the glue that answers a round (mlxf_toy_polarft_grad_mlx), the batched cut in the Cartesian
  workspace, the search's lockstep driver.
- The shift evaluation's kernel (Metal and CUDA sources), asked of a round and replaced by the
  graph form where the device is not the GPU; the view's cut kernel was built, failed the 30 %
  rule at one process (1.17) and is not in the tree.
- Sub-suites polarft_cont_device, polarft_cont_fused, pftc_shsrch_grad_device,
  pftc_shsrch_grad_fused and the named-only pftc_shsrch_grad_n64_device; the seam's and the
  off-state program's checks.
- bench_polar_solve on the device (suites sweep, inframe, terms and the device's stages); the
  workflows shift, joint and view of bench_workflow and run_workflow.sh.
- The algorithm page 14 and page 13's rows, the families note, the modes note, the toy and test
  policies, README.md, question 45 for the MLX team, the plan's Progress.

New files:
  src/test/toys/polar/mlxf_toy_polarft_workspace_grad.f90
  src/test/toys/polar/mlxf_toy_polarft_grad_mlx.f90
  src/test/toys/polar/mlxf_toy_polarft_workspace_fused.f90
  src/test/bench/mlxf_bench_workflow_solve.f90
  doc/algorithms/14_polar_continuous_solve.md
  doc/implementation_notes/completed/mlxf_kernel_k9b_report.md
```

## Note at the merge (the M5 session, 2026-11-30)

The report above is the run's. Three things were found or changed when its tree was rebuilt and merged; the detail is
in the plan's last Progress entry.

- **Rebuilt from scratch twice** (the run's tree, then the merged checkout): no warning in Debug or Release, the fast
  gate 13 of 13 in both, the static gate, the sub-suites' counts and the digests as reported. The workflows' table
  and the verdicts' runs were not repeated.
- **The question for the MLX team is number 45,** not 43 (taken).
- **The tile of 16 is the view solve's, not the others'.** Phase 12 swept the tile on the view pass alone. Swept
  here for the other two (one invocation each, 1,920 solves at box 160): the device's shift pass takes 0.260 s at a
  tile of 16 and 0.103 s at 256 (2.5 times), its joint pass 0.646 s and 0.318 s (2.0 times). The host's thirty
  threads then still solve 10 times as many shift solves a second and 1.8 times as many joint solves. The table,
  the matrix's break-evens on the device and the two verdicts were measured at 16 and not again: F2 was kept
  against a graph form that is four times cheaper an entry at its own tile, and F1 was deleted at the graph form's
  tile. "The host route is faster at every row" stands for the shift solve and the view solve as measured; the joint
  row at box 160 (0.60) is within reach of parity. H4 and H6's device numbers carry the same qualification.
