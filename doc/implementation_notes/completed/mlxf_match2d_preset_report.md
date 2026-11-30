# Report: the workflow `match` at 2D sizes (run `mlxf_match2d`, the M5 Ultra, 2026-11-29 to 30)

The plan is [`planned/mlxf_match2d_preset.md`](../planned/mlxf_match2d_preset.md); its Progress section holds every
phase's detail, log path and number. Base `afae8d1`; nothing committed; the phases' diffs are
`~/agent_runs/mlxf_match2d/review/phase_0.diff` to `phase_4.diff`. Every number is a toy's, on the M5 Ultra; none is
SIMPLE's. Raw records: `~/agent_runs/mlxf_match2d/scratch/keep/` (outs `wf_phase0`, `wf_phase1`, `wf_phase1_final`,
`wf_phase3`, `wf_phase3_ab_base`, `wf_phase3_ab_final`; tables, logs, states and scripts under `records/`).

## 1. What was learned

- **On the GPU the dense fill wins above 12 to 18 % of a 2D bank** (the pass of the pair-list kernel equals the dense
  pass at 17.6 % at `88h200`, 11.9 % at `128h200`, 16.5 % at `88h500`; 15.0, 11.3 and 14.0 % on the fill stage
  alone), against the 7 % the 3D rates predicted. The modes note's decision 1 now carries the measured numbers.
- **On the toy's host route a particle's own list stays cheaper than the block kernel on every class up to half the
  bank** ("above 50 %" by the plan's rule at all three sizes; 59 to 66 % extended past the measured shares). That
  is the toy's answer to crossing 13, entered in the ledger as a toy number.
- **The calculator is right at 2D rings and bands.** The oracle's block at the four geometries stays within the
  frozen ceiling on both devices (largest row error 6.28e-7 against 1.45e-6); the pair-list kernel and the classic
  reductions accept a bank of 100 and lists of two.
- **Five forms of a row agree across the routes.** All gates exact where exact (kept sets, previous class last,
  invalid kind, lists: 0 exceptions of 20,000 particles), listed entries within 8.3e-7 of the dense rows (bound
  9.589e-7), the classic reductions' 20,000 decisions identical on both routes.
- **The GPU gains 2.7 to 7.2 times per pass at three parts of ten** (more with a larger bank; the fill 5.5 to 13
  times), and **several parts gain on one** (2.24 times at three parts, 3.15 at six at `128h200`): at 2D sizes the
  host's share, chiefly the particles' memoization, sets a single process's pass.
- **The frozen spread of the `fill_tab` ratio was too narrow.** It came from four single profile passes; the base's
  own executable leaves it in one of its invocations (9.92). The headline ratio stayed within its range in every
  phase; see section 4.

## 2. What changed, phase by phase

| Phase | Diff | Files | What |
| --- | --- | --- | --- |
| 0 | `phase_0.diff` | 1 (the plan's Progress) | the base built and counted; `match` at `size=small` twice and under `agree`; finding 6 confirmed from SIMPLE; the oracle at four geometries; no refusal; count 20,000 and tile plan (64 x the bank, block capped at 1,024) frozen |
| 1 | `phase_1.diff` | 4 + Progress | twelve rows of `WORKFLOW_SIZES` (`mlxf_test_defs.f90`: field `rtile`, `WORKFLOW_MATCH2D_NWORK/BT/OUTER`); the match submodule's 2D tile plan and a chunked `match_agree`; the launcher accepts the names; T1 |
| 2 | `phase_2.diff` | 5 + Progress | `form=` and `keep=` with their refusals (`mlxf_bench_workflow.f90`, `run_workflow.sh`), the five forms and their gates (`mlxf_bench_workflow_match.f90`), `WORKFLOW_MATCH_FORMS`, the summary's form in a setting (`workflow_summary.py`); six planted violations |
| 3 | `phase_3.diff` | Progress only | T2, T3, the scaling rows, the crossovers; the off-state diagnosis |
| 4 | `phase_4.diff` | 6 + this report | `README.md`, `doc/policies/test_environment_policy.md`, `doc/algorithms/06_polar_matching.md` and `13_cpu_and_gpu.md`, the modes note's decision 1, the crossings ledger's row 13 |

Changed in all: `src/test/framework/mlxf_test_defs.f90`, `src/test/bench/mlxf_bench_workflow.f90`,
`src/test/bench/mlxf_bench_workflow_match.f90`, `scripts/run_workflow.sh`, `scripts/workflow_summary.py`, the six
documents above and the plan; one new file, this report. Nothing under `src/core`, `src/defs`, `src/test/toys`,
`src/test/oracles` or `build/gen`; `scripts/run_parts.sh`, `test/CMakeLists.txt` and the toy ledgers untouched; no new
environment variable, module-level state, CTest entry or key beyond `form` and `keep`. The five documents the
controller's session had changed at the launch (history, index, roadmap, the K9 note, this plan's header) are not
this run's edits, except this plan's Progress.

## 3. Decisions taken under delegation

Each is recorded, with its reason, in the Progress entry of its phase.

- Phase 0: (a) decision 2 before decision 3's sweep, the sweep at the frozen count; (b) the count's CPU pass
  *derived* from `size=small`'s CPU rate; (c) decision 3's block read as the existing rule, the larger half capped,
  and the cap measured by cases whose half is the cap (1,024: no measurable cost, bounds MLX's peak; the ruling on
  memory applied, memory deciding only among equally fast choices); (d) the row bound is decision 8's formula,
  9.589e-7; (e) decision 8's fallback moved to Phase 1's first 2D agreements; (f) `88h100` and `88l100` added to the
  refusal checks; (g) the accuracy run at 200 and 500 classes though its block ignores the bank.
- Phase 1: (a) the 2D tile plan as a field of the size (`rtile`) plus one constant; (b) `match_agree` compares 256
  particles at a time (a whole-table double-precision copy would have held about 77 GB); (c) the off-state step run
  in full again on the final executable after the change, every invocation kept.
- Phase 2: (a) pair entries judged against the same route's dense row at the pair's own drawn rotation (the
  pair-list kernel keeps no rows); (b) the near-tie rule's scores from the device's own reduction table, with the
  device's tolerance and K7's 1 % (no oracle at 20,000 particles; none was needed); (c) the gates take the prefix's
  length from `keep=` itself (found while planting the sixth violation, before any form was judged); (d) the keyed
  order on the data's seed 2000; (e) `greedy` and `shc` keep the fused tail on the GPU; (f) no new submodule.
- Phase 3: (a) the crossovers' dense passes are T1's; (b) T3 has the launcher's two invocations a mode; (c) no third
  invocation by hand; (d) the host's crossover "above 50 %", its extension reported as *derived*; (e) the
  `fill_tab` excursion diagnosed, not repeated, the range unchanged.
- Phase 4: the history, index and roadmap entries are given in section 7 as text to paste (the controller's files).

## 4. Deviations from the plan

- **Decision 8's parenthesis "4.8e-7"** is one route's bound; the formula gives 9.589e-7, today's check prints
  it, and `size=small` already differs by 6.0e-7 on unchanged code. The formula was frozen.
- **Decision 2's footprint rule is not monotone in the size.** At the frozen count `128h500`'s part held 5.45e9 B
  with whole-half blocks while `88h500` held 12.65e9 and `128h200` 10.46e9 (MLX's peak is a multiple of the in-flight
  block's rows). The cap of 1,024 brings every part under 8e9 (T1's largest 5.44e9 B); the rule as written admitted
  20,000 either way.
- **The `fill_tab` ratio's frozen range** [10.26, 11.36] was left by one launch in Phase 1 (9.61; the full step gave
  10.33), by Phase 3's off-state step (9.55) and by the base's own executable in an interleaved check (9.92 in one
  invocation; 10.71 and 10.24 for the base's and the final's two launches each, the headline 7.31 for both). The
  range is narrower than the statistic's run-to-run variation; the invariant was judged on the agreement (bit for
  bit in every phase) and the headline ratio (7.26 to 7.49, within [7.22, 7.95] in every full step). The second pair
  of the interleaved check ran loaded (another session's SIMPLE test on about fourteen cores).
- **T3 has two invocations a mode** where decision 6 says one; **no third invocation** was run where a spread
  exceeded 2.3 % (the launcher at this base has none).
- **`unit_core`'s count varies (221 to 223) on the base executable itself**: the registry tester asserts two more
  checks when the allocator reuses a freed address. Reported, not this run's.
- Expected effects that did not occur: H2's range (only `128h200` inside 5 to 15 %), H4 (parts gain 2.2 to 3.2 times,
  not under 1.5), H5 (the toy's host crossover is above 50 %, not 40 to 55 %).

## 5. Evidence against the baseline

- **Builds:** Debug and Release from scratch at the end of every code phase and in Phase 4, 0 warnings, the fast
  gate 13 of 13 (Phase 4: Debug 55 s, Release 31 s), the counts of the base's every unit area, `check_tree` passing;
  `scripts/release_gate.sh --allow-dirty` (Phase 4, `scratch/keep/records/p4/release_gate.log`): "RELEASE GATE PASSED: afae8d1-dirty, Debug and Release, on Apple M5 Ultra, 156 s", no skip, no side effect.
- **The off-state invariant:** `mode=agree` at `size=small` gives 6.006e-7, 16 and 58 of 18,000,000 pairs in every
  phase, bit for bit; the record's lines and the summary (Markdown and TSV) are identical without `form=`; the
  headline ratio 7.61 at the base (frozen range [7.22, 7.95]), 7.49 and 7.31 in Phase 1, 7.26 in Phase 3, 7.31 in
  the interleaved check, for the base and the final executable alike.
- **The oracle at 2D geometry:** twelve `suite=accuracy` runs pass (largest error 6.28e-7, ceiling 1.45e-6).
- **The agreements:** dense at `88h200` 3.74e-7 and `128h500` 8.30e-7 (bound 9.589e-7); every form at `88l100` and
  `128h500`, keep 5 and 50, Release and Debug: 28 of 28 pass (`records/p2/agree_table.txt`).
- **Planted violations** (`records/p2/planted_88l100.txt`): bound with `int` fails the bound gate; the previous class
  in its keyed place the order gate; another particle's order the kept-set gate; pair entries shifted by a particle
  the entry gate; the mask writing 0 the kind gate; `keep` unused in `pairs` the list gate at keep 5 (passing at 50).

**T1, the dense fill, three parts of ten** (seconds a pass, CPU route / GPU / ratio; the GPU's fill in pairs a second
over the parts; a part's largest footprint with the GPU; `records/p1/T1.tsv`, out `wf_phase1`):

| Size | CPU | GPU | Ratio | GPU fill (pairs/s) | Footprint (B) |
| --- | --- | --- | --- | --- | --- |
| 88l100 | 0.255 | 0.0932 | 2.74 | 5.55e7 | 1.47e9 |
| 88l200 | 0.453 | 0.105 | 4.30 | 8.17e7 | 2.14e9 |
| 88l500 | 1.032 | 0.198 | 5.21 | 7.33e7 | 4.15e9 |
| 88h100 | 0.417 | 0.150 | 2.77 | 3.37e7 | 2.27e9 |
| 88h200 | 0.734 | 0.171 | 4.31 | 5.59e7 | 2.94e9 |
| 88h500 | 1.681 | 0.255 | 6.60 | 8.08e7 | 5.06e9 |
| 128l100 | 0.449 | 0.151 | 2.98 | 3.79e7 | 2.37e9 |
| 128l200 | 0.790 | 0.179 | 4.42 | 5.63e7 | 3.35e9 |
| 128l500 | 1.812 | 0.329 | 5.51 | 4.31e7 | 4.93e9 |
| 128h100 | 0.876 | 0.300 | 2.93 | 2.07e7 | 4.31e9 |
| 128h200 | 1.551 | 0.328 | 4.73 | 3.07e7 | 5.33e9 |
| 128h500 | 3.561 | 0.496 | 7.18 | 3.96e7 | 5.44e9 |

**T2, the forms, three parts of ten** (CPU / GPU / ratio; dense from T1; out `wf_phase3`, `records/p3/tables.txt`):

| Size | prefix 50 % | greedy | shc | pairs 5 % | pairs 10 % | pairs 25 % | pairs 50 % |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 88l200 | 0.453 / 0.108 / 4.19 | 0.470 / 0.112 / 4.21 | 0.120 / 0.129 / 0.93 | | | | |
| 88h200 | 0.741 / 0.171 / 4.33 | 0.799 / 0.175 / 4.58 | 0.214 / 0.184 / 1.16 | 0.134 / 0.135 / 0.99 | 0.179 / 0.156 / 1.15 | 0.326 / 0.185 / 1.76 | 0.575 / 0.259 / 2.22 |
| 128l200 | 0.795 / 0.187 / 4.26 | 0.823 / 0.188 / 4.37 | 0.216 / 0.206 / 1.04 | | | | |
| 128h200 | 1.550 / 0.333 / 4.66 | 1.611 / 0.328 / 4.92 | 0.443 / 0.349 / 1.27 | 0.281 / 0.283 / 0.99 | 0.370 / 0.319 / 1.16 | 0.761 / 0.386 / 1.97 | 1.350 / 0.563 / 2.40 |
| 88h500 | | | | 0.229 / 0.172 / 1.33 | 0.344 / 0.191 / 1.80 | 0.743 / 0.337 / 2.20 | 1.391 / 0.553 / 2.52 |

**T3, the split** (dense and pairs at 10 %; CPU / GPU / ratio):

| Size, form | 1 x 30 | 3 x 10 | 6 x 5 |
| --- | --- | --- | --- |
| 88h200 dense | 0.888 / 0.382 / 2.32 | 0.734 / 0.171 / 4.31 | 1.357 / 0.228 / 5.95 (unsettled: spreads 102 and 179 %) |
| 88h200 pairs 10 % | 0.326 / 0.345 / 0.95 | 0.179 / 0.156 / 1.15 | 0.153 / 0.096 / 1.59 |
| 128h200 dense | 1.823 / 0.733 / 2.49 | 1.551 / 0.328 / 4.73 | 1.539 / 0.233 / 6.61 |
| 128h200 pairs 10 % | 0.644 / 0.663 / 0.97 | 0.370 / 0.319 / 1.16 | 0.316 / 0.202 / 1.56 |

**Scaling rows** (one part, the CPU route, seconds a pass): `88h200` 15.55 at one thread, 1.837 at ten (the fill
9.4 times); `128h200` 35.57 and 4.073 (the fill 9.2 times); no flag.

**Crossovers** (decision 7, the pass): GPU 17.6 % (`88h200`), 11.9 % (`128h200`), 16.5 % (`88h500`); host above 50 %
at all three (extended 66, 59, 61 %). `records/p3/tables.txt`, `crossover_fill.txt`.

**Hypotheses:** H1 (GPU dense above 3.0e7 pairs a second, under 2 times): above at 11 of 12 sizes, under 2 times at
9 of 12 (2.7 at `88l200` and `88h500`, 2.4 at `88l500`). H2 (crossover 5 to 15 %): holds at `128h200` only. H3
(`prefix` under 5 % above `dense` on the GPU): holds, +0.4 to +4.5 %. H4 (parts gain under 1.5 on the GPU's dense):
does not hold, 2.24 at three parts, 3.15 at six. H5 (host crossover 40 to 55 %): does not hold in the toy, above 50 %.

## 6. Left open for the maintainer

- **Reported, not gated:** the `fill_tab` ratio's frozen range, too narrow for its statistic (section 4): a later
  plan may freeze it from more invocations or judge the headline ratio only. `88h200` dense at six parts of five is
  unsettled. GPU spreads above 2.3 % in ten T2 settings (largest 10.5 %, `88l200` shc).
- **Reserved by the plan:** whether a keyed order may replace the thread's random stream in SIMPLE's 2D `snhc_smpl`
  (the modes note's decision 3); what SIMPLE does with the host number of crossing 13 (a toy number, 59 to 66 %
  extended, against SIMPLE's recorded 0.38 to 0.53 per-pair cost).
- **Follow-up:** the particles' memoization, host code in both modes, is as long as the GPU's whole fill at 100
  classes and is the next thing a 2D GPU pass would gain from; a crossover at 100 classes was not in the table.
- **Skill proposal (not applied):** in `mlxf-modern-fortran`'s traps, "a named constant and a procedure that differ
  only in case clash" bit again (`AGREE_CHUNK` against `agree_chunk`); and the test library's `nan_max` is the
  accumulation the static gate's rule `nanmax` asks for in benchmark checks.

## 7. For the roadmap, the index and the history

Text to paste (the controller's files; this run did not edit them).

- **Roadmap, rank 2l's row:** "Done 2026-11-30 (run `mlxf_match2d`, report
  `completed/mlxf_match2d_preset_report.md`): twelve 2D sizes of `match` and five forms of a row; on the GPU the
  dense fill is faster above 12 to 18 % of a 2D bank (the modes note's decision 1 updated); the toy's host lists stay
  cheaper than its block kernel up to 50 % (crossing 13's toy number)."
- **Index (`implementation_notes/README.md`), completed:** "`mlxf_match2d_preset_report.md` — the workflow `match` at
  2D sizes: the dense fill, the keyed prefix, the pair lists and the classic reductions on a bank of classes; the
  crossovers on the GPU and the host (run `mlxf_match2d`, 2026-11-30)."
- **History (`doc/history/2026-11.md`, newest first):** "2026-11-30, run `mlxf_match2d` on the M5 (Phases 0 to 4,
  base `afae8d1`): `match` gains twelve 2D sizes (`88l100` to `128h500`, 20,000 particles, tiles of 64 against the
  bank, blocks capped at 1,024) and the keys `form=dense|prefix|pairs|greedy|shc` and `keep=`; every form agrees on
  both routes (28 of 28, six planted violations caught). Measured: the GPU 2.7 to 7.2 times the toy's CPU route per
  pass at three parts of ten, parts gaining 2.2 to 3.2 times on one; the GPU's crossover of the pair-list kernel and
  the dense fill 11.9 to 17.6 % (the 3D rates predicted 7 %); the toy's host crossover above 50 %. Negative: the
  frozen range of the `fill_tab` ratio proved narrower than its run-to-run variation on the base itself."

## 8. Commit message

```
match at 2D sizes: twelve rows, five forms of a row, the crossovers measured

The workflow match gains twelve 2D sizes (88l100 to 128h500: boxes 88 and 128 at 2.67 A with the
default mask, the band at the first and last low-pass limit, 100, 200 and 500 classes, 20,000
particles; the GPU's tile 64 particles against the bank, its block capped at 1,024) and, at those
sizes, the keys form=dense|prefix|pairs|greedy|shc and keep= of the benchmark and the launcher,
with their refusals; a record carries the form and the summary puts it in the setting.
mode=agree judges each form (the kept sets, the invalid kind, the pair entries against the dense
rows, the classic reductions' choices) and compares the rows 256 particles at a time.

Measured on the M5 Ultra (toy numbers): the GPU's dense fill is faster than the pair-list kernel
above 11.9 to 17.6 % of the bank; the toy's host lists stay cheaper than its block kernel up to
50 %; the GPU gains 2.7 to 7.2 times per pass at three parts of ten.

New file: doc/implementation_notes/completed/mlxf_match2d_preset_report.md
Changed: src/test/framework/mlxf_test_defs.f90, src/test/bench/mlxf_bench_workflow.f90,
src/test/bench/mlxf_bench_workflow_match.f90, scripts/run_workflow.sh, scripts/workflow_summary.py,
README.md, doc/policies/test_environment_policy.md, doc/algorithms/06_polar_matching.md,
doc/algorithms/13_cpu_and_gpu.md, doc/implementation_notes/planned/mlxf_modes_and_integration.md,
doc/implementation_notes/planned/mlxf_simple_crossings.md,
doc/implementation_notes/planned/mlxf_match2d_preset.md
```
