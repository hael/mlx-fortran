# Report: the toy table fill as SIMPLE runs it, and the shift searches, Parts B and C (run `mlxf_fill_bc`, M5 Ultra)

The plan is [`../planned/mlxf_toy_fill_catchup.md`](../planned/mlxf_toy_fill_catchup.md); it stays in `planned/`. Its
Progress section holds every phase's detail, with the numbers and their origins (Phases 10 to 24, from its line
1260). Part A's report is [`mlxf_toy_fill_catchup_a_report.md`](mlxf_toy_fill_catchup_a_report.md). This report is
the summary to read in one sitting.

- Run: Phases 10 to 13 and 20 to 24, 2026-12-04 08:32 EST to 2026-12-05 09:05 EST, on the maintainer's M5 Ultra
  (Homebrew's GCC 16.2, CMake 4.5, MLX 0.32.4, mlx-c 0.8.0, FFTW 3.3.11). Every time below is the M5's alone.
- Base: `db9466a` (Part A, committed). Nothing is committed: the change is the working tree against that commit.
- SIMPLE was read at `ffe9b60a9` only, by commit. Nothing of SIMPLE was copied, linked or built.
- Diffs per phase: `/Users/hael/agent_runs/mlxf_fill_bc/review/phase_N.diff` (N = 10 to 13, 20 to 24).
- Records: `/Users/hael/agent_runs/mlxf_fill_bc/scratch/keep/records/phaseN` with `SHA256SUMS_phaseN.txt` each; the
  executables in `scratch/keep/exe` with their `.sha256`. The list of every record is `records/SHA256SUMS_all.txt`
  (its own SHA-256 is given under "Evidence").

## What changed, phase by phase

- **Phase 10, the base** (`phase_10.diff`, plan only). Part B's base measured: the fast gate, off-state, the chain's
  and `match`'s digests (kept as contract 7's reference), `match` in a bracket, the GPU's map rates. The map rates
  are below page 6's (5.94e4 window, 7.0e3 screen maps a second at the default tile) because the maps took SIMPLE's
  arithmetic in `c4b6c88`; page 6 is corrected in Phase 24. Readings of SIMPLE: its neighbourhood fill is its own
  routine (`refine_best_neighbors`), so decision 12 builds no neighbourhood path; the map path's prior weight is 0,
  so the scan at the origin is the dense row's.
- **Phase 11, the search object** (`phase_11.diff`). `pftc_shsrch_grad` takes SIMPLE's `new_alternating`, the
  alternating `minimize`, `minimize_in_cell`, `get_scan_profile` and `reset_profile`; the calculator scores every
  rotation at a shift (`gen_objfun_vals` with the shifted reference). The shifted scan is inside the zero shift's
  row calibrations at eight shifts of three seeds; a wrong-sign plant fails them; a plant without the disk test fails.
- **Phase 12, the driver's map path** (`phase_12.diff`). `eul_prob_tab` runs SIMPLE's map path for one state: the
  screen's pool (`screen_pool_size`, `SCREEN_QUANTILE`), the running width cutoff, `nbest`, the refinement in the
  cells and the row's update with `insert_pose_loss`. A brute-force replay of SIMPLE's rules equals it on every seed
  and device; a plant one reference short fails. `refine=none` digests stayed Phase 10's.
- **Phase 13, the workflow and the unit costs** (`phase_13.diff`). Stopped once: the plan assumed host shift maps
  that did not exist. The ruling "Build host maps" gave the maps a host route in SIMPLE's form (new submodule
  `mlxf_toy_polarft_shiftmap_host.f90`), held to the device's maps and to the team of one. Then the key
  `refine=none|map|map_device` on `match` and the chain, the deferred `screen_batch`/`refine_batch`, the unit-cost
  suites, and decision 15's brackets: no layout passes rule T (L1 1.024 times L0; L2 0.21 times L1).
- **Phase 20, the oracle and the control** (`phase_20.diff`). Stopped once: the control's S1 was above 10 %, and
  `refine_batch` faulted. The ruling waived the 10 % stop for this structured miss and asked for the fault's cause.
  Cause found and fixed with a test: `batch_entries` hands the rows over, and the screen and refinement then wrote
  rows the driver no longer held; both now refuse. Delivered the oracle of the cell (`mlxf_oracle_polar_objfun`),
  the judged set (`mlxf_polar_judged_fixture.f90`, new) and the named-only sub-suite `pftc_shsrch_grad_judged`; the
  bars of decision 19 frozen (`JUDGED_BARS`); decision 22's model selected F3.
- **Phase 21, F0 and F1** (`phase_21.diff`). F0 kept: the block keeps each pair's least distance, `refine_cell`
  reads it in place of the scan at the origin, `cell=control|origin` on `match` under `refine=map` (host fill).
  F1 failed the bars and was removed; both planted forms failed.
- **Phase 22, F3** (`phase_22.diff`, plan only in the end). F3 built, failed the bars on two dense seeds, recorded
  and removed; the tree is Phase 21's code.
- **Phase 23, the device forms** (`phase_23.diff`, plan only in the end). F0's device form built as a graph,
  exact against its host form, 1.018 times its host form in the bracket: deleted.
- **Phase 24, the record** (`phase_24.diff`). Pages 6, 13 and 14, the toy and test-environment policies and the
  workflows how-to take what is kept; the code map regenerated (unchanged); the release gates; this report.

New files: `src/test/toys/polar/mlxf_toy_polarft_shiftmap_host.f90`,
`src/test/toys/polar/mlxf_polar_judged_fixture.f90`, this report. No file deleted. The library (`src/core`, `src/defs`, `build/gen`) and every kernel source are unchanged.

## Decisions taken under delegation

Each is recorded, with its reason, under its phase's "Decisions taken under delegation" in Progress.

- **Phase 10:** `match`'s digests by a scratch probe; decision 12 read strictly (SIMPLE's neighbourhood fill is
  another routine, so it is listed, not built); the map rates bracketed twice beyond the plan.
- **Phase 11:** the shifted scan uses the continuous evaluators' reference rings; `new_alternating`'s dummy list
  follows the toy's set-ups (`grid_fit`, `grid_ptcl` left out); a test's cell offset corrected to (0.15, -0.1) px;
  `get_solve_counts` returns the alternations; three faults an independent review found, fixed.
- **Phase 12:** two calculators (maps on MLX, searches on the host, as the code then stood); one screen call a
  particle with the cutoff after it; ties to the lower reference; `set_map_path` carries the widths and the
  searches' calculator; review fixes on refusals.
- **Phase 13:** the layout is a value of `refine=` (`map`: L0/L1; `map_device`: L2; the chain refuses
  `map_device`); the constants (`projs_ns` 119, `trs` 4.3548 px, disk 14.5161 px, `shift_sigma` 10 A at 2.0667 A,
  prior width 1 px); one void bracket invocation; five passes an arm; error-path fixes.
- **Phase 20:** the noise is SNR 1 a pixel, `neigh` is SIMPLE's window path; the 10 % assertion became "the control
  within its own bars"; S2's resolution defined; the 24,000 per-search lines kept as records.
- **Phase 21:** a form passes only on every seed and case (the stricter reading of decision 19); F1's six-term fit
  with a step guard of one map step; every form on every search; plants on the noisy sets only; F0 host-only.
- **Phase 22:** the local map in the full map's slot, about a centre; the scan's shifted transform for the memo;
  the mode restricted to the cell's box; the step guard h/4; no plant for F3; the removal by reversing the edits.
- **Phase 23:** F0's device minima reduced beside the draw (the rows are not resident when the screen runs, and
  decision 21 defines F0 beside the draw); agreement judged by the dense rows' frozen bound; five passes an arm.
- **Phase 24:** the README is not edited (it lists no workflow key the run added); claims the proposed page text
  could not verify were left out (the view solve's solver, the shifts' range of the scan's test).

## Deviations from the plan

- **Two stops, both ruled.** Phase 13 (no host maps: "Build host maps", box 14 h) and Phase 20 (the control's S1
  38.3 % dense and 27.8 % neigh on seed 1: "entirely acceptable"; the 10 % stop waived; the fault diagnosed). Both
  rulings are recorded in the plan (decision 16's row; Progress).
- **Time boxes.** Phase 20 passed its 6 h box (13 h 13 min); by the ruling of 2026-12-04 a reached box is not a stop.
  Phases 21 to 24 stayed inside theirs.
- **L2 at 3 x 10 was not run:** `run_parts`' memory guard predicted 2.55e11 B. It was judged at 1 x 10 only.
- **The full band takes orders 0 to 23,** not the plan's 16: the order follows the band (SIMPLE's `harmonic_order`).
- **F3 removed by reversing the phase's edits** and F0's device form the same way; in both the tree returned to the
  phase's start (Phase 23 checked every file's content hash against the driver's record).
- **The final tree's common gate** ran in Phase 24 on the code of Phase 22, byte for byte (Phases 22 and 23 ended
  with their code removed).

## Evidence against the baseline

- **Contract 7** (`refine=none` digests): the chain's and `match`'s digests equal Phase 10's at every phase's end;
  Phase 24: `phase24/p24_chain.log`, `p24_match_digests.log`.
- **Contract 3:** no calibration moved in any phase. **Contract 1:** no library file changed. **No kernel source**
  changed.
- **Builds and gates (Phase 24, final tree):** Release and Debug from scratch with `MLXF_WERROR=ON`, no warning, the
  fast gate 15 of 15 in both (`p24_build_{release,debug}.log`); off-state passed (`p24_offstate.log`);
  `check_tree` passed; the release gate (`p24_release_gate.log`: Debug and Release of the export, its fast gate,
  `check_install.sh --require-gpu`, `check_embed.sh`, the off-state check). One GPU device opened.
- **Counts (Phase 24 against Phase 10):** `pftc_shsrch_grad` 139 → 196, `pftc_shsrch_grad_device` 252 → 256,
  `polarft_objfun` 177 → 207, `eul_prob_tab` 111 → 396, `polar_shiftmap` 834 → 1,059, `seam` 200 → 202,
  `unit_fft` 256 → 264, `oracle_polar` 46 → 49, the accuracy sub-suite 48 → 72; `unit_kernels` 6,999 → 7,605.
  `registry` varies with the allocator, as before (`phase24/counts_all/`).
- **The map path** (`match`, bench size, 3 x 10, `refine=map`, *measured*): 1,466 maps and 119 searches a particle;
  44.07 scans a search on the workflow's synthetic particles (95 % inside the solver), 4.8 on the judged set's noisy
  projections (SIMPLE's simulated run: 5.1).
- **Decision 15's table** (seconds a pass): L0 25.19 and 25.51; L1 24.75 (stages: fill 0.59 → 0.05, screen 13.7 to
  14.0, refine 10.9); L2 at 1 x 10 274.8 against L1's 58.0 and 58.5. Rule T: L1 1.024, L2 0.21; no layout passes.
- **Unit costs** (host thread-seconds at 10 threads / GPU): a scan at the origin 1.10e-5 / 1.3e-7 a pair; a scan at a
  shift 9.07e-5 / none; a window map at the screen band 2.35e4 / 5.93e4 maps a second; a search's solve 5.55e-3 / none
  (the device refuses `minimize_in_cell`).
- **The judged set and the frozen bars** (decision 19, `JUDGED_BARS`, *derived*, frozen in Phase 20):

  | Case | S1 | S2 (px) | S3 | S4 |
  | --- | --- | --- | --- | --- |
  | dense | 0.80650 | 0.62648 | 0.87317 | 0.0046667 |
  | neigh | 0.56217 | 0.46346 | 0.64750 | 0.0036667 |

- **The forms** (noisy, *measured*):

  | Form | Result | Where it failed or what it costs |
  | --- | --- | --- |
  | F0, the origin from the row | kept, host | S1 to S4 equal the control's on all 24,000 searches; one scan fewer a search (3.6 to 4.0 against 4.6 to 5.0), 0.92 to 0.95 of the thread-seconds; device form 1.018 times its host form: deleted |
  | F1, the map's own step | removed | seed 1: S2 0.6302 px dense (bar 0.6265), 0.5816 neigh (0.4635), S4 0.60 % and 1.10 %; 0.61 to 0.66 of the control's cost |
  | F2, the stencil | not built | the model put its device figure at 8.0e-4 s a search, above the control's host 5.45e-4 |
  | F3, the local map | removed | seeds 2 and 3 dense: S2 0.6679 px (bar 0.6265); better than the control on neigh; about 7 times the control's host cost |

- **The records' list** `scratch/keep/records/SHA256SUMS_all.txt` (2,360 files, the executables included), its own
  SHA-256 `bea390538031e906eb272ee479e9a5c246dba6db52f4a0cb84ce6cd2bfd89b70`.
- **The executables:** Part B's base `keep/exe/mlxf_test_exec_partb_base_release` (`bf6a589c...`), Phase 13's,
  Phase 23's (`5e4b40b0...`) and the end's `mlxf_test_exec_phase24_release`
  (`f1c2f95e324d0a10b7452b8a40a665d5ce079504aad875e6c91e3bbe1da562cf`).

## What is left open

- **The double-precision temperatures** reach the maps rounded to single precision, where SIMPLE keeps double
  (Phase 13). The device path shares it; changing it would move results the frozen caps judge.
- **Seed 1's miss** in the control is four to five times seeds 2 and 3; its cause was not looked into (Phase 20).
- **The judged set is synthetic.** A pass on it is a screen, not a verdict (decision 20): the verdict is SIMPLE's
  read on real data.
- **The PorF record** that decision 14's counts come from is still unvalidated (Phase 10).
- **`hybrid_cycle` fails 1 of 48 at `device=cpu`** at the base already (Phase 10's reading); unchanged.

**Reserved for the maintainer** (section 6), laid out for his read:

1. *Whether a form is offered to SIMPLE.* Only F0 passed. It is a free saving on the host: one scan of about five in
   every search, every decision unchanged on the judged set. See "For SIMPLE" below.
2. *Whether a form slower than the control on the host is worth a second path there.* None is left: F3 (the one
   that was slower on the host, about 7 times) failed the bars; F2 was not built because its device figure was above
   the control's host figure.
3. *Rank 5c's records.* Nothing of Parts B and C touches a CUDA source or a device form kept in the tree: the map
   path's GPU work is the existing rows (L1) and the existing map graphs (L2, `map_device`). Its dated records stay;
   a Blackwell session would start from the commit holding this result, with nothing new to validate there.
4. *The PCG accumulation's device form.* Not touched by Parts B and C (Part A took the host form only).

## For SIMPLE

**F0, the origin's best read from the row** (the one form that passed):
- *The form in words.* The block score keeps, beside each pair's drawn rotation, the pair's least distance over the
  rotations. `minimize_in_cell` reads that value as the score at the origin, in place of its last all-rotation scan,
  to decide `l_cont_refined` and the row's update.
- *The SIMPLE routines it maps to,* read at `ffe9b60a9`: `score_block_posterior` (`simple_polarft_block.f90`, the
  minimum beside the draw), `finish_particle_map` (`simple_eul_prob_tab.f90`, handing it on) and `minimize_in_cell`
  (`simple_pftc_shsrch_grad.f90`, the scan it replaces). The map path's prior weight is 0, so the scan at the origin
  is the dense row's score at every rotation.
- *S1 to S4 beside the control's:* identical on every search of three seeds, two cases, noisy and noise-free.
- *Seconds and scans a search:* host 3.61 to 3.96 scans and 0.92 to 0.95 of the control's thread-seconds on the
  judged set; 43.07 against 44.07 scans in the workflow. On the GPU route the minimum can be reduced in the block's
  graph exactly (1.94e-7 of the row at most), but the pass is the host's maps and searches, and the gain was 1.018.
- *What is not known:* its effect in SIMPLE, with L-BFGS-B behind `minimize_in_cell`, on real data; SIMPLE's cost of
  keeping the minimum in its block kernel.

**Findings for SIMPLE:**
- *The alternation's miss.* SIMPLE's alternating search, as the toy mirrors it, stops at a coordinate-wise optimum
  one rotation step from the cell's best in 28 to 38 % of searches on seed 1 (6.8 to 9.3 % on seeds 2 and 3), at a
  cost that leaves the decisions unchanged (they differ from the oracle's in at most 0.3 %).
- *The scan at the origin* is the dense row the fill already holds (prior weight 0): the origin of F0.
- *The fill's refinement was in no workflow* of the toys before Phase 13; it now is (`refine=map`).

**Proposed lines for the crossings ledger** (decision 24):
- C, closed by `mlxf_fill_a` (Part A, Phase 4): the toys caught up with SIMPLE `ffe9b60a9`.
- B, closed by `mlxf_fill_bc` (Phase 13): the table fill's map path and refinement were in no workflow of the toys;
  now `match` and the chain run them under `refine=map`.
- B, to SIMPLE: the scan at the origin in `minimize_in_cell` repeats the dense row's score (prior weight 0 on the map
  path); and the alternation's miss above.
- A request to SIMPLE: a record of a real run with the new lines, its build's commit and its machine.
- A (lift) for F0: the row's minimum beside the draw, read in place of the scan at the origin.

SIMPLE's verification is a SIMPLE plan's: F0 beside L-BFGS-B behind `minimize_in_cell`, an A/B on PorF reading the
fill's refinement thread-seconds, the resolution, the orientation overlap and the scores, as its `lm` report did.
Until that read every gain is the toy's and unmeasured in SIMPLE.

## Text for the controller

**The roadmap's row:**

> Toy fill catch-up, Parts B and C (`mlxf_fill_bc`, 2026-12-04 to 05, M5 Ultra): delivered. The toys run SIMPLE's
> table fill with its map path (screen pool, cutoff, `nbest`, `minimize_in_cell`, `insert_pose_loss`) on both
> routes, with host shift maps in SIMPLE's form; `match` and the chain take `refine=none|map|map_device`. No layout
> passes rule T (the GPU gains 2 %). Of the shift-search forms only F0 (the origin's best from the row) passed,
> host-only; F1 and F3 failed the frozen bars, F2 was not selected, F0's device form was below 1.30. Next: SIMPLE's
> read of F0 on real data, if offered.

**The history's entry** (`doc/history/2026-12.md`, newest first):

> 2026-12-05. Run `mlxf_fill_bc` (Parts B and C of the toy fill catch-up) delivered on the M5 Ultra, base `db9466a`,
> SIMPLE read at `ffe9b60a9`. Added: the search object's alternating search and `minimize_in_cell` with the scan at
> a shift; the driver's map path; host shift maps (`mlxf_toy_polarft_shiftmap_host`); the workflow key `refine=`
> and `cell=`; the oracle of a cell and the judged sub-suite `pftc_shsrch_grad_judged`. Stops and rulings: Phase 13
> ("Build host maps"), Phase 20 (the control's S1 above 10 %: "entirely acceptable"; the fault, a write into rows
> handed over, fixed with a test). Negative results: no layout passes rule T (L1 1.024, L2 0.21); F1 and F3 fail the
> bars of decision 19; F0's device form 1.018. Kept: F0, host. No calibration moved; Debug and Release clean, fast
> gate 15/15, contract 7's digests Phase 10's, the release gate.

**The crossings ledger:** the lines under "For SIMPLE" above.

## Proposals (skills and CLAUDE.md, not edited)

- `mlxf-agent-runs` could say that a phase which may remove what it builds should save the phase-start text of
  every file it touches before its first edit: Phases 22 and 23 reconstructed it from the session's edits and
  checked it against the driver's hashes.
- `mlxf-modern-fortran`'s testing reference could note that a hand build tree's fresh test executable is
  `<tree>/test/mlxf_test_exec` until the install copies it to `<tree>/bin`.

## The commit message

```
Toy fill as SIMPLE runs it, and its shift searches (Parts B and C, SIMPLE ffe9b60a9)

The toy table fill follows SIMPLE's map path after the dense rows: each particle's screen pool (screen_pool_size,
SCREEN_QUANTILE), its shift maps, the running width cutoff, nbest, the searches in their cells and the row's update
with insert_pose_loss (eul_prob_tab: set_iteration_model, set_map_path, the deferred screen_batch and refine_batch,
get_row, batch_screen, map_path_profile). The search object takes SIMPLE's new_alternating, the alternating
minimize, minimize_in_cell and its scan profile; the calculator scores every rotation at a shift. The shift maps
get a host route in SIMPLE's form (construction, mode and width under the team, FFTW's batched 2D transform), held
to the device's maps and to the team of one. The workflows match and hybrid take refine=none|map|map_device;
match takes cell=control|origin under refine=map.

The search in a cell is judged against a double-precision oracle of its whole cell (mlxf_oracle_polar_objfun) on a
judged set of 24,000 searches (named-only sub-suite pftc_shsrch_grad_judged). Of the forms tried, the origin's
best read from the row's least distance (cell=origin, host fill) keeps every decision with one scan fewer a search;
the map's own step and a local map about the cell failed and are not in the tree, and the origin's form on the
device's rows gained 1.018 times and is not kept. The deferred screen and refinement refuse after the rows were
handed over (a fault the judged set found). Pages 6, 13 and 14, the toy and test-environment policies and the
workflows how-to take the code as it is. No library file, kernel source or calibration changed.

New:
  src/test/toys/polar/mlxf_toy_polarft_shiftmap_host.f90
  src/test/toys/polar/mlxf_polar_judged_fixture.f90
  doc/implementation_notes/completed/mlxf_toy_fill_catchup_report.md
Deleted: none.
```
