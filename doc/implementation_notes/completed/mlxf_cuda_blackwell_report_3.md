# Report of the first session on a Blackwell card (`mlxf_cuda_blackwell`, roadmap rank 5c): the third visit

Plan: [`mlxf_cuda_blackwell.md`](../planned/mlxf_cuda_blackwell.md), section 11 (decisions 30 to 35); its Progress
holds the visit's entry. The earlier reports: [first visit](mlxf_cuda_blackwell_report.md),
[second visit](mlxf_cuda_blackwell_report_2.md).
Run on `fwl-c143206` (the earlier visits' host and card: Oracle Linux 8.10, two Xeon Platinum 8268, 96 logical cores,
251 GB; one RTX PRO 5000 Blackwell, 48 GB, driver 580.105.08, PCIe generation 3, also the desktop's card),
2026-12-07 00:20 to 03:00, at `2f474dc` on `main` (a descendant of `9e01126`; one uncommitted line of the history
file, which no build reads). CUDA MLX 0.32.4 and mlx-c 0.8.0 in `.deps/install-cuda`, GNU Fortran 15.2.0, Python 3.12
for the build's scripts. One command, `scripts/work_visit.sh out=$HOME/mlxf_evidence/cuda_blackwell/2026-12-07_visit3`,
ran decision 30's steps (a) to (d); what ran by hand after it is in `after/` and `commands.txt` of the same directory,
packed as `2026-12-07_visit3.tar.gz` beside it.

The host was quiet but for a security scanner (`nessus-agent`, about 9 % of one core); every load above 2 in the logs
is the visit's own parts. The M2 Ultra at work ran its gates (decision 34) the same night at the same commit, by
`scripts/work_visit.sh` (`$HOME/mlxf_evidence/m2_gates/2026-12-07_0049/`, packed as `2026-12-07_0049.tar.gz`).

Written on the card at the end of the visit and committed by Hans; completed on the M5 from the two archives (the
M2's gates, rule `devquery`'s change, and further numbers of the evidence: section 2's items 2, 3 and 7, section
3's last paragraph, section 7's notes for rank 4, section 10).

## 1. Findings for the M5

What on this platform contradicts an assumption a Mac design makes today, each with its number (*measured* unless
marked).

1. **Memory management decides performance on the NVIDIA card; it has to be designed, not left to MLX.** On the M5's
   unified memory a part's device memory is cheap and parts are chosen for the CPU; on a 48 GB discrete card a
   part's share of the card is what limits the part count, and the part count is the main throughput lever (the
   second visit: six `match` parts gave 3.7 times one part's rate). Under the rows' forms this visit's parts are
   large, so few fit and the workflow loses both the card's concurrency and the host's cores:
   - *A part's share of the card* (`nvidia-smi`, sampled once a second) under each form of `match` at `size=bench`:
     `joint_rows` on the window 17.4 GB (MLX's peak 13.7 GB), `map_rows` on the window 16.2 GB (12.3), `map_rows` on
     the disk 11.3 GB (10.6), against the classic `map` 4.7 GB (4.2) on the window and 3.4 GB (3.0) on the disk. The
     M5 had a `match` process under the rows at 12.4 GB of MLX memory.
   - *What fits:* the guard of `run_parts.sh` refuses six and three `joint_rows` parts on the window (103.1 and 51.5
     GB predicted, above 0.8 of the 49 GB free) and six `map_rows` parts on the disk (68.1 GB). The part counts found:
     **2 on the window, 3 on the disk**, of 8 threads each. The M5's brackets ran 3 parts of 10 threads.
   - *What it costs:* two parts of eight threads use 16 of the host's 96 cores. The window's host stage (`refine`,
     the shift searches on the CPU) takes 32.3 s a pass under `map` and `map_rows` at two parts; `joint_rows`, which
     moves those searches to the card, takes 6.5 s. The window's passes: `joint_rows` 9.71 s (the M5 9.2),
     `map_rows` 35.1 s (13.9), `map` 87.4 s (24.7). The classic `map` would fit about eight parts by its share
     (4.7 GB) but ran at two, the count `joint_rows` admits (the bracket's like-for-like rule), so its row is not its
     best on this card.
   - *MLX's cache is a large part of a share, and only one form releases it.* The screen's sweep at one part holds
     13.1 to 14.5 GB of cache beside 10.5 to 11.4 GB of arrays on the window; a `map_rows` part ends with 13.1 GB of
     cache on the window and 8.2 GB on the disk. `joint_rows` releases it around a block's device searches
     (`drop_device_cache`) and ends at 0, yet its share still stands 3.7 GB above its arrays' peak, against 0.5 GB for
     `map` (the CUDA context and what the cache holds between releases).
   - *The tiles were sized for the Mac.* The rows' tile is 1 GiB of rows and the patch's 64 searches whatever the
     part count; nothing in a part knows how much of the card it may hold. On the card the bytes a part may use are
     the card's memory divided among the parts, and that number, not a fixed tile, should size the tiles and cap the
     cache (section 8).

2. **The fast gate grew past three times its budget on this host:** 139.0 s for the 15 entries (budget 60 s; the
   second visit's addendum 43.8 s), `unit_kernels_table` alone 140 s. Of it `eul_prob_tab` takes 64.6 s (630
   checks: the map path's replay at layouts 0 to 4 on both devices since `b449d00`) and `polarft_objfun` 33.4 s.
   The M5's gate did not show this, since its table part ran in 32 s at the second visit's base.

3. **The judged screen did not run on CUDA as the tree stood:** `eul_prob_tab_screen_judged` skipped with "needs
   FFTW and the GPU" because it asked for Metal (`mlx_metal_is_available`), not for a GPU; its comment says "on the
   GPU", and passed with 0 assertions in 0.07 s. Changed to `gpu_present()` (section 3; it runs what it ran on a
   Mac). On the card both grids are then admitted with the M5's counts to within a few pairs (section 2, item 4).
   Rule `devquery` did not catch the Metal query used for a GPU; it does since the read (section 3).

4. **The window's screen at a pool of 1,466 is slower than at 2,500 on the card:** 19.2 s a pass against 13.0 s
   (one part of 8), its width stage 10.7 s against 4.4 s (2.1e-6 s a pooled pair against 8.8e-7). The M5's pass
   rises with the pool (10.44 and 12.04 s). Not diagnosed. Nor is the other thing the M5 does not show: at a pool
   of 238 a row costs 5.0e-9 s (disk) to 8.7e-9 s (window), 3.4 to 5.8 times less than at the larger pools, with
   the same count of rows a pass (2.15e8 on the window, 1.755e9 on the disk).

What agrees: every correctness sub-suite of the rows on the card (`polar_shiftmap` 1,179 of 1,179, `eul_prob_tab`
630 of 630 with the driver's replay bit for bit at layouts 3 and 4 on the GPU, `pftc_shsrch_grad_device` 296 of 296),
so the card's transforms keep the batch's bits where Metal's complex transform does (the joint search's Phase 3
change 1); the guard's predictions now match the card (within -3.6 % to +1.5 % of the measured share, where the second
visit found it pessimistic); the M2's gates at the same commit; the build from scratch in a shell with nothing set; the
fetched build on Linux with a CUDA MLX, both ways, without a warning and without `MLXC_ROOT`; the card check as decision
31 expected it.

## 2. What was learned, with evidence

Paths are relative to the evidence directory.

1. **(a) The build** (`build.log`): `./compile_clean.sh` with `MLXC_ROOT`, `CUDA_HOME` and `CUDA_PATH` removed found
   `.deps/install-cuda` and the toolkit by itself, built Release with 0 compiler warnings (warnings as errors off,
   the script's default), and its gate passed 15 of 15 (137.8 s), the one expected failure aside (MLX exception
   40). 207 s in all. Decision 25's check, not run at the second visit, is met.
2. **(b) The card check** (`check/`, 793 s): 28 steps ok, one failed, one skipped.
   - The gate 15 of 15, 139.0 s, exception 40 the one expected failure.
   - Agreement at `size=small`: `match`, `pose`, `pcg`, `shift`, `joint`, `view`, `hybrid` agree; `reproject` fails
     by one section beyond the gate (sections differ by 2.835e-5, bound 5.806e-5, over 6,907,962 judged samples;
     the GPU's sections against the stencil 2.975e-05 against the gate 2.903e-05, the second visit's 2.972e-05),
     as decision 31 expected until the second report's item 3 is ruled.
   - E5's four accuracy suites (polar table 76, projector 2, Cartesian 12, PCG reconstructor at n=160 7
     assertions), invocation 1: ok. E7's six unit sub-suites on the GPU: ok (`polarft_calc` 237, `projector` 112,
     `eul_prob_tab_neigh` 1,533, `cartft_calc` 315, `polarft_cont_device` 73, `polarft_cont_fused` 63); the second
     visit's two bit-identity failures sit at sizes these suites do not run. E6, fused over graph at one process: K1 the
     tail 1.302 (two invocations, 3.0 % apart; the addendum's 1.254), K2 the gather 2.007 (2.03), K3 the pair list 1.098
     (1.14), K5 the pose evaluation 1.899 (1.93). The skip is E6's split at the best part count, which E3 (not in this
     tier) would give.
3. **(c) The fetched build** (`rows/fetched/check_fetched.log`, `ldd.txt`): passed both ways (a pinned archive; a
   source that moves), no warning. mlx-c was found through the package in `.deps/install-cuda` with no `MLXC_ROOT`:
   the second report's open item 7 is answered by rank 2t's changes. The parent's program loads `libgfortran`,
   `libgomp`, `libstdc++` and `libgcc_s` from the site's GCC 15.2 (`/mnt/nasapps/production/gcc/15.2.0/lib64`), not
   the system's GCC 8.5 runtime, `libmlx`/`libmlxc` from `.deps/install-cuda/lib`, `libopenblas` from `/lib64`
   (MLX's CPU backend), and CUDA 13.0 and cuDNN 9.14 through `libmlx.so`'s RUNPATH.
4. **(d) The rows' correctness** (`rows/rows/<suite>.log`): `polar_shiftmap` 1,179 of 1,179 (194.7 s),
   `eul_prob_tab` 630 of 630 (109.2 s; at layout 2 the GPU's pair-alone maps equal the pool's, difference 0),
   `pftc_shsrch_grad_device` 296 of 296 (3.1 s). `eul_prob_tab_screen_judged`: skipped in the visit (finding 3); run
   after the change (`after/eul_prob_tab_screen_judged.log`, 10 of 10, 68.2 s; the M5 25 s): both grids admitted,
   with the M5's counts to within a few pairs. Pooled over three seeds, worse / better beyond 0.01 of a
   log-probability and particles lower / higher, card (M5): window 2,893 / 2,967 (2,891 / 2,967) of 34,076 pairs, -74
   against 154.1, particles 26 / 15 (26 / 16), 11 against 13.8 (10 against 14.0); disk 2,430 / 2,519 (2,428 /
   2,522) of 34,189 (34,188), -89 against 141.7, particles 29 / 24 (29 / 24), 5 against 15.6. The widths' mean
   difference and SIMPLE's mean width: window 0.139 and 0.350 px, disk 0.083 and 0.487 px, the M5's to the third
   digit. The window's particle count stays the closest to its bound.
5. **(d) The screen's sweep** (`rows/rows/sweep_<grid>_<pool>.log`; case `2500_1`, 2,000 particles, one part of 8
   threads; 3 timed passes on the window, 2 on the disk; section 7's table). The disk's pass is 0.25 to 0.90 of the
   M5's, the window's 0.37 to 1.84 of it; the row costs 3.0e-8 s (the M5 2.75e-8), a particle's copy 1.7e-6 to
   2.5e-6 s (1.1e-6 to 1.3e-6).
6. **(d) The brackets** (`rows/rows/match_<n>_*.log`, `match_window/`, `match_disk/`; section 7's tables): the part
   count found once a grid with its first form, then every form at it, two invocations of 3 passes each (`map`, run
   twice in the order, has four).
7. **(e) The M2's gates** (decision 34; `2026-12-07_0049/`, at `2f474dc`): `./compile_clean.sh` 15 of 15 and the
   static gate (162 s); `./compile_debug.sh` 15 of 15 (144 s); `scripts/release_gate.sh` passed: Debug and Release
   with warnings as errors, `check_fetched` both ways, the toy without the library in Debug and Release (its tables
   byte for byte), no side effects (373 s). Nothing failed; nothing on the M2 was timed.

## 3. What changed, phase by phase

`git diff 2f474dc` holds it: one test file, this report and the plan's Progress.

- **Decision 33, class (c).** `src/test/toys/polar/mlxf_toy_eul_prob_tab_tester.f90`: the judged screen runs where a
  GPU opens (`gpu_present()` of `mlxf_test_utils`, the test code's one GPU query) instead of where Metal does;
  `mlx_metal_is_available` leaves the module's imports. Formatters run (no change), the Release tree rebuilt with 0
  warnings; on the final tree the static gate passed and the fast gate 15 of 15 (138.9 s, exception 40;
  `final/fast_gate.log`).
- **Before the visit, committed by Hans as `2f474dc`:** the map path's layout 2 on MLX's CPU device held to the
  maps' cap (x86-64's CPU device does not give the pool's bits; the history's entry of 2026-12-07).
- **At the read on the M5** (Hans: "Fix it now"): `scripts/check_rules.py`, rule `devquery`: test code outside
  `mlxf_test_utils` (and outside `test/consumer/`) that calls `mlx_metal_is_available` is counted against
  `METALQUERY_LEDGER`, which holds the calls that ask about Metal itself: `mlxf_device_tester.f90` (2, it tests the
  query) and `test/mlxf_test_exec.f90` (1, the guard table's Metal-only members). A self-test counts a planted call
  on every run; the old gate planted back into the tester fails the rule ("1 new violation(s)", exit 1). Built on
  the M5 with the tester's change: Debug and Release with warnings as errors, no warning, 15 of 15 in each;
  `eul_prob_tab_screen_judged` 10 of 10 in each, `eul_prob_tab` 477 of 477.

## 4. Decisions taken and Hans's rulings

- The base: `2f474dc` (Hans's commit of the x86-64 fix, made while the visit was prepared), a descendant of the
  section's commit.
- Hans, during the visit: "emphasize in your report that we need to deal with the memory management correctly
  otherwise we will lose performance on the NVIDIA chips" (finding 1 and section 8).
- The judged screen's gate changed and the sub-suite run by hand after the visit, not the visit run again
  (*the session's*: the change touches no other step's code).
- No commit by the session; no branch (decision 35). No stop arose: the card check's one failure is `reproject`'s
  known sample (decision 31), and the brackets' refused counts are the guard doing its work (decision 33).
- Hans at the read: "Fix it now", of the rule that let the Metal gate through (section 3).

## 5. To check on a Mac

| File | What changed | Why a Mac runs what it ran | Covered by |
| --- | --- | --- | --- |
| `src/test/toys/polar/mlxf_toy_eul_prob_tab_tester.f90` | the judged screen's gate `gpu_present()` in place of `mlx_metal_is_available()` | on a Mac a GPU opens exactly when Metal does | `mlxf_test_exec test=unit_kernels suite=eul_prob_tab_screen_judged` (the decision-5 counts as before, about 25 s), the static gate |
| `scripts/check_rules.py` | rule `devquery`'s Metal-query ledger and self-test | run on the M5 at the read | `scripts/check_tree.sh` |

## 6. Deviations from the plan, and files changed outside its table

- **Warnings as errors were off** in the visit's build (`./compile_clean.sh`'s default, which `work_visit.sh` does
  not override); its log holds no compiler warning.
- **The judged screen ran after the visit,** by hand, on the rebuilt Release tree. A first attempt with
  `OMP_NUM_THREADS=1` (taken from CTest's environment) ran its host fills on one thread and was stopped after 10
  minutes (`after/eul_prob_tab_screen_judged_omp1_stopped.log`); the result is the second run, with the threads unset
  as `cuda_session.sh` runs it.
- **Not run:** Debug on this host (the M2's gates ran on the M2).
- **The base is `2f474dc`,** a descendant of the plan's `863d7a9` by two commits (the fetched check's parent on a
  path with a space; layout 2 of the map path on MLX's CPU device held to the maps' cap on x86-64), neither in the
  card's routes.
- **The rows' brackets took 1 h 47 min,** not the hour guessed: four of their invocations are `refine=map`, whose
  screen runs on the host at 8 threads a part.
- **Files outside the table:** none; the test file is under `src/test/toys/polar/` (the table's row for a defect of
  the rows' device forms the card shows).

## 7. The numbers

All *measured* on the card at `2f474dc`, `MLX_ENABLE_TF32=0`. The M5's from the joint search plan's decision 18 and
section 11's decision 33.

**The screen's sweep, one part of 8 threads** (seconds a pass: the median of the timed passes; MLX bytes from the
benchmark):

| Grid | Pool | A pass (s) | The M5's (s) | Maps a second | MLX peak; cache (GB) | The M5's peak (GB) |
| --- | --- | --- | --- | --- | --- | --- |
| window, 43 shifts | 238 | 2.89 | 7.89 | 1.65e5 | 4.23; 2.55 | 9.2 |
| window | 1,466 | 19.20 | 10.44 | 1.53e5 | 10.54; 13.05 | 9.2 |
| window | 2,500 | 13.03 | 12.04 | 3.84e5 | 11.40; 14.49 | 9.2 |
| disk, 351 shifts | 238 | 14.74 | 59.26 | 3.23e4 | 4.33; 1.60 | 7.0 |
| disk | 1,466 | 93.40 | 104.07 | 3.14e4 | 8.35; 5.63 | 7.6 |
| disk | 2,500 | 93.77 | 105.30 | 5.33e4 | 8.35; 5.63 | 7.6 |

Unit costs at a pool of 2,500 (the profiled pass), window / disk: a particle's copy 2.48e-6 / 1.66e-6 s, a row
3.00e-8 / 2.92e-8 s, a scored pair's mode 3.78e-7 / 1.73e-6 s, a pooled pair's width 8.78e-7 / 7.25e-6 s. The
profile's shares at 1,466: window copies 1 %, rows 33 %, mode 10 %, width 53 %; disk 1 %, 52 %, 9 %, 37 %.

**The brackets, `match size=bench mode=gpu passes=3`** (seconds a pass, each invocation, and the slowest part's
stages in the profiled pass):

| Grid, parts | Form | Per pass (s) | Spread | `screen` | `refine` | The M5's pass at 3 x 10 (s) |
| --- | --- | --- | --- | --- | --- | --- |
| window, 2 x 8 | `joint_rows` | 9.649, 9.773 | 1.3 % | 2.74 | 6.50 | 9.2 |
| window, 2 x 8 | `map_rows` | 34.96, 35.23 | 0.8 % | 2.38 | 32.26 | 13.9 |
| window, 2 x 8 | `map` | 87.47, 87.15, 87.44, 87.43 | 0.4 % | 54.87 | 32.29 | 24.7 |
| disk, 3 x 8 | `map_rows` | 10.11, 10.09 | 0.2 % | 5.44 | 4.40 | 8.4 |
| disk, 3 x 8 | `map` | 58.76, 58.72, 58.42, 58.52 | 0.6 % | 53.98 | 4.36 | 22.7 |

**Memory a part** (the first invocation at the part count found; the card's share is `nvidia-smi`'s peak used less
the used before, over the parts; the cache is MLX's at the part's end):

| Grid | Form | Parts | MLX peak a part (GB) | MLX cache a part (GB) | The card's share a part (GB) | The guard's prediction a part (GB) | Refused |
| --- | --- | --- | --- | --- | --- | --- | --- |
| window | `joint_rows` | 2 | 13.74 | 0 | 17.44 | 17.18 | 6 (103.1 GB), 3 (51.5 GB) |
| window | `map_rows` | 2 | 12.28 | 13.12 | 16.24 | 15.66 | |
| window | `map` | 2 | 4.20 | 2.42 | 4.66 | 4.73 | |
| disk | `map_rows` | 3 | 10.57 | 8.15 | 11.31 | 11.36 | 6 (68.1 GB) |
| disk | `map` | 3 | 2.99 | 1.21 | 3.41 | 3.46 | |

The guard admits a split when its prediction is at most 0.8 of the card's free memory (49.2 GB at the visit).

For rank 4, from these tables (*inferred*): under `joint_rows` the second part adds 8 % (one part 10.53 s, two
9.71 s), so the card is the bound there and more parts would buy little even where memory allowed them; under
`map_rows` on the window the host's refinement is the bound, so parts there are worth what host threads are worth.
A part's share exceeds MLX's peak by 0.5 GB (`map`) to 3.7 GB (`joint_rows`). Four parts of `map_rows` on the disk
(45.4 GB predicted) were not tried, the series being 6, 3, 2, 1. The counts scale with the references a part
holds, not measured at other sizes.

## 8. Proposals for the shared record

- **For rank 4 (SIMPLE's first class, the dense fill and shift screen), memory first** (Hans, 2026-12-07):
  - *A part's device budget as an input:* the polar calculator's tiles (the rows' 1 GiB, the patches' 64 searches,
    the screen's gathered references) sized from the bytes a part may hold (the card's memory, less the context,
    over the parts), not from a constant chosen on unified memory. On the Mac the same rule gives today's tiles.
  - *MLX's cache capped in each part* (`mlx_set_cache_limit`, bound in the library if not yet), and released where a
    block's memory changes shape, as `joint_rows` does; `map_rows` holds 8 to 13 GB of cache a part at its end.
  - *Parts and threads chosen together:* a part count the card holds, and threads a part that keep the host's
    cores busy (at two parts of eight, 80 of 96 cores idle while the host searches run); the GPU workflow's
    `nthr=` beside `nparts=`.
  - *The forms' order on the card:* `joint_rows` on the window and `map_rows` on the disk are the fastest measured
    here (9.71 and 10.1 s), at two and three parts; `map` at its own part count (about eight by its share) is not
    measured and is the next bracket to run.
- **The fast gate's budget:** `eul_prob_tab`'s map-path replay (64.6 s of 139 s here) is the largest entry; fewer
  layouts or seeds in the gate, the rest named-only, or a budget per platform.
- **The judged screen** asks for a GPU, not Metal (section 3), for the M5 to confirm.
- **The window's pool of 1,466** (finding 4): the width stage's cost there, for the joint search's owner.
- **The setup guide, section 8:** this host's `/tmp` is mounted `noexec`, so MLX's CPU device cannot load its
  compiled kernels from it (`TMPDIR` elsewhere, as CTest and `cuda_session.sh` set it); `/usr/bin/python3` is 3.6,
  below the floor, so `scripts/check_tree.sh` by hand needs a newer interpreter (the gate takes the build's).

## 9. What was not reached

Debug on this host; four parts of `map_rows` on the disk; `map` at its own part count; a tile sweep (not in the
visit).

## 10. Left open for Hans

1. **The commits:** the visit's (the test change, this report and the plan's Progress) is `a3d112e`; the read's
   (the M2, the rule, this report's additions, the roadmap and the history) follows it (section 11).
2. **Memory per part** (finding 1, section 8): the budget's owner (the library, the toy or SIMPLE's calculator),
   and whether the guard's 0.8 stays.
3. **The gate's time on this host** (finding 2). *Ruled 2026-12-07:* `eul_prob_tab`'s replay trimmed in the gate to
   the family's first seed, the other two in the named-only `eul_prob_tab_map_path_seeds` (the plan's Progress).
4. **The second report's item 7 is answered** (section 2, item 3): close it.
5. **The second report's item 4, the guard:** within 4 % at every admitted count (section 7), so keeping it as it is
   (predicting from the share, not from MLX's peak) is the recommendation. *Ruled 2026-12-07:* kept as it is.
6. **The second report's item 3, `reproject`'s sample:** 2.975e-05 against 2.903e-05, the second visit's value to
   three digits; it still waits for the ruling (a CUDA bound by another route, or recorded apart). *Ruled
   2026-12-07:* recorded apart; the card session writes the step as `apart` (the plan's Progress).
7. **The second report's other items** (2, 5, 6, 8 to 10) stand as they were.

## 11. Commit message

The visit's commit is `a3d112e` ("Blackwell test round 3"). The read's:

```
The third visit's read on the M5: the M2's gates, rule devquery against a Metal query in a GPU's place, the
report completed

The M2's gates at 2f474dc passed (compile_clean, compile_debug, release_gate). Rule devquery counts
mlx_metal_is_available in test code outside mlxf_test_utils against a ledger of the two calls that ask about Metal
itself, with a planted call as its self-test; the judged screen's old gate fails it. The report gains the M2, the
rule, the evidence's further numbers and the open items; the plan's Progress, the roadmap's row 5c and the history
record the visit, with Hans's ruling that memory per part decides the throughput on NVIDIA.
```
