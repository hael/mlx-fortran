# Report of run `mlxf_safeguards_cpu`: derivatives through the wrappers, the API compatibility page, the upstream job

Plan: [`mlxf_safeguards_cpu.md`](../planned/mlxf_safeguards_cpu.md) (it stays in `planned/`; its Progress holds the
detail, phase by phase). Run on the dell (Oracle Linux 8.10, 24 cores, 62 GB, no GPU), 2026-12-01, 00:01 to 01:15
EST, unattended, from base `652ca03` (the plan's commit), in a copy of the checkout; nothing committed. One stop
(Phase 1), ruled by the controller as **R1**. GNU Fortran, gcc and g++ 15.2.1 (gcc-toolset-15), CMake 3.26.5,
Python 3.12 first on `PATH` for every script of the repository; MLX 0.32.4 and mlx-c 0.8.0 built CPU-only on the
dell by the job script. Evidence: `/home/elmlundho/agent_runs/mlxf_safeguards_cpu/scratch/keep/phaseN/` (below,
`keep/phaseN/`); diffs: `/home/elmlundho/agent_runs/mlxf_safeguards_cpu/review/phase_N.diff`.

## What was learned

1. **Every wrapper that translates the Fortran view has a correct derivative in each mode MLX has.** The 20 wrappers
   of decision 21 (21 checks: `mlx_diag` of a matrix and of a vector apart) meet their floors in Debug and Release
   with the same numbers: float64 `mlx_jvp` against the central difference 3.2e-12 to 2.9e-10 (floor 1e-7), `<c, J t>`
   against `<J^T c, t>` at most 1.1e-16 (floor 1e-12); `mlx_rfftn` (float32) 1.1e-4 and 1.2e-8 (floors 1e-3, 1e-4);
   the three functions `unit_transforms` held to closed forms pass the same comparison (`keep/phase1/jobs/`).
2. **MLX 0.32.4 has no forward mode for scatters and convolutions:** `mlx_jvp` stops on `mlx_scatter_add` and on
   `mlx_diag` of a vector ("[scatter] JVP not yet implemented") and on `mlx_conv1d` ("[Primitive::jvp] Not
   implemented for Convolution."). Every wrapper has its reverse mode; these three are held in reverse against
   central differences (5.1e-12, 1.9e-11, 3.1e-5) (`keep/phase1/modes_probe.log`).
3. **A derivative check by differences needs a function the backend computes in the checked precision.** The plan's
   `sum(w * sin(op(x)))` could not meet the float64 forward floor: MLX computes float64 `sin` in float32 on the CPU
   (as the contract says), so the central difference at `h` = 1e-5 erred by 1.5e-4 to 9.5e-3 while the derivatives
   were right (reverse 1e-16). `tanh` is float64 there (bit for bit gfortran's on 4,096 points) and gives 1e-11. The
   same check showed that `mlx_rfftn` with the default norm makes squared moduli of order ten, outside the range
   decision 20's float32 floor was derived for; with `norm=ortho` it holds. Ruling R1 made both changes.
4. **The comparison refuses what it is for:** a custom vjp or jvp with the right values in the transposed order is
   refused by the comparison of its mode (errors 0.21 and 1.69), and so is one ten times its float64 floor off.
5. **The dell's base list is two assertions and stable:** `unit_kernels`, `polarft_cont_device`, "device shift
   objective within 4.0 times its frozen tolerance" on seeds 1 and 2, the same numbers in both builds, in six
   repeats and in every job of every phase (below).
6. **Upstream's pair on 2026-12-01 is the pinned pair:** mlx-c's default branch is at the commit of v0.8.0 and names
   MLX v0.32.4, so the upstream job had nothing new to test and nothing was built.
7. **GitHub runs a step without `shell:` as `bash -e`, without `pipefail`:** the first draft of the workflow piped the
   job script into `tee` and would have passed a failure. An independent review found it before the file left the
   machine; the job steps set `pipefail`.
8. **MLX writes its version into a `.mlxfn` file and does not check it when reading** (`mlx/export.cpp` of 0.32.4):
   Apple question 46. mlx-c's own version was already question 27.
9. **On the dell:** the run's fence refuses cloning with git (GitHub's archives of the tags served); the driver's
   sweep at a phase's end deletes the libraries of a prefix outside `scratch/keep` (rebuilt, and moved there under
   R1); pkgconf 1.4.2 prints paths with spaces unescaped, so `check_install.sh` fails at its pkg-config step there,
   a step the job script never reaches on the dell; the system `python3` (3.6) cannot run the static gate, so the
   machine's stop hook reports it failing on every phase while it passes with 3.12.

## What changed, phase by phase

| Phase | Diff | Files | What |
| --- | --- | --- | --- |
| 0, the base | `review/phase_0.diff` | 1 | Progress only: the dell's base list, the static gate, the public names, the operations MLX computes in float32 on the CPU, the reverse identity measured (at most 1.7e-16, the floor 1e-12 confirmed) |
| 1, derivatives | `review/phase_1.diff` | 7 (2 new) | **new** `src/test/framework/mlxf_test_grad.f90` (the comparison) and `mlxf_test_grad_tester.f90` (sub-suite `test_grad`, 24 checks, the plants); `mlxf_test_defs.f90` (steps, floors, seeds, modes); the registry's row; `src/core/transforms/mlxf_transforms_tester.f90` (the 21 checks, the three closed forms); the code map; a stop and ruling R1 |
| 2, the page | `review/phase_2.diff` | 6 (1 new) | **new** `doc/policies/api_compatibility_policy.md` and its line in `doc/policies/README.md`; `scripts/list_public_api.py --freeze`; rule `apicompat` in `scripts/check_rules.py`; Apple questions 46 and 47, a sentence under 27 |
| 3, upstream | `review/phase_3.diff` | 5 (1 new) | **new** `.github/workflows/upstream.yml`; `mlx_ref=` and `mlxc_ref=` passed on by `scripts/ci_cpu_job.sh` and `scripts/ci_linux_job.sh`; rule `upstream` |
| 4, the report | `review/phase_4.diff` | 2 (1 new) | this report; Progress (the code map regenerated, identical to Phase 1's) |

In all 16 files, 5 of them new; the plan is in every phase. Under `src/core` only the transforms tester changed;
`src/defs`, `build/gen`, `.github/workflows/ci.yml`, the contract, the quickstart and the README are untouched, and
the public block keeps its 317 names.

## Decisions taken under delegation

| Decision | Reason | Where |
| --- | --- | --- |
| GitHub's archives of the tags (and of mlx-c's default branch) in place of clones | the run's fence refuses cloning with git; `build_mlx_deps.sh` takes archives; the commits were read from their headers and checked | Progress, Phases 0 and 3 |
| `TMPDIR` under the run's scratch for the jobs and checks | MLX's kernel cache and the checks' work directories stay in the run | Phase 0 |
| The install, `check_install.sh`, `check_embed.sh` and `check_toy_offstate.sh` run apart from the job, every phase | the job stops at the dell's failed gate and never reaches them | Phases 0 to 4 |
| `unit_kernels` repeated three times per build | to show the base list deterministic before later exits are compared with it | Phase 0 |
| The base's `mlxf_test_exec` kept | for later comparisons | Phase 0 |
| `src/test/framework/mlxf_test_defs.f90` added to the file table (Phase 1) | the comparison's steps, floors, seeds and modes are tunables, which the house rules place there | file table, Phase 1 |
| A missing forward mode: `<J^T c, t>` held against `<c, the central difference>` at the forward floor | decision 19's reverse identity needs `mlx_jvp`; decision 22 wants the other mode checked | Phase 1 |
| `mlx_diag` checked as two functions | its matrix form has both modes, its vector form only the reverse | Phase 1 |
| The measures (forward per element against `max(1, |J t|, |d|)`; reverse against the sums of the products' magnitudes) and the test library's generator at fixed seeds | as Phase 0 measured the identity; rule `ownrandom` | Phase 1 |
| The comparison's tester in `unit_transforms` (`test_grad`), on `x**3`, with transposed and scaled plants whose errors it prints | decision 23; plants where only the rule decides | Phase 1 |
| The pinned prefix under `scratch/keep` with `scratch/mlx-pinned` a link | the driver's sweep had deleted its libraries; R1 confirmed it | Phase 1, decision 40 |
| No duplicate of question 27; new questions 46 and 47 in a new section T | 27 has asked for mlx-c's version since 2026-11-25 | Phase 2 |
| The frozen file's form (three comment lines, the names in the module's order, rewritten at each tag); the version from `project()` | the last release's names; one source of the version | Phase 2 |
| Rule `apicompat` reads the heading at any level and a name as a whole word; its self-test runs on every run | a broken rule fails the static gate itself | Phase 2 |
| The page adds how the promise is kept, and what a program keeps from 0.x.y to 0.x.z | a policy says how it is enforced | Phase 2 |
| The pass-through proved by a build through it into a third prefix and by two wrong refs | the pinned prefix exists, so it would take the arguments without using them | Phase 3 |
| The workflow compares with `CMakeLists.txt`'s pinned versions; mlx-c cloned whole, MLX at depth one; `mlxc_ref=` is the branch's name | no tag written in the file (rule `upstream`) | Phase 3 |
| One `report` job opens or comments on the issue from the failed jobs' parts (GitHub's artifact actions), listing open issues | one issue a run, no race, no search lag (the review) | Phase 3 |
| The three hours on the job script's step, 200 minutes on the job | a timed-out step fails, a timed-out job is cancelled and would report nothing | Phase 3 |
| The job scripts run once more on the final tree | for the evidence of the last phase | Phase 4 |

## Deviations from the plan

- **The stop of Phase 1 and ruling R1.** Decision 21's `sin` and the default norm of `mlx_rfftn` made 20 of the
  suite's checks miss their floors although the derivatives were right (section 7's stop); R1 (the controller's,
  open to the maintainer's review) put `tanh` in the form and `norm=ortho` on `mlx_rfftn`, no floor, step or seed
  changed. The smallest case with its numbers for `sin` stays in Progress (`keep/phase1/smallest_case/`).
- **Clones:** the run's instructions name clones of the two repositories; archives served (above).
- **Decision 29's second question** is question 27, open since 2026-11-25; it was not asked twice.
- **The upstream run had nothing to test:** upstream's pair was the pinned pair, so the job's build-and-report path
  ran nowhere; its pieces (`sed`, `awk`) ran here on real files (`keep/phase3/workflow_pieces_test.log`).
- **The planted violations of acceptance 1 stay** in the comparison's tester as assertions that it refuses them
  (the phase notes' form); the rules' plants are their self-tests, run on every run of `check_rules.py`.
- **No file outside the table** but the one added to it before its edit (`mlxf_test_defs.f90`).

## Evidence against the baseline

**The dell's base list** (Phase 0, decision 39; every later exit was compared with it line by line):

| Build | Entry | Suite | Assertion | Error | Bound |
| --- | --- | --- | --- | --- | --- |
| Debug, Release | `unit_kernels` | `polarft_cont_device` | `polarft_cont_calc device shift objective within 4.0 times its frozen tolerance` (seed 1) | 3.826038435e-7 | 3.124e-7 |
| Debug, Release | `unit_kernels` | `polarft_cont_device` | the same (seed 2) | 3.493724055e-7 | 3.124e-7 |

- **Every phase's exit:** `scripts/ci_linux_job.sh` in Debug and Release with zero warnings and exactly these
  failures (`keep/phase{1,2,3,4}/jobs/compare_with_phase0.txt`, and Phase 3's with the two new arguments,
  `keep/phase3/passthrough/`); every entry's assertion count as Phase 0's (7,559 in all) but `unit_transforms`,
  167 to 236 from Phase 1 on, all passing; five GPU-only skips, no no-device skip; the fast gate took 15 to 37 s
  against its budget of 60 s. The last run, on the final tree: Debug 50 s, Release 50 s (load 1.08 and 2.22), the
  derivatives' numbers equal to Phase 1's and the same in both builds (`keep/phase4/jobs/`).
- **Beyond the job, every phase:** the install passes, `check_embed.sh` and both forms of `check_toy_offstate.sh`
  pass, `check_install.sh` fails at its pkg-config step only (the dell's pkgconf; every earlier step passes, its
  `list_public_api.py --check` included).
- **The static gate** passes after every phase with Python 3.12 (`keep/phaseN/check_tree*.log`).
- **The planted violations,** each failing its named check: the transposed and scaled custom vjp and jvp, refused by
  the comparison of their mode (`test_grad`, `keep/phase1/jobs/`); a frozen name the public block lacks, refused by
  `apicompat` (`keep/phase2/apicompat_plants.log`); a `push:` trigger in `upstream.yml`, refused by `upstream`, with
  five more shapes (`keep/phase3/upstream_plants.log`); a broken `apicompat` and a weakened `upstream` each fail
  their self-test.
- **The pass-through:** the two arguments reach `scripts/build_mlx_deps.sh` (a wrong ref refused there by name,
  `keep/phase3/passthrough_wrong_ref.log`), and unknown arguments are refused exactly as the base scripts refuse them
  (`keep/phase3/refusals.log`).

## Left open for the maintainer

**Reserved, and reported not gated:**
- **The first dispatch of `upstream.yml`.** It has run nowhere; its macOS job has not been run by anyone, and its
  Linux job's script ran here with the pinned pair only. While upstream's pair is the pinned one every run stops at
  its summary, so its build and its issue are first exercised by a real change upstream.
- **The page's wording** (`doc/policies/api_compatibility_policy.md`), **the tag and the freeze** (`--freeze` was
  tried on a scratch copy only; the tree holds no `scripts/public_api_released.txt`).
- **Ruling R1** is open to the maintainer's review.
- **Apple questions 46 and 47**, open, not sent; their numbers may clash with questions the M5's checkout added
  meanwhile.

**What the M5 must rebuild at the read** (the controller's, when the M5 is not timing):
- Debug and Release from scratch with `MLXF_WERROR`, zero warnings; the fast gate 13 of 13; `unit_transforms` 236
  assertions: the 21 derivatives within their floors on the M5's CPU device (MLX's `tanh` in float64 on macOS has not
  been measured; the GPU pass does not run them); `test_grad` 24 of 24.
- `scripts/check_tree.sh`; `scripts/check_install.sh` (its pkg-config step, which fails on the dell only).
- `/bin/bash` 3.2 on `scripts/ci_cpu_job.sh`: `--help`, an unknown argument, and the CPU-only job with and without
  `mlx_ref=` and `mlxc_ref=`.

**Follow-up items, outside this plan:**
- `check_install.sh` on pkgconf before 1.5 (Red Hat 8's) splits a path with spaces; the dell cannot pass that step.
- The machine's stop hook runs the static gate with the system Python 3.6; `scripts/check_tree.sh` takes the
  interpreter as its first argument.
- The driver's sweep reaches an MLX prefix outside `scratch/keep`; a plan that builds one on a run's machine should
  place it there.
- The rest of `mlxf_safeguards.md` (the version check, the golden files, `mlx_clamp_indices` with its derivative,
  decision 44's two sentences of the page, decision 28).
- An MLX `GIT_TAG` that is a commit would fail the workflow's clone (and open the issue); mlx-c has named tags only.

## For the roadmap, the index and the history (the text to paste)

**Roadmap, a row** (the rank is the controller's):

```
| <rank> | **Safeguards that need no GPU** (Hans, 2026-11-30: "Yes, split it", then "Go"): derivatives through 20 wrappers held to central differences, the API compatibility page with rule `apicompat`, the weekly job against upstream MLX with rule `upstream` (delivered in the working tree on the dell, 2026-12-01, by run `mlxf_safeguards_cpu`, one stop ruled R1: [report](../completed/mlxf_safeguards_cpu_report.md); awaits the M5's rebuild and the maintainer's read) | [`mlxf_safeguards_cpu.md`](mlxf_safeguards_cpu.md) | nothing | the 20 derivatives at their floors in each mode MLX has; the page, `--freeze` and rule `apicompat`; `upstream.yml` and rule `upstream`; `ci.yml` unchanged; the dell's list unchanged |
```

**The notes' index, Active work:**

```
| [Safeguards that need no GPU](planned/mlxf_safeguards_cpu.md), [report](completed/mlxf_safeguards_cpu_report.md) | Cut from `mlxf_safeguards.md` on 2026-11-30 and run on the dell on 2026-12-01 (run `mlxf_safeguards_cpu`, one stop ruled R1): the comparison of derivatives `mlxf_test_grad` and the 20 wrappers' derivatives in `unit_transforms`, the API compatibility policy with `--freeze` and rule `apicompat`, the weekly workflow `upstream.yml` with rule `upstream`, Apple questions 46 and 47. Open: the M5's rebuild, the first dispatch of the workflow, the page's wording, the tag and the freeze |
```

**History, `doc/history/2026-12.md`:**

```
## 2026-12-01

- **The safeguards that need no GPU delivered on the dell** (run `mlxf_safeguards_cpu`, Phases 0 to 4, 00:01 to
  01:15, unattended; [report](../implementation_notes/completed/mlxf_safeguards_cpu_report.md); nothing committed).
  - **Built:** `mlxf_test_grad`, a comparison of a function's derivatives in one random direction (mlx_jvp against
    central differences, mlx_vjp against mlx_jvp); the derivatives through the 20 wrappers that translate the
    Fortran view, all within their floors (float64 forward 3e-12 to 3e-10, reverse 1e-16); the API compatibility
    policy, `list_public_api.py --freeze` and rule `apicompat`; the weekly `upstream.yml` against mlx-c's default
    branch and the MLX it names, with rule `upstream`; Apple questions 46 (`.mlxfn` files across versions) and 47
    (`fold_in`).
  - **Ruling R1** (the controller, after the stop of Phase 1): the checked function is `sum(w * tanh(op(x)))`, as
    MLX computes float64 `sin` in float32 on the CPU, and `mlx_rfftn` is checked with `norm=ortho`.
  - **Negative result:** MLX 0.32.4 has no forward mode for scatters (`mlx_scatter_add`, `mlx_diag` of a vector)
    and convolutions.
  - **Found:** upstream's pair that day was the pinned pair; a workflow step that pipes into `tee` needs
    `set -o pipefail` (GitHub's default step shell has none); the dell's base fails two float-sensitive assertions
    of `unit_kernels`, the same in every build and repeat.
```

## Skill proposals (not applied)

- **`mlxf-modern-fortran`, `references/testing.md`:** "A derivative is tested with `check_grad` of
  `mlxf_test_grad`: float64 on the CPU device, a scalar function whose outer operation MLX computes in float64 there
  (`tanh`, `log`, `sqrt`, arithmetic; not `sin`, `cos`, `exp` or an FFT), values of order one; a mode MLX lacks is
  named with `GRAD_MODES`."
- **`mlxf-agent-runs`, section 5:** "arun's sweep at a phase's end deletes every non-text file over 1 MB under
  `scratch` outside a build tree and `scratch/keep`: a prefix the run builds goes under `scratch/keep`"; "the fence
  refuses `git clone`: a plan that clones gets GitHub's archives, which `build_mlx_deps.sh` takes"; "on the dell the
  static gate needs Python 3.7 or newer first on `PATH`".
- **`doc/how2s/how2write_agent_plans.md`, section 3:** "A check by differences names a function the backend computes
  in the precision checked, and values in the range its floor was derived for."
- **The CI skill or the register:** "A workflow step that pipes a command into another sets `pipefail`
  (`shell: bash`, or `set -o pipefail`): GitHub's default step shell does not."

## Commit message

```
Safeguards without a GPU: derivatives through 20 wrappers, the API compatibility policy, the weekly upstream job (run mlxf_safeguards_cpu)

The test library gains mlxf_test_grad: a function's derivatives in one
random direction, mlx_jvp against central differences and mlx_vjp
against mlx_jvp, float64 on the CPU device (float32 for what MLX
computes in float32), with its tester, whose custom rules laid out in
the transposed order or scaled are refused by the comparison of their
mode. unit_transforms checks the derivatives through the 20 wrappers
that translate the Fortran view, as sum(w * tanh(op(x))), in each mode
MLX has (it has no forward mode for scatters and convolutions), and the
three closed-form functions again. doc/policies/api_compatibility_policy.md
says what a release promises; list_public_api.py --freeze records a
release's names and rule apicompat requires a removed one to be listed
under "Removed or changed". .github/workflows/upstream.yml runs weekly
against mlx-c's default branch and the MLX tag it names, through the
new mlx_ref= and mlxc_ref= arguments of ci_cpu_job.sh and
ci_linux_job.sh, and opens one issue on a failure; rule upstream holds
its shape. Apple questions 46 and 47. Ruling R1 (tanh in place of sin,
rfftn with the ortho norm) is recorded in the plan.

On the dell both builds have zero warnings and fail only the two
float-sensitive assertions of unit_kernels the base fails there;
upstream's pair that day was the pinned pair.

New files:
src/test/framework/mlxf_test_grad.f90
src/test/framework/mlxf_test_grad_tester.f90
doc/policies/api_compatibility_policy.md
.github/workflows/upstream.yml
doc/implementation_notes/completed/mlxf_safeguards_cpu_report.md
```
