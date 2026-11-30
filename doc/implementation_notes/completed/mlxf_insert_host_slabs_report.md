# The toy reconstructor's CPU insertion threaded over the batch: the report

The report of the plan `completed/mlxf_insert_host_slabs.md` (run `mlxf_insert_slabs`, 2026-11-28, 18:51 to 20:12,
M5 Ultra, 30 cores, unattended). The base is `4dca8bf` with the maintainer's formatter pass, the tree of `0cd773f`
(rulings R1 and R2); the run committed nothing. The detail of each phase, with every log path, is in the plan's
Progress section; the diffs per phase are in `/Users/hael/agent_runs/mlxf_insert_slabs/review/`. Paths below are
under `/Users/hael/agent_runs/mlxf_insert_slabs/scratch/keep`. Every number says where it comes from. This is the
run's one report: its review report and the plan's report, written as two files by the run, were merged here
after it.

## 1. What was delivered

Phase 0 (`review/phase_0.diff`) changed the plan's Progress only: the common gate on the base, the base's six
times, and the floor of decision 4 frozen at 0.722 s (2.888 s / 4.0). Phase 1 (`review/phase_1.diff`) is the
change:

- `reconstructor%insert_planes_batch` on the host route inserts a batch by slabs of the expanded lattice, one owner
  each (`insert_host_slabs` and `slab_k_range` in `src/test/toys/recon/mlxf_toy_reconstructor.f90`), for teams of
  three threads and more; teams of one and two keep the plane by plane loop. `insert_plane_oversamp` keeps SIMPLE's
  loop with its colours on the host route. No public name or dummy list changed; no timer entered the class; the
  GPU route, `src/core`, `src/defs` and `build/gen` are untouched.
- The constants `REC_SLAB_THICK = 8` and `REC_SLAB_MIN_THR = 3` in `src/test/framework/mlxf_test_defs.f90`.
- The tester's `test_host_slabs` (sub-suite `reconstructor_host`): the batch entry against the planes inserted one
  by one through `insert_plane_oversamp` by one thread, with teams of 1, 2, 3, 10 and 30, in one batch and in
  batches of seven, in both halves, and the batch in reverse order as the control that must differ.
- The records: the mirror ledger's line, the toy policy's section 8, pages 7, 12 and 13, the history, the workflow
  record's `forms` line.

## 2. The numbers

Workflow `insert`, `size=bench` (box 160, 6,000 planes in batches of 500), Release, the protocol of the workflows'
plan (two invocations per mode, a third beyond 2.3 %), the one-minute load before each go 1.32 to 2.00 (*measured*).
"Stage" is `insert_planes_batch` in the profile pass; all seconds *measured* unless said.

| Setting | Before (Phase 0) | After | |
| --- | --- | --- | --- |
| 1 part, 10 threads, the stage | 2.892, 2.884 | 0.4947, 0.4937; again on the final executable 0.4949, 0.4933 | 5.8 times (*derived*); **the floor 0.722 s is met** |
| 1 part, 10 threads, the pass | 2.936, 2.959 | 0.5321, 0.5318; again 0.5344, 0.5313 | spreads 0.05 % and 0.58 % |
| 1 part, 1 thread, the stage (plane by plane) | 2.803, 2.684 | 2.693, 2.680 | unchanged, as it should be |
| 3 parts of 10 threads, the pass, CPU route | 2.387, 2.387 | 0.2276, 0.2283 | 10.5 times (*derived*) |
| 3 parts of 10 threads, the pass, with the GPU | 0.3307, 0.3332 | 0.3252, 0.3175, 0.3325 | not changed by this run; a third invocation, the first two 2.4 % apart |
| 3 parts of 10 threads, CPU / GPU | 7.19 | **0.70** | |
| `size=small` (box 64), 3 x 10, CPU / GPU | 17.0 (Part A) | 0.1282, 0.1273 / 0.2844, 0.2863 = **0.45** | |

- **Decision 2, the thickness** (one part, 10 threads, the stage, two invocations each): 4: 0.5587, 0.5561; 6:
  0.5477, 0.5491; 8: 0.4940, 0.4953. Thickness 8 is 9.8 % under 6 (*derived*), beyond the 2.3 % spread, and is the
  constant. Beside the plan's set, reported only: 12: 0.619; 16: 0.805. The prototype's best was 6: the class
  walks a real batch with its colours and symmetry copies, and the difference is the finding.
- **Decision 3, the one-thread rule**: slabs at one thread 4.512, 4.514 s; the plane by plane loop 2.693, 2.680 s:
  1.68 times faster (*derived*; the rule asked for 1.30), so the branch stays. At two threads, reported: slabs
  2.287 s, plane by plane 1.923 s, 1.19 times, so `REC_SLAB_MIN_THR = 3` is the right side of the crossing (the
  prototype had the two equal at two threads).
- **Decision 5, the flags**: the scaling flag reads 5.44 (ten threads of slabs over one thread of the plane by
  plane loop; under the flag's 6.0, the prototype's 5.6 foreseen by the plan). Slabs against their own one thread:
  9.13 (*derived*: 4.513 / 0.4942). The "slow baseline" flag is gone: 1.0 thread-millisecond per plane copy at
  three parts (*derived*: 0.1998 s x 10 / 2,000) against the limit of 9.
- **Bytes** (*exact*): `reconstructor_host` 183 of 183 assertions in Debug and Release without CTest's thread
  limit; the workflow's corrected halves have the base executable's digest at 1, 2, 3, 10 and 30 threads (box 64
  `0317B3A4CE82529C`, box 160 `E56C80C58D248FEB`), and `mode=agree` passes at each (the stored and the corrected
  halves bit for bit against the GPU's pull). Planted, the slab loop walking the planes in reverse fails 15 of the
  183 assertions and the agreement (476,319 words of the stored halves at box 64). The identity set is Phase 0's:
  364 lines, SHA-256 `e2d65e88...33dba5`.
- **The gate**: Debug and Release from scratch with warnings as errors, no warning before or after; the fast
  gate's 13 entries took 37.84 s (Debug) and 15.84 s (Release) on the base and 35.25 s and 18.42 s after
  (*measured*); `check_toy_offstate.sh --exec` passes; `MLXF_CTEST_BUDGET` is 13.

## 3. For the lift to SIMPLE

SIMPLE was not measured, and no time in this report is SIMPLE's. SIMPLE's production loop at the pin calls
`insert_plane_oversamp` once per particle; the form below needs the batch's planes and orientations in hand at
once, as the toy's batch entry has them.

**The loop's shape:**

```fortran
nslabs = (nz + THICK - 1) / THICK                      ! nz: the expanded lattice's extent along its last index
!$omp parallel do schedule(dynamic, 1) default(shared) private(...) proc_bind(close)
do isl = 1, nslabs
    zlo = lbound3 + (isl - 1) * THICK ;  zhi = min(ubound3, zlo + THICK - 1)
    do i = 1, nplanes                                  ! the batch in today's order
        do isym = 1, nsym
            do l = 0, stride - 1                       ! the colours, kept only for the order
                do h = hlo + l, hhi, stride
                    ! cut the line: z(k) = h R(1,3) + k R(2,3) is linear in k; keep k with z in zlo-1.75 .. zhi+1.75
                    do k = ka, kb
                        locz = fma(k, R(2,3), h * R(1,3)) ;  tz = nint(locz) - 1
                        if( tz > zhi .or. tz + 2 < zlo ) cycle      ! exact: no tap in this slab
                        ! the sample, its window weights and its additions as today,
                        ! but only the taps with zlo <= mz <= zhi
```

Every voxel belongs to one slab and so to one thread, which reaches it in the order of the serial loop: plane,
copy, colour, h, k. That is why the bytes are the plane by plane loop's at any team size, and why no colouring is
needed for safety any more (the colours stay only so that the order, and the bytes, are today's). Nothing is
stored per sample; a sample near a slab's face is prepared by both neighbours. The line cut is only a superset
(computed in double precision with a margin of a quarter voxel and one k at each end); the exact test on `tz`
decides, with the same `fma` as the sample's own coordinate.

**The two constants:**

- `REC_SLAB_THICK = 8` voxels: the fastest of 4, 6 and 8 at ten threads at box 160 in the class (0.557, 0.548,
  0.495 s), and of 12 and 16 tried beside them (0.619, 0.805 s). Thin slabs prepare more samples twice (a sample
  reaches 3 layers); thick slabs leave too few to balance (165 layers: 21 slabs of 8 for ten threads). It was
  tuned at one box and one team size only; at another box or with 30 threads it may move.
- `REC_SLAB_MIN_THR = 3`: below it the plane by plane loop inserts.

**The one-thread rule:** with one thread slabs cost 1.68 times the plane by plane loop (4.513 against 2.686 s),
with two 1.19 times (2.287 against 1.923 s), so one and two threads keep the old loop. In SIMPLE the same rule
needs SIMPLE's own measurement: on Linux the prototype's plane by plane loop scaled 4.2 times at ten threads
(dell2), where on the M5 it does not scale at all, so the crossing may lie higher there. The prototype's numbers
for both machines are in the plan's section 1 (`prototype/final.log`, `prototype/m5_round1.log`).

**A negative result to keep:** storing each sample's taps and weights in a pre-pass and adding from the store
(the GPU pull's shape) was slower than recomputing them, at every thread count on dell2 (the prototype's form B).

## 4. Decisions taken under delegation

1. `insert_plane_oversamp` on the host route calls the plane by plane loop directly instead of the batch entry
   with one plane, so that contract 3 holds at every team size.
2. `insert_host` is not edited. The slab loop repeats its arithmetic inline rather than sharing a helper, so that
   the kept loop's code and speed are exactly the base's (its one-thread stage: 2.686 s against Phase 0's 2.743).
3. The line cut's margin (1.75 voxels) and its flat-line threshold (1e-3 per k) are the prototype's, as private
   constants of the class (`SLAB_REACH`, `SLAB_FLAT`); they do not change a byte, only how many samples are tested.
4. The tester's reference is the planes inserted one by one through `insert_plane_oversamp` by one thread. The
   reverse order is checked twice: as a permanent control in the tester (the batch given in reverse must differ)
   and as a planted line in a scratch copy of the source (the slab loop walking the planes in reverse), which
   fails.
5. CTest runs with `OMP_THREAD_LIMIT=4`, so inside the gate the teams of 10 and 30 are capped at four. The byte
   checks at 10 and 30 threads are shown by the sub-suite run outside CTest (`phase1/bytes/final2_host_*.log`).
6. At the workflow's sizes the bytes are shown by the digest of the corrected halves against the base
   executable's at one thread, and by `mode=agree`, at the five team sizes.
7. The thickness rule was fixed before timing: the fastest of the three, 6 kept if within 2.3 % of it.
8. The thicknesses and decision 3 were timed in Release trees of source copies that differ from the repository
   in one constant (`phase1/logs/var_*_diff.txt`). Thicknesses 12 and 16 were timed beside the plan's set and are
   reported only.
9. Two threads were timed for decision 3 as well, reported only.
10. The workflow record's `forms` line (which named the colours) was changed after the timed runs, and the trees
    rebuilt from scratch. The final executable therefore differs from the timed one in that string; the floor's
    setting was measured once more on it (0.4949, 0.4933 s), and the byte checks and the identity set were run
    on it.
11. Page 12's row of the host insertion was updated (the file table's row extended); it is the page that lists
    what each identity is held to.
12. On page 13 the rows of `match` are Part A's and say so. The GPU's rate with one part (14,800 plane copies a
    second) is Part A's; it was not measured again.
13. `scripts/run_workflow.sh` is called through `bash` in the run's scripts (see section 6); its mode is not
    changed.

## 5. Deviations from the plan

- Decision 7 names "the README's table". The README has no table of numbers (its section points to page 13), so
  it is unchanged.
- The plan expected about 6 times at ten threads (the prototype) and a GPU still ahead. Measured: 5.8 times on the
  stage at one part, and at three parts the CPU route ahead of the shared GPU. Page 13's paragraph was rewritten
  from that result, as decision 7 asks, and its headline for `insert` is now 0.70.
- The code map did not change (no `!@descr:` line moved); it was regenerated and is identical.

## 6. Left open for the maintainer

- **The insertion's place in the comparison.** With three parts sharing the GPU the CPU route is now 1.4 times
  faster than the GPU pass (2.2 times at box 64); with one part the GPU led by 1.3 times in Part A's measurement.
  Whether the workflow `insert` should choose its route by the number of parts, and what the README's sentence on
  the insertion should promise, is a decision; the pages state the measurement only.
- **`scripts/run_workflow.sh` is committed without the executable bit** (mode 100644; `run_parts.sh` is 100755).
  The README's command `scripts/run_workflow.sh all ...` fails with "Permission denied" on a fresh checkout.
  Proposal: `chmod +x` in the commit of this run or the next. (Set after the run, in the commit `bf12ef8`.)
- **The thickness at other sizes.** Tuned at box 160 and ten threads only. A rule in layers per thread (165
  layers / 10 threads gives about 2 slabs per thread at 8) may serve SIMPLE better than a constant.
- **The one-thread cost of slabs** (1.68 times) comes from samples prepared twice and from the per-sample test;
  it was not attacked, since the plane by plane loop serves small teams.
- **The small stages are not threaded** (gathering, compression, correction): they are now about 11 % of the CPU pass at
  three parts and carry the scaling flag.
- **A proposal for the skill's `references/testing.md`** (not edited): "CTest runs with `OMP_THREAD_LIMIT=4`; a
  check that needs a larger team is also run once outside CTest, and its log kept."
- **SIMPLE** itself: not measured, not edited.

## 7. Files

Changed: `src/test/toys/recon/mlxf_toy_reconstructor.f90`, `src/test/toys/recon/mlxf_toy_reconstructor_tester.f90`,
`src/test/framework/mlxf_test_defs.f90`, `src/test/bench/mlxf_bench_workflow_insert.f90`, `scripts/toy_mirror.txt`,
`doc/policies/toy_example_policy.md`, `doc/algorithms/07_projection_and_insertion.md`,
`doc/algorithms/12_determinism.md`, `doc/algorithms/13_cpu_and_gpu.md`, `doc/history/2026-11.md`,
`doc/implementation_notes/completed/mlxf_insert_host_slabs.md`.

New: `doc/implementation_notes/completed/mlxf_insert_host_slabs_report.md` (this report).

## 8. Commit message

```
The toy reconstructor's CPU insertion threaded over the batch (run mlxf_insert_slabs, roadmap rank 2j)

The host route of reconstructor%insert_planes_batch cuts the expanded lattice along its last index into slabs
of REC_SLAB_THICK = 8 voxels, one owner each; an owner walks the batch in SIMPLE's order and adds only its
slab's voxels. The bits are the plane by plane loop's at 1, 2, 3, 10 and 30 threads, at the fixture's sizes and
at box 64 and 160 of the workflow; the identity set is unchanged. Teams under REC_SLAB_MIN_THR = 3 threads keep
the plane by plane loop (1.68 times faster than slabs at one thread); insert_plane_oversamp keeps SIMPLE's loop.

One part, box 160, 6,000 planes, ten threads: the insertion stage 2.888 s before, 0.494 s after (floor 0.722).
Workflow insert at 3 x 10: 0.228 s a pass on the CPU route, 0.325 s with the shared GPU (ratio 0.70, was 7.2
against the unthreaded baseline); 0.45 at box 64. Pages 7, 12 and 13, the toy policy, the mirror ledger and the
history say so. SIMPLE was not measured.

New file:
  doc/implementation_notes/completed/mlxf_insert_host_slabs_report.md
```
