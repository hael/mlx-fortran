# The device's Fourier-Bessel maps removed: `refine=map_device` and what only it runs (run `mlxf_map_device_removal`, M5 Ultra)

Status, 2026-12-06: planned, awaiting the maintainer's read. Drafted on his ruling at the read of the joint
search (the roadmap's decision 23, item 3: "map_device: Remove it now"; the joint search's decision 19 names a
run of its own). Decisions 1 and 2 are that ruling; decisions 3 to 14 are recommended and open to the read.
Base: the commit that holds run `mlxf_joint_search`'s result and this plan, written here at the launch. The line
numbers below are the working tree's of 2026-12-06 on `6db1f8a`.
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
12. (recommended) **The pages keep the measured reason.** `doc/algorithms` says in plain words that the
    Fourier-Bessel maps were measured as a device graph, what they cost against the rows, and that the device
    form is the rows; no page offers a removed key. Notes under `completed/` and other plans are history and are
    not rewritten; the roadmap's row and the notes' index are updated.
13. (recommended) One bracket of L1, L3 and L4 on the window (three parts of ten threads, five passes, two
    invocations an arm) on the base and at the end. A removal should move no time: the seconds are reported, and
    a layout slower by more than 10 % (*guessed*) after diagnosis is a stop.
14. (recommended) Dead code is what the compiler names: after each removal the Debug and Release builds run
    with warnings as errors, and an unused variable, dummy, import or procedure they report goes too.

Defaults taken without a question: the removed procedures' lines leave `scripts/toy_mirror.txt` and
`scripts/toy_seam.txt` (a ledger may only shrink); `doc/code_base_map.md` is regenerated; the time boxes are
*guessed*.

## 4. Not in this plan

- The rows' and the patch's code, constants and defaults (the maintainer's rulings 1, 2 and 4 of the read).
- The host route's maps, the oracle of the maps and the judged sets.
- A new step of the card session for the rows, and the visit report's items.
- `doc/history`, the controller's records and anything in SIMPLE.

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
more than half the box again. No ruling may waive: zero warnings in both builds; the off-state check; contract
3's digests; contract 4's list; SIMPLE unedited.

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
| `doc/implementation_notes/planned/mlxf_map_device_removal.md` | Progress | each |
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
| `doc/code_base_map.md` | regenerated | 1, 2, 3 |
| `doc/algorithms/05_reference_implementations.md`, `06_polar_matching.md`, `10_kernel_forms.md`, `11_precision.md`, `13_cpu_and_gpu.md`, `doc/algorithms/README.md` | decision 12 | 4 |
| `doc/how2s/how2run_workflows.md` | the keys (in Phase 1 only what a check of the static gate asks for) | 1, 4 |
| `doc/how2s/how2use_from_simple.md` | the files' table | 4 |
| `doc/implementation_notes/planned/mlxf_roadmap.md`, `doc/implementation_notes/README.md` | the row and the index | 4 |
| `doc/implementation_notes/completed/mlxf_map_device_removal_report.md` (new) | the report | 4 |

## Progress

(one entry per phase, written by the run)
