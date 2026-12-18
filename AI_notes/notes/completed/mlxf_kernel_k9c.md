# K9 Part C: a tile for each solve and form of the polar continuous solve

Status, 2026-12-01: delivered by run `mlxf_kernel_k9c` on the M5 ([report](mlxf_kernel_k9c_report.md); ruling R1, after
Phase 3 in Progress), rebuilt from scratch and merged into the checkout by the M5 session; committed in `f9843fb`. Planned
2026-11-30. Base: `33b0b37` (K9 Part B as merged). Supersedes: nothing;
it amends [K9](mlxf_kernel_k9.md) in two places: Phase 12's one tile for the three solves, and decision 7's verdict,
which is taken again with every form at its own tile. Depends on: the device route of K9 Part B (validated: yes,
rebuilt and committed in `33b0b37`).

## 1. Why

K9 Part B evaluates a round of the lockstep batch in tiles: each tile is one launch on the device, and the tile's
size is one constant, `POLAR_CONT_TILE`. Phase 12 swept it on the view solve's pass alone and froze 16 for the
three solves. Swept at the merge for the other two (the run's tree, Release, 1,920 solves at box 160 on one process
of thirty threads, one invocation each, *measured*):

| Tile | 16 | 64 | 256 | 1024 |
| --- | --- | --- | --- | --- |
| Shift pass (s) | 0.2597 | 0.1286 | 0.1025 | 0.1303 |
| Joint pass (s) | 0.6458 | 0.3233 | 0.3183 | 0.4922 |

The shift pass is 2.53 times and the joint pass 2.03 times faster at 256. The workflows' table, the matrix's
break-even ratios on the device and both verdicts of decision 7 were measured at 16: the shift evaluation's kernel
(F2) was kept at 1.69 and 1.57 against a graph form that is four times cheaper an entry at its own tile, and the
cut's kernel (F1) was deleted at 1.17 on one process without its own tile ever being tried. The numbers a reader
takes from page 14 of `docs/algorithms/` are therefore those of an untuned constant for two solves of three and for
both kernels. This plan gives every solve and form its tile, measures again, and takes the verdicts again.

## 2. Contract

- **A solve's bits do not depend on the tile.** *Measured* at the base: the Release build with the tile at 1024
  passes `polarft_cont_device` (134), `pftc_shsrch_grad_device` (276), `polarft_cont_fused` (27) and
  `pftc_shsrch_grad_fused` (45) and prints the same seven solve digests as the build at 16. The change of Phase 1 is
  therefore identical in kind, and a tile is a matter of time only. A digest that moves with a tile is a stop.
- **No tolerance, ceiling, frozen value, seed, fixture, count or call size moves.** The workflows' rows keep their
  particles a pass and their calls (640, 640 and 600 solves a call).
- **The host route is not edited:** Part A's Release digests (`D18C575019EDFCE7`, `1D1A9A3B951B491B`,
  `F8E36FDCD566046E`) and the identity set stay the base's.
- **The 30 % rule stands as K9 wrote it** (decision 7): a fused form is kept at 1.30 times the graph form on its
  workflow's pass at one and at three processes, and deleted otherwise. What changes is that each side runs at its
  own tile. Either form can be kept or deleted by this run.
- **Off state:** a build without MLX compiles the stubs as before; `scripts/check_toy_offstate.sh --exec` passes.

### What the check found (2026-11-30, at `33b0b37`)

- `POLAR_CONT_TILE` (`src/test/framework/mlxf_test_defs.f90`) is read by `mlxf_toy_polarft_workspace.f90` (an
  index array of a tile), `mlxf_toy_polarft_workspace_grad.f90` (the five tile shapes, the padded index, the
  sections' buffer), `mlxf_toy_polarft_workspace_fused.f90` (F2's grid), `mlxf_toy_polarft_grad_mlx.f90` (the loop
  over a round, `do t0 = 1, n, POLAR_CONT_TILE`, and the view tile's reference list) and the two benches (printed,
  and the tiles a pass takes).
- In `eval_round_mlx` a tile the fused form refuses is evaluated by the graph form from the same first entry; with
  two tile sizes the loop must advance by the tile of the form that evaluated.
- The testers' rounds were sized for a tile of 16 ("a round in tiles", a batch of 64). At a tile of 256 they would
  fill one padded tile and never cross a tile's edge.
- F1 is not in the tree. It is whole in K9 Part B's tree after its Phase 13
  (`~/src/agent_runs/runs/mlxf_kernel_k9b/result/review/full_after_13.diff` on `e75045a`; the phase's own changes in
  `phase_13.diff`), and its deletion is the F1 part of `phase_14.diff` in the same folder: the kernel, its two
  sources and `polar_cut_spec` in `mlxf_toy_cartft_workspace_fused.f90`, `cut_fused` and `set_cut_refusal` in
  `mlxf_toy_cartft_workspace.f90`, `cont_cut_inputs` and the interface of `eval_view_sd` in the polar workspace, the
  fused branch of the view's tile in the glue, five lines of `scripts/toy_mirror.txt`, the view's tests of
  `polarft_cont_fused` (57 checks with them) and `pftc_shsrch_grad_fused` (96), the keys `form=fused` of the view
  workflow, of `run_workflow.sh` and of the bench's terms, and the plant of its last sample.
- `scripts/run_workflow.sh <workflow> mode=gpu form=graph|fused` runs two invocations of the GPU route, each after
  one untimed seed of the series; `passes=` sets the passes of an invocation.
- `bench_polar_solve` has the suites `time`, `sweep`, `stages`, `inframe` and `terms`, with `route=device`; the tile
  it prints is the constant.
- The workflows' verdict runs of Part B took 13.4 and 35.4 s a pass for the shift's graph form (three processes and
  one), 11.8 and 16.3 s for the view's.

## 3. Decisions and rulings

Numbered, never renumbered. Taken by the controller on 2026-11-30 on the maintainer's word ("commit and do the short
run you suggested"); each is open to his review.

1. **Five tiles, constants of the test library.** `mlxf_test_defs.f90` holds a tile for the graph form of each
   solve and one for each fused form: `POLAR_CONT_TILE_GRAPH(3)` and `POLAR_CONT_TILE_FUSED(3)`, indexed as
   `POLAR_CONT_SOLVES` (the fused entry of a solve without a fused form is the graph's and is read by nothing).
   `POLAR_CONT_TILE` is deleted; every reader takes the tile of its solve and form. No setter, key or member of a
   toy carries a tile: a tile is swept by building a scratch copy with the constants set, as Phase 12 did.
2. **A round in two tile sizes.** The loop over a round advances by the tile of the form that evaluated the tile. A
   tile the fused form refuses is evaluated by the graph form from the same first entry at the graph form's tile.
   `used` keeps its meaning (every tile ran the fused form).
3. **The testers cross a tile's edge at any tile.** For each solve and form on the device, one check evaluates a
   round of twice its tile and three entries (the fixture's particles recycled) and holds every entry to the bits
   of the same entry alone in a round. The checks that exist keep their rounds. The check is sized from the
   constants, so it stays a check when a tile is frozen anew.
4. **F1 is restored as Part B's Phase 13 built it,** with its tests, keys, ledger lines and plant, and with its own
   tile; nothing of its kernel is redesigned (its 64 threads a threadgroup and F2's 128 stay).
5. **The tiles swept:** 4, 8, 16, 32, 64, 128, 256 and 512, in that order; one installed Release tree a tile, built
   from a scratch copy of the run's tree with the five constants set to that tile. A call holds at most 640 solves,
   so a larger tile is padding.
6. **What a tile is frozen on:** the GPU route of its solve's workflow at `size=bench nparts=3 nthr=10 passes=3`
   (`scripts/run_workflow.sh <workflow> mode=gpu form=<form> exec=<the tile's tree>`, the two invocations it runs),
   the number the median seconds of a pass over the two invocations. Five pairs are swept: shift graph, shift
   fused, joint graph, view graph, view fused. This is the table's configuration, where three processes share the
   GPU; the bench's pass on one process, which Phase 12 used, is not what the table or the verdicts read.
7. **The rule that freezes a tile** (written before the runs; every invocation is kept): the tile with the smallest
   median; among the tiles within 3 % of it (*chosen*, twice the largest spread of a mode's two invocations in Part
   B's table but one row, 1.5 %) the smallest tile is taken. A pair is not run at a larger tile once its medians at
   two consecutive tiles were each more than twice its smallest so far; those tiles are written "not run, by the
   rule". If a pair's smallest median is at tile 4, tiles 2 and 1 are built and run for that pair by the same rule.
8. **Beside the sweep, gating nothing:** the same pairs at `nparts=1 nthr=30` (`size=bench`) and at `size=small
   nparts=3 nthr=10`, at tiles 16, 64, 256 and the pair's frozen tile. The report says for each pair whether one
   constant serves the three settings (the frozen tile's median over the best of that setting's four).
9. **The verdicts, K9's decision 7 at each form's own tile.** For F2 on the shift workflow and F1 on the view
   workflow, `size=bench`, at `nparts=3 nthr=10` and at `nparts=1 nthr=30`, `passes=9`: the calls of
   `run_workflow.sh ... mode=gpu` in the order graph, fused, graph, fused (four invocations a form and setting), the
   number the median pass of a form's four invocations, the ratio graph over fused. A form is kept at 1.30 or more
   in both settings. A form below 1.30 in either is deleted with its tile, keys, ledger lines, tests and plant, and
   the gates of Phase 2 run again. The verdict is written into Progress before the next step.
10. **The table again:** the six rows (shift, joint and view at `small` and `bench`) at `nparts=3 nthr=10` by the
    workflows' protocol (`mode=both`, `passes=9`: CPU, GPU, CPU, GPU), the GPU route in the graph form at its tile;
    one more GPU line for each kept fused form at the sizes of its workflow; and the six rows at `nparts=1 nthr=30`
    the same way. Six processes of five threads are not run. `mode=agree` at `size=small` for the three workflows
    and for each kept fused form.
11. **The bench's numbers again, at the frozen tiles** (`bench_polar_solve`, one process): the pass of each solve
    and kept form (`suite=time route=device nsolve=1920 nthr=30`), a round's shares and each evaluation with and
    without its matrix with the break-even ratio (`suite=stages route=device`), the cost of an entry by the round's
    size (`suite=sweep`), the shifted row of K9's decision 5 beside a shift evaluation at the shift's tile, the
    terms once at the bench fixture for each kept fused form (`suite=terms`). Where the bench lacks a key for a
    form, the key is added to the bench.
12. **The padding is reported:** for each pass of decision 11, the entries the device evaluated over the entries the
    solves asked for (*derived* from the rounds' sizes and the tile).
13. **Timed steps** are Release, with `MLX_ENABLE_TF32=0` where an executable is run directly, on a one-minute load
    of at most 4 (waited for at most 30 minutes; otherwise run, marked "loaded" with `uptime` and the processes
    above 5 % CPU, and run once more at the phase's end if the load allows). Nothing is repeated until it looks
    better; times never pass or fail.
14. **The fast gate's time** of the continuous sub-suites together is reported beside K9's bound of 3.0 s
    (*guessed*); above it the report names the sub-suite and the reason. The CTest budget stays 13.

**Defaults taken without a question:** the names of decision 1; the order of the sweep's pairs within a tile (shift
graph, shift fused, joint, view graph, view fused); the trees under the run's scratch directory, one a tile, kept
until the report is written.

## 4. Not in this plan

- The size of a call, the particles of a row, any count of the workflows; a tail tile smaller than the round's
  tile (decision 12 measures what it would be worth); a tile that depends on the size or on the number of
  processes.
- The threads a threadgroup of either kernel, any change of a kernel's arithmetic, a fused form of the joint solve,
  a transform inside a kernel.
- The host route, the oracle, the engine, the fixtures; L-BFGS-B; the alternating shift mode; decision 8's
  definition as a route.
- Any file under `src/core/`, `src/defs/` or `build/gen/`; any wrapper; any measurement or edit of SIMPLE; a CTest
  entry; a line in `CUDA_EXPECTED`. The CUDA sources are written by rule `kcontract` and not run.
- The reduction of the compiler defect of Part B's Phase 13 to a reproducer.
- The roadmap, the notes' index and the history: their text goes into the report.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts, digests and identity bytes; two rows of Part B's table reproduced |
| 1 | identical: the tiles as five constants, the loop, the testers' edge checks | every digest and frozen measure the base's, in Debug and Release, with all tiles at 16 and with five different tiles in a scratch copy; two planted violations |
| 2 | new test-only code restored: F1 | K9's Phase 13 gates for F1 on the GPU; F2's and the graph form's results unchanged; F1's plant and rule `kcontract` |
| 3 | measurement; five constants frozen | decision 7's rule; the gates of Phase 2 at the frozen tiles |
| 4 | measurement; a form that fails the rule deleted | decision 9; `mode=agree`; the gates of Phase 2 after a deletion |
| 5 | documents; the last gates | the report; the release gates |

Every phase that changes code ends with Debug and Release built from scratch with warnings as errors and no
warning, the fast gate 13 of 13 in both, `scripts/check_tree.sh` passing, and `scripts/restyle_fortran.py` and
`scripts/format_use_blocks.py` run on every Fortran file touched. Every phase's exit compares the seven device
digests, Part A's three Release digests and the identity set with Phase 0's. Phase 5 adds `scripts/check_embed.sh`,
`scripts/check_toy_offstate.sh --exec`, `scripts/check_install.sh --require-gpu` and
`scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. With the five tiles at 16, and with five different tiles (64, 128, 256, 32 and 8 for shift graph, shift fused,
   joint, view graph and view fused; the last from Phase 2 on), the sub-suites `polarft_cont_device`,
   `pftc_shsrch_grad_device`, `polarft_cont_fused` and `pftc_shsrch_grad_fused` pass in Debug and Release and print
   the base's digests; the named-only `pftc_shsrch_grad_n64_device` passes with the base's measures.
2. Decision 3's check exists for the five pairs and fails under each plant of Phase 1.
3. F1 passes what K9's Phase 13 asked of it on the GPU: the sections and the view's terms of seeds 1 to 3 within
   four times seed 1's frozen device values (ruling R8), recovery within the ceilings and the objective's bound, the
   bits of a round twice, of an entry alone and of a solve in a batch of 64 on teams of one and four, the fallback
   on the CPU device and on a refused source; the view solve's digest in the fused form is the graph form's.
4. Each of the five tiles is frozen by decision 7's rule from runs kept in full, and the tree builds and passes
   acceptance 1 and 3 at the frozen tiles.
5. Each fused form has its verdict by decision 9, written before the next step; the tree holds only kept forms.
6. `mode=agree` passes for the three workflows at `size=small`, and for each kept fused form.

**Planted violations,** each made in a scratch copy with five different tiles, shown to fail its named check and
removed: the loop advanced by the graph form's tile after a tile the fused form evaluated (2); the padded index of
the last tile taken without its clamp to the round's last entry (2, or the bounds check in Debug); F1's last sample
skipped in its Metal source (3); a plain multiply in one of F1's CUDA constants (rule `kcontract`).

**Hypotheses, reported with their numbers:**
- H1: the shift's graph form is frozen at 128 or more and its GPU pass at the bench size is at least twice as fast
  as at 16 (*measured* on one process: 2.53 at 256).
- H2: the joint's tile is 64 or more, and the joint row at the bench size reaches 0.9 or more, CPU over GPU
  (*derived*: 0.60 times 2.03; three processes sharing the GPU are not in that number).
- H3: the view's graph form stays at 16 and its rows stay within 5 % of Part B's (*measured* there on one process).
- H4: F1's tile is above 16 and its ratio on one process is above Part B's 1.17 (*guessed*: a kernel's cut grows
  with its entries and not faster).
- H5: F2's ratios fall below Part B's 1.69 and 1.57 (*derived*: the graph form's entry falls from 21.5 to 5.2
  microseconds between tiles of 16 and 256; F2's entry at a larger tile is not measured).
- H6: the host stays more than three times faster than the GPU on both shift rows (*derived*: 0.11 times 2.5).

**Reported, not gated:** every time and rate; decision 8's and decision 12's numbers; the fast gate's time; the
matrix's break-even ratios beside the host's (1.38, 1.13, 1.44) and SIMPLE's recorded counts; the shifted row beside
a shift evaluation. **Reserved for the maintainer:** what the new table means for the device route of each solve;
the solver of each polar mode; K9's decision 5; everything K9 reserves.

## 7. Common rules and stop conditions

- No file outside the table. No tolerance, ceiling, bound, seed, fixture or count changed to pass. A failing gate
  is a diagnosis task.
- No key, option or member in a toy beyond what F1's restoration brings back; alternatives live in the benchmark.
- Rule `seam` as it stands: host files import no MLX name, the toys import no oracle. Rule `kcontract` for both
  kernels. At most five dummy arguments a procedure. No new module-level state; no environment variable read.
- Git is read-only: nothing is committed or pushed. SIMPLE is not read for this plan, and never measured or edited.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.

**Stops** (a report of what was measured, its smallest case, the options and a recommendation):
- a digest or a frozen measure moves with a tile, or the base's digests are not Part B's;
- a measured error or recovery number of F1 is above its ceiling, or above four times seed 1's frozen value;
- F1 cannot be restored without a change to a file outside the table, or without a redesign of its kernel;
- a tile of decision 5 cannot be built or run for a reason other than time (a refused shape, memory);
- a change to `src/core/`, `src/defs/` or a wrapper would be needed; the static gate fails on something the run did
  not touch; `mlxf_test_exec test=unit_core` reports no GPU.

**Gates no ruling may waive:** no warning in Debug or Release; the static gate; the library untouched; a solve's
bits independent of the tile, the batch and the team; the frozen values and ceilings as they are; decision 7's rule
written before its runs and every invocation kept; the 30 % rule in both settings for both forms; the off-state
build.

## 8. Phases

**Phase 0, the base (box: 45 min).** Pin the hash; Debug and Release from scratch; the counts of the seven
continuous sub-suites and `seam` (21, 75, 134, 27, 148, 276, 45; 218), the seven device digests in both builds,
Part A's Release digests, the identity set twice (Part A's tool, copied from
`~/agent_runs/mlxf_kernel_k9b/scratch/keep/tools`); the fast gate's time of the continuous sub-suites. Timed, on the
base as it is: `run_workflow.sh shift` and `joint` at `size=bench mode=gpu` (two invocations each), beside Part
B's 13.50 and 1.543 s, and the device pass of each solve (`suite=time`), beside 0.265, 0.596 and 3.486 s.
**Exit:** the numbers are in Progress; no stop holds; the tree is unchanged but for this note.

**Phase 1, five tiles (box: 120 min).** Decisions 1 to 3 with all tiles at 16: the constants, their readers, the
loop, the benches' prints and tile counts, the edge checks of the four pairs that exist. The two plants of the
loop.
**Exit:** acceptance 1 (four pairs) and 2; the sub-suites' counts are the base's plus the edge checks, named in
Progress.

**Phase 2, F1 restored (box: 150 min).** Decision 4, from Part B's tree after its Phase 13, on the five tiles of
Phase 1 (F1's at 16); its edge check; its two plants; the keys of the view workflow, the launcher and the bench.
**Exit:** acceptance 1 (five pairs), 2 and 3; `polarft_cont_fused` and `pftc_shsrch_grad_fused` hold Part B's Phase
13 counts (57 and 96) plus the edge checks; F2's and the graph form's digests are the base's.

**Phase 3, the sweep and the freeze (box: 180 min).** The trees of decision 5, each passing the four device
sub-suites with the base's digests before it is timed; decision 6's runs under decision 7's rule; decision 8's runs
beside. The five constants frozen in the tree, with their table in Progress.
**Exit:** acceptance 4; the sweep's table is complete or each missing cell says "not run, by the rule".

**Phase 4, the verdicts, the table and the bench (box: 210 min).** Decision 9 first, and a form that fails it
deleted before anything else is measured; then decisions 10, 11 and 12.
**Exit:** acceptance 5 and 6; the table of decision 10 is complete or each missing row has its status; the
hypotheses have their numbers in Progress.

**Phase 5, the record and the last gates (box: 90 min).** Page 14 of `docs/algorithms/` (the tile's section as the
result, the table, the round's shares, the verdicts, in plain language), page 13's rows and the index's line,
`README.md`, the families note, the modes note's outcome of decision 7, the policies where a key or a sub-suite's
content changed; the gates of section 5; the report `completed/mlxf_kernel_k9c_report.md` with "For the
maintainer" (the table beside Part B's, each tile with its sweep, each verdict beside Part B's, the break-even
ratios, the hypotheses, the padding, what would carry to SIMPLE's CPU route as a toy's finding), the text for the
roadmap, the index and the history, and a commit message without an attribution line that names every new file.
**Exit:** the report exists; every gate passes; `git status` shows file-table paths only.

### File table

| File | What | Phases |
| --- | --- | --- |
| `src/test/framework/mlxf_test_defs.f90` | the five tiles; F1's members of the round if its restoration needs them | 1, 2, 3, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_grad.f90`, `mlxf_toy_polarft_workspace_fused.f90` | the tile of each evaluation; F1's inputs and the view's split at its sections | 1, 2, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_grad_mlx.f90` | the loop over a round; the view tile's fused branch | 1, 2, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90` | an interface of the glue, if the loop's change or F1 needs one | 1, 2, 4 |
| `src/test/toys/cartft/mlxf_toy_cartft_workspace.f90`, `mlxf_toy_cartft_workspace_fused.f90` | F1: `cut_fused`, its refusal, its sources and spec | 2, 4 |
| `src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90` | the view solve's fused form in `set_eval_form` | 2, 4 |
| `src/test/toys/polar/mlxf_polar_cont_fixture.f90` | the rounds of the edge checks; F1's support | 1, 2, 4 |
| `src/test/toys/polar/mlxf_toy_polarft_cont_calc_tester.f90`, `mlxf_toy_pftc_shsrch_grad_tester.f90` | the edge checks; F1's tests | 1, 2, 4 |
| `src/test/framework/mlxf_test_registry.f90` | if a row's text changes | 1, 2, 4 |
| `src/test/bench/mlxf_bench_polar_solve.f90` | the tile of a solve and form; a form's key; the padding's number | 1, 2, 4 |
| `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_solve.f90` | the tile in the record; `form=fused` of the view workflow | 1, 2, 4 |
| `scripts/run_workflow.sh` | `form=fused` of view | 2, 4 |
| `scripts/workflow_summary.py` | if needed | 2, 4 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` | F1's lines | 2, 4 |
| `src/test/toys/polar/polar.inf`, `src/test/toys/cartft/cartft.inf`, `src/test/bench/bench.inf` | if a description changes | 2, 4 |
| `AI_notes/specification/code_base_map.md` | regenerated when a description changes | 1, 2, 4 |
| `test/offstate/mlxf_offstate_exec.f90` | if F1's restoration brings back a check | 2, 4 |
| `docs/algorithms/14_polar_continuous_solve.md`, `docs/algorithms/13_cpu_and_gpu.md`, `docs/algorithms/README.md` | the method's page and its numbers | 5 |
| `README.md` | the status | 5 |
| `AI_notes/notes/completed/mlxf_kernel_families.md` | the family's rows | 5 |
| `AI_notes/notes/planned/mlxf_modes_and_integration.md` | decision 7's outcome | 5 |
| `AI_notes/policies/test_environment_policy.md`, `AI_notes/policies/toy_example_policy.md` | a key, a sub-suite's content | 5 |
| `AI_notes/notes/planned/apple_questions.md` | if a question arises | 1, 2, 3, 4 |
| `doc/implementation_notes/planned/mlxf_kernel_k9c.md` | this note: Progress | 0, 1, 2, 3, 4, 5 |
| `AI_notes/notes/completed/mlxf_kernel_k9c_report.md` (new) | the report | 5 |

Not in the table and not to be touched: everything under `src/core/` and `src/defs/`; the host route's files
(`mlxf_toy_polarft_grad.f90`, `mlxf_toy_polarft_cont_calc.f90`); the oracles; `scripts/run_parts.sh`;
`test/CMakeLists.txt`; K9's plan and reports; the roadmap, the notes' index and the history; SIMPLE.

## 9. The queue

One run holds the M5 at a time, and Phases 0, 3 and 4 need it quiet. Nothing else of this repository is planned on
the M5 while it runs. The plan starts from the commit that holds K9 Part B as merged and this note.

## Progress

(one entry per phase, written by the run)

### Phase 0, the base (2026-11-30, the M5 Ultra, `local`; HEAD `523d43b`, whose code is `33b0b37`'s)

- **Files changed:** this note only (Progress). `git status` shows nothing else.
- **Built from scratch** as the run's recipe says (`scratch/bDebug`, `scratch/bRelease`; logs
  `scratch/keep/logs/p0_build_{Debug,Release}.log`): warnings as errors, no warning in either. Fast gate
  (`p0_gate_{Debug,Release}.log`): 13 of 13 in both; `unit_kernels` 56.3 s in Debug and 27.1 s in Release (*measured*).
  `mlxf_test_exec test=unit_core`: 1 GPU device, Apple M5 Ultra (`applegpu_g17d`); no stop.
- **Counts** (`p0_{Debug,Release}_<suite>.log`, identical in both builds, *measured*): `oracle_polar_cont` 21,
  `polarft_cont_calc` 75, `polarft_cont_device` 134, `polarft_cont_fused` 27, `pftc_shsrch_grad` 148,
  `pftc_shsrch_grad_device` 276, `pftc_shsrch_grad_fused` 45, `seam` 218: Part B's, all passing.
- **The seven device digests are Part B's** (K9 Phase 11 and the merge entry; *measured*):

  | Solve | CPU device, Release | GPU, Release | CPU device, Debug | GPU, Debug |
  | --- | --- | --- | --- | --- |
  | shift | `9467E0A63C3241FE` | `34E8DE4CFD658F21` | `9467E0A63C3241FE` | `34E8DE4CFD658F21` |
  | joint | `E05552188B3E90D0` | `82E2186123773DAC` | `70DB0C3DC5AE8E93` | `F441509E43A7BC0D` |
  | view | `6DB441C340BC744B` | `DF8BA00D51B32BDE` | `33E03F4A02DBD9F4` | `94107BF6F0993C2A` |
  | shift, fused (GPU) | `D6DCCC055A77EF6C` | | `D6DCCC055A77EF6C` | |

  The fused form's digest is the same in Release as in Debug (K9 recorded Debug's only).
- **Part A's host digests, Release** (`pftc_shsrch_grad`): `D18C575019EDFCE7`, `1D1A9A3B951B491B`,
  `F8E36FDCD566046E`, unchanged. Debug's host digests: shift `D18C575019EDFCE7`, joint `E536D15014E2DA3F`, view
  `6EFF6DA7253000FD`.
- **Identity set**, twice (`scratch/keep/identity_base_{1,2}/identity.txt`, Part B's tool copied to
  `scratch/keep/tools` with its paths changed; `p0_identity_{1,2}.log`): SHA-256 `4b824d79...41ff` both times, equal to
  Part B's; the off-state table matches (`rc_offstate=0`).
- **The fast gate's continuous sub-suites** (decision 14), Release, one process each, wall seconds (*measured*):
  0.02 + 0.17 + 1.02 + 0.34 + 0.21 + 1.74 + 0.67 = 4.17 s for the seven, 10.6 s with `seam` (6.44). Debug: 6.5 s for
  the seven (`seam` 6.36). K9's bound of 3.0 s is *guessed* for the sub-suites' own time; these figures include each
  process's start, so the report states the comparison with that caveat.
- **Timed rows, LOADED.** The maintainer's `simple_test_exec` held about 1,000 to 1,140 % CPU for the whole of the
  phase, one-minute load 12 to 16 from 17:26 to 18:51; the 30-minute wait (17:34 to 18:08) did not reach 4. The steps
  ran all the same (`scripts/run_workflow.sh <w> size=bench nparts=3 nthr=10 passes=3 mode=gpu exec=<Release tree>`,
  `suite=time route=device solve=<s> nsolve=1920 nthr=30`; `uptime` and processes above 5 % CPU before and after in
  `logs/p0_timed_before.txt` and `logs/p0_time_env.txt`). All "loaded", *measured*:

  | Row | Base, loaded | Part B |
  | --- | --- | --- |
  | shift workflow, GPU, 3 x 10, s a pass (two invocations) | 24.91, 24.67 (median 24.79) | 13.50 |
  | joint workflow, GPU, 3 x 10, s a pass | 1.925, 2.551 (median 2.238; spread 32.6 %) | 1.543 |
  | device pass, shift (`suite=time`), s | 0.3960 | 0.265 |
  | device pass, joint, s | 1.0788 | 0.596 |
  | device pass, view, s | 5.8788 | 3.486 |

  The differences (shift 1.84, joint 1.45, device passes 1.5 to 1.9 times Part B's) are the load's: the maintainer's
  job took the CPU threads these passes also use. They are reported, not a stop. Part B's rows stay the comparison of
  this run's later phases; the timed phases (3 and 4) wait for a quiet machine by decision 13.
- **Decision taken under delegation:** `passes=3` for the workflows' rows of this phase (Part B's 13.50 and 1.543 are
  per-pass medians, so the pass count does not change what they are compared with; it shortened a loaded run).
- **Rulings:** `spec/rulings.md` holds none.
- **Exit:** the numbers are above; no stop holds (counts, seven digests, Part A's digests and the identity set equal
  Part B's); the tree is unchanged but for this note.
- **What it means, in short.** The base is Part B as merged, bit for bit; its timed rows could not be reproduced on a
  quiet machine in this phase, and the loaded ones are about 1.5 to 1.9 times slower.
- **No quiet rerun:** the load at the end of the phase (19:00) was still 13.5 (the same `simple_test_exec`), so the
  rows were not run a second time; the loaded ones are the phase's record.

### Phase 1, five tiles (2026-11-30, the M5 Ultra, `local`; base `523d43b`)

- **Files changed:** `src/test/framework/mlxf_test_defs.f90` (`POLAR_CONT_TILE` deleted; `POLAR_CONT_TILE_GRAPH(3)` and
  `POLAR_CONT_TILE_FUSED(3)`, all 16; the restyler realigned the neighbouring constants), `mlxf_toy_polarft_workspace.f90`
  (the interface of `tile_index`, which takes the tile), `mlxf_toy_polarft_workspace_grad.f90` (each evaluation reads the
  tile of its solve; the sections' buffer, the view's), `mlxf_toy_polarft_workspace_fused.f90` (the shift's fused tile),
  `mlxf_toy_polarft_grad_mlx.f90` (the loop advances by the tile of the form that evaluated: a `do while` and `t0 = t0 +
  tn`; the view's reference list is the view tile's), `mlxf_polar_cont_fixture.f90` (`polar_cont_recycled_round`),
  `mlxf_toy_polarft_cont_calc_tester.f90` (`test_device_edge`, `eval_any`), `mlxf_bench_polar_solve.f90` (the tile of the
  solve in the prints; `tiles_of` takes the solve), `mlxf_bench_workflow_solve.f90` (the record's tile is the form's).
  No file outside the table; the registry and the `.inf` files needed no change (no row's text or description moved).
- **Builds from scratch** (`scratch/p1_main_{Debug,Release}`, tiles at 16; `scratch/p1_tiles_{Debug,Release}`, a copy with
  shift graph 64, shift fused 128, joint 256, view graph 32 and view fused 16 (the view's fused entry has no reader
  yet); logs `keep/logs/p1_build_*`): warnings as errors, none. Fast gate 13 of 13 in Debug and Release
  (`p1_gate_*`), `scripts/check_tree.sh` passes (`p1_check_tree.log`), restyle and use-block formatter run on the touched files.
- **Acceptance 1** (`p1_{main,tiles}_{Debug,Release}_<suite>.log`, by `keep/tools/p1_suites.sh`, *measured*): in all four
  trees every continuous sub-suite passes and every digest is the base's (Phase 0's table, Debug and Release, Part A's
  three Release digests included); `pftc_shsrch_grad_n64_device` passes 232 of 232 with output identical to the base's
  (`p1_n64_*`, `diff` empty).
- **Counts:** `polarft_cont_device` 146 (134 + 12: the edge check of three solves on the CPU device and the GPU, 2
  assertions each), `polarft_cont_fused` 30 (27 + 3), the others the base's (21, 75, 148, 276, 45, `seam` 218).
- **Acceptance 2:** `test_device_edge(solve, fused)` builds a round of twice the form's tile and three entries from the
  fixture's recycled evaluation points (35 entries at 16) and holds every entry to the bits of the same entry alone. It
  runs for shift, joint and view (graph) in `polarft_cont_device` and for the shift's fused form in `polarft_cont_fused`
  (and asserts that the fused form ran).
- **Planted violations** (in `scratch/tiles/src`, Debug, `keep/logs/p1_plant{1,2}.log`; removed after): (1) the loop
  advanced by the graph tile after a fused tile (made with shift graph 256 and fused 16, since at graph 64 and fused 128
  the advance would only repeat entries and change no bit): `polarft_cont_fused` fails 14 of 30, among them "a round of
  twice a tile and three entries gives each entry the bits it has alone" (19 entries differ); (2) `tile_index` without
  its clamp to the round's last entry: the Debug bounds check stops `polarft_cont_device` ("Index '2' of dimension 2 of
  array 'rnd%rows' outside of expected range") and `polarft_cont_fused` (`rnd%ient`).
- **Identity set** (main Release, `keep/identity_p1/identity.txt`, `p1_identity.log`): SHA-256 `4b824d79...41ff`, the base's.
- **Decisions taken under delegation:** `tile_index` takes the tile as an argument (a result sized by it) rather than
  reading a constant, so one function serves every solve and form; plant 1 made at tiles that make the fault visible
  (above). The edge check runs every entry alone (a launch each), which at the frozen tiles of Phase 3 (up to 512) is about
  1,000 launches a solve on a scratch copy; at 16 it costs 0.1 s.
- **Exit:** acceptance 1 (four pairs) and 2 met; counts are the base's plus the edge checks above; digests, Part A's and the
  identity set are the base's.
- **What it means, in short.** A tile is now a constant of each solve and form, and the bits of every solve are the same
  at five different tiles as at 16, so a tile is a matter of time only.

### Phase 2, F1 restored (2026-11-30, the M5 Ultra, `local`; base `523d43b` plus Phase 1)

- **How F1 came back.** Part B's `phase_14.diff` adds the three workflows and deletes F1; its F1 hunks were reversed on
  the tree (`patch -R` of those files' parts, `scratch/f1_parts`), and the hunks that add the workflows were left. What
  came back: the cut kernel (`polar_cut_spec` and its Metal and CUDA sources, `cut_fused`, `set_cut_refusal`) in the two
  Cartesian workspace files; `eval_view_sd` and `cont_cut_inputs` in the polar workspace; the fused branch of the view's
  tile in the glue; five lines of `scripts/toy_mirror.txt`; the view's tests in `polarft_cont_fused` and
  `pftc_shsrch_grad_fused`; the view's fused form in the `solve=` loop of `suite=terms`; the permissions of `form=fused`
  for the view in `scripts/run_workflow.sh` and in the workflow bench (only the joint solve refuses it);
  the descriptions in `AI_notes/specification/code_base_map.md` (regenerated). The kernel is not redesigned (64 threads a threadgroup; the
  compiler defect's allocatable array kept).
- **Files changed (beyond Phase 1's):** `scripts/run_workflow.sh`, `scripts/toy_mirror.txt`, `AI_notes/specification/code_base_map.md`,
  `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_toy_cartft_workspace.f90`, `mlxf_toy_cartft_workspace_fused.f90`,
  `mlxf_toy_pftc_shsrch_grad.f90` (a comment), `mlxf_toy_pftc_shsrch_grad_tester.f90`, and again the Phase 1 files
  (`mlxf_test_defs.f90`: the round's comment; the polar workspace, its grad file, the glue, the cont-calc tester, the bench).
  Every one is in the file table; none under `src/core`, `src/defs` or `build/gen`.
- **The view's own tile.** The glue's loop advances by `POLAR_CONT_TILE_FUSED(view)` when the cut kernel evaluated the
  tile (`rnd%used` of that tile) and by `POLAR_CONT_TILE_GRAPH(view)` when the graph's gather did; the cut kernel's tile is
  the length of its list of reference slots, the frames' rows are cut at the fused tile (`cont_cut_inputs`), and
  `eval_view_sd` reads its tile from the shape of the sections it is given, so one function serves both forms.
  `polar_cont_round`'s sections buffer is the tile of the sections kept.
- **Builds from scratch**, Debug and Release, with warnings as errors, none (`keep/logs/p2_build_{main,tiles}_{Debug,Release}.log`):
  the run's tree (tiles 16) and a scratch copy with five different tiles (shift graph 64, shift fused 128, joint 256, view
  graph 32, view fused 8). Fast gate 13 of 13 in Debug and Release (`p2_gate_*`); `scripts/check_tree.sh` passes;
  restyler and use-block formatter run on every touched Fortran file (nothing rewritten).
- **Acceptance 1** (`p2_{main,tiles}_{Debug,Release}_<suite>.log`, *measured*): all four trees print the base's digests
  (Phase 0's table; the view's fused digest equals the graph form's, `94107BF6F0993C2A` Debug and `DF8BA00D51B32BDE` Release),
  and `pftc_shsrch_grad_n64_device` passes 232 of 232 with output equal to the base's (`p2_n64_*`).
- **Counts:** `polarft_cont_fused` 63 (Part B's Phase 13 count of 57, with Phase 1's 3 edge checks and the view's 3: the
  edge check's two assertions and the view's `used` check), `pftc_shsrch_grad_fused` 96 (Part B's Phase 13 count), `polarft_cont_device` 146,
  `pftc_shsrch_grad_device` 276, `seam` 218, and 21, 75 and 148 as the base.
- **Acceptance 2:** `test_device_edge(view, .true.)` joins the fused sub-suite: the five pairs have their check.
- **Acceptance 3** (F1 against Part B's Phase 13 gates, on the GPU): the sections and the view's terms of seeds 1 to 3
  within four times seed 1's frozen device values; recovery within the ceilings and the objective's bound (the largest
  0.564 of 1e-4 rad, view tilts seed 3, equal to the graph form's); a round twice, an entry alone and a solve in a batch of
  64 on teams of one and four bit for bit; the fallback on the CPU device and on a refused source; the view solve's
  fused digest is the graph form's. All inside the passing sub-suites above. No ceiling or frozen value moved.
- **Identity set** (`keep/identity_p2`, `p2_identity.log`): SHA-256 `4b824d79...41ff`, the base's; Part A's Release digests
  unchanged.
- **Planted violations** (scratch copies, shown to fail and removed): (1) the cut kernel's sample loop skipping its last
  sample (`s + 1u < uint(NS)` in the cut's Metal source; the same line of its CUDA source changed by the same edit, as
  the two sources share it) in the five-tile Debug tree: `polarft_cont_fused` fails the fused sections, tilt derivatives and view
  terms (seed 1 ceiling and frozen tolerance) and `pftc_shsrch_grad_fused` the view's recovery (`keep/logs/p2_plant_skip.log`);
  (2) a plain multiply beside an add in the cut's CUDA constant `CUT_CUDA_SAMPLE`: `scripts/check_rules.py` fails with
  `kcontract: CUT_CUDA_SAMPLE: a plain multiply beside an add or subtract ...` (`p2_plant_kcontract.log`); the real tree
  passes it (212 files, every rule holds).
- **Decisions taken under delegation:** the glue reads the form that evaluated the view tile from `rnd%used` (as F1 did)
  and advances by that form's tile; `view_refs` returns the slot list of a given tile; `eval_view_sd` takes its tile from
  its input's shape rather than from a constant (it has five dummy arguments already).
- **Exit:** acceptance 1 (five pairs), 2 and 3 met; counts are Part B's Phase 13 plus the edge checks; F2's and the graph
  form's digests are the base's.
- **What it means, in short.** The cut's kernel is back as Part B built it, at its own tile, and every solve's bits are the
  base's at five different tiles; its verdict is for Phase 4.

### Phase 3, the sweep and the freeze (2026-11-30 19:28 to 2026-12-01 01:17 for the sweep, the M5 Ultra, `local`; base `523d43b` plus Phases 1 and 2)

- **Eight trees** (`scratch/t<tile>/build`, Release, installed, warnings as errors, none; `keep/tools/p3_build_tile.sh`; logs
  `keep/logs/p3_build_<tile>.log`): the run's tree copied with the five constants set to the tile 4, 8, 16, 32, 64, 128, 256
  and 512. In each, the four device sub-suites pass (`p3_t<tile>_<suite>.log`: 146, 276, 63 and 96 assertions) and the
  digests of all four logs are the same bytes in all eight trees (*measured*; one md5 of the sorted digest lines over the
  eight), so no tile moved a solve's bits.
- **The sweep** (`keep/tools/p3_sweep.py`; the rule of decisions 6 and 7 written in it before the runs; every invocation
  kept in `keep/p3_sweep/<pair>_t<tile>/` with its run directories, logs `keep/logs/p3_sweep_<pair>_t<tile>.{log,env}`, the
  table `keep/p3_sweep.tsv`): `scripts/run_workflow.sh <workflow> mode=gpu form=<form> size=bench nparts=3 nthr=10 passes=3
  exec=<tile's tree>`, the two invocations it runs, the median of their seconds a pass. Seconds a pass, *measured*, the two
  invocations in brackets; <sup>L</sup> marks a cell during which the maintainer's `simple_test_exec` (about 1,000 % CPU) was
  among the processes above 5 % CPU before or after it (the machine was quiet from the tile 32 cells of the shift graph
  form on, apart from this run's own load; the `.env` files hold `uptime` and the processes of each cell):

| Pair | 4 | 8 | 16 | 32 | 64 | 128 | 256 | 512 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Shift, graph | **70.55** (67.33, 73.77)<sup>L</sup> | **37.73** (34.81, 40.64)<sup>L</sup> | **21.38** (23.2, 19.57)<sup>L</sup> | **10.47** (10.93, 10.02)<sup>L</sup> | **7.901** (7.859, 7.943)<sup>L</sup> | **8.027** (8.019, 8.034) | **14.06** (14.06, 14.05) | **24.32** (24.32, 24.32) |
| Shift, fused | **42.52** (43.42, 41.62)<sup>L</sup> | **21.25** (21.71, 20.8)<sup>L</sup> | **11.06** (10.15, 11.96)<sup>L</sup> | **4.508** (4.465, 4.55) | **3.09** (3.35, 2.829)<sup>L</sup> | **2.001** (1.99, 2.013) | **1.803** (1.904, 1.701) | **1.843** (1.846, 1.84) |
| Joint, graph | **6.492** (6.491, 6.493)<sup>L</sup> | **4.264** (4.285, 4.243)<sup>L</sup> | **1.944** (1.933, 1.954)<sup>L</sup> | **0.9731** (0.9772, 0.969) | **0.9604** (0.9587, 0.9621) | **1.224** (1.222, 1.226) | **1.952** (1.958, 1.946) | **3.336** (3.332, 3.339) |
| View, graph | **17.97** (17.97, 17.97)<sup>L</sup> | **13.39** (12.91, 13.88)<sup>L</sup> | **12.6** (12.52, 12.67)<sup>L</sup> | **42.13** (40.36, 43.91) | **52.08** (49.33, 54.82) | not run, by the rule | not run, by the rule | not run, by the rule |
| View, fused | **18.93** (18.88, 18.98)<sup>L</sup> | **9.845** (9.315, 10.38)<sup>L</sup> | **6.087** (6.178, 5.996)<sup>L</sup> | **3.829** (3.829, 3.829) | **3.562** (3.568, 3.557) | **3.999** (3.996, 4.002) | **4.649** (4.648, 4.65) | **6.7** (6.692, 6.707) |

  (The load of an invocation is partly this run's own: three processes of ten threads.)

- **The rule applied** (decision 7, to the medians above as they are; `keep/logs/p3_sweep_table.txt`): the smallest median and the
  tiles within 3 % of it, the smallest of those frozen:

  | Pair | Smallest median (s a pass), at tile | Tiles within 3 % | Frozen |
  | --- | --- | --- | --- |
  | Shift, graph | 7.901 at 64 | 64, 128 | **64** |
  | Shift, fused | 1.803 at 256 | 256, 512 | **256** |
  | Joint, graph | 0.9604 at 64 | 32, 64 | **32** |
  | View, graph | 12.6 at 16 | 16 | **16** |
  | View, fused | 3.562 at 64 | 64 | **64** |

  The view's graph form was not run at 128, 256 and 512 "by the rule": its medians at 32 (42.13) and 64 (52.08) were each
  more than twice its smallest (12.6). No pair had its smallest median at tile 4, so tiles 2 and 1 were not built.
  The joint solve has no fused form; its fused entry is its graph's tile (32) and is read by nothing.
- **Cells run loaded, and the second run of the decisive ones** (a quiet machine, `keep/tools/p3_rerun.sh`, runs in
  `keep/p3_sweep/rerun_*`, logs `p3_rerun_*`; both kept, *measured*): shift graph at 64, 7.566 and 7.521, median 7.544 (the sweep's
  7.901, loaded; tile 128's quiet 8.027 is 6.4 % above it, so the freeze stands); view graph at 16, 11.76 and 11.78, median 11.77
  (the sweep's 12.6, loaded), and at 8, 11.92 and 11.88, median 11.90 (the sweep's 13.39, loaded). On the second runs the tile 8
  is within 3 % of the tile 16 (1.1 %), which by the rule would give the smaller; **the freeze stays on the sweep's runs**
  (a rule written before the runs, applied to the runs it names; nothing is repeated until it looks better), and the report
  says that 8 and 16 cannot be told apart for the view's graph form at three processes.
- **Beside the sweep** (decision 8, `keep/tools/p3_beside.py`, `keep/p3_beside.tsv`, runs `keep/p3_beside/`, logs `keep/logs/p3_beside_*`;
  `passes=3`, two invocations, seconds a pass, *measured*, the machine quiet but for this run's own load: no cell shows the
  maintainer's job). The three settings and whether one constant serves them (the frozen tile's median over the best of the four tiles):

| Pair | Setting | tile 16 | tile 64 | tile 256 | tile frozen | frozen over best |
| --- | --- | --- | --- | --- | --- | --- |
| shift_graph | 1 x 30, bench | 35.73 | 17.18 | 17.92 | 17.18 (64) | 1.00 |
| shift_graph | 3 x 10, small | 6.968 | 2.902 | 1.69 | 2.902 (64) | 1.72 |
| shift_graph | 3 x 10, bench (the sweep) | 21.38 | 7.901 | 14.06 | 7.901 (64) | 1.00 |
| shift_fused | 1 x 30, bench | 22.48 | 8.844 | 5.758 | 5.758 (256) | 1.00 |
| shift_fused | 3 x 10, small | 4.119 | 1.623 | 1.019 | 1.019 (256) | 1.00 |
| shift_fused | 3 x 10, bench (the sweep) | 11.06 | 3.09 | 1.803 | 1.803 (256) | 1.00 |
| joint_graph | 1 x 30, bench | 3.651 | 1.896 | 2.245 | 2.431 (32) | 1.28 |
| joint_graph | 3 x 10, small | 1.628 | 0.573 | 0.3621 | 0.8814 (32) | 2.43 |
| joint_graph | 3 x 10, bench (the sweep) | 1.944 | 0.9604 | 1.952 | 0.9731 (32) | 1.01 |
| view_graph | 1 x 30, bench | 16.2 | 44.31 | 70.45 | 16.2 (16) | 1.00 |
| view_graph | 3 x 10, small | 4.091 | 2.572 | 11.03 | 4.091 (16) | 1.59 |
| view_graph | 3 x 10, bench (the sweep) | 12.6 | 52.08 | - | 12.6 (16) | 1.00 |
| view_fused | 1 x 30, bench | 13.92 | 5.973 | 5.289 | 5.973 (64) | 1.13 |
| view_fused | 3 x 10, small | 3.253 | 1.16 | 0.752 | 1.16 (64) | 1.54 |
| view_fused | 3 x 10, bench (the sweep) | 6.087 | 3.562 | 4.649 | 3.562 (64) | 1.00 |

  One constant serves the bench size at one process and at three for the shift's two forms and for the view's graph form; it
  does not serve the joint solve's small size (0.88 against 0.36 at 256, 2.4 times; its bench size at one process 1.28 times
  the best of 64) nor the small sizes of the shift's graph form (1.7 times), the view's graph form (1.6 times) and the view's
  fused form (1.5 times), where a larger tile is faster. The table of the workflows uses the bench size, which is what the
  freeze was taken on.
- **Frozen** (`src/test/framework/mlxf_test_defs.f90`, the only source file changed in this phase): `POLAR_CONT_TILE_GRAPH =
  [64, 32, 16]` and `POLAR_CONT_TILE_FUSED = [256, 32, 64]` (shift, joint, view), *chosen* by the rule above from *measured* runs.
  The restyler and the use-block formatter ran on the file (nothing rewritten).
- **Acceptance 4:** Debug and Release built from scratch at the frozen tiles (`scratch/p3f_{Debug,Release}`, warnings as errors,
  none; `keep/logs/p3f_build_*`). Fast gate 13 of 13 in both (`p3f_gate_*`); `scripts/check_tree.sh` passes. The sub-suites
  (`p3f_{Debug,Release}_<suite>.log`): 21, 75, 146, 63, 148, 276, 96 and `seam` 218, all passing; the digests are the base's in
  both builds (Release's equal Phase 0's table; Debug's equal Phase 2's, `diff` empty); `pftc_shsrch_grad_n64_device` 232 of 232
  with output equal to the base's (`p3f_n64.log`); the identity set `4b824d79...41ff` (`p3f_identity.log`), Part A's Release
  digests unchanged. No planted violation in this phase (no code but a constant changed).
- **Decisions taken under delegation:** (1) the freeze stays on the sweep's runs, the second runs being reported (above); (2)
  the wait for a quiet machine (decision 13) was made once before the sweep (30 minutes, reached at 19:44) and, for each later
  cell, for at most 3 minutes: the machine's own load of three processes of ten threads keeps the one-minute load above 4
  after a cell, and a 30-minute wait per cell would have been 20 hours; each cell's `uptime` and processes above 5 % CPU are in
  its `.env` file, and a cell is marked L where the maintainer's job was among them (the cells at tiles 4 to 16, and the shift's
  graph and fused forms at 64, ran while it worked); (3) `passes=3` for every cell (the
  workflows' own two invocations); (4) the tile trees `scratch/t<tile>` are kept until the report is written.
- **Hypotheses with their numbers so far** (*measured*, three processes, bench size): H1: the shift's graph form is frozen at
  64 (below 128) and its pass is 21.38 at 16 and 7.90 at 64 (7.54 on the second run): 2.7 times (2.8) faster, above the
  hypothesis' twice but the tile is 64, so H1's "128 or more" fails by one tile. H2: the joint's tile is 32 (the hypothesis said
  64 or more; 64 is within 1.3 % of it); its pass 1.944 at 16 and 0.973 at 32: 2.0 times. H3: the view's graph form stays at 16.
  H4: F1's tile is 64, above 16, as hypothesised; its ratio comes in Phase 4. The rest is for Phase 4.
- **Exit:** acceptance 4 met; the sweep's table is complete, each missing cell saying "not run, by the rule".
- **What it means, in short.** The three solves do not want the same tile: the shift's graph form wants 64, the joint's 32,
  the view's graph form 16 (it is four times slower at 32), and the two fused forms 256 and 64; at 16 the shift's graph form
  and the joint solve were 2.7 and 2.0 times slower than they need be. The bits are the same at every tile.

### Ruling R1 (2026-11-30, the controller), first applied in Phase 4

A timed row is "loaded" when the one-minute load before it was above 4 after the wait, or when a process that is not this
run's was above 5 % CPU before or during it; the load after a row is the row's own (thirty threads leave a one-minute load
near 20) and never makes a row "loaded". Phase 3's sweep script marked rows by `max(load before, load after) > 4`: the
column `state` of `keep/p3_sweep.tsv` is superseded by the marks in Phase 3's table (<sup>L</sup>, set by the maintainer's
`simple_test_exec` among the processes above 5 % CPU before or after the cell), and the rows it called loaded for their own
load alone are "quiet" and are not run again. The timed scripts of Phase 4 follow the ruling: they wait up to ten minutes
before each call for a load of at most 4, mark a row loaded when it was above 4 before the call or `simple_test_exec` (or
the media indexer) was above 5 % CPU before or after it, and record both loads.

### Phase 4, the verdicts, the table and the bench (2026-12-01, the M5 Ultra, `local`; base `523d43b` plus Phases 1 to 3)

- **The verdicts** (decision 9; `keep/tools/p4_verdict.py`, rows `keep/p4_verdict.tsv`, runs `keep/p4_verdict/<workflow>_<setting>_<form>/`,
  logs `keep/logs/p4_verdict_*.{log,env}`; the Release tree at the frozen tiles `scratch/p3f_Release`; `size=bench passes=9 mode=gpu`;
  the calls in the order graph, fused, graph, fused, two invocations each; seconds a pass, *measured*; every invocation kept):

  | Form, setting | Graph form, four invocations | Median | Fused form, four invocations | Median | Graph over fused | Part B's |
  | --- | --- | --- | --- | --- | --- | --- |
  | F2 (shift), 3 x 10 | 7.564, 7.557, 7.555, 7.55 | 7.556 | 1.695, 1.897, 1.692, 1.907 | 1.796 | **4.21** | 1.69 |
  | F2 (shift), 1 x 30 | 17.13, 17.1, 17.24, 17.12 | 17.125 | 5.709, 5.759, 5.734, 5.718 | 5.726 | **2.99** | 1.57 |
  | F1 (view), 3 x 10 | 11.75, 11.74, 11.74, 11.74 | 11.74 | 3.552, 3.569, 3.561, 3.571 | 3.565 | **3.29** | (1.17 at one process) |
  | F1 (view), 1 x 30 | 16.41, 16.26, 16.39, 16.33 | 16.36 | 5.995, 5.99, 5.978, 5.995 | 5.9925 | **2.73** | 1.17 |

  **Both forms are kept**: each is above 1.30 in both settings (the plan's 30 % rule). Neither form is deleted, so no code,
  key, ledger line, test or plant is removed and Phase 2's gates stand unchanged. F2's ratios rose, against the hypothesis
  that they would fall (its graph form is 2.7 times faster at its own tile than at 16, but
  the fused form is 6 times faster at its own: 11.06 s at 16 and 1.80 s at 256 on the sweep); F1 at its own tile goes from the 1.17 that deleted it to 2.7 and 3.3.
- **Load.** The machine's own background (the media indexer `mediaanalysisd`, 50 to 160 % CPU, and the maintainer's `claude`
  session) was above 5 % CPU around most of these calls, so by ruling R1 most rows are "loaded"; the one-minute load before
  each call was 1.7 to 3.9 (the wait of up to ten minutes was never needed). The four invocations of a form agree to
  0.1 % (graph) and 12 % (F2 fused at three processes: 1.69 to 1.91), so the indexer's one to two cores of thirty do not
  bear on a verdict whose ratios are 2.7 to 4.2 against a bound of 1.30. `.env` files hold the processes of each call.

- **The table** (decision 10; `keep/tools/p4_table.py` and, for the rows loaded by the maintainer's own job, `p4_table_rerun.py`;
  `size=bench|small`, `passes=9`, the GPU route in the graph form at its tile, the fused lines at the form's own tile; runs
  `keep/p4_table/`, logs `keep/logs/p4_table_*`; rows `keep/p4_table_rows.tsv`, `keep/p4_table_rerun_rows.tsv`; the Release tree at
  the frozen tiles). Seconds a pass, *measured*, the median of the two invocations of a mode, the invocations in brackets. The
  CPU column is the host route (FFTW, OpenMP). Marks by ruling R1: S, the maintainer's job (`simple_test_exec` and its
  compilers) or a load above 4 before the row; M, only the media indexer (`mediaanalysisd`, one to two cores of thirty) above
  5 % CPU; no mark, quiet. The S rows were run again on a quiet machine and both runs are shown (the second run of a row
  on its own line; its fused line in the three-process setting is below the table):

three processes of ten threads (seconds a pass: median of two invocations, the invocations in brackets; marks: S = the maintainer's job above 5 % CPU or a load before above 4; M = only the media indexer; the second line of a row is the second run)

| Workflow, size | CPU | GPU, graph | CPU over graph | GPU, fused | CPU over fused |
| --- | --- | --- | --- | --- | --- |
| shift, small | 0.1987 (0.1999, 0.1975) | 2.71 (2.953, 2.467) M | 0.07 | 1.032 (1.035, 1.03) S | 0.19 |
| shift, bench | 1.427 (1.421, 1.432) | 7.559 (7.556, 7.563) M | 0.19 | 1.765 (1.765, 1.765) S | 0.81 |
| joint, small | 0.2503 (0.2504, 0.2502) | 0.9164 (0.8762, 0.9566) M | 0.27 | - | - |
| joint, bench | 0.924 (0.9227, 0.9253) | 1.01 (1.007, 1.014) M | 0.91 | - | - |
| view, small | 0.9711 (0.9696, 0.9726) | 4.274 (4.607, 3.942) M | 0.23 | 1.226 (1.317, 1.134) S | 0.79 |
| view, bench | 7.238 (7.241, 7.234) | 12.12 (12.17, 12.07) S | 0.60 | 3.624 (3.614, 3.634) S | 2.00 |
| view, bench (second run) | 6.972 (6.985, 6.959) | 11.73 (11.75, 11.71) M | 0.59 | 3.56 (3.562, 3.558) M | 1.96 |

one process of thirty threads (seconds a pass: median of two invocations, the invocations in brackets; marks: S = the maintainer's job above 5 % CPU or a load before above 4; M = only the media indexer; the second line of a row is the second run)

| Workflow, size | CPU | GPU, graph | CPU over graph | GPU, fused | CPU over fused |
| --- | --- | --- | --- | --- | --- |
| shift, small | 0.2463 (0.2476, 0.245) | 10.04 (10.03, 10.05) S | 0.02 | 4.002 (3.985, 4.018) S | 0.06 |
| shift, small (second run) | 0.2392 (0.2395, 0.2389) | 7.303 (7.322, 7.284) M | 0.03 | 3.238 (3.254, 3.221)  | 0.07 |
| shift, bench | 1.704 (1.716, 1.693) | 27.52 (28.28, 26.77) S | 0.06 | 7.748 (7.814, 7.682) S | 0.22 |
| shift, bench (second run) | 1.576 (1.566, 1.585) | 17.12 (17.23, 17.01)  | 0.09 | 5.754 (5.769, 5.74)  | 0.27 |
| joint, small | 0.3452 (0.3444, 0.346) | 3.326 (3.326, 3.327) S | 0.10 | - | - |
| joint, small (second run) | 0.338 (0.3373, 0.3386) | 2.438 (2.459, 2.417)  | 0.14 | - | - |
| joint, bench | 1.144 (1.137, 1.152) | 3.63 (3.615, 3.645) S | 0.32 | - | - |
| joint, bench (second run) | 1.035 (1.036, 1.033) | 2.421 (2.434, 2.408)  | 0.43 | - | - |
| view, small | 1.317 (1.312, 1.322) | 11.19 (13.4, 8.983) S | 0.12 | 4.29 (4.019, 4.561) S | 0.31 |
| view, small (second run) | 1.272 (1.274, 1.269) | 8.713 (8.609, 8.818)  | 0.15 | 2.736 (2.742, 2.73)  | 0.46 |
| view, bench | 9.178 (9.177, 9.18) | 25.99 (25.86, 26.12) S | 0.35 | 8.434 (9.404, 7.464)  | 1.09 |
| view, bench (second run) | 8.897 (8.897, 8.897) | 16.32 (16.19, 16.45)  | 0.55 | 5.979 (5.991, 5.967) M | 1.49 |

  The second runs of the three-process fused lines (the first runs were S, the second M): shift small 1.023 (1.026, 1.019),
  shift bench 1.688 (1.692, 1.684), view small 1.131 (1.14, 1.122), view bench 3.56 (3.562, 3.558). The S rows of the first
  runs differ from the second by 1 % to 60 % (the one-process graph rows are 1.2 to 1.6 times slower in the first), so the first runs of S rows are not to be read as the machine's numbers; the second runs
  and the unmarked and M rows are. The 1 x 30 view small fused row of the first run was loaded by the maintainer's compile of
  the whole tree.
  Beside Part B's table (K9's Progress: shift 13.50 s and joint 1.543 s a pass at the bench size, three processes): the shift
  graph row is now 7.56 (1.8 times faster) and the joint row 1.01 (1.5 times); the view graph row 11.7 against Part B's 11.8.
- **`mode=agree`** (`mlxf_test_exec test=bench_workflow suite=<w> mode=agree size=small nthr=10 form=<f>`, logs
  `keep/logs/p4_agree_<w>_<f>.log`): the CPU and the GPU routes agree for shift, joint and view in the graph form and for the
  shift in its fused form and the view in its fused form (6 of 6 assertions each, RESULT PASS).
- **The bench's numbers** (decision 11; `keep/tools/p4_bench.py`, logs `keep/logs/p4_bench_*`; the Release tree, one process of
  thirty threads, one invocation each, `reps=20` for stages and 10 for sweep; all quiet but the four rows marked M, which were
  run again, both kept: `_2` logs). The bench gained the key `form=graph|fused` in `time`, `stages` and `sweep`, the tile of
  the form printed, and `padding=` (entries evaluated over entries asked). *Measured*:

  | Pass of 1,920 solves (`suite=time route=device`) | Tile | Rounds | Tiles | Seconds | Padding (decision 12) | Base, loaded (Phase 0) | Part B |
  | --- | --- | --- | --- | --- | --- | --- | --- |
  | shift, graph | 64 | 4 | 120 | 0.1426 | 1.000 | 0.3960 | 0.265 |
  | shift, fused | 256 | 4 | 32 | 0.0553 (0.0537 in stages) | 1.067 | - | - |
  | joint, graph | 32 | 17 | 378 | 0.4221 (0.3895) | 1.023 | 1.0788 | 0.596 |
  | view, graph | 16 | 61 | 1,391 | 3.4934 (3.4976) | 1.020 | 5.8788 | 3.486 |
  | view, fused | 64 | 61 | 372 | 1.3433 (1.3465) | 1.091 | - | - |

  The padding is *derived* (tiles times the tile over the sum of the rounds' sizes). With a tile of one the padding is 1;
  the cost of padding is at most 9 % of the entries for the view's fused form, 7 % for the shift's.
  A round's parts (`suite=stages route=device`, one tile, seconds, the graph form; the break-even is the round with its
  matrix over the round without): shift 0.503 ms without and 0.564 with (**1.12**); joint 0.507 and 0.940 ms (**1.85**), the
  transforms 37 % and 55 % of the round; view 1.97 and 2.44 ms (**1.24**), the cut 1.70 ms of the 1.97 (86 %), the transforms
  18 % and 27 %. The fused forms' rounds: shift 0.264 ms without and 0.257 with (**0.97**), view 2.55 and 3.39 ms (**1.33**); the
  derived lines of that run for the fused form (the cut's and the rest's seconds, the ceilings) take the graph form's
  decomposition and are not meaningful for a form that fuses the stage (the view's `rest_s` is negative); they are in the log
  and not used. Beside the host's break-even ratios (1.38, 1.13, 1.44): the device's graph form 1.12, 1.85 and 1.24.
  The shifted row (K9's decision 5, the alternating shift mode's row of a tile) 0.157 ms against a shift evaluation of a tile
  without the matrix 0.503 ms (graph, tile 64: ratio **0.31**) and 0.264 ms (fused, tile 256: ratio 0.91). The cost of an entry
  by the round's size (`suite=sweep`, seconds an entry at 2,048 entries, with the second run of the loaded rows): shift graph
  7.8e-6 (7.9e-6) at tile 64, shift fused 9.6e-7 (9.4e-7) at 256, joint 1.63e-5 at 32, view graph 1.24e-4 at 16, view fused
  3.9e-5 (4.1e-5) at 64; the shift's graph entry is 8.1 times its fused entry, the view's 3.2 times. The terms at the bench
  fixture (`suite=terms`, the largest relative errors against the oracle: objective, gradient, matrix): shift graph 8.1e-8,
  1.5e-7, 1.4e-7 and fused 9.6e-8, 1.6e-7, 1.1e-7; view graph and fused both 8.2e-7, 1.8e-6, 6.9e-7 (equal bits).
- **Fast gate's time** (decision 14): the seven continuous sub-suites' wall times at the frozen tiles sum to 4.0 s in Release
  (0.02, 0.12, 0.79, 0.53, 0.16, 0.94 and 1.44 s; `keep/logs/p4_gate_times.log`), against K9's bound of 3.0 s
  (*guessed*) and the base's 4.17 s; the largest is `pftc_shsrch_grad_fused` (1.44 s: the view solve's fused recovery, Part B's own
  cost). `unit_kernels` in the fast gate takes 20.3 s (27.1 s at the base, Phase 0).
- **Hypotheses with their numbers.** H1: the shift's graph form is frozen at 64, not "128 or more" (not met), and its pass at the bench
  size is 2.8 times faster than at 16 (21.38 s loaded, 7.90 s; on the quiet second run 7.54 s; met for the speed). H2: the joint's
  tile is 32, not 64 or more (not met by one tile; 64 is within 1.3 %), and its row at the bench size reaches 0.91 of the host
  (CPU 0.924 s over GPU 1.010 s; met). H3: the view's graph form stays at 16 (met) and its rows are within 5 % of Part B's
  (11.74 against 11.8 and 16.36 against 16.3 s; met). H4: F1's tile is 64, above 16 (met), and its ratio on one process is 2.73,
  above Part B's 1.17 (met). H5: F2's ratios fall below Part B's 1.69 and 1.57: not met, they rose to 4.21 and 2.99. H6: the host
  stays more than three times faster than the GPU on both shift rows: met for the graph form (CPU over GPU 0.19 at the bench
  size and 0.07 at the small, 5.3 and 14 times) and not for the fused form at the bench size (CPU over fused 0.85 on the second run, 0.81 on
  the first: the host is 1.2 times faster than the fused shift evaluation, not 3 times).
- **Decisions taken under delegation:** (1) the verdicts and the table ran on the Release tree at the frozen tiles, whose
  tile constants are the run's tree; (2) the media indexer is the machine's own background and its marks (M) are reported,
  not re-run, in the table (the S rows were), and the four M rows of the bench were run again; (3) `passes=9` for the verdicts
  and the table (the script's default), `passes=3` was the sweep's; (4) the bench's `form=` key and `padding=` print (the plan's
  decision 11 asks for the key where the bench lacks it); in fused rounds the derived lines of `stages` are not meaningful and are
  not used.
- **Gates** (acceptance 5 and 6): no code was deleted; Debug and Release at the frozen tiles: fast gate 13 of 13 (`p4g_gate_*`), the
  sub-suites' counts and digests the base's (`p4g_{Debug,Release}_*`), `pftc_shsrch_grad_n64_device` 232 of 232 with the base's
  output, the identity set `4b824d79...41ff` (`p4g_identity.log`), `scripts/check_tree.sh` passes, the restyler and formatter
  rewrite nothing; warnings none in the rebuild of the bench.
- **Files changed in this phase:** `src/test/bench/mlxf_bench_polar_solve.f90` (the `form=` key, `eval_tile`, `tiles_of` by tile,
  `padding=`), and this note.
- **Exit:** acceptance 5 (both verdicts written, both forms kept, the tree holds both) and 6 (`mode=agree` passes for the three
  workflows and both fused forms); the table is complete; the hypotheses have their numbers.
- **What it means, in short.** At each form's own tile both fused kernels clear the 30 % rule by a wide margin (the shift's evaluation
  4.2 and 3.0 times, the view's cut 3.3 and 2.7 times), the device's graph rows are 1.5 to 1.8 times faster than at 16 for shift and
  joint, and the host's cores still beat the GPU on shift and joint in every setting, while the view solve's fused form beats the
  host at the bench size at three processes (2.0 times) and at one (1.1 on the first run, 1.5 on the second).

### Phase 5, the record and the last gates (2026-12-01, the M5 Ultra, `local`; base `523d43b` plus Phases 1 to 4)

- **Files changed:** `docs/algorithms/14_polar_continuous_solve.md` (rewritten from "The GPU route" on: the tile per solve and form,
  both kernels kept, the round's parts at the frozen tiles, the sweep's table, the workflows' table, what it means and does not
  mean), `docs/algorithms/13_cpu_and_gpu.md` (the polar rows and the kernels' verdicts), `docs/algorithms/README.md` (the section's
  summary), `README.md` (the status), `AI_notes/notes/completed/mlxf_kernel_families.md` (row K9 and a Progress line),
  `AI_notes/notes/planned/mlxf_modes_and_integration.md` (decision 7's outcome), `AI_notes/policies/test_environment_policy.md`
  (the edge check, both kernels' sub-suites, about 4 s, the bench's `form=` key and padding), `AI_notes/policies/toy_example_policy.md`
  (a tile per solve and form; both kernels kept), `AI_notes/specification/code_base_map.md` (regenerated), this note, and the new
  `AI_notes/notes/completed/mlxf_kernel_k9c_report.md`. `AI_notes/notes/planned/apple_questions.md` needed no entry (no MLX or
  mlx-c question arose). The pages carry no labels of this run's phases, decisions or hypotheses; Part B's numbers that this run
  measured again are replaced and the tile-of-16 statements kept where they explain the result.
- **Gates** (all at the frozen tiles): Debug and Release from scratch (`scratch/p5_{Debug,Release}`, warnings as errors, none;
  `keep/logs/p5_build_*`); the fast gate 13 of 13 in both (`p5_gate_*`); the sub-suites' counts (21, 75, 146, 63, 148, 276, 96 and
  `seam` 218) and the digests the base's (`p5_{Debug,Release}_*`, `diff` against Phase 3's empty); `pftc_shsrch_grad_n64_device` 232
  of 232 with the base's output (`p5_n64.log`); the identity set `4b824d79...41ff` (`p5_identity.log`); `scripts/check_tree.sh`
  passes; the restyler and use-block formatter rewrite nothing; `scripts/check_embed.sh`, `scripts/check_toy_offstate.sh --exec`
  and `scripts/check_install.sh --require-gpu` pass (`p5_check_embed.log`, `p5_offstate.log`, `p5_check_install.log`);
  `scripts/release_gate.sh --allow-dirty --jobs 12` passes (`p5_release_gate.log`, 153 s; its directory `build_release_gate/`, an ignored build tree, was removed afterwards).
- **Exit:** the report exists; every gate passes; `git status` shows file-table paths only (the report is the one new file).
- **What it means, in short.** The record says what the numbers say: a tile per solve and form, both kernels kept, the host still
  ahead of the GPU's graph form, the GPU ahead only with the cut's kernel on the view solve at box 160.

### At the merge of Part C (2026-12-01, the M5 session; the checkout at `1456f12`)

- **Fetched** at the run's end (09:58, six phases done, no stop). The checkout had moved five commits past the base
  (`bcd64a2` to `1456f12`), one of which, `d8f270a` (the CI repair: the fixtures skipped without FFTW, two unused
  variables removed), touches four of the run's files: `AI_notes/policies/test_environment_policy.md`,
  `mlxf_toy_pftc_shsrch_grad_tester.f90`, `mlxf_toy_polarft_cont_calc_tester.f90` and
  `mlxf_toy_polarft_workspace_grad.f90`. Those were merged three-way (no conflict); the other 23 files are the run's.
- **Built from scratch, twice** (scratch copies; Debug and Release, warnings as errors, none): the run's tree
  (`523d43b` with the run's diff) and the merge onto `1456f12`. In all four trees the fast gate passes 13 of 13 and the
  sub-suites count 21, 75, 146, 63, 148, 276, 96 and `seam` 218, all passing (*measured*). The six device digests, the
  two fused digests (the view's equals its graph form's) and Part A's three host digests are Part B's in Release and
  in Debug, in the run's tree and in the merge. `scripts/check_tree.sh`, the restyler and the use-block formatter pass
  on the checkout.
- **Times read again** on the merged Release tree (one process of thirty threads, `suite=time route=device
  nsolve=1920`, *measured*, one to three invocations, the machine quiet): shift 0.124 and 0.147 s (graph), 0.052 and
  0.056 s (fused), joint 0.506 s, view 3.83 s (graph) and 1.43 s (fused); the run's 0.143, 0.055, 0.422, 3.49 and 1.34.
  The first invocation of the newly built executable took 0.137 s for the fused shift pass, the two after it 0.052 and
  0.056: a cost paid once by a new executable, not looked into. The view workflow's GPU pass at three
  processes of ten threads (`size=bench passes=3 mode=gpu`, two invocations each): 12.00 and 12.11 s in the graph
  form, 3.631 and 3.633 s in the fused, 3.32 times (the run's 11.74, 3.565 and 3.29 at `passes=9`).
- **Decisions taken at the merge, open to the review:** (1) the view's graph tile stays 16: the freeze was taken on
  loaded cells, the quiet second runs (11.77 s at 16, 11.90 at 8) cannot tell the two apart, and 16 is the value every
  earlier number of the view solve was measured at; (2) the run's wait of at most three minutes before a sweep cell,
  in place of decision 13's thirty, stands: its loaded cells are marked, and the cells that decide a freeze were
  measured again on a quiet machine; (3) this plan and K9's move to `completed/`, every link to them repointed.
- **Reserved, not taken:** what the table means for the route of each solve; the solver of each polar mode; K9's
  decision 5; the sentence the run wrote into the modes note under decision 7 ("the GPU pays for the view solve with
  the cut's kernel at the bench size, and not for the shift and joint solves where the CPU cores are at hand"), which
  states the table and is the maintainer's to keep or reword.
- **Open:** a tile that follows the size (at the small size a larger tile is 1.5 to 2.4 times faster for four of the
  five pairs); the threadgroup sizes of the two kernels (never swept; they change the kernels' bits); the kernels'
  CUDA sources (written, never run).
