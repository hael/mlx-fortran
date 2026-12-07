# The device's Fourier-Bessel maps removed: report

Run `mlxf_map_device_removal`, 2026-12-06, 16:20 to 22:27 EST, on the M5 Ultra, from commit `9e01126` ("A source
that moves: the library names its commit at every build, and a parent refreshes it at every build (rank 2v)").
The plan is `doc/implementation_notes/completed/mlxf_map_device_removal.md`; its Progress section holds every number
with its log. Nothing is committed: the change is the working tree against `9e01126`. Every time here is the M5
Ultra's alone.

## The result, first

The device's Fourier-Bessel shift maps are out of the toys, with everything only they used, and nothing that
stays moved.

- **What went:** the form `fb` on an MLX-backend calculator (the map's graph, its reductions with three compiled
  callbacks, its types and components), the key `refine=map_device`, `bench_polar_table suite=shiftmap`, the
  device arm of `suite=maps` under `fb`, the toy table's stage of candidate maps, the particle tile (`ptcl_tile`,
  `ptiles=`), the card session's steps that timed these maps, and the tests that only they ran. 2,083 lines
  removed and 311 added in 23 files of `src` and `scripts` (*exact*, `git diff --numstat`); one file deleted
  (`src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90`), none added but this report.
- **What a device calculator does now:** it makes the rows of shifted particles, and `new_shiftmap` in any other
  form is refused with a message that names `set_shiftmap_form`. Nothing falls back to another form.
- **What did not move:** the eighteen digest lines of contract 3 (the workflow `match` on L0, L1, L3 and L4, on the
  window and the disk; the maps' benchmark for the host's maps and for the rows on both devices) are the base's,
  line for line, after every phase: ten recordings after Phase 0's two, all equal. The off-state tables are
  byte for byte the executable's. Every suite that stays passes on both devices.
- **The gate is shorter:** `unit_kernels_table`, which is the gate's length, fell from 46.2 to 35.0 s in
  Release and from 65.1 to 53.1 s in Debug (budgets 60 and 90).

| `match`, `size=bench`, the window, 3 processes of 10 threads, seconds a pass (*measured*) | On the base | At the end | End over base |
| --- | --- | --- | --- |
| L1, `refine=map`: rows on the device, SIMPLE's maps and searches on the host | 24.86 (25.03, 24.70) | 24.68 (24.67, 24.68) | 0.993 |
| L3, `refine=map_rows`: the screen as rows of shifted particles | 14.07 (14.06, 14.07) | 14.05 (14.10, 13.99) | 0.999 |
| L4, `refine=joint_rows`: the window's searches as patches too | 9.29 (9.25, 9.33) | 9.26 (9.25, 9.28) | 0.997 |

A removal should move no time, and it moved none beyond the arms' own spread (decision 13's limit is 10 %).

## What changed, phase by phase

The diffs are `/Users/hael/agent_runs/mlxf_map_device_removal/review/phase_N.diff`.

- **Phase 0** (`phase_0.diff`): the plan only (the status and Base lines, the ruling's note, Progress). The base
  was measured: both builds clean, the gates, the counts on both devices, the digests twice, the bracket, and
  the inventory checked line by line.
- **Phase 1** (`phase_1.diff`): the callers. `refine=map_device` out of `scripts/run_workflow.sh` and the
  workflow benchmark; `suite=shiftmap`, the device arm of `suite=maps` under `fb` and `ptiles=` out of
  `mlxf_bench_polar_table.f90` (3,251 to 2,856 lines); the card session's `maps` steps and sixteen estimate rows.
- **Phase 2** (`phase_2.diff`): the tests. The device calls of twelve Fourier-Bessel tests, two device-only tests,
  the accuracy suite's device arm, the map path's layout 2, the stage's tests; the checks of code that stays
  pointed at the rows.
- **Phase 3** (`phase_3.diff`): the code. The toy table's stage of candidate maps and `host_maps`; the
  workspace's Fourier-Bessel bodies and the reductions' file; the types and components; the glue's two inquiries
  and their stubs; `ptcl_tile`; `shiftmap_term_counts`; the refusal of decision 3 with its test; the ledgers and
  the code map.
- **Phase 4** (`phase_4.diff`): pages 05, 06, 10, 11 and 13 and the algorithms' README, the two how-tos, the
  roadmap's row, the notes' index, this report; the bracket again and the release gates.

## What went, by file

| File | Lines on the base | Lines now | Removed, added |
| --- | --- | --- | --- |
| `src/test/bench/mlxf_bench_polar_table.f90` | 3,251 | 2,856 | 431, 36 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftmap.f90` | 547 | 191 | 386, 30 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90` | 330 | deleted | 330, 0 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90` | 1,393 | 1,187 | 268, 62 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90` | 1,920 | 1,793 | 206, 79 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90` | 778 | 668 | 122, 12 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab_tester.f90` | 973 | 874 | 113, 14 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_mlx.f90` | 165 | 129 | 36, 0 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90` | 1,243 | 1,225 | 32, 14 |
| `scripts/toy_mirror.txt` | 668 | 650 | 26, 8 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap.f90` | 470 | 453 | 24, 7 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | 1,140 | 1,125 | 18, 3 |
| `src/test/bench/mlxf_bench_workflow.f90` | 1,547 | 1,542 | 16, 11 |
| `scripts/cuda_session_estimates.tsv` | 173 | 157 | 16, 0 |
| `scripts/cuda_session.sh` | 694 | 686 | 16, 8 |
| `src/test/framework/mlxf_test_defs.f90` | 2,007 | 2,005 | 11, 9 |
| `src/test/bench/mlxf_bench_workflow_match.f90` | 1,289 | 1,286 | 11, 8 |
| `src/test/toys/polar/mlxf_toy_polarft_host_tester.f90` | 323 | 317 | 10, 4 |
| `scripts/run_workflow.sh` | 274 | 272 | 6, 4 |
| `src/test/toys/mlxf_toy_hybrid_cycle.f90` | 707 | 706 | 2, 1 |
| `src/test/toys/polar/mlxf_toy_polarft_core.f90` | 435 | 434 | 1, 0 |
| `src/test/toys/polar/mlxf_polar_judged_fixture.f90` | 747 | 747 | 1, 1 |
| `scripts/toy_seam.txt` | 69 | 68 | 1, 0 |
| **23 files** | | | **2,083, 311** |

`src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90` is deleted; its one procedure that stays,
`map_clock`, moved text for text into `mlxf_toy_polarft_workspace_shiftmap.f90`. The library (`src/core`,
`src/defs`), the oracles and every kernel source are untouched. No key, toy, oracle, fixture module, tester file
or rule of `scripts/check_rules.py` was added; the two ledgers shrank (`toy_mirror.txt` 668 to 650 lines,
`toy_seam.txt` 69 to 68).

## Contract 4: each removed test, its subject, what covers it now

The list was written into the plan's Progress before the first test went (Phase 2). The counts are each test's own
assertions on one device (*measured* by an instrumented scratch copy before and after).

| Suite and test | What it checked | What covers the subject now |
| --- | --- | --- |
| `polar_shiftmap`: the device calls of `test_maps_against_oracle` (12 and 10), `test_zero_radius` (5), `test_folding` (9), `test_nyquist` (5), `test_broadband_maps` (18), `test_evidence_width` (25), `test_requested_outputs` (30), `test_width_cutoff` (26), `test_map_repreparation` (26), `test_mode_ties` (5), `test_seeded_widths` (15) | the device graph's Fourier-Bessel maps against the direct residual: cells, modes, widths, evidence, ties, outputs | the subject went. The same twelve calls stay on the host route, where SIMPLE's maps keep every check (197 assertions with `test_host_team`) |
| `polar_shiftmap`: `test_candidates_and_tiles` (8) | the graph's gather of candidate lists and its particle tile | the subject went. The rows' lists and tiles: `test_rows_tiles`; a reference listed twice: `test_rows_refusals`; the host's bits across teams: `test_host_team` |
| `polar_shiftmap`: `test_host_against_device` (14) | the two Fourier-Bessel forms against each other | one of the two went. The host route against the residual: its own tests; the rows against the host's maps and the residual: `test_rows_form` |
| `polar_shiftmap`: `test_refusals_rebuild` | the refusals of `check_map_spec` and `check_map_block`, a refused preparation, the rebuild after the references change | **code that stays: pointed at the rows** on both devices, its fourteen assertions kept; the last reads every row against the direct residual at the row's own point, under the same cap, and fails under a planted violation |
| `polar_shiftmap`: `test_lifecycle` | 100 cycles of a calculator with SIMPLE's two coarse maps return the live count and the active memory | **code that stays: pointed at the rows** on both devices, the same three assertions and the cycle's two |
| `polar_shiftmap`: the last block of `test_rows_refusals` (3) | a device calculator made again gives Fourier-Bessel maps | **became decision 3's test:** such a calculator refuses the map by name, makes none in another form, makes the rows once their form is set, and refuses again when the form is set back (6 assertions; fails under a planted violation) |
| `polar_shiftmap_accuracy`: the device arm (24) | the graph's maps on the two production grids | the subject went. The host route's arm stays; the rows on the production grids: `test_rows_form`, grids 1 to 3 |
| `eul_prob_tab`: `test_map_path` layout 2 (57 over three seeds) | SIMPLE's map path replayed on the device's Fourier-Bessel maps | layout L2 went. Layouts 0, 1, 3 and 4 keep every assertion |
| `eul_prob_tab`: `test_coarse_maps` (11 a tail) and two assertions of `test_refusals` | the toy table's stage of candidate maps | the stage went (decision 4). SIMPLE's rule of the two maps: the shift maps' cycle on the rows and every layout of `test_map_path` |
| `seam`: the first half of `test_polarft_maps` (3) | 100 cycles of the Fourier-Bessel arrays leave no handle | the subject went. The test's 100 cycles under the rows, with the same three assertions, are the whole test |
| `polarft_host`: one assertion of `test_refusals` | the stage of candidate maps refused on the host backend | the stage went. The host fill's map path: `test_map_path` layout 0 |

At `device=all` the five suites count 773 (`polar_shiftmap`, from 1,179: 767 after the removals and six of
decision 3's test), 126 (accuracy, from 174), 477
(`eul_prob_tab`, from 630), 212 (`seam`, from 218) and 64 (`polarft_host`, from 65); every other suite counts
what it counted on the base (`registry` aside, whose count follows the allocator on the base too).

## What a visit to the card must check again

`scripts/cuda_session.sh` and `scripts/cuda_session_estimates.tsv` changed in what times the device's maps and in
nothing else (decision 11):

1. E3 has no `maps` series any more (`maps at <n> parts, MPS off/on`), nor its tables `E3/maps_mps_*.tsv`;
   `scripts/cuda_session_tables.py` reads whatever series exist. E3's best part count still comes from
   `time_mps_off.tsv`.
2. E4 no longer times `suite=maps` on the GPU or, with `cpu_device=yes`, on the CPU device.
3. The estimates lost sixteen rows: 569.5 s of E3, and of E4 82.9 s on the GPU and 2,745.0 s on the CPU device
   (*read* from the removed rows). A printed plan and a `budget=` are shorter by these.
4. Nothing times the device's shift maps on the card now. A step for the rows (`suite=maps device=gpu form=rows`,
   with `pool=`) and its estimate are the Blackwell plan's to add.
5. `--grid` is still asked for by E3's and E4's guards, and no step reads the grid file. The guards were left so
   that a visit's command line and the steps that stay do not change; the rows' step will read it again, or the
   guard goes with that edit.
6. For a visit's notes: `suite=shiftmap` and `ptiles=` are refused; `suite=maps device=gpu` without `form=` makes
   the rows; `form=fb` runs with `device=host` only; `refine=map_device` is refused as an unknown value.

## Decisions taken under delegation

Each is in the plan's Progress entry of its phase, under "Decisions taken under delegation", with its reason. The
ones that shape the result:

| Phase | Decision |
| --- | --- |
| 0 | Contract 3 says `size=small`; the benchmark refuses a map path there. `refine=none` is recorded at both sizes and the map paths at `size=bench`, as the joint search did. |
| 0 | `match` prints no digest; its two digests come from the earlier runs' probe in a scratch copy, never in the repository. |
| 0 | The maps' benchmark is recorded on the first of eight parts; the counts leave out the ring and the two judged sub-suites. |
| 1 | Five fields of the benchmark's `bench_map` that only the removed suite read went with it; `write_maps_row` writes 0 in the `ptcl_tile` column, which keeps its place. |
| 1 | The card session's guards and `--grid` were left as they were. |
| 2 | The twelve Fourier-Bessel tests' device calls and `test_candidates_and_tiles` go and are not pointed at the rows: their subject was the Fourier-Bessel map itself. The rebuild's last assertion reads the rows at their own points. |
| 3 | `l_dense` went with `set_fill_stages` (nothing else could set it); the workspace's `form` went as a fourteenth component; `pftc_maps` stays, now always the searches' host calculator. |
| 3 | The refusal sits with the other refusals of a preparation, after the map's earlier state is dropped. `check_map_spec` now refuses every form but the rows, where it refused an unknown form. |
| 3 | The phase was closed twice: a read-only review found three stale comments and a weak spot in the new test; they were fixed and the gate, the counts and the digests were made again on the final tree. |
| 4 | The bracket ran on the Release executable kept at the end of Phase 3, while the pages were edited as text; the Release build of the final tree is the same file, byte for byte (the phase changes documents only). Pages 05 and the algorithms' README each got one sentence or row saying the graph was measured and removed, since neither named it before. |

## Deviations from the plan

1. **The map paths' digests are at `size=bench`,** not `size=small` (Phase 0): the plan's sentence asks for what
   the keys refuse.
2. **The rulings file says the base commit touches no file of the plan's table; it touches four** (the ABI
   probe's lines of `test/CMakeLists.txt` and three documents of Phase 4), none in a line the plan names. The
   plan's Base line says so.
3. **Thirteen components were counted by the inventory's check, and fourteen went** (the workspace's `form`); no
   slot of `fill_seconds` was left without a writer, so it keeps its shape (decision 4 expected one to go).
4. **`check_map_block` lost one refusal** ("a tile holds at least one particle") with the field it read
   (decision 6); the inventory had not named it, and no test asserted it.
5. **Decision 14's proof is the compiler's only in part.** gfortran names no unused module procedure, import,
   constant or component in these files. What it could not name was found by a count of each file's own names
   (`records/scripts/unused_names.py`) and proved by building after the deletion.
6. **Phase 0 passed its one-hour box by nine minutes** before the ruling that waived the boxes arrived; no later
   phase reached its box.
7. **A subagent read one name in `~/src/SIMPLE`** (Phase 3, to check the mirror ledger's citation of SIMPLE's
   `finish_particle_map`), though this run's instructions say SIMPLE is not read. Nothing there was written or
   built, and nothing here depends on it.
8. **`test/CMakeLists.txt` is unchanged:** the budget of entries is 15 as before, and the budgets of seconds
   stand though the gate is ten seconds shorter (contract 6 keeps them).

## The evidence against the base

| What | On the base (Phase 0) | At the end | Where |
| --- | --- | --- | --- |
| Builds, Debug and Release, warnings as errors | no warning | no warning, after every step | `records/phase*/` build logs |
| Static gate | passed | passed | each phase's `gate.log` |
| Common gate, Release (budget 60 s) | 46.16 s | 35.02 s (34.2 at the end of Phase 3) | `ctest_fast_release.log` |
| Common gate, Debug (budget 90 s) | 65.07 s | 53.12 s (51.9 at the end of Phase 3) | `ctest_fast_debug.log` |
| Contract 3's digests, 18 lines | recorded twice, equal | equal to the base's in every recording of Phases 1 to 4 | `records/phase*/digests/digests_r{1,2}.txt` |
| Counts, `unit_kernels` at `device=all` | 8,012 | 7,446: the base's less 572 named in Phase 2, plus 6 of decision 3's test | `counts_table_all_r1.tsv` |
| Off-state check | (not run on the base) | passed: 135, 402 and 810 table lines byte for byte | `records/phase3/offstate.log`, the release gate |
| Decision 13's bracket | 24.86, 14.07, 9.29 s | 24.68, 14.05, 9.26 s: 0.993, 0.999 and 0.997 of the base | `records/phase0/bracket`, `records/phase4/bracket` |
| Release gates | | `check_embed`, `check_install --require-gpu` and `release_gate --allow-dirty` passed (the last in 208 s: the exported tree from scratch in Debug and Release, its gate, consumer, embed, fetched and off-state checks) | `records/phase4/` |
| The removed names in `src`, `scripts`, `test` | | none but the `ptcl_tile` column's name, the host route's own `harmonic_order` and SIMPLE's `finish_particle_map` in the ledger | `records/phase3/names_left.txt` |

Two planted violations, each in a scratch copy, show that the checks pointed at what stays can fail: the rebuilt
rows compared with the old references' residual (Phase 2), and decision 3's refusal taken out (Phase 3).

## What is left open, for the maintainer

1. **The read of the diff and the commit.** The plan stays under `planned/` for the controller to move.
2. **`pftc_maps` in the toy table** is now always the searches' host calculator: an alias that a later clean-up
   could fold into `pftc_srch`.
3. **The card session's `--grid`** is asked for and unread until the Blackwell plan adds a step for the rows.
4. **`suite=maps` still accepts `revision=`,** which only the removed table read.
5. **Unused names that were unused on the base** and are not this plan's: the imports `PH_KFROM`
   (`mlxf_toy_polarft_host_tester.f90`) and `PH_NREFS` (`mlxf_toy_seam_tester.f90`); the constants
   `CARTFT_BOUND_REJECTED`, `CARTFT_ITERATION_LIMIT`, `CARTFT_NO_RELIABLE_UPDATE` and `PH_NSTATES` of
   `mlxf_test_defs.f90`.
6. **The judged sub-suites were not run** (two hours each, outside the gate). Phase 3 changed one line of the
   judged fixture (`set_map_path` without `host_maps=.true.`, which is what the call did); the map path's digests
   on both grids cover the same fill.

## Proposals for the skills and the instructions (not applied)

- `mlxf-modern-fortran`, "Warnings": say that gfortran names no unused private module procedure, constant or
  component either (the skill says so of imports only), and point to a count of a file's own names before a
  removal is called complete.
- `how2write_agent_plans.md`: a contract that names a command line should be run once when the plan is written
  (contract 3's `size=small` was refused by the key it named).
- A phase's closing of a removal costs forty minutes of digests here; a plan can say which phases may share one.

## Text for the controller's records

**For `doc/history/2026-12.md`:**

> **2026-12-06: the device's Fourier-Bessel maps removed (rank 2s, run `mlxf_map_device_removal`).** On the M5,
> unattended, from `9e01126`, Phases 0 to 4, no stop, the time boxes waived. `refine=map_device`,
> `bench_polar_table suite=shiftmap`, the device arm of `suite=maps` under `fb`, the toy table's stage of
> candidate maps, the particle tile and the card session's `maps` steps are gone with their tests: 2,083 lines
> removed and 311 added in `src` and `scripts`, `mlxf_toy_polarft_workspace_mapreduce.f90` deleted. A device
> calculator makes the rows of shifted particles and refuses any other form by name. The eighteen digest lines of
> L0, L1, L3 and L4 and of the maps' benchmark equal the base's after every phase; the gate fell from 46 to 35 s
> (Release); the bracket of L1, L3 and L4 moved by 0.7 % at most, downward. Checks of code that stays (the maps' refusals, their
> rebuild, their lifetime) run on the rows. Report: `completed/mlxf_map_device_removal_report.md`.

**For the crossings note:** nothing crosses. SIMPLE has no device form of the maps to remove; the integration's
plan takes the rows of shifted particles as the device's screen, as the joint search's report says.

**Commit message:**

```
The device's Fourier-Bessel maps removed: refine=map_device, suite=shiftmap, the stage of candidate maps (rank 2s)

Run mlxf_map_device_removal on the M5 Ultra, from 9e01126, on the maintainer's ruling "map_device: Remove it now".

The form fb on an MLX-backend toy calculator is gone with what only it used: the map's graph and its reductions,
the key refine=map_device, bench_polar_table suite=shiftmap and the device arm of suite=maps under fb, the toy
table's stage of candidate maps and host_maps, the particle tile, the card session's maps steps, and their tests.
A device calculator makes the rows of shifted particles and refuses any other form by name (set_shiftmap_form).
The host route's maps, the rows and the patch are unchanged: the digests of match on L0, L1, L3 and L4 and of the
maps' benchmark equal the base's after every phase. Checks of code that stays run on the rows.

Deleted: src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90
New: doc/implementation_notes/completed/mlxf_map_device_removal_report.md
```

## The records

Under `/Users/hael/agent_runs/mlxf_map_device_removal/scratch/keep/records`; each phase's files are listed with
their SHA-256 in the phase's sums file, whose own SHA-256 is:

| File | What it lists | SHA-256 |
| --- | --- | --- |
| `phase0/SHA256SUMS_phase0.txt` (455 files) | the base: builds, gate, counts, digests twice, the bracket, the scripts and inputs | `cb53373ea79b87f2ef81f7bda23afefc59b644d7bb4e4049444c6b450c4c9557` |
| `phase1/SHA256SUMS_phase1.txt` (254) | the callers out: builds, gate, counts, digests, the keys' refusals, the maps' row column for column | `0bba39ba3b0458111842948492cc75ff39253db7a6b9cd2c8c3b206e8e9337a2` |
| `phase2/SHA256SUMS_phase2.txt` (277) | the tests: builds, gate, counts, digests, the per-test counts before and after, the plant | `5b401e5b590e841102069eda4de9a01400e92bc1df8ef0862da2e767db1cb866` |
| `phase3/SHA256SUMS_phase3.txt` (505) | the code: the four steps' builds, both closings (`phase3/`, `phase3_final/`), the off-state check, the names left, the plant | `20a148b2106a6e025a9670852cb6e1e95bd1259f5c0511ae217674945c2dc9b7` |
| `phase4/SHA256SUMS_phase4.txt` (474) | the end: the bracket, builds, gate, counts, digests, the off-state check, the release gates | `149e2086ece413629f925baa62b6007d9526b83b41df219d66b10982b7d3813b` |

The executables, under `scratch/keep/exe`: `mlxf_test_exec_phase0_release` (the base,
`7e51fc99e396ca04c0783a633fd56633bf1e1bf098282854d9e130fcb396de73`), `mlxf_test_exec_phase3_release`
(`3207af65cd020d69213cedcab2680574f398e9cc696cc215b5c1aeddadcbe7e9`) and `mlxf_test_exec_phase4_release`
(`3207af65cd020d69213cedcab2680574f398e9cc696cc215b5c1aeddadcbe7e9, the same file: Phase 4 changed documents
only`). The scripts that made the records are in `records/scripts/`, the maps' benchmark inputs in
`records/inputs/`.
