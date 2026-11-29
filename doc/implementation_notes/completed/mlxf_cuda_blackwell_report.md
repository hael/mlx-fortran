# Report of the first session on a Blackwell card (`mlxf_cuda_blackwell`, roadmap rank 5c): the first visit

Plan: [`mlxf_cuda_blackwell.md`](../planned/mlxf_cuda_blackwell.md); its Progress holds the detail, entry by entry.
Run on `fwl-c143206` at work (Red Hat Enterprise Linux 8.10, glibc 2.28, two Xeon Platinum 8268: 48 cores, 96
logical; 251 GB; one NVIDIA RTX PRO 5000 Blackwell, 48 GB, `sm_120a`, driver 580.105.08, in a PCIe generation 3
slot, also the desktop's card), 2026-11-29, with Hans there, from base `2edf95f` on the branch `cuda-blackwell`.
CUDA 13.0.88 and cuDNN 9.14.0 (the site's modules), GCC and GNU Fortran 15.2.0, CMake 3.26.5, Python 3.11 for the
scripts; MLX 0.32.4 and mlx-c 0.8.0 built by the session. Evidence paths are under
`build/cuda_blackwell/2026-11-29/` of the clone at work (packed as `build/cuda_blackwell/2026-11-29.tar.gz`); every
command is in its `commands.txt`. Reached: Phases 0 and 1, Phase 2's item 2, Phase 4's items 1 and 2, and one row of
Phase 7. Not reached: section 9.

## 1. Findings for the M5

What on this platform contradicts an assumption a Mac design makes today, each with its number.

1. **The card's memory, not the cores, bounds the number of jobs on one GPU.** A part's memory on the card does not
   shrink with its share of the work: twice the parts hold twice the memory (*measured*, bench size: `match` 14.6 GB
   at 3 parts and 28.4 GB at 6; `pose` 12.3 and 24.3 GB; `reproject` 30.2 GB at 3 and 38.6 to 39.1 GB at 4). A 48 GB
   card with 47 GB free holds 4 `reproject` jobs, about 9 `match` jobs and about 11 `pose` jobs at box 160 (the
   last two *derived* from the per-part figures 4.7 to 4.9 and 4.1 GB), on a host whose 96 logical cores would run
   12 jobs of 8 threads. On unified memory this never bound.
2. **A host array allocated per batch or per pass is cheap on a Mac and expensive on Linux.** 78 % of an insertion
   pass with the GPU is spent in the form that inserts nothing (0.279 of 0.355 s a half of 1,000 plane copies, one
   process); the same form costs the M5 a twelfth (0.0117 s a batch of 500 against 0.139 s). A third of the pass is
   the kernel handing fresh pages to arrays freed in the pass before: with glibc told to keep its memory the form
   takes 0.186 s, 806,001 page faults become 16,777. In the `insert` workflow at 6 x 8 the CPU route gains more
   from it (0.726 to 0.577 s) than the GPU route (0.624 to 0.603 s). The pull's kernels are 0.038 s a batch, 1.5
   times the M5's.
3. **MLX's CUDA backend divides a complex64 array by a real one up to 2 ulp from the float quotient;** its CPU
   backend and Metal do not. The reconstructor's density correction therefore differs from the host route in 12.6 %
   of its words on the card, while the pull's stored halves are the host route's bit for bit, as on Metal.
4. **OpenMP past 8 threads a process goes backwards on this host.** `pcg`'s CPU route takes 55.97 s a pass with 48
   threads and 4.361 s with 8; the driver's rule (one process with all the threads of the setting) therefore made
   the CPU/GPU ratio 71 where it is 5.5. Hans's rule for SIMPLE: 8 threads a job (10 at most), the remaining cores
   as more jobs, and the hyperthreads count.
5. **The hyperthreads help some CPU routes and hurt others.** From 6 to 12 parts of 8 threads: `match` 18.04 to
   12.91 s a pass, `insert` 0.726 to 0.542 s, `pose` 14.49 to 21.71 s.
6. **Two failures of the suite are rounding the Mac's tolerances did not foresee.** The fused pose evaluation under
   the correlation objective is 14.8 times Metal's frozen value on one seed; one sample of 6.9 million of the
   `reproject` workflow's GPU sections is 2.5 % past its gate. Section 10.
7. **glibc 2.28's `exit` is not safe for concurrent callers,** and the library's one-thread guard made every thread
   of a region stop at once: with the CUDA libraries loaded the process ended on a signal. Fixed (section 3).

What agrees: the library, its suite and all six kept kernels' CUDA sources run on the card at the first attempt;
the fused tail gives the compiled tail's bits; the pull gives the host route's bits; `match`, `pose` and `pcg`
agree between their routes within the Mac's bounds.

## 2. What was learned, with evidence

- **Bring-up.** MLX 0.32.4 builds against CUDA 13.0 (the first build with 13.0) and runs on `sm_120a`. The gate
  after the fixes (`gate3/`): both builds from scratch with zero warnings; of 13 fast-gate entries 11 pass in both
  builds; `object_contracts` passes (34 guard members); `unit_fast` fails one assertion, the expected one (Apple
  question 40); `unit_kernels` fails two, section 10's first item. Every kept kernel runs its fused form on the
  card: the only refusal lines are those of the tests that force one. `scripts/check_cuda_sources.sh`: 18 records
  by 2 architectures compile (`phase1/cuda_sources/check.log`).
- **The workflows' agreement** (`phase2/agree/`, `size=small`, 48 threads): `match` rows differ by 3.802e-07 (bound
  9.589e-07); `pose` 8.340e-08 rad and 7.469e-07 pixels (bounds 1.221e-06 and 2.110e-06); `pcg` 5.9e-06 to 9.0e-06
  (bound 3.346e-05); `insert` stored halves 0 words apart, corrected halves 102,426 of 811,008 (finding 3,
  `phase2/repro/complex_divide.c`: 702,576 of 2,000,000 words on the GPU stream, 0 on the CPU stream); `reproject`
  one sample at 2.975e-05 against the gate 2.903e-05. Both misses repeat to the digit.
- **The driver on Linux** (`phase4/`): `nproc`, GNU `time -v` and the card's memory columns work. The card's guard
  refused every split after a CPU seed (fixed); it does not tell a CPU pass from a GPU pass (not fixed, section 8).
- **The record** is section 7. **The insertion's split** is finding 2, `phase7/insert_split/`.
- **Red Hat 8 against the Ubuntu the scripts were prepared on:** `python3` is 3.6.8, under the floor (the session
  put 3.11 first on `PATH`); OpenBLAS's `lapacke.h` and `cblas.h` are in `/usr/include/openblas`, which MLX's
  configure does not search (`CMAKE_INCLUDE_PATH` in the environment of `build_mlx_deps.sh`); the libraries carry
  `RPATH` and not `RUNPATH`; `nproc` and the records' `cores` count 96.
- **GNU Fortran 15.2 raises one more `-Wuninitialized` false positive** than the Mac's 16.2 (the projector tester's
  `test_chain_rows`); the Release build stopped on it under `MLXF_WERROR`.

## 3. What changed, phase by phase

Diffs: `patches/before_gate3.diff` (everything but this report and the last Progress entries); the commit holds all.

- **Phase 1.** `src/test/toys/projector/mlxf_toy_projector_tester.f90`: `ent%rows` allocated with `source=` instead
  of a reallocating assignment. `src/core/runtime/mlxf_error.f90`: `mlxf_fail`'s write and stop inside
  `!$omp critical (mlxf_hard_stop)`. `src/core/fast/mlxf_fast_layers_tester.f90`: the masked case of
  `test_fused_attention` under `metal_check_runs` (MLX's CUDA vector kernel takes no array mask, its cuDNN kernel
  no float32; the unmasked and causal cases run and pass on the card). `scripts/build_mlx_deps.sh`: the header's
  sentence on `libnvrtc-builtins` at run time, and the help's line range.
- **Phase 4.** `scripts/run_parts.sh`: the card's guard reads a recorded share of 0 as a measurement.
  `scripts/run_workflow.sh`: the third invocation removed (Hans's ruling); `README.md`: its sentence.
  `benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md`: new.
- **The plan:** Progress, four rows of the file table.

## 4. Decisions taken and Hans's rulings (all 2026-11-29)

- The branch `cuda-blackwell` ("we should create a separate branch cuda-blackwell that we do the work in").
- The toolkit: the installed CUDA 13.0 with cuDNN 9.14.0, decision 3 (a) (*the session's*; 12.8 also qualified).
- No `compile_cuda.sh`: asked by Hans, answered no by the session (the existing scripts cover it; the hand-made
  parts are the site's settings); not ruled further.
- `insert`: "Time it, record apart." `reproject`: "Time it, diagnose after." The hard stop: "Fix here, after the
  benchmark."
- Decision 5 amended for this host: 8 threads a part, the hyperthreads counted ("it is rarely useful to run more
  than 10 threads ... it doesn't scale very well above 6-8 OpenMP threads"; "htop shows 96 cores and you actually
  get speedups from hyperthreading with SIMPLE"). Nothing on the GPU side changes for it ("we can just let it be
  the way it is, and let multiple jobs hitting the GPU").
- The third invocation removed ("It will be up to the person doing benchmarking to run repeats").
- The record's runs at `passes=3`, and `pcg` as one process of 8 threads (*the session's*, from the rulings).
- The insertion's split measured and its levers documented with no decision ("We should document these levers
  somewhere. No decision needs to be done right now"; "document the host memory finding with the levers"): the
  plan's Progress, Phase 4's entry.

## 5. To check on a Mac

Each edit to a file a Mac build compiles or a Mac run reads. None could be run on Metal here.

| File | What changed | Why a Mac runs what it ran | Covered by |
| --- | --- | --- | --- |
| `src/core/runtime/mlxf_error.f90` | `mlxf_fail` in a named critical section | one thread: the same write, flush and stop. Several threads at once: one message instead of one per thread, the same status | `mlxf_test_exec expect_aborts object_contracts` (the five `guard_region_*` and `guard_openmp_region` members), every other guard member |
| `src/core/fast/mlxf_fast_layers_tester.f90` | the masked fused-attention case under `metal_check_runs` | on a Metal GPU the function returns true and the same statements run in the same order | `unit_fast` (`fast_layers`) |
| `src/test/toys/projector/mlxf_toy_projector_tester.f90` | `allocate(ent%rows, source=...)` after a `deallocate` | the same bounds and values as the assignment | `unit_kernels suite=projector_chain` |
| `scripts/run_workflow.sh` | no third invocation; `MODES` gone | a behaviour change, ruled: a Mac run now stops after two invocations a mode | `scripts/run_workflow.sh insert nparts=2 nthr=4 size=small` |
| `scripts/run_parts.sh` | the card's guard | the branch is under `CUDA_GPU`, empty on macOS | the same run |
| `scripts/build_mlx_deps.sh` | a comment, the help's range | no statement of a build changed | `scripts/build_mlx_deps.sh --help` |
| `README.md` | one sentence | text | |

## 6. Deviations from the plan, and files changed outside its table

- **The benchmark's setting** is not decision 5's `nparts=3 nthr=P/3`: ruled (section 4). The run at 3 x 16 exists
  as evidence (`workflows/`).
- **`insert` and `reproject` were timed though their routes disagree** (decision 16 says a route that disagrees is
  not timed): ruled.
- **The record's passes are 3, the dry run's threads 24** (the plan: 9 and 2): time.
- **Not every command is a step of `scripts/cuda_session.sh`** (decision 9): the agreement, the workflows and the
  insertion's split were run by hand and are in `commands.txt`; the script is unchanged. It also takes `nproc` for
  its thread counts where the amended decision 5 wants 8 a part.
- **Stopped by the session:** two runs of its own (the first dry run, whose splits the guard refused; the first
  start of the record at 6 x 8, to take `pcg` out). The first time its `pkill` pattern also matched its own shell;
  the orphaned parts were ended by PID. Nothing of anyone else's was touched.
- **Files outside the table as written at the base,** each with its row added: the projector tester,
  `mlxf_error.f90`, `README.md`.
- **`~/src/mlx`** was cloned by the session and stands at `v0.32.4`; `~/src/mlx-c` is Hans's, untouched.

## 7. The numbers

The record: `benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md`, bench size, 8 threads a part, `passes=3`, two
invocations a mode, seconds a pass (*measured*). The M5's ratio is `benchmarks/M5_Nov29_26.md` at 3 x 10: another
machine, another commit, nine passes.

| Workflow | Parts | CPU, each | GPU, each | CPU / GPU | Spread CPU, GPU | The M5 |
| --- | --- | --- | --- | --- | --- | --- |
| `insert` | 6 | 0.717, 0.7354 | 0.6181, 0.6293 | 1.16 | 2.57 %, 1.80 % | 0.83 |
| `insert` | 12 | 0.5098, 0.5733 | 0.6654, 0.6917 | 0.80 | 12.44 %, 3.95 % | |
| `match` | 6 | 18.03, 18.04 | 0.9604, 0.897 | 19.42 | 0.05 %, 7.07 % | 13.38 |
| `reproject` | 4 | 2.596, 2.634 | 0.5634, 0.5454 | 4.72 | 1.46 %, 3.30 % | 5.86 |
| `pose` | 6 | 15.46, 13.52 | 3.065, 3.573 | 4.37 | 14.38 %, 16.55 % | 4.95 |
| `pcg` | 1 x 8 | 4.352, 4.37 | 0.7764, 0.805 | 5.52 | 0.42 %, 3.69 % | 3.13 |

Beside it: `reproject` with the GPU fails at 6 and 12 parts (the card's memory; a message, no crash); `match` and
`pose` at 12 parts were refused by the guard, their CPU routes measured apart (`workflows_cpu12/`: 12.91 and 21.71 s);
the run at 3 x 16 (`workflows/`): `insert` 1.26, `match` 15.20, `reproject` 3.66, `pose` 3.56, `pcg` at 1 x 48
70.98. The insertion driver, one process, a half of 1,000 copies, two invocations: `null` 0.2789, 0.2817 s; `pull`
0.3554, 0.3606 s; `graph` 0.9425, 0.9445 s: the pull at 2.65 times the graph form's rate (Phase 7's row for K6 at
one process; the verdict needs the best part count, not reached).

## 8. Proposals for the shared record

- **The setup guide, section 8:** something has run on a GPU; CUDA 13.0 builds; Red Hat's two settings
  (`CMAKE_INCLUDE_PATH=/usr/include/openblas`, a `python3` of 3.7 or newer); `compile_clean.sh` installs nothing
  while the gate is red on CUDA, so `MLXF_TEST_EXEC` names the build tree's executable; `compile_clean.sh` starts
  with `rm -rf build`, which holds this plan's evidence directory.
- **The test policy** (`doc/policies/test_environment_policy.md`, the workflow driver): the third invocation is
  gone. `scripts/workflow_summary.py`'s `--within-spread` is called by nothing now.
- **The driver:** a seed per mode, and the card's guard told the mode (it refused CPU passes from GPU rows and could
  not refuse the first GPU split); the thread count of a one-process workflow capped (finding 4); the records'
  `cores` physical or labelled.
- **The gate on CUDA:** a way to count the known failures apart, so that a compile script installs.
- **The toys' memory on the device:** a budget divided among the parts, if finding 1 is to be lifted (a design
  question; nothing was changed).
- **The roadmap's rank 5c:** the first visit done to Phase 4; Phases 3 and 5 to 8 open.
- **Questions for the MLX team** (drafts): (1) on CUDA a complex64 array divided by a float32 array differs from
  the float quotient by up to 2 ulp in 35 % of words, where the CPU and Metal backends give it exactly
  (`phase2/repro/complex_divide.c`); is the CPU backend's result the intended one? (2) `force_fused` attention with
  an array mask in float32 is refused on CUDA and accepted on Metal: intended?
- **A decision record for the insertion's levers** (the plan's Progress has the six).

## 9. What was not reached

Phase 2's items 1 and 3 to 6 (the accuracy suites twice, the fused forms' deviations, the launch limits; item 4,
the pull's bit identity, is answered by the `insert` agreement); Phase 3 (the transfer costs); Phase 4's items 3 and
4 as tables (the stages against the Macs', the predicted bus cost); Phases 5, 6, 7 (but K6's one-process row) and 8;
decision 9's steps in `scripts/cuda_session.sh`; the diagnosis of `reproject`'s one sample.

## 10. Left open for Hans

1. **The fused pose evaluation, correlation objective, noisy fixture, seed 1:** rotation 1.630e-06 against Metal's
   frozen 1.102e-07 (14.8 times), shift 1.169e-06 against 2.673e-07 (4.4 times); one particle takes 8 passes where
   the graph form takes 6. Past decision 6's factor of ten, so no CUDA tolerance was frozen and the two assertions
   fail. Recommendation: measure the fused form against the graph form on the card first (Phase 2, item 3), then
   rule.
2. **`reproject`'s sample:** to be located (ruled: after the benchmark; not done).
3. **The record's label:** the default was taken.
4. **The levers** of the insertion: no decision asked.

## 11. Commit message

```
The first visit to a Blackwell card: MLX's CUDA backend runs the library, the suite and the six kernels on an
RTX PRO 5000 (CUDA 13.0); the workflows' record at 8 threads a part; the fixes the card and Red Hat 8 asked for

New: benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md (the workflow benchmark's summary on the card),
doc/implementation_notes/completed/mlxf_cuda_blackwell_report.md (the visit's report).

mlxf_fail stops from one thread (a named OpenMP critical section): with every thread of a region stopping at
once, glibc 2.28's exit let the CUDA libraries' exit handlers meet and five guard members ended on a signal.
The masked case of the fused attention test is a Metal-only check (MLX's CUDA kernels take no array mask in
float32). The projector tester allocates a component explicitly (a -Wuninitialized false positive of GNU
Fortran 15.2 under MLXF_WERROR). run_parts.sh: the card's guard reads a share of 0 as a measurement.
run_workflow.sh: no third invocation (Hans, 2026-11-29); the README's sentence. build_mlx_deps.sh: the header
on libnvrtc-builtins at run time. The plan's Progress: Phases 0, 1, 2 (item 2) and 4, the rulings, the
insertion's levers.
```
