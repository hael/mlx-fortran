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
history; write the report `doc/implementation_notes/planned/mlxf_insert_host_slabs_report.md` with a commit
message.

Exit: section 6 in full; the report names every number as measured or derived, what the maintainer would lift to
SIMPLE (the loop's shape, the two constants, the one-thread rule) and what was not measured (SIMPLE itself).

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_insert_host_slabs.md` | Progress | each |
| `doc/implementation_notes/planned/mlxf_insert_host_slabs_report.md` | the report (new) | 1 |
| `src/test/toys/recon/` | the slab loop on the host route; the tester's byte checks | 1 |
| `src/test/framework/mlxf_test_defs.f90` | the slab constants | 1 |
| `src/test/bench/` | the workflow's reference line and notes, if they name the loop | 1 |
| `scripts/toy_mirror.txt` | the batch entry's line | 1 |
| `doc/policies/toy_example_policy.md` | section 8, the reconstructor's host route | 1 |
| `doc/algorithms/` | pages 7 and 13 | 1 |
| `README.md` | the comparison's table | 1 |
| `doc/code_base_map.md` | regenerated | 1 |
| `doc/history/2026-11.md` | the entry | 1 |

## 9. The queue

Part A committed, then this run, then its commit, then Part B of the workflows (which measures `insert` no more).
If the maintainer prefers Part B first, this run follows it unchanged; the two touch different files of
`src/test/toys/recon/` except the tester.

## Progress

(nothing yet)
