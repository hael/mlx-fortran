# Report of the first session on a Blackwell card (`mlxf_cuda_blackwell`, roadmap rank 5c): the second visit

Plan: [`mlxf_cuda_blackwell.md`](../planned/mlxf_cuda_blackwell.md), section 10; its Progress holds the visit's
entry. The first visit's report: [`mlxf_cuda_blackwell_report.md`](mlxf_cuda_blackwell_report.md). Run on
`fwl-c143206` (the first visit's host and card: Red Hat Enterprise Linux 8.10, two Xeon Platinum 8268, 96 logical
cores, 251 GB; one RTX PRO 5000 Blackwell, 48 GB, `sm_120a`, driver 580.105.08, in a PCIe generation 3 slot, also the
desktop's card), 2026-12-03 15:02 to 2026-12-04 22:39, from base `20c2cf1` on `main`. CUDA 13.0, MLX 0.32.4 and mlx-c
0.8.0 in `.deps/install-cuda`, GCC and GNU Fortran 15.2.0, Python 3.12 for the scripts. Evidence:
`$HOME/mlxf_evidence/cuda_blackwell/2026-12-03/` (`NOTES.md` the running record, `commands.txt` every command), packed
as `2026-12-03.tar.gz` beside it. The hybrid chain's tables, whole:
[`mlxf_cuda_blackwell_report_2_phase3_tables.txt`](mlxf_cuda_blackwell_report_2_phase3_tables.txt).

Reached: decisions 21 (a) and (b), 27 (a) to (f), 28, and 27 (c)'s timed stages; Phase 2's items 1 and 3 to 6;
Phases 3, 4 (items 3 and 4), 5, 6, 7 and 8 (items 1, 3, 4). Not reached: section 9.

**Upstream moved during the visit.** `main` went from `20c2cf1` to `db9466a`, which removes the gridding
reconstructor family (with K6, the pull), rewrites the PCG toy in SIMPLE's form and names, and removes
`run_workflow.sh`'s `insert`. Nothing was pulled: the session finished on its base (Hans, 2026-12-04). Every result
below that measured removed or rewritten code is marked **(at `20c2cf1`)**: Phase 2's item 4, K6 in Phase 2's item 3
and Phase 7, the gridding accuracy and repeat suites, the `insert` workflow, `pcg`, and the hybrid chain. Section 10
names the short addendum to run at the new `HEAD`.

The host was shared: the user's own `simple_private_exec` jobs ran on it for much of the visit (load up to 100 of
96 during 27 (c)'s bench and verdict). Rows measured then are marked loaded in the evidence; no GPU result depends on
them, and the CPU rows of the long run had loads of 2 to 17.

## 1. Findings for the M5

What on this platform contradicts an assumption a Mac design makes today, each with its number (*measured* unless
marked).

1. **On CUDA, a reduction's bits depend on how many sums are computed beside it.** MLX 0.32.4 picks its column
   reduction's kernel from the output's size (`col_reduce.cu`: two-pass when the sums per output exceed 32, looped
   otherwise), so an entry reduced alone and the same entry inside a batch add in different orders. Two
   bit-identity contracts the Mac's tests hold at every size fail on the card at sizes the tree does not use:
   `cartft_calc_n64` at partials P=1 (2 of 182 assertions; the default P=32 takes one kernel up to about 950,000
   pixels an entry) and `polarft_cont_device` at tile 4 (3 of 146, deterministic in four runs; tiles 8 to 512 pass).
   A Mac design that relies on "an entry alone gives the batch's bits" holds on CUDA only within those bounds.
2. **What fills the card is MLX's cache more than the arrays.** A part's share of the card, as `nvidia-smi` sees
   it, holds MLX's peak plus its cache plus the CUDA context: `reproject` 9.70 GB a part, of which the cache is 7.52
   and the peak 4.90; `pcg` 6.35 to 6.75 GB, cache 4.77; `match` 4.73, cache 2.53. The driver's guard predicts from
   that, so six `reproject` parts are refused at 58.2 GB predicted where MLX's peaks sum to 29.4 GB.
3. **One polar-table process fills the card.** The polar table's `suite=time` holds 46.9 GB of the card in one
   process: its cells peak at up to 45.6 GB (cache 38.6 GB) under the benchmark's own estimate of 12.8 GB, which is
   Metal-calibrated and 3.6 times under the CUDA peak. So the polar table runs at one part on a 48 GB card, and
   **the best part count of Phase 5 is 1**. With six parts at a too-large tile (27 (c)'s sweep, tile 256 and 512 of
   the view's graph form) the card ran out with every part ending on "an illegal memory access was encountered"
   (class `mlx`, the context lost), not on "out of memory": on CUDA, exhaustion by concurrent processes does not
   look like an allocation failure.
4. **Six parts share the card well; twelve never fit.** Summed GPU rates against one part: `match` 3.7 times at 6
   parts (4.78e6 to 1.78e7 pairs a second), `pose` 3.4 times (flat from 4 parts on), the polar maps 1.06 times at 2
   parts and slower at 3 (the card at 48.9 of 51.3 GB, managed memory paging). At 12 parts `match`, `pose`, `view`
   and `reproject` were refused for the card (49 to 116 GB predicted). The first visit's finding 1 holds for every
   workflow measured.
5. **A whole accumulator crossing the bus each pass costs 30 times the M5's.** A copy in and out on the card costs
   0.352 ns a byte (2.84 GB a second; the CPU device of the same build 0.265, so the bus's own share is about 0.088
   ns, 11 GB a second on generation 3). `pcg`'s `set_raw_accum` uploads 395.6 MB a pass: predicted 0.139 s, measured
   0.167 s, the M5 0.0055 s **(at `20c2cf1`)**. Where a stage moves less than a tenth of that (`pose`'s `set_ref`,
   32.8 MB, predicted 0.012 s of 0.384 s), its excess over the CPU is the padded transform on a card six parts share,
   not the bus.
6. **A custom kernel's first call costs 1.2 to 1.8 s in every process.** MLX 0.32.4 compiles custom kernels without
   its disk cache (`custom_kernel.cpp` passes `use_disk_cache=false`; Apple question 48), and its own kernels with it:
   the gather's first pass 2.14 and 1.95 s against 0.36 warm (two processes), the pose evaluation 2.23 and 1.98
   against 0.46, the pull 3.44 and 3.17 against 0.33; the gridding graph form's first pass falls from 6.03 s in the
   first process to 1.04 s in the second, its kernels cached on disk. Six parts pay each fused kernel six times.
7. **Two of the five kept kernels do not reach 1.30 on the card.** At one process (the best part count): K1 the
   tail 1.22 (cells 0.89 to 1.27), K3 the pair list 1.14; K2 the gather 2.04, K5 the pose evaluation 1.85, K6 the
   pull 2.52 **(at `20c2cf1`)** keep. Nothing was deleted: a CUDA result never decides a Mac design (section 4).
8. **The polar continuous solve's shift step is slower on the card than on this host's CPU** in either form
   (27 (c)'s table at 6 x 8: 3.31 s a pass on the host, 29.3 with the graph form on the card, 5.3 with the fused
   kernel; the record's `shift` at 6 x 8: 1.7 against 15.0). Both kernels keep by the 30 % rule (F2 3.25 and
   2.81, F1 2.55 and 2.24), and the shift solve's ceiling with the fused kernel is 1.010: on this card the shift step
   belongs on the host.
9. **TF32 is not a free speed-up.** `match`'s rows move by 1.598e-04 with `MLX_ENABLE_TF32=1` (the bound 9.589e-07;
   3.802e-07 without), while its `fill_tab` runs 1.59 times faster; `pcg` gives the same digits and seconds.

What agrees: the version check; every kernel source compiles; the fused pose kernel under the correlation objective
is within 1.41 of Metal's frozen values on every seed and route, with identical passes per particle (the first
visit's open item closed); the pull is the host route's bits on every seeded case **(at `20c2cf1`)**; the accuracy
suites repeat their digests; the golden files read and write to their bytes; the hybrid chain's first checks pass; the
polar continuous kernels run and pass; both gates pass but for the host's pkgconf.

## 2. What was learned, with evidence

- **Correctness first (decisions 27 (a) to (f), 21).** No status 86: a CUDA build of the pinned archive reports
  the header's version. `check_cuda_sources.sh build mlx=~/src/mlx`: 18 records by 2 architectures as expected
  (`d27b/`); the polar continuous solve's two kernels have no record in `kernel_sources`, so the check does not
  compile them (they ran in the gate). Decision 21 (a): `cartft_calc` 414/414 and `cartft_pose_opt` 606/606 on both
  devices; the noisy correlation case of seed 1 at rotation 5.157e-08 (0.41 of 1.2596e-07) and shift 1.813e-07
  (0.68), passes `5 5 4 3` on the fused, graph and host routes (`d21a/noisy_table.md`). 21 (b): the sample is half 2,
  direction 962, ring 22, sample 37 (real part -1.9442316e-06 against the stencil's -1.9444866e-06); with the graph
  gather the same sample gives 2.972e-05, so the error is upstream of the gather, 2.05 times the M5's value at that
  size (`patches/d21b_diagnostic.diff`, removed).
- **The user aids and safeguards (27 (d), (e)).** NVRTC's message for the broken kernel names `no_such_buffer`;
  `print` and the counter tests pass. CUDA's out-of-memory message is "cudaMallocAsync(&data, size, stream) failed:
  out of memory" (mlx-c alone, `d27d/oom/`): it was class `mlx`, now `memory` (section 3). Decision 16's loop never
  stops here: 4,000,000 unevaluated steps (16,000,001 arrays, 29.6 GB) evaluated on both devices, where the M5
  stopped at step 249,500 on Metal's resource limit. The golden files: 161 and 66 checks on both devices, no byte
  differs.
- **The gates (27 (f)).** `release_gate.sh` refuses Linux; its steps by hand from an export of `20c2cf1`
  (`d27f/release_gate_linux.sh`, `MLXF_REQUIRE_GPU`, `MLXF_WERROR`): Debug and Release with 0 warnings; both fast
  gates 15 of 15 with the one expected failure (Apple question 40), Release 60.3 s, Debug 224.0 s, nine skip lines
  each, all "Metal-only check on a CUDA build"; `check_install.sh --require-gpu` passes but its last assertion: RHEL
  8's pkgconf 1.4.2 does not escape the spaces of the check's prefix in `${pcfiledir}`; `check_embed.sh` and
  `check_toy_offstate.sh` pass. Seen on the way: an installed mlxf's CMake package does not find mlx-c in the
  checkout's `.deps` without `MLXC_ROOT`, though `mlxf.pc` records it; and the export's configure, without
  `MLXC_ROOT`, built a CUDA MLX into its own `.deps` by itself in about ten minutes (decision 26's automatic build,
  its first run on a card host; deleted, not gated).
- **The connected chain (decision 28) (at `20c2cf1`).** `run_half.sh nthr=8 nparts=6`: 3 h 44 min (the M5's 93
  min). `hybrid_cycle` 76/76; `mode=agree size=small` 256 of 256 references and rotations the same. Routes: the
  device reference route with the fused gather, the dense table with the fused tail, the fused pose evaluation in
  lockstep, the host's insertion, the PCG on the MLX backend. Section 7 has its table; its stages ranked at 1 x 48:
  match 41 %, pose, insert (host), pcg, references. The parts' phase at 6 parts was refused (93.7 GB predicted, 15.6
  GB a process) and run at 2 (31.2 to 32.3 GB: a part holds about 16 GB whatever its share).
- **The polar continuous kernels timed (27 (c)).** 12 h 16 min, 171 steps, 4 not ok (`polar_kernels/REPORT.md`).
  The 30 % rule keeps both (finding 8). Ceilings at one process of 48: F2 1.010 fused and 1.323 graph, F1 2.539 and
  1.304. The sweep's frozen-by-rule tiles (the smallest within 3 % of the fastest, workflow GPU at 6 x 8): shift graph
  128 (the tree 64), shift fused 512 (256), joint 64 (32), view graph 16 (16), view fused 512 (64); reported, the
  constants unchanged. The four failures: tile 4's three bit-identity assertions (finding 1) and the six-part view at
  tiles 256 and 512 (finding 3; on the quiet card tile 256 runs at 1 and 2 parts, 12.5 GB a part). The guard let
  those through because it predicted from the series' smaller tiles.
- **Phase 2.** Item 1: every accuracy suite twice on the card, 16 runs, all pass; their stable lines repeat but the
  gridding graph form's own count of differing voxels (1,222,794 against 1,222,797), since MLX's scatter-add is
  atomic on CUDA **(at `20c2cf1`)**. Item 3: section 7. Item 4: the pull against the host route, 0 voxels differ on
  T3 and T4 of seeds 1 to 3 and in `reconstructor_n16`'s team of 4 **(at `20c2cf1`)**. Item 5: a custom kernel's
  grid at y or z 65,536 returns status 1 at evaluation ("cuGraphAddKernelNode(...) failed: invalid argument", class
  `mlx`) and the next evaluation succeeds; the toys cannot reach the cap at SIMPLE's sizes on this card (the gather's
  bench refuses at its 8 GB budget first; the pre-pass's copies would need 81 GB at n = 160). Read in the code: the
  pull's `insert_pull` evaluates with `mlx_async_eval` without a status, so a refused launch there would stop the
  program (a proposal, section 8). Item 6: no tolerance failed in the suites or gates; the one numeric miss is
  `reproject`'s workflow agreement, where decision 6 cannot freeze a value (one seed).
- **Phase 3.** The host pointer of a GPU array is usable on CUDA: `mlx_view` of the card's result passes its
  checks (MLX's CUDA allocator hands out managed memory); its first touch is inside the 35 to 38 ms of the view
  round trip. `mlx_alloc` never shares the program's buffer here (`zero_copy` false on both devices), so the view
  form saves the copy out only. An element read costs 6.6 to 9.5 us on the card, 23 us on the CPU device. Batching
  evaluations saves 2.5 to 2.8 times a step on both. A compiled graph's first application costs 2.8 s on the card
  (NVRTC) in the first process and 8.9 ms in the next (MLX's disk cache under `TMPDIR`).
- **Phase 6.** MLX's CPU device on this Xeon is 124 to 178 times slower than the card on the polar table's graph
  forms, 103 times on the maps, 12 to 22 times on the PCG reconstructor (96 threads); the polar table took 3.3 hours
  an invocation on it.
- **Decision 22's checks:** no CPU pass was refused for the card (`match`, `pose`, `reproject`, `view` on the CPU at
  12 parts ran); every GPU split the card cannot hold was refused before it started, with the guard's message; the
  ones it holds ran, and for `match` and `pose` the guard's prediction was within 7 % of the measured share at every
  count (1 % from 3 parts on). Decision 23's: `unit_fast` passes with its one expected failure printed. Decision 25's: the build found
  `.deps/install-cuda` with no `CUDA_HOME` or `MLXC_ROOT` set and NVRTC found its headers and builtins.
- **The driver reads -1 for the polar table:** `run_parts.sh` sums the rate of the part's last lines, and the polar
  table prints -1 for its pruned cells, so E3's `time` rows carry -1 (the rates are in the part's `stdout.log`).

## 3. What changed, phase by phase

Diffs: `git diff 20c2cf1` holds all of it (three files and this report); `patches/d21b_diagnostic.diff` the temporary
diagnostic, removed.

- **Decision 27 (d), class (c).** `src/core/runtime/mlxf_error.f90`: a fourth fragment, 'failed: out of memory', of
  class `memory` (MLX's CUDA allocator reports the runtime's own failure as "<call> failed: out of memory"; no Metal
  message holds it). `src/core/runtime/mlxf_error_tester.f90`: `test_cuda_out_of_memory`, an evaluation of 1 TiB on
  the card that returns a status, the runtime's message and the class `memory`, after which the library stays usable;
  it returns at once without a CUDA card.
- **Decisions 17 and 19.** `scripts/cuda_session.sh`: `nthr=` (the threads a part), `parts=` (E3's counts),
  `steps=`, `release=` (a Release tree with the tests in place of the build step's), `record=` (E8's part counts),
  `best=`; the steps E5 (each accuracy suite twice, their stable lines compared), E6 (the five kernel twins), E7 (the
  unit sub-suites that print fused-against-graph and pull-against-host lines), E8 (the dry run, the record at each
  `record=` count, the `match` and `pose` series on the GPU) and E9 (TF32 beside 0). Two corrections on the way: the
  stable lines leave out the run's header, and E6 takes the best part count from E3, else `best=`, else 1.
- **The plan:** the visit's Progress entry; a file-table row for the error files.
- **This report and the hybrid chain's tables beside it.**

## 4. Decisions taken and Hans's rulings

- The order: decision 21 (a), (b), then 27 (a) to (f), then 28, then 27 (c)'s timed stages, then 21 (c) (section
  10's order, taken as written).
- The polar kernels' timed stages and the long session ran while the host carried the user's jobs (*the
  session's*; marked loaded).
- Upstream's move (Hans, 2026-12-04: "ok, go with your plan"): finish on `20c2cf1`; mark the results that measured
  removed or rewritten code; then an addendum at the new `HEAD`; the hybrid chain is not run again (the toy fill
  catch-up's Part B changes its table fill).
- **No branch** (Hans, 2026-12-04: "yes, go ahead"): the visit is committed on `main` and rebased onto
  `origin/main` (`db9466a`), where decision 24 named `cuda-blackwell-2` by default; upstream had moved three
  commits, touching one line of the visit's files. `scripts/cuda_session.sh` takes upstream's suite rename and loses
  the steps of the suites Part A removed (section 12).
- **Decision 24:** no fix of this visit changed a route a record timed, so the record is not retaken; no new file
  in `benchmarks/`. The visit's records at 6 x 8 and 12 x 8 (`session/E8/workflows_{6,12}/`) are comparisons only.
- Phase 7: the verdicts are reported, nothing deleted (the plan; the M5 reads them).
- Phase 2's item 5: the missing status in `insert_pull` proposed, not changed (the toy is in flight on the Mac, and
  the family is removed upstream).

## 5. To check on a Mac

Each edit to a file a Mac build compiles or a Mac run reads. None could be run on Metal here.

| File | What changed | Why a Mac runs what it ran | Covered by |
| --- | --- | --- | --- |
| `src/core/runtime/mlxf_error.f90` | `NFRAGMENTS` 4: 'failed: out of memory' of class `memory` | a Metal message is matched by the fragments in their order; '[metal::malloc]' is first and no Metal message holds the new text | `mlxf_test_exec test=unit_core` (the recovery gate's class `memory`), `unit_core suite=error` |
| `src/core/runtime/mlxf_error_tester.f90` | `test_cuda_out_of_memory`; `mlx_cuda_is_available` and `mlx_zeros` imported | the test returns before any MLX call where `mlx_cuda_is_available()` is false | `unit_core suite=error` (11 checks here; on the Mac fewer, the CUDA test silent) |
| `scripts/cuda_session.sh` | options, steps E5 to E9 | a CUDA host's script; nothing on the Mac calls it | `scripts/cuda_session.sh --help` |

## 6. Deviations from the plan, and files changed outside its table

- **The base under test is `20c2cf1`, not upstream's `HEAD`** after the second day (ruled, section 4).
- **Phase 3 ran `device=all` twice** (both devices in one run) where the plan names `device=all` and `device=cpu`
  twice each: the CPU device's rows are in the `device=all` runs.
- **Phase 7 at the best part count is the one-process row**, since the best count is 1; E6's split was skipped by
  the script for that reason.
- **The release gate's steps ran by hand** (`d27f/release_gate_linux.sh`), the script refusing Linux; the first run
  missed `MLXC_ROOT` as `release_gate.sh` exports it, and two of its steps ran again (section 2).
- **27 (c)'s timed stages and the long session ran on a shared host**, the user's own jobs beside them.
- **Decision 25's check in a shell with nothing set, through `./compile_clean.sh`, was not run:** the build tree
  of the first visit was built incrementally (`make -C build`) in the session's environment.
- **Files outside the table as written at the base:** `mlxf_error_tester.f90` (its row added with `mlxf_error.f90`'s).
- **Stopped by the session:** nothing of anyone else's was touched. The background processes of the session were
  its own.

## 7. The numbers

All *measured* on the card at `20c2cf1`, `MLX_ENABLE_TF32=0` but where TF32 is named; two invocations each
unless said.

**Phase 3, the cost of crossing the bus** (E2):

| Case | Card, inv. 1, 2 | CPU device, inv. 1, 2 |
| --- | --- | --- |
| a small array out (4,096 floats, `mlx_to`) | 0.41, 0.31 us | 0.32, 0.26 us |
| 64 MiB in and out (`mlx_from`, 2a, `mlx_to`), the slope | 47.96, 47.24 ms; 0.357, 0.352 ns/B | 35.94, 35.50 ms; 0.268, 0.265 ns/B |
| the same through `mlx_alloc` and `mlx_view` | 38.32, 35.23 ms (shared: no) | 33.88, 33.94 ms (shared: no) |
| one element (`mlx_item(mlx_slice)`) | 9.52, 6.56 us | 22.78, 23.35 us |
| a step evaluated each time against batched | 26.37, 24.06 against 9.89, 9.57 us | 33.98, 32.23 against 12.12, 11.95 us |
| a compiled function's first application | 2.831 s, 8.9 ms | 1.354 s, 0.68 ms |

What each means for a handoff: a small copy is free next to an evaluation; a large array costs its bytes at the
slope, of which the PCIe bus is a quarter here; a view saves the copy out but not the copy in; an element read is
an evaluation and a synchronization, so read a whole array once; evaluate once per batch; the first application of
a compiled graph is paid once per host, not per process.

**The workflows on the card** (E8, bench, `passes=3`, seconds a pass, CPU route against the card): `pcg` and
`insert` are **at `20c2cf1`**. The first visit's ratio beside (`benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md`;
`pcg`'s CPU pass then ran under estimated FFTW plans).

| Workflow | Parts | CPU, each | GPU, each | CPU / GPU | Spread CPU, GPU | First visit |
| --- | --- | --- | --- | --- | --- | --- |
| `match` | 6 | 17.67, 17.82 | 0.9353, 0.9242 | 19.08 | 0.84 %, 1.21 % | 19.42 |
| `pose` | 6 | 12.31, 10.87 | 3.028, 2.962 | 3.87 | 13.19 %, 2.21 % | 4.37 |
| `pcg` | 1 x 8 | 3.454, 3.500 | 0.7918, 0.7944 | 4.38 | 1.31 %, 0.33 % | 5.52 |
| `insert` | 6 | 0.6604, 0.6215 | 0.5935, 0.6163 | 1.06 | 6.25 %, 3.84 % | 1.16 |
| `joint` | 6 | 1.600, 1.543 | 1.305, 1.270 | 1.22 | 3.67 %, 2.77 % | |
| `view` | 6 | 12.72, 12.37 | 12.21, 12.65 | 1.01 | 2.85 %, 3.60 % | |
| `shift` | 6 | 1.608, 1.830 | 14.87, 15.16 | 0.11 | 13.82 %, 1.95 % | |
| `insert` | 12 | 0.5059, 0.5277 | 0.7157, 0.7106 | 0.72 | 4.30 %, 0.72 % | 0.80 |
| `joint` | 12 | 1.264, 1.245 | 1.344, 1.352 | 0.93 | 1.56 %, 0.60 % | |
| `shift` | 12 | 1.284, 1.239 | 15.20, 15.62 | 0.08 | 3.64 %, 2.80 % | |

`reproject` with the card was refused at 6 and 12 parts (58.2 GB predicted at 6; CPU 3.052 and 4.217 s); `match`,
`pose` and `view` with the card at 12 (CPU 12.63, 17.83, 9.906 s). The stage tables against the M5 and the M2:
`session/E8/compare_stages_{6,12}.md` (the M5's stage seconds scaled to this host's work a part).

**The card's memory a part** (GB; MLX's peak, its cache, the card's share as `nvidia-smi` sees it): `insert` 0.79,
0.92, 1.38; `joint` 1.95, 2.15, 3.16; `match` 4.29, 2.53, 4.73; `pose` 3.37, 2.56, 4.07; `shift` 1.93, 2.10, 3.05;
`view` 2.87, 2.81, 4.34; `reproject` (one part) 4.90, 7.52, 9.70; `pcg` 4.97, 4.77, 6.35 to 6.75; the polar table
(one part) 46.9 on the card. The card: 51.31 GB, 49.47 free, the guard's limit 39.6.

**Phase 5, parts sharing the card** (summed median rates, the GPU, two invocations a count):

| Parts | `match` (pairs/s) | `pose` (particles/s) | polar maps (maps/s; MPS on) |
| --- | --- | --- | --- |
| 1 | 4.78e6, 4.75e6 | 4,571, 4,572 | 1.021e4 (9.82e3) |
| 2 | 8.23e6, 8.49e6 | 8,033, 7,717 | 1.084e4 (1.073e4) |
| 3 | 1.05e7, 1.16e7 | 11,614, 12,129 | 7.97e3 (8.24e3), the card full |
| 4 | 1.44e7, 1.42e7 | 14,782, 14,513 | refused (75.8 GB) |
| 6 | 1.87e7, 1.69e7 | 14,890, 16,516 | refused |
| 12 | refused (56.0 GB) | refused (48.8 GB) | refused |

The polar table's `suite=time`: one part only (MPS off 203.6 s, on 177.8 s wall; every cell 1.2 to 4.2 % slower
with MPS); 2 parts refused at 93.7 GB. MPS started (a server for the user).

**Phase 6, the graph forms** (E4; the card against this host's CPU device):

| Benchmark | Card | CPU device | Card / CPU |
| --- | --- | --- | --- |
| polar table, 14 cells (pairs/s) | 1.22e7 to 1.74e7 | 8.4e4 to 1.03e5 | 124 to 178 |
| polar maps (maps/s) | 9,966, 9,973 | 96.9, 97.5 | 103 |
| projector, graph form (median pass) | 0.7272, 0.7268 s | (selects the GPU) | |
| PCG reconstructor n=160, 2 and 5 iterations (best) | 0.319, 0.321; 0.342, 0.345 s | 3.99, 3.81; 7.08, 6.78 s | 12.2, 20.1 |
| PCG reconstructor n=256, 2 and 5 iterations (best) | 1.283, 1.241; 1.357, 1.330 s | 16.10, 16.34; 29.05, 29.43 s | 12.8, 21.8 |

**Phase 2's item 3, the fused forms against their graph forms on the card** (fractions of the Metal value that
judges them; the gates are 2x):

| Kernel | Measured | Metal value | Fraction |
| --- | --- | --- | --- |
| K1 tail | rows 0, distances 0, drawn rotations 0 of 96 (seeds 1 to 3) | `POLARFT_TAIL_ROW_TOL` 2.382e-07 | 0 |
| K2 gather | phantom 2.987e-07, seeded 3.861e-07 | `PROJ_FIXTURE_ERR` 1.503e-06 | 0.20, 0.26 |
| K3 pairs | 1.753e-07 (seed 1, cone 60) | `POLAR_NEIGH_PAIR_ROW_TOL` 3.827e-07 | 0.46 |
| K5 pose terms | each form against the oracle: fused 3.86e-07, 1.95e-07, 1.447e-06, 1.059e-06; graph 3.94e-07, 1.99e-07, 9.83e-07, 6.98e-07 | `CARTFT_OBJ/GRAD/MAT/SCALE_ERR` | fused 1.42, 1.54, 1.44, 1.22; graph 1.45, 1.57, 0.98, 0.81 |
| K6 pull **(at `20c2cf1`)** | 0 voxels from the host route | `REC_INS_TOLERANCES` | 0 |

**Phase 7, the fused kernels** (E6, one process, the best part count; acceptance 4):

| Kernel | Graph form | Fused form | Fused / graph | Verdict |
| --- | --- | --- | --- | --- |
| K1 tail | 14 cells, 1.22e7 to 1.75e7 pairs/s | 1.28e7 to 1.84e7 | 1.223 (0.894 to 1.274) | below 1.30 |
| K2 gather | 0.7302, 0.7300 s a pass | 0.3598, 0.3572 s | 2.04 | kept |
| K3 pair list | 4.153e5, 4.086e5 pairs/s | 4.711e5, 4.651e5 | 1.14 | below 1.30 |
| K5 pose evaluation | 3,380, 3,380 evaluations/s | 6,394, 6,128 | 1.85 | kept |
| K6 pull **(at `20c2cf1`)** | 0.8356, 0.8358 s a half | 0.3316, 0.3318 s | 2.52 | kept |

No ratio's two invocations differ by more than its distance from 1.30, so none is undecided. The fused tail also
runs five cells the graph tail's estimate prunes (7.4e6 to 6.9e6 pairs a second, the card at 48 GB).

**The connected chain (decision 28) (at `20c2cf1`)**, bench, `plan=measure`, seconds a pass, median of 2:

| Process | PCG iterations | CPU route | With the card | Ratio |
| --- | --- | --- | --- | --- |
| 1 x 48 | 2 | 49.38 | 13.96 | 3.54 |
| 1 x 48 | 5 | 50.64 | 14.32 | 3.54 |
| 1 x 8 | 2 | 236.6 | 19.42 | 12.19 |
| 1 x 8 | 5 | 239.4 | 20.03 | 11.95 |

The parts' phase at 2 x 8: 61.31 against 5.29 s a pass (11.59), the summed rate 100 against 1,145 to 1,197 particle
iterations a second. The standalone `pcg` at 1 x 48: 54.4 to 54.9 s under estimated plans, 2.42 under measured (22
times: FFTW's estimated plan of the padded cube is the slow path on this Xeon); the card 0.78 either way.

**Phase 8.** TF32 (an experiment): `match`'s agreement fails (1.598e-04, the bound 9.589e-07), its headline 0.887 s
(spread 3.8 %) against 0.956 (11.5 %), `fill_tab` 0.393 against 0.625 s; `pcg`'s agreement the same digits, 0.7945
against 0.7938 s. The first call: section 1, finding 6.

## 8. Proposals for the shared record

- **The driver's guard:** predict a GPU split from MLX's peak and the context, or cap MLX's cache in each part
  (`mlx_set_cache_limit`), so that the card's used memory stops counting reusable cache (finding 2); make a tile's
  cell its own series (27 (c)); let `run_parts.sh` skip the polar table's pruned cells (-1) in its sum.
- **The benchmarks' budgets:** the polar table's 12.8 GB estimate is Metal-calibrated and 3.6 times under the CUDA
  peak; the toys' memory on the device needs a budget divided among the parts if finding 3 is to be lifted (the first
  visit's proposal stands).
- **The pull's evaluation:** pass a status to `insert_pull`'s `mlx_async_eval` and refuse as `wait` does, wherever
  an asynchronous evaluation outlives the gridding family's removal.
- **The kernel sources' record:** a `kernel_sources` record for the polar continuous solve's two kernels, so that
  `check_cuda_sources.sh` compiles them.
- **The setup guide, section 8:** MLX's disk cache of compiled kernels lives under `TMPDIR/mlx/<version>`, which on
  this host must not be `/tmp`; the release gate on Linux is the steps of `d27f/release_gate_linux.sh`; RHEL 8's
  pkgconf cannot read a prefix with spaces.
- **The test policy:** the nine Metal-only skip lines are by design on a CUDA build and the release gate's count of
  skips should say so; the bit-identity contracts of a reduction hold on CUDA only within the tree's sizes
  (finding 1).
- **The binding policy, transfers:** Phase 3's table: 0.35 ns a byte for a large copy in and out on a PCIe
  generation 3 card, a quarter of it the bus; a view saves the copy out only.
- **The roadmap's rank 5c:** the second visit done to Phase 8; the record of the first visit stands.
- **Topics for the MLX team** (no text drafted): the custom kernels' disk cache (question 48, now with finding 6's
  numbers); a reduction's kernel chosen from the output's size, which makes bits depend on the batch; card
  exhaustion by concurrent processes reported as an illegal memory access.

## 9. What was not reached

Phase 8's item 2 (one card model here); E6's split at the best part count (the count is 1); decision 25's check
through `./compile_clean.sh` in a bare shell; decision 26's automatic build gated on a card (it ran once by
accident, section 2).

## 10. Left open for Hans

1. **The commit:** done on `main`, rebased onto `db9466a`, with the addendum of section 12; pushing is Hans's.
2. **The two bit-identity failures** (`cartft_calc_n64` at P=1, `polarft_cont_device` at tile 4): class (e)
   proposed, a Metal assumption at sizes the tree does not use. Rule: accept as class (e), bound the sweeps, or
   list them as expected on CUDA (decision 23 admits only defects of MLX with a question).
3. **`reproject`'s CUDA value:** rounding upstream of the gather, 2.05 times the M5's at `size=small`; the workflow
   has one seed, so decision 6 cannot freeze a value. Rule: a CUDA bound by another route, or record apart.
4. **The guard** (finding 2, section 8): predict from MLX's peak, cap the cache, or keep it pessimistic.
5. **K1 and K3 below 1.30 on the card:** for the M5 to read; nothing deleted.
6. **The shift step on the host** (finding 8): for the M5's design of the polar continuous solve.
7. **The installed package and mlx-c:** the CMake package does not find mlx-c in the checkout's `.deps` without
   `MLXC_ROOT` (the safeguards report's open question, met here).
8. **pkgconf 1.4.2 and the prefix with spaces:** keep the check, or skip that assertion where the host's pkgconf
   cannot escape.
9. **Decision 16's loop** assumes a resource limit that Linux does not have: the user aid's test of it needs a
   bound of its own there.
10. **"An illegal memory access" under exhaustion** is class `mlx` with the context lost: whether the library
    should say more when it sees it.

## 11. Commit message

```
The second visit to the Blackwell card: correctness of the M5's kernels and the hybrid chain on CUDA, the costs of
a discrete card (the bus, its memory shared by parts, the first call), the fused kernels' verdicts

New: doc/implementation_notes/completed/mlxf_cuda_blackwell_report_2.md (the visit's report),
doc/implementation_notes/completed/mlxf_cuda_blackwell_report_2_phase3_tables.txt (the hybrid chain's tables on the
card, whole).

mlxf_error: the CUDA runtime's out-of-memory message ("<call> failed: out of memory") is of class memory, with a
test that runs on a CUDA build with a card. cuda_session.sh: the threads a part, the part counts, the steps to run,
a Release tree, the record's part counts and the best part count as options; the steps E5 (the accuracy suites
twice, compared), E6 (the five kernel twins), E7 (the fused-against-graph lines of the unit suites), E8 (the
workflows' record and the series of parts on the card) and E9 (TF32 beside 0). The plan's Progress: the second
visit; a file-table row.
```

## 12. The addendum at the new `HEAD`

Run 2026-12-04 23:04 to 23:33 on the same card, the host quiet (load 1.5), at `91e7790` (this visit's commit rebased
onto `db9466a`) with the change below in the working tree; the Release tree rebuilt incrementally (149 files, 0
warnings). Evidence: `addendum/` of the evidence directory.

**The change.** `scripts/cuda_session.sh` loses the steps of the suites Part A removed: E5's gridding accuracy
(seeds 1 to 3) and repeat runs, E6's gridding driver pair and its split, E7's `reconstructor_n16` and the gridding
log among `forms.txt`'s sources; the header's E6 and E7 lines no longer name the pull. Upstream's rename
(`reconstructor_n32`) came in with the rebase without a conflict.

| Check | Result |
| --- | --- |
| `scripts/check_tree.sh` | passed |
| the fast gate | 15 of 15, 43.8 s, the one expected failure (MLX exception 40) |
| `unit_core` | 242/242, `error` 11 checks (the CUDA out-of-memory test among them) |
| `unit_kernels suite=reconstructor device=all` | 471/471 |
| `bench_recon_pcg suite=accuracy n=160 device=gpu`, twice | 7/7 each; the stable lines the same |
| `bench_workflow suite=pcg mode=agree size=small` | agree, the digits of `20c2cf1` (5.943e-06 to 8.972e-06, bound 3.346e-05) |
| `pcg` at 1 x 8, bench, `passes=3` | CPU 3.665, 3.732 s; GPU 0.5881, 0.5939 s; 6.26 (4.38 at `20c2cf1`) |
| `cuda_session.sh steps=E5,E6,E7 nthr=8` | 30 steps ok, one skipped (the split at the best part count, which is 1); E5's four suites 0 lines differ between invocations |

The rewritten PCG toy on the card: `end_accum` 0.120 s (0.332 at `20c2cf1`), `solve_2` 0.111, `solve_5` 0.175,
`set_raw_accum` 0.169 (unchanged: finding 5 stands). Phase 7's ratios again at this `HEAD`: K1 1.254 (cells 0.884 to
1.319), K2 2.03, K3 1.14, K5 1.93: the same verdicts.
