# Qualifying MLX 0.32.5 and mlx-c 3a68346

Status, 2026-12-22. **MLX 0.32.5 and mlx-c `3a68346` are the default** in `2401386`.
M2 Ultra, M3 Pro, Linux CPU and Blackwell have fast-gate evidence below. Exception 40
closed on Blackwell. The [old FFTW comparison](#2026-12-21--pixi-fftw-default)
remains historical evidence, including the one reprojection miss. Workflow checks,
timings and FFTW requirements below applied before [retirement](../completed/mlxf_toy_retirement.md).
Qualify current builds with the binding gates and installed consumers. Check the M5 Ultra
Metal matrix, hosted jobs after the GGUF fix and full SIMPLE integration separately.

### Benchmark overflow investigation

**M3 Pro check complete, 2026-12-22.** Both manual benchmarks reported
`IEEE_OVERFLOW_FLAG` at exit before and after [toy retirement](../completed/mlxf_toy_retirement.md).
The flag also appeared on rejection of a retired benchmark name, before any calculation.
In the GPU-required Release build, `require_gpu` calls `mlx_device_count` via `gpu_present`
before benchmark dispatch, even for `device=cpu`.

A temporary test driver read and cleared the calling thread's overflow flag immediately
before and after `require_gpu`, then read it again after `run_bench`. Each run started in a
fresh process with MLX 0.32.5, mlx-c `3a68346`, one OpenMP thread and `MLX_ENABLE_TF32=0`.

| Run | Before device query | After device query | After benchmark |
| --- | --- | --- | --- |
| `bench_blas suite=crossover nmax=32`, CPU and Metal separately | Clear | Set | Clear |
| `bench_user_costs suite=costs`, CPU and Metal separately | Clear | Set | Clear |

The user-cost checks passed 159/159 on each device. The BLAS run measures timings and
has no assertions. Neither benchmark raised the flag again on the calling thread.
This agrees with the [M2 investigation](../completed/mlxf_user_hardening_report.md#deferred-follow-ups-and-documented-limits)
and the [Metal-only control](../../history/2026-11.md#2026-11-30). Normal builds leave the flag
untouched. The maintainer qualifying the next MLX version should repeat this probe if the
symptom changes or a numerical check fails.

### Handoff, 2026-12-21

Hans requested the update on main so he can pull and test on the M5 Ultra. Phase 1 at
`e4a4296` is the 0.32.4 baseline. See [progress](#progress) for the results and open checks.

Planned 2026-12-20 at mlx-fortran `9089786`. [Roadmap](mlxf_roadmap.md) rank 2w, decision 28.
Owns the dependency upgrade left open by [the Apple review](mlxf_user_hardening.md#2026-11-30--apple-review-follow-up-delivered-codex).
Use the project's own pinned MLX and mlx-c for development, benchmarks and SIMPLE production builds.
Qualify the pair independently of Homebrew's release schedule. The 2026-12-21 decision
below puts the M5 check after the push to main.

## 1. What changed since the deferral

SIMPLE decision 12 changed on 2026-12-21. SIMPLE `286b15777` and mlx-fortran `59ec9cf` put the
managed build in place. SIMPLE `ce674c41e` added Xcode detection. Pixi supplies SIMPLE's compilers
and build tools. With MLX enabled and no explicit `MLXC_ROOT`, SIMPLE passes `MLXF_OWN_MLX=ON`
and a persistent `MLXF_DEPS_ROOT` to mlx-fortran. The checkout it builds selects both sources.
A Mac still needs Xcode's Metal toolchain and a Linux GPU build needs a compatible CUDA toolchain.
Phase 1 brings the standalone checkout onto the same managed default.

This removes the need for a second migration in SIMPLE. First compare Homebrew with the managed
0.32.4 build on the Mac, then compare the two managed pairs. That separates the effect of building
MLX from source from the effect of changing versions. Keep the ABI and selection work at the
current pin separate from promotion under roadmap decision 28.

### The case for the pinned pair as the default

1. **One version number names two binaries.** Homebrew's mlx-c 0.8.0 revision 2 in the
   [December 14 CI run](../../history/2026-12.md#2026-12-14) carried an 11-argument attention call.
   This Mac's Homebrew `fast.h` is byte-identical to the 10-argument v0.8.0 header.
   The installed package checks the version
   number only, so a consumer can link one and call the other. The generator already has to tell them
   apart (`MLXF_ATTENTION_HAS_WINDOW_SIZE`). A pinned prefix records the exact commits in `mlxf_deps.txt`.
2. **Benchmarks become reproducible.** The earlier Mac benchmarks used Homebrew. A
   `brew upgrade` can change MLX between two runs of a comparison without leaving a trace. A pinned build
   records the commits, the recipe and the patch digest.
3. **One recipe on every machine.** SIMPLE now requests the managed pair from
   `scripts/build_mlx_deps.sh` on both platforms. Only the managed build carries the project's
   patches, such as the kernel disk cache.
4. **We choose when to upgrade.** A fix can be taken at an exact upstream commit without waiting for a
   formula, and a broken release can be skipped.
5. **The release promise matches what was tested.** The API policy guarantees the qualified pair only.

### The case for MLX 0.32.5

1. **The Blackwell defect.** In MLX 0.32.4 a CUDA custom kernel with a negative integer template argument
   gets an invalid name and does not compile. This is exception 40, the only expected failure on CUDA.
   Release 0.32.5 fixes it (PR 4568).
2. **Accuracy fixes.** The GPU `expm1` is held to its own float32 bound, `ELEM_GPU_EXPM1` = 4.0e-5, about
   80 times the normal 4.8e-7. CPU float64 `exp`, `sin` and `cos` are fixed. So is excess padding in
   transposed convolution. Retest each limit before retiring it (section 4).
3. **CUDA custom kernels are named differently from 0.32.5 on.** The kernel-cache patch has to move to
   the new tag at some point.

### Candidate choice and costs

The [upstream release list](https://github.com/ml-explore/mlx/releases) now includes v0.33.0
(`e3bfb83`). The [mlx-c source at HEAD](https://github.com/ml-explore/mlx-c/blob/3a6834635226a4c3d72135ade8a5cbc8fd2cfd76/CMakeLists.txt#L38)
still selects v0.32.5. Qualify that matched pair first. In particular, v0.33.0 changes the
attention fallback for fully masked rows ([PR 4982](https://github.com/ml-explore/mlx/pull/4982)).
Before considering it, check the binding contract's mean result for causal queries with no keys.
No 0.33.0 compatibility result is implied here.

The CUDA defect alone was insufficient reason on 2026-12-20. SIMPLE's integer template parameters
were sizes and counts. The change in build policy makes it practical to qualify the fixes now.
Costs remain for standalone Mac developers, for the Homebrew compatibility job and for revalidating
the CUDA cache patch on every new pin.

### What the upgrade changes

MLX 0.32.5 fixes CPU double precision in `exp`, `sin` and `cos`, Metal `expm1` accuracy and
excess padding in transposed convolution. It also changes how CUDA custom kernels are named.
That may retire [exception 40](../../policies/test_environment_policy.md#cuda-exception-40).
The [binding contract](../../../docs/reference/binding_contract.md) and
[November review](../../history/2026-11.md) distinguish source findings from device results.

| Build | MLX | mlx-c | Attention arguments | Generated / skipped |
| --- | --- | --- | --- | --- |
| Control | v0.32.4 (`36969c0`) | v0.8.0 (`a26f2d5`) | 10 | 673 / 7 |
| Candidate | v0.32.5 (`cfc675e9e59cb6ee29a647cf8fe87ef844eff879`) | `3a6834635226a4c3d72135ade8a5cbc8fd2cfd76` | 11 | 675 / 7 |

Both report mlx-c 0.8.0. [Questions 4 and 27](apple_questions.md#question-4-compatibility-policy)
give the incompatible prototypes. The generator already recognizes both. Phase 1 adds the same signature check to the installed CMake package. The [December 14 run](../../history/2026-12.md#2026-12-14) passed 16 macOS
CPU-only tests and the consumer check on this candidate. The Homebrew GPU runs used a separate build.

## 2. Contract and decisions

1. **Identify the source separately from the package version.** Qualify the exact commits above using
   isolated prefixes. For promotion use the full mlx-c commit as the source ref and retain 0.8.0 as
   the package version. A tag at that commit can supply the same source after verification. A different
   commit needs a fresh comparison and qualification. Never follow a moving branch in the default build.
2. **Keep both attention signatures.** Full attention still passes `-1` only when the prototype takes
   `window_size`. Check the selected headers when a consumer configures. This cannot detect a shared
   library swapped underneath unchanged headers. Keep the first-call MLX version check.
3. **Extend `mlxf_runtime_description()`.** Use `mlx_cuda_get_arch_list` to report the CUDA targets
   compiled into MLX separately from the active GPU architecture. Use `mlx_metal_is_nax_available`
   to report whether Metal NAX kernels are available. Preserve
   existing fields and public names. A missing query means unknown, distinct from a reported false or
   empty list. No device selection, computation or allocation policy follows from either field.
4. **Preserve accuracy and the CUDA cache.** Follow the [backend policy](../../policies/backend_consistency_policy.md)
   and [API policy](../../policies/api_compatibility_policy.md). Keep the FFT choices, exporter and RoPE
   protections, float64 guards, tolerances, seeds and existing fallback rules. Leave sliding-window
   attention, a new FFT implementation, upstream submissions and SIMPLE algorithm changes outside this work.
5. **Dependency selection (Hans, 2026-12-20, ruled).** Use the project's pinned pair by default, even
   when Homebrew provides the same version numbers. Keep compatible Homebrew installations available
   to external users and exercise them in a separate CI job. This supersedes the Homebrew preference
   in roadmap decision 26 and [the fetched build's decisions 5 and 6](../completed/mlxf_fetched_build.md).
   SIMPLE continues to follow mlx-fortran `main` or a local checkout. That source chooses the MLX pair.

### Selection decisions

6. **SIMPLE already uses the managed build.** Keep `MLXF_BUILD_MLX=OFF` for installed-only
   consumers. Exercise SIMPLE's current `MLXF_OWN_MLX=ON` path and its explicit override separately.
   Preserve the switch's isolation from system prefixes and a cached selection outside the managed
   directory. Test the exact backend too. Merely finding an installation under that directory
   does not prove that it is the right one.

7. **Relocation (Phase 1, adopted 2026-12-21).** Accept a
   replacement only when its `mlxf_deps.txt` identifies the same MLX and mlx-c commits, backend,
   recipe, patch digest and attention prototype as the producer. Record the prototype in the
   manifest and compare it with the replacement's actual `fast.h`. Keep an older recipe 2 record
   usable at its original prefix by checking the installed header directly. Missing evidence for a move, including
   an unrecorded Homebrew substitute, requires rebuilding mlx-fortran against the new prefix.
   An external build using its original Homebrew prefix still works with the ABI checks below.
8. **Pinned Metal CI (Phase 1, adopted 2026-12-21).** Add a separate pinned Metal compile job in addition to the
   Homebrew job. Verify the runner can install or select the Metal compiler, build the managed
   pair and log its identity. If hosted runners cannot do this, record the gap and run that build
   on the M5 Ultra. Require device execution on the release host in either case.

| Producer configuration | Search and failure behaviour under these recommendations |
| --- | --- |
| `MLXF_BUILD_MLX=ON`, no override | Reuse or build the pinned backend under `MLXF_DEPS_ROOT`. A missing prerequisite stops the build. No system or CPU fallback. |
| `MLXF_BUILD_MLX=CPU`, no override | Reuse or build the managed CPU-only pair, even when Homebrew is installed. |
| `MLXF_BUILD_MLX=OFF`, no `MLXC_ROOT` | Search existing prefixes, including CMake defaults and Homebrew. Never fetch, refresh or build. Fail when no compatible package is found. |
| `MLXF_OWN_MLX=ON` (SIMPLE default) | Restrict the search to the selected backend in the managed directory. Ignore any ambient `MLXC_ROOT`. |
| Explicit `MLXC_ROOT` with `MLXF_OWN_MLX=OFF` | Use only the named shared installation. Fail on a missing or incompatible package. Never overwrite it. |
| Published benchmarks, release qualification and SIMPLE production | Verify the managed pair's manifest, resolved header and library paths, and backend. Reject a conflicting override or missing record. |

## 3. Phases and exits

Interactive Codex sessions own the work. The M5 Ultra session prepares each phase and consolidates
the evidence. A session on the Linux RTX PRO 5000 Blackwell (`sm_120a`, CUDA 13.0 baseline) runs
the CUDA checks for each phase against the same source snapshot. Use the M5 Ultra for macOS CPU
and Metal, the Blackwell host for Linux CPU-only and CUDA. The M2 Ultra also runs the clean build and release gate before the M5 handoff.
No unattended run is scheduled.

### 0. Establish the control

**Mac prerequisite.** The reviewed checkout cached `MLXC_DIR=/opt/homebrew/share/cmake/MLXC` and
`xcrun -sdk macosx metal --version` failed on 2026-12-20. Verify the M5 has Xcode with the Metal
toolchain before a cold build. A matching managed prefix can serve a warm run. Keep the existing
Homebrew tree for the migration test. A warm run cannot certify the cold build.

Build the control with recipe 2. Record the starting revision, compiler, driver, toolkit, devices,
manifest and paths of the selected headers and libraries. Use separate dependency, build, output
and cache directories per pair and backend. Pass explicit clones, `mlx_ref=`, `mlxc_ref=` and
`deps=` to `scripts/build_mlx_deps.sh`. Select the resulting prefix with `MLXC_ROOT` and check
`mlxf_deps.txt` against section 1. Save the old default search and installed relocation behaviour.
Run the existing gates, workflow agreement and section 4 probes. Save settings, digests, errors and
failures. Keep the inputs and independent references identical for the candidate. Exit with a
reproducible control on each host. Separate prior failures from upgrade regressions.

### 1. Land selection and ABI checks on MLX 0.32.4

Align dependency discovery,
the parity check and the release gate. Remove the release gate's implicit system lookup.
With a competing Homebrew 0.8.0 visible, prove the old default takes it and the new default selects
the managed prefix in both a clean tree and a tree previously configured with Homebrew. Check
cached include paths, library paths and `MLXC_DIR`. Verify cold failure without a Metal compiler,
warm reuse, and the CPU selection. Test the external `OFF` route with no root on a Mac with only
Homebrew available. Also check `OFF` with no installation and a bad explicit root
with an otherwise usable installation. Neither may build or silently pick another package.

Share the attention prototype check between generation and installed discovery. Record the
producer's signature, reject unknown or crossed signatures before linking and name both paths
and the rebuild remedy. Keep Fortran-only discovery free of Python and C compiler requirements.
Exercise both matched and both crossed 0.8.0 combinations. Show the old version check missing the
mismatch. Never execute a mismatched call. Test relocation separately by hiding the recorded prefix,
trying an identical recorded copy, then a wrong commit, changed prototype and unrecorded Homebrew
copy. Assert the ruling in decision 7 and run the accepted consumer to verify the loaded libraries.

Guard optional imports and calls by header availability. Check every status, release the string
vector and avoid probing Metal without a device. Extend parity for these two optional plumbing
calls only. Plant a missing required name and an unclassified call. Test repeated diagnostics on
both header variants. Run the control on CPU, Metal and CUDA. Exercise the new queries with a
compatible build where available and finish device validation against the candidate in Phase 2.

Keep `metal-build` as the explicit Homebrew Debug and Release job. Log formula revisions and
verify resolved paths. Apply decision 8 separately from the weekly upstream check. Keep dependency
identity in benchmark records. Update setup, compatibility and release documentation with this change.

**Exit and commit boundary.** Verify unchanged public names and numerical outputs on the same
pair, seed and one-thread control. Pass the Phase 1 checks and existing gates on 0.32.4 with
exception 40 intact. Deliver Phase 1 as a standalone commit before the candidate changes.
A candidate failure leaves this commit usable. SIMPLE must keep resolving the managed pair across this boundary.

### 2. Qualify the candidate from local sources

Use a named isolated source copy `mlxf_0325_candidate` based on the Phase 1 commit. Record its path
and base. Set the candidate pair in section 1, separating mlx-c's full source ref from its package
version. Rename and review the patch as `scripts/patches/mlx-v0.32.5-kernel-cache.patch`, bump
`RECIPE` to 3 and check its digest. Use local clones with explicit refs. The existing clone path
can archive a full commit. Keep the candidate changes unpublished. Teach `mlxpin` to compare the
separate ref in the candidate's pin declarations, script and CI settings together. Verify archive
digests against the source trees. Phase 3 owns the automatic fetch and CI checkout implementations.

Compare 0.32.5's CUDA wrapper, naming and flags before updating `check_cuda_sources.sh`. Keep
`--plant`. Both tags' `CMakeLists.txt` reject CUDA 13.1. Recheck toolkit and host compiler constraints
on Blackwell against the range in `1b3278f` (12.8 through 13.x except 13.1), including the toolkit
selected by SIMPLE's Pixi CUDA environment (13.5 at this review). Record the toolkit actually exercised.
Test the 13.1 refusal and keep untested versions outside the validated range. Run
[cache checks C1–C8](mlxf_kernel_disk_cache.md), including ten race trials, and compare cold/warm
results. Upstream still disables custom-kernel disk writes.

Run `fast` with exception 40 listed. Require the unexpected-pass diagnostic for
`a negative integer parameter compiles` on Blackwell. Only then set `CUDA_EXPECTED(*) = [expected_failure ::]`,
empty `XFAIL_LEDGER` and close the policy record together. Compile the empty array in Debug and Release,
run `check_xfail` on that form and show a planted stale ledger entry fails. Rerun the assertion and
the following value checks as ordinary passes. A failure or skip blocks promotion. Exit with the
section 4 evidence from the local candidate. Keep the control and its exception unchanged.

### 3. Verify distribution and promote

Implement fetch by immutable ref in CMake and CI. A raw commit cannot be selected by
`git clone --branch`. Verify the resolved SHA, downloaded archive contents and digest, prefix refresh
and weekly upstream comparison. Include the source refs, build script and
`hashFiles('scripts/patches/**')` in both CPU dependency cache keys and any pinned Metal cache.
Change only a patch in a fixture and show the key changes. Plant stale refs, a bad archive digest
and a stale patch. Show an old managed prefix refreshes once, a matching one is reused and an
external one is untouched.

Repeat section 4's correctness checks through default fetch and the installed package.
Keep the pin, recipe, patch and exception changes together. Hans deferred paired timings
and requested M2 verification before pushing the update for the M5 test. Record the
tested pair, logs, remaining risks and affected user documentation.

### 4. Verify the SIMPLE build

Verify the existing parent at SIMPLE `0e5d81669` or record its successor. Use SIMPLE's Pixi
`build` task with `-DSIMPLE_MLXF_SOURCE_DIR=<checkout>` and a separate
`-DSIMPLE_MLX_CACHE_ROOT=<cache>` per pair. Keep `MLXC_ROOT` unset for the production runs.
Check the persistent dependency directory, Linux toolchain and architecture cache keys and the
independent `USE_MLX=OFF` path. Exercise the managed parent in `scripts/check_fetched.sh`
alongside the installed-only case. Run with fresh and warm caches on both hosts.

On the M5 also seed a cache with the old `OFF`/Homebrew recipe and reuse it without manual cleanup.
Verify the recipe stamp changes, the child's `CMakeCache.txt` and parent's `MLXC_DIR` resolve to
the managed pair, and no compile, link or loaded MLX path points to Homebrew. Repeat to prove
reuse. Record the linked program's result, loaded paths and SIMPLE revision. A fixture alone
leaves SIMPLE integration open.

## 4. Acceptance matrix

Run `scripts/check_tree.sh`, a warning-free Debug build and the fast gate after each implementation
step. Require warning-free Debug and Release builds for handover, `MLX_ENABLE_TF32=0` and the GPU
names and counts with `MLXF_REQUIRE_GPU=ON` on GPU builds. Any skipped device check stays open.

| Scope | Required evidence |
| --- | --- |
| macOS and Linux CPU-only | Fast suite, installed consumer and ABI checks, generator counts from section 1, both golden directories and exact key/split tests. Investigate changed function-file results under the API policy. |
| M5 Ultra | Run `scripts/release_gate.sh --allow-dirty` on the designated pair. Include install, embed, fetched consumers, attention, FFT and guard cases. Require the release gate to reject an unverified dependency pair after Phase 1. |
| RTX PRO 5000 Blackwell | Run `scripts/cuda_session.sh --gate` with `mlx=` naming the matching MLX source, then `tier=check` on that Release build, cache checks and the installed consumer. Record architectures, kernel forms, fallbacks and exception 40 output. Compare any reproject case marked `apart` with the control. |
| Workflow agreement | On each GPU run `test=bench_workflow suite=<workflow> mode=agree size=small nthr=8` for the eight suites in the CUDA session's `agree` step. Reuse that step's output on Blackwell. |
| Informational timing | One invocation per host per pair of `scripts/run_workflow.sh all nparts=2 nthr=2 size=small mode=both`, naming the Release executable and a separate output directory. Keep the driver's two repetitions, spread and memory record. No large benchmark sweep. |

### Differential tests and retirement of workarounds

Use the same probes on the control and candidate. Keep them separate from assertions that must
pass on both releases. Record inputs, output dtype, device, worst input, reference and observed
value, maximum error and verdict by pair. Require an observed control miss and a candidate pass
for each claimed fix. If a control already passes on a device, record that result and investigate
before claiming a fix there. The inputs below specify the tests. Measurements are in [progress](#progress).

| Case | Test and independent reference | Candidate evidence |
| --- | --- | --- |
| Metal float32 `mlx_expm1` | Run `scripts/probes/expm1_gpu_probe.c` against each prefix and the wrapper on the same inputs, especially 0.5 and 9.9. Compare to double libm at the actual float32 input. | Record the largest absolute error divided by `max(1,abs(reference))` and the same error in float32 epsilons. Test the ordinary `mlx_expm1` bound `4.768371582e-7` from `ELEM_TOLERANCES` on this vector. |
| CPU float64 `exp`, `sin`, `cos` | In the ops testers use `[-94.8, -20, -1, 0.3, 1, 2.5, 10]` in real64 from MLX PR 4789's `test_unary_ops_keep_double_precision`. Compare each operation separately with real64 Fortran intrinsics. | Require float64 results, nonzero `exp(-94.8)` and relative error at most `1e-12` with zero absolute allowance, as in the upstream test. Record the maximum per operation. |
| Excess padding | Add to `test_conv_transpose1d` using PR 4688's width 5, kernel width 2, stride 2, padding 2, dilation 1 and output padding 0. Use one channel and batch, float32 input `[1,2,3,4,5]`, weights `[1,2]`. | On CPU, Metal and CUDA check extent before indexing. The scatter sum in `transpose_reference` gives width 6 and exactly `[2,4,3,6,4,8]`. Save both shapes, values and maximum error where shapes match. The existing 1D tests do not cover excess padding. |

Keep the following compatibility bounds while external 0.32.4 builds remain supported. After
support ends, review each separately against the same probes and calibration seed 1 with judged
seeds 2 and 3 where applicable. Require both GPU backends' evidence before retiring a shared bound.

- Recheck `ELEM_GPU_EXPM1 = 4.010555858e-5` against the normal float32 bound before removing the
  override in `mlxf_ops_math_tester.f90`.
- Review the float64 `sin` and `cos` rows (`4.768371582e-7`) in `mlxf_test_defs.f90` and the
  separate `1e-5 * max(1,exp(x))` allowance in `mlxf_ops_tester.f90`. Split the latter by dtype
  when tightening it. Keep the float32 checks. Revisit the float32-only exponential derivative
  test in `mlxf_transforms_tester.f90` independently.
- Promote the excess-padding example to an unconditional regression check when the old version
  leaves support. Until then retain a candidate-specific check. No tolerance covers a wrong shape.

Preserve the existing per-suite accuracy and exact identity requirements throughout. Investigate
changed digests against independent references. Never raise a bound or add an expected failure
to make the candidate pass.

## 5. File table

| Phase | Owners | Change |
| --- | --- | --- |
| 0–4 | This note and the roadmap | Baseline, rulings, logs, results and open checks |
| 0, 2 | `scripts/probes/expm1_gpu_probe.c`, `src/core/ops/mlxf_ops{,_math}_tester.f90`, `src/core/linalg/mlxf_conv_tester.f90` | Control and candidate probes |
| 1 | `cmake/Dependencies.cmake`, `cmake/BuildMLX.cmake`, `scripts/build_mlx_deps.sh`, `scripts/check_rules.py`, `scripts/release_gate.sh`, `scripts/run_workflow.sh`, `.github/workflows/ci.yml` | Selection, manifest, parity, records and CI |
| 1 | `scripts/gen_mlxc_bindings.py`, `cmake/mlxfConfig.cmake.in`, `CMakeLists.txt`, `scripts/check_install.sh` | Feature detection, ABI and relocation |
| 1 | `src/core/runtime/mlxf_device.f90`, `mlxf_version.f90` and their testers, `scripts/mlxc_parity.txt` | Optional diagnostics |
| 2 | `scripts/patches/`, `scripts/check_cuda_sources.sh`, `src/test/framework/mlxf_test_defs.f90`, `scripts/check_rules.py`, test environment policy | Cache, CUDA compilation and exception 40 |
| 2 | `cmake/MLXCIdentity.cmake`, `test/consumer/`, `test/mlxf_test_exec.f90`, `mlxf_kernel_cache_tester.f90`, `scripts/check_kernel_cache.py` | Linux library layout, example callbacks and cache preflight |
| 2–3 | `CMakeLists.txt`, `cmake/BuildMLX.cmake`, `scripts/build_mlx_deps.sh`, `scripts/check_rules.py`, `.github/workflows/{ci,upstream}.yml` | Verified pair, recipe and distribution |
| 1, 3, 4 | Architecture register, binding contract, setup and SIMPLE guides, release notes | Selection, prerequisites, supported pair and ABI limits |
| 1, 4 | `scripts/check_fetched.sh` and SIMPLE's existing Pixi build | Old and new parent recipes, cache migration and loaded paths |

## Progress

2026-12-20, planning only. Regenerated both interface sets with independent prototype lists.
C11 syntax checks accepted both matched calls and rejected both crossed calls. The recipe 2 patch
passed `git apply --check` on the two source files from each tag. No candidate build, cache execution
or device qualification was performed in this review.

2026-12-20, decision 5. At the review, this checkout's build cache pointed to `/opt/homebrew` and
`xcrun` could not find `metal`. The pinned Metal baseline needs a prepared host or the matching
managed prefix. Neither repository's build behaviour has changed in this planning step.

2026-12-20, review. Both MLX tags explicitly reject CUDA 13.1. In a temporary copy, GNU Fortran
16.2.0 accepted the empty typed constructor in `mlxf_test_defs.f90` with `-fsyntax-only`.
`check_xfail` rejected the stale ledger and accepted an empty one. The real exception remains in
place. The plan, roadmap decision 28, notes index and questions 4 and 27 form one documentation
commit. No upgrade or SIMPLE implementation is part of that commit.

2026-12-20, deferred (Hans). "I will put this off until the CUDA path actually needs the fix."

### 2026-12-21 — Pixi reassessment

Reopened at mlx-fortran `1b3278f` with SIMPLE `0e5d81669`. The upstream refs still resolve to
the commits in section 1. GitHub archives compared with the candidate trees from the local clones,
including file contents, executable bits and symlinks, matched with no extra files. Both archive
comments identified the expected commit.

| Source | Entries | SHA-256 |
| --- | ---: | --- |
| MLX v0.32.5 | 994 | `b318f8763a31c9eb66b38e378ae2655e6c9874a51d1ef03aa7c4de4ab977c5af` |
| mlx-c full commit `3a68346…` | 139 | `a68e9e5a81ef6444801d5b19523db6418dbe0e9900124902036859ce5ac494f6` |

Mac CPU comparison only. Used SIMPLE's existing Pixi default environment, GNU Fortran 15.3.0,
Clang 23.1.7, FFTW 3.3.11 with threads, CMake 4.5.1 and Python 3.12.16. The dependency script used
Apple Clang 21.0.0. Built both pairs with `scripts/build_mlx_deps.sh --cpu-only`, explicit clone
paths and refs, separate `deps=` directories. Recipe 2 applied the cache patch to the control.
The candidate had no patch, so these results cover neither recipe 3 nor the CUDA cache. Configured
each with its own `MLXC_ROOT`, `MLXF_REQUIRE_GPU=OFF`, `MLXF_WERROR=ON` and `FORTLS=OFF`.
The generator counts and attention switches matched section 1. Only the two proposed diagnostic
queries were added. Scratch logs and the Fortran probe are under
`/private/tmp/mlxf-revisit.bQu9HS/pixi` on this Mac.

The section 4 inputs through `mlxf` gave the same findings in Debug and Release. The temporary
probe checked result kinds and compared against real64 Fortran intrinsics and the six expected
float32 values. It exited 1 on the control and 0 on the candidate. Loader traces confirmed both
dylibs from the intended prefix in each process.

| CPU operation | 0.32.4 worst input, observed, reference, relative error | 0.32.5 worst input, observed, reference, relative error |
| --- | --- | --- |
| float64 exp | −94.8, 0, 6.7434651211919005e−42, 1 | −94.8, 6.7434651211919005e−42, same, 0 |
| float64 sin | −94.8, −0.5245814919471741, −0.5245788778042787, 4.9833e−6 | 2.5, 0.5984721441039564, 0.5984721441039566, 1.8551e−16 |
| float64 cos | −94.8, 0.8513602614402771, 0.8513618507788587, 1.8668e−6 | −20, 0.40808206181339196, 0.40808206181339202, 1.3603e−16 |
| float32 transposed convolution | (1,4,1), [4,3,6,4], wrong width | (1,6,1), [2,4,3,6,4,8], exact |

**Phase 1 controls reproduced.** Fresh installed consumers configured in all four combinations,
including both crossed 0.8.0 signatures. No crossed calls were linked or run. A standalone configure
with a missing explicit root still found Homebrew. On a warm transition from Homebrew to
`MLXF_OWN_MLX=ON` with only `install-cpu` present, `MLXC_DIR` moved to that CPU prefix on the Mac,
even with `MLXF_BUILD_MLX=ON`. The cached `MLX_C_LIBRARY` still named Homebrew. That variable
alone does not establish which library the imported target loads. Test both the target and the
loader. With an empty dependency directory the managed build stopped at the Metal prerequisite.

**Test fixture.** Both initial Debug gates failed only `unit_fft`. FFTW refused contiguous and
interleaved local row buffers whose alignment differed from the temporary planning buffers.
`test_rows_direct` now plans on the actual arrays and stops the comparison after a failed execution.
The independent direct sums, thresholds, alignment guard and separate team tests are unchanged.

**Results after the fixture change.** Both macOS CPU pairs passed the static gate, all 16 fast
entries and the installed consumer in Debug and Release with `MLX_ENABLE_TF32=0`. Each run included
66 FFTW checks, 34 fused-layer checks, 248 random checks and the two golden directories (152 data
and 65 function checks). GPU-only cases skipped. No thresholds or expected failures changed.

The four mlx-fortran builds compiled and linked without warnings using SIMPLE's Mac settings
`-DCMAKE_Fortran_FLAGS=-nodefaultrpaths -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON`. The CMake consumer
used `FFLAGS=-nodefaultrpaths`. Two packaging warnings remain outside those builds. Pixi's
`install_name_tool` warned about changing each installed mlx-c signature. Both dylibs passed
`codesign --verify`. The direct pkg-config consumer link reported duplicate Pixi runtime paths
on both pairs. The installed programs ran. Keep these warnings visible for release qualification.

A scratch CMake parent included SIMPLE's actual `cmake/MLXF.cmake` and linked
`test/consumer/mlxf_consumer.f90`. With the local checkout, separate caches and explicit CPU
`MLXC_ROOT` paths, each pair passed cold and warm. The loader opened the named pair both times.
The executable and installed Fortran archive kept their timestamps on the warm build.

**Recommendation.** Continue with 0.32.5 and `3a68346`. Before promotion, harden selection and
installed ABI checks on the control. The full SIMPLE build and default managed GPU paths remain
open. On this Mac `xcrun -sdk macosx metal --version` still failed. No Linux or Blackwell run
was made here. Retain the 0.32.4 pin, CUDA exception 40 and the existing limits until the
appropriate device and compatibility checks in section 4 pass.

### 2026-12-21 — Phase 1 on the control

The host identified itself as **Apple M3 Pro**, macOS 26.7.5, one Metal GPU
(`applegpu_g15s`). This is local verification. The M5 Ultra and Linux Blackwell runs remain open.
Source was `1b3278f` with working-tree edits. The control pins, cache patch, recipe 2, exception
40, FFT choices and tolerances remain in place. Scratch logs live in
`/private/tmp/mlxf-p1.FeVGNc`. Native builds used GNU Fortran 16.2.0 and CMake 4.5.1.
Xcode's Metal Toolchain 27C47 supplied Apple Metal 32023.928 via a process-local
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. The system selection stayed on
Command Line Tools.

**Selection and provenance.** The pre-change default above took Homebrew. With it still installed,
a cold default build now downloads the two pinned archives and builds Metal. It records
`36969c0`, `a26f2d5`, the patch SHA-256, Metal ON and ten attention arguments. The same build
with no Metal compiler failed before fetching, including with a CPU prefix available. Switching a
Homebrew tree to ON replaced `MLXC_DIR`, `MLX_C_LIBRARY` and the generated header path. A warm
configure reused the dylib without Xcode. CPU did the same in a separate tree. The own-only CPU
case ignored both a Homebrew root and cached directory. An own-only installed search with only
the wrong backend failed. OFF alone found Homebrew, OFF without installations and a missing
explicit root both failed. The release gate refused Homebrew. An older recipe 2 prefix without
an attention field configured in place.

**Installed ABI.** The CMake inspector serves the dependency record, generator and installed
package. A Fortran-only parent passed with each matching 0.8.0 pair. Both crossed configurations
failed at discovery with both header paths and the rebuild remedy. Neither was linked. A change
from float to double scale failed generation and installed discovery. With the original prefix
hidden, a moved copy passed and dyld loaded both libraries from the copy. Changing the commit,
backend, patch digest, recipe or header failed, as did omitting the signature, omitting the
record and pointing to Homebrew. These tests compare declarations and recorded build facts.
Replacing only a binary under the same headers and record remains undetectable.

**Runtime and gates.** CPU-only Debug and Release passed 16/16 each and the installed checks.
The alternate eleven-argument CPU build passed 16/16 in Debug and the installed checks. The
timing budget warned at 95.7 s under concurrent builds. All 326 public names still imported.
Repeated runtime reports showed both queries unknown on the control and CUDA targets `[]`
with NAX unknown on the alternate CPU build. A missing required `mlx_version`, an unclassified
`mlx_planted` call and a truncated pin each failed their static check. The earlier one-thread
CPU differential probe produced identical output byte for byte in Debug and Release, including
the four existing misses.

All eight small CPU/Metal agreement suites passed with eight threads and TF32 disabled.
The CPU and GPU match seed records carried the resolved header and library, backend, version,
attention arity and full identity. The extra timing run was stopped during the first two-part
CPU repetition on this host. No timing is published. A conflicting root, an unverified pair
and a stale record each failed the benchmark preflight. The full comparison belongs on the
designated hosts. The Metal C and Fortran probes agreed on the float32 expm1 error at 0.5
(19.56 epsilons) and 9.9 (167.90 epsilons). At float32 input 9.89999962 the wrapper gave
19929.7617 against 19929.362835398777, scaled error 2.00148572e-5. The excess-padding probe
gave the same wrong width four and values [4,3,6,4] as the CPU. These are control failures.

**SIMPLE.** A scratch parent used SIMPLE's actual `cmake/MLXF.cmake` and Metal preflight at
`0e5d81669` in its Pixi environment. The local source and a managed Metal dependency cache
worked with a competing Homebrew directory. The explicit CPU override also passed. Both
consumer runs loaded the named pair, and warm builds preserved executable and archive mtimes.
With an explicit Homebrew root the package keeps SIMPLE's narrower `opt/mlx-c` path when the
two package directories resolve to one location. The test loaded the two Homebrew dylibs
and Pixi's Fortran runtime. This exercised the integration module, not the full SIMPLE build.

**Release check.** The first local run passed 16/16 twice and opened the GPU, but the gate
correctly rejected a reported skip. The cache test had counted CUDA disk entries on a Metal
build. A recorded Metal build now runs the two shared API checks and reports that the disk
steps apply only to CUDA. The gate's skip rule is unchanged. Missing-record, CPU and missing
CUDA patch fixtures still reported skips.

**Mac linker findings for the next recipe.** In the first build the host's Anaconda
`install_name_tool` warned about invalidating signatures as it removed the build run paths.
Both installed libraries passed `codesign --verify`. With Metal, MLX targeted macOS 26.7.5
and mlx-c defaulted to 26.0, which produced a linker warning. An isolated experiment using
the same archives built cleanly and both installed signatures verified. On Darwin set
`CMAKE_BUILD_WITH_INSTALL_RPATH=ON` for both dependencies. For Metal, take the `minos` value
from `/usr/bin/otool -l "$PREFIX/lib/libmlx.dylib"` after installing MLX and pass it as
`CMAKE_OSX_DEPLOYMENT_TARGET` to mlx-c. Both libraries then targeted 26.7.5. Keep these changes
with the next recipe bump. The experimental prefix under `final/install` in the scratch area
is excluded from qualification. Neither the control recipe nor its release-gate prefix was
changed by this experiment.

**Local gate result.** The fresh `scripts/release_gate.sh --allow-dirty --jobs 10` on the
recipe 2 Metal prefix passed in 501 s with one GPU, 16/16 and zero skips in each build,
both installed checks, embedded and fetched parents, the toys without MLX and the
side-effect checks. The compiler logs had no warnings. Release CTest took 34.55 s.
Debug CTest took 134.98 s while another dependency build was running. Repeating the
Debug fast gate alone passed 16/16 in 62.63 s against the unchanged 90 s budget.
The standalone static gate and workflow YAML parse passed. Hosted CI has not run on
these working-tree changes. Keep the device checks on M5 and Blackwell, the separate
timing runs, and the review before promotion open.

### 2026-12-21 — Standalone Metal discovery

The earlier cold test set `DEVELOPER_DIR` in its shell. Repeating the standalone configure without
it reproduced Hans's failure before fetching. The host selected `/Library/Developer/CommandLineTools`
and plain `xcrun` could not see Metal. SIMPLE's `scripts/mlx_cuda_preflight.py --json` selected
`/Applications/Xcode.app/Contents/Developer` and `cmake/MLXF.cmake` passed it to the child.

The standalone configure now calls `scripts/build_mlx_deps.sh --check-metal` before downloading.
The dependency script uses the same function for its build. The fallback requires the standard
Xcode directory, standalone Command Line Tools and no explicit developer directory. Only the
child and its commands see the override. The pinned Metal CI step checks the fallback and both
explicit choices. A scratch copy without the export failed that check. Explicitly selecting
Command Line Tools still failed before fetching, with the actual compiler diagnostic.

With no override, the previously failing Release tree built MLX 0.32.4 and mlx-c 0.8.0 from
the pinned archives under `.deps/install` on this M3 Pro. The system still selected the standalone
tools. The recipe 2 deployment and signing warnings above recurred and both signatures verified.
Release passed 16/16 in 36.40 s, installed into `build/`, and passed the installed consumer
and examples with the GPU required. Debug reused the new prefix and passed 16/16 in 61.97 s.
Both opened one GPU with no skips and passed the static gate. The CI selection check was run
locally. The hosted workflow was not dispatched.

### 2026-12-21 — Phase 2 on the M3 Pro

Base `e4a429617b90de4489cbd2891668751e5e00cb8e`. The unpublished checkout is
`/Users/elmlundho/src/mlx-fortran/.deps/mlxf_0325_candidate`. Its sibling
`qualification_0325/` holds logs, differential probes and the local patch. Both are ignored.
Rechecked the two archive hashes, commit comments and all entries in the Pixi table above.
Built from the local clones at the section 1 refs. The mlx-c package version remains 0.8.0.
Both prefixes record recipe 3, attention arity 11 and patch SHA-256
`51557b671293135c45f2b42f8bbcafa53f3aed4d7ffcf4d3c2a9545eaaad9ca8`.
The pin check rejected shortened refs in CMake, the dependency script and CI, and a changed
package version. Cold automatic fetching and the CI checkout by commit remain Phase 3 work.

**Regression controls.** In a scratch executable, changing only the candidate version guards in
the three testers to 0.32.4 produced five failures in unit_ops and two in unit_linalg. They were
the positive exponential tail and the three relative precision checks, the ordinary GPU expm1
bound, and the two devices' exact transposed convolution checks. The released pair keeps its
existing allowances. The new tests use the existing suites and check the extent before reading
the convolution result.

**Deployment target.** Matching mlx-c to MLX's default 26.7.5 removed the dependency warning
but moved it to Fortran links targeting 26.0. The fetched parent rejected the warning. A trial
at 26.0 caused MLX to omit NAX kernels, which require a target of at least 26.2. Exclude that
trial. Keep MLX's host default and use its Mach-O minimum for mlx-c. For the verified Metal pair,
read that minimum from mlx-c for default CMake links and pkg-config. Leave explicit CMake
deployment targets and external control builds alone. Both libraries passed signature checks.

**Numerical comparison.** The probes used one thread and `MLX_ENABLE_TF32=0`. Loader traces
identified the intended libraries. The CPU control reproduced the Pixi table. In both pairs
the Metal C and Fortran expm1 probes agreed. For float32 input 9.89999962, the worst on each
pair, the double reference was 19929.362835398777. The control gave 19929.7617, scaled error
2.00148572e−5 (167.90 epsilons). The candidate gave 19929.3633, scaled error 2.23715744e−8
(0.188 epsilons). At 0.5 the errors were 19.56 and 0.059 epsilons. The control failed the
ordinary 4.768371582e−7 bound and the candidate passed. On CPU and Metal the control gave
shape (1,4,1) with [4,3,6,4]. The candidate gave (1,6,1) with [2,4,3,6,4,8], zero error.

**CUDA source review only.** The new generator caches the source and its hash. The emitted
CUDA signature and NVRTC flags are unchanged. The common template suffix replaces a minus
sign with an underscore. All 16 recorded sources wrapped locally, including
`custom_kernel_mlxf_test_template_float__2_f`. The checker retains `--plant` and no longer
retries an invalid name. The patch still opts in to disk writes only for a named cache.
No CUDA code was compiled or executed on this Mac. This first snapshot retained exception 40
and its ledger pending the Blackwell run below.

**Reproduction and CPU checks.** Applied `qualification_0325/phase2.patch` (SHA-256
`4748bb3ff1b1aea95d09786bca075f6fb9e1e4ff767d92baf140eb6905c6252d`) to a fresh local
clone at the Phase 1 commit in `qualification_0325/final/`. Verified the resulting files
against the candidate. The Metal prefix is a copy of the original signed build with NAX
kernels included. The default candidate build and the replay both selected the intended
libraries with Homebrew present. An explicit 27.0 consumer target stayed at 27.0.
The managed CPU selection rejected a control prefix. An explicit control prefix still
configured with ten arguments and without the candidate link option.

GNU Fortran 16.2.0, CMake 4.5.1 and FFTW 3.3.11. Generation gave 675 interfaces and the seven
expected exclusions. CPU Debug and Release passed 16/16 in 65.69 s and 43.03 s, including
both golden directories and the random key and split checks. Both installed checks passed.
On CPU and Metal, the two matching installed consumers each loaded the correct libraries.
Both crossed configurations failed at discovery with an attention ABI mismatch. Debug and
Release probes gave identical numerical output, including the CPU values in the Pixi table.
The repeated runtime report gave CUDA targets `[]` on both builds, Metal NAX unknown on
CPU-only and false with the M3 Pro GPU.

**Metal and workflows.** The replay passed `scripts/release_gate.sh --allow-dirty --jobs 10`
in 496 s with no compiler or linker warnings. Each build passed 16/16 with one GPU
(`applegpu_g15s`) and zero skips. The installed examples, embedded parent, fetched archive,
editable source parent, toys without MLX and side-effect checks passed. Release took 44.11 s
in CTest. Concurrent builds pushed Debug to 94.00 s against the unchanged 90 s budget.
Repeating the same Debug gate alone passed 16/16 in 58.43 s with one GPU and zero skips
(`qualification_0325/solo-debug.gate`).

All eight Release comparisons passed with `mode=agree size=small nthr=8` and TF32 disabled.
The complete reports for match, reproject, pose, pcg, shift, joint, view and hybrid matched
their Phase 1 controls byte for byte, including the existing IEEE overflow flag notices.
The match comparison covered 18 million pairs. The largest row difference was 6.091e−7
against a bound of 9.589e−7. Logs are in `qualification_0325/agree/`, `final.gate`,
`verified.cpu.Debug`, `verified.cpu.Release` and the two `abi.*.log` files.

At this point the designated M5 Ultra, Linux CPU, Blackwell and paired timing runs remained
open. The installed and fetched parent fixtures exercise mlx-fortran. The full SIMPLE Pixi
build belongs to Phase 4. Keep the shipping pair unchanged until the promotion criteria hold.

### 2026-12-21 — Phase 2 on RTX PRO 5000 Blackwell

Transferred snapshots over SSH to a separate directory on the card host. The control came
from `e4a4296`. The candidate started from the M3 Pro replay above. The local evidence is in
`.deps/qualification_0325/blackwell/`. The final candidate patch against `e4a4296` is
`phase2-blackwell.patch` (SHA-256 `0fbf40569060a3dd5bb6e00187f59be8c460149f778367c2b9fb87b7d19eaa7f`).
Replayed the patch on a fresh archive and compared all 600 regular files with the Mac source
and the Linux copy. The skills symlink also matched. The two patches in this directory are
alternatives against the same base. `linux-control.patch` contains only the three Linux fixes
below and their policy clarification. It retains the original pins, recipe and exception.

**Control findings.** The original GPU-required control failed only the cache test (15/16).
The device preflight initialised MLX before the two first-call fixtures could set the directory.
Those fixtures now call the same preflight immediately after cache setup. Both still failed
with the GPU hidden. A missing directory now gives a failed check with its path. The control
with this change passed all 33 default cache checks and the Debug fast gate.

On RHEL 8.10 the CPU-only pair installed under `lib64` and the managed prefix check looked
under `lib`. The candidate searches both and verifies MLX beside the resolved mlx-c inside
the same prefix. The installed timing and user safety examples triggered executable stack
warnings with GNU Fortran. Both callbacks are now module procedures in their example files.

**Toolchains.** The baseline used GNU 15.2.1, CUDA 13.0.88, cuDNN 9.14.0 and driver 580.105.08.
One GPU opened as `sm_120`. The candidate reported targets `[sm_120a,compute_120a]`, Metal NAX
unknown. TF32 was off. A 13.1 version fixture was refused before compilation. The toolkit
headers gave GCC ceilings of 14, 15, 15 and 16 for CUDA 12.8, 13.0, 13.2 and 13.5 respectively.
Only 13.0 and 13.5 were built. The second build used a copy of SIMPLE's locked Pixi CUDA
environment, CUDA 13.5.79, cuDNN 9.26.0 and its own GNU 15.3.0. SIMPLE's preflight had
selected the site's GNU 16.2.0. This tests the dependencies and mlx-fortran, leaving the
full SIMPLE build for Phase 4.

**Exception 40.** On 0.32.4 the assertion returned 1 as expected (92 checks). With the
exception still listed, 0.32.5 ran 94 checks including the two value checks and reported
`a negative integer parameter compiles: passes on CUDA, delete its line of CUDA_EXPECTED (MLX exception 40)`.
Only then were the expected array and ledger emptied and the candidate policy updated.
The static check accepted the empty list and rejected a planted stale entry.

**Differential probes.** On CUDA the control gave shape (1,4,1) with [4,3,6,4] and the
candidate gave (1,6,1) with [2,4,3,6,4,8], zero error. For float32 expm1 both CUDA pairs
already passed at 0.5 and 9.89999962 (0.059 and 0.188 epsilons). The latter was the worst
case on both, 19929.3633 against 19929.362835398777, scaled error 2.23715744e−8. The
observed expm1 improvement was on Metal.

**Cache.** The CUDA 13.0 Release run passed 49 checks in 75 processes, including all ten
six-process races. Cold and warm results matched and the warm file was unchanged. NVRTC
rejected only the planted invalid source for both targets (2 of 34 compilations).

**Builds and consumers.** The first Linux build combined Pixi's FFTW and OpenMP libraries
with the system compiler. CMake warned about the runtime search path. RHEL's pkgconf 1.4.2
also lost the spaces in the install fixture. Rebuilt with pkg-config 0.29.2 from Pixi and
`PKG_CONFIG_LIBDIR=/usr/lib64/pkgconfig:/usr/share/pkgconfig` for system FFTW. The tests
retained the space-containing prefix. Upstream MLX emitted C++20 shared pointer atomic
deprecation warnings with GCC 15. The Pixi dependency build also warned about a duplicate
nvcc host compiler option. The project kept warnings as errors.

The CUDA 13.0 gate passed, including the four named suites and all 16 recorded kernels
under NVRTC for `sm_100a` and `sm_120a`. Only the latter was exercised on hardware.
Both separate Debug and Release invocations of `fast` passed 94 ordinary checks. Both
matched installed CUDA consumers loaded their own libraries. Both crossed configurations
were rejected with an attention ABI mismatch. The locked Pixi 13.5 Release build passed
16/16 and the installed GPU checks. The separate control patch passed CUDA Release 16/16
and the installed GPU checks.

The Linux candidate CPU-only Debug and Release runs passed 16/16 with installed consumers
and generated 675 interfaces with seven exclusions. On Linux CPU the control rounded
exp(−94.8) to zero instead of 6.7434651211919005e−42. The maximum relative errors for
sin and cos were 4.983317106315965e−6 and 1.8668191206562174e−6 at the same input.
The candidate matched the double reference exactly on the seven inputs for all three
operations. The CPU transposed convolution results matched the CUDA results above.

**Mac recheck.** The candidate M3 Pro release gate passed again in 348 s with one GPU,
zero skips, no compiler or linker warnings, both installed checks and the parent fixtures.
Debug passed 16/16 in 59.12 s and Release in 33.90 s. Mac CPU-only Debug and Release
passed 16/16 in 53.38 s and 32.07 s and passed installation. The separate control patch
also passed Metal Debug and Release 16/16 and both installed checks.

The clean Linux CUDA Debug and Release gates each counted 14,993 assertions, zero expected
failures and 11 skips, all explicitly Metal-only. Both passed 16/16 and both installed
checks. CTest took 143.81 s and 88.25 s. Linux CPU-only took 121.61 s and 75.96 s. Pixi
CUDA Release took 135.24 s. These concurrent runs exceeded the 90 s Debug and 60 s Release
budgets. The limits are unchanged. The clean project builds and examples had no compiler,
linker or CMake warnings. The Linux CPU control also passed 16/16 in both modes after the
layout and callback fixes. Both CPU ABI matches passed and both crosses were rejected.

**Reproject.** The first CUDA 13.0 run used Pixi FFTW and passed seven of eight agreement
checks. Reproject had one GPU sample outside the gate among 6,907,962 judged samples.
Repeated the control and candidate twice with system FFTW. Swapped only the FFTW shared
libraries for each executable in a separate process, retaining system OpenMP. Verified
the loaded paths. The locked CUDA 13.5 Pixi executable reproduced the second result.

| FFTW used by the test | MLX | CPU error | GPU error | Largest CPU/GPU difference | Result |
| --- | --- | ---: | ---: | ---: | --- |
| System 3.3.5 | Both | 8.110e−6 | 2.975e−5 | 2.835e−5 | One sample at the recorded CUDA ceiling |
| Pixi 3.3.11 | Both | 8.129e−6 | 2.997e−5 | 2.919e−5 | One sample over the ceiling |

The independent stencil's limit is 2.903e−5. The workflow returns failure in both cases.
The card script records the first result as `apart` and the second as `failed`. The change
followed the FFTW build with MLX held fixed. The Pixi result remains open. Neither the
limit nor the recorded ceiling was changed. A repeat should record the loaded FFTW library
and version alongside MLX before comparing CUDA errors between hosts.

**Card check.** Ran `scripts/cuda_session.sh tier=check` on the Release executable of
each CUDA 13.0 gate with `nthr=8`. In the system FFTW run, match, pose, pcg, shift, joint,
view and hybrid passed. Reproject was recorded apart. Match checked 18 million pairs with
maximum row difference 3.802e−7 against 9.589e−7. The four GPU accuracy suites (polar,
projector, cartft and PCG) and the six kernel comparisons passed in both runs. The polar
tail matched the compiled graph on seeds 2 and 3, including all 96 rotations per seed.
After workspace resize, fused gather differed from the graph by 1.78814e−7 against
3.006e−6. The refusal tests deliberately exercised the graph and list fallbacks for
the tail, gather, pose and pair list.

The final system run recorded 30 steps OK, reproject apart, and one skip. The multi-part
tail comparison requires the E3 scaling run outside `tier=check`. The built-in E6 kernel
comparisons executed both forms of the tail, gather, pair list and pose. The pair list
ratio was 1.166 in this run and 1.762 in the earlier run, on opposite sides of 1.30.
Concurrent work and different test libraries make these unsuitable for a performance
decision. No kernel selection changed. The local `blackwell/evidence.tgz` checksum matched
the remote copy (`bf1cff9387a434f9f5eb590dec938ce442e7f22bb3d2a6950a82cc70d6f70d88`).
See `evidence/clean-check/steps.tsv` for the system run and `evidence/check/steps.tsv`
for the earlier run. Both scripts returned zero. Individual workflow rows carry the
accuracy result.

**Before the M5 handoff.** Hans deferred the separate two-version workflow timing sweep. The M5 Ultra run
and the Pixi reproject result remain open. The control retained 0.32.4 and exception 40.
The Linux control fixes were checked independently. Consider recording the FFTW version
and path in the CUDA session facts so that a test dependency change is visible in future
comparisons. No change to the benchmark thresholds or the shipping pins was made.

### 2026-12-21 — Distribution and M5 handoff

Hans requested a direct update on main so he can pull, test and fix on the M5 Ultra.
Test the build first on the M2 Ultra. This changes the order of verification and
leaves the separate timing sweep deferred. It does not change any numerical bound.

The local Phase 2 copy intentionally refused the automatic build. Reproduced that
refusal with an empty dependency directory. The automatic build now selects the MLX tag
archive and the full mlx-c commit archive with separate cache names. The two CPU CI jobs
fetch the commit directly, check both resolved commits and include both refs, the build
script and the patch files in their cache keys. Pinned Metal CI uses the default fetch
without a dependency cache. Weekly comparison uses the two resolved commits.

On M3 Pro a copy of the recipe 2 prefix refreshed once. The Release configure reused
the Debug dependency build. Both recorded recipe 3, Metal, verified yes and 11 attention
arguments. The exact CI fetch commands resolved the two expected commits. All 994 MLX
and 139 mlx-c files in the downloaded archives matched git archive of those commits.
An explicit 0.32.4 prefix remained unverified and unchanged. A bad archive checksum
was rejected. A patch-only edit changed the cache input and invalidated the managed
record. The static gate caught a truncated commit, stale script, CI and downloader refs,
a branch checkout of the commit and missing dependency cache inputs. Logs are under
`.deps/qualification_0325/m5-push/`. Hosted CI and the full SIMPLE build remain separate
checks.

Both weekly jobs recognised the two matching commits and identified either changed
commit in local fixtures. The dependency script rejected an archive whose top directory
named the right mlx-c commit but whose recorded commit was different. The macOS CPU
CI script used the freshly fetched Git objects. Debug and Release passed 16/16 in
53.14 s and 30.21 s, including the installed consumer checks. The M3 Pro Metal fast
gates passed 16/16 in 65.19 s and 37.38 s. Both installed checks opened the GPU.

**M2 Ultra.** On macOS 26.7.3, GNU Fortran 16.2.0 and CMake 4.2.1, the system selected
the standalone Command Line Tools. Plain `xcrun` could not find Metal. A clean build
in a private copy found Xcode and downloaded the exact source pair automatically.
`./compile_clean.sh --jobs 16 -DMLXF_WERROR=ON -DFORTLS=OFF -DMLXF_REQUIRE_GPU=ON`
passed 16/16 in 44.46 s. All eight small Release CPU and Metal workflow comparisons
passed at eight threads with TF32 off. The largest match row difference was 7.431e−7
against 9.589e−7 over 18 million pairs. Reproject's GPU error was 1.728e−5 against
2.903e−5. The Blackwell result with Pixi FFTW remains open.

The M2 release gate's Debug and Release builds passed 16/16 in 68.67 s and
38.15 s. Both opened one Metal GPU (`applegpu_g14d`) with zero skips.

### 2026-12-21 — Why Pixi changes the Blackwell reproject report

**Finding.** The locked Pixi FFTW build uses `-ffast-math`. This moves the CPU
reference enough to change the CUDA session classification. All 6,912,000 GPU
outputs were byte-identical across the swap. Both runs failed the strict test at
half 2, direction 962, shell 23 (index 22), angular sample 37. This point is outside
the near-tie mask.

**Control.** On george-box, instrumented a private copy of `2401386` to capture the
inputs, spectra, projections and reference values. Ran the same Release executable
with CUDA 13.0, TF32 off, seed 3000 and
`test=bench_workflow suite=reproject mode=agree size=small nthr=8`. Only the
single-precision FFTW and FFTW threads libraries changed. System 3.3.5 and Pixi
3.3.11 (`nompi_ha3e756b_102`) chose the same eight-thread estimate plan. Each
produced the same spectra at one and eight threads.

Rebuilt FFTW 3.3.11 twice from the source verified against the Pixi recipe's SHA-256,
using GCC 15.2.1 with identical options except for fast math. Repeated the workflow
with each build. All six captured files per run matched the indicated installation
byte for byte, including both host spectra and the full set of reference values.

| FFTW 3.3.11 build | Matches | Maximum GPU error against the workflow reference | CUDA session rule |
| --- | --- | ---: | --- |
| `-fno-fast-math` | System | 2.97470625e−5 | `apart` |
| `-ffast-math` | Pixi | 2.99654878e−5 | `failed` |

**Independent check.** `sample_scales` in `mlxf_bench_workflow_reproject.f90`
evaluates the stencil in double precision on the host's single-precision padded
FFT. At the miss, changing FFTW moved that complex reference by 1.216e−11 in
absolute terms. Holding the system scale fixed still gave 2.99654787e−5 with the
Pixi reference. Recomputed the padded FFT from the original volumes in double
precision and evaluated the stencil independently. A direct long-double Fourier
sum for the 27 frequencies at the miss agreed with the resulting projection to
6.33e−20 absolute. The original mask excluded 4,038 near ties.

| Compared with the double FFT and stencil | Error at the miss | Maximum over 6,907,962 judged samples | Above 2.903226544e−5 |
| --- | ---: | ---: | ---: |
| System CPU projection | 6.022e−6 | 8.311e−6 | 0 |
| Pixi CPU projection | 4.645e−6 | 9.392e−6 | 0 |
| GPU FFT with double stencil | 2.859e−5 | 2.859e−5 | 0 |
| Full GPU projection | 3.021e−5 | 3.021e−5 | 1 |

**Where the error enters.** A standalone cuFFT replay of MLX's three one-dimensional
transforms matched both GPU spectra byte for byte. At the miss, performing the first
one, two or three axes in single precision and the remaining work in double gave
errors of 1.600e−6, 2.883e−6 and 2.859e−5 respectively. The last axis has strong
cancellation. Across the 27 taps the weighted sum of input magnitudes was 804 times
the weighted sum of output magnitudes. The GPU projection differed from the double
stencil on its own GPU spectrum by 2.213e−6 there and at most 8.119e−6 overall.
The combined rounding crosses the bound at one point.

**Decision.** Keep Pixi and the existing gate. The FFTW build explains the difference
in reported errors. Changing it would leave the underlying CUDA miss in place.
Keep the 2.975e−5 ceiling for `apart` under the third ruling in
[`mlxf_cuda_blackwell.md`](mlxf_cuda_blackwell.md). For future card comparisons
record the loaded FFTW paths, `fftwf_version` and `fftwf_cc` alongside MLX. The
version alone cannot distinguish these two builds.

Local evidence is under `.deps/qualification_0325/blackwell/reproject.DUTNRxF4/`.
See `instrumentation.patch` and `evidence/{verify-ab.log,analysis.log,cufft-detail.log}`.
The timing sweep remains deferred.

### 2026-12-21 — Pixi FFTW default

The maintainer chose to exclude fast math from the FFTW build. Setting application
flags cannot change the arithmetic in a precompiled FFTW. In Pixi the test executable
now uses the pinned FFTW 3.3.11 source, compiled by the selected C compiler with
`-O3 -fno-fast-math`, pthreads and the platform SIMD codelets. SIMPLE also builds
double precision. Each project can build independently. Keep `test/PinnedFFTW.cmake`
identical to SIMPLE's `cmake/PinnedFFTW.cmake`. Library-only consumers acquire no FFTW
dependency. Outside Pixi the installed-library search is unchanged.

The host's curl uses the site's trusted certificates. CMake verifies the release
SHA-256 before extraction. The compiled archives are keyed by source digest, target
system, compiler, flags and configure options. Linking by absolute archive path also
works with the previous Pixi binary still present. A clean build with the new SIMPLE
lock has no packaged FFTW. The test driver respects Pixi's compiler selection. On
macOS the environment's Fortran driver already supplies the runtime search path,
so the test and consumer probes omit GFortran's additional default paths.

**Validation.** Both static gates rejected a planted `-ffast-math` recipe. A corrupt
tarball stopped the build before extraction. The native Mac configure still selected
Homebrew. The embedded and fetched parents passed with tests off. A scratch Pixi
compiler under the source root tripped the consumer path check. Kept that assertion
and used a separate source export. On Linux the consumer ran under a private
executable temporary directory because the host mounts `/tmp` with no execution.

The Blackwell Debug and Release gates passed 16/16 with MLX 0.32.5 and the installed
consumers opened the GPU. The new build reproduced the system-reference result
for reproject with the previous packaged FFTW present. CPU error was 8.110e−6,
GPU error 2.975e−5 and the largest route difference 2.835e−5. One sample still fails
the strict assertion and meets the existing `apart` rule. On the M3 Pro, reproject
passed at 1.887e−5 GPU error. The separate timing sweep remains deferred.

The M3 Pro Debug and Release gates passed 16/16 with the verified 0.32.5 pin.
Both installed consumers opened Metal. The final driver option removed duplicate
runtime paths from the CMake and pkg-config probes. The reproject run reported
`IEEE_OVERFLOW_FLAG` at exit, as did the earlier unmodified executable linked
against Homebrew FFTW on the same Mac. The isolated FFTW suite passed all 66
checks without that note. Both installed-parent checks and the native configure
passed. Logs are under `.deps/fftw-check/`, with the Blackwell results in `linux/`.

### 2026-12-21 — GGUF storage order on the hosted Macs

The four macOS CPU-only jobs failed at `2401386` and `93bbe70`, on one assertion: the length of the rewritten
`two_arrays.gguf`. The Linux and Metal build-only jobs passed. `write_gguf` (`mlx/io/gguf.cpp`) walks an
`unordered_map` and pads each tensor to 32 bytes. The golden file holds `bias` then `weights`, 184 bytes. The
other order gives 176. In 0.32.5 `save_gguf` passes the map on by value, one copy more than 0.32.4 makes. A copy
that inserts element by element reverses the two names (*measured* in a small program). That the runners' libc++
copies this way is *inferred*: their logs were not read, and the M5's does not.

**Decision.** Apply decision 12 of the [safeguards plan](../completed/mlxf_safeguards.md), as its M2 correction
did for safetensors: a rewritten GGUF file is held to its exact names, shapes, dtypes and values. `.npy` keeps
its byte check. The golden files and the library are unchanged.

**Validation.** On the M5 in clean clones of `93bbe70`, against the pinned pair built CPU-only,
`scripts/ci_cpu_job.sh` passed 16/16 in Debug (GNU Fortran 16) and Release (GNU Fortran 15) with the installed
consumer. With the two arrays saved in the other order the old check fails with CI's message and the new one
passes. A wrong `bias` value fails it. `unit_io` passed on the CPU and the GPU against the pinned Metal pair.
The hosted jobs have not run with the change.
