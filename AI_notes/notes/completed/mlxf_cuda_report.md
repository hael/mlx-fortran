# Report of the CUDA runs prepared on dell2 without a GPU: Part A (`mlxf_cuda_prep`, roadmap rank 5a) and Part B (`mlxf_cuda_twins`, rank 5b)

A part per run: [Part A](#part-a-run-mlxf_cuda_prep-the-preparation), then [Part B](#part-b-run-mlxf_cuda_twins-the-kept-kernels-cuda-sources).

## Part A, run `mlxf_cuda_prep`: the preparation

Plan: [`mlxf_cuda.md`](mlxf_cuda.md), Part A, Phases 0 to 5 (its Progress holds the detail, phase by
phase). Run on dell2 (Ubuntu 26.04.1, kernel 7.0, Intel Core Ultra 7 366H, 16 CPUs, 61 GB, no GPU and no NVIDIA
driver), 2026-11-27, 09:29 to 12:10 EST, unattended, from base `1426c10` (the plan's commit), in a copy of the
checkout; nothing committed. One ruling, R1 (below). CUDA 12.9.1 in `/opt/cuda-12.9` (six declarations of its
`crt/math_functions.h` given `noexcept (true)` by Hans for glibc 2.43), cuDNN 9.28.1, `g++-14` as nvcc's host
compiler, GCC and GNU Fortran 15.2, CMake 4.2; MLX 0.32.4 and mlx-c 0.8.0 built by the run. Evidence paths are under
`/home/hael/agent_runs/mlxf_cuda_prep/scratch/keep/phaseN/`; the diffs are the run's `review/phase_N.diff`
(`/home/hael/agent_runs/mlxf_cuda_prep/review/`). **Nothing has run on a GPU:** every CUDA build was built and
linked, never run, and every statement below about behaviour on a card is code Part C runs first.

### What was learned

1. **MLX with CUDA builds on dell2 from one command.** `scripts/build_mlx_deps.sh --cuda --cuda-arch '100a;120a'`
   builds MLX 0.32.4 and mlx-c 0.8.0 for both Blackwell targets in 518 s (*measured*) and reproduces Hans's hand
   probe file for file (2,065 files, headers and CMake packages identical, 99 cubins per architecture; *exact*). It
   refuses the known failures before the 9-minute build: a toolkit MLX refuses, a host compiler nvcc refuses, the
   glibc 2.41+ clash with CUDA 12's math header (with the one-line fix, never applied by the script), no cuDNN 9, no
   stub, no architecture on a machine without a GPU.
2. **What a CUDA program needs at run time from outside the prefix** is the driver's `libcuda.so.1` and, found here,
   the toolkit's `lib64` on the loader path: MLX compiles kernels with NVRTC, which opens `libnvrtc-builtins` by
   name. The setup guide says so; the script's header comment still says "only the driver" (left for Phase 21).
3. **A CUDA build without a GPU cannot allocate,** as Metal without a device cannot (MLX's allocator asks
   `cudaMemGetInfo` at start-up). The library and the tests treat it so: four sessions, Metal or CUDA with or
   without a GPU, plus CPU-only. Without a driver a CUDA build does not even load, so dell2 links through the
   toolkit's stub (`MLXF_CUDA_STUB_DIR`, build only).
4. **One kernel type carries both sources** (decision 6, option A): `mlx_custom_kernel` from
   `mlx_custom_kernel_spec` with `cuda_source` and `shared_memory`; the backend is read once at construction. A
   kept kernel gains a CUDA source and changes nothing else.
5. **The tests' CUDA sources compile for `sm_100a` and `sm_120a` exactly as MLX will compile them,** checked on a
   machine without a GPU by `scripts/check_cuda_sources.sh` (MLX 0.32.4's wrapping, NVRTC with MLX's options). It
   found an MLX defect: a negative integer template argument puts `-` into the kernel's function name on CUDA
   ([Apple question 40](../planned/apple_questions.md)); one assertion of `unit_fast` will fail at work
   until MLX changes.
6. **Part C is one command:** `scripts/cuda_session.sh` records the machine, builds both trees, runs E1 to E6 and
   packs a small tarball; `--gate` is the CUDA release check. On dell2 it ran every CPU part and printed a SKIP line
   for each GPU part. `run_parts.sh` now guards the card's memory beside the host's.
7. **Nothing changed on the base's counts:** CPU-only Debug and Release pass with 4,483 checks and 34 guard members
   per build and the same five GPU-only skips, after every phase.

### What changed, phase by phase

| Phase | Diff | What |
| --- | --- | --- |
| 0, the base and the probe | `review/phase_0.diff` | Progress only: the toolchain, the probe's result (its two errors diagnosed as the plan's items 5a and 5b), the base's CPU-only counts, the base linked against the probe's prefix |
| 1, `--cuda` | `review/phase_1.diff` | `scripts/build_mlx_deps.sh` (`--cuda`, `--cuda-arch`, the checks, cuDNN paths, run paths, the stub and the link check, `mlxf_deps.txt`); `cmake/Dependencies.cmake` (`MLXF_CUDA_STUB_DIR`) |
| 2, the backend query and the fourth session | `review/phase_2.diff` | `mlx_cuda_is_available` (`mlxf_device`, `mlxf.f90`, the parity ledger); the refusals per backend; `MLXF_REQUIRE_GPU` ON for a CUDA MLX (`CMakeLists.txt`, `cmake/Dependencies.cmake`); the session classifier and `metal_check_runs` (`mlxf_test_utils`, four testers); rule `devquery` (`check_rules.py`); `ci_cpu_job.sh`; the outside programs, the quickstart, the API reference; the two policies |
| 3, the kernel API and its tests | `review/phase_3.diff` | `mlx_custom_kernel` and its spec (`mlxf_fast`, `mlxf_defs`, `mlxf.f90`), `mlx_metal_kernel` renamed in six toy and bench files and the consumer checks (126 lines, the rename only); a CUDA source for every test kernel and the named-only sub-suite `kernel_sources` (`mlxf_fast_tester`, the registry, `mlxf_test_exec`'s `records=`); **new** `scripts/check_cuda_sources.sh`; the parity ledger's 13 CUDA kernel lines; Apple question 40; binding policy section 12 |
| 4, the memory guard and the session script | `review/phase_4.diff` | `scripts/run_parts.sh` (the card's memory: guard, samples, five columns on a CUDA host only); the polar bench's budget on CUDA; **new** `scripts/cuda_session.sh` |
| 5, the record | `review/phase_5.diff` | the setup guide's section 8 (CUDA), the binding policy (transfers on a discrete card, sections 4, 8, 10, 17), `README.md`, the roadmap's rank 5a row, the index, the history; this report |

**Why macOS is unaffected,** file by file in Progress. In short: the CUDA branches of the scripts and of CMake run
only on Linux with `--cuda`, `MLXF_CUDA_STUB_DIR` or a `libmlx.so` that links `libcuda.so.1`; the build script's
macOS and CPU-only commands traced identical (27 of 28 cases, `--help` the intended difference); the kernel type
takes Metal's path on every non-CUDA build, with the same calls in the same order; every Metal-only check runs on
Metal as before (`metal_check_runs` is true there); `run_parts.sh` writes byte for byte as before where
`nvidia-smi` does not answer. What does change on a Mac: the public name (`mlx_metal_kernel` became
`mlx_custom_kernel`, as ruled) and the printed session text of the outside programs ("Metal or CUDA"; their
branches and exit statuses are unchanged).

### Decisions taken under delegation

| Decision | Reason | Where |
| --- | --- | --- |
| Base `1426c10` (the plan's commit) | its code equals `bb52e8f`, where section 2 was checked | Progress, Phase 0 |
| The CPU-only prefix copied from run `mlxf_linux`; the probe's prefix copied, the base linked against it | same tags, machine and compiler; "copy, do not reuse"; a CUDA-linked base to compare with | Phase 0 |
| The named-only sub-suites run in every count; `TMPDIR` in the run's scratch | the run's instructions name every sub-suite; rank 2h's lesson | Phase 0 |
| Prefixes in the run's scratch; sources from the tags' archives | the repository's `.deps` is not the run's; the fence refuses cloning | Phase 1 |
| One host compiler (nvcc's, with its `gcc`) for all of MLX and mlx-c | one libstdc++ and ABI, as the probe built | Phase 1 |
| The driver detected by the loader (`dlopen("libcuda.so.1")`), in the script and in CMake | the question is whether a program would load | Phase 1 |
| The glibc clash detected by reading the header, and stopped with the fix, never applied | the toolkit is never edited by a run (section 7) | Phase 1 |
| `CMAKE_INSTALL_LIBDIR=lib` on the CUDA branch only (review) | RPM distributions install to `lib64`; the CPU-only commands stay byte for byte | Phase 1 |
| Every real build from a frozen copy of the script | an edit while bash read the running script was undone (sha256 checked) | Phase 1 |
| A CUDA build without a GPU treated as Metal without a device | MLX's allocator cannot start without one | Phase 2 |
| Counts kept equal by rephrasing, not adding (`test_backend`, the device keys) | acceptance 1 holds the gate to the base's counts | Phase 2 |
| A CUDA MLX recognised from `libmlx.so`'s `NEEDED libcuda.so.1`; `MLXF_REQUIRE_GPU` declared after the dependencies | the installed headers and package differ by nothing usable; the default must see them | Phase 2 |
| Rule `devquery` holds the classifier itself to both queries | a missing CUDA query there misclassifies every test | Phase 2 |
| One shared `header`, no `cuda_header`; a non-CUDA build keeps the Metal path | no kernel needs one; CPU-only messages and counts unchanged | Phase 3 |
| A missing backend source refused through `new`'s `status` | a toy must be able to fall back | Phase 3 |
| New checks only in the named-only sub-suite `kernel_sources` | the gate's counts stay the base's | Phase 3 |
| Records written by the test executable (`records=`), not parsed from Fortran | the wrapping depends on the dtypes and ranks a test applies | Phase 3 |
| NVRTC through `ctypes`, not nvcc | MLX compiles with NVRTC and an option nvcc lacks | Phase 3 |
| A failure counted as MLX's only when the source compiles under a valid name | pins the defect and still proves the source | Phase 3 |
| `check_cuda_sources.sh` not in the static gate | it needs a build, a toolkit and MLX's source | Phase 3 |
| The card guarded beside the host; its share per process from the device-wide peak | a part holds both; `nvidia-smi` gives no per-process figure | Phase 4 |
| The card's columns only on a CUDA host | every other reader of the table stays byte for byte | Phase 4 |
| The session's fixed parameters (`nthr` = cores / parts, the suites' defaults, two invocations, n = 160 for accuracy, no `distributed_ring`) | written once in the script, changed in one place at work | Phase 4 |
| SIMPLE's case and grid files as inputs (`--cases`, `--grid`), not repository files | no SIMPLE data in the repository | Phase 4 |
| The setup guide's CUDA section states what was built (12.9 only) and what was checked against MLX's source (`CUDA_HOME` or `CUDA_PATH`, the PTX cache) | the guide is read at work, where nothing here has been run | Phase 5 |
| The roadmap's rank 5 row keeps the three parts and gains a rank 5a row for this run | one row per delivered run, as rank 2h | Phase 5 |

### Deviations from the plan

- **Ruling R1 (Phase 3).** The row the run added for decision 6's rename named `..._workspace_tail.f90` and the two
  kernel-forms bench files without their directories; the fence matches full paths, refused the tail file, and the
  driver stopped the phase. Hans ruled it an omission of the table's form, not of its scope ("renamed in the same
  change"): the controller rewrote the row with the six full paths, Phase 3's work stood, and the run resumed,
  re-ran its gates on the unchanged tree and recorded the ruling (Progress, Phase 3; history, 2026-11-27).
- **Files added to the table, each before its edit:** `test/consumer/` gained Phase 2; `docs/guides/quickstart.md` (2),
  `docs/reference/api_reference.md` (2, 3), the six toy and bench files (3, under R1), `scripts/mlxf_consumer_checks.py` (3),
  `test/mlxf_test_exec.f90` (3), and Phase 3 on `AI_notes/notes/planned/apple_questions.md` and the registry.
- **Decision 9's "nvcc" became NVRTC** (above): nvcc cannot compile the source as MLX does.
- **`run_parts.sh` was run with a test double and a fake `nvidia-smi`,** not a real benchmark: none of the series runs
  on a CPU-only MLX (the polar table's budget and the projector's timing need the GPU). Part C runs the real ones.
- **The ABI probe needed no change:** it listed `mlx_fast_cuda_kernel` and its config at the base already.
- **CUDA 12.8 and 13.0 are traced, not built:** only 12.9 is on dell2; 13.0 is first built at work (decision 2).
- **Process:** in Phase 3 a wait matched an old completion marker and the CUDA builds were started again beside a
  finished chain; they did not overlap (recorded in Phase 3's Progress).

### Evidence against the baseline

- **The base's CPU-only suite** (Phase 0): Debug 4.9 s and Release 18.2 s from scratch, zero warnings, fast gate 13 of
  13, 4,483 checks and 34 guard members per build, five GPU-only skips, four named-only sub-suites pass
  (`keep/phase0/`). After Phases 2, 3, 4 and 5 the counts and skip lines are identical in both builds
  (`keep/phase2/area_counts_cpu.md`, `keep/phase3/area_counts_cpu.md`, `keep/phase4/area_counts_session.md`,
  `keep/phase5/`).
- **The CUDA link:** the base linked against the probe's prefix with zero warnings (Phase 0); after Phases 1 to 5 the
  library and `mlxf_test_exec` link against the script's prefix in Debug and Release with zero warnings
  (`keep/phase5/cuda_build_{release,debug}.log`; not run).
- **The build script:** the `--cuda` prefix equals the probe's (`keep/phase1/compare_prefix_final.log`); the macOS and
  CPU-only branches traced (`keep/phase1/trace/`); 31 `--cuda` cases traced, the clash's plant refused.
- **The kernel sources:** `check_cuda_sources.sh` compiles every record, 10 records for each of `sm_100a` and
  `sm_120a`, with the one expected non-compilation and question 40 named; its plant exits 1; another MLX version
  exits 2 (`keep/phase3/`).
- **The install checks:** `check_install.sh`, `check_embed.sh` and `check_toy_offstate.sh` (135 lines) pass
  (Phases 2 and 3).
- **The session:** `cuda_session.sh` ran to its end on dell2 in 1,012 s (15 steps ok, 9 SKIP lines, E1 passed;
  `keep/phase4/session_full_*`), and `--gate` passed on the final tree (`keep/phase5/session_gate5.log`).
- **The static gate** passes after every phase (`keep/phaseN/check_tree*.log`); rule `devquery`'s plants fail.

### Left open for the maintainer

- **The controller's macOS gates on the M5** (section 5): Debug and Release from scratch, the fast gate, every unit
  area, the static, install, embed and off-state checks, the toys' identity set. In particular: the renamed kernel
  type on Metal (`unit_fast`, the toys' kernel forms), the Metal-only checks under `metal_check_runs`, `/bin/bash`
  3.2 on the new code of `build_mlx_deps.sh` and `run_parts.sh`, and the outside programs' new session text.
- **Merging with the K runs:** a K run that adds a use of `mlx_metal_kernel` or its spec after this base renames it
  on merging; conflicts on the six toy and bench files are the rename alone (126 lines).
- **Apple question 40** is open, not sent.
- **For Part C (at work):** bring SIMPLE's `polar_case.txt` and `shiftmap_grid.txt` for the polar steps; put the
  toolkit's `lib64` on the loader path unless the toolkit is in a default one; expect the one `unit_fast` assertion
  of question 40 to fail; read the polar bench's `device=cpu` rows on CUDA knowing their budget is the card's.
- **For Phase 21:** the header comment of `build_mlx_deps.sh` should name NVRTC's builtins beside the driver.
- **Proposed, not applied** (a register or skill edit needs your approval): `AI_notes/specification/architecture_principles.md:221` and
  `.github/skills/mlxf-modern-fortran/references/testing.md:55-57` describe the sessions as Metal's only; they
  should read "Metal or CUDA, each with or without a GPU, and a CPU-only MLX", with `MLXF_REQUIRE_GPU` ON by default
  on a CUDA build as on a development Mac. `apple_questions.md` items 21 and 28 (lines 215 and 343) keep the old
  names as history.
- **Parts B and C:** Part B (`mlxf_cuda_twins`, dell2, after K7) writes the kept kernels' CUDA sources and checks them
  with `check_cuda_sources.sh`; Part C (`mlxf_cuda_blackwell`, at work) runs `cuda_session.sh` on a card.

### Commit message

```
CUDA, Part A: MLX with CUDA built, the backend query, one kernel type for Metal and CUDA, the session script (run mlxf_cuda_prep, roadmap rank 5a)

scripts/build_mlx_deps.sh --cuda builds MLX 0.32.4 and mlx-c 0.8.0 with
CUDA 12.8 to 13.0 and cuDNN 9 for the named Blackwell architectures, with
run paths to the toolkit and cuDNN; it checks the toolkit, nvcc's host
compiler and the glibc clash of CUDA 12's math header first, and on a
host without a driver makes the stub directory mlx-fortran links through
(MLXF_CUDA_STUB_DIR, build only). mlx_cuda_is_available joins the
backend query; a CUDA build without a GPU is refused by name as Metal
without one is, the tests tell four sessions apart, Metal-only checks
skip by name on CUDA, and MLXF_REQUIRE_GPU defaults ON for a CUDA MLX.
mlx_metal_kernel becomes mlx_custom_kernel, whose spec holds a Metal and
a CUDA source (ruled); every test kernel has a CUDA source, and
scripts/check_cuda_sources.sh compiles them as MLX does with NVRTC for
sm_100a and sm_120a without a GPU (Apple question 40: a negative integer
template argument breaks MLX's kernel name on CUDA). run_parts.sh guards
the card's memory on a CUDA host; scripts/cuda_session.sh runs the CUDA
plan's measurements from one command and packs them. The setup guide
gains a CUDA section; the binding policy prices transfers on a discrete
card; README, the policies, the roadmap, the history and the index
follow. Ruling R1: the rename's file-table row names its six files by
full path.

On dell2 (no GPU) the CPU-only suite passes in Debug and Release at the
base's counts (4,483 checks, 34 guard members); the CUDA build of the
library and mlxf_test_exec links with zero warnings; nothing has run on
a GPU.

New files:
scripts/check_cuda_sources.sh
scripts/cuda_session.sh
AI_notes/notes/completed/mlxf_cuda_report.md
```

## Part B, run `mlxf_cuda_twins`: the kept kernels' CUDA sources

Plan: [`mlxf_cuda.md`](mlxf_cuda.md), Part B, Phases 10 to 12 (its Progress holds the detail, phase by
phase). Run on dell2 (the machine of Part A, no GPU and no NVIDIA driver), 2026-11-28, 07:58 to 09:22 EST,
unattended, from base `0e9ad43` (K7 committed), in a copy of the checkout; nothing committed. No ruling was applied
beyond the plan's. The toolchain and the prefixes are Part A's (`install-cpu`, `install-cuda-final`, read-only).
Evidence paths are under `/home/hael/agent_runs/mlxf_cuda_twins/scratch/keep/phaseN/`; the diffs are the run's
`/home/hael/agent_runs/mlxf_cuda_twins/review/phase_N.diff`. **Nothing has run on a GPU:** every CUDA source was
compiled by `scripts/check_cuda_sources.sh` (MLX 0.32.4's wrapping, NVRTC with MLX's options), never run, and every GPU
branch of the testers was compiled here and runs first on the M5 (Metal) and in Part C (CUDA).

### What was learned

1. **Six kernels are kept, not the two section 2 named.** K1's tail (with its rows variant), K2's gather, K3's
   pair-list kernel, K5's pose evaluation and K6's pull with its pre-pass; K4, K7 and K8 kept none. The K reports and
   the tree agree on every one; the bench kernels are measurement instruments their reports record, none a kept form.
2. **Every kept kernel now carries a CUDA source that compiles for `sm_100a` and `sm_120a` as MLX will compile it**
   (eight applications, the first attempt; *measured*), beside its Metal source, which is unchanged byte for byte (23
   string constants compared with HEAD, *exact*). The translation needed no emulation: CUDA has no `uint` (a local
   `typedef`), MLX's CUDA `complex64_t` is `cuda::std::complex<float>` (`real()`, `imag()`), `simd_sum` becomes a
   warp-shuffle tree over whole converged warps, MLX launches whole blocks of `min(threadgroup, grid)` threads, so
   every grid dimension that can overrun is guarded, and `metal::` math becomes the IEEE `f` functions.
3. **A refused kernel no longer stops anything.** Before, a CUDA build without a twin would have stopped the test
   executable at the first fused form, and K6's pull, the GPU default of the reconstructor, at its first insertion.
   Now each toy builds its kernel with a status, prints the refusal and runs its graph form (K3's is the list route);
   the testers pick a fused form only where its kernel builds and skip by name elsewhere; the benches refuse rather
   than time a fallback under the fused form's name; one GPU test per kernel shows the fallback.
4. **dell2's GCC 15.2 met three `-Wuninitialized` false positives in K5's toy** that the Mac's GCC 16.2 does not
   raise: the base did not build with warnings as errors. Phase 11 cleared them with the same values; every build is
   warning-free again.
5. **What Part C must add:** the session script's E6 compares only the tail and the gather; the pair-list kernel, the
   pose evaluation and the pull need their rows (below). NVRTC contracts `a*b + c` by default, and CUDA caps the
   grid's y and z at 65,535.

### Per kernel: the CUDA source and what Part C must measure

| Kernel (spec `name`) | CUDA source (file) | Part C measures |
| --- | --- | --- |
| K1 tail, `draw_posterior_rvec` and `_rows` | `mlxf_toy_polarft_workspace_tail.f90`: the pair from block and thread, `fmaf`, `expf`, `fmaxf`; the Metal pieces without built-ins shared | E6 `bench_polar_table tail=metal` against `tail=graph` at one process and at E3's best part count (decision 13's 30 %); `POLARFT_TAIL_ROW_TOL` and the rotation counts on CUDA (decision 12) |
| K3 pair-list kernel, `polar_pair_products` | `mlxf_toy_polarft_workspace_lists.f90`: a warp per (pair, bin), the sums by `__shfl_down_sync` to lane 0, `fmaf`; offsets guarded at 2^32 floats | **not in E6:** `bench_polar_table suite=neigh lists=pairs` against `lists=route` (its graph form) on the cones; `POLAR_NEIGH_PAIR_ROW_TOL` |
| K2 gather, `fproject_polar_batch_opt_kernel` | `mlxf_toy_projector_workspace.f90`: point and direction from block and thread, `sign` written out, `floorf`, `fabsf`, `fmaxf`, `real()`/`imag()` | E6 `bench_projector form=fused` against `form=graph`; `PROJ_FIXTURE_ERR`; the directions per tile at most 65,535 (`gridDim.y`) |
| K5 pose evaluation, `cartft_pose_normal_terms_kernel` | `mlxf_toy_cartft_workspace_fused.f90`: a block per entry, `__shared__` and `__syncthreads()`, warps for SIMD groups, shuffle sums, `rintf`, `cosf`, `sinf` | **not in E6:** `bench_cartft form=fused` against `form=graph` (and its `sweep` of threads and quanta); the cartft tolerances, by which the fused form is judged |
| K6 pull and pre-pass, `rec_insert_pull`, `rec_stencil_prepass` | `mlxf_toy_reconstructor_workspace_pull.f90`: the tile's origin `blockIdx * blockDim`, `fmaf`, `roundf`, `__fdiv_rn`, `sqrtf`, `fabsf`, `floorf`, `fmaxf`, `real()`/`imag()` | **not in E6:** `bench_reconstructor form=pull` against `form=graph`; the pull's bit identity with the host route (K6's acceptance for a twin); `REC_INS_TOLERANCES`; the plane copies per batch at most 65,535 (`gridDim.z`) |

### What changed, phase by phase

| Phase | Diff | What |
| --- | --- | --- |
| 10, the base | `review/phase_10.diff` | Progress only: the base measured on dell2 (CPU-only Debug and Release, the CUDA link, `check_cuda_sources.sh`), the `-Werror` finding, the list of kept kernels with their files, builders, testers, benches, Metal features and CUDA needs |
| 11, the CUDA sources | `review/phase_11.diff` | the six kernels' CUDA sources (40 Fortran files: those under `src/test/toys/` and `src/test/bench/`, `src/core/fast/mlxf_fast_tester.f90` and `src/test/framework/mlxf_test_defs.f90`); decision 18's fallback, probes, skip lines, (c) tests and the pair-list guard; the benches' probe checks; the warnings' fix; the mirror ledger, the test policy, the code map |
| 12, the record | `review/phase_12.diff` | this part of the report, the roadmap's rank 5b row, the index, the history, Progress |

**Why macOS is unaffected,** change by change in Phase 11's Progress. In short: a CUDA source is read only on a CUDA
build; on Metal every kept spec has its source, so the status builds make exactly the objects the function form
made and the fallback branches never run; the probes are true on Metal, so every tester runs every fused-form test
it ran before; the `refuse` arguments are optional and absent outside the (c) tests; the fixture's edit assigns the
same values in the same order. What does change on a Mac: `unit_kernels` gains the five (c) tests' checks (each
prints its toy's refusal line), and the pair-list kernel refuses a block past 2^32 floats, which its `uint` offsets
read wrongly before.

### Decisions taken under delegation

| Decision | Reason | Where |
| --- | --- | --- |
| The base measured with `MLXF_WERROR=OFF`, every warning listed, the fix left to Phase 11 | no test failed, the cause was diagnosed, the phase's exit is the list; zero warnings is Phase 11's gate | Progress, Phase 10 |
| The pair tail and the rows variant counted as K1's kernel; the bench kernels listed, not kept | the same builder and source; each bench kernel is its run's recorded measurement | Phase 10 |
| The warnings' fix: `refine_pose` allocates its batch first; the fixture's last step runs in `build` (`spec(6)`) | the one form that cleared GCC 15.2 (three others were tried); the same calls on the same random sequence | Phase 11 |
| Explicit CUDA sources beside the Metal ones, long pieces derived by named token replacements and diffed | the plan asks for renamed built-ins; a reviewer reads each difference | Phase 11 |
| The forced refusal is an optional `refuse` on the existing form selectors, building a spec with no source of either backend | no new public setter; MLX refuses it on every backend, so no platform branch enters a toy | Phase 11 |
| K3's fallback is the driver's (`polarft_calc%pair_kernel_refused`, the GPU only) | the list route is the pair-list kernel's graph form; the CPU device keeps its "GPU only" refusal | Phase 11 |
| The (c) tests in the regular testers' GPU branches | cheap, kept by decision 18, run wherever a GPU does; Metal's `unit_kernels` grows by them alone | Phase 11 |
| The kept kernels' records added to `kernel_sources`, the existing decision-9 list | one record writer, no new registry entry; Part C's E1 runs it already | Phase 11 |
| The benches refuse where a probe is false | a fallback must never be timed under the fused form's name | Phase 11 |
| The tolerance notes read "CUDA: measured on a CUDA device when ... first runs there" | the plan's "CUDA: measured in Part C" without a plan citation in code (the skill's rule) | Phase 11 |
| Four file-table rows added before their edits: `mlxf_test_defs.f90` (11), `mlxf_fast_tester.f90`, `scripts/toy_mirror.txt`, the test policy | the tolerance notes the phase names, decision 9's list, the ledger rule `mirror`, the skip line's policy | Phase 11 |
| This report holds Part B as a part of its own (Part A's sections one level down, their text unchanged); rank 5b as a row of its own | one report per plan, a part per run; one roadmap row per delivered run, as rank 5a | Phase 12 |

### Deviations from the plan

- **The base was measured without `-Werror`** (Phase 10): the run's configure line has `MLXF_WERROR=ON`, and the
  base did not build with it on GCC 15.2. The three sites are K5's, never built on dell2 before; Phase 11 cleared
  them and every later build used `MLXF_WERROR=ON`.
- **Six kernels, not two:** section 2, item 4 (checked at `bb52e8f`) predates K3, K5 and K6.
- **Metal's counts change** where section 2 says they stay the base's: `unit_kernels` gains the five tests decision 18
  (c) keeps. No other entry, group or digest line changes.
- **Two of the four added rows are Fortran files**, not records, ledgers or policies in the strict sense: the
  tolerance comments of `mlxf_test_defs.f90` (the phase's own text names them) and the record list of
  `mlxf_fast_tester.f90` (without it acceptance 2 could not be shown). Both are named in Progress for the controller.
- **The tolerance notes' wording** (above).
- **`check_cuda_sources.sh` needed no change**, though its row allowed one: the toys' records go through the existing
  writer.
- **Phase 10's "the gather's y dimension needs a guard" was wrong:** its threadgroup is one direction deep, so MLX
  launches exact blocks in y (the review; Phase 11's Progress).

### Evidence against the baseline

| | Base (Phase 10, `keep/phase10/`) | Final tree (Phase 11, `keep/phase11/`) |
| --- | --- | --- |
| CPU-only Debug / Release with `MLXF_WERROR=ON` | do not build (three sites, `werror_on_*.log`) | build, 0 warnings: 5.1 s (load 0.16) / 17.8 s (load 0.66) |
| The same with `MLXF_WERROR=OFF` | 3 / 7 warnings; fast gate 13 of 13 | (not needed) |
| Unit areas, both builds | 6,536 checks in 54 groups, 34 guard members, five GPU-only skips | identical (`area_counts_cpu.md`, *exact*) |
| CUDA Release / Debug link (`install-cuda-final`) | linked with `-Werror` off, 7 warnings | linked, 0 warnings, `-Werror` on; not run |
| `check_cuda_sources.sh` | 10 records (the wrapper's), as expected | 18 records (8 kept-kernel applications added), as expected; the plant fails |
| `kernel_sources` (named-only) | 22 checks | 38 checks |
| `cartft_calc_n64` (named-only, CPU) | (not run) | 44 of 44 |
| Metal sources | | 23 constants identical to HEAD |
| Static gate | passes | passes (`check_tree_end.log`) |

### Left open for the maintainer

- **The controller's macOS gates on the M5:** Debug and Release from scratch, the fast gate, every unit area (expect
  `unit_kernels` to grow by the five (c) tests' checks and no SKIP line), the toys' identity set (`e2d65e88`), the
  install, embed and off-state checks. The (c) tests and the probes' gates run there for the first time.
- **For Part C**, beyond decision 11's list:
  - add E6 rows for the pair-list kernel, the pose evaluation and the pull (the table above), and E5's cartft
    accuracy; `cuda_session.sh` (Phases 21 to 25) is the place;
  - NVRTC contracts `a*b + c` (MLX passes no `--fmad=false`): rounding-level, under decision 12;
  - CUDA's `gridDim.y` and `z` cap the gather's directions per tile and the pre-pass's copies per batch at 65,535
    (a launch above fails with a status, not a stop);
  - if decision 13 deletes the pull's twin, the reconstructor's `auto` form still chooses the pull on the GPU and
    falls back with a printed line at every accumulator: whether `auto` should choose the graph form there is a
    decision then;
  - the one `unit_fast` assertion of Apple question 40 still fails on CUDA (unchanged).
- **The pre-pass's own fallback is never run by a test:** it shares the pull's sources, so MLX refuses it only with the
  pull, which falls back first; checked by the compiler and by reading.
- **`mlxf_fast_tester.f90` imports the toys' spec builders** for `kernel_sources` (decision 9's tree-wide list): a
  core tester now depends on test code; moving the record writer to the test framework would undo that.
- **Proposed, not applied** (a skill or register edit needs your approval): the `mlxf-binding` skill and the binding
  policy's section 12 could carry a short "writing a CUDA twin" list (no `uint`; `complex64_t` is
  `cuda::std::complex`; `simd_sum` as a shuffle over whole converged warps; whole blocks, so guard every dimension;
  NVRTC contracts unless `fmaf`; `gridDim.y`/`z` at most 65,535), and `references/testing.md` the rule that a tester
  picks a fused form only where its kernel builds, with the named skip line.
- **Merging:** Part B edits K-run files (the toys and benches of K1, K2, K3, K5, K6); a K run after this base merges
  over them.

### Commit message

```
CUDA, Part B: the kept kernels' CUDA sources and their fallback (run mlxf_cuda_twins, roadmap rank 5b)

The six kept custom kernels gain a CUDA source beside their unchanged
Metal one, in the same spec: K1's fused tail and its rows variant, K3's
pair-list kernel, K2's polar gather, K5's pose evaluation and K6's pull
with its stencil pre-pass. Each compiles for sm_100a and sm_120a as MLX
0.32.4 compiles it (scripts/check_cuda_sources.sh, NVRTC, through the
kernel_sources records); nothing has run on a GPU. A kernel MLX refuses
(no source of its backend) no longer stops: each toy builds it with a
status, prints the refusal and runs its graph form (K3's: the list
route); the testers pick a fused form only where its kernel builds and
skip by name elsewhere; one GPU test per kernel forces the refusal
through an optional refuse argument of the form selectors; the benches
refuse rather than time a fallback. The pair-list kernel refuses blocks
past its 32-bit offsets. GCC 15.2's three -Wuninitialized false
positives in the cartft toy are cleared with the same values. The mirror
ledger, the test policy, the tolerance notes, the roadmap, the history
and the index follow.

On dell2 (no GPU) the CPU-only suite passes in Debug and Release with
warnings as errors at the base's counts (6,536 checks, 34 guard
members); the CUDA build links with zero warnings.

New files: none.
```
