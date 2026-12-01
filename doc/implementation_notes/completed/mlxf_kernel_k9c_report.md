# K9 Part C: a tile for each solve and form of the polar continuous solve: report

Run `mlxf_kernel_k9c`, 2026-11-30 to 2026-12-01, the M5 Ultra (`local`), unattended. Base: `523d43b` (K9 Part B as merged,
`33b0b37`, and the plan). Plan: [`mlxf_kernel_k9c.md`](mlxf_kernel_k9c.md), whose Progress section holds the
detail, every table and every log path. Nothing was committed; the work is in the working tree. The driver's diffs of each
phase are `/Users/hael/agent_runs/mlxf_kernel_k9c/review/phase_N.diff`. Logs and records are under
`/Users/hael/agent_runs/mlxf_kernel_k9c/scratch/keep/` (`logs/`, `tools/`, `p3_sweep*`, `p4_*`).

## What changed, phase by phase

- **Phase 0, the base** (`phase_0.diff`: the plan's Progress only). The base was built from scratch (Debug and Release, no
  warning); the counts of the continuous sub-suites (21, 75, 134, 27, 148, 276, 45; `seam` 218), the seven device digests in both
  builds, Part A's three Release digests and the identity set (SHA-256 `4b824d79...41ff`, twice) are Part B's. The timed rows
  (the shift and joint workflows, the device passes) were run while the maintainer's job held the machine (load 12 to 16) and are
  1.5 to 1.9 times Part B's; reported as loaded, not repeated (the load never fell).
- **Phase 1, five tiles** (`phase_1.diff`). `POLAR_CONT_TILE` is gone; `POLAR_CONT_TILE_GRAPH(3)` and
  `POLAR_CONT_TILE_FUSED(3)` (all 16) are read by the workspaces, the glue (whose loop now advances by the tile of the form that
  evaluated a tile) and the benches. A new check, `test_device_edge`, evaluates a round of twice the tile and three entries and
  holds every entry to the bits it has alone. A copy of the tree with five different tiles prints the base's digests; two planted
  violations fail their checks.
- **Phase 2, F1 restored** (`phase_2.diff`). The cut's kernel, its tests, keys (`form=fused` of the view workflow, of
  `run_workflow.sh` and of the bench), ledger lines and descriptions came back from Part B's deletion, at its own tile; the
  fused sub-suites hold Part B's Phase 13 counts plus the edge checks (63 and 96). Two planted violations (the last sample
  skipped; a plain multiply in a CUDA constant) fail `polarft_cont_fused` and rule `kcontract`.
- **Phase 3, the sweep and the freeze** (`phase_3.diff`: the constants and Progress). Eight Release trees (tiles 4 to 512), each
  passing the four device sub-suites with the same digests; five pairs swept at the workflow's pass (three processes, bench
  size); frozen by the plan's rule: `POLAR_CONT_TILE_GRAPH = [64, 32, 16]`, `POLAR_CONT_TILE_FUSED = [256, 32, 64]`.
- **Phase 4, verdicts, table, bench** (`phase_4.diff`). Both kernels kept (below). The workflows' table, `mode=agree` and the
  bench's numbers were measured again; the bench gained `form=graph|fused` and prints the padding.
- **Phase 5, the record** (`phase_5.diff`). Page 14 of `doc/algorithms/` rewritten for the result, pages 13 and the index
  updated, `README.md`, the families note, the modes note and the two policies; this report.

## Decisions taken under delegation

All are recorded in the plan's Progress under the phase named.

1. (P0) `passes=3` for the base's workflow rows (per-pass medians compare with Part B's whatever the count).
2. (P1) `tile_index` takes the tile as an argument; the first planted violation was made at shift graph 256 and fused 16,
   because at the planned 64 and 128 the fault only repeats entries and changes no bit.
3. (P2) The glue reads which form cut a view tile from `rnd%used` and advances by that form's tile; `eval_view_sd` takes its
   tile from the shape of its input (it already has five arguments).
4. (P3) The freeze stays on the sweep's runs; the quiet second runs of the decisive loaded cells are reported (the view graph
   form's 8 and 16 are within 1.1 % there, which by the rule would give 8). `passes=3` for every sweep cell. After the first
   30-minute wait, a wait of at most 3 minutes before each cell (30 minutes a cell would have been 20 hours).
5. (P4) Ruling R1 applied: a row is loaded by the load before it or a foreign process; the media indexer's background (one to
   two cores of thirty) is marked M and not rerun; rows loaded by the maintainer's job (S) were rerun, both kept. `passes=9` for the
   verdicts and the table.
6. (P4) The bench's `form=` key and `padding=` print (decision 11 asks for the key where the bench lacks one).

## Deviations from the plan

- The timed steps of Phase 0 and the sweep's cells at tiles 4 to 16 (and two at 64) ran while the maintainer's job was on the
  machine; the plan's quiet-machine wait was not reached. The decisive cells were rerun; the rest are marked in the tables.
- The fast gate's continuous sub-suites take 4.0 s (K9's bound, *guessed*, is 3.0 s; the base 4.17 s); the largest is
  `pftc_shsrch_grad_fused` (1.44 s, the view's fused recovery, Part B's own cost). The policy's sentence says "about 4 s".
- Hypotheses H1 and H2 are not met as worded (below); nothing gated on them.
- Debug and Release for the planted violations of Phase 2 and the tile trees were scratch copies, as the plan asks; the
  tile trees `scratch/t<tile>` and `scratch/p*` are kept until the maintainer has read this.

## Evidence against the baseline

- Every gate of every phase: warnings none in Debug and Release from scratch (`p5_build_*`); the fast gate 13 of 13 in both
  (`p5_gate_*`); `scripts/check_tree.sh` passes; restyler and formatter rewrite nothing; counts 21, 75, 146, 63, 148, 276, 96,
  `seam` 218; the digests of the base (Phase 0's table) in Debug and Release, at tile 16, at five different tiles and at
  all eight tiles of the sweep (one md5 over the eight); `pftc_shsrch_grad_n64_device` 232 of 232 with the base's output; the
  identity set `4b824d79...41ff` (`p5_identity.log`); Part A's Release digests unchanged.
- The four scripts: `check_embed.sh`, `check_toy_offstate.sh --exec`, `check_install.sh --require-gpu` pass
  (`p5_check_embed.log`, `p5_offstate.log`, `p5_check_install.log`); `release_gate.sh --allow-dirty` passed (`p5_release_gate.log`: "RELEASE GATE PASSED: 523d43b-dirty ... Debug and Release, on Apple M5 Ultra, 153 s").
- No file under `src/core`, `src/defs` or `build/gen`, no oracle, no host file, no fixture, no tolerance, ceiling or frozen
  value was edited; no line entered `CUDA_EXPECTED`.

## What is left open

- Whether one constant per solve is enough: at the small size and at one process a larger tile is faster for several pairs
  (the joint solve at the small size 0.36 s at 256 against 0.88 at 32). The tile was frozen on the setting of the table.
- The view graph form's 8 against 16 (indistinguishable at three processes).
- A CUDA session for the two kernels' sources (written, checked by rule `kcontract`, never run).
- Reserved for the maintainer: what the table means for the device route of each solve, the solver of each polar mode, K9's
  decision 5, and everything K9 reserves.

## For the maintainer

**The table beside Part B's** (three processes of ten threads, seconds a pass, box 160 for bench; the GPU's graph form at its
tile; Part B's at a tile of 16; the CPU column is the host route, unchanged):

| Workflow, size | CPU | Part B GPU | Now, graph | Now, fused | CPU over graph | CPU over fused |
| --- | --- | --- | --- | --- | --- | --- |
| shift, small | 0.199 | 6.74 | 2.71 | 1.02 | 0.07 | 0.19 |
| shift, bench | 1.43 | 13.5 | 7.56 | 1.69 | 0.19 | 0.85 |
| joint, small | 0.250 | 1.56 | 0.916 | - | 0.27 | - |
| joint, bench | 0.924 | 1.54 | 1.01 | - | 0.91 | - |
| view, small | 0.971 | 3.91 | 4.27 | 1.13 | 0.23 | 0.86 |
| view, bench | 6.97 | 11.7 | 11.7 | 3.56 | 0.59 | 1.96 |

The graph form's rows fell 1.8 times for the shift and 1.5 times for the joint solve at the bench size; the view's graph row
is where it was (its tile is 16 as before). The host is still ahead in every graph row; the GPU is ahead only with the cut's
kernel on the view solve at box 160 (2.0 times). `shift, small`'s graph row is the media-indexer-marked run; the first and
second runs of the S rows are in the plan.

**Each tile with its sweep** (seconds a pass, three processes, bench size; the smallest tile within 3 % of the fastest frozen):

| Tile | 4 | 8 | 16 | 32 | 64 | 128 | 256 | 512 | Frozen |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Shift, graph | 70.6 | 37.7 | 21.4 | 10.5 | 7.90 | 8.03 | 14.1 | 24.3 | 64 |
| Shift, fused | 42.5 | 21.3 | 11.1 | 4.51 | 3.09 | 2.00 | 1.80 | 1.84 | 256 |
| Joint, graph | 6.49 | 4.26 | 1.94 | 0.973 | 0.960 | 1.22 | 1.95 | 3.34 | 32 |
| View, graph | 18.0 | 13.4 | 12.6 | 42.1 | 52.1 | not run | not run | not run | 16 |
| View, fused | 18.9 | 9.85 | 6.09 | 3.83 | 3.56 | 4.00 | 4.65 | 6.70 | 64 |

(The cells at 4 to 16 and the shift's at 64 were loaded by the maintainer's job; the quiet second runs: shift graph at 64 7.54,
view graph at 16 11.77 and at 8 11.90.) Beside the sweep, at one process and at the small size: the shift's graph form 17.2 s
at 64 and 17.9 at 256, the fused 5.76 at 256; joint 1.90 at 64 and 2.43 at 32; the view's graph form 16.2 at 16 and 44.3 at 64,
its fused 5.29 at 256 and 5.97 at 64; at the small size larger tiles win for four pairs (`p3_beside.tsv`).

**Each verdict beside Part B's** (graph over fused, median of four invocations at `passes=9`):

| Form | Three processes | One process | Part B |
| --- | --- | --- | --- |
| Shift evaluation | 4.21 (7.56 to 1.80 s) | 2.99 (17.1 to 5.73 s) | 1.69 and 1.57, kept |
| The cut | 3.29 (11.7 to 3.57 s) | 2.73 (16.4 to 5.99 s) | 2.14 and 1.17, deleted |

Both are kept. The reason is the tile: Part B judged both kernels at a tile of 16, where a fused kernel is launch-bound
(the cut at 16 took 6.09 s a pass against 3.56 at 64); at its own tile of 64 the cut's entry costs 39 microseconds against the
graph form's 124 at its tile of 16.

**The break-even ratios** (a round with its matrix over without, one process): device graph form 1.12 (shift), 1.85 (joint),
1.24 (view); fused 0.97 (shift), 1.33 (view); the host's 1.38, 1.13, 1.44 (K9's table); Part B's device 1.09, 1.96, 1.24.
SIMPLE's recorded counts are in K9's plan. The shifted row of the alternating mode is 0.31 of a graph shift evaluation and 0.91
of a fused one.

**The hypotheses:** H1 not met as worded (the shift's graph form freezes at 64, not 128 or more; its pass is 2.7 to 2.8 times
faster than at 16). H2 not met as worded (the joint's tile is 32; 64 is within 1.3 %); its bench row reaches 0.91 (met). H3
met (the view's graph form stays at 16; 11.74 and 16.36 against Part B's 11.8 and 16.3). H4 met (F1's tile 64; 2.73 against
1.17). H5 not met (F2's ratios rose to 4.21 and 2.99). H6 met for the graph form (the host 5.3 and 14 times faster), not for
the fused form at the bench size (1.2 times).

**The padding** (entries evaluated over entries asked, one pass of 1,920 solves): shift 1.000 (graph, tile 64) and 1.067
(fused, 256), joint 1.023 (32), view 1.020 (graph, 16) and 1.091 (fused, 64). A tail tile smaller than the round's tile would
save at most 9 % of the entries.

**What would carry to SIMPLE's CPU route as a toy's finding:** the batch of solves in step with one evaluation round; the
shift's shifted row at 0.31 of an evaluation; the matrix's relative costs; and that a view solve spends its evaluation on the
cut (86 % of a graph round), so a section cut once for several evaluations is where a CPU route gains too. No time here is SIMPLE's.

## For the roadmap, the index and the history (text to paste)

*Roadmap* (K9, rank 2m, Part C): "Part C (run `mlxf_kernel_k9c`, 2026-12-01) gave each solve and form its tile (shift 64 graph
and 256 fused, joint 32, view 16 graph and 64 fused; no bit moves with a tile), restored the cut's kernel and judged both
kernels again at their own tiles: both kept (the shift evaluation 4.2 and 3.0 times the graph form's pass, the cut 3.3 and 2.7).
The host's route remains faster than the GPU's graph form at every workflow and size; the GPU with the cut's kernel is 2.0 times
faster than the host for the view solve at box 160. Open: a tile that depends on the size or the number of processes (not built);
a CUDA run of the two kernels."

*Notes' index*: "`mlxf_kernel_k9c.md` (planned, with its report in completed): K9 Part C, a tile for each solve and form; both
kernels kept."

*History* (`doc/history/2026-12.md`, newest first): "2026-12-01: K9 Part C delivered. The tile of the polar continuous solve is
five constants of the test library, swept from 4 to 512 on each workflow; the cut's kernel (deleted in Part B at 1.17) is back
and both kernels pass the 30 % rule at their own tiles (4.21 and 2.99, 3.29 and 2.73). Part B's verdict on the cut was an
artefact of one tile for three solves. Negative: the view's graph form wants 16 and is four times slower at 32; one constant per
solve does not serve the small size or one process."

## Skill proposals (not applied)

- `mlxf-agent-runs`: a timed script should record the foreign processes above 5 % CPU before and after each row and mark by the
  one-minute load *before* the row (ruling R1 of this run), from the first script; the run's `tools/p4_common.py` is a model.
  A row's own load must never mark it.
- `mlxf-modern-fortran`, references/testing.md: a tile or batch constant needs a check that crosses its edge at any value: a
  round of twice the tile and three entries, each entry held to its bits alone; and a plant whose fault is visible at the
  tiles it is made at (an advance by a smaller tile only repeats entries).
- `mlxf-agent-runs`: a sweep of one constant should build one tree a value from a scratch copy and check the digests across all
  of them before any timing (`tools/p3_build_tile.sh`).

## Commit message

```
K9 Part C: a tile for each solve and form of the polar continuous solve; the cut's kernel restored

POLAR_CONT_TILE is five constants of the test library (graph and fused, per solve): shift 64
and 256, joint 32, view 16 and 64, found by sweeping 4 to 512 on each workflow; a solve's bits
do not depend on the tile. The loop over a round advances by the tile of the form that
evaluated, and every solve and form has an edge check. The view's cut kernel is restored with
its tests, keys, ledger lines and plants; both kernels pass the 30 % rule at their own tiles
(the shift evaluation 4.2 and 3.0, the cut 3.3 and 2.7) and are kept. The workflows' table and
the bench's numbers are measured again; bench_polar_solve gains form=graph|fused and the padding.
Page 14 of doc/algorithms is rewritten for the result.

New file: doc/implementation_notes/completed/mlxf_kernel_k9c_report.md
```
