# Safeguards that need no GPU: derivatives through the wrappers, the compatibility page, the upstream job

Status, 2026-11-30: cut out of [`mlxf_safeguards.md`](mlxf_safeguards.md) on the maintainer's word ("Any of these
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
- `doc/release_notes/0.1.0.md` is a draft against `45fe59b`; `git tag` lists nothing.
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
- K9 Part C has changed 18 files so far; none is in this plan's table but `doc/code_base_map.md`, which is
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
21. **The first set, a floor:** the derivative through each of 20 wrappers where the Fortran view is translated
    (`mlx_slice`, `mlx_slice_update`, `mlx_take`, `mlx_take_along_dim`, `mlx_gather`, `mlx_scatter_add`,
    `reshape`, `transpose`, `mlx_permute`, `matmul`, `mlx_einsum`, `mlx_tensordot`, `mlx_concatenate`,
    `mlx_stack`, `mlx_split`, `mlx_tril`, `mlx_diag`, `mlx_rfftn`, `mlx_fftshift`, `mlx_conv1d`). Each is checked
    as `sum(w * sin(op(x)))` with weights that differ in every element (for a complex result, of its squared
    modulus), so that a derivative laid out in the wrong order shows. Shapes have a different extent in every
    dimension. The derivative through clamped indices stays with `mlx_clamp_indices`, in `mlxf_safeguards.md`.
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

26. **A page, `doc/policies/api_compatibility_policy.md`,** of these statements (the maintainer's promises, ruled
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
29. **Three questions for the MLX team are recorded** in `doc/collaboration/apple_questions.md`, open, under the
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
   questions are in the Apple file. `doc/policies/README.md` lists the page.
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

Regenerate `doc/code_base_map.md`. Write `doc/implementation_notes/completed/mlxf_safeguards_cpu_report.md` in
the how-to's order, with the dell's base list, the text for the roadmap's row and the history's entry, what the
M5 must rebuild at the read, and a commit message.

Exit: every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_safeguards_cpu.md` | Progress | each |
| `src/test/framework/mlxf_test_grad.f90`, `mlxf_test_grad_tester.f90` | the comparison of derivatives (new) | 1 |
| `src/test/framework/mlxf_test_registry.f90` | the rows of the new suites | 1 |
| `src/core/transforms/mlxf_transforms_tester.f90` | the 20 derivatives | 1 |
| `doc/policies/api_compatibility_policy.md`, `doc/policies/README.md` | the page (new) and its line | 2 |
| `scripts/list_public_api.py` | `--freeze` | 2 |
| `scripts/check_rules.py` | rules `apicompat` and `upstream` | 2, 3 |
| `doc/collaboration/apple_questions.md` | three questions | 2 |
| `.github/workflows/upstream.yml` | the scheduled workflow (new) | 3 |
| `scripts/ci_cpu_job.sh`, `scripts/ci_linux_job.sh` | `mlx_ref=`, `mlxc_ref=` passed on | 3 |
| `doc/code_base_map.md` | regenerated (the static gate holds it current) | 1, 4 |
| `doc/implementation_notes/completed/mlxf_safeguards_cpu_report.md` | the report (new) | 4 |

## Progress

(one entry per phase, written by the run)
