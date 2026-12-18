# The toy reconstructor's CPU insertion, threaded over the batch

**Status:** drafted 2026-11-28 on the maintainer's "Toy first" and ruled as recommended by him the same day
("Rule as recommended"). One run,
`mlxf_insert_slabs`, on the M5 Ultra, after Part A of `mlxf_cpu_gpu_workflows.md` is committed and before Part B.

**Base:** the commit that holds Part A's result and this plan (its parent is `da6a932`); Phase 0 records its
hash. SIMPLE is read at the mirror's pin, `28c753993`, for names and loop order only.

## 1. Why

The workflow `insert` (Part A) showed that the toy's CPU insertion gains nothing from its team: one part at the
bench size takes 2.719 s per pass with 1 thread and 2.925 s with 10 (*measured*, Part A, Phase 2). The loop is
SIMPLE's `insert_plane_oversamp`: a parallel region per plane, and inside it one work-sharing loop per colour of
h lines. The maintainer asked for the toy's CPU route to be changed first, SIMPLE's after: "Toy first"
(2026-11-28), on the question whether he should measure SIMPLE's insertion before the toy is changed.

A standalone prototype (plain Fortran, synthetic planes, box 160, batches of 500 planes, the toy's arithmetic)
separated the cause and tried the remedy. Seconds per batch, median of 5 after a warm pass, all *measured*:

| Form | M5, 1 thread | M5, 10 threads | dell2, 1 thread | dell2, 10 threads |
| --- | --- | --- | --- | --- |
| A: a region per plane, a loop per colour (today's) | 0.215 | 0.240 | 0.416 | 0.100 |
| A2: one region per batch, a loop per colour | 0.214 | 0.200 | 0.416 | 0.097 |
| C: slabs of the volume, one owner each, no stored samples | 0.334 | 0.039 | 0.579 | 0.094 |
| B: C with the samples stored by a pre-pass | not run | not run | 0.700 | 0.124 |

- On the M5 today's form does not scale (0.89 at 10 threads; 1.8 at 4, then worse), and the OpenMP wait policy
  changes nothing (`active` 0.241 s, `passive` 0.243 s at 10 threads). On Linux the same loop scales 4.2 times at
  10 threads of dell2's mixed cores.
- Form C is 6.2 times faster than today's form at 10 threads on the M5 and scales 8.6 times against its own one
  thread. At one thread it is 1.55 times slower than today's form; the two meet at 2 threads (0.167 against
  0.165 s).
- Every form gave the bytes of form A at one thread, for the lattice and the density, at every thread count on
  both machines; a control with the planes walked in reverse differs in about 157,000 words.

The prototype and its logs are outside version control, in `build/insert_proto/` of the maintainer's checkout
(`insert_proto.f90`, `final.log` for dell2, `m5_round1.log` for the M5); Phase 0 copies them into the run's keep
folder.

## 2. Contract

1. The toy's batch entry on the host route, `reconstructor%insert_planes_batch` with `l_mlx` false, inserts a
   batch with its threads working across the batch, not inside one plane.
2. Its bytes are today's: the lattice and the density equal, word for word, what the per-plane loop gives for the
   same batch at one thread, at every thread count.
3. `insert_plane_oversamp`, the one-plane entry that mirrors SIMPLE's, keeps SIMPLE's loop with its colours. The
   GPU route is not touched.
4. No change of any public name or dummy list; no timer in the class.

### What the check found (2026-11-28, at `da6a932` with Part A's result applied)

- `insert_planes_batch` on the host route calls `insert_host` once per plane; `insert_host` opens the parallel
  region and walks the colours (`src/test/toys/recon/mlxf_toy_reconstructor.f90`). Callers of the batch entry:
  `mlxf_toy_matcher_3drec`, `mlxf_bench_reconstructor`, `mlxf_bench_workflow_insert`, the tester.
- The tester already holds the batch entry to the one-plane entry (a batch inserted whole against its first
  plane through `insert_plane_oversamp` and the rest as a batch).
- `scripts/toy_mirror.txt` lists `insert_planes_batch` as an addition of the toy; SIMPLE's production loop,
  `simple_matcher_3Drec`, calls `insert_plane_oversamp` once per particle.
- The identity set covers the host insertion's sums; with the bytes kept it does not move.

## 3. Decisions and rulings

Ruled as recommended by the maintainer, 2026-11-28 ("Rule as recommended").

1. **The form is the prototype's C.** The expanded lattice is cut along its last index into slabs of
   `REC_SLAB_THICK` voxels. One `omp parallel do schedule(dynamic, 1)` runs over the slabs of a batch. A slab's
   thread walks the batch in today's order (plane, symmetry copy, colour of h, h ascending within the colour, k
   ascending), clips each line's k range to the samples whose window can reach the slab, and adds only the voxels
   inside its slab, with the same `ieee_fma` per addition. Nothing is stored per sample.
2. **Slab thickness 6** (*measured*: the prototype's best at 10 threads; 4 was best at 16 on dell2, 16 too coarse
   to balance). Phase 1 times 4, 6 and 8 in the class at 10 threads and keeps the fastest as the named constant.
3. **One thread and two keep the per-plane loop.** A team of fewer than `REC_SLAB_MIN_THR` = 3 threads inserts
   plane by plane with SIMPLE's colours (1.55 times faster than slabs at one thread, equal at two, *measured* in
   the prototype). This is a second path for one computation; it stands only if Phase 1 measures the per-plane
   loop at least 1.30 times faster than slabs at one thread in the class. Otherwise slabs serve every team size.
4. **The floor:** at one part, the bench size, 10 threads, the stage `insert_planes_batch` of the workflow's CPU
   pass takes at most 0.72 s, a quarter of Phase 0's time for it (2.876 s in Part A; *derived*: the prototype's
   6.2 times with room for the class's packing of rows and its two halves, the divisor 4.0 *guessed*). Phase 0
   measures the base again and freezes the floor as that time over 4.0.
5. **The flags are reported, not gated.** With decision 3 the scaling flag compares 10 threads of slabs with one
   thread of the faster per-plane loop (5.6 in the prototype, under the flag's 6.0), so the page says which loop
   each number is.
6. **Timing protocol:** Part A's (decision 12 there, with the idle condition of a one-minute load of at most 2.0,
   waited for up to 30 minutes and recorded), and Part A's frozen spread of 2.3 %.
7. **The workflow is measured again:** `insert` at 3 x 10, bench and small, both modes; pages 7 and 13 and the
   README's table take the new rows, and page 13's paragraph on the weak baseline is rewritten from the result.
8. **The mirror:** the batch entry stays an addition of the toy; its ledger line and the toy policy's section 8
   say that the host batch entry is threaded over slabs and that SIMPLE has no such loop at the pin. The pin does
   not move.

## 4. Not in this plan

SIMPLE's code (the maintainer lifts the form over himself). The GPU route and its kernels. The stored pre-pass
(form B: slower at every thread count). The one-plane entry's threading. The other workflows.

## 5. Change types and gates

| Phase | Change | Gate |
| --- | --- | --- |
| 0 | none | the common gate; the base's times twice; the floor frozen |
| 1 | identical bytes, faster | byte identity against the per-plane loop at 1, 2, 3, 10 and 30 threads; the identity set; the floor |

## 6. Acceptance

- Bytes: the batch entry's lattice and density equal the per-plane loop's at one thread, word for word, at 1, 2,
  3, 10 and 30 threads, at the fixture's sizes and at box 64 and 160 of the workflow (`mode=agree` stays bit for
  bit against the GPU route). A planted change of order (the batch walked in reverse) fails the check.
- The identity set (364 lines, SHA-256 `e2d65e88...33dba5`) is Phase 0's bytes.
- Decision 4's floor is met in two interleaved invocations within the frozen spread.
- The common gate: Debug and Release built from scratch with `-DMLXF_WERROR=ON`, zero warnings; the static gate
  and both fast gates; `check_toy_offstate.sh --exec`; the formatters on every touched Fortran file;
  `MLXF_CTEST_BUDGET` stays 13.

## 7. Common rules and stop conditions

The run builds in its own trees by the recipe of its prompt, commits nothing and edits only what the file table
gives its phase. It stops, with a report and a recommendation, when: a byte differs from the per-plane loop's and
the cause is not found in one attempt; the floor of decision 4 is missed; the identity set moves; the machine
cannot be made idle within 30 minutes; a warning cannot be removed without changing arithmetic.

No ruling may waive: zero warnings, the byte identity, the identity set, the off-state check.

## 8. Phases

### Phase 0: the base

Build Debug and Release from scratch, run the common gate, record the base's hash and `git status --short`. Copy
the prototype and its logs into the keep folder. Measure the workflow `insert`, `mode=cpu`, bench, at one part
with 1 and with 10 threads, and at 3 x 10 in both modes, twice each. Freeze the floor of decision 4.

Exit: the gate passes; the identity set is the plan's; the six times and the frozen floor are in Progress.

### Phase 1: slabs

Write the slab loop behind `insert_planes_batch` on the host route (decisions 1 to 3), with the constants in
`mlxf_test_defs`. Add the byte checks and the planted reverse order to the reconstructor's tester. Time the three
thicknesses and decision 3's comparison; keep or drop the per-plane branch by its rule. Measure by decision 7.
Update the mirror ledger's line, the toy policy, pages 7 and 13, the README's table, the code map and the
history; write the report `AI_notes/notes/completed/mlxf_insert_host_slabs_report.md` with a commit
message.

Exit: section 6 in full; the report names every number as measured or derived, what the maintainer would lift to
SIMPLE (the loop's shape, the two constants, the one-thread rule) and what was not measured (SIMPLE itself).

### File table

| Path | What | Phases |
| --- | --- | --- |
| `AI_notes/notes/completed/mlxf_insert_host_slabs.md` | Progress | each |
| `AI_notes/notes/completed/mlxf_insert_host_slabs_report.md` | the report (new) | 1 |
| `src/test/toys/recon/` | the slab loop on the host route; the tester's byte checks | 1 |
| `src/test/framework/mlxf_test_defs.f90` | the slab constants | 1 |
| `src/test/bench/` | the workflow's reference line and notes, if they name the loop | 1 |
| `scripts/toy_mirror.txt` | the batch entry's line | 1 |
| `AI_notes/policies/toy_example_policy.md` | section 8, the reconstructor's host route | 1 |
| `docs/algorithms/` | pages 7 and 13; page 12's row of the host insertion (the new check) | 1 |
| `README.md` | the comparison's table | 1 |
| `AI_notes/specification/code_base_map.md` | regenerated | 1 |
| `AI_notes/history/2026-11.md` | the entry | 1 |

## 9. The queue

Part A committed, then this run, then its commit, then Part B of the workflows (which measures `insert` no more).
If the maintainer prefers Part B first, this run follows it unchanged; the two touch different files of
`src/test/toys/recon/` except the tester.

## Progress

### Phase 0, the base (2026-11-28, 18:51 to 19:12, local M5 Ultra; run `mlxf_insert_slabs`)

- **Base:** `4dca8bf0c6cd14cb86c985f6906f1e5d28797d07` (ruling R1 of the run, applied here for the first time: the
  base is this plan's commit, whose parent `247239c` holds Part A's result and whose grandparent is `da6a932`; the
  "its parent is `da6a932`" of this plan's head was written before the two commits were made). The maintainer's
  uncommitted formatter pass is part of the base (R1): 29 files, listed by `git status --short` in
  `scratch/keep/phase0/base_status.txt` (paths here are under `/Users/hael/agent_runs/mlxf_insert_slabs`). The base
  was built and measured with it.
- **Machine** (*measured*): Apple M5 Ultra, 30 cores; Homebrew GCC 16.2.0, CMake 4.5.1; MLX 0.32.4 (Homebrew);
  `unit_core` sees 1 GPU device (`scratch/keep/phase0/logs/unit_core_release.log`, 216 of 216 assertions).
- **Files changed:** this plan only (this entry).
- **Exit items:**
  - The gate passes. Debug and Release built from scratch by the run's recipe in `scratch/build_{Debug,Release}`
    with `-DMLXF_WERROR=ON`, 0 warnings (`scratch/keep/phase0/logs/build_{Debug,Release}.log`); the static gate
    passed and the fast gate ran 13 of 13 in both (Debug 37.84 s, Release 15.84 s, *measured*;
    `logs/fast_gate_{Debug,Release}.log`); both installs rc 0 (`logs/install_*.log`); `MLXF_CTEST_BUDGET` is 13.
    `check_toy_offstate.sh --exec` rc 0, inside the identity run (`scratch/keep/phase0/identity/offstate.log`).
  - The identity set is the plan's: 364 lines, SHA-256
    `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*), 14 invocations rc 0, Release,
    made with `scratch/keep/tools/identity.sh` (K7's, paths changed; `scratch/keep/phase0/identity/`).
  - The prototype and its logs are in `scratch/keep/prototype` (8 files, copied unchanged).
  - The six times (`scratch/keep/phase0/timing.sh` through `scripts/run_workflow.sh insert size=bench`, Release,
    one call, 18:58 to 19:11; `timing.log`, the invocations under `table/runs`, the summary in
    `table/BENCH/WORKFLOW_SUMMARY.md`). The one-minute load before each of the 8 goes was 1.63 to 1.96
    (*measured*, R2's condition met without a wait beyond 90 s). Every number *measured*; seconds per pass, each
    invocation, then the stage `insert_planes_batch` of each invocation's profile pass (the slowest part's):

    | Setting | Mode | Pass, two invocations (s) | Headline (s) | Spread | `insert_planes_batch` (s) | Summary's stage (s) |
    | --- | --- | --- | --- | --- | --- | --- |
    | 1 part, 1 thread | cpu | 2.748, 2.790 | 2.769 | 1.54 % | 2.803, 2.684 | 2.743 |
    | 1 part, 10 threads | cpu | 2.936, 2.959 | 2.947 | 0.78 % | 2.892, 2.884 | 2.888 |
    | 3 parts, 10 threads | cpu | 2.387, 2.387 | 2.387 | 0.01 % | 2.353, 2.363 | 2.358 |
    | 3 parts, 10 threads | gpu | 0.3307, 0.3332 | 0.3320 | 0.75 % | 0.264, 0.292 | 0.278 |

    Every mode's two invocations lie within the frozen 2.3 %, so no third ran. Ratio at 3 x 10: 7.19 (Part A:
    7.14 and 7.41). Flags as in Part A: `insert_planes_batch` "weak scaling" (0.95) and "slow baseline" (1.31 of
    the reference). The summed median rate with the GPU at 3 x 10, 18,712 and 18,805 plane copies per second,
    lies inside Part A's frozen 18,460 to 19,540.
  - **The floor of decision 4, frozen: 0.722 s** (*derived*: 2.888 s / 4.0). At one part, `size=bench`, 10
    threads, `mode=cpu`, the stage `insert_planes_batch` as `WORKFLOW_SUMMARY.tsv` reports it over a mode's
    invocations (the median of the invocations' profile-pass seconds, the figure Part A's 2.876 s is) takes at
    most 0.722 s. The plan's 0.72 s was this quotient from Part A's time; the base measured again gives 2.888 s
    (0.4 % above Part A's).
  - No edit outside this plan: `git status --short` equals `base_status.txt` plus this file.
- **Decisions taken under delegation:**
  - The six times come from one call of `timing.sh`: `run_workflow.sh` with `mode=cpu` at one part with 10 threads,
    then with 1 thread, then both modes at 3 x 10 (CPU, GPU, CPU, GPU), two invocations each by its own protocol
    (decision 6). The one-part runs came first so that the three-part split had its memory prediction without a
    seed invocation.
  - The floor's definition (the summary's stage figure over 4.0, three decimals) was written in the journal
    before the timed call.
  - `scripts/run_workflow.sh` is committed without the executable bit (mode 100644; `run_parts.sh` is 100755), so
    a first call of `timing.sh` ended with "Permission denied" three times before any process started
    (`timing_try0_not_executable.log`: nothing was measured). `timing.sh` then called it through `bash`. The
    file's mode is not changed here (it is not this phase's file); it goes to the report as a finding, since the
    README's command is the bare path.
- **What it means, in short:** the base builds cleanly, its gates and its identity set are the plan's, and the
  workflow's times are Part A's within 1 %: the CPU insertion takes 2.74 s with one thread and 2.89 s with ten at
  one part, and the GPU is 7.2 times faster at three parts of ten threads. Phase 1's slab loop has to bring the
  ten-thread stage to 0.722 s or less.

### Phase 1, slabs (2026-11-28, 19:13 to 20:12, local M5 Ultra; run `mlxf_insert_slabs`)

- **Base:** as Phase 0 (`4dca8bf` with the formatter pass, R1). Ruling R2 of the run, applied here: the formatter
  pass was committed in the maintainer's checkout as `0cd773f` after the launch; nothing changes for the run, and
  the base's tree is that commit's. Paths below are under
  `/Users/hael/agent_runs/mlxf_insert_slabs/scratch/keep/phase1`. The floor: 0.722 s (Phase 0).
- **Files changed:** `src/test/toys/recon/mlxf_toy_reconstructor.f90` (`insert_host_slabs`, `slab_k_range`, the
  branch in `insert_planes_batch`, `insert_plane_oversamp` straight to the plane by plane loop on the host route);
  `src/test/framework/mlxf_test_defs.f90` (`REC_SLAB_THICK`, `REC_SLAB_MIN_THR`);
  `src/test/toys/recon/mlxf_toy_reconstructor_tester.f90` (`test_host_slabs`);
  `src/test/bench/mlxf_bench_workflow_insert.f90` (the record's `forms` line); `scripts/toy_mirror.txt`;
  `AI_notes/policies/toy_example_policy.md` (section 8); `docs/algorithms/07_projection_and_insertion.md`,
  `12_determinism.md` (one row) and `13_cpu_and_gpu.md`; `AI_notes/history/2026-11.md`; new
  `doc/implementation_notes/planned/mlxf_insert_host_slabs_report.md` and
  `AI_notes/notes/completed/mlxf_insert_host_slabs_report.md` (merged after the run into the one report
  under `completed/`, on the maintainer's remark that there were two); this plan (the file table's two rows, this
  entry). `AI_notes/specification/code_base_map.md` was regenerated and is identical. `README.md` is unchanged (below).
- **Exit items (section 6):**
  - **Bytes** (*exact*), shown before the first timed pass and again on the final build. The sub-suite
    `reconstructor_host` without CTest's thread limit: 183 of 183 assertions in Debug and Release
    (`bytes/final2_host_{Debug,Release}.log`; the base has 159): one batch and batches of seven planes, with teams
    of 1, 2, 3, 10 and 30, in both halves, equal the planes inserted one by one through `insert_plane_oversamp`
    by one thread, word for word, lattice and density; the batch in reverse order differs. At the workflow's
    sizes (`bytes/workflow_bytes.sh`, `bytes/wf_final2/`, `final_checks.log`): the digest of the corrected halves
    is the base executable's at one thread (`scratch/keep/base_exec`) with 1, 2, 3, 10 and 30 threads, box 64
    `0317B3A4CE82529C` and box 160 `E56C80C58D248FEB`, and `mode=agree` passes at each (stored and corrected
    halves bit for bit against the GPU route). **The planted reverse order** (the slab loop's planes walked from
    the last to the first, in a scratch copy: `logs/var_plant_diff.txt`) fails 15 of 183 assertions
    (`bytes/host_var_plant.log`: 2,777 and 2,778 voxels of the two halves) and the agreement at box 64 (476,319
    words of the stored halves; `bytes/agree_plant_small_10.log`).
  - **The identity set** is Phase 0's bytes: 364 lines, SHA-256
    `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*), 14 invocations rc 0;
    `check_toy_offstate.sh --exec` rc 0 (`identity/`, on the final build).
  - **The floor is met** (*measured*; `timing_final.sh`, `timing_final.log`, `table/`): one part, `size=bench`, 10
    threads, `mode=cpu`, the stage `insert_planes_batch` 0.4947 and 0.4937 s in the two invocations (the summary's
    0.4942 s) against 0.722 s; the passes 0.5321 and 0.5318 s, 0.05 % apart (2.3 % allowed). On the final
    executable once more (`confirm/`): 0.4949 and 0.4933 s, passes 0.5344 and 0.5313 s (0.58 %).
  - **The common gate** on the final source (`logs/p1c_*`): Debug and Release from scratch with
    `-DMLXF_WERROR=ON`, 0 warnings; the static gate and the fast gate 13 of 13 in both (Debug 35.25 s, Release
    18.42 s; the phase's earlier builds 35.17 and 16.08 s, 37.47 and 15.34 s); installs rc 0; the formatters on
    the four touched Fortran files (no rewrite); `scripts/check_tree.sh` passed after the last edit;
    `MLXF_CTEST_BUDGET` is 13.
  - **The report** names every number's origin, what would be lifted to SIMPLE and what was not measured
    (`mlxf_insert_host_slabs_report.md`, section 3).
- **The measurements** (all *measured*, Release, `run_workflow.sh`'s protocol, the one-minute load before each go
  1.32 to 2.00; the stage is `insert_planes_batch`, two invocations each):
  - Decision 2 (`timing_thick.sh`, `thick/`), one part, 10 threads: thickness 4: 0.5587, 0.5561 s; 6: 0.5477,
    0.5491 s; 8: 0.4940, 0.4953 s. **`REC_SLAB_THICK = 8`** (9.8 % under 6, *derived*). Beside the plan's set,
    reported: 12: 0.619 s; 16: 0.805 s.
  - Decision 3, one part, one thread: the plane by plane loop (the final build) 2.693, 2.680 s; slabs (the build
    whose slabs serve every team, `logs/var_m1t8_diff.txt`, `dec3_slabs/`) 4.512, 4.514 s: the plane by plane
    loop is 1.68 times faster (*derived*; 1.30 asked). **The branch stays, `REC_SLAB_MIN_THR = 3`.** With two
    threads, reported: 1.923 s against 2.287 s (`dec3_perplane/`, `dec3_slabs/`).
  - Decision 7 (`table/BENCH/WORKFLOW_SUMMARY.md`, `table_small/BENCH/WORKFLOW_SUMMARY.md`), seconds per pass:

    | `insert`, `nparts=3 nthr=10` | CPU route | With the GPU | CPU / GPU |
    | --- | --- | --- | --- |
    | `size=bench`, the pass | 0.2276, 0.2283 (0.228) | 0.3252, 0.3175, 0.3325 (0.3252) | **0.70** |
    | `size=bench`, `insert_planes_batch` | 0.1998 | 0.2816 | 0.71 |
    | `size=small`, the pass | 0.1282, 0.1273 (0.1277) | 0.2844, 0.2863 (0.2853) | **0.45** |

    The GPU's first two invocations at `size=bench` were 2.4 % apart, so the script ran a third; all three are
    reported. Summed median rates at `size=bench`: 27,077 and 26,758 plane copies per second on the CPU route,
    19,329, 19,579 and 19,435 with the GPU (inside Part A's frozen range but the second, 0.2 % above it).
  - Decision 5, the flags, reported: scaling 5.44 (ten threads of slabs over one thread of the plane by plane
    loop: 2.686 / 0.4942, under 6.0); slabs over their own one thread 9.13 (*derived*); the slow-baseline flag
    is gone (1.0 thread-millisecond per plane copy at three parts, *derived*, against 9).
- **Decisions taken under delegation** (each with its reason in the report, section 4):
  - `insert_plane_oversamp` calls the plane by plane loop directly on the host route (contract 3 at every team
    size); `insert_host` is unedited and the slab loop repeats its arithmetic inline.
  - The line cut's margin and threshold are the prototype's, private constants of the class.
  - The tester's reference, its teams, and the reverse order both as a permanent control and as a planted line.
  - CTest caps a team at four threads; the checks at 10 and 30 are shown outside CTest.
  - The thickness rule (6 kept within 2.3 % of the fastest) and the timing scripts were fixed in the journal
    before the timed passes; the variants are source copies differing in one constant.
  - Thicknesses 12 and 16 and the two-thread comparison were measured beside the plan's and are reported only.
  - The record's `forms` line was changed after the timed runs; the trees were rebuilt from scratch, the bytes
    and the identity set checked again, and the floor's setting measured once more on the final executable.
  - Page 12's row was updated and the review report added (the file table's rows extended first).
  - `README.md` has no table of numbers, so decision 7's "the README's table" has nothing to take; unchanged.
  - Page 13's rows of `match` and the GPU's one-part rate are Part A's and are said to be.
- **What it means, in short:** the toy's CPU insertion now uses its team: ten threads insert a part's 6,000
  planes in 0.49 s where they took 2.89 s, to the same bits, and the floor is met with room. The price is paid
  only where it is not charged: one and two threads keep the old loop, which is faster there. With that CPU route
  the workflow's ratio turns over: three parts of ten threads are 1.4 times faster on the CPU alone than with the
  GPU they share (2.2 times at box 64), so Part A's 7.4 measured the unthreaded baseline, not the GPU's worth for
  this step. The lift to SIMPLE is the loop's shape and two constants; SIMPLE's own insertion was not measured.
