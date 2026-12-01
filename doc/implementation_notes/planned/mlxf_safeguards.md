# Safeguards taken from the comparison with JAX

Status, 2026-11-30: drafted on the maintainer's word ("Yes, draft it") and **ruled as recommended by him the same
day ("Rule as recommended"); not launched.** One run,
`mlxf_safeguards`, on the M5 Ultra. It is prepared and launched only after the user aids
([`mlxf_user_aids.md`](mlxf_user_aids.md)) are read and committed, which themselves wait for K9 Part C: one project
per machine. Until then this file is the whole of it: no run folder, no row in the roadmap, no entry in the history
(section 4).

Base: the commit that holds the user aids' result and this plan; Phase 0 records its hash. The premises below were
checked at `bcd64a2`. JAX was read at `64c594abe8` (v0.12.2, `~/src/jax`) for ideas only: no line of it is copied,
and nothing here depends on it. Supersedes: nothing. Depends on: the user aids (the public block of 322 names, the
35 guards, `doc/how2s/how2time.md` and its program, the error classes).

## 1. Why

A comparison of mlx-fortran with JAX (2026-11-30, this session) found eight things JAX does for its users and its
own developers that mlx-fortran does not, each checked against the code at `bcd64a2`:

| # | Gap here (*read* in the code) | JAX's form |
| --- | --- | --- |
| 1 | nothing compares the MLX a program runs on with the MLX the library was built against: the configure warns on another mlx-c, the package config refuses one, and the build records mlx-c's version only. This machine's mlx-c is Homebrew's, which an upgrade replaces under an installed library | the import refuses a jaxlib older than the minimum or newer than jax, naming both versions (`jax/_src/lib/__init__.py`) |
| 2 | CI runs on a push and a pull request, at the pinned pair only; the contract holds 30 statements of the form "MLX 0.32.4 ..." that a pin move may undo | a scheduled job runs the tests against the nightly builds of what it depends on and opens or updates an issue on failure (`.github/workflows/upstream-nightly.yml`) |
| 3 | no file the library wrote is kept (`.npy`, safetensors, GGUF, `.mlxfn`): a pin move that no longer reads yesterday's file is found by a user | dated serialized functions with their inputs and expected outputs, run again in every version (`jax/_src/internal_test_util/export_back_compat_test_util.py`) |
| 4 | `mlx_check_indices` evaluates, so the contract forbids it inside a compiled or traced callback; an index outside the array reads outside its buffer and can end the process on the CPU (section 10, row D17) | a gather clamps, and an error is a value of the graph that is raised when the program looks at it (`jax/_src/lax/slicing.py`, `jax/_src/checkify.py`) |
| 5 | `unit_transforms` holds the derivatives of a polynomial, of `exp(a x)` and of a chain of `matmul` to closed forms; no derivative through a wrapper that translates dimensions, indices or positions is tested | `check_grads`: one random direction against a central difference, and the reverse mode against the forward one (`jax/_src/public_test_util.py`) |
| 6 | no page says what a release promises; the notes of 0.1.0 are a draft and no tag exists; section 13 calls a keyed sample deterministic "in every build" and is silent on MLX's versions | `docs/api_compatibility.md`: what is covered, what is not (exact numerics, the values of a key), how a removal is announced |
| 7 | the differences table (D1 to D21) has no row for broadcasting; nothing says what a gradient through `merge` gives | a switch that refuses rank promotion; the FAQ entry on NaN gradients through `where` (`docs/faq.rst`) |
| 8 | the timing page the user aids plan does not name the trace count; `.github/` has no template for a bug | compile logging; a bug template that requires the output of `print_environment_info` |

## 2. Contract

1. **Nothing that exists changes meaning,** with two exceptions that decisions 4 and 6 name: the text of
   `mlxf_build_description()` gains MLX's version, and a process whose MLX is not the build's stops at the
   library's first entry. No other public name, dummy list, status value, message, tolerance, digest or count of
   the base changes.
2. **One public name is added:** `mlx_clamp_indices`. The public block goes from 322 names to 323 (*exact*,
   `scripts/list_public_api.py`; Phase 0 confirms the 322).
3. **Off state.** A program that calls no new name, on the MLX the library was built against, behaves as before,
   bit for bit. The version check costs one call of mlx-c a process.
4. **No evaluation is added anywhere:** `mlx_clamp_indices` builds a graph and nothing else. Operators never
   evaluate on their own (contract section 8).
5. **The library's rules hold:** at most five dummies, a procedure C++ calls never stops, the Fortran view, no
   environment variable read, and settings of scripts as `key=value` arguments.
6. **The tree gains no binary file** (it holds none today).

### What the check found (2026-11-30, at `bcd64a2`)

- `mlxf_enter` (`src/core/runtime/mlxf_device.f90`) installs the error handler and asks for the devices once a
  process; it reads no version. `mlx_runtime_version()` calls mlx-c's `mlx_version`, which returns MLX's version.
  mlx-c 0.8.0's `mlx/c/version.h` declares that one function: mlx-c's own version cannot be read at run time.
- `cmake/mlxf_build_info.inc.in` records four facts (release, build type, compiler, mlx-c's version). MLX's
  `mlx/version.h`, beside mlx-c's headers, defines `MLX_VERSION_MAJOR`, `_MINOR` and `_PATCH` (0, 32, 4 under
  `/opt/homebrew`, where this checkout's build finds mlx-c).
- `.github/workflows/ci.yml` runs on `push`, `pull_request` and `workflow_dispatch`, at `MLX_TAG: v0.32.4` and
  `MLXC_TAG: v0.8.0` (rule `mlxpin`). `scripts/ci_cpu_job.sh` passes `mlx=` and `mlxc=` to
  `scripts/build_mlx_deps.sh`, which also takes `mlx_ref=` and `mlxc_ref=`. mlx-c's `CMakeLists.txt` names the MLX
  it builds against by `GIT_TAG`.
- `src/core/io/mlxf_io.f90` writes and reads `.npy`, safetensors and GGUF; the functions in files are
  `src/core/compile/mlxf_export.f90`. The contract says a `.mlxfn` file records the device of each operation
  (section 14).
  `git ls-files` holds text only.
- `mlx_check_indices` is four specifics of `src/core/ops/mlxf_ops_index.f90`, each of which evaluates. No call
  under `src/test` clamps an index with `mlx_clip` before an index-taking operation.
- `mlx_value_and_grad`, `mlx_vjp`, `mlx_jvp` and the custom rules are called by `mlxf_transforms_tester.f90` and
  the test registry only. `mlx_vjp` and `mlx_jvp` take no `status`. MLX 0.32.4 computes a convolution in float32
  also for float64 operands on the CPU (contract section 10).
- The differences table's evidence is `test/consumer/mlxf_example_differences.f90`, run by
  `scripts/check_install.sh`; `doc/quickstart.md` does not contain the word "broadcast".
- `doc/release_notes/0.1.0.md` is a draft against `45fe59b`; `git tag` lists nothing. `scripts/list_public_api.py`
  prints the public names and has `--write` and `--check`.
- The fast gate has 13 entries (`MLXF_CTEST_BUDGET`). `.github/` holds `workflows/ci.yml` only.

## 3. Decisions and rulings

Numbered, never renumbered. Decision 1 is the maintainer's of 2026-11-30. The others were proposed, each with its
recommendation, and **ruled as recommended by him on 2026-11-30 ("Rule as recommended")**, after five were put to
him by name, since each adds a stop, a public name, a kind of file, a promise or an automatic write outside the
repository: 6 (a process on another MLX stops), 10 (golden files as hexadecimal text), 15 (`mlx_clamp_indices`,
with no call site that needs it today), 26 (what a release promises) and 31 (a job that writes to the issue
tracker). Where a decision names an alternative, the recommended form stands.

**Scope**

1. (Hans, 2026-11-30: "Yes, draft it") The eight items of section 1 are one plan and one run.
2. **Order:** the version check (the library's entry), the golden files, the one public name, the derivative
   checker (tests-only), the documents and their rule, the upstream job last among the code, since its local run
   exercises the whole tree, then the timing additions and the report.
3. **The public addition is the one of contract 2 and no other.** A second name is a stop.

**Item 1: the MLX a program runs on is the MLX the library was built against**

4. **The build records MLX's version,** `BUILD_INFO_MLX`, read at the configure from the three macros of
   `mlx/version.h` in the include directory of the mlx-c found. `mlxf_build_description()` names it after mlx-c's.
5. **The comparison is made once a process,** at the library's first entry: the version `mlx_version` reports
   against `BUILD_INFO_MLX`, as text, equal or not.
6. **On a difference the process stops** (status 86) with `mlxf: <procedure>: built against MLX <b>, running on
   MLX <r>; rebuild mlx-fortran against the MLX in use`. Recommended: the generated layer was made from the
   build's headers and the contract's 30 statements were measured at one version, and after a silent replacement
   neither holds. A build on the checkout's own `.deps` never meets it; a Homebrew upgrade or a changed
   `MLXC_ROOT` does. Alternative: no stop, and `mlxf_runtime_description()` says "(built against <b>)".
7. **mlx-c's own version is not checked,** since mlx-c offers no call for it. The contract says so, and a
   question for the MLX team is recorded (decision 29).
8. **The test.** The comparison is one procedure of two strings in the runtime layer, tested on equal and unequal
   pairs. One guard, `guard_runtime_version`, hands it a version that is not the running one and must stop with
   86 (the groups go from 35 to 36 members). Every other test covers the equal case.

**Item 3: files the library wrote stay readable**

9. **The set,** written once by this library at the pinned pair, in Phase 2, with the CPU as the default device
   (a `.mlxfn` file records its device, and CI has no GPU): four `.npy` files (float32 of shape (2, 3, 4) holding
   1 to 24 in array element order, complex64 of rank 1, int64 of rank 2, booleans of rank 1), one safetensors and
   one GGUF file of two arrays each with the metadata their saves take, and three `.mlxfn` files (one function at
   fixed shapes, the same shapeless, one exporter file of two signatures). Nine files; each at most 16 KiB and
   the set at most 64 KiB (*chosen*).
10. **Kept as text:** `test/golden/mlx-<version>/<name>.hex`, the bytes in hexadecimal, 32 a line. The tester
    writes the bytes to a scratch file and reads it through the public loaders. Recommended: the tree holds no
    binary file, and a run's diff carries text. Alternative: the nine files as they are.
11. **What is expected is written out in the tester,** not computed by the library: the Fortran shape, the dtype
    and every value of each array; for a function its outputs on literal inputs, against a real64 evaluation on
    the host at the floor the export tester already uses for those operations (*read* there in Phase 0).
12. **The writers are held where they repeat.** Phase 0 writes each format twice, in two processes, on both
    devices. A format whose bytes are equal every time also has today's bytes held equal to the golden ones; the
    others are held by the read alone, and the report names which is which.
13. **The generator has a golden value too:** the eight uint32 of `mlx_random_bits([8], key=mlx_random_key(42))`
    and the two keys of that key's split, as literals, exact on both devices. A pin move that changes MLX's
    generator then fails a test instead of changing a simulation.
14. **A pin move adds a directory and removes none:** `mlxf_test_exec golden=<dir>` writes the set, and the
    tester reads every `mlx-<version>` directory present. The test joins `unit_io`; the fast gate keeps 13
    entries.

**Item 4: indices that cannot leave the array, inside a graph**

15. **`call mlx_clamp_indices(indices, extent, clamped, in_range[, size])`.** `clamped` holds the indices limited
    to 1 through `extent - size + 1` (`size` is 1 by default), in their own integer kind; `in_range` is a rank-0
    boolean array, true when no element was changed. It builds a graph and evaluates nothing, so it may be used
    inside a compiled or traced callback, and `in_range` is read whenever the program evaluates (an extra output
    of the function, or `mlx_item` after the result). Index 0 is out of range, as for `mlx_check_indices`.
    A non-integer array, an extent below 1, a size below 1 or above the extent, and an empty or stale handle stop,
    as an operator does. Recommended, against the rule that the API grows only with a demonstrated need, which no
    call site under `src/test` shows today: the contract documents a way to end the process and offers nothing
    against it inside a compiled function. Alternative: the recipe written with `mlx_clip` and two comparisons in
    contract section 10, with its test, and no name.
16. **Both results are `intent(out)`,** so `indices` may not also be passed as `clamped` (as for
    `mlx_random_split`); the contract says so.
17. **No mode on the index operations, no fill form, no list form.** The operations stay unchecked and lazy, and
    there is no global switch (contract section 10). A fill is `merge` with the elementwise comparison, which
    operators already write.
18. **Row D17 and the recipes of section 10** name it as the check for indices computed in a graph.

**Item 5: derivatives through the wrappers**

19. **The test library gains one comparison of derivatives,** for an `mlx_function` at given inputs, in float64
    on the CPU device, in one random direction (tangents and cotangents from fixed keys):
    - forward: `mlx_jvp` against the central difference `(f(x + h t) - f(x - h t)) / (2 h)`, `h` = 1e-5, floor
      1e-7 (*measured* origin: the oracles' checks of K9, 1.1e-10 to 1.8e-9 at that step and floor);
    - reverse: `<c, J t>` from `mlx_jvp` against `<J^T c, t>` from `mlx_vjp`, which needs no difference: floor
      1e-12 (*chosen*; it stands only if Phase 0 measures 1e-13 or less on the three functions `unit_transforms`
      already has, else a stop).
    Both errors are relative to `max(1, the magnitudes)`, the measure of `unit_transforms`.
20. **Operations MLX computes in float32 on the CPU** (Phase 0 lists them from contract section 5 and 10) are
    checked in float32 with `h` = 1e-2: forward floor 1e-3, reverse floor 1e-4 (*chosen*: for values of order
    one the truncation is near 2e-5 and the rounding near 6e-6; a correct derivative that misses is a stop).
21. **The first set, a floor:** the derivative through each of 20 wrappers where the Fortran view is translated
    (`mlx_slice`, `mlx_slice_update`, `mlx_take`, `mlx_take_along_dim`, `mlx_gather`, `mlx_scatter_add`,
    `reshape`, `transpose`, `mlx_permute`, `matmul`, `mlx_einsum`, `mlx_tensordot`, `mlx_concatenate`,
    `mlx_stack`, `mlx_split`, `mlx_tril`, `mlx_diag`, `mlx_rfftn`, `mlx_fftshift`, `mlx_conv1d`) and through a
    `mlx_take` of clamped indices. Each is checked as `sum(w * sin(op(x)))` with weights that differ in every
    element (for a complex result, of its squared modulus), so that a derivative laid out in the wrong order
    shows. Shapes have a different extent in every dimension.
22. **A mode MLX does not have for an operation** is recorded as such and the other mode is checked; the report
    lists them. **A derivative that misses its floor is a finding and a stop:** the binding's translation or
    MLX's rule is wrong, and the smallest case goes into the stop report.
23. **Tests only:** no public name. The suite joins `unit_transforms`.

**Item 7: two things a Fortran programmer does not expect**

24. **Row D22, broadcasting:** `x + y` with shapes (3, 1) and (1, 4) is not conformable in Fortran and is a
    (3, 4) array here, the leading dimensions aligned; a (3) with a (3, 4) likewise. Its evidence is a block of
    `mlxf_example_differences.f90`, as for the other rows. The guidance rows gain "assert the shape you expect".
25. **Gradients through `merge`, measured first.** Phase 0 takes `mlx_value_and_grad` of
    `sum(merge(log(x), 0., x > 0.))` at an `x` holding a zero, on both devices. If that element's gradient is NaN
    (JAX documents it for its `where`), contract section 14 says so with the spelling that avoids it (mask the
    argument: `log(merge(x, 1., x > 0.))`), `unit_transforms` holds both, and the quickstart's guidance rows gain
    one. If it is finite, the measurement is one sentence of section 14 and nothing else.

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
      Alternative: a name stays for one release after it is announced.
    - **Files:** `.npy`, safetensors and GGUF files a release wrote are read by the later ones (the golden set
      holds it).
    - **The pair:** each release names the MLX and mlx-c it was tested against; another pair is not covered, and
      a library run on another MLX than it was built against stops (decision 6).
27. **Rule `apicompat`.** `scripts/list_public_api.py --freeze` writes the public names to
    `scripts/public_api_released.txt`; the maintainer runs it when he tags, and the file is absent until the first
    tag. Every name of that file the public block no longer has must stand under "Removed or changed" in
    `doc/release_notes/<project version>.md`. The rule's self-test plants a frozen name the block lacks.
28. **Contract section 13 gains the sentence the page needs:** a sample is a function of the key, the shape and
    MLX's version; it is the same in every build of the library and on either device for one MLX, and decision
    13's golden value shows a change at a pin move.
29. **Three questions for the MLX team are recorded** in `doc/collaboration/apple_questions.md`, open, under the
    next numbers: whether a `.mlxfn` file of one version is read by the later ones; whether mlx-c can report its
    own version; whether a key derived from a key and an integer (JAX's `fold_in`) can be made from MLX's
    generator. Recording is not sending.

**Item 2: the next pair, tested before it is the pin**

30. **A second workflow, `.github/workflows/upstream.yml`,** weekly (Monday 05:00 UTC, *chosen*) and on a manual
    dispatch, never on a push or a pull request. Two jobs, macOS arm64 and Linux x86-64, Debug, the newer compiler
    of `ci.yml`'s matrix, CPU-only, no cache. Each clones mlx-c's default branch, reads the MLX tag its
    `CMakeLists.txt` names, clones MLX at it, and runs `scripts/ci_cpu_job.sh`, which gains the pass-through of
    `mlx_ref=` and `mlxc_ref=`. Where that pair is the pinned one the job says so in its summary and ends.
    Recommended over MLX's default branch: mlx-c's branch is what the next mlx-c will be and names the MLX it
    builds against, and a pair that does not build together says nothing about this library.
31. **A failure opens one issue or comments on it,** with `gh` and the workflow's own token (`permissions:
    contents: read, issues: write`), under the fixed title "Upstream MLX: the fast gate fails": the two commits,
    the stage, the failed entries and assertions as `scripts/ci_annotate.sh` words them. No action of a third
    party. Recommended. Alternative: the job only fails, and GitHub's mail of a failed scheduled run is the
    notice.
32. **What the run shows and what it cannot.** Agents do not push, so the workflow's first run is the
    maintainer's, by dispatch. The run executes the same script on the M5 against the pair upstream has that day
    and reports the result: passing, or each failure with whether the library or MLX changed. It is reported,
    never gated; without a network it is reported as not run. Rule `upstream` holds the file's shape: a schedule
    and a dispatch, no `push` and no `pull_request`, `scripts/ci_cpu_job.sh` as the job, no version tag written in
    it (one planted `push:`).

**Item 8: two additions for users who report**

33. **The timing page and its program read `f%trace_count()` before and after the timed loop:** a count that
    moved means the loop timed a trace. (The first call apart and the transfers apart are already the user aids'
    decision 23.)
34. **A template for a bug,** `.github/ISSUE_TEMPLATE/bug.md`, asks for the text of `mlxf_build_description()`
    and `mlxf_runtime_description()`, the smallest program and the text of `mlx_last_error()`.

**Recorded, not planned**

35. **A key from a key and an integer** waits for the answer to decision 29's question; `call
    mlx_random_split(key, num, keys)` gives a key a part today.
36. **Three further ideas of the comparison** go into the report's text for the roadmap as candidates, with no
    plan: a check for NaN at an evaluation; tables of accuracy in units in the last place by function and
    device; a test that fails when a suite leaves the default device, the compile mode or a limit changed.

**Defaults taken without a question:** the names of the guard, of the rules, of the files and of the test-library
procedure; the day and hour of decision 30; the bounds of decision 9; the title of decision 31.

## 4. Not in this plan

- A check of mlx-c's version at run time; any softening of the pin (`mlxpin` and the configure's warning stay).
- Modes, fills or checks inside the index operations; a list form of `mlx_clamp_indices`; a global switch.
- A public derivative checker; a derivative check on the GPU in float32 beyond decision 20's operations.
- Any tag, any freeze of the public names, any push, any dispatch of a workflow: the maintainer's.
- A waiting period for removals in code (no attribute, no warning at use); a second page of policy.
- A move of the pin, whatever the upstream run reports.
- Decisions 35 and 36; flags read from the environment; typed keys and a check of their reuse; shapes with
  symbols; a cache of compiled kernels on disk (decision 26 of the user aids).
- The toys' arithmetic, the kernels, the benchmarks' numbers, `build/gen/`, the generator of the C layer, SIMPLE.
- The roadmap, the notes' index and the history: their text goes into the report, and enters with the commit.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts, digests and identity bytes; the inventories; decision 19's reverse floor confirmed |
| 1 | a build fact; one stop at the entry | the guard; every test's result the base's; the description's new text |
| 2 | tests-only; nine text files | every golden file read on both devices; the writers of decision 12; the bounds of decision 9 |
| 3 | new public name | equality with `mlx_clip` and the comparisons written out; use inside a compiled function; no evaluation |
| 4 | tests-only | the 21 derivatives at their floors; the two plants |
| 5 | documents; the example; tests | rows and evidence agree (`docex`); decision 25's measurement |
| 6 | documents; a rule | rule `apicompat` with its plant; the contract's sentence |
| 7 | CI and one script | rule `upstream` with its plant; `ci.yml`'s jobs unchanged; the local run reported |
| 8 | documents; the last gates | rule `docex` on the timing page; the release gates; the report |

Every phase that changes code ends with Debug and Release built from scratch with warnings as errors and no warning,
the fast gate 13 of 13 in both, `scripts/check_tree.sh` passing, and `scripts/restyle_fortran.py` and
`scripts/format_use_blocks.py` run on every Fortran file touched. Every phase's exit compares the toys' digests and
the identity set with Phase 0's. Phase 8 adds `scripts/check_embed.sh`, `scripts/check_toy_offstate.sh --exec`,
`scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. **Item 1.** `mlxf_build_description()` names MLX's version, equal to `mlx_runtime_version()` on this machine.
   The comparison's procedure returns no message for equal versions and decision 6's for three unequal pairs (a
   patch, a minor and a suffix apart). `mlxf_test_exec expect_abort guard_runtime_version` stops with 86 and that
   message. The configure reads the version for Homebrew's prefix and for `.deps/install-cpu`.
2. **Item 3.** `unit_io` reads the nine files of every `mlx-<version>` directory on both devices and holds each
   shape, dtype and value, and each function's outputs at decision 11's floor. The formats Phase 0 found
   repeatable write the golden bytes again. The generator's eleven golden values are exact on both devices. No
   file is binary; the bounds of decision 9 hold.
3. **Item 4.** For the eight integer kinds, ranks 0 to 3, sizes 1 and 3, and indices below, inside and above
   the range, `clamped` equals the indices clipped by the host and `in_range` is the host's verdict, on both
   devices. `mlx_live_count()` and the user aids' counter show that the call evaluates nothing. Inside a compiled
   function a `mlx_take` of clamped indices far outside the array returns the edge elements, and `in_range`,
   returned as an output, is false. The five program errors of decision 15 stop.
4. **Item 5.** The 21 derivatives of decision 21 meet their floors in each mode MLX has. The three functions
   `unit_transforms` already holds to closed forms meet them too.
5. **Item 7.** `mlxf_example_differences` prints `D22: ok` against the installed package on the GPU and on a
   CPU-only MLX. Decision 25's measurement is in Progress, and the contract and the tests say what it found.
6. **Item 6.** The page exists with the six statements as ruled. `scripts/list_public_api.py --freeze` writes
   323 names to a scratch path, and the tree holds no `scripts/public_api_released.txt`. Contract section 13 has
   its sentence; the three questions are in the Apple file.
7. **Item 2.** `ci.yml` differs from the base in nothing. `scripts/ci_cpu_job.sh` with `mlx_ref=` and `mlxc_ref=`
   of the pinned pair gives the base's result. The run against upstream's pair is in the report with its outcome.
8. **Item 8.** The timing program prints the trace count before and after its loop, equal, and the page's block
   is the program's (`docex`). The bug template exists.

**Planted violations,** each shown to fail its named check and removed: the comparison of versions made to return
no message for an unequal pair (acceptance 1, the guard); one byte of a golden file changed, and one expected value
(acceptance 2); a custom vjp rule that is not the derivative, which the reverse comparison must refuse, and a
custom jvp rule that is not, which the forward one must (acceptance 4); a block of the example edited away from row
D22 (`docex`); a frozen name the public block lacks (`apicompat`); a `push:` trigger in `upstream.yml`
(`upstream`).

**Reported, not gated:** the upstream run; decision 12's table of which writers repeat; the modes MLX lacks
(decision 22); the fast gate's seconds before and after. **Reserved for the maintainer:** the read of
`mlx_clamp_indices` in the public block and in the reference; the page's wording; the first dispatch of the
upstream workflow; the tag and the freeze.

## 7. Common rules and stop conditions

- No file outside the table. No tolerance, bound, seed, fixture or count changed to pass; a failing gate is a
  diagnosis task. Git is read-only: nothing is committed or pushed, and no workflow is dispatched.
- A new rule comes with its check in `scripts/check_rules.py` and its planted violation, in the same phase.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.

**Stops** (a report of what was found, its smallest case, the options and a recommendation):

- an existing test's status, message, digest, count or identity byte moves, the text of decision 4 apart;
- a second public name, or a change to an existing dummy list, would be needed;
- MLX's version cannot be read at the configure for a prefix the build supports, or `mlx_version` does not
  return that text on the pinned pair;
- a golden file exceeds decision 9's bounds, or the library cannot read back its own golden bytes on a device;
- a derivative through a wrapper misses its floor (decision 22), or decision 19's reverse floor is not confirmed;
- the upstream job would need a change to `scripts/build_mlx_deps.sh`;
- the base is not the commit that holds the user aids' result, or the M5 holds another open run.

No ruling may waive: zero warnings in both builds, the unchanged statuses and messages, the identity set, the leak
gates, the off-state check of the toys.

## 8. Phases

### Phase 0: the base

Build Debug and Release from scratch, run the common gate and the release gates of Phase 8, record the hash, `git
status --short`, the counts (public names, guards, checks a suite) and the digests. Write into Progress: the text
`mlx_version` returns and the three macros, for each prefix on the machine; the sample values the tests already
freeze, if any; each format written twice in two processes on both devices, with the bytes equal or not
(decision 12); the operations MLX computes in float32 on the CPU (decision 20); the reverse identity on the three
existing functions (decision 19); decision 25's gradient on both devices; whether `scripts/build_mlx_deps.sh`
takes a branch's head as `mlxc_ref=`.

Exit: the gates pass on the base; the seven inventories are in Progress; the reverse floor is confirmed.

### Phase 1: the version check

Decisions 4 to 8: the build fact, the comparison at the entry, the guard, the tests; contract sections 6 and 7 and
page 3 of `doc/algorithms/`.

Exit: acceptance 1 with its plant; every test's result is Phase 0's in both builds.

### Phase 2: the golden files

Decisions 9 to 14: the writer mode of the test executable, the nine files, the tester in `unit_io`; contract
section 17 names the set in one sentence.

Exit: acceptance 2 with its two plants, on both devices.

### Phase 3: `mlx_clamp_indices`

Decisions 15 to 18: the procedure, the re-export, its tests in `unit_ops`, its example for the reference (the user
aids' markers); contract section 10 and row D17.

Exit: acceptance 3; the public block has 323 names.

### Phase 4: derivatives through the wrappers

Decisions 19 to 23 in the test library and `unit_transforms`.

Exit: acceptance 4 with its two plants; the modes MLX lacks are in Progress.

### Phase 5: the two differences

Decisions 24 and 25: row D22 with its evidence, the guidance rows, contract section 14, the tests.

Exit: acceptance 5 with its plant.

### Phase 6: the compatibility page

Decisions 26 to 29: the page, rule `apicompat` and `--freeze`, contract section 13, the three questions; the
policies' README lists the page.

Exit: acceptance 6 with its plant.

### Phase 7: the upstream job

Decisions 30 to 32: the workflow, the pass-through in `scripts/ci_cpu_job.sh`, rule `upstream`, the run against
upstream's pair in a scratch prefix.

Exit: acceptance 7 with its plant; the upstream run's outcome, or "not run" with the reason, is in Progress.

### Phase 8: the additions for users, documents and the report

Decisions 33 and 34. The quickstart and the README name the version check and `mlx_clamp_indices` in a line each;
the release notes, the code map and the reference are current. Run the release gates. Write
`doc/implementation_notes/completed/mlxf_safeguards_report.md` in the how-to's order, with the public block's diff,
the text for the roadmap's row (decision 36's candidates included) and the history's entry, and a commit message.

Exit: acceptance 8; every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_safeguards.md` | Progress | each |
| `cmake/mlxf_build_info.inc.in`, `cmake/Dependencies.cmake` | MLX's version as a build fact | 1 |
| `src/core/runtime/mlxf_device.f90`, `mlxf_version.f90` and their testers | the comparison at the entry; the description | 1 |
| `src/test/framework/mlxf_test_registry.f90` and the guard groups' tester | `guard_runtime_version`; rows for new suites | 1, 2, 4 |
| `test/mlxf_test_exec.f90` | the mode `golden=<dir>` | 2 |
| `test/golden/mlx-0.32.4/*.hex` | the nine golden files (new) | 2 |
| `src/core/io/mlxf_io_tester.f90`, `src/core/compile/mlxf_export_tester.f90`, `src/core/random/mlxf_random_tester.f90` | the golden reads, writes and values | 2 |
| `src/core/ops/mlxf_ops_index.f90`, `mlxf_ops_index_tester.f90` | `mlx_clamp_indices` | 3 |
| `src/core/mlxf.f90`, `test/consumer/mlxf_api_names.f90` | the public block and its list | 3 |
| `src/test/framework/mlxf_test_utils.f90`, `mlxf_test_utils_tester.f90` | the comparison of derivatives | 4 |
| `src/core/transforms/mlxf_transforms_tester.f90` | the 21 derivatives; decision 25's tests | 4, 5 |
| `test/consumer/mlxf_example_differences.f90`, `doc/quickstart.md` | row D22, the guidance rows | 3, 5 |
| `doc/policies/api_compatibility_policy.md`, `doc/policies/README.md` | the page (new) and its line | 6 |
| `scripts/list_public_api.py` | `--freeze` | 6 |
| `scripts/check_rules.py` | rules `apicompat` and `upstream` | 6, 7 |
| `doc/collaboration/apple_questions.md` | three questions | 6 |
| `.github/workflows/upstream.yml` | the scheduled workflow (new) | 7 |
| `scripts/ci_cpu_job.sh` | `mlx_ref=`, `mlxc_ref=` passed on | 7 |
| `doc/how2s/how2time.md`, `test/consumer/mlxf_example_timing.f90` | the trace count | 8 |
| `.github/ISSUE_TEMPLATE/bug.md` | the template (new) | 8 |
| `doc/policies/binding_contract_policy.md` | sections 6, 7, 10, 13, 14 and 17 | 1, 2, 3, 5, 6 |
| `doc/algorithms/03_devices_and_threads.md` | the version check | 1 |
| `doc/api_reference.md`, `doc/code_base_map.md` | regenerated | 1 to 8 |
| `README.md`, `doc/release_notes/0.1.0.md` | a line for each addition | 8 |
| `doc/implementation_notes/completed/mlxf_safeguards_report.md` | the report (new) | 8 |

## Progress

(one entry per phase, written by the run)
