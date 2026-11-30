# K9 Part C: a tile for each solve and form of the polar continuous solve

Status, 2026-11-30: planned (run `mlxf_kernel_k9c`). Base: `33b0b37` (K9 Part B as merged). Supersedes: nothing;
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
takes from page 14 of `doc/algorithms/` are therefore those of an untuned constant for two solves of three and for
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

**Phase 5, the record and the last gates (box: 90 min).** Page 14 of `doc/algorithms/` (the tile's section as the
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
| `doc/code_base_map.md` | regenerated when a description changes | 1, 2, 4 |
| `test/offstate/mlxf_offstate_exec.f90` | if F1's restoration brings back a check | 2, 4 |
| `doc/algorithms/14_polar_continuous_solve.md`, `doc/algorithms/13_cpu_and_gpu.md`, `doc/algorithms/README.md` | the method's page and its numbers | 5 |
| `README.md` | the status | 5 |
| `doc/implementation_notes/completed/mlxf_kernel_families.md` | the family's rows | 5 |
| `doc/implementation_notes/planned/mlxf_modes_and_integration.md` | decision 7's outcome | 5 |
| `doc/policies/test_environment_policy.md`, `doc/policies/toy_example_policy.md` | a key, a sub-suite's content | 5 |
| `doc/collaboration/apple_questions.md` | if a question arises | 1, 2, 3, 4 |
| `doc/implementation_notes/planned/mlxf_kernel_k9c.md` | this note: Progress | 0, 1, 2, 3, 4, 5 |
| `doc/implementation_notes/completed/mlxf_kernel_k9c_report.md` (new) | the report | 5 |

Not in the table and not to be touched: everything under `src/core/` and `src/defs/`; the host route's files
(`mlxf_toy_polarft_grad.f90`, `mlxf_toy_polarft_cont_calc.f90`); the oracles; `scripts/run_parts.sh`;
`test/CMakeLists.txt`; K9's plan and reports; the roadmap, the notes' index and the history; SIMPLE.

## 9. The queue

One run holds the M5 at a time, and Phases 0, 3 and 4 need it quiet. Nothing else of this repository is planned on
the M5 while it runs. The plan starts from the commit that holds K9 Part B as merged and this note.

## Progress

(one entry per phase, written by the run)
