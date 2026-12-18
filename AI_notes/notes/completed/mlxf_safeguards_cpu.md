# Safeguards that need no GPU: derivatives through the wrappers, the compatibility page, the upstream job

Delivered on the dell on 2026-12-01 and rebuilt on the M5 Ultra. The result was committed in `f572bf2`.
The [report](mlxf_safeguards_cpu_report.md#left-open-for-the-maintainer) lists the first upstream CI dispatch
and the other maintainer follow-ups. The plan moved to `completed/` on 2026-12-04.

Original plan, 2026-11-30: cut out of [`mlxf_safeguards.md`](mlxf_safeguards.md) on the maintainer's word ("Any of these
planned devs that can go on the dell?", then "Yes, split it"). The decisions it carries from that plan keep their
numbers and their ruling of the same day ("Rule as recommended"); **decisions 38 to 45 are new and were ruled as
recommended by him with the go ("Go").** One run, `mlxf_safeguards_cpu`, on the dell, which was idle and held no
open project.

Base: the commit that holds this plan; Phase 0 records its hash. The premises below were checked at `e705f8c`, with
the dell asked directly on 2026-11-30. It holds nothing of K9 Part C or of the user aids, and needs neither. JAX
was read at `64c594abe8` (v0.12.2) for ideas only. Supersedes: Phases 4, 6 and 7 of `mlxf_safeguards.md` as first
drafted. Depends on: nothing unvalidated (the dell built this library against a CPU-only MLX on 2026-11-29).

## 1. Why

Three of the eight items of the comparison with JAX need neither a GPU nor the M5, which holds K9 Part C and then
the user aids:

| # | Gap here (*read* in the code) | JAX's form |
| --- | --- | --- |
| 2 | CI runs on a push and a pull request, at the pinned pair only; the contract holds 30 statements of the form "MLX 0.32.4 ..." that a pin move may undo | a scheduled job runs the tests against the nightly builds of what it depends on and opens or updates an issue on failure (`.github/workflows/upstream-nightly.yml`) |
| 5 | `unit_transforms` holds the derivatives of a polynomial, of `exp(a x)` and of a chain of `matmul` to closed forms; no derivative through a wrapper that translates dimensions, indices or positions is tested | `check_grads`: one random direction against a central difference, and the reverse mode against the forward one (`jax/_src/public_test_util.py`) |
| 6 | no page says what a release promises; the notes of 0.1.0 are a draft and no tag exists | `docs/api_compatibility.md`: what is covered, what is not, how a removal is announced |

The numbers are the items' in `mlxf_safeguards.md`, section 1.

## 2. Contract

1. **Nothing that exists changes meaning, and no public name is added:** the public block keeps its 317 names
   (*exact*, `scripts/list_public_api.py` at `e705f8c`). The library's own code (`src/core` outside the testers,
   `src/defs`) is not edited.
2. **`.github/workflows/ci.yml` is not edited.** `scripts/ci_cpu_job.sh` and `scripts/ci_linux_job.sh` behave as
   before when the two new arguments are absent.
3. **Nothing leaves the machine:** no push, no dispatch of a workflow, no issue, no tag, no freeze of the names.
4. **The library's rules hold:** settings of scripts as `key=value` arguments, Python of the standard library and
   nothing newer than 3.7 in what the gate runs, a rule with its check and its planted violation.

### What the check found (2026-11-30, at `e705f8c` and on the dell)

- `mlx_value_and_grad`, `mlx_vjp`, `mlx_jvp` and the custom rules are called by
  `src/core/transforms/mlxf_transforms_tester.f90` and the test registry only. `mlx_vjp` and `mlx_jvp` take no
  `status`. MLX 0.32.4 computes a convolution in float32 also for float64 operands on the CPU (contract
  section 10).
- The sources are globbed (`src/CMakeLists.txt`): a new file under `src/test/framework` needs no list.
- `docs/release_notes/0.1.0.md` is a draft against `45fe59b`; `git tag` lists nothing.
  `scripts/list_public_api.py` prints the public names and has `--write` and `--check`.
- `.github/workflows/ci.yml` runs on `push`, `pull_request` and `workflow_dispatch`, at `MLX_TAG: v0.32.4` and
  `MLXC_TAG: v0.8.0` (rule `mlxpin`). Its macOS CPU-only jobs run `scripts/ci_cpu_job.sh` and its Linux jobs
  `scripts/ci_linux_job.sh`, which calls the former; both pass `mlx=` and `mlxc=` on and nothing else.
  `scripts/build_mlx_deps.sh` also takes `mlx_ref=` and `mlxc_ref=`. mlx-c's `CMakeLists.txt` names the MLX it
  builds against by `GIT_TAG`.
- **The dell:** Oracle Linux 8.10, 24 cores, no GPU, load 0.00 and no `simple_` process when asked. GNU Fortran
  15.2.1 (gcc-toolset-15), CMake 3.26.5. `python3` is 3.6.8, below what the gate's scripts are written for;
  `/usr/bin/python3.12` exists. It is the maintainer's production machine.
- The dell built this library against a CPU-only MLX on 2026-11-29 with `scripts/ci_linux_job.sh <type>
  gfortran` and `CMAKE_INCLUDE_PATH=/usr/include/openblas` for MLX's configure; it fails float-sensitive
  assertions of `unit_kernels` that dell2 and the Macs pass (OpenBLAS 0.3.15, glibc 2.28).
- This checkout holds `.deps/install-cpu`, a macOS build that git ignores; the run's copy leaves `.deps` and
  the build trees out, as the earlier Linux run's did.
- K9 Part C has changed 18 files so far; none is in this plan's table but `AI_notes/specification/code_base_map.md`, which is
  generated.

## 3. Decisions and rulings

Numbered as in `mlxf_safeguards.md` and never renumbered: 19 to 23, 26, 27, 29 and 30 to 32 came from it, ruled as
recommended by the maintainer on 2026-11-30 ("Rule as recommended"), and stand here as they were, cut to what this
plan holds. Decision 37 is his of the same day. **Decisions 38 to 45 are new, each with its recommendation, and
were ruled as recommended by him with the go of 2026-11-30 ("Go").**

**Scope and machine**

37. (Hans, 2026-11-30: "Yes, split it") The derivatives through the wrappers, the compatibility page with its rule
    and the upstream job are a plan and a run of their own, on the dell.
38. **The order:** the derivatives (the only phase that builds new Fortran), the page and its rule, the upstream
    job, the report.
39. **The gate on the dell is the base's own result there.** Phase 0 runs `scripts/ci_linux_job.sh Debug gfortran`
    and `Release` on the base and records every entry and assertion that fails. Every later exit is that list and
    no other failure, with no compiler warning in either build. The rebuild on the M5 when the result is read is
    what holds 13 of 13. Recommended: the dell's known failures are its arithmetic's, and a gate it cannot pass at
    the base would stop the run before it starts.
40. **MLX on the dell is built on the dell:** a prefix under the run's scratch, named to the job script by
    `MLXC_ROOT` and built by it at the pinned pair, with `CMAKE_INCLUDE_PATH=/usr/include/openblas` (CMake's
    variable) for MLX's configure. No prefix built on another machine is used. Every script of the gate runs
    with Python 3.12 first on `PATH`.
    *Ruling R1 (2026-12-01):* every prefix stands under `scratch/keep`, where the driver's sweep at a phase's end
    does not reach it (the pinned one's libraries were swept after Phase 0).
41. **It builds with half the machine** (`--jobs 12`, *chosen*) and records `uptime`'s load at every phase's
    start and end: the maintainer works there.

**Item 5: derivatives through the wrappers**

19. **The test library gains one comparison of derivatives,** for an `mlx_function` at given inputs, in float64
    on the CPU device, in one random direction (tangents and cotangents from fixed keys):
    - forward: `mlx_jvp` against the central difference `(f(x + h t) - f(x - h t)) / (2 h)`, `h` = 1e-5, floor
      1e-7 (*measured* origin: the oracles' checks of K9, 1.1e-10 to 1.8e-9 at that step and floor);
    - reverse: `<c, J t>` from `mlx_jvp` against `<J^T c, t>` from `mlx_vjp`, which needs no difference: floor
      1e-12 (*chosen*; it stands only if Phase 0 measures 1e-13 or less on the three functions `unit_transforms`
      already has, else a stop).
    Both errors are relative to `max(1, the magnitudes)`, the measure of `unit_transforms`.
20. **Operations MLX computes in float32 on the CPU** (Phase 0 lists them from contract sections 5 and 10) are
    checked in float32 with `h` = 1e-2: forward floor 1e-3, reverse floor 1e-4 (*chosen*: for values of order
    one the truncation is near 2e-5 and the rounding near 6e-6).
    *Ruling R1 (2026-12-01):* `mlx_rfftn` is checked with `norm=MLX_FFT_NORMS%ortho`, whose squared moduli are
    of order one; step and floors unchanged.
21. **The first set, a floor:** the derivative through each of 20 wrappers where the Fortran view is translated
    (`mlx_slice`, `mlx_slice_update`, `mlx_take`, `mlx_take_along_dim`, `mlx_gather`, `mlx_scatter_add`,
    `reshape`, `transpose`, `mlx_permute`, `matmul`, `mlx_einsum`, `mlx_tensordot`, `mlx_concatenate`,
    `mlx_stack`, `mlx_split`, `mlx_tril`, `mlx_diag`, `mlx_rfftn`, `mlx_fftshift`, `mlx_conv1d`). Each is checked
    as `sum(w * sin(op(x)))` with weights that differ in every element (for a complex result, of its squared
    modulus), so that a derivative laid out in the wrong order shows. Shapes have a different extent in every
    dimension. The derivative through clamped indices stays with `mlx_clamp_indices`, in `mlxf_safeguards.md`.
    *Ruling R1 (2026-12-01):* the form is `sum(w * tanh(op(x)))`: MLX computes float64 `sin` in float32 on the
    CPU, so the form with `sin` cannot meet decision 19's forward floor (Progress, Phase 1).
22. **A mode MLX does not have for an operation** is recorded as such and the other mode is checked; the report
    lists them. **A derivative that misses its floor is a stop,** with its smallest case in the stop report.
23. **Tests only:** no public name. The suite joins `unit_transforms`.
42. **The comparison is a file of its own,** `src/test/framework/mlxf_test_grad.f90`, with its tester, and not a
    part of `mlxf_test_utils.f90`, which the user aids rewrite.
43. **A miss on the dell is not yet a finding.** The stop of decision 22 is ruled by the controller: the smallest
    case is run on the M5's CPU device. The same miss there is a finding for the maintainer. A pass there leaves
    the derivative in the suite at its floor, adds it to the dell's known failures in the report, and the run
    resumes.

**Item 6: what a release promises**

26. **A page, `AI_notes/policies/api_compatibility_policy.md`,** of these statements (the maintainer's promises, ruled
    as written; the page's wording is his to read in the result):
    - **The API** is the public names of `mlxf` with the behaviour the binding contract gives them, the status 0
      or nonzero and the stop status 86 included.
    - **What follows MLX and is not promised:** what the contract states as MLX's at a version; exact
      floating-point results across MLX's versions, devices and builds; the values of a sample for a key across
      MLX's versions; a `.mlxfn` file across MLX's versions; speed.
    - **What is not the API:** every module but `mlxf`, the generated layer, the test library, the toys, the
      benchmarks and the scripts' output.
    - **Numbers, while they are 0.x.y:** y grows with additions and corrections; x grows when a public name is
      removed or changes meaning. Such a change is listed in that release's notes under the heading "Removed or
      changed", with what to write instead. No waiting period is promised while the number starts with 0.
    - **Files:** `.npy`, safetensors and GGUF files a release wrote are read by the later ones.
    - **The pair:** each release names the MLX and mlx-c it was tested against; another pair is not covered.
27. **Rule `apicompat`.** `scripts/list_public_api.py --freeze` writes the public names to
    `scripts/public_api_released.txt`; the maintainer runs it when he tags, and the file is absent until the first
    tag. Every name of that file the public block no longer has must stand under "Removed or changed" in
    `doc/release_notes/<project version>.md`. The rule's self-test plants a frozen name the block lacks.
29. **Three questions for the MLX team are recorded** in `AI_notes/notes/planned/apple_questions.md`, open, under the
    next numbers: whether a `.mlxfn` file of one version is read by the later ones; whether mlx-c can report its
    own version; whether a key derived from a key and an integer (JAX's `fold_in`) can be made from MLX's
    generator. Recording is not sending.
44. **Two sentences of the page wait for the M5:** that a library run on another MLX than it was built against
    stops, and that the golden set holds the promise on files. Each is added by the phase of `mlxf_safeguards.md`
    that makes it true. Decision 28 (the sentence of contract section 13) stays there too: no file of the
    contract is edited here.

**Item 2: the next pair, tested before it is the pin**

30. **A second workflow, `.github/workflows/upstream.yml`,** weekly (Monday 05:00 UTC, *chosen*) and on a manual
    dispatch, never on a push or a pull request. Two jobs, macOS arm64 and Linux x86-64, Debug, the newer compiler
    of `ci.yml`'s matrix, CPU-only, no cache. Each clones mlx-c's default branch, reads the MLX tag its
    `CMakeLists.txt` names, clones MLX at it, and runs the job script of its system with `mlx_ref=` and
    `mlxc_ref=`. Where that pair is the pinned one the job says so in its summary and ends.
45. **The job scripts are `ci.yml`'s:** `scripts/ci_cpu_job.sh` on macOS and `scripts/ci_linux_job.sh` on Linux
    (the first draft of decision 30 named the former for both, an error). Both gain the pass-through of
    `mlx_ref=` and `mlxc_ref=` to `scripts/build_mlx_deps.sh`.
31. **A failure opens one issue or comments on it,** with `gh` and the workflow's own token (`permissions:
    contents: read, issues: write`), under the fixed title "Upstream MLX: the fast gate fails": the two commits,
    the stage, the failed entries and assertions as `scripts/ci_annotate.sh` words them. No action of a third
    party.
32. **What the run shows and what it cannot.** Agents do not push, so the workflow's first run is the
    maintainer's, by dispatch. The run executes the Linux job's script on the dell against the pair upstream has
    that day, in a second scratch prefix, and reports the result: passing, or each failure with whether it is one
    of the dell's known ones, the library's or MLX's change. It is reported, never gated; without a network it is
    reported as not run. The macOS job is not run by anyone before the dispatch. Rule `upstream` holds the file's
    shape: a schedule and a dispatch, no `push` and no `pull_request`, the two job scripts, no version tag written
    in it (one planted `push:`).

**Defaults taken without a question:** the names of the rules, of the files and of the test-library procedure;
the day and hour of decision 30; the title of decision 31; the job count of decision 41.

## 4. Not in this plan

- The other five items of `mlxf_safeguards.md` (the version check, the golden files, `mlx_clamp_indices`, the
  differences rows, the additions for users) and its decisions 28, 35 and 36.
- Any edit of the library's own code, of the contract, of `ci.yml`, of `mlxf_test_utils.f90`, of the quickstart or
  of the README.
- A public derivative checker; a check on a GPU.
- Any tag, any freeze of the public names, any push, any dispatch of a workflow: the maintainer's.
- A move of the pin, whatever the upstream run reports; a repair of the dell's known failures.
- The maintainer's SIMPLE checkout and data on the dell: not read, not used.
- The roadmap, the notes' index and the history: their text goes into the report, and enters with the commit.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the dell's base list (decision 39); the static gate there; decision 19's reverse floor confirmed |
| 1 | tests-only | the 20 derivatives at their floors; the two plants; the dell's list unchanged |
| 2 | documents; a rule; one script | rule `apicompat` with its plant; `--freeze` to a scratch path |
| 3 | CI and two scripts | rule `upstream` with its plant; the job scripts without the new arguments give Phase 0's result |
| 4 | documents | the static gate; the report |

Every phase that changes code ends with `scripts/ci_linux_job.sh` in Debug and Release (warnings are errors
there) giving Phase 0's list and nothing else, `scripts/check_tree.sh` passing, and `scripts/restyle_fortran.py`
and `scripts/format_use_blocks.py` run on every Fortran file touched.

## 6. Acceptance

1. **Item 5.** The 20 derivatives of decision 21 meet their floors in each mode MLX has, in Debug and Release.
   The three functions `unit_transforms` already holds to closed forms meet them too. The comparison's own tester
   refuses a custom vjp rule that is not the derivative in the reverse comparison, and a custom jvp rule that is
   not in the forward one.
2. **Item 6.** The page exists with the six statements of decision 26. `scripts/list_public_api.py --freeze`
   writes 317 names to a scratch path, and the tree holds no `scripts/public_api_released.txt`. The three
   questions are in the Apple file. `AI_notes/policies/README.md` lists the page.
3. **Item 2.** `ci.yml` differs from the base in nothing. Both job scripts refuse an unknown argument as before,
   and with `mlx_ref=` and `mlxc_ref=` of the pinned pair give Phase 0's result. The run against upstream's pair
   is in the report with its outcome.

**Planted violations,** each shown to fail its named check and removed: the two rules that are not derivatives
(acceptance 1); a frozen name the public block lacks (`apicompat`); a `push:` trigger in `upstream.yml`
(`upstream`).

**Reported, not gated:** the upstream run; the modes MLX lacks (decision 22); the dell's base list; the load at
every phase. **Reserved for the maintainer:** the page's wording; the first dispatch of the upstream workflow;
the tag and the freeze; the rebuild of the result on the M5, which is the controller's when the M5 is not timing.

## 7. Common rules and stop conditions

- No file outside the table. No tolerance, bound, seed, fixture or count changed to pass; a failing gate is a
  diagnosis task. Git is read-only: nothing is committed or pushed, and no workflow is dispatched.
- A new rule comes with its check in `scripts/check_rules.py` and its planted violation, in the same phase.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.

**Stops** (a report of what was found, its smallest case, the options and a recommendation):

- the base does not build on the dell, or its failures are others than float-sensitive assertions of
  `unit_kernels`;
- the static gate cannot be run on the dell with Python 3.12;
- a failure that is not in Phase 0's list appears;
- a derivative through a wrapper misses its floor (decisions 22 and 43), or decision 19's reverse floor is not
  confirmed;
- a public name, an edit of the library's own code or a change to `scripts/build_mlx_deps.sh` would be needed;
- a `simple_` process of the maintainer's holds more than half the cores for longer than ten minutes while the
  run builds (it waits, then stops if that lasts an hour).

No ruling may waive: zero warnings in both builds, the unchanged statuses and messages, the dell's list as the
gate, the untouched `ci.yml`.

## 8. Phases

### Phase 0: the base on the dell

Put Python 3.12 first on `PATH`; build the CPU-only MLX at the pinned pair into a scratch prefix and name it by
`MLXC_ROOT`; run `scripts/ci_linux_job.sh Debug gfortran --jobs 12` and `Release`, and `scripts/check_tree.sh`.
Write into Progress: the hash, `git status --short`, the load, the public name count, every failed entry and
assertion of both builds (decision 39), the operations MLX computes in float32 on the CPU (decision 20), and the
reverse identity on the three existing functions (decision 19).

Exit: both builds end with the recorded list; the static gate passes; the reverse floor is confirmed.

### Phase 1: derivatives through the wrappers

Decisions 19 to 23, 42 and 43: `mlxf_test_grad.f90`, its tester, the 20 derivatives in `unit_transforms`.

Exit: acceptance 1 with its two plants; the modes MLX lacks are in Progress.

### Phase 2: the compatibility page

Decisions 26, 27, 29 and 44: the page, rule `apicompat` and `--freeze`, the three questions, the policies' README.

Exit: acceptance 2 with its plant.

### Phase 3: the upstream job

Decisions 30 to 32 and 45: the workflow, the pass-through in both job scripts, rule `upstream`, the run against
upstream's pair in a second scratch prefix.

Exit: acceptance 3 with its plant; the upstream run's outcome, or "not run" with the reason, is in Progress.

### Phase 4: the report

Regenerate `AI_notes/specification/code_base_map.md`. Write `AI_notes/notes/completed/mlxf_safeguards_cpu_report.md` in
the how-to's order, with the dell's base list, the text for the roadmap's row and the history's entry, what the
M5 must rebuild at the read, and a commit message.

Exit: every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_safeguards_cpu.md` | Progress | each |
| `src/test/framework/mlxf_test_grad.f90`, `mlxf_test_grad_tester.f90` | the comparison of derivatives (new) | 1 |
| `src/test/framework/mlxf_test_registry.f90` | the rows of the new suites | 1 |
| `src/test/framework/mlxf_test_defs.f90` | the comparison's steps, floors, seeds and modes (tunables live in the test defs module) | 1 |
| `src/core/transforms/mlxf_transforms_tester.f90` | the 20 derivatives | 1 |
| `AI_notes/policies/api_compatibility_policy.md`, `AI_notes/policies/README.md` | the page (new) and its line | 2 |
| `scripts/list_public_api.py` | `--freeze` | 2 |
| `scripts/check_rules.py` | rules `apicompat` and `upstream` | 2, 3 |
| `AI_notes/notes/planned/apple_questions.md` | three questions | 2 |
| `.github/workflows/upstream.yml` | the scheduled workflow (new) | 3 |
| `scripts/ci_cpu_job.sh`, `scripts/ci_linux_job.sh` | `mlx_ref=`, `mlxc_ref=` passed on | 3 |
| `AI_notes/specification/code_base_map.md` | regenerated (the static gate holds it current) | 1, 4 |
| `AI_notes/notes/completed/mlxf_safeguards_cpu_report.md` | the report (new) | 4 |

## Progress

(one entry per phase, written by the run)

### Phase 0: the base on the dell (2026-12-01, 00:01 to 00:14 EST)

**Machine and base.** dell (Oracle Linux 8.10, 24 cores, 62 GB, no GPU), unattended run `mlxf_safeguards_cpu`.
Base `652ca034856e602d7b2aa9a6363fc8fc8347c843` (*exact*); `git status --short` empty at the start and at the end
(*exact*). Load (`uptime`, *measured*): 0.06 at the start, 0.14 at the end; no `simple_` process at any check. No
ruling in `spec/rulings.md`. Evidence: under `/home/elmlundho/agent_runs/mlxf_safeguards_cpu/scratch/keep/phase0/`
(below `keep/phase0/`), the tools under `keep/tools/`.

**Tools.** GNU Fortran, gcc and g++ 15.2.1 20260123 (gcc-toolset-15), CMake 3.26.5, OpenBLAS 0.3.15-6.el8, glibc
2.28, pkg-config (pkgconf) 1.4.2, `OPENBLAS_CORETYPE=Haswell` from the login environment. **Python 3.12 first on
`PATH`:** `keep/tools/python3` is a link to `/usr/bin/python3.12` (3.12.15), put first on `PATH` in every command
that ran a script of the repository or CMake. `keep/tools/run_ci_job.sh` runs the job with that `PATH`,
`MLXC_ROOT=scratch/mlx-pinned`, `CMAKE_INCLUDE_PATH=/usr/include/openblas`, `TMPDIR=scratch/tmp` and
`ci_linux_job.sh <type> gfortran --jobs 12 mlx=<archive> mlxc=<archive>`; the CTest entries take the checkout's
`.deps/tmp` as `TMPDIR` themselves (`test/CMakeLists.txt`).

**The pinned pair** came as GitHub's archives of the tags, not as clones (a deviation, below):
`keep/src_pinned/mlx-0.32.4.tar.gz` (commit `36969c094354086e15d2a327a9c50feb20b9cf11`) and `mlx-c-0.8.0.tar.gz`
(`a26f2d584a14ec619ae8db9a09be03becd47598a`), the commits read from the archives' headers and equal to the dell's
own record of 2026-11-29 (`~/src/mlx-fortran/.deps/install-cpu/mlxf_deps.txt`, read only). The Debug job built the
prefix `scratch/mlx-pinned` with `build_mlx_deps.sh --cpu-only` in about 97 s (*measured*, 12 jobs); its
`mlxf_deps.txt` names both commits, Metal OFF, recipe 1.

**Exit 1: both builds end with the recorded list.** `ci_linux_job.sh Debug`: exit 1, 154 s with the prefix
(*measured*; load 0.08 to 2.21), `keep/phase0/ci_linux_job_debug.log`. `Release`: exit 1, 51 s (*measured*; load
1.87 to 2.52), `ci_linux_job_release.log`. Both: configure and build with `MLXF_WERROR=ON` and zero warnings
(`build_<type>.log`); the fast gate's static gate passes and 12 of its 13 entries pass; `unit_kernels` fails;
7,559 assertions evaluated and 2 failed in each build, the same counts entry by entry (`entries_counts.txt`) and
in all 65 suites (`suites_<type>.txt`); `object_contracts` 33 guard members; five GPU-only skips and no no-device
skip; fast gate real time 36.2 s and 16.0 s against the budget of 60 s (*measured*). The job stops at the failed
gate (`ci_cpu_job.sh` installs only after a passing gate, and `ci_linux_job.sh` ends when it fails), so on the
dell it never reaches the install, `check_install.sh`, `check_embed.sh` or `check_toy_offstate.sh`.

**The dell's base list** (decision 39; every later exit is compared with it line by line):

| Build | Entry | Suite | Assertion | Error | Bound |
| --- | --- | --- | --- | --- | --- |
| Debug | `unit_kernels` | `polarft_cont_device` | `polarft_cont_calc device shift objective within 4.0 times its frozen tolerance` (seed 1) | 3.826038435e-7 | 3.124e-7 |
| Debug | `unit_kernels` | `polarft_cont_device` | the same (seed 2) | 3.493724055e-7 | 3.124e-7 |
| Release | `unit_kernels` | `polarft_cont_device` | the same (seed 1) | 3.826038435e-7 | 3.124e-7 |
| Release | `unit_kernels` | `polarft_cont_device` | the same (seed 2) | 3.493724055e-7 | 3.124e-7 |

The errors are the log's (*measured*), the same to the last printed digit in both builds; the bound is
`POLAR_CONT_DEV_FACTOR` times `POLAR_CONT_DEV_TERM_ERR(1, shift)`, 4 x 7.81e-8 (*derived* from
`mlxf_test_defs.f90`). The suite's summary line is `FAIL: polarft_cont_device (2 of 67 checks failed)`. A
float-sensitive assertion of `unit_kernels`, as the plan expects of the dell. **Deterministic:** `unit_kernels`
run three more times in each tree gave the same two assertions with the same numbers, 6 of 6
(`repeat_kernels.log`). At an older commit on 2026-11-29 the dell failed other assertions of `unit_kernels`
(`cartft_calc`, `cartft_pose_opt`, `reconstructor_pcg`, read in `~/mlxf_ci_repro/logs/`, read only); they pass at
this base.

**Beyond the job, recorded for comparison** (`keep/tools/run_after_gate.sh`, `after_gate_summary.txt`): the
install of both trees passes; `check_embed.sh` passes; `check_toy_offstate.sh` passes without `--exec` and with the
Release `mlxf_test_exec`; `check_install.sh` fails in both trees at its last step, the pkg-config metadata check,
after every earlier step passed (`check_install_<type>.log`). The cause is the dell's pkg-config: pkgconf 1.4.2
prints a path that holds a space without escaping it (shown on a two-line `.pc` file in scratch), and the check's
prefix holds spaces on purpose, so `shlex.split` cuts the include path. That is the system's tool, not the
library, and the job never reaches it here; a later run of `check_install.sh` on the dell is expected to fail at
the same step and nowhere else.

**Exit 2: the static gate passes.** `scripts/check_tree.sh` with Python 3.12 first and `MLXC_ROOT` set: passed in
15 s (*measured*, load 0.90), `check_tree.log`; it also passed inside both jobs' fast gates, and again after this
entry was written (`check_tree_after_progress.log`). Public names: 317
(*exact*, `list_public_api.py`; `--check` passes).

**Exit 3: decision 19's reverse floor is confirmed.** A scratch program (`keep/phase0/reverse_identity/`, built
against each job tree's install), not in the tree: `<c, J t>` with `J t` from `mlx_jvp` against `<J^T c, t>` with
`J^T c` from `mlx_vjp`, on the three functions of `unit_transforms` (the polynomial, `exp(a x)`, the chain of two
`matmul`), on the CPU device, operands, tangents and cotangents drawn from MLX's keyed uniform sampler in [-1, 1)
over 32 keys, the error `|<c,Jt> - <J^T c,t>|` relative to `max(1,` the sums of the magnitudes of the two
products`)`, summed in real64. Largest over the keys (*measured*, identical in Debug and Release,
`reverse_identity_<type>.log`):

| Function | float64 | float32 |
| --- | --- | --- |
| polynomial | 1.62e-16 | 4.46e-8 |
| `exp(a x)` | 1.71e-16 | 2.89e-8 |
| chain | 1.45e-16 | 3.69e-8 |

At most 1.71e-16, below 1e-13: the float64 reverse floor 1e-12 stands, and the float32 values sit far under
decision 20's 1e-4.

**The operations MLX computes in float32 on the CPU** (decision 20; from the binding contract at the base):
section 5, at MLX 0.32.4: `exp`, `sin`, `cos`, `erf`, `mlx_erfinv`, `mlx_sigmoid`, `mlx_logaddexp`,
`mlx_logsumexp`, `mlx_logcumsumexp`, `mlx_softmax`, every FFT, and the fused layers of section 15; section 10: a
convolution (float32 for float64 operands without dilation and, beyond one dimension, with one group; otherwise
the evaluation fails), every FFT (float32 or complex64 for float64 input), and, failing rather than computing, the
gathered and masked products and the Hadamard transform (float32 only). Of the 20 wrappers of decision 21,
`mlx_rfftn` and `mlx_conv1d` are on the list; `mlx_fftshift` is not (a cyclic shift, `cshift`, in the
contract's words).

**For Phase 1, measured here and not decided here: decision 21's `sin` is on that list.** The same program,
float64 on the CPU against gfortran's real64 on 4,096 points of [-3, 3) (*measured*): `sin` 1.47e-7, `cos`
1.41e-7, `exp` 3.30e-7 relative to `max(1, |f|)`, float32's accuracy; `tanh`, `log` (of `|x| + 0.5`) and `sqrt`
(of `|x|`) 0 (bit for bit equal). The forward comparison of decision 19 on the identity wrapper, `sum(w * g(x))`
with 48 elements in float64, `mlx_jvp` against the central difference at `h` = 1e-5, relative to `max(1, sum |w
g'(x) t|)`, largest over 32 keys: `g = sin` 1.39e-3 (the difference, not the product: `mlx_jvp` is within 1.1e-8
of the exact derivative), `g = tanh` 1.12e-11, `g = x**3` 3.78e-11. So `sum(w * sin(op(x)))` cannot meet the
float64 forward floor 1e-7 through any wrapper: a float32 rounding of the sum divided by `2h` is about 1e-3. The
options Phase 1 meets: (a) `tanh` in place of `sin`, which keeps decision 21's purpose (a nonlinear function whose
derivative depends on the value, weights that differ in every element) and decision 19's floors, measured at
1.1e-11 here; (b) `sin` kept and every derivative checked under decision 20 (float32, `h` = 1e-2, floors 1e-3 and
1e-4), four orders weaker for the 18 wrappers that are float64 on the CPU; (c) a stop of section 7 (a fixed
decision the code contradicts), with this case as its smallest. Recommended: (a), recorded as a deviation from
decision 21's wording; it changes no floor.

**Decisions taken under delegation.**
- The tags as GitHub's archives, not clones: the run's fence refuses cloning with git; the archives are what
  `build_mlx_deps.sh` accepts in place of a clone, their commits are checked above, and they stay in
  `keep/src_pinned/` for Phase 3's pass-through run.
- `TMPDIR` under the run's scratch for the jobs and the checks (MLX's kernel cache and the checks' work
  directories stay in the run's directory).
- The checks after the gate (install, `check_install.sh`, `check_embed.sh`, `check_toy_offstate.sh` in both forms)
  run apart from the job, since the job never reaches them on the dell; recorded, not gated.
- `unit_kernels` repeated three times per build, to show that the list is deterministic before later exits are
  compared with it.
- The base's two `mlxf_test_exec` kept for later comparisons (`keep/phase0/base_exec/`, SHA-256 in
  `SHA256SUMS`; the library is linked in, MLX from `scratch/mlx-pinned`).
- The scratch program draws from MLX's keyed sampler (the test library's generator is not installed), and also
  measured the elementary functions and the forward comparisons above, for Phase 1.

**Deviation.** The run's instructions name clones of the two repositories; the fence refuses cloning, as it did
in run `mlxf_linux`, so the archives of the tags stand in for them. Phase 3's upstream run needs mlx-c's default
branch: GitHub's archive of a branch carries its commit in the same header.

**Files changed:** this plan's Progress, nothing else.

**What it means, in short.** The base builds on the dell in both types with no warning and fails exactly two
float-sensitive assertions of `unit_kernels`, the same in Debug and Release and in every repeat: that list is the
gate of every later phase. The static gate runs with Python 3.12. The reverse identity holds to 2e-16 in float64,
so the reverse floor 1e-12 stands. Phase 1 starts with one fact the plan did not foresee: `sin` is float32 on the
CPU, so the float64 forward floor cannot be met with `sin` in the checked form; `tanh` meets it with four orders
to spare.

### Phase 1: derivatives through the wrappers (2026-12-01, 00:15 to 00:44 EST)

dell, base `652ca03`; load 0.15 at the start, 1.94 at the end (*measured*); no `simple_` process at any check.
Stopped at 00:35 (section 7: derivatives missed their floors), resumed at 00:37 under **ruling R1** (the
controller's, `spec/rulings.md`; recorded under decisions 20 and 21). Evidence under
`/home/elmlundho/agent_runs/mlxf_safeguards_cpu/scratch/keep/phase1/` (below `keep/phase1/`). Python 3.12 first
on `PATH` in every run of a repository script and CMake, as in Phase 0.

**Files changed:** `src/test/framework/mlxf_test_grad.f90` (**new**: `check_grad`, `grad_forward_error`,
`grad_reverse_error`), `src/test/framework/mlxf_test_grad_tester.f90` (**new**: sub-suite `test_grad`),
`src/test/framework/mlxf_test_defs.f90` (steps, floors, seeds, `GRAD_MODES`),
`src/test/framework/mlxf_test_registry.f90` (the row), `src/core/transforms/mlxf_transforms_tester.f90` (the 21
checks and the three closed forms),
`AI_notes/specification/code_base_map.md` (regenerated), this plan (the file table's row, ruling R1's two lines, Progress). No script
or workflow changed, so macOS runs the same scripts; the new tests are platform-neutral Fortran and run in the
CPU device's pass of `unit_transforms` on every system.

**Exit: acceptance 1.**
- **The 20 derivatives meet their floors in every mode MLX has, in Debug and in Release**, with the same
  numbers in both builds and in both pairs of job runs (*measured*, `jobs/derivatives_{debug,release}.txt`; floors
  float64 forward 1e-7, reverse 1e-12, float32 forward 1e-3, reverse 1e-4; "reverse" for a wrapper without
  `mlx_jvp` is `<J^T c, t>` against the central difference, at the forward floor):

| Wrapper | Kind | Forward | Reverse |
| --- | --- | --- | --- |
| `mlx_slice` | float64 | 5.57e-12 | 6.63e-17 |
| `mlx_slice_update` | float64 | 4.99e-11 | 2.40e-17 |
| `mlx_take` | float64 | 3.02e-11 | 1.07e-16 |
| `mlx_take_along_dim` | float64 | 2.41e-11 | 7.54e-17 |
| `mlx_gather` | float64 | 1.47e-11 | 6.77e-17 |
| `mlx_scatter_add` | float64 | (no `mlx_jvp`) | 5.05e-12 against the central difference |
| `reshape` | float64 | 3.46e-12 | 3.40e-17 |
| `transpose` | float64 | 4.15e-11 | 0 |
| `mlx_permute` | float64 | 2.95e-11 | 5.73e-17 |
| `matmul` | float64 | 1.16e-10 | 5.32e-17 |
| `mlx_einsum` | float64 | 3.18e-12 | 1.08e-17 |
| `mlx_tensordot` | float64 | 2.89e-10 | 6.05e-17 |
| `mlx_concatenate` | float64 | 1.33e-10 | 1.07e-17 |
| `mlx_stack` | float64 | 1.09e-11 | 8.21e-17 |
| `mlx_split` | float64 | 9.11e-12 | 9.31e-17 |
| `mlx_tril` | float64 | 2.88e-11 | 0 |
| `mlx_diag` of a matrix | float64 | 3.92e-12 | 2.78e-17 |
| `mlx_diag` of a vector | float64 | (no `mlx_jvp`) | 1.86e-11 against the central difference |
| `mlx_rfftn` (`norm=ortho`) | float32 | 1.07e-4 | 1.19e-8 |
| `mlx_fftshift` | float64 | 5.60e-11 | 7.52e-18 |
| `mlx_conv1d` | float32 | (no `mlx_jvp`) | 3.13e-5 against the central difference |

- **The three functions held to closed forms meet them too:** the polynomial (float64) 3.13e-10 and 0, `exp(a x)`
  (float32, as MLX computes `exp`) 1.45e-4 and 2.17e-8, the chain of two `matmul` (float64) 7.71e-11 and 1.07e-17.
- **The comparison's own tester refuses the rules that are not the derivative** (`test_grad`, 24 of 24; the plants'
  errors printed, `jobs/plants_release.txt`): a custom vjp whose product holds the right values in the transposed
  order fails the reverse comparison (2.10e-1 against 1e-12 in float64, 2.10e-1 against 1e-4 in float32, and
  against the central difference too) while the forward comparison passes the function (9.31e-11); a custom jvp
  laid out the same way fails the forward comparison (1.69 against 1e-7 and 1e-3) while the reverse comparison
  against the central difference passes it (1.75e-11, 1.70e-5). The rules scaled by ten times the float64 floor
  are refused too: vjp 4.06e-12 against 1e-12, jvp 1.00e-6 against 1e-7. The true derivative given as either
  rule passes both comparisons. These are the two planted violations of acceptance 1; they stay in the tester as
  assertions that the comparison refuses them.
- **The dell's list unchanged:** `scripts/ci_linux_job.sh` Debug (47 s, load 1.02) and Release (52 s, load 2.15),
  logs `jobs/ci_linux_job_{debug,release}.log`: zero warnings in both; the static gate passes inside both; the
  failures are Phase 0's three lines exactly, numbers included (`jobs/compare_with_phase0.txt`); every entry's
  counts equal Phase 0's but `unit_transforms`, 167 to 236 assertions, all passing; five GPU-only skips, no
  no-device skip; fast gate 28.7 s and 16.3 s against 60 s. Beyond the job (`jobs/after_gate_summary.txt`): as in
  Phase 0, `check_install.sh` fails at its pkg-config step only, `check_embed.sh` and both forms of
  `check_toy_offstate.sh` pass. `scripts/check_tree.sh` passes (`check_tree_r1b.log`); both formatters were run on
  the five Fortran files.

**Modes MLX 0.32.4 lacks** (decision 22; `modes_probe.log`, one process per wrapper and mode): the Jacobian-vector
product of `mlx_scatter_add` and of `mlx_diag` of a vector ("[scatter] JVP not yet implemented") and of
`mlx_conv1d` ("[Primitive::jvp] Not implemented for Convolution."). Every wrapper has its vector-Jacobian product.

**The stop and ruling R1.** As the plan wrote it, `transforms` failed 20 of 164 checks
(`unit_transforms_debug_sin.log`), for two reasons the plan had not foreseen:
- **`sin` is float32 on the CPU** (contract section 5): every float64 forward comparison missed 1e-7 (4.9e-5 to
  9.5e-3), and so did the two reverse comparisons against the central difference (3.8e-4, 1.1e-4), while `<c, J t>`
  against `<J^T c, t>` held to 1.1e-16. **The smallest case** (`smallest_case/`, standalone, `mlxf` only, output
  `smallest_case_dell.log`): MLX's float64 `sin(0.7)` is 0.64421766996383667 against gfortran's
  0.64421768723769102; through `transpose` of a (3, 2) array `mlx_jvp` gives 0.29208036179 and the central
  difference at `h` = 1e-5 gives 0.29099125756 (error 1.09e-3); with `tanh` the error is 1.14e-11.
- **`mlx_rfftn` with the default norm** has squared moduli of order ten, not one as decision 20 assumes: 2.4e-2
  (`sin`) and 6.0e-3 (`tanh`) against 1e-3, falling as `h**2` (`stepsweep_rfftn.log`: 5.1e-2, 6.0e-3, 4.2e-4 at
  `h` = 3e-2, 1e-2, 3e-3), so truncation, not a wrong derivative; with `norm=ortho` 2.8e-6 to 6.7e-5 in the
  smallest case.
- R1 took the two recommendations: `tanh` in place of `sin` (A1) and `mlx_rfftn` with `norm=ortho` (B1), no floor,
  step, seed, weight rule or count changed. The other options were `sin` with every check in float32 (A2, with
  `mlx_rfftn` still missing) and `h` = 1e-3 for `mlx_rfftn` (B2). Before the ruling the same three lines were
  measured in a scratch copy of the tree (`variant_a1b1_unit_transforms_{Debug,Release}.log`), with the numbers
  the tree now gives.

**Decisions taken under delegation.**
- `src/test/framework/mlxf_test_defs.f90` added to this phase's row of the file table before its edit: the steps,
  floors, seeds and modes are tunables, which the house rules place in the test library's defs module.
- Where MLX lacks the forward mode, the reverse product `<J^T c, t>` is held against `<c, the central difference>`
  at the forward floor (`GRAD_MODES%reverse`): decision 19's reverse identity needs `mlx_jvp`, and decision 22
  wants the other mode checked.
- `mlx_diag` is checked as two functions, of a matrix (both modes) and of a vector (reverse only), so that each
  form is checked in every mode it has: 21 checks for the 20 wrappers.
- The measures: forward, per output element, `|J t - d| / max(1, |J t|, |d|)`; reverse, `|<c, J t> - <J^T c, t>|`
  relative to `max(1,` the sums of the magnitudes of the two products`)`, as Phase 0 measured it. Tangents,
  cotangents and weights from the test library's generator (`seeded_uniform`) at fixed seeds
  (`GRAD_TANGENT_SEED`, `GRAD_COTANGENT_SEED`, `GRAD_WEIGHT_SEED`); the inputs' seeds are the tester's own.
- The comparison's tester is the sub-suite `test_grad` of `unit_transforms` (decision 23); it runs on the CPU
  device only, with `x**3` as its function; its plants are the transposed and the scaled rules, and it prints each
  plant's error.
- The prefix of the pinned pair, whose libraries the driver's sweep deleted after Phase 0, was rebuilt by the job
  script into `scratch/keep/mlx-pinned` with `scratch/mlx-pinned` a link to it (same tags and commits, about 96 s);
  R1 confirmed the place.

**What it means, in short.** The test library can now check any function's derivative against central
differences and the two modes against each other, and it refuses a rule laid out in the wrong order or ten times
its floor off. Every one of the 20 wrappers that translate the Fortran view has a correct derivative in each mode MLX
provides, to 3e-10 in float64; MLX has no forward mode for scatters (`mlx_scatter_add`, `mlx_diag` of a vector) and
convolutions, and those are held in reverse against differences. The plan's `sin` was float32 on the CPU and its
default-norm transform was out of the floor's range; ruling R1 fixed both without moving a floor. The dell's list
of failures is unchanged.

### Phase 2: the compatibility page (2026-12-01, 00:45 to 00:53 EST)

dell, base `652ca03`; load 0.57 at the start, 2.83 at the last job's end (*measured*); no `simple_` process.
Evidence under `/home/elmlundho/agent_runs/mlxf_safeguards_cpu/scratch/keep/phase2/` (below `keep/phase2/`).
Python 3.12 first on `PATH` in every run of a repository script and CMake. No ruling applied (R1 is Phase 1's).

**Files changed:** `AI_notes/policies/api_compatibility_policy.md` (**new**), `AI_notes/policies/README.md` (its line),
`scripts/list_public_api.py` (`--freeze`), `scripts/check_rules.py` (rule `apicompat`),
`AI_notes/notes/planned/apple_questions.md` (questions 46 and 47, a sentence under 27), this plan (Progress).

**Exit: acceptance 2.**
- **The page** states the six promises of decision 26 in plain language: the API (the public names of `mlxf` with
  the contract's behaviour, the status and the stop with 86 included); what follows MLX and is not promised (the
  contract's statements of MLX at a version, exact floating-point results across versions, devices and builds, a
  key's sample across versions, a `.mlxfn` file across versions, speed); what is not the API (every other module,
  the generated layer, the test library, the toys, the benchmarks, the scripts' output); the numbers while 0.x.y,
  with "Removed or changed" and no waiting period; the files (`.npy`, safetensors, GGUF read by later releases);
  the pair a release names. A last section says how the promise is kept (the frozen names, rule `apicompat`,
  `check_install.sh`). It carries neither of the two sentences decision 44 leaves to the other plan, no label of
  this run and no citation of a plan.
- **`--freeze` writes 317 names to a scratch path** (*exact*): run in a scratch copy of the tree, it wrote
  `scripts/public_api_released.txt` there, "317 names of 0.1.0", the same names in the same order as
  `list_public_api.py` prints (`keep/phase2/public_api_released_scratch.txt`, `apicompat_plants.log`). The copy was
  then deleted; **the run's tree holds no `scripts/public_api_released.txt`**.
- **The three questions** are in the Apple file, open: 46, whether a `.mlxfn` file of one version is read by the
  later ones (read in MLX 0.32.4: the header's first field is the writer's version, and the import reads it and
  does not use it); 47, whether a key can be derived from a key and an integer as JAX's `fold_in` does (MLX's
  `random.h` and mlx-c's offer `key`, `split` and `bits`, nothing like it); and mlx-c's own version, which question
  27 has asked since 2026-11-25 (below).
- **`AI_notes/policies/README.md`** lists the page.
- **The plant** (`apicompat_plants.log`, in the scratch copy after `--freeze`): with the frozen list equal to the
  public block the rules hold; `mlx_planted_removed` appended to the frozen list, a released name the block lacks,
  **fails rule `apicompat`** (exit 1: "mlx_planted_removed was released and the public block of
  src/core/mlxf.f90 no longer has it: list it under "Removed or changed" in docs/release_notes/0.1.0.md"); listed
  under `## Removed or changed` in that copy's notes, it passes again. The rule's self-test plants
  `mlx_released_then_removed` in memory on every run, beside three public names, and requires exactly one finding,
  and none once notes list it; with the rule broken (`apicompat_findings` made to return nothing) the self-test
  **fails the gate** (exit 1).
- **The job scripts** (section 5): `ci_linux_job.sh` Debug (58 s, load 1.19) and Release (47 s, load 2.31), logs
  `jobs/ci_linux_job_{debug,release}.log`: zero warnings; failures exactly Phase 0's list
  (`jobs/compare_with_phase0.txt`); counts as at Phase 1's end (`unit_transforms` 236, every other entry as Phase
  0); the derivatives' numbers equal Phase 1's; fast gate 36.9 s and 16.0 s. Beyond the job: as in Phase 0,
  `check_install.sh` fails only at its pkg-config step, after its `list_public_api.py --check` passed with the new
  script ("lists the 317 public names"); `check_embed.sh` and both forms of `check_toy_offstate.sh` pass.
  `scripts/check_tree.sh` passes (`check_tree.log`).

**macOS unaffected.** Both scripts are standard-library Python with no platform branch. `--freeze` is a new flag
that no script, gate or workflow runs; printing, `--write` and `--check` are byte for byte what they were. Rule
`apicompat` reads `scripts/public_api_released.txt`, absent on every platform until the first tag, so on macOS as
here it runs only its self-test in memory.

**Decisions taken under delegation.**
- **Question 27 is decision 29's second question:** it has asked mlx-c for a version query since 2026-11-25,
  open. A second item would ask the MLX team the same thing twice, so the new items are 46 and 47, and 27 gains a
  sentence on what the policy covers. The three questions are in the file.
- The new items take the next numbers of this base and a new section (T); the M5's checkout may have used 46 and
  47 meanwhile, in which case the controller renumbers at the merge.
- The frozen file: three comment lines naming the release and the rule, then the names in the module's order;
  `--freeze` rewrites it at each tag, so it holds the last release's names. The version is `CMakeLists.txt`'s
  `project(... VERSION)`, read by both scripts.
- The rule finds the heading at any level ("Removed or changed", any case, a trailing colon allowed), reads to the
  next heading of its level or above, and takes a name as listed where it stands there as a whole word. Its
  self-test runs on every run of `check_rules.py`, so a broken rule fails the static gate itself.
- The page adds a section on how the promise is kept, and says what a program keeps across 0.x.y to 0.x.z.

**What it means, in short.** mlx-fortran now says what a release promises: its public names and their contracted
behaviour, the files it writes, and the pair it was tested against, and not what is MLX's. The names of a release
can be frozen at the tag, and from then on the static gate refuses a released name that disappears without a line
under "Removed or changed". Nothing was frozen or tagged; the two questions that were not yet asked are recorded,
not sent.

### Phase 3: the upstream job (2026-12-01, 00:54 to 01:05 EST)

dell, base `652ca03`; load 1.07 at the start, 2.14 at the last job's end (*measured*); no `simple_` process.
Evidence under `/home/elmlundho/agent_runs/mlxf_safeguards_cpu/scratch/keep/phase3/` (below `keep/phase3/`).
Python 3.12 first on `PATH` in every run of a repository script and CMake. **Ruling R1** applied here for the first
time in its last bullet (prefixes under `scratch/keep`), recorded under decision 40.

**Files changed:** `.github/workflows/upstream.yml` (**new**), `scripts/ci_cpu_job.sh` and `scripts/ci_linux_job.sh`
(`mlx_ref=` and `mlxc_ref=` passed on), `scripts/check_rules.py` (rule `upstream`), this plan (R1 under decision
40, Progress).

**Exit: acceptance 3.**
- **`ci.yml` differs from the base in nothing** (`git diff` of it is empty).
- **Both job scripts refuse an unknown argument as before** (`refusals.log`, each case run with the base scripts
  from `git archive HEAD` and with the new ones): `foo=1`, `--bogus`, an empty `mlx_ref=` or `mlxc_ref=`, `mlx=`,
  `prefix=/x` and a wrong build type give the same exit (2) and the same message; the usage line names the two new
  arguments; `mlx_ref=` and `mlxc_ref=` with a value are now taken.
- **With `mlx_ref=` and `mlxc_ref=` of the pinned pair they give Phase 0's result** (`passthrough/`): the pinned
  pair given through the two arguments into a new prefix, so that the Debug job builds MLX and mlx-c through the
  pass-through (147 s with the build, *measured*, load 0.19 to 2.03; its record names MLX v0.32.4 `36969c0` and
  mlx-c v0.8.0 `a26f2d5`); Release on that prefix (46 s): zero warnings, both builds linked the new prefix, and the
  failures are Phase 0's three lines exactly (`passthrough/compare_with_phase0.txt`). That the arguments reach
  `scripts/build_mlx_deps.sh` is shown by a wrong ref (`passthrough_wrong_ref.log`): `mlx_ref=v0.32.3` through
  `ci_linux_job.sh` and `mlxc_ref=v0.7.0` through `ci_cpu_job.sh` are refused there by name ("is not GitHub's
  archive of mlx v0.32.3"), before anything is built.
- **Without the new arguments they give Phase 0's result** (`jobs/`, the section 5 gate): Debug 52 s, Release 52 s
  (load 1.11, 2.14), zero warnings, failures exactly Phase 0's list, `unit_transforms` 236 and every other entry as
  Phase 0; fast gate 29.9 s and 16.0 s. Beyond the job, as in Phase 0: `check_install.sh` fails only at its
  pkg-config step; `check_embed.sh` and both forms of `check_toy_offstate.sh` pass. `scripts/check_tree.sh` passes
  (`check_tree.log`).
- **The run against upstream's pair: upstream's pair is the pinned one, so nothing was built.** On 2026-12-01 at
  05:56 UTC mlx-c's default branch (`main`, per GitHub's API) was at `a26f2d584a14ec619ae8db9a09be03becd47598a`, the
  commit of the tag v0.8.0, and its `CMakeLists.txt` names MLX `v0.32.4` (GitHub's archive of the branch,
  `keep/src_upstream/mlx-c-main.tar.gz`, the commit read from its header). As the workflow would, the run says so and
  builds no second prefix; there is no failure to sort.
- **The workflow** (decisions 30, 31, 45): weekly (Monday 05:00 UTC) and by dispatch; jobs macOS arm64 with
  gfortran-16 and Linux x86-64 with gfortran-15 (the newer of each of `ci.yml`'s matrices), Debug, CPU-only, no
  cache, three hours at most for the job script (*chosen*). Each clones mlx-c's default branch, reads the MLX tag its
  `CMakeLists.txt` names, clones MLX at it, and compares the pair with `CMakeLists.txt`'s pinned versions (the tag's
  commit in the mlx-c clone); the pinned pair is said in the job's summary and the job ends; another pair runs the
  job script of its system with `mlx_ref=` and `mlxc_ref=` into a prefix of its own (`MLXC_ROOT` under the runner's
  temporary directory). A failed job writes its part of the report (the run, the two commits, and each stage's
  annotation decoded: the stage, the failed entries and assertions as `scripts/ci_annotate.sh` words them), and a
  third job, `report`, joins the parts and opens the issue "Upstream MLX: the fast gate fails" or comments on the
  open one, once a run, with `gh` and the workflow's token (`contents: read`, `issues: write`).
  The values that come from upstream reach the shell through the environment, never through `${{ }}` inside a
  script. Its YAML parses (read with PyYAML of the machine's analysis Python, read only); its `sed` and `awk` pieces
  were run here on mlx-c's `CMakeLists.txt`, on this tree's and on Phase 0's gate log annotated as on a runner
  (`workflow_pieces_test.log`). **It has not run anywhere:** the first run is the maintainer's dispatch, and the
  macOS job is not run by anyone before it.
- **An independent review of the workflow** (a subagent given the files and the decisions) found one defect that
  only a runner would have shown, now fixed: a step without `shell:` runs as `bash -e`, without `pipefail`, so the
  job script piped into `tee` would have passed on a failure and opened no issue (`pipefail_demo.log`: exit 0
  without, 1 with); the two job steps now open with `set -o pipefail`. Two smaller points were fixed too: the two
  jobs no longer open the issue each (a failure in both within seconds could have opened it twice, and a search may
  not yet find an issue opened a minute before), and the job script's limit is on its step, as a job that reaches
  its own limit is cancelled, not failed. Left as is, and in the report: an MLX `GIT_TAG` that is a commit rather
  than a tag would fail the clone (mlx-c has named tags only), which then opens the issue as a stop before the job.
- **Rule `upstream` with its plant** (`upstream_plants.log`, a scratch copy of the tree): the workflow as written
  holds; **a planted `push:` in its `on:` block fails the rule** (exit 1, "it runs on push, which is ci.yml's"), as do
  a `pull_request:`, a missing schedule, a version written into it (`v0.33.0`), the Linux job running another script
  and the file's absence; the rule's self-test plants `push:` into the real file on every run, and with the rule
  weakened to ignore `push` the self-test fails it.

**macOS unaffected.** `ci_cpu_job.sh` takes two more argument forms and passes them on as it passes `mlx=` and
`mlxc=`; with `ci.yml`'s arguments (`mlx=`, `mlxc=`) it hands `build_mlx_deps.sh` the same list as before, and every
other argument is refused with the same message. Its `--help` prints one more line (the new usage line), its usage
message names the two forms, and the new case pattern is plain bash 3.2. `ci_linux_job.sh` runs on Linux only. Rule
`upstream` is standard-library Python reading one file.

**Decisions taken under delegation.**
- The pass-through was proved by a build through it into a third prefix (removed afterwards, its record kept) and by
  two wrong refs, as the pinned prefix, which exists, would have taken the arguments without using them.
- Upstream's pair was read from GitHub's archive of mlx-c's default branch, not from a clone: the run's fence refuses
  cloning with git (as in Phase 0). The pair was the pinned one, so the archive of MLX was not needed.
- The workflow compares the pair with `CMakeLists.txt`'s pinned versions (no tag is written in it, as rule
  `upstream` requires); mlx-c is cloned whole (small) so that the pinned tag's commit can be compared, MLX at depth
  one at its tag; `mlxc_ref=` is the branch's name, and the commits go into the summary and the issue.
- One `report` job opens or comments on the issue from the failed jobs' parts (GitHub's own artifact actions, no
  third party's), listing the open issues rather than searching them.
- `timeout-minutes: 180` on the job script's step, the plan's three hours for a build of upstream, and 200 on the
  job as a backstop.

**What it means, in short.** The repository now has a weekly job that builds the library against the MLX and mlx-c
that upstream has that day and reports a failure as one issue, before that pair becomes the pin; rule `upstream`
holds its shape. Both job scripts take the pair to build through two new arguments and are otherwise unchanged. On
the day of this run upstream's pair was the pinned pair, so there was nothing new to test; the workflow itself has
not run, and its first run is the maintainer's dispatch.

### Phase 4: the report (2026-12-01, 01:09 to 01:16 EST)

dell, base `652ca03`; load 0.41 at the start, 2.22 at the last job's end (*measured*); no `simple_` process.
Evidence under `/home/elmlundho/agent_runs/mlxf_safeguards_cpu/scratch/keep/phase4/`. Python 3.12 first on `PATH`.

**Files changed:** `AI_notes/notes/completed/mlxf_safeguards_cpu_report.md` (**new**), this plan
(Progress). `AI_notes/specification/code_base_map.md` regenerated: identical to Phase 1's (`generate_codeoverview.py --check`).

**Exit: every gate of section 5, and the report.**
- **The dell's list:** `scripts/ci_linux_job.sh` on the final tree, Debug 50 s and Release 50 s (*measured*, load
  1.08 and 2.22; `jobs/`): zero warnings; failures exactly Phase 0's (`jobs/compare_with_phase0.txt`);
  `unit_transforms` 236, every other entry as Phase 0's; the derivatives' numbers equal to Phase 1's and the same in
  both builds. Beyond the job, as in Phase 0.
- **The static gate** passes (`check_tree_final.log`); `ci.yml`, `src/defs` and every non-tester file of `src/core`
  are unchanged; the public block has 317 names; the tree holds no `scripts/public_api_released.txt`.
- **The rules' plants** run as self-tests on every run of `check_rules.py` (`apicompat`, `upstream`), and they held
  in this run's last gate.
- **The report** is written in the how-to's order, with the dell's base list, the text for the roadmap's row, the
  notes' index and the history's entry, what the M5 must rebuild, the skill proposals (not applied) and the commit
  message, which names the five new files.

**Decisions taken under delegation.** The job scripts were run once more on the final tree, for this phase's
evidence; the roadmap's rank of the new row is left to the controller.

**What it means, in short.** The run is complete: the three safeguards are in the working tree, every gate of the
dell holds at the base's own result, and the report says what the M5 must rebuild and what is the maintainer's.

### The M5's rebuild at the read (2026-12-01, the controller's session)

Ruling R1 was confirmed by Hans ("I rule all in favor"). The run's diff was applied to a copy of `36e828d` (K9
Part C committed) and rebuilt on the M5 Ultra, then applied to the checkout:

- Debug and Release from scratch with warnings as errors: no warning. The fast gate 13 of 13 in both.
- `unit_transforms` 377 of 377 in both builds (the M5 adds the GPU's pass to the dell's 236); the 21 derivatives
  run on the CPU device and are within their floors: float64 forward 1.6e-12 to 3.1e-10 against 1e-7, reverse at
  most 2.7e-16 against 1e-12, `mlx_rfftn` 1.4e-4 and `mlx_conv1d` 3.0e-5 in float32 against 1e-3 (*measured*). So
  MLX's `tanh` is float64 on macOS's CPU as on Linux's. `suite=test_grad` 24 of 24 in both.
- `scripts/check_install.sh --require-gpu` on the Release tree: passed, its pkg-config step included.
- `/bin/bash` 3.2.57 on `scripts/ci_cpu_job.sh`: `--help` exits 0, an unknown `key=value` and a missing compiler
  exit 2 with their message; the CPU-only job passed for Debug without `mlx_ref=`/`mlxc_ref=` (it built the pinned
  pair, the prefix being empty) and for Release with `mlx_ref=v0.32.4 mlxc_ref=v0.8.0`.
- `scripts/check_tree.sh` in the checkout with the diff applied: passed.

Not done here: the first dispatch of `upstream.yml`, the page's wording, the tag and the freeze, and sending
Apple questions 46 and 47, which are the maintainer's.
