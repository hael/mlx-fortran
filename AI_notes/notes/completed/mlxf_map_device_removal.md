# The device's Fourier-Bessel maps removed: `refine=map_device` and what only it runs (run `mlxf_map_device_removal`, M5 Ultra)

Status, 2026-12-07: closed and moved to `completed/`. The run ended on 2026-12-06 (Phases 0 to 4, no stop), was
read by the controller and applied on `d334d1f` (`AI_notes/history/2026-12.md`); the maintainer committed it as
`46d2279` on 2026-12-07, and the hosted CI passed on that commit (ten jobs of ten). Report:
[`mlxf_map_device_removal_report.md`](mlxf_map_device_removal_report.md).
Drafted on the maintainer's ruling at the read of the joint search (the roadmap's decision 23, item 3:
"map_device: Remove it now"; the joint search's decision 19 names a run of its own).
Decisions 1 and 2 are that ruling; decisions 3 to 14 were ruled on 2026-12-06 ("Launch it") and stand as written
in section 3.
Base: `9e01126` on `main` ("A source that moves: the library names its commit at every build, and a parent
refreshes it at every build (rank 2v)"), written here at the launch. Its parent `b449d00` ("Joint search on the
device: the screen as rows of shifted particles, the window's searches as patches of shifted references (rank
2r)") holds run `mlxf_joint_search`'s result and this plan; `9e01126` changes no toy, test or benchmark source
(of this plan's table it touches the ABI probe's lines of `test/CMakeLists.txt`, `how2use_from_simple.md`, the
roadmap and the notes' index, none of them in a line this plan names; Phase 0's entry has the list).
Neither commit is pushed, so the subject lines are the lasting names. The line numbers below are the working
tree's of 2026-12-06 on `6db1f8a`; Phase 0's Progress entry gives this base's where they differ.
Supersedes: none. Depends on: rank 2r's result committed (validated: yes, rebuilt at the read: Debug and Release
without a warning, the static gate, the common gate).
Integration owner: the toy `polarft_calc` and its device workspace (`src/test/toys/polar`), the toy table's map
path (`mlxf_toy_eul_prob_tab.f90`) and the workflow `match`. Queue: nothing else edits these files; rank 4 (the
integration in SIMPLE) does not wait for this run.

## 1. Why

The toys hold three ways to screen a particle's pool with shift maps, and the joint search left one of them
without a use:

| Layout | Key | The screen | Window, s | Disk, s |
| --- | --- | --- | --- | --- |
| L1 | `refine=map` | SIMPLE's Fourier-Bessel maps on the host route: the reference | 24.7 | 22.7 |
| L2 | `refine=map_device` | the same maps as an MLX graph on the device | to go | to go |
| L3 | `refine=map_rows` | rows of shifted particles on the device | 13.9 | 8.4 |
| L4 | `refine=joint_rows` | the rows, and the window's searches as patches | 9.2 | 8.4 |

(The seconds are the run's record of a pass at three parts of ten threads, *measured* on the M5 Ultra.) The
device's Fourier-Bessel maps are neither the reference (that is the host route's copy of SIMPLE's maps) nor the
device form that goes to SIMPLE (that is the rows). They cost about 1,600 lines of toy and test code, three
compiled callbacks, a benchmark suite, two steps of the card session and their share of the gate
(`unit_kernels_table`). The maintainer ruled them out at the read.

They are not a file. They are the form `fb` on an MLX-backend calculator, entered through the same procedures
as the rows (`prepare_maps`, `score_maps`), and the toy table reaches them two ways: as the default of
`set_map_path` on an MLX fill (`mlxf_toy_eul_prob_tab.f90:363-367`), and through a stage of candidate maps
(`set_candidates`, `use_shiftmap`, `set_fill_stages`, `set_width_cutoffs`, `finish_particle_map`,
`batch_map_results`) that only an MLX fill runs and only with `fb`. The inventory of 2026-12-06 (read only, the
working tree) is this plan's section 2 and file table.

## 2. Contract

1. **What goes:** the form `fb` on an MLX-backend calculator with everything only it uses; the key
   `refine=map_device`; `bench_polar_table suite=shiftmap`; the device arm of `suite=maps` under `form=fb`; the
   stage of candidate maps in the toy table; the tests and the card session's steps that run any of these.
2. **What stays, unchanged in its bytes:** the host route's Fourier-Bessel maps (the reference of the rows'
   tests and of the judged sets); the rows of shifted particles and the patch; the layouts L0, L1, L3 and L4 of
   the workflow `match` on both grids.
3. **The digests do not move.** On the base and after every phase: the workflow `match` at `size=small`, CPU
   and GPU modes, for `refine=none`, `map`, `map_rows` and `joint_rows`, each with `screen=window` and
   `screen=disk` where the key takes it; `bench_polar_table suite=maps` for `device=host form=fb` and for
   `device=gpu` and `device=cpu` with `form=rows`, on both maps. Equal digests, line for line.
4. **No subject loses its test.** A test that only the device's maps ran goes with them. A check of code that
   stays (the refusals of `check_map_spec` and `check_map_block`, the maps' rebuild, the lifetime of the maps'
   arrays) is pointed at the rows or at the host route, and the report lists, per removed test, what covers its
   subject now.
5. **The off state builds and passes** (`scripts/check_toy_offstate.sh`): the glue's stubs stay in step with
   the interfaces.
6. **The gate's budgets stand** (60 s Release, 90 s Debug; `unit_kernels_table`'s 15); the area's seconds are
   reported and are expected to fall.
7. Nothing under `src/core` or `src/test/oracles`; no kernel source; no new key, toy or oracle; SIMPLE unedited.

### What the inventory found (2026-12-06)

- Only the device's maps use: the Fourier-Bessel bodies of `prepare_maps` (66-155) and `score_maps` (299-386)
  in `mlxf_toy_polarft_workspace_shiftmap.f90` with `harmonic_order`, `map_order`, `map_term_counts`,
  `shift_table`, `tile_maps` and `complex_directions`; all of `mlxf_toy_polarft_workspace_mapreduce.f90` but
  `map_clock` (the rows call it); the types `map_shared` and `map_tile` and eleven components of
  `polarft_workspace_map`; `shiftmap_order_mlx` and `shiftmap_term_counts_mlx` with their stubs;
  `sm_ptcl_tile`, `polarft_map_block%ptcl_tile` and `WORKFLOW_MATCH_MAP_TILE`.
- Shared with the rows, and staying: the grid fields the head of `prepare_maps` sets, `cell_areas`,
  `check_map_spec`, `check_map_block`, `drop_map`, `kill_maps`, `map_seconds`, `map_clock`, `mstage_s`.
- No kernel source is involved, and no code of K4's lattice is left.
- About 1,590 lines of Fortran go, about 1,760 with the stage of candidate maps.

## 3. Decisions and rulings

1. (2026-12-06, Hans, ruled: "map_device: Remove it now") `refine=map_device` is removed with its tests.
2. (2026-12-05, Hans, the joint search's decision 19, ruled as recommended) The removal is a run of its own.
3. (recommended) **`fb` is the host backend's form.** An MLX-backend calculator makes rows only: `new_shiftmap`
   under `fb` on it is refused with a message that names `set_shiftmap_form`, and nothing falls back to another
   form. The type's default stays `fb`. The restore to `fb` after the rows' set-up
   (`mlxf_toy_eul_prob_tab.f90:588`) goes if contract 3 holds without it.
4. (recommended) **The stage of candidate maps is deleted** from the toy table with its components, its tests
   and its benchmark callers. No caller runs it under the rows, and the map path (`map_setup`, `map_screen`,
   `rows_screen`) is what mirrors SIMPLE. A slot of `fill_seconds` it leaves is removed with its readers; no
   column of a table file moves (decision 8).
5. (recommended) **`set_map_path` loses `host_maps`.** On an MLX fill the map path's Fourier-Bessel maps are
   the host calculator's, which is what `host_maps=.true.` gave; the rows are chosen by `set_screen_rows` as
   today. The three test calls that left the argument out (`mlxf_toy_eul_prob_tab_tester.f90:503, 510, 549`)
   keep reaching the refusals they test.
6. (recommended) `ptcl_tile` goes everywhere: the dummy of `set_shiftmap_options`, the block's field, the
   calculator's component, the constant, the key `ptiles=`.
7. (recommended) `shiftmap_term_counts` goes whole (its one caller is the device benchmark); `shiftmap_order`
   keeps its host branch.
8. (recommended) **No column of a table file moves.** `scripts/run_parts.sh` reads fixed columns; the
   `ptcl_tile` column of the maps' rows stays and holds 0, as the rows write it.
9. (recommended) **The benchmark's `form=` default follows `device=`:** `fb` with `device=host`, `rows` with a
   device. `form=fb` with a device is refused by name.
10. (recommended) **L2 is retired and not reused.** L0, L1, L3 and L4 keep their numbers in the workflow's
    labels, the tester and the pages.
11. (recommended) **The card session's steps that time the device's Fourier-Bessel maps go** (`E3`'s `maps`
    series and `E4`'s `suite=maps` lines in `scripts/cuda_session.sh`) with their rows of
    `scripts/cuda_session_estimates.tsv`. What a visit times of the rows is the Blackwell plan's to add; the
    report lists what a visit must check again.
12. (recommended) **The pages keep the measured reason.** `docs/algorithms` says in plain words that the
    Fourier-Bessel maps were measured as a device graph, what they cost against the rows, and that the device
    form is the rows; no page offers a removed key. Notes under `completed/` and other plans are history and are
    not rewritten; the roadmap's row and the notes' index are updated.
13. (recommended) One bracket of L1, L3 and L4 on the window (three parts of ten threads, five passes, two
    invocations an arm) on the base and at the end. A removal should move no time: the seconds are reported, and
    a layout slower by more than 10 % (*guessed*) after diagnosis is a stop.
14. (recommended) Dead code is what the compiler names: after each removal the Debug and Release builds run
    with warnings as errors, and an unused variable, dummy, import or procedure they report goes too.

Ruled, 2026-12-06 (Hans, asked "Launch the map-device removal run on the M5 with its decisions 3 to 14 as
recommended?", with the five that have a visible effect laid out (3, 4, 8, 11 and 13): "Launch it"): decisions 3
to 14 stand as written above. The time boxes of section 8 are not waived for this run (the controller's note at
the launch; the answer came before Phase 1 and is in section 7).

Defaults taken without a question: the removed procedures' lines leave `scripts/toy_mirror.txt` and
`scripts/toy_seam.txt` (a ledger may only shrink); `AI_notes/specification/code_base_map.md` is regenerated; the time boxes are
*guessed*.

## 4. Not in this plan

- The rows' and the patch's code, constants and defaults (the maintainer's rulings 1, 2 and 4 of the read).
- The host route's maps, the oracle of the maps and the judged sets.
- A new step of the card session for the rows, and the visit report's items.
- `AI_notes/history`, the controller's records and anything in SIMPLE.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement | builds and gates on the base; contract 3's digests, the counts and the bracket recorded |
| 1 | keys, benchmarks and scripts removed | both builds with warnings as errors; the static gate; the common gate; contract 3 |
| 2 | tests removed or pointed at what stays | the same; contract 4's list |
| 3 | code removed | the same; the off-state check; the ledgers |
| 4 | docs and the record | the release gates; the bracket again |

## 6. Acceptance

1. Contract 3's digests equal the base's after every phase (*exact*).
2. Every suite that stays passes on both devices; its assertion count is the base's less the assertions of the
   tests removed, each named in Progress (*exact*).
3. Zero warnings in Debug and Release; the static gate; the off-state check.
4. The common gate inside its budgets in both builds (*measured* at each phase's end).
5. `rg` finds `map_device`, `ptcl_tile` as a setting, `suite=shiftmap` and the removed procedures' names nowhere
   under `src`, `scripts` and `test`, and in `doc` only in history, plans and reports.
6. Decision 13's bracket, reported.

## 7. Common rules and stop conditions

- No file outside the table. A file the phase's own scope needs gets its row first, with the reason in Progress.
- No seed, fixture, constant or count changed to pass. Git is read-only: nothing is committed or pushed.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.
- Every number carries its origin (*measured*, *derived*, *exact*, *read*, *chosen*, *guessed*).
- One heavy job of the run at a time; nothing else of the run's runs while a bracket is timed.
- Every phase saves the phase-start text of each file it touches under `scratch/keep/phase_start/<phase>/`
  before its first edit.
- The formatters (`scripts/restyle_fortran.py`, `scripts/format_use_blocks.py`) run on every Fortran file
  touched.

**Stops** (what was found, its smallest case, the options and a recommendation):

- a digest of contract 3 that moves;
- a check of code that stays which can be pointed at neither the rows nor the host route;
- a rows or host test whose only reference was the device's maps (the inventory found one block,
  `mlxf_toy_polarft_shiftmap_tester.f90:1843-1850`, which decision 3 turns into a refusal);
- the off-state check failing after diagnosis;
- a kernel source, an oracle or a file under `src/core` that would have to change;
- decision 13's 10 %.

A reached time box is written into Progress with what is left; the run stops for a ruling if what is left needs
more than half the box again. (Ruled, 2026-12-06, Hans, asked "Waive this run's time-box stops, as you did for the
last two runs?": "Yes, waive them". A reached box is not a stop in any phase of this run: Progress records when it
was reached, what was left and the time the phase took, and the run goes on. This replaces the sentence before;
every other stop stands. The ruling arrived after Phase 0 and is applied from Phase 1.) No ruling may waive: zero
warnings in both builds; the off-state check; contract 3's digests; contract 4's list; SIMPLE unedited.

## 8. Phases

### Phase 0: the base (box: 1 h)

Build Debug and Release with warnings as errors, run the static gate and the common gate, and record every
suite's assertion count on both devices and the seconds of `unit_kernels_table` and of the gate. Record contract
3's digests twice. Run decision 13's bracket. Count the lines of the files of the table.

Exit: the gates' results, the counts, the digests and the bracket are in Progress.

### Phase 1: the keys, the benchmarks and the scripts (box: 3 h)

`refine=map_device` leaves `scripts/run_workflow.sh`, `mlxf_bench_workflow.f90` and
`mlxf_bench_workflow_match.f90` (decision 10). `bench_polar_table` loses `suite=shiftmap` with its keys and its
table, the device arm of `suite=maps` under `fb` and `ptiles=` (decisions 8 and 9). The card session loses
decision 11's steps and estimates.

Exit: acceptances 1, 3 and 4; the removed keys are refused as unknown.

### Phase 2: the tests (box: 4 h)

The device-only tests of the suites `polar_shiftmap`, `polar_shiftmap_accuracy`, `eul_prob_tab`, `seam` and
`polarft_host` go; the checks of code that stays are pointed at the rows or the host route (contract 4);
`test_map_path` loses its second layout.

Exit: acceptances 1 to 4; contract 4's list in Progress.

### Phase 3: the code (box: 6 h)

The stage of candidate maps and `host_maps` leave the toy table (decisions 4 and 5). The Fourier-Bessel bodies,
the reductions' file (with `map_clock` moved to a submodule that stays), the types' components, the glue's two
procedures and their stubs, `ptcl_tile` and `shiftmap_term_counts` leave the calculator and its workspace
(decisions 3, 6 and 7). The ledgers and the code map follow. Decision 14 after each removal.

Exit: acceptances 1 to 5; the tree holds no line that only the device's maps used.

### Phase 4: the record (box: 2 h)

The pages and the how-tos (decision 12); the roadmap's row and the notes' index; decision 13's bracket again;
the report `mlxf_map_device_removal_report.md` (what went, by file and lines; contract 4's list; what a visit to
the card must check again; the commit message with the deleted and new files by name); the release gates.

Exit: the report; the gates' results; Progress complete.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `AI_notes/notes/completed/mlxf_map_device_removal.md` | Progress | each |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | `refine=map_device` out of the usage, the vocabulary and the refusals; the summary only if it names the layout | 1 |
| `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_match.f90` | the key, its layout label, the maps' tile | 1, 3 |
| `src/test/bench/mlxf_bench_polar_table.f90` | `suite=shiftmap`; the device arm of `suite=maps` under `fb`; `ptiles=`; the callers of the stage of candidate maps | 1, 3 |
| `scripts/cuda_session.sh`, `scripts/cuda_session_estimates.tsv` | decision 11 | 1 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90`, `mlxf_toy_eul_prob_tab_tester.f90`, `mlxf_toy_polarft_host_tester.f90` | the device-only tests out; the checks of code that stays pointed at the rows or the host route | 2, 3 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | the maps' cycles on the rows | 2, 3 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90` | the stage of candidate maps; `host_maps`; the restore to `fb` | 3 |
| `src/test/toys/mlxf_toy_hybrid_cycle.f90`, `src/test/toys/polar/mlxf_polar_judged_fixture.f90` | the callers of `set_map_path` | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftmap.f90` | the Fourier-Bessel bodies and their helpers | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90` | deleted; `map_clock` moves | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lifecycle.f90`, `mlxf_toy_polarft_workspace_shiftrows.f90` | the types, bindings and interfaces; where `map_clock` lands; its callers | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap.f90`, `mlxf_toy_polarft_shiftmap_mlx.f90` | the dispatch; the glue's two procedures and stubs; `ptcl_tile` | 3 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_core.f90` | the components, bindings, interfaces and resets | 3 |
| `src/test/framework/mlxf_test_defs.f90`, `mlxf_test_registry.f90` | the constants, the block's field, the comments; a suite's row if one changes | 1, 2, 3 |
| `test/CMakeLists.txt` | the area's comment; the budget if it can fall | 2, 3, 4 |
| `test/offstate/mlxf_offstate_exec.f90` | only if a stub it calls goes | 3 |
| `scripts/toy_seam.txt`, `scripts/toy_mirror.txt` | the removed file's and procedures' lines | 3 |
| `src/test/toys/polar/polar.inf` | the directory's description, if it names the maps on the device | 3 |
| `AI_notes/specification/code_base_map.md` | regenerated | 1, 2, 3 |
| `docs/algorithms/05_reference_implementations.md`, `06_polar_matching.md`, `10_kernel_forms.md`, `11_precision.md`, `13_cpu_and_gpu.md`, `docs/algorithms/README.md` | decision 12 | 4 |
| `docs/guides/run_workflows.md` | the keys (in Phase 1 only what a check of the static gate asks for) | 1, 4 |
| `docs/guides/use_from_simple.md` | the files' table | 4 |
| `AI_notes/notes/planned/mlxf_roadmap.md`, `AI_notes/notes/README.md` | the row and the index | 4 |
| `AI_notes/notes/completed/mlxf_map_device_removal_report.md` (new) | the report | 4 |

## Progress

(one entry per phase, written by the run)

### Phase 0: the base (2026-12-06, 16:20 to 17:29 EST, the M5 Ultra; run `mlxf_map_device_removal`)

On the base `9e01126` ("A source that moves: the library names its commit at every build, and a parent refreshes
it at every build (rank 2v)"; its parent `b449d00` holds the joint search's result and this plan), tree clean. The
rulings file was read first: "Remove it now" is decisions 1 and 2, "Launch it" is this plan's status line and the
note under section 3's list, and the base is the plan's Base line; the time boxes stand. Records are under
`/Users/hael/agent_runs/mlxf_map_device_removal/scratch/keep/records/phase0` (below, `phase0/`), listed with their
SHA-256 in `phase0/SHA256SUMS_phase0.txt`; the scripts that made them, which the later phases run again unchanged,
are in `records/scripts/`, and the two input files of the maps' benchmark (the joint search's `polar_case.txt` and
`shiftmap_grid_2500_1.txt`) in `records/inputs/`. The machine: Apple M5 Ultra, 30 cores, 96 GB, macOS 27.2.1; GNU
Fortran 16.2.0, CMake 4.5.1, FFTW 3.3.11, MLX 0.32.4, mlx-c 0.8.0 (Homebrew). `MallocNanoZone` is unset. Every
time below is the M5's alone, with the maintainer's own work on the machine recorded and not waited out.

**The gate** (`phase0/p0_build_{debug,release}.log`, `p0_gate.log`, `ctest_fast_{debug,release}.log` with their
`.timing.txt`):
- *Builds:* Debug and Release from scratch in hand-configured trees (`scratch/build_debug`, `scratch/build_release`)
  with `MLXF_WERROR=ON`: no warning.
- *The static gate:* `check_tree: passed`, in both gate runs.
- *The common gate* (*measured*, one run a build, load 2.2 to 3.0 before):

  | Build | Entries | Whole gate, s (budget) | `unit_kernels_table`, s | `unit_kernels_recon`, s | `unit_kernels_pose`, s |
  | --- | --- | --- | --- | --- | --- |
  | Debug | 15 of 15 | 65.07 (90) | 65.06 | 27.20 | 10.50 |
  | Release | 15 of 15 | 46.16 (60) | 46.15 | 14.47 | 5.81 |

  The gate is as long as `unit_kernels_table`, its longest entry: 72 % and 77 % of the budgets. (The joint search's
  Phase 0 measured 41.8 and 28.6 s on its base; its own phases added the rows' and the patch's tests.) One GPU
  device (Apple M5 Ultra, `applegpu_g17d`). The CTest budget of contract 6 is 15 entries (`test/CMakeLists.txt:260`).
- *The base executable:* `scratch/keep/exe/mlxf_test_exec_phase0_release`, SHA-256
  `7e51fc99e396ca04c0783a633fd56633bf1e1bf098282854d9e130fcb396de73`. Every record below was made by it, except the
  digests of `match`, which need the probe (below).

**The counts** (*measured*; `phase0/counts/{cpu,gpu,all_r1,all_r2}`, `counts_table_*.tsv`, `p0_counts.log`; every
unit area and every named-only sub-suite but the judged ones and the ring, at `device=cpu`, `device=gpu` and twice at
`device=all`, the gate's form):

| Entry | `device=cpu` | `device=gpu` | `device=all` |
| --- | --- | --- | --- |
| `unit_core` | 233 | 233 | 267 and 269 (`registry` 35 and 37, the allocator) |
| `unit_array` | 138 | 135 | 262 |
| `unit_ops` | 2,001 | 1,519 | 3,518 |
| `unit_linalg` | 444 | 284 | 724 |
| `unit_fft` | 169 | 162 | 264 |
| `unit_compile` | 34 | 34 | 67 |
| `unit_transforms` | 243 | 148 | 389 |
| `unit_fast` | 47 | 108 | 153 |
| `unit_random` | 248 | 246 | 494 |
| `unit_io` | 783 | 728 | 1,475 |
| `unit_distributed` | 28 | 28 | 55 |
| `unit_kernels` | 4,457 (1 failed, below) | 5,736 | 8,012 |
| `recovery_half` | 7 | 7 | 14 |
| `polar_shiftmap_accuracy` | 99 | 99 | 174 |
| `reconstructor_n32` | 96 | 96 | 144 |
| `kernel_sources` | 18 | 18 | 18 |
| `cartft_calc_n64` | 84 | 132 | 182 |
| `pftc_shsrch_grad_n64` | 104 | 104 | 104 |
| `pftc_shsrch_grad_n64_device` | 104 | 104 | 208 |
| `reconstructor_teams` | 4 | 4 | 4 |
| `hybrid_cycle_checks` | 24 | 24 | 24 |

The sub-suites of `unit_kernels` whose files this plan's table names, and the area's others at `device=all`:

| Sub-suite | `device=cpu` | `device=gpu` | `device=all` |
| --- | --- | --- | --- |
| `polar_shiftmap` | 688 | 688 | 1,179 |
| `eul_prob_tab` | 328 | 365 | 630 |
| `seam` | 108 | 110 | 218 |
| `polarft_host` | 50 | 50 | 65 |
| `polar_shiftmap_accuracy` (named only) | 99 | 99 | 174 |

`device=all`, the others: `cartft_calc` 414, `cartft_pose_opt` 606, `eul_prob_tab_neigh` 1,999, `hybrid_cycle` 76,
`oracle_gridding` 6, `oracle_neigh` 7, `oracle_polar` 49, `oracle_polar_cont` 21, `oracle_pose` 33,
`oracle_projection` 44, `pcg_solver` 86, `pftc_shsrch_grad` 193, `pftc_shsrch_grad_device` 296,
`pftc_shsrch_grad_fused` 88, `polarft_calc` 339, `polarft_cont_calc` 75, `polarft_cont_device` 146,
`polarft_cont_fused` 63, `polarft_objfun` 207, `polarft_tail` 55, `projector` 145, `projector_chain` 113,
`reconstructor` 471, `strategy3D` 388.

- *At `device=all` every assertion passes,* and the two runs are equal count for count except `registry` (35 and
  37: it counts the allocator's live arrays, as in the joint search's record).
- *One base failure, recorded and left* (not an entry of the gate, which runs `device=all`): `unit_kernels
  device=cpu`, `hybrid_cycle` fails 1 of 48 ("the chains are made": the fused form runs on the GPU only). The joint
  search's base has the same line.
- *Not run:* `distributed_ring` (it needs MLX's `MLX_RANK` and `MLX_HOSTFILE`) and the two judged sub-suites
  (`pftc_shsrch_grad_judged`, `eul_prob_tab_screen_judged`: about two hours in the joint search's record, outside
  the gate). Phase 3 edits the judged fixture's two calls of `set_map_path`
  (`mlxf_polar_judged_fixture.f90:144, 361`); the joint search's last record of the judged lines
  (`~/agent_runs/mlxf_joint_search/scratch/keep/records/phase4/judged`) was made on `b449d00`'s tree, and `9e01126`
  changes no file under `src/test`, so it is the base those lines are compared with if Phase 3 runs them.

**Contract 3's digests** (*measured*, each twice, the two recordings equal line for line: `phase0/digests/`
`digests_r1.txt` and `digests_r2.txt`, 18 lines each, with every run's command line, log and record under
`digests/r{1,2}/`; `p0_digests.log`). The script is `records/scripts/digests.sh`; the later phases run it unchanged
and compare its two files with these.

The workflow `match` prints no digest of its own. As in the joint search and the fill run before it, its two digests
come from a probe: two lines added to the workflow's record in a scratch copy of the tree
(`records/scripts/apply_match_probe.py`, the joint search's file unchanged; `records/scripts/probe_build.sh` copies,
patches and builds Release with warnings as errors; the copy and its build are deleted after the recording). One
process of 10 threads, one pass, every particle:

| `match` | Particles | Digest of the assignments | Digest of the entries | Maps, searches, refined a particle | Scans (all, in the solver) |
| --- | --- | --- | --- | --- | --- |
| `refine=none`, small, CPU | 18,000 | `FE07FA19505B60BC` | `F5759C4E8BAF7D51` | | |
| `refine=none`, small, GPU | 18,000 | `FE07FA19505B60BC` | `57C31CC2B9F07E1C` | | |
| `refine=none`, bench, CPU | 6,000 | `0EEF35BE1CB76335` | `EAE20EF20933729C` | | |
| `refine=none`, bench, GPU | 6,000 | `0EEF35BE1CB76335` | `48A364D64101E773` | | |
| `refine=map`, bench, CPU (L0), window | 480 | `6E8F27DA35C11312` | `267806F88106502C` | 1,457.279, 119, 118.6063 | 2,456,335, 2,399,215 |
| `refine=map`, bench, CPU (L0), disk | 96 | `1458DEF5BEE5F380` | `0B4758D69848B750` | 1,813.635, 119, 118.8958 | 490,270, 478,846 |
| `refine=map`, bench, GPU (L1), window | 480 | `6E8F27DA35C11312` | `C3A5B49BF6182BA7` | 1,457.285, 119, 118.6063 | 2,513,455, 2,399,215 |
| `refine=map`, bench, GPU (L1), disk | 96 | `1458DEF5BEE5F380` | `CDE207A037CF579E` | 1,813.635, 119, 118.8958 | 501,694, 478,846 |
| `refine=map_rows`, bench, GPU (L3), window | 480 | `6E8F27DA35C11312` | `6591CE365B26E812` | 1,457.285, 119, 118.5979 | 2,514,320, 2,400,080 |
| `refine=map_rows`, bench, GPU (L3), disk | 96 | `1458DEF5BEE5F380` | `F5904A1DBE34767F` | 1,813.635, 119, 118.8646 | 501,094, 478,246 |
| `refine=joint_rows`, bench, GPU (L4), window | 480 | `6E8F27DA35C11312` | `32486DF1056B0ABB` | 1,457.285, 119, 118.8125 | 0, 0 |
| `refine=joint_rows`, bench, GPU (L4), disk | 96 | `1458DEF5BEE5F380` | `F5904A1DBE34767F` | 1,813.635, 119, 118.8646 | 501,094, 478,246 |

- *`refine=none` and `refine=map` on the window are the joint search's record,* digest for digest and count for
  count (its Phases 0 and 4): the base is where that run left it.
- *The four layouts assign every particle alike* on each grid (one digest of the assignments a grid); the entries
  differ by layout, as they did. On the disk L4 is L3, digest for digest: the disk's searches stay on the host.
- *A map path runs at `size=bench` only:* the benchmark refuses `refine=` at `size=small`
  (`mlxf_bench_workflow.f90:1015-1016`), and so does `scripts/run_workflow.sh:120`. Contract 3's "at `size=small`"
  is met by `refine=none`, recorded at both sizes; the map paths are recorded at `size=bench`, where the keys run.
  See the decisions below.

`bench_polar_table suite=maps` by the base executable: the case `2500_1` (2,500 references a half, 2,000
particles), the first of eight parts (250 particles, the grid file's 16 candidates a particle), one pass, 10
threads, K4's recorded grids (window 4 by 14, screen 11 by 35):

| `suite=maps` | Window | Screen |
| --- | --- | --- |
| `device=host form=fb` | `89588064E2CBFA6F` | `1924B181A63037D4` |
| `device=gpu form=rows` | `283CF409C1A27E47` | `F3A0FB107B1AF1C8` |
| `device=cpu form=rows` | `99FD1EA3069C8F34` | `0AB7C67F8CD261C4` |

The lines name `form=` in full, so they read the same before and after decision 9 changes the key's default.

**Decision 13's bracket on the base** (*measured*, Release, the base executable; `phase0/bracket/`: `command.txt`,
`table.txt`, `machine.txt`, each arm's `.state` and `.log` of `scripts/hybrid_phase0/timed.sh`, the per-part
records and `WORKFLOW_SUMMARY` under `<arm>/`; `p0_bracket.log`). `scripts/run_workflow.sh match nparts=3 nthr=10
size=bench passes=5 mode=gpu refine=<map|map_rows|joint_rows>`, the window, two invocations an arm after the
arm's untimed seed, one arm at a time and nothing else of the run's beside it:

| Arm | Seconds a pass (median of the two) | Each invocation | Screen, s | Searches, s | Go to last exit, s |
| --- | --- | --- | --- | --- | --- |
| L1 `refine=map` | 24.86 | 25.03, 24.70 | 13.86 | 10.90 | 149.1, 147.3 |
| L3 `refine=map_rows` | 14.07 | 14.06, 14.07 | 2.49 | 11.17 | 84.5, 83.8 |
| L4 `refine=joint_rows` | 9.29 | 9.25, 9.33 | 2.87 | 5.90 | 54.4, 54.8 |

- *The base is section 1's table* (24.7, 13.9 and 9.2 s, the joint search's last brackets): within 1.2 %.
- *The two invocations of an arm are 1.3 %, 0.1 % and 0.8 % apart;* that is the spread decision 13's 10 %
  (*guessed*) is read against at the end.
- *The machine:* `MallocNanoZone` unset; no thermal or performance warning (`pmset -g therm`); load 1.95 before
  L1, 29.6 after it (the arm's own 30 threads), 3.2 after L4. Above 5 % CPU, none of the run's: before L1
  `fseventsd`, `mds_stores` and `trustd`; from L1's end to L4's, macOS's `mediaanalysisd` (26 to 90 % of one
  core) and six Spotlight workers at 7 to 10 % each. They are recorded, not waited out.

**The inventory of section 2 against this tree** (*read*; every line number the plan quotes is this base's too,
since `9e01126` changes no file under `src/test`; paths under `src/test/toys/polar` unless given):

| Item of the inventory | Found | Where, on this base |
| --- | --- | --- |
| The Fourier-Bessel bodies of `prepare_maps` and `score_maps` | confirmed | `mlxf_toy_polarft_workspace_shiftmap.f90`: `prepare_maps` 16-156, the rows return at 46-65, the body 66-155; `score_maps` 281-387, the rows return at 295-298, the body 299-386. Entered from `mlxf_toy_polarft_shiftmap_mlx.f90:20, 55` only |
| `harmonic_order`, `map_order`, `map_term_counts`, `shift_table`, `tile_maps`, `complex_directions` | confirmed, one caller each | 186-196 (called at 69), 257-262 (the glue, `shiftmap_mlx.f90:69`), 264-273 (`shiftmap_mlx.f90:81`), 389-400 (343), 453-532 (360), 534-545 (515). The host route has its own `harmonic_order` (`mlxf_toy_polarft_shiftmap_host.f90:503-511`), which stays |
| All of `mlxf_toy_polarft_workspace_mapreduce.f90` (330 lines) but `map_clock` | confirmed | `reduce_map_tile` 16-118; the three compiled callbacks `map_select_callback` 124-141, `map_reduce_callback` 147-194, `map_evidence_callback` 198-220 (compiled at `workspace_shiftmap.f90:138-143`); `log_mass`, `two_pass_max`, `row_sums`, `compensated_sum` 225-312; `map_stage_done` 321-328. `map_clock` 314-319 stays: the rows call it twelve times (`workspace_shiftrows.f90:509` to `661`) and so does the lifecycle (`workspace_lifecycle.f90:122, 216, 258, 344`), which the inventory did not name |
| The types `map_shared` and `map_tile` | confirmed | `mlxf_toy_polarft_workspace.f90:115-123, 131-145`; used at `workspace_shiftmap.f90:289-290, 459-460` and in the reductions' file |
| "Eleven components of `polarft_workspace_map`" | **thirteen** | the eleven are the arrays and functions at `workspace.f90:97-107` (`rfull`, `ref2b`, `wfold`, `ffold`, `wband`, `cellx`, `celly`, `cellr2`, `map_select`, `map_reduce`, `map_evidence`); `norder` (93) and `nharm` (96) are written and read by the Fourier-Bessel bodies and their two inquiries only (`workspace_shiftmap.f90:150, 153, 237, 246, 261, 270-272, 343-344, 476`) and go too. Decision 14 would have named them |
| `shiftmap_order_mlx`, `shiftmap_term_counts_mlx` and their stubs | confirmed | `shiftmap_mlx.f90:62-71, 73-83`, stubs 139-143, 145-150 (the same file's off-state arm), interfaces `mlxf_toy_polarft_calc.f90:1196-1205`; callers `mlxf_toy_polarft_shiftmap.f90:443, 455`. `test/offstate/mlxf_offstate_exec.f90` calls neither |
| `shiftmap_term_counts` whole, `shiftmap_order`'s host branch stays (decision 7) | confirmed | `shiftmap.f90:449-461`, one caller, `mlxf_bench_polar_table.f90:2598` (`suite=shiftmap`); `shiftmap_order` 438-447, called by the benchmark's host arm (2059), its device arm (1951), `time_map` (2597) and `mlxf_toy_polarft_shiftmap_tester.f90:981` |
| `sm_ptcl_tile`, `polarft_map_block%ptcl_tile`, `WORKFLOW_MATCH_MAP_TILE` | confirmed, with one line more | `calc.f90:225`, `mlxf_toy_polarft_core.f90:145`, `shiftmap.f90:326, 354-359`; `src/test/framework/mlxf_test_defs.f90:419, 1526-1528`; `mlxf_bench_workflow_match.f90:19, 1249`. `check_map_block`, which stays, refuses a block whose `ptcl_tile` is below 1 (`workspace_shiftmap.f90:417-418`, "a tile holds at least one particle"): that refusal goes with the field (decision 6), and no test asserts its message |
| Shared with the rows and staying | confirmed | the grid fields (`workspace_shiftmap.f90:48-56`, read at `workspace_shiftrows.f90:90-94`), `cell_areas` 198-218, `check_map_spec` 158-184 (called at 36, before the forms part), `check_map_block` 402-451 (at 292), `drop_map` 220-247, `kill_maps` 249-255, `map_seconds` 275-279, `mstage_s` (`workspace.f90:228`) |
| The default of `set_map_path` on an MLX fill, `host_maps` | confirmed | `mlxf_toy_eul_prob_tab.f90:347-371`, the default at 363-367. Callers: `mlxf_bench_workflow_match.f90:139`, `mlxf_toy_hybrid_cycle.f90:376-377`, `mlxf_polar_judged_fixture.f90:144, 361`, `mlxf_toy_eul_prob_tab_tester.f90:260, 475` and, without the argument, 503, 510, 549 |
| The stage of candidate maps | confirmed | `set_candidates` 249-266, `set_width_cutoffs` 268-282, `use_shiftmap` 284-293, `set_fill_stages` 312-324, `finish_particle_map` 1282-1337 (called at 1278), `batch_map_results` 1363-1375; its set-up in `fill_tab_range` 1106-1127 and refusals 1074-1078. Callers: the benchmark (1959-1961, 2523, 2588-2594), `eul_prob_tab_tester.f90:881, 891, 915, 951, 954, 957`, `mlxf_toy_polarft_host_tester.f90:266-267` (a host driver that expects the refusal) |
| "A slot of `fill_seconds` it leaves" (decision 4) | **none is left** | the stage writes `fill_s(4)` at 1336, and `map_columns`, which stays, writes the same slot at 676: all four slots keep a writer, so `fill_seconds` (1377-1383) keeps its shape |
| The restore to `fb` after the rows' set-up (decision 3) | confirmed | `mlxf_toy_eul_prob_tab.f90:588` |
| The one block whose reference was the device's maps (section 7) | confirmed | `mlxf_toy_polarft_shiftmap_tester.f90:1843-1850`, the end of `test_rows_refusals` (1800-1851): "a calculator made again has SIMPLE's maps" |
| No kernel source; no code of K4's lattice | confirmed | no Metal or CUDA source in the maps' files (plain MLX graph operations and the three callbacks); `rg K4` finds nothing under `src`, `test` and `scripts` |
| The keys | confirmed | `map_device`: `scripts/run_workflow.sh:6, 19, 20, 98, 121, 122`, `mlxf_bench_workflow.f90:11-12, 59, 511, 1000-1001, 1011-1020`, `mlxf_bench_workflow_match.f90:139, 1242, 1248`, `mlxf_test_defs.f90:1526, 1975`. `suite=shiftmap`: `mlxf_bench_polar_table.f90:2, 89, 282-283, 1862-1897, 2645`; no script runs it. `ptiles=`: the benchmark (89-90, 1865-1929, 2529-2644) and `scripts/cuda_session.sh:435` |

`9e01126` against `b449d00` (*read*, `git diff --stat`): 20 files, none under `src/test`; of this plan's table,
`test/CMakeLists.txt` (the ABI probe's compiler line, 31-38), `docs/guides/use_from_simple.md`, the roadmap and
the notes' index. The rulings file says it "touches no file of this plan's table"; the four are touched in lines
this plan does not name, and nothing follows for the removal. `unit_core` counts one more at `device=cpu` and at
`device=all` than in the joint search's Phase 0 record (233 against 232, 267/269 against 266/268): `9e01126` adds
lines to `mlxf_version_tester.f90`.

**The lines of the table's files** (*exact*, `wc -l` on the base; `phase0/line_counts_base.txt`): 27,273 in the 42
files that exist (the report is new). The ones that lose lines: `mlxf_bench_polar_table.f90` 3,251,
`mlxf_toy_polarft_shiftmap_tester.f90` 1,920, `mlxf_toy_eul_prob_tab.f90` 1,393, `mlxf_bench_workflow.f90` 1,547,
`mlxf_bench_workflow_match.f90` 1,289, `mlxf_toy_seam_tester.f90` 1,140, `mlxf_toy_eul_prob_tab_tester.f90` 973,
`mlxf_toy_polarft_workspace.f90` 778, `mlxf_toy_polarft_workspace_shiftmap.f90` 547,
`mlxf_toy_polarft_shiftmap.f90` 470, `mlxf_toy_polarft_workspace_mapreduce.f90` 330 (deleted but `map_clock`),
`mlxf_toy_polarft_host_tester.f90` 323, `mlxf_toy_polarft_shiftmap_mlx.f90` 165, `mlxf_toy_polarft_calc.f90`
1,243, `mlxf_toy_polarft_core.f90` 435, `mlxf_test_defs.f90` 2,007, `scripts/run_workflow.sh` 274,
`scripts/cuda_session.sh` 694, `scripts/cuda_session_estimates.tsv` 173, `scripts/toy_mirror.txt` 668,
`scripts/toy_seam.txt` 69. A reading of the inventory's spans gives about 840 lines in the calculator and its
workspace, about 340 in the benchmark and about 170 in the stage of candidate maps (*derived* from the spans above,
tests not counted); the plan's 1,590 and 1,760 include the tests.

**Exit:**
- *The gates' results:* above; both builds without a warning, the static gate and the common gate passed, inside
  the budgets.
- *The counts:* above, on both devices and at `device=all` twice.
- *The digests:* above, each twice, equal line for line.
- *The bracket:* above.
- *The inventory and the lines:* above; two items differ from section 2 (thirteen components, no slot of
  `fill_seconds`), and one line was not in it (`check_map_block`'s refusal of a tile below 1).

**The time box** (1 h, *guessed*) was reached at 17:20 with the digests recorded and the bracket's second arm
running. What was left was the bracket's last seven minutes and this entry, nine minutes in all: under half
the box, so the phase went on and ended at 17:29. The digests took 40 of the 69 minutes (two recordings of 20: a
map path's run of one process of 10 threads takes three to four minutes on the host route). A phase's end repeats
one such recording pair, so each later box carries about 40 minutes of it.

**Decisions taken under delegation:**
1. *Contract 3's map paths are recorded at `size=bench`, `refine=none` at both sizes.* The contract's sentence says
   `size=small`; the benchmark and the launcher refuse a map path there, and making them accept it would add a
   size to a key, which this run may not do. The joint search recorded the same way. The digests at `size=bench`
   cover more particles and the same code. Not read as a contradiction that stops: the contract's purpose (the
   layouts' results do not move) is met in full. For the maintainer to judge at the read.
2. *`match`'s digests come from the fill run's probe in a scratch copy,* as in the two runs before; the repository
   gets no digest line (that would be new behaviour in a removal). The maps' benchmark prints its own digest and
   is run by the phase's Release executable.
3. *The disk is recorded for every layout that takes `screen=`* (L0, L1, L3, L4), at its 96 particles.
4. *The maps' benchmark is recorded on the first of eight parts* (250 particles, *chosen*): the rows on MLX's CPU
   device take over two minutes on the screen grid at that size (*measured*), and the whole set would take about
   twenty a line (*derived*).
5. *The bracket is three arms, in the order L1, L3, L4, once* (decision 13 names one bracket; each arm is
   `run_workflow`'s pair of invocations). The end's bracket runs the same script.
6. *The counts leave out the ring and the two judged sub-suites,* as above.
7. *The Base line and the note under section 3's list* carry the rulings (the first time they are applied); the
   Base line says which of the table's files `9e01126` touches, where the rulings file says none.

**Files changed** in Phase 0: this plan (the status and Base lines, the ruling's note in section 3, Progress). No
line removed from any file of the table.

*What it means, in short:* the base is the joint search's end, measured again and found where it was left: both
builds clean, the gate at 46 and 65 seconds of its 60 and 90, the same digests for the layouts that stay, and 24.9,
14.1 and 9.3 seconds a pass for L1, L3 and L4. The inventory holds line for line; the removal is two integer
components larger than counted and keeps `fill_seconds` whole. Eighteen digest lines, recorded twice and equal, are
what every later phase must reproduce.

### Phase 1: the keys, the benchmarks and the scripts (2026-12-06, 17:30 to 18:26 EST, the M5 Ultra)

On the base `9e01126` with Phase 0's plan text; nothing committed. The rulings file was read first: it now holds
the maintainer's answer on the time boxes ("Yes, waive them"), written into section 7 and applied from this phase.
Records are under `/Users/hael/agent_runs/mlxf_map_device_removal/scratch/keep/records/phase1` (below, `phase1/`),
listed with their SHA-256 in `phase1/SHA256SUMS_phase1.txt`; the phase-start text of every file touched is under
`scratch/keep/phase_start/1/`. The closing records were made by `records/scripts/seq_phase.sh phase1` (the gate in
both trees, the counts, the probe's build, Phase 0's `digests.sh` unchanged), new in this phase and the same for the
phases to come.

**What went** (the callers only; the code they called stays until Phase 3):

| File | Lines before, after | Removed, added | What |
| --- | --- | --- | --- |
| `src/test/bench/mlxf_bench_polar_table.f90` | 3,251, 2,856 | 429, 34 | `suite=shiftmap` (its row of keys, its dispatch, `bench_shiftmap`, `time_map`, `score_maps_pass`, `map_estimate_bytes`, `set_width_mode`, `map_host_bytes`, `write_map_row` with the table `bench_polar_table_shiftmap.tsv`, the type `map_timing`); the device arm of `suite=maps` under `fb` (the body of `bench_maps` that drove the toy table's stage of candidate maps); the key `ptiles=`; the dummy `ptile` of `write_maps_row`; five fields of `bench_map` that only the removed suite read, with their lines of `read_map`; the import `mlx_active_memory` |
| `src/test/bench/mlxf_bench_workflow.f90` | 1,547, 1,542 | 16, 11 | `map_device` out of `read_refine` (the vocabulary and its two refusals) and of four comments |
| `src/test/bench/mlxf_bench_workflow_match.f90` | 1,289, 1,286 | 7, 4 | the label of layout L2; `match_parts`' test of the key; `set_map_path` is called with `host_maps=.true.` |
| `src/test/framework/mlxf_test_defs.f90` | 2,007, 2,007 | 1, 1 | the comment of `WORKFLOW_MATCH_MAP_TILE` no longer names the key (the constant is Phase 3's) |
| `scripts/run_workflow.sh` | 274, 272 | 6, 4 | `map_device` out of the usage, the vocabulary and its two refusals |
| `scripts/cuda_session.sh` | 694, 686 | 16, 8 | E3's `maps` series (three calls and the keys' line of `series`), E4's two `suite=maps` steps; the header and three skip lines no longer name the maps |
| `scripts/cuda_session_estimates.tsv` | 173, 157 | 16, 0 | the twelve rows `E3 maps at <n> parts, MPS off/on` and the four rows `E4 polar table suite=maps device=gpu/cpu` |

491 lines removed and 62 added in the seven files (*exact*, `diff` against the phase-start copies; a line changed
in place counts once on each side), 429 fewer in all. `scripts/workflow_summary.py` names no layout
and is unchanged. `AI_notes/specification/code_base_map.md` was regenerated and did not change (no `!@descr:` line moved).
`docs/guides/run_workflows.md` still lists `map_device`: no check of the static gate asks for the line, so it is
Phase 4's, as the file table says.

**The exit:**
- *Acceptance 3, the builds and the static gate:* Debug and Release with `MLXF_WERROR=ON`, no warning
  (`phase1/p1_build_debug.log`, `p1_build_release.log`); `check_tree: passed` (`phase1/gate.log`); `bash -n
  scripts/cuda_session.sh` passes; both formatters rewrite none of the four Fortran files.
- *Acceptance 4, the common gate* (*measured*, `phase1/gate.log`, `ctest_fast_{debug,release}.log`): 15 of 15 in
  both builds; Debug 64.55 s (budget 90; `unit_kernels_table` 64.55), Release 44.33 s (budget 60;
  `unit_kernels_table` 44.33). Phase 0: 65.07 and 46.16 s. No test changed, so the seconds are the base's within
  its run-to-run spread.
- *The counts* (*measured*, `phase1/counts/`, `counts_table_*.tsv`, `counts.log`): equal to Phase 0's suite for
  suite on `device=cpu`, `device=gpu` and twice at `device=all`, except `registry` of `unit_core`, which counts
  the allocator's live arrays and gives 18 or 19 from one invocation to the next on the base executable too
  (`phase1/registry_repeat/`: six invocations each of the base and of this phase's executable, 18 three times and
  19 three times on the base). The base's one failure at `device=cpu` (`hybrid_cycle`, 1 of 48) is unchanged.
- *Acceptance 1, contract 3's digests:* **equal to Phase 0's, line for line,** in both recordings
  (`phase1/digests/digests_r1.txt` and `digests_r2.txt`, 18 lines each, `cmp` against
  `phase0/digests/digests_r1.txt`; `phase1/seq.log`, `digests.log`): `match` for `refine=none`, `map`, `map_rows` and
  `joint_rows` on both grids, and `suite=maps` for the host's maps and the rows on both devices and both maps. The
  script and the probe are Phase 0's, unchanged.
- *The removed keys are refused as unknown* (`phase1/keys/*.log`, each with exit status 2):
  - `bench_workflow suite=match refine=map_device`: "refused: refine= is none, map (the maps on the host route),
    map_rows (the screen by the device's rows of shifted particles) or joint_rows (the searches on the device too)";
  - `scripts/run_workflow.sh match mode=gpu refine=map_device`: "refused: refine= is none, map, map_rows or
    joint_rows";
  - `bench_polar_table suite=shiftmap`: "no benchmark bench_polar_table with mode "shiftmap"";
  - `suite=maps ... ptiles=16`: "suite=maps does not read ptiles=16 (its keys: cases case grid maps device nthr
    nparts part go passes revision form pool)".
  No message names a removed key; all four are the refusals that existed.
- *Decision 9, the form follows the device:* `suite=maps device=gpu` without `form=` makes the rows and prints the
  base's digest (`283CF409C1A27E47`, the window); `device=host` without `form=` prints the host's
  (`89588064E2CBFA6F`); `device=gpu form=fb` is refused by name ("suite=maps form=fb is the host route's form:
  device=host (a device makes the rows of shifted particles, form=rows)"); `device=host form=rows` is refused as
  before.
- *Decision 8, no column moves* (`phase1/maps_row_columns.tsv`, the rows' row of `bench_polar_table.tsv` on the
  base and now, column for column; `device=gpu form=rows maps=window`, part 1 of 8, one pass): the header is equal
  and has 30 columns; `ptcl_tile` is column 10 and holds 0 in both; the rate is column 20, the work 21, the MLX
  peak and cache 26 and 27, the median pass 30, where `scripts/run_parts.sh` reads them. Only the measured columns
  differ (load, seconds, rate, cache):

  | Column | Base | Now |
  | --- | --- | --- |
  | 1-9 `case` to `kscreen` | `2500_1`, 2500, 1, 2500, 2000, 182, 364, 2, 31 | the same |
  | 10 `ptcl_tile` | 0 | 0 |
  | 11-14 `ncand`, `form`, `device`, `precision` | 16, `rows:window`, `gpu`, `full` | the same |
  | 16 `wall_s`, 20 `maps_per_s` | 0.3173, 1.26068E+04 | 0.3148, 1.27060E+04 |
  | 21 `useful_maps`, 22 `cells_per_map` | 4.00000E+03, 2.03840E+04 | the same |
  | 25 `est_bytes`, 26 `mlx_peak_bytes` | 1.07374E+09, 4.15441E+09 | the same |
  | 27 `mlx_cache_bytes` | 2.70698E+09 | 2.67281E+09 |
  | 28-30 `status`, `passes`, `wall_median_s` | `timed`, 1, 0.3173 | `timed`, 1, 0.3148 |

  The host route writes no row of the table: it prints its lines, and they are the base's but for the seconds
  ("host route, team 10, map band to shell 31, orders 0 to 16, maps a pass 4000", the digest, "maps map:window
  host best= 0.1775 s" against 0.1794 s; `phase1/keys/maps_host_default.log` against
  `phase0/digests/r1/maps_host_fb_window/run.log`).

**What a visit to the card must check again** (decision 11; the report repeats this list):
1. *E3 no longer has a `maps` series.* The steps `maps at <n> parts, MPS off` and `MPS on` are gone for every part
   count, with their tables `E3/maps_mps_off.tsv` and `E3/maps_mps_on.tsv`; `scripts/cuda_session_tables.py` reads
   whatever `E3/*_mps_*.tsv` exist and needs no change. E3's best part count is still read from
   `time_mps_off.tsv`.
2. *E4 no longer times `suite=maps`* on the GPU or, with `cpu_device=yes`, on the CPU device.
3. *The estimates fall by sixteen rows* (*read* from the removed rows): E3 569.5 s (six measured splits of 80.5 to
   151.4 s and six refused at 0.0 to 0.1 s), E4 82.9 s on the GPU and 2,745.0 s on the CPU device. A session's
   printed plan (`--plan`) and a `budget=` are shorter by these.
4. *Nothing times the device's shift maps on the card now.* The rows of shifted particles have no step of the
   session (`suite=maps device=gpu form=rows`, with `pool=` for the pool); adding one, with its estimate, is the
   Blackwell plan's (decision 11, section 4).
5. *`--grid` is still asked for and no step reads it.* E3's and E4's guards skip the polar table's steps without
   `--cases` and `--grid`, as before; the grid file was the maps' steps' input. The guards were left as they were,
   so that a visit's command line and the steps that stay do not change; the step of item 4 will read the file
   again, or the guard goes with the Blackwell plan's edit.
6. *The benchmark's keys a visit may have in its notes:* `suite=shiftmap` and `ptiles=` are refused;
   `suite=maps device=gpu` without `form=` now makes the rows, and `form=fb` runs with `device=host` only.

**Decisions taken under delegation:**
1. *Five fields of the benchmark's `bench_map` went with the suite that read them* (`norder`, `prior_w`,
   `cpu_maps_per_s`, `simple_commit`, `fftw_plans`, and the lines of `read_map` that filled them). gfortran names
   no unused component, so decision 14's proof was made by hand: `rg` finds each of the five only in its declaration
   and its assignment in `read_map`, the type is private to the module, and with the declarations and assignments
   deleted both builds pass, which one remaining reference would have failed. A grid file's lines
   of those names are skipped as any line `read_map` does not know; the digests of `suite=maps` did not move.
2. *An import is deleted with its last use* (`mlx_active_memory`): gfortran warns of no unused imported name, so
   the imports of the three benchmark files were counted by a script and that one was left without a use.
3. *`write_maps_row` lost its `ptile` dummy and writes 0* in column 10 and in its printed line, which is what its
   one remaining caller passed.
4. *`set_map_path(..., host_maps=.true., ...)` in the workflow* is what `host_maps=self%refine /= 'map_device'`
   gave for every key that stays; the argument itself is Phase 3's (decision 5).
5. *The card session's guards and `--grid` were left* (item 5 above); the skip lines' wording follows the steps.
6. *`suite=maps` keeps the key `revision`,* which only the removed table's row read: taking a key away from a
   suite that stays is not this plan's to do. No script passes it.
7. *The comment of `hybrid_cycle_spec`* (`mlxf_test_defs.f90:1975`) still names `map_device`; it goes with the
   chain's call of `set_map_path` in Phase 3.

**Files changed** in Phase 1: the seven of the table above and this plan (section 7's ruling, the note under section
3's list, Progress; Phase 0's end time corrected from 17:32 to 17:29, the time this phase's session began).

**The time box** (3 h, *guessed*): not reached. The phase took 56 minutes, 40 of them the two digest recordings and 9
the gate and the counts.

*What it means, in short:* nothing can start the device's Fourier-Bessel maps from a command line any more: the
key, the benchmark suite, the benchmark's device arm and the card session's steps are gone, and what stays gives
the same digests, the same counts and the same row. The maps' own code and its tests are still in the tree and
still pass; they are Phases 2 and 3.

### Phase 2: the tests (2026-12-06, 18:25 to 19:27 EST, the M5 Ultra)

**Contract 4's list, written before the first removal** (*read* from the four testers on Phase 1's tree; the
line numbers are that tree's). "Device" below is an MLX-backend calculator on the CPU device or the GPU; the suites
run every device test on each.

`polar_shiftmap` (`mlxf_toy_polarft_shiftmap_tester.f90`). Its runner (89-135) calls twenty tests on each device
and thirteen on the host route:

| Test, on a device | What it checked | Its subject | What covers the subject now |
| --- | --- | --- | --- |
| `test_maps_against_oracle` (838), plain and perturbed; `test_zero_radius` (921); `test_folding` (964); `test_nyquist` (1001); `test_evidence_width` (1035); `test_broadband_maps` (1095); `test_width_cutoff` (1165); `test_map_repreparation` (1231); `test_requested_outputs` (1279); `test_mode_ties` (1519); `test_seeded_widths` (1883) | the Fourier-Bessel maps of the device graph against the direct residual, their modes, widths, evidence, ties and outputs | the device's Fourier-Bessel maps, which go | goes with them. The same twelve calls stay on the host route (123-134), where SIMPLE's maps are held to the same oracle with the same assertions: the reference of the rows' tests keeps every check it had |
| `test_candidates_and_tiles` (1317) | permuted and duplicated candidate lists, particle tiles of one and two, three repeats bit for bit, all on the device's Fourier-Bessel graph | that graph's gather of candidates and its particle tile (`ptcl_tile`), which go | goes. The rows' lists and tiles are `test_rows_tiles`' (lists of two, four and seven references under three byte budgets) and a reference listed twice is `test_rows_refusals`'; the host route's bits on one and four threads are `test_host_team`'s |
| `test_host_against_device` (148) | the host route's maps, losses, evidence, widths and modes against the device's Fourier-Bessel maps | the agreement of the two Fourier-Bessel forms, of which one goes | goes. The host route is held to the direct residual by its own tests, and the rows to the host route's maps and to the residual by `test_rows_form` |
| `test_refusals_rebuild` (1385) | the refusals of `check_map_block` (no prepared maps, both halves, particles not memoized again, a candidate outside the references) and of `check_map_spec` (a band beyond the calculator's, no direction, no such map); a refused preparation leaves no map and the dense scoring intact; maps of references memoized again are refused until made again, and the rebuilt maps follow the new references | **code that stays** (the two checks, `drop_map`, the calculator's generations of references and maps) | **pointed at the rows** on each device, assertion for assertion: the same thirteen assertions, the last one against the direct residual at the rows' points (a row's shift turned back by its rotation, as `test_rows_form` reads them) within the same cap |
| `test_lifecycle` (1463) with `map_cycle` (1491) | 100 cycles of a calculator with SIMPLE's two coarse maps (`setup_shiftmaps`: the band's last shell and the prior's weight by SIMPLE's rule), scored and killed: the live count and the active memory return to their warm values | **code that stays** (the lifetime of the maps' arrays; `setup_shiftmaps`' rule) | **pointed at the rows** on each device: the same cycle under the rows form, the same three assertions and the cycle's own two |
| `test_rows_form`, `test_rows_ties`, `test_rows_tiles` | the rows | stays | unchanged |
| `test_rows_refusals` (1800), last block (1843-1850) | a device calculator made again gives Fourier-Bessel maps with the evidence | the default form of a new device calculator, which decision 3 turns into a refusal | **left as it is for Phase 3**, which makes the refusal and turns this block into its test on both devices |

`polar_shiftmap_accuracy` (`run_all_polar_shiftmap_accuracy_tests`, 246-304):

| Test | What it checked | Its subject | What covers the subject now |
| --- | --- | --- | --- |
| the production grids' sampled maps and selected losses on each device (the arm `d > 0` of 257-291) | the device's Fourier-Bessel maps on the two production grids against the direct residual, within the frozen cap | the device's Fourier-Bessel maps | goes. The host route's arm (`d = 0`) stays with its four assertions a grid and half, and the rows on the production grids (`test_rows_form`, grids 1 to 3) stay |

`eul_prob_tab` (`mlxf_toy_eul_prob_tab_tester.f90`):

| Test | What it checked | Its subject | What covers the subject now |
| --- | --- | --- | --- |
| `test_map_path` with layout 2 (87) | SIMPLE's map path replayed with the device's Fourier-Bessel maps as the screen | layout L2, which goes | goes. Layouts 0, 1, 3 and 4 stay with every assertion: the pool, the screen, the refined references, the rows' update and the refusals are replayed on the host's maps (L0, L1) and on the rows (L3, L4) |
| `test_coarse_maps` (862), with the graph tail on each device and with the fused tail on the GPU | the toy table's stage of candidate maps: the two coarse maps set up by SIMPLE's rule, every mode on the rule's grid, its loss the direct residual, its shift its cell's; the stage alone leaves no dense rows | the stage of candidate maps (decision 4), which goes, on the device's Fourier-Bessel maps | goes. `setup_shiftmaps`' rule (the band's last shell, the prior's weight) is asserted by the shift maps' cycle now on the rows (above) and is what every layout of `test_map_path` replays; the modes' losses and shifts on the rule's grids are `test_map_path`'s screen and `test_rows_form`'s production grids |
| `test_refusals` (924), two assertions of nine (951-956) | the stage without candidates is refused; a fill without a stage is refused | `set_fill_stages`, part of the stage of candidate maps | go. The test's other seven assertions (no driver, no temperatures, no keys, a range outside, a block without a particle, the range filled after the refusals, a particle the calculator does not hold) stay |

`seam` (`mlxf_toy_seam_tester.f90`):

| Test | What it checked | Its subject | What covers the subject now |
| --- | --- | --- | --- |
| `test_polarft_maps` (594), its first half (601-616) | 100 cycles of `new_shiftmap`, `gen_shiftmap`, `shiftmap_mode` and `kill_shiftmap` on one device calculator under the Fourier-Bessel form leave the live handles and the active memory as they were | the lifetime of the device's Fourier-Bessel arrays, which go | goes. The test's second half, the same 100 cycles under the rows with the same three assertions, stays and becomes the whole test: the seam of the maps that stay |

`polarft_host` (`mlxf_toy_polarft_host_tester.f90`):

| Test | What it checked | Its subject | What covers the subject now |
| --- | --- | --- | --- |
| `test_refusals`, one assertion (265-270) | a fill on the host backend with the stage of candidate maps (`set_candidates`, `use_shiftmap`) is refused | the stage of candidate maps | goes with the stage. The host backend's other refusals in the test stay; the host fill's map path is `test_map_path` layout 0 |

No rows or host test has the device's Fourier-Bessel maps as its only reference, but for the one block of
`test_rows_refusals` that section 7 names.

**What was done** (2026-12-06, 18:25 to 19:27 EST; on the base `9e01126` with Phases 0 and 1 in the working tree;
nothing committed). Records are under
`/Users/hael/agent_runs/mlxf_map_device_removal/scratch/keep/records/phase2` (below, `phase2/`), listed with their
SHA-256 in `phase2/SHA256SUMS_phase2.txt`; the phase-start text of the files touched is under
`scratch/keep/phase_start/2/`. The list above was in this plan before the first tester was edited.

| File | Lines before, after | Removed, added | What |
| --- | --- | --- | --- |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90` | 1,920, 1,780 | 195, 55 | the twelve device calls of the Fourier-Bessel tests out of the runner; `test_candidates_and_tiles` and `test_host_against_device` deleted; the accuracy suite's device arm; `test_refusals_rebuild` and `test_lifecycle` (with `map_cycle`) on the rows |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab_tester.f90` | 973, 874 | 111, 12 | layout 2 out of the runner and of `test_map_path`'s two conditions; `test_coarse_maps` deleted with what only it used (`oracle_cell`, the constants `NCAND`, `KSCREEN`, `NRHO`, three imports); the stage's two assertions out of `test_refusals` |
| `src/test/toys/polar/mlxf_toy_polarft_host_tester.f90` | 323, 317 | 10, 4 | the stage's refusal out of `test_refusals`; the import `SHIFTMAP_WINDOW` |
| `src/test/toys/mlxf_toy_seam_tester.f90` | 1,140, 1,125 | 18, 3 | `test_polarft_maps` keeps its 100 cycles under the rows |

334 lines removed and 74 added (*exact*, `diff` against the phase-start copies), 260 fewer. `mlxf_test_defs.f90`,
`mlxf_test_registry.f90`, `test/CMakeLists.txt` and `AI_notes/specification/code_base_map.md` (regenerated) did not change: no
constant, suite row, entry or `!@descr:` line moved. No seed, fixture, cap or assertion of a test that stays was
changed.

**How the two checks were pointed at the rows:**
- *`test_refusals_rebuild`* takes the rows' fixture (`rows_fixture(dev, 0)`: the same perturbed fixture, the form
  set to the rows) and asks for no evidence, which the rows do not give. Its fourteen assertions are the ones it
  had, with their messages (the list above says thirteen: the count is fourteen, *exact*). Thirteen are untouched.
  The fourteenth, "the rebuilt maps follow the new references", compared every map with the direct residual on the
  Fourier-Bessel grid; it now compares every row with the direct residual at the row's own point (the cell's shift
  turned back by the row's rotation, the reading `test_rows_form` holds the rows to), over every cell, within the
  same cap `POLAR_MAP_CAP_L2`. It passed on both devices at its first run, in Debug and Release.
  *Its plant* (`phase2/plants/plant_all.log`, `records/scripts/plant_p2.sh`, a scratch copy): with the rows compared
  against the residual of the references before the change, that assertion fails on the CPU device and on the GPU,
  and nothing else does (2 of 767).
- *`test_lifecycle`* sets the rows' form on each cycle's calculator before `setup_shiftmaps`; a refused form counts
  into the cycle's failures. Its three assertions and the cycle's two are the ones it had (205 a device, *measured*,
  before and after).
- Both now run `prepare_half` under the rows, which asserts once more than under the default form ("the maps' form
  is set"): `test_refusals_rebuild` has 20 assertions a device where it had 18.

**The counts, test for test** (*measured*; `phase2/count_probe/per_test.tsv` and its logs: a scratch copy of the
phase-start tree and one of this tree, each made to print the test library's total before and after every test
call, `records/scripts/count_probe.py`; the copies' totals are the base's and this tree's, suite for suite). A
device's own assertions, on the CPU device and on the GPU alike unless said:

| Suite | Went, a device | Came | A device before, after | `device=all` before, after |
| --- | --- | --- | --- | --- |
| `polar_shiftmap` | `test_maps_against_oracle` 12 and 10, `test_zero_radius` 5, `test_folding` 9, `test_nyquist` 5, `test_broadband_maps` 18, `test_evidence_width` 25, `test_requested_outputs` 30, `test_width_cutoff` 26, `test_map_repreparation` 26, `test_mode_ties` 5, `test_seeded_widths` 15 (186 in the twelve calls); `test_candidates_and_tiles` 8; `test_host_against_device` 14: 208 | 2 (`prepare_half`'s under the rows, twice in `test_refusals_rebuild`) | 688, 482 | 1,179, 767 |
| `polar_shiftmap_accuracy` | the device arm, 6 a grid and half: 24 | | 99, 75 | 174, 126 |
| `eul_prob_tab` | `test_map_path` layout 2, 19 a seed: 57; `test_coarse_maps` 11 a tail; `test_refusals` 2 a tail (one tail on the CPU device, two on the GPU): 70 and 83 | | 328, 258 (CPU); 365, 282 (GPU) | 630, 477 |
| `seam` | `test_polarft_maps` 3 | | 108, 105 (CPU); 110, 107 (GPU) | 218, 212 |
| `polarft_host` | `test_refusals` 1 (a host test: once in a run) | | 50, 49 | 65, 64 |

Every difference is a removed test's own count or the two that came: 688 - 208 + 2 = 482; 1,179 - 416 + 4 = 767;
99 - 24 = 75; 174 - 48 = 126; 328 - 70 = 258; 365 - 83 = 282; 630 - 153 = 477; 218 - 6 = 212; 65 - 1 = 64
(*exact*). The host route's thirteen calls of `polar_shiftmap` count 197 before and after, and every other test of
the five suites counts what it did.

**The exit:**
- *Acceptance 3:* Debug and Release with `MLXF_WERROR=ON`, no warning (`phase2/p2_build_debug.log`,
  `p2_build_release.log`); `check_tree: passed` (`phase2/gate.log`); both formatters rewrite none of the four files.
- *Acceptance 4, the common gate* (*measured*, `phase2/gate.log`, `ctest_fast_{debug,release}.log`): 15 of 15 in
  both builds; Debug 54.46 s (budget 90), Release 34.17 s (budget 60), both the seconds of `unit_kernels_table`.
  Phase 1: 64.55 and 44.33 s. The area fell by 10 s in each build, as contract 6 expected; the entries' budget of
  15 and the two budgets of seconds stand, and `test/CMakeLists.txt` is unchanged (its comment's third of the area
  for the map path's replay is Phase 3's to read again).
- *Acceptance 2, the counts* (*measured*, `phase2/counts/`, `counts_table_*.tsv`, `counts.log`, `seq.log`):
  every suite that stays passes on both devices and at `device=all` twice. Against Phase 0 only the five suites
  above differ, by the table's numbers, and `registry` of `unit_core` by its allocator's one or two (Phase 1):
  `unit_kernels` 4,457 to 4,177 on the CPU device (280 = 206 + 70 + 3 + 1), 5,736 to 5,443 on the GPU (293 = 206 +
  83 + 3 + 1), 8,012 to 7,440 at `device=all` (572 = 412 + 153 + 6 + 1); `polar_shiftmap_accuracy` 99 to 75 and 174
  to 126. The base's one failure at `device=cpu` (`hybrid_cycle`, 1 of 48) is unchanged.
- *Acceptance 1, contract 3's digests:* **equal to Phase 0's, line for line,** in both recordings
  (`phase2/digests/digests_r1.txt` and `digests_r2.txt`, 18 lines each, `cmp` against
  `phase0/digests/digests_r1.txt`; `phase2/seq.log`, `digests.log`), by Phase 0's script and probe, unchanged.
- *Contract 4's list:* above, written first; the counts' table is its check.

**Decisions taken under delegation:**
1. *The device calls of the twelve Fourier-Bessel tests go and are not pointed at the rows.* Their subject is the
   Fourier-Bessel map itself (its cells against the residual, its evidence, its folding), which on a device goes;
   the host route keeps every one of them. The rows have their own tests of the same kinds (`test_rows_form`,
   `test_rows_ties`, `test_rows_tiles`), which contract 2 leaves as they are.
2. *`test_candidates_and_tiles` goes whole.* Pointing its permutation and repeat checks at the rows would have been
   a new test of the rows, not the same assertion on code that stays: its subject was the Fourier-Bessel graph's
   gather and particle tile.
3. *The rebuild's last assertion reads the rows at their own points,* over every cell and under the same cap: the
   same guarantee in the rows' geometry, with its plant.
4. *What only the removed tests used went with them:* `oracle_cell`, three constants and three imports of the
   table's tester, one import of the host tester. gfortran names no unused module procedure, import or constant in
   these files (the Debug build was silent with them in place), so they were found by a count of each
   file's own names (`records/scripts/unused_names.py`) and proved by the builds after their deletion. Two imports
   that were unused on the base (`PH_KFROM` in the host tester, `PH_NREFS` in the seam tester) are not this plan's
   and stay.
5. *`test_map_path` keeps `host_maps=layout == 1`* in its two calls of `set_map_path`; the argument is Phase 3's.
6. *The tests that stay on the host route keep their `dev` dummy* (now always the host route): their fixtures and
   messages read it, and their text is untouched.

**The time box** (4 h, *guessed*): not reached. The phase took 62 minutes, 40 of them the two digest recordings.

**Files changed** in Phase 2: the four testers above and this plan (Progress).

*What it means, in short:* no test runs the device's Fourier-Bessel maps any more, but for one block that waits for
Phase 3's refusal. The checks of code that stays (the two refusal procedures, the rebuild after the references
change, the lifetime of the maps' arrays) now run on the rows on both devices with the assertions they had, and the
one that reads values was shown to fail when planted. Every assertion that went is counted by name, the gate is ten
seconds shorter, and the digests are the base's.

### Phase 3: the code (2026-12-06, 19:26 to 21:15 EST, the M5 Ultra)

On the base `9e01126` with Phases 0 to 2 in the working tree; nothing committed. The rulings file was read first and
holds nothing new. Records are under
`/Users/hael/agent_runs/mlxf_map_device_removal/scratch/keep/records/phase3` (below, `phase3/`), listed with their
SHA-256 in `phase3/SHA256SUMS_phase3.txt`; the phase-start text of every file of the phase is under
`scratch/keep/phase_start/3/`. The Release executable of this phase's end is
`scratch/keep/exe/mlxf_test_exec_phase3_release`, SHA-256
`3207af65cd020d69213cedcab2680574f398e9cc696cc215b5c1aeddadcbe7e9`.

**What went, in the notes' order.** Both configurations were built with warnings as errors after each step, without
a warning (`phase3/step{1,2,3,4}_build_{debug,release}.log`), and the suites the step touched were run in Release
(`phase3/unit/step*_*.log`).

1. *The toy table's stage of candidate maps and `host_maps`* (decisions 4 and 5; `mlxf_toy_eul_prob_tab.f90`):
   `set_candidates`, `set_width_cutoffs`, `use_shiftmap`, `set_fill_stages`, `batch_map_results`, the internal
   `finish_particle_map` and `drop_maps`, with their bindings; the components `cands`, `width_cutoff`, `imap`,
   `prior_w`, `l_maps`, `batch_maps` and `l_dense`; the stage's set-up and its two refusals in `fill_tab_range`.
   `set_map_path` lost `host_maps`: SIMPLE's maps of the map path are read on the searches' host calculator, and
   the line of `set_screen_rows` that pointed them there under the rows is the rule now and went. The restore to
   `fb` after the rows' set-up went (decision 3; contract 3 holds without it, below). The callers:
   `mlxf_bench_workflow_match.f90`, `mlxf_toy_hybrid_cycle.f90`, `mlxf_polar_judged_fixture.f90` (its second call;
   the first never passed the argument) and the table's tester (two calls of `test_map_path`).
2. *The workspace's Fourier-Bessel bodies, the reductions' file and the types' components*
   (`mlxf_toy_polarft_workspace_shiftmap.f90`, 547 to 191 lines): the bodies of `prepare_maps` and `score_maps`
   with `harmonic_order`, `map_order`, `map_term_counts`, `shift_table`, `tile_maps` and `complex_directions`.
   `mlxf_toy_polarft_workspace_mapreduce.f90` is deleted (330 lines); `map_clock` was first moved, text for text,
   into `mlxf_toy_polarft_workspace_shiftmap.f90`, beside `map_seconds` (its interface in the parent is unchanged,
   and the linkage check of the static gate passes). In the parent (`mlxf_toy_polarft_workspace.f90`): the types
   `map_shared` and `map_tile`; of `polarft_workspace_map` the thirteen components Phase 0 counted (`norder`,
   `nharm` and the eleven arrays and compiled functions) and a fourteenth, `form`, which only told the two forms
   apart; the bindings `map_order` and `map_term_counts`; the interfaces of those two, of `reduce_map_tile`, of the
   three callbacks and of `map_stage_done`. What the rows share stays as it was: the grid's fields (now set in one
   place), `cell_areas`, `check_map_spec`, `check_map_block`, `drop_map`, `kill_maps`, `map_seconds`, `mstage_s`.
   The glue's `shiftmap_order_mlx` and `shiftmap_term_counts_mlx` went in this step with their stubs and
   interfaces, since they called what went; `shiftmap_term_counts` went whole and `shiftmap_order` keeps its host
   branch (decision 7).
3. *The dispatch, decision 3's refusal and `ptcl_tile`* (decisions 3 and 6): `new_shiftmap` on an MLX-backend
   calculator whose form is not the rows is refused, the map's earlier state dropped first as for every refused
   preparation: "polarft_calc%new_shiftmap: refused: the MLX backend makes the rows of shifted particles and no
   other form (set_shiftmap_form); SIMPLE's maps are the host backend's". Nothing falls back: the workspace's
   `check_map_spec` refuses a specification that is not the rows on its own ("the workspace's maps are the rows of
   shifted particles", where it refused an unknown form). The type's default form stays `fb`. `ptcl_tile` went
   from `set_shiftmap_options` (three dummies now), the calculator (`sm_ptcl_tile` and its reset in
   `mlxf_toy_polarft_core.f90`), `polarft_map_block` and `check_map_block`'s refusal of a tile below 1 (Phase 0's
   line; no test asserted it), `WORKFLOW_MATCH_MAP_TILE`, and the callers (the two benchmarks, the tester's
   `map_request` and three host tests that set a tile the host route never read).
4. *The ledgers and the code map:* `scripts/toy_mirror.txt` lost the eight lines of the removed bindings and the
   comment paragraph on the device's reductions, and five lines' reasons say what is true now (668 to 650 lines);
   `scripts/toy_seam.txt` lost the line of the deleted file (69 to 68); `AI_notes/specification/code_base_map.md` was regenerated (the
   deleted file's line out, the new `!@descr:` of the workspace's maps in).

| File | Lines before, after | Removed, added |
| --- | --- | --- |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90` | 330, deleted | 330, 0 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftmap.f90` | 547, 191 | 386, 30 |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab.f90` | 1,393, 1,187 | 269, 63 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace.f90` | 778, 668 | 122, 12 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_mlx.f90` | 165, 129 | 36, 0 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90` | 1,243, 1,225 | 32, 14 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap.f90` | 470, 453 | 24, 7 |
| `src/test/toys/polar/mlxf_toy_polarft_shiftmap_tester.f90` | 1,780, 1,793 | 12, 25 |
| `src/test/framework/mlxf_test_defs.f90` | 2,007, 2,005 | 11, 9 |
| `src/test/bench/mlxf_bench_workflow_match.f90` | 1,286, 1,286 | 5, 5 |
| `src/test/toys/mlxf_toy_hybrid_cycle.f90` | 707, 706 | 2, 1 |
| `src/test/bench/mlxf_bench_polar_table.f90`, `mlxf_toy_eul_prob_tab_tester.f90` | unchanged in length | 2, 2 each |
| `src/test/toys/polar/mlxf_polar_judged_fixture.f90`, `mlxf_toy_polarft_core.f90` | 747, 747; 435, 434 | 1, 1; 1, 0 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt`, `AI_notes/specification/code_base_map.md` | 668, 650; 69, 68; 257, 256 | 26, 8; 1, 0; 2, 1 |

1,264 lines removed and 180 added in the phase (*exact*, `diff` against the phase-start copies; a line changed in
place counts once on each side, and the restyler's realignment of the table's type counts among them). One file is
deleted and none is new. Of the table's files of this phase, these did not need an edit: `mlxf_bench_workflow.f90`,
`mlxf_toy_polarft_workspace_lifecycle.f90` and `mlxf_toy_polarft_workspace_shiftrows.f90` (`map_clock`'s callers:
its name and interface did not move), the host and seam testers, `mlxf_test_registry.f90`, `test/CMakeLists.txt`,
`test/offstate/mlxf_offstate_exec.f90` (it calls neither removed stub) and `polar.inf` (it does not name the maps).

**Decision 3's test** (the block Phase 2 left, the end of `test_rows_refusals`, on both devices): a calculator
made again is in SIMPLE's form, and its `new_shiftmap` is refused with a message that names `set_shiftmap_form`; no
map exists afterwards (the modes are refused for want of one); the rows, once their form is set, are made and
scored on that calculator; and the form set back to `fb` is refused the same way, the map of rows gone with the
refused preparation. Six assertions where the block had three (its own and the two of `prepare_half`), so the test
counts 18 a device where it counted 15, and `polar_shiftmap` 485 a device and 773 at `device=all` where Phase 2
left 482 and 767 (*measured*, `phase3_final/counts_table_*.tsv`). *Its plant* (`phase3/plants/plant_all.log`,
`records/scripts/plant_p3.sh`, a scratch copy of the final tree): with the calculator's refusal taken out, the two
assertions on the message fail on both devices (4 of 773) and nothing else does; the request ends in the
workspace's own refusal, so nothing makes a map in another form.

**The review and the two closings.** The phase was closed twice. The first closing (`phase3/`: gate, counts,
digests twice) ran on the tree as the four steps left it, and its digests are Phase 0's. While its second recording
ran, a read-only subagent compared every changed file with its phase-start copy against decisions 3 to 8. It found
no change of behaviour in what stays (the fill's control flow is the base's dense path line for line; the map path
reaches the calculators `host_maps=.true.` reached; the rows' statuses, order and fields are unchanged), nothing
removed that something still needs and no leftover import, local or constant. It found three comments that still
described what went (and an older slip of wording that is not this plan's) and one weak spot in the new block (the
rows map made before the form is set back was not
asserted, nor that it is gone after the refusal). Those were fixed (three comments reworded in
`mlxf_toy_eul_prob_tab.f90`, `mlxf_test_defs.f90` and `mlxf_toy_polarft_calc.f90`; three assertions added to the
block), and the phase was closed again on that tree (`phase3_final/`): every number below is the final tree's
unless it says otherwise. To check the mirror ledger's citation of SIMPLE's `finish_particle_map` the subagent
looked that name up in `~/src/SIMPLE` on its own; this run's instructions say SIMPLE is not read, the look-up
changed nothing here, and it is recorded for the read. Nothing in SIMPLE was written or built.

**The exit:**
- *Acceptance 3:* Debug and Release with `MLXF_WERROR=ON` after each of the four steps, no warning;
  `check_tree: passed` (`phase3_final/gate.log`), the linkage check and the ledgers' rules among its checks; both
  formatters rewrite none of the Fortran files touched. *The off-state check*
  (`scripts/check_toy_offstate.sh --jobs 12 --exec <this phase's Release executable>`, `phase3/offstate.log`,
  `phase3/offstate/`): passed; Debug and Release build without the library and without a warning and run, and the
  host route's table (135 lines), the neighbourhood tables (402) and the classic strategies' orientations (810)
  equal the executable's byte for byte.
- *Acceptance 4, the common gate* (*measured*, `phase3_final/gate.log`, `ctest_fast_{debug,release}.log`): 15 of
  15 in both builds; Debug 51.93 s (budget 90), Release 34.23 s (budget 60), both the seconds of
  `unit_kernels_table` (the first closing: 51.84 and 34.20 s). Phase 2: 54.46 and 34.17 s; Phase 0: 65.07 and
  46.16 s.
- *Acceptance 2, the counts* (*measured*, `phase3_final/counts/`, `counts_table_*.tsv`, `phase3/seq_final.log`):
  every suite that stays passes on both devices and at `device=all` twice. Against Phase 2 one suite differs,
  by the three assertions added to decision 3's block: `polar_shiftmap` 482 to 485 a device and 767 to 773 at
  `device=all`, so `unit_kernels` 4,177 to 4,180, 5,443 to 5,446 and 7,440 to 7,446 (and `registry` by its
  allocator's one at `device=cpu`). The first closing, before those three, equalled Phase 2 count for count in
  every suite (`phase3/counts_table_*.tsv`). Against Phase 0 the differences are Phase 2's, each named there, and
  these three. The base's one failure at `device=cpu` (`hybrid_cycle`, 1 of 48) is unchanged.
- *Acceptance 1, contract 3's digests:* **equal to Phase 0's, line for line,** in the final tree's two
  recordings (`phase3_final/digests/digests_r1.txt` and `digests_r2.txt`, 18 lines each, `cmp` against
  `phase0/digests/digests_r1.txt`; `phase3/seq_final.log`) and in the first closing's two (`phase3/digests/`,
  `phase3/seq.log`): four recordings without the Fourier-Bessel code, the same eighteen lines. The script and the
  probe are Phase 0's, unchanged; the probe still applies to the workflow's file as it is. So the restore to `fb`
  could go (decision 3), and `set_map_path` without `host_maps` reaches what it reached (decision 5).
- *Acceptance 5, the names* (*read*, `rg -w` over `src`, `scripts` and `test`; `phase3/names_left.txt`): `map_device`,
  `ptiles`, `suite=shiftmap`, `host_maps` and every removed procedure, type, component and constant are found
  nowhere. What is found, and why it stays:
  - `ptcl_tile` twice in `mlxf_bench_polar_table.f90`: the name of column 10 of `bench_polar_table.tsv` and the
    label of the printed line, which hold 0 (decision 8: no column moves);
  - `harmonic_order` in `mlxf_toy_polarft_shiftmap_host.f90` and in the mirror ledger's paragraph on it: the host
    route's own function, SIMPLE's;
  - `finish_particle_map` three times in `scripts/toy_mirror.txt`: SIMPLE's routine of that name, which the ledger
    cites.
  In `doc`, outside the history, the plans and the reports, four files still name what went, all of them Phase 4's
  by the file table: `docs/algorithms/13_cpu_and_gpu.md`, `docs/guides/run_workflows.md`, the roadmap and the
  notes' index (`AI_notes/notes/README.md`).
- *The tree holds no line that only the device's maps used:* the builds name nothing; a count of every touched
  file's imports and procedures against the phase-start copies finds none left without a use
  (`records/scripts/unused_names.py`), and no constant or type of `mlxf_test_defs.f90` lost its last use (four that
  have none had none on the base: `CARTFT_BOUND_REJECTED`, `CARTFT_ITERATION_LIMIT`, `CARTFT_NO_RELIABLE_UPDATE`,
  `PH_NSTATES`).

**Decisions taken under delegation:**
1. *Steps two and three share the glue's two inquiries.* `shiftmap_order_mlx` and `shiftmap_term_counts_mlx` call
   the workspace's `map_order` and `map_term_counts`, so they went with the workspace in step two for the tree to
   build; step three is the refusal, its test and `ptcl_tile`.
2. *`l_dense` went with `set_fill_stages`.* Nothing else could set it, so the fill's "no stage" and "the map path
   follows the dense score" refusals could not be reached; the dense score is unconditional, as in SIMPLE's fill.
   The compiler names no unreachable branch: this was read, and the suites and the digests are its proof.
3. *`pftc_maps` stays a component,* now always the searches' host calculator: it names the calculator of SIMPLE's
   maps in a dozen lines of the map path that are not this plan's to rewrite. Folding it into `pftc_srch` is a
   clean-up for another day.
4. *The workspace lost `form` as well* (the fourteenth component): with one form it could only ever hold the
   rows. The specification keeps its `form`, which the host route's and the workspace's checks read.
5. *The refusal sits with the other refusals of a preparation,* after the map's earlier state is dropped, and
   first among them: one rule for every refused `new_shiftmap`.
6. *`check_map_spec` changed one condition and its message:* "no such form of a map" became the refusal of every
   form but the rows. It is code that stays, and this is the one place where its behaviour is not the base's; it
   could not be reached before (the calculator refuses an unknown form in `set_shiftmap_form`) and cannot be
   reached now (the calculator refuses first), which the plant shows by taking the calculator's refusal away.
7. *`hybrid_cycle` passes no form to the table any more.* Its `refine` was read as "map or not" by everything but
   the removed argument; the benchmark already refused `map_device` for the chain.
8. *`test/CMakeLists.txt` is unchanged:* the entries' budget is 15 as before and the two budgets of seconds stand;
   its comment's sentence on the map path's replay is still what the area does.
9. *The mirror ledger's five reworded reasons and one reworded comment* say what the bindings do now; no line was
   added and no rule changed.

**The time box** (6 h, *guessed*): not reached. The phase took 1 h 50 min: about ten minutes of edits and
builds for the four steps, and two closings of fifty minutes each (forty of them the digests).

**Files changed** in Phase 3: the eighteen of the table above (one deleted) and this plan (Progress).

*What it means, in short:* the device's Fourier-Bessel maps are out of the tree: their graph, their reductions with
the three compiled callbacks, their types, their stage in the toy table and their particle tile. A device
calculator makes rows of shifted particles and refuses anything else by name; the host route's maps, the rows and
the patch are untouched, and the digests, the off-state tables and every suite say so.

### Phase 4: the record (2026-12-06, 21:15 to 22:27 EST, the M5 Ultra)

On the base `9e01126` with Phases 0 to 3 in the working tree; nothing committed. The rulings file was read first and
holds nothing new. Records are under
`/Users/hael/agent_runs/mlxf_map_device_removal/scratch/keep/records/phase4` (below, `phase4/`), listed with their
SHA-256 in `phase4/SHA256SUMS_phase4.txt`; the phase-start text of the files touched is under
`scratch/keep/phase_start/4/`. This phase changed documents only.

**The pages and the how-tos** (decision 12: what is true now, in plain words, with the measured reason; no page
offers a removed key):

| File | What changed |
| --- | --- |
| `docs/algorithms/06_polar_matching.md` | "Shift maps": the maps are built on the host route in SIMPLE's form; the device's graph of the same maps was measured (about half the 30 cores' rate; a pass 4.7 times slower in the table's refinement, 85 GB in one process) and removed, and a device calculator makes the rows and refuses another form. "On the device": the rows are the device's screen, no longer "a second form kept beside" the graph. "What stays on the host": the wait when a block's rows are read. "What was measured": the graph's rates and memory in the past tense, the host route's as they are |
| `docs/algorithms/13_cpu_and_gpu.md` | the GPU route no longer lists `refine=map_device`; the table's third row is marked as measured and since removed; the sentence under it gives the graph's cost beside the rows' (246.5 s of a pass in the one process that fit, against 2.0 s in each of three) |
| `docs/algorithms/10_kernel_forms.md`, `11_precision.md` | the compensated sums of the maps' device graph in the past tense; the pairwise tree stays as a recipe, and the host route's maps keep SIMPLE's sums |
| `docs/algorithms/05_reference_implementations.md`, `docs/algorithms/README.md` | one row and one sentence: SIMPLE's shift maps as a device graph, measured and removed, the device screening by rows of shifted particles |
| `docs/guides/run_workflows.md` | the entry of `map_device` out of the list of `refine=` |
| `docs/guides/use_from_simple.md` | the row of `new_shiftmap`, `kill_shiftmap` and `shiftmap_mode`: on the MLX backend the maps are the rows and no other form, on the host backend SIMPLE's (the row said the host backend refuses the maps). The files' table needed no edit: it lists the workspace's submodules by the ones that stay |
| `AI_notes/notes/planned/mlxf_roadmap.md` | rank 2s's row: ruled, delivered, the result |
| `AI_notes/notes/README.md` | the index's row: delivered, the report linked; the plan stays under `planned/` |
| `AI_notes/notes/completed/mlxf_map_device_removal_report.md` (new) | the report |

`test/CMakeLists.txt` (the table gives it to this phase "if the budget can fall") is unchanged: the budget of
entries is 15 as before and contract 6 keeps the budgets of seconds. Dated records (`AI_notes/history`, the plans and
reports of other runs) were not edited; the text for the history is in the report.

**Decision 13's bracket at the end** (*measured*, Release; `phase4/bracket/`: `command.txt`, `table.txt`,
`table_against_base.txt`, `machine.txt`, each arm's `.state` and `.log`, the per-part records; `p4_bracket.log`;
the script is Phase 0's, `records/scripts/bracket.sh`, unchanged). The window, three processes of ten threads, five
passes, two invocations an arm, one arm at a time, nothing else of the run's beside it:

| Arm | On the base, s a pass | At the end, s a pass | End over base | Screen, s | Searches, s |
| --- | --- | --- | --- | --- | --- |
| L1 `refine=map` | 24.86 (25.03, 24.70) | 24.68 (24.67, 24.68) | 0.993 | 13.63 | 10.89 |
| L3 `refine=map_rows` | 14.07 (14.06, 14.07) | 14.05 (14.10, 13.99) | 0.999 | 2.46 | 11.27 |
| L4 `refine=joint_rows` | 9.29 (9.25, 9.33) | 9.26 (9.25, 9.28) | 0.997 | 2.86 | 5.77 |

- *No layout is slower:* each arm is within 0.7 % of the base, inside the arms' own spread of 0.1 to 1.3 % between
  invocations. Decision 13's stop (a layout slower by more than 10 %) is far.
- *The executable:* `scratch/keep/exe/mlxf_test_exec_phase3_release`. The Release build of this phase's final tree,
  kept as `mlxf_test_exec_phase4_release`, is the same file byte for byte (SHA-256
  `3207af65cd020d69213cedcab2680574f398e9cc696cc215b5c1aeddadcbe7e9`): the phase changes no source.
- *The machine:* `MallocNanoZone` unset; no thermal or performance warning; load 1.94 before L1, 28.8 after it (the
  arm's own 30 threads), 4.2 after L4. Above 5 % CPU, none of the run's: macOS's `mediaanalysisd` (46 to 145 % of a
  core) and Spotlight's workers from L1's end on, `backupd` and `dasd` at L1's end. Recorded, not waited out. The
  base's bracket ran beside the same two system services.

**The closing records on the final tree** (`records/scripts/seq_p4.sh`, `phase4/p4_seq.log`, `phase4/seq.log`):
- *Acceptance 3:* Debug and Release with `MLXF_WERROR=ON`, no warning (`phase4/p4_build_{debug,release}.log`);
  `check_tree: passed` (`phase4/gate.log`); the off-state check passed (`phase4/p4_offstate.log`).
- *Acceptance 4, the common gate* (*measured*, `phase4/gate.log`, `ctest_fast_{debug,release}.log`): 15 of 15 in
  both builds; Debug 53.12 s (budget 90), Release 35.02 s (budget 60), both the seconds of `unit_kernels_table`.
  Phase 3: 51.93 and 34.23 s; Phase 0: 65.07 and 46.16 s.
- *Acceptance 2, the counts* (*measured*, `phase4/counts/`, `counts_table_*.tsv`): equal to the end of Phase 3
  suite for suite and count for count on `device=cpu`, `device=gpu` and twice at
  `device=all` but for `registry`'s allocator count (the executable is the same file): `unit_kernels` 4,180, 5,446
  and 7,446. The base's one failure at `device=cpu` (`hybrid_cycle`, 1 of 48) is unchanged.
- *Acceptance 1, contract 3's digests:* **equal to Phase 0's, line for line,** in both recordings
  (`phase4/digests/digests_r1.txt` and `digests_r2.txt`, 18 lines each, `cmp` against
  `phase0/digests/digests_r1.txt`; `phase4/seq.log`), by Phase 0's script and probe, unchanged. Over the run: ten
  recordings after Phase 0's two, every one equal.
- *Acceptance 5:* Phase 3's list stands for `src`, `scripts` and `test` (no source changed). In `doc`, outside the
  history, the plans and the reports, the removed names are found only in the roadmap (a plan: the rows of ranks 2r
  and 2s
  and its dated decisions) and in the notes' index, in the two rows that record the joint search's ruling and this
  removal; no page of `docs/algorithms`, `doc/how2s` or `AI_notes/policies` names them (`phase4/doc_names_left.txt`).
- *Acceptance 6:* the bracket, above.

**The release gates** (*measured*; `phase4/p4_check_embed.log`, `p4_check_install.log`, `p4_release_gate.log`,
`release_gate_*.log`): all passed on the final tree.
- `scripts/check_embed.sh --jobs 12`: passed (configured and built with `add_subdirectory`; the parent's program
  ran; the private module refused).
- `scripts/check_install.sh <the Release tree> --require-gpu`: passed (the consumer and the examples on the CPU
  device and the GPU, the lifetime checker, isolation, the refusals, the private modules, `pkg-config`).
- `scripts/release_gate.sh --allow-dirty --jobs 12`: "RELEASE GATE PASSED: 9e01126-dirty (mlx-fortran 0.1.0, mlx-c
  0.8.0), Debug and Release, on Apple M5 Ultra, 208 s": the exported tree built from scratch in both
  configurations with warnings as errors, its own fast gate and consumer check on each, `check_embed`,
  `check_fetched` and `check_toy_offstate`; no skip, a GPU device opened, no side effect in the snapshot. Its
  build directory in the repository (`build_release_gate/`, ignored by git) was deleted after its log was copied.

**Decisions taken under delegation:**
1. *The bracket ran on Phase 3's kept Release executable while the pages were edited as text,* and the final
   tree's Release build was compared with it afterwards: the same file. Had it differed, the bracket would have
   been run again.
2. *Pages 05 and the algorithms' README got a row and a sentence,* though neither named the graph before: decision
   12 asks that the pages say the maps were measured as a device graph and that the device's form is the rows, and
   those two are the summary a reader meets first.
3. *The how-to's row on `new_shiftmap` was corrected beyond the removal* (it said the host backend refuses the
   maps, which has not been so since the host route was written): the same line had to say what the MLX backend
   makes now.
4. *The past-tense numbers of the graph stay on the pages* (rates, memory, the 4.7 times): they are the measured
   reason decision 12 keeps.
5. *The plan stays in `planned/` and its status line says "launched":* the controller moves and closes it.

**The time box** (2 h, *guessed*): not reached. The phase took 1 h 15 min: 17 minutes of the bracket (the pages
written meanwhile), 50 of the closing records, 4 of the release gates.

**Files changed** in Phase 4: the ten documents of the table above (one new) and this plan (Progress).

**The run, in one table** (*measured* unless said; each phase's entry has the logs):

| Phase | Lines removed, added (`src`, `scripts`, `test`) | Gate, Release and Debug, s | `unit_kernels` at `device=all` | Digests against Phase 0 |
| --- | --- | --- | --- | --- |
| 0, the base | | 46.16, 65.07 | 8,012 | recorded twice, equal |
| 1, the callers | 491, 62 | 44.33, 64.55 | 8,012 | equal, twice |
| 2, the tests | 334, 74 | 34.17, 54.46 | 7,440 | equal, twice |
| 3, the code | 1,264, 180 | 34.23, 51.93 | 7,446 | equal, four times |
| 4, the record | none | 35.02, 53.12 | 7,446 | equal, twice |

The whole change against `9e01126` is 2,083 lines removed and 311 added in 23 files of `src` and `scripts`
(*exact*, `git diff --numstat`; the phases' sums are larger because a line touched in two phases counts in both),
one file deleted and one new (the report).

*What it means, in short:* the run did what the ruling asked and nothing else. The device's Fourier-Bessel maps are
gone with their key, their benchmark, their stage, their tests and about 1,770 lines net; the host route's maps,
the rows and the patch give the base's digests and the base's seconds; the gate is eleven seconds shorter; and the
pages say why the form was measured and dropped. What is left is the maintainer's read of the diff and the commit.
