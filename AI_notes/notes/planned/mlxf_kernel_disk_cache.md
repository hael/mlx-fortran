# A disk cache for compiled CUDA kernels

Status, 2026-12-22. **Implementation committed** in `4a9bd99` on 2026-12-14.
Commit `2b19d74` records the two public names for consumers. The [current patch](../../../scripts/patches/mlx-v0.32.5-kernel-cache.patch)
follows the managed MLX pin. See the [upgrade plan](mlxf_mlx_0325_upgrade.md) for subsequent
Metal and CUDA gates and the [binding contract](../../../docs/reference/binding_contract.md#the-compiled-kernel-cache-on-cuda)
for the first-call requirement. The original Phase 4 closeout and the review items in
[For the owner](#for-the-owner) have no recorded final disposition here.
[Question 48](apple_questions.md) is still a draft.

At the end of the Blackwell run, 2026-12-14: phases 0 to 3 run on the Blackwell host in a scratch copy at the base, nothing committed;
phase 4 (the Mac, the records) not run. Decisions 2, 5 and 9 await the owner's ruling: 2 and 9 are implemented as
proposed, 5 is prepared and not sent. Reported in Progress for a ruling: one stop condition met (the patch's
size), Phase 0's exit not met on this host (a guard member fails at the base), and the keep rule judged on two
of its three kernels (the third is no longer in the tree).
Base: mlx-fortran `f0c2ac2` (main), MLX v0.32.4 (`36969c0`), mlx-c v0.8.0 (`a26f2d5`), recipe 1. Supersedes:
decision 26 of `completed/mlxf_user_aids.md` for CUDA (its ruling for Metal stands). Depends on: nothing
unvalidated. Consumer: SIMPLE's `AI_notes/notes/planned/mlx_kernel_disk_cache.md`, which starts after
Phase 3 here.

## 1. Why

On CUDA, MLX compiles a custom kernel with NVRTC at its first evaluation in every process and keeps the result
only in memory. Measured on the RTX PRO 5000 Blackwell:

- A custom kernel's first call costs 1.2 to 1.8 s in every process, whatever the kernel's size
  (`completed/mlxf_cuda_blackwell_report_2.md`, finding 6); `unit_kernels` compiles about 24 kernels, some 30 s
  of its 94 s in the fast gate (decision 26's amendment of 2026-12-01).
- In SIMPLE a part is a new process each iteration. A streptavidin `solve3D` at 3 parts of 10 threads
  (2026-12-14, SIMPLE `6e93c10a2`, this library at the base) spent 8.5 s per part and dense iteration building
  the dense device's six kernels (median of 93 part records a run, range 8.2 to 9.3 s) and 1.4 s where one kernel
  is built. Summed over the slowest part that step is 294 and 298 s in the two runs, a third of a run's
  iteration wall (900 s). The runs took 913 and 934 s on the GPU route and 819 s on the CPU route, although the
  GPU halves the table fill.
- The cost is not contention: with one process on the card at a time the same step took 8.5 s.

### What the code check found (MLX v0.32.4, `mlx/backend/cuda/`)

- `JitModule::JitModule` (`jit_module.cpp`) looks for every module in the cache directory before it compiles,
  custom kernels included. `CustomKernel::eval_gpu` (`custom_kernel.cpp`) passes `use_disk_cache=false`, so a
  custom kernel is never written. MLX main still did so at `6371f1ce7` (question 48's check).
- The directory is read once a process, at the first module built: `MLX_PTX_CACHE_DIR` as it is, else
  `<temporary directory>/mlx/<version>/ptx`. A named directory has no version component.
- A module's name is the kernel's name and `std::hash` of its generated source. The source includes MLX's
  `device/utils.cuh` by name, so the name does not follow MLX's version; it holds neither the GPU's architecture
  nor NVRTC's version.
- An entry is written in place as `<name>.ptx`, then `<name>.txt` (kernel names), then `<name>.cu`. A reader
  between the first two finds a binary without names. A cached binary that `cuModuleLoadDataEx` rejects throws.
- The compiled binary never leaves MLX. `precompiled_cuda_kernel` (`mlx/fast.h`) takes one, but mlx-c 0.8.0 does
  not export it, and it expects another argument list than `cuda_kernel` generates.
- Here: `mlxf_libc` binds `rename`, `unlink`, `chmod`, `mkdir`, `geteuid` and `lstat` (through
  `mlxf_libc_lstat.c`), not `setenv`. `mlxf_device` holds `init_state`, set at the first public entry. The test
  environment already puts `TMPDIR` under `MLXF_DEPS_ROOT` on Linux so that MLX's caches outlive a clean build
  (`test/CMakeLists.txt`).

### What the two precedents do

Read at ArrayFire `b11d700` (`src/backend/cuda/compile_module.cpp`, `src/backend/common/kernel_cache.cpp`,
`util.cpp`) and JAX `13a2ddf` (`jax/_src/compilation_cache.py`, `lru_cache.py`, `cache_key.py`,
`docs/persistent_compilation_cache.md`).

| Question | ArrayFire | JAX | Here |
| --- | --- | --- | --- |
| On by default | yes | no, on when a directory is named | on when a directory is named (decision 3a) |
| Directory | a variable, else `~/.arrayfire`, else `/tmp/arrayfire` | named by the user | named by a call, or by MLX's variable (6) |
| Key | hash of source, options and instance; compute capability and API version in the file name | SHA-256 of the program, library and backend versions, flags, device | MLX's name, with MLX's version, the architecture and NVRTC's version added (3b) |
| Concurrent writers | temporary file, then `rename` | first writer wins; a file lock only with a size limit | temporary file, then `rename` (3c) |
| Bad entry | binary's hash checked; removed and compiled again | - | size and hash checked; removed and compiled again (3d, 3e) |
| Eviction | none | none unless a size limit is set | none (10) |
| Trust | - | "the cache is trusted"; never share a writable directory | the library names only a private directory (6) |

## 2. Contract

- **Results.** A kernel loaded from the cache is the binary NVRTC produced for the same generated source, MLX
  version, architecture and NVRTC version. An evaluation gives the same bytes with and without the cache.
- **Off state.** With no directory named (no call, `MLX_PTX_CACHE_DIR` unset) no custom kernel is read from or
  written to any directory. MLX's own kernels keep their default directory; their entries take the new names
  and safeguards, which is the one part of the patch that runs in the off state.
- **A cache failure costs a compile, never an error.** An entry that is missing, unreadable, truncated, foreign
  or rejected by the driver, and a directory that cannot be written, leave every evaluation's status as it is
  without the cache. The only new statuses are the refusals of `mlx_set_kernel_cache_dir`.
- **Trust.** A cache entry is code the GPU runs. The library names a directory only when the user owns it and
  no one else can write it. A directory the environment names is the user's responsibility.
- **Metal.** Unchanged. The call is accepted and has no effect; Metal compiles a kernel in milliseconds.
- **The library's rules.** No environment variable of its own, no new module state, at most five dummies, every
  status checked, nothing called from a parallel region.
- **Backend consistency.** Compilation is platform plumbing (section 2 of the policy). No graph, batching,
  residency or precision differs between backends because of this plan.

## 3. Decisions and rulings

1. (Hans, 2026-12-14: "There is already precedence for disk caching of kernels. JAX and ArrayFire both do it.")
   **Compiled CUDA kernels are cached on disk.** This replaces "no cache of compiled kernels on disk" of
   `mlxf_user_aids.md`, decision 26, for CUDA.
2. (Proposed, 2026-12-14; needs a ruling, because it reverses "no patch of MLX" of the same decision's
   amendment.) **MLX's own cache persists the binary, completed by one patch that the recipe applies.** Only MLX
   holds the binary, and it already reads the cache for custom kernels. Rejected: compiling with NVRTC from this
   library and running MLX's precompiled path. It needs bindings to NVRTC and to a C++ function outside the
   generated layer, a second copy of MLX's kernel signature generator, and is the "second interface to vendor
   compute libraries" that the backend consistency policy forbids.
3. **The patch** changes `jit_module.cpp` and `custom_kernel.cpp` only, at most 200 changed lines (guessed; as
   written it has 235, 177 added and 58 removed: see Progress):
   - a. A custom kernel uses the disk cache, for reading and writing, when `MLX_PTX_CACHE_DIR` is set, and not
     otherwise.
   - b. An entry's file name is the module's name followed by
     `_mlx<version>_<sm|compute>_<capability>_nvrtc<major>.<minor>`, the architecture tag as MLX passes it to
     NVRTC.
   - c. An entry is one file, `<name>.ptx`: the compiled code, the kernels' names, and a footer of a magic
     word, the two sizes and the 64-bit FNV-1a hash of what precedes it. It is written under
     `tmp.<random>.<clock>` in the cache directory and renamed into place. A write whose stream failed removes
     its temporary file and writes nothing. (Amended 2026-12-14, before Phase 1, from two files, `.ptx` and
     `.txt`, each renamed: two processes writing one entry at once could leave one's names beside the other's
     code.)
   - d. The footer is checked at every read: the magic, the sizes against the file's, the hash, and at least
     one kernel name.
   - e. A cached entry that fails that check, which the driver rejects or which lacks the kernel asked for is
     removed and compiled once. A failure after that compile is MLX's error, as today.
   - f. MLX's own kernels take the same names and safeguards (one code path). The `.cu` copy is written as
     today; nothing reads it.
4. **The recipe.** The patch is `scripts/patches/mlx-v0.32.4-kernel-cache.patch`. `build_mlx_deps.sh` applies
   every `scripts/patches/mlx-<pinned tag>-*.patch` with `git apply` after the source is extracted; a patch that
   does not apply stops the build. With `mlx_ref=` naming another ref no patch is applied. `RECIPE` goes from 1
   to 2, and `mlxf_deps.txt` gains a line `patches` with each file's name and SHA-256, or `none`. Rule `mlxpin`
   also holds every file under `scripts/patches/` to the pinned tag's name. A prefix without the patch
   (Homebrew's, a foreign `MLXC_ROOT`) reads and writes no custom kernel and fails nothing.
5. (Proposed; needs a ruling.) **Question 48 is sent with the patch as its proposal.** The patch is deleted in
   the change that pins an MLX holding an equivalent, and the question closes then.
6. **The call.** `call mlx_set_kernel_cache_dir(dir, status)` and `mlx_kernel_cache_dir()` (the directory in
   effect, empty when none), in a new module `src/core/runtime/mlxf_kernel_cache.f90`. It is a checked
   procedure as the library's others: `status` is optional, a refusal's reason is the last error
   (`mlx_last_error`), and with `status` it never stops. (As written; the proposal had a `message` argument.)
   - It is the first call into the library in a process. After initialisation it changes nothing and returns
     a status, because MLX reads its directory once.
   - A `MLX_PTX_CACHE_DIR` already in the environment is kept: status 0, and the inquiry returns it.
   - Otherwise `dir` is absolute; missing components are made with mode 0700; the last component must be a
     directory and not a link, owned by the effective user, with no write permission for group or others. Any
     other case is refused. Then the library sets MLX's variable.
   - On an MLX without CUDA it returns status 0, makes no directory and sets nothing.
7. **The description.** `mlxf_runtime_description()` gains `; MLX_PTX_CACHE_DIR=<value or unset>`.
8. **Tests.** One new CTest entry, `kernel_cache` (`MLXF_CTEST_BUDGET` 15 to 16): `scripts/check_kernel_cache.py`
   starts the members, four sub-suites of area `core` run only by name, each in a process of its own, and
   judges what the cache directory holds between them. K and K' are two kernels of one name and signature and
   another body; R0 and R0' are their references. On a CUDA session whose MLX record names the patch:
   - C1 `off`: no directory named; K gives R0, K' gives R0', and no file of the probe is written anywhere.
   - C2 `cold`: an empty directory; R0; the directory holds one whole entry and no temporary file.
   - C3 `warm`, `read`: a second process gives R0 and the entry is the same file (inode, time and bytes). Then
     K' 's entry is put under K's name: K's process gives R0', which shows that the cache is read.
   - C4 `bytes`: the code of K' in K's entry with K's footer (the sizes right, the hash wrong), and K's entry cut
     in half; R0, and a whole entry afterwards.
   - C5 `names`, `nodir`: an entry that lists no kernel, an empty file, a directory that does not exist and one
     that cannot be written; R0 and exit status 0.
   - C6 `nvrtc`: K' 's entry under K's name for another NVRTC version: not read; two entries afterwards.
   - C7 `race`: six processes started together on an empty directory; every process exits 0 with R0, one whole
     entry, no temporary file. Twice in the gate, ten times at a session's acceptance (`--races=10`).
   - C8 `call`, `env`, on every session: refused for a relative path, a link, a directory with mode 0777, a
     regular file and a directory of another user; the directory made with mode 0700 and in effect; refused
     after another call of the library; the environment's directory kept; without CUDA accepted without effect.
     On CUDA the probe's entry lies in the directory the call named.
   A session without CUDA, or whose MLX record does not name the patch, runs C8 and reports C1 to C7 skipped.
9. (Proposed; needs a ruling.) **The gate uses the cache.** `MLXF_TEST_ENVIRONMENT` on Linux gains
   `MLX_PTX_CACHE_DIR=${MLXF_DEPS_ROOT}/tmp/kernel_cache`, beside the `TMPDIR` already there for the same reason.
10. **No eviction and no size limit.** Phase 3 measures an entry's size and the policy states it. Removing the
    directory is safe at any time.
11. **The environment rule's text** (`CLAUDE.md`, the binding contract) becomes: the library reads no
    environment variable of its own; it reads MLX's `MLX_ENABLE_TF32` and `MLX_PTX_CACHE_DIR` to describe the
    run, and sets the latter when a caller names a kernel cache.

Defaults taken without a question: the names of the two procedures, the module, the patch file and the CTest
entry; the temporary name; FNV-1a as the hash; the layout of the name's tag and of the footer; the driver as a
Python script (it lists and rewrites directories between processes); two races in the gate; the lstat helper
and `mlxf_file_info` told to know a directory; rule `libc` also naming `getenv`, `putenv` and `unsetenv`; the
description's new field placed last.

## 4. Not in this plan

- A process that outlives an iteration (SIMPLE's later plan); it would also remove the look at the card.
- NVRTC or the CUDA driver bound from this library; `precompiled_cuda_kernel`.
- Eviction, size limits, compression, a remote or shared cache.
- Metal, the kernels' sources, their launch geometry, any workflow or toy.
- A cache for anything but compiled kernels.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | none | both builds and the fast gate pass on the base |
| 1 | identical | C1 to C7; the fast gate in both builds |
| 2 | identical | C8; the static gate with each new rule's planted violation; the fast gate in both builds |
| 3 | measurement | the keep rule of section 6 |
| 4 | tests-only on Metal; records | the fast gate on the Mac |

## 6. Acceptance

- **Identity.** In C1 to C7 a result is compared with R0 by its bytes. The accuracy suites and the toys'
  agreement checks give the same lines with a cold and a warm cache (`cuda_session.sh` steps `gate`, `agree`
  and `E5` with `repeat=2`).
- **Keep rule, fixed here before any run.** For the gather, the pose evaluation and the pull, write *excess* for
  a process's first pass minus its warm pass. Measured at the base: first passes 2.14 and 1.95 s, 2.23 and
  1.98 s, 3.44 and 3.17 s against warm passes of 0.36, 0.46 and 0.33 s. With a warm cache each kernel's excess
  is at most 25 % of its excess with an empty one (the ratio is guessed; the base values are measured), median
  of five processes each way, interleaved.
- **Reported, not gated.** The fast gate's wall with an empty and a warm cache, three runs each; the start-up
  of 1, 3 and 6 parts on the polar table (`scripts/run_parts.sh`), empty and warm; an entry's size in bytes for
  each kept kernel.

## 7. Common rules and stop conditions

No new environment variable, CMake option or script setting. No tolerance, floor or assertion relaxed. A file
outside the table gets its row before the edit. Code comments are self-contained and cite no plan or decision.

Stop when: the patch needs a third MLX file or more than 200 changed lines (met at 235: Progress, Phase 1);
C3's positive control cannot be made to load (the cache is then not shown to be read); C7 fails once in its
ten repeats; results differ between a cold and a warm cache; the keep rule fails; the Mac's gate changes.

No ruling may waive C3's positive control, C7, or the identity of results.

## 8. Phases

- **Phase 0, baseline** (the Blackwell host). Debug and Release from scratch and the fast gate in both, on the
  base with the recipe-1 prefix; the machine, toolkit, driver and load recorded. Kernels K and K' are run by hand
  and give R0 and R0'. No new timing: the measurements of section 1 are the base (Hans, 2026-12-14: "I don't
  think we need to test any further than we already have").
  Exit: both gates pass; R0 and R0' recorded; the planned notes at the base that name the files of the table
  (`mlxf_cuda_blackwell.md`, `mlxf_user_hardening.md`) have no run in progress.
- **Phase 1, the patch and the recipe.** The patch, the recipe's step, the record's line, rule `mlxpin`'s
  extension with a planted stale patch shown to fail. The members C1 to C7, naming the directory through the
  child's environment.
  Exit: the prefix is rebuilt and `mlxf_deps.txt` reads `recipe 2` and names the patch; C1 to C7 pass; run
  against the recipe-1 prefix, C2 and C3 fail (the checks can fail); with hunk 3d taken out of a scratch build,
  C4 fails; the fast gate passes in both builds.
- **Phase 2, the call.** `mlxf_kernel_cache`, `setenv` in `mlxf_libc` (rule `libc`'s names), the description,
  the gate's environment (decision 9), C8, the budget, the texts of decision 11, the binding contract's section
  on devices, the test policy's section 4, `how2set_up_dev.md`, the quickstart's table if it lists the runtime
  controls. One owner of "a private directory of this user": if `mlxf_io` holds such a check, it moves to a
  module both import.
  Exit: C8 passes on the card; the static gate passes with a planted violation shown for each rule changed;
  zero warnings in both builds; the fast gate passes twice in a row, the second run with the cache warm.
- **Phase 3, the measurement.** The keep rule and the reported items of section 6, on a quiet card with the
  load recorded.
  Exit: the keep rule holds; the numbers are in Progress with their logs.
- **Phase 4, Metal and the records.** The fast gate in both builds on the Mac. The report, the history entry
  of 2026-12, the roadmap's row, question 48 as sent, `docs/algorithms/` where it states a first call's cost.
  Exit: the Mac's gate passes with the same counts as its base; the report exists.

### File table

| File | What | Phases |
| --- | --- | --- |
| `scripts/patches/mlx-v0.32.4-kernel-cache.patch` | the patch (new) | 1 |
| `scripts/build_mlx_deps.sh` | apply patches, `RECIPE=2`, the record's line | 1 |
| `scripts/check_rules.py` | `mlxpin` for patch names; `libc` names | 1, 2 |
| `scripts/check_kernel_cache.py` | the driver of the CTest entry (new) | 1, 2 |
| `src/core/runtime/mlxf_kernel_cache.f90`, `_tester.f90` | the call and its inquiry; the members (new) | 1, 2 |
| `src/core/runtime/mlxf_libc.f90`, `mlxf_libc_lstat.c`, `src/defs/mlxf_defs.f90` | `setenv`; a directory among lstat's facts | 2 |
| `src/core/runtime/mlxf_device.f90` | the inquiry of `init_state` | 2 |
| `src/core/runtime/mlxf_version.f90`, `_tester.f90` | the description's addition and its check | 2 |
| `src/core/mlxf.f90` | the two public names | 2 |
| `src/test/framework/mlxf_test_registry.f90` | the members' rows, named only | 1, 2 |
| `test/CMakeLists.txt` | the entry, the budget, the environment | 1, 2 |
| `CLAUDE.md`, `docs/reference/binding_contract.md`, `AI_notes/policies/test_environment_policy.md` | the texts | 2 |
| `docs/guides/set_up_dev.md`, `docs/guides/use_from_simple.md`, `docs/guides/quickstart.md`, `docs/reference/api_by_area.md` | the call, the cache | 2 |
| `docs/reference/api_reference.md`, `AI_notes/specification/code_base_map.md`, `scripts/generate_api_reference.py`, `scripts/scripts.inf` | generated pages, the module's policy section, the inventory | 2 |
| `AI_notes/notes/planned/apple_questions.md` | question 48's status | 4 |
| `AI_notes/history/2026-12.md`, `AI_notes/notes/planned/mlxf_roadmap.md`, `docs/algorithms/` | the records | 4 |
| `AI_notes/notes/completed/mlxf_user_aids.md` | one line at decision 26: superseded for CUDA | 4 |

Not needed and left alone: `cmake/BuildMLX.cmake` (it compares the recipe number, which is enough),
`test/mlxf_test_exec.f90`, `src/core/fast/mlxf_fast_tester.f90`.

## Progress

Run of 2026-12-14 on the Blackwell host (`fwl-c143765`: two Xeon Gold 6258R, 112 threads; one RTX PRO 5000
Blackwell, 48 GB, driver 580.105.08; Oracle Linux 8.10; CUDA 13.0.88, cuDNN 9.14.0, GCC 15.2.1, Python 3.12 for
the build), in a scratch copy of the base outside the owner's checkout (`~/agent_runs/mlx-fortran-kcache`).
Nothing is committed. The change as one diff against the base, without this note:
`~/agent_runs/kcache_handover/mlxf_kernel_cache.diff`. Evidence: `~/agent_runs/kcache_logs/` on that host
(`base-*`, `kc-*`, `keep_rule/`, `identity/`, `fft_repeat/`, `parts_b125/`).

### Phase 0, the baseline

- The base in a clone of its own, against the recipe-1 prefix of SIMPLE's checkout: Release and Debug from
  scratch, 0 warnings each.
- **The exit "both gates pass" is not met on this host, before any change.** 14 of 15 entries pass in both
  builds; `object_contracts` fails in both, because its guard member `guard_region_inner_team` returns without
  stopping (3 of 3 by hand). The test program loads the system's `libgomp` (`/lib64/libgomp.so.1`, GCC 8's),
  where `omp_set_max_active_levels(2)` alone does not make the inner team; with `OMP_NESTED=true` in the
  environment the member stops with the hard-error status. Nothing of this plan touches it. The run went on
  with the rule "no entry fails that passes on the base", and the failure is reported to the owner. It is
  repaired by a change of its own, after Phase 3 (below).
- The gates' walls were 120.8 s (Release) and 135.5 s (Debug), over the budgets of 60 and 90 s (a warning). The
  load was not recorded, and a build of this run overlapped the Debug gate.
- R0 and R0' are the probes' own references: each member computes its kernel's result on the host and prints it
  beside the device's (`KERNEL_CACHE ORACLE`, `KERNEL_CACHE RESULT`); the driver compares the bytes.

### Phase 1, the patch and the recipe

- The patch as written: two files, 177 lines added and 58 removed. **Stop condition met: 235 changed lines
  against "at most 200".** The limit was a guess; the excess is the single-file entry of decision 3c (the
  footer, its check and the temporary name), which the plan's amendment took on before the first build. The
  run went on; the owner rules whether the size stands.
- The recipe built the prefix in about 5 minutes: `mlxf_deps.txt` reads `recipe 2` and `patches
  mlx-v0.32.4-kernel-cache.patch dc890370...`, the file's SHA-256.
- C1 to C7 pass by hand and in the gate: 33 checks in 27 processes (12.6 s) with two races, 49 checks in 75
  processes (33.7 s) with ten (`--races=10`).
- **The checks can fail.** The same tree against the unpatched recipe-1 prefix, with the record of the patched
  one given to the driver: 3 of 11 checks fail (`cold` and the call's directory hold no entry). With the
  recipe-1 record the driver reports C1 to C7 skipped and passes on C8.
- **The hash is what protects.** Against an MLX built from the patch with the hash comparison taken out, 2 of
  33 checks fail: `bytes`, the code of K' in K's entry, gives the result of K'.
- Rule `mlxpin` with a planted `scripts/patches/mlx-v0.31.0-stale.patch`: fails, exit 1.

### Phase 2, the call

- `mlx_set_kernel_cache_dir(dir, status)` and `mlx_kernel_cache_dir()` as decision 6 states them. `mlxf_io`
  holds no check of a private directory, so none moved; `mlxf_device` gained the inquiry
  `mlxf_initialised()`, and the lstat helper tells a directory.
- C8 passes on the card (steps `call` and `env`).
- The static gate passes (`scripts/check_tree.sh`, with the build's Python). Rule `libc` with a planted
  `bind(c, name='setenv')` in `mlxf_version.f90`: 1 new violation.
- Zero warnings in Release and Debug.
- The fast gate, 16 entries, three runs a build, the first on an emptied cache: 15 pass and `object_contracts`
  fails as on the base, in all six runs.

  | Build | Base | Emptied cache | Warm, twice |
  | --- | --- | --- | --- |
  | Release, the gate's wall | 120.8 s | 120.6 s | 81.9, 81.8 s |
  | Debug, the gate's wall | 135.5 s | 164.1 s | 132.3, 133.0 s |
  | Release, `unit_fast` (9 custom kernels) | 20.1 s | 20.1 s | 5.5, 6.0 s |

  The base's columns are not like for like (its MLX kept its own kernels in the temporary directory from one
  gate to the next). The gate's cache holds 79 entries after a run, 54 of custom kernels, 50 MB with the
  source copies. The gate stays over its budget on this host with or without the cache.

### Phase 3, the measurement

Release, `OMP_NUM_THREADS=1`, the card otherwise idle (0.5 GB held, the desktop), load 2.0 to 3.0 with this
run's own processes. Five processes a state, interleaved: the cache off (`MLX_PTX_CACHE_DIR` unset, the base's
state: MLX finds its own kernels in its default directory and compiles the custom one), an empty named
directory, and the directory that process left. Medians; `keep_rule/table.txt` has every process.

| Kernel | Cache | First pass s | Later passes s | Excess s | Process wall s |
| --- | --- | --- | --- | --- | --- |
| gather (`bench_projector suite=time form=fused passes=3`) | off | 1.957 | 0.361 | 1.595 | 5.39 |
| | empty | 4.217 | 0.363 | 3.847 | 7.67 |
| | warm | 0.554 | 0.363 | 0.191 | 3.98 |
| pose evaluation (`bench_cartft suite=time form=fused passes=3`) | off | 1.991 | 0.496 | 1.491 | 9.09 |
| | empty | 4.169 | 0.494 | 3.668 | 13.56 |
| | warm | 0.596 | 0.492 | 0.108 | 7.72 |

- **The keep rule holds for the two kernels measured.** The warm excess is 5.0 % (gather) and 2.9 % (pose) of
  the excess with an empty cache, against a limit of 25 %. Against the cache off, the stricter comparison, it
  is 12.0 % and 7.2 %: a kernel's first evaluation in a process costs 0.11 to 0.19 s instead of 1.5 to 1.6 s.
- **The pull is not measured, so the rule is judged on two kernels of its three.** The toy that held the pull
  left the tree before the base (`db9466a`, the gridding family); `bench_recon_pcg` at the base builds no
  custom kernel. The owner rules whether two suffice.
- **An empty named directory costs more than the cache off, once**: 2.2 s a process here, because MLX's own
  kernels (its `gather`) are compiled into the new directory too; MLX's default directory already held them.
- **Identity.** The digests of the 15 processes of each kernel are the same in the three states
  (`E70A3AB029F543FD 12C87E16D452E397` in every pass of the gather, `3B90389E1EA653C3` for the pose
  evaluation). The Release gate on an emptied and on the filled cache, CTest's full output of each kept
  (`identity/`): 16 entries, 7,337 lines; 69 suites pass with 14,842 checks in both, `object_contracts` fails
  in both as on the base; with stack addresses masked 124 lines differ, each a time, a rate, the card's free
  memory, or `unit_fft`'s comparison of a measured FFTW plan with an estimated one, which takes one of two
  values from run to run with the cache unchanged (6 runs, `fft_repeat/`). `cuda_session.sh` was not run: its
  steps `agree` and `E5` take hours.
- **Parts** (`scripts/run_parts.sh`, the polar table's fused tail, case `1000_1`, B=125 so that a sixth of the
  particles fills a block; 8 threads a part; load 9 to 20 from the run's own processes). Seconds from go to
  the last exit, empty cache then warm: 4.17 and 2.58 at 1 part, 3.50 and 2.11 at 3, 4.04 and 2.52 at 6. Every
  part's digest is the same in both. Six parts compiling one kernel together left one whole entry.
- **Sizes.** A custom kernel's entry: 298,037 bytes (the tail's draw), 307,374 (the gather), 325,747 (the pose
  evaluation). MLX's own `gather` kernels: 597,968 and 592,568.
- The gate's walls with an emptied and a warm cache are in Phase 2's table.

### Phase 4, Metal and the records

Not run: the Mac's gate in both builds, the report, the history entry, the roadmap's row, the line at
decision 26 of `mlxf_user_aids.md`, `docs/algorithms/`. Question 48's text is not sent (decision 5 awaits its
ruling). The patch touches only `mlx/backend/cuda/`, so a Metal MLX compiles none of it; the Mac's prefix is
still rebuilt once, because the recipe number is one for both backends.

### For the owner

- Rulings asked: decision 2 (a patch of MLX in the recipe), decision 5 (question 48 with the patch), decision 9
  (the gate uses the cache); the patch's 235 lines against the limit of 200; the keep rule on two kernels.
- `object_contracts` failed on the Blackwell host at the base (Phase 0), and with it `compile_clean.sh`, which
  installs nothing after a failed gate. Repaired in a change of its own, one file
  (`~/agent_runs/kcache_handover/mlxf_guard_inner_team_fix.diff`, applied before the kernel cache's diff):
  `guard_region_inner_team` also switches nesting on (`omp_set_nested`, declared in the member because OpenMP
  5.0 deprecates it), which the libgomp of GCC 8 needs before it makes the inner team; Red Hat's GCC 15 links
  that runtime. With it the base passes 15 of 15 in both builds and this plan's tree 16 of 16, zero warnings;
  the member stops with the hard-error status in 3 runs of 3, and against a guard that reads level 1 alone it
  returns without stopping, as its history entry says it must. Not run on the Mac.
- SIMPLE names the directory under its installation, not under a home directory, which a cluster's nodes may
  not mount (Hans, 2026-12-14); the binding contract's text says so for any caller.
