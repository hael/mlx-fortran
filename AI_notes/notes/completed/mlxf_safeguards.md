# Safeguards taken from the comparison with JAX

Delivered on the M5 Ultra on 2026-12-02 and committed in `871e045`. The plan moved to `completed/` on 2026-12-04.
The remaining CUDA checks are in decision 27 of the [Blackwell plan](../planned/mlxf_cuda_blackwell.md#10-the-second-visit).

Original plan, 2026-11-30: drafted on the maintainer's word ("Yes, draft it") and **ruled as recommended by him the same
day ("Rule as recommended"); not launched.** On his word of the same day ("Yes, split it") three of its eight items
moved to a plan of their own for the dell, [`mlxf_safeguards_cpu.md`](mlxf_safeguards_cpu.md): the derivatives
through the wrappers, the compatibility page with its rule, and the upstream job. This plan keeps the five that
need a GPU or the user aids. One run, `mlxf_safeguards`, on the M5 Ultra. It is prepared and launched only after the
user aids ([`mlxf_user_aids.md`](mlxf_user_aids.md)) are read and committed, which themselves wait for K9 Part C:
one project per machine. Until then this file is the whole of it: no run folder, no row in the roadmap, no entry in
the history (section 4).
Prepared on 2026-12-02, after the user aids' run (`mlxf_user_aids`, delivered that day): the run folder is written.
The base it will start from differs from the premises below in ways Phase 0 reads again and no decision rests on:
the guard groups have 40 members (not 35: the base had 37 before the user aids, which added three), so decision
8's guard makes 41; the base holds rules `errclass` (every `mlxf_report` names a class), `apiex` (an example of
the reference is a marked region of a tester) and the wider `prints`; the catch-up with SIMPLE and the other
site's commits (`3325ce1`, `2b9175f`) changed test code, tolerances and policies, no file of the library. The
file table's rows that said "1 to 4" and "1 to 5" name every phase now: the run's fence reads the numbers it
finds, and would have taken the two ends only. No decision changed.
**Run on the M5 on 2026-12-02** (run `mlxf_safeguards`, 14:50 to 16:33, unattended, base `1cf873b`, every phase
done: Progress below and the [report](mlxf_safeguards_report.md)). A power outage cut Phase 5 at
about 16:02; it was resumed at 16:14 on the maintainer's word and ran its final gates again on fresh trees. The
fence stopped Phase 5 once, on `docs/guides/quickstart.md`, which the table had left out of that phase (ruling F1, the
controller's). Rebuilt by the controller at the read on `1cf873b`, also against a CPU-only MLX; committed in
`871e045` on Hans's word.

Base: the commit that holds the user aids' result, the dell's result and this plan; Phase 0 records its hash. The
premises below were checked at `bcd64a2`. JAX was read at `64c594abe8` (v0.12.2, `~/src/jax`) for ideas only: no
line of it is copied, and nothing here depends on it. Supersedes: nothing. Depends on: the user aids (the public
block of 322 names, the 35 guards, `docs/guides/time.md` and its program, the error classes) and the dell's run
(the comparison of derivatives of `mlxf_test_grad.f90`, the compatibility page).

## 1. Why

A comparison of mlx-fortran with JAX (2026-11-30, this session) found eight things JAX does for its users and its
own developers that mlx-fortran does not, each checked against the code at `bcd64a2`. Items 2, 5 and 6 are the
dell's plan's; they stay in the table for the numbering.

| # | Gap here (*read* in the code) | JAX's form |
| --- | --- | --- |
| 1 | nothing compares the MLX a program runs on with the MLX the library was built against: the configure warns on another mlx-c, the package config refuses one, and the build records mlx-c's version only. This machine's mlx-c is Homebrew's, which an upgrade replaces under an installed library | the import refuses a jaxlib older than the minimum or newer than jax, naming both versions (`jax/_src/lib/__init__.py`) |
| 2 | (the dell's plan) CI runs on a push and a pull request, at the pinned pair only | a scheduled job against the nightly builds of what it depends on |
| 3 | no file the library wrote is kept (`.npy`, safetensors, GGUF, `.mlxfn`): a pin move that no longer reads yesterday's file is found by a user | dated serialized functions with their inputs and expected outputs, run again in every version (`jax/_src/internal_test_util/export_back_compat_test_util.py`) |
| 4 | `mlx_check_indices` evaluates, so the contract forbids it inside a compiled or traced callback; an index outside the array reads outside its buffer and can end the process on the CPU (section 10, row D17) | a gather clamps, and an error is a value of the graph that is raised when the program looks at it (`jax/_src/lax/slicing.py`, `jax/_src/checkify.py`) |
| 5 | (the dell's plan) no derivative through a wrapper that translates dimensions, indices or positions is tested | `check_grads` |
| 6 | (the dell's plan, but for one sentence) no page says what a release promises; section 13 calls a keyed sample deterministic "in every build" and is silent on MLX's versions | `docs/api_compatibility.md` |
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
- `src/core/io/mlxf_io.f90` writes and reads `.npy`, safetensors and GGUF; the functions in files are
  `src/core/compile/mlxf_export.f90`. The contract says a `.mlxfn` file records the device of each operation
  (section 14). `git ls-files` holds text only.
- `mlx_check_indices` is four specifics of `src/core/ops/mlxf_ops_index.f90`, each of which evaluates. No call
  under `src/test` clamps an index with `mlx_clip` before an index-taking operation.
- The differences table's evidence is `test/consumer/mlxf_example_differences.f90`, run by
  `scripts/check_install.sh`; `docs/guides/quickstart.md` does not contain the word "broadcast".
- The fast gate has 13 entries (`MLXF_CTEST_BUDGET`). `.github/` holds `workflows/ci.yml` only.

## 3. Decisions and rulings

Numbered, never renumbered. Decision 1 is the maintainer's of 2026-11-30. The others were proposed, each with its
recommendation, and **ruled as recommended by him on 2026-11-30 ("Rule as recommended")**, after five were put to
him by name, since each adds a stop, a public name, a kind of file, a promise or an automatic write outside the
repository: 6 (a process on another MLX stops), 10 (golden files as hexadecimal text), 15 (`mlx_clamp_indices`,
with no call site that needs it today), 26 (what a release promises) and 31 (a job that writes to the issue
tracker). Where a decision names an alternative, the recommended form stands. **Decisions 19 to 23, 26, 27 and 29
to 32 moved to `mlxf_safeguards_cpu.md` on 2026-11-30 ("Yes, split it"), with their numbers and their ruling;** a
line here says where each went.

**Scope**

1. (Hans, 2026-11-30: "Yes, draft it") The eight items of section 1 are one plan and one run. (Hans, the same
   day: "Yes, split it": items 2, 5 and 6 are the dell's plan's.)
2. **Order:** the version check (the library's entry), the golden files, the one public name, the documents, then
   the additions for users and the report.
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
7. **mlx-c's own version is not checked,** since mlx-c offers no call for it. The contract says so; the question
   for the MLX team is decision 29's, in the dell's plan.
8. **The test.** The comparison is one procedure of two strings in the runtime layer, tested on equal and unequal
   pairs. One guard, `guard_runtime_version`, hands it a version that is not the running one and must stop with
   86 (the groups go from 35 to 36 members). Every other test covers the equal case. The compatibility page gains
   its sentence on the stop (decision 44 of the dell's plan).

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
    entries. The compatibility page's promise on files gains its reference to the set (decision 44 of the dell's
    plan).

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

19 to 23. Moved to `mlxf_safeguards_cpu.md`. What stays here: the derivative through a `mlx_take` of clamped
    indices, held by the dell's comparison at its float64 floors (forward 1e-7, reverse 1e-12, its decision 19),
    in Phase 3.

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

26, 27. Moved to `mlxf_safeguards_cpu.md`.

28. **Contract section 13 gains the sentence the page needs:** a sample is a function of the key, the shape and
    MLX's version; it is the same in every build of the library and on either device for one MLX, and decision
    13's golden value shows a change at a pin move.

29. Moved to `mlxf_safeguards_cpu.md`.

**Item 2: the next pair, tested before it is the pin**

30 to 32. Moved to `mlxf_safeguards_cpu.md`.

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

Decisions 37 to 45 are the dell's plan's.

**Defaults taken without a question:** the names of the guard and of the files; the bounds of decision 9.

## 4. Not in this plan

- The derivatives through the other 20 wrappers, the compatibility page and rule `apicompat`, the three questions
  for the MLX team and the upstream job: `mlxf_safeguards_cpu.md`.
- A check of mlx-c's version at run time; any softening of the pin (`mlxpin` and the configure's warning stay).
- Modes, fills or checks inside the index operations; a list form of `mlx_clamp_indices`; a global switch.
- Any tag, any freeze of the public names, any push: the maintainer's.
- Decisions 35 and 36; flags read from the environment; typed keys and a check of their reuse; shapes with
  symbols; a cache of compiled kernels on disk (decision 26 of the user aids).
- The toys' arithmetic, the kernels, the benchmarks' numbers, `build/gen/`, the generator of the C layer, SIMPLE.
- The roadmap, the notes' index and the history: their text goes into the report, and enters with the commit.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts, digests and identity bytes; the inventories |
| 1 | a build fact; one stop at the entry | the guard; every test's result the base's; the description's new text |
| 2 | tests-only; nine text files | every golden file read on both devices; the writers of decision 12; the bounds of decision 9 |
| 3 | new public name | equality with `mlx_clip` and the comparisons written out; use inside a compiled function; no evaluation |
| 4 | documents; the example; tests | rows and evidence agree (`docex`); decision 25's measurement; the contract's sentence |
| 5 | documents; the last gates | rule `docex` on the timing page; the release gates; the report |

Every phase that changes code ends with Debug and Release built from scratch with warnings as errors and no warning,
the fast gate 13 of 13 in both, `scripts/check_tree.sh` passing, and `scripts/restyle_fortran.py` and
`scripts/format_use_blocks.py` run on every Fortran file touched. Every phase's exit compares the toys' digests and
the identity set with Phase 0's. Phase 5 adds `scripts/check_embed.sh`, `scripts/check_toy_offstate.sh --exec`,
`scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. **Item 1.** `mlxf_build_description()` names MLX's version, equal to `mlx_runtime_version()` on this machine.
   The comparison's procedure returns no message for equal versions and decision 6's for three unequal pairs (a
   patch, a minor and a suffix apart). `mlxf_test_exec expect_abort guard_runtime_version` stops with 86 and that
   message. The configure reads the version for Homebrew's prefix and for `.deps/install-cpu`. The compatibility
   page says a library run on another MLX stops.
2. **Item 3.** `unit_io` reads the nine files of every `mlx-<version>` directory on both devices and holds each
   shape, dtype and value, and each function's outputs at decision 11's floor. The formats Phase 0 found
   repeatable write the golden bytes again. The generator's eleven golden values are exact on both devices. No
   file is binary; the bounds of decision 9 hold. The compatibility page names the set under its promise on files.
3. **Item 4.** For the eight integer kinds, ranks 0 to 3, sizes 1 and 3, and indices below, inside and above
   the range, `clamped` equals the indices clipped by the host and `in_range` is the host's verdict, on both
   devices. `mlx_live_count()` and the user aids' counter show that the call evaluates nothing. Inside a compiled
   function a `mlx_take` of clamped indices far outside the array returns the edge elements, and `in_range`,
   returned as an output, is false. The five program errors of decision 15 stop. The derivative through a
   `mlx_take` of clamped indices meets the dell's floors in both modes.
4. **Item 7.** `mlxf_example_differences` prints `D22: ok` against the installed package on the GPU and on a
   CPU-only MLX. Decision 25's measurement is in Progress, and the contract and the tests say what it found.
5. **Item 6.** Contract section 13 has decision 28's sentence.
6. **Item 8.** The timing program prints the trace count before and after its loop, equal, and the page's block
   is the program's (`docex`). The bug template exists.

**Planted violations,** each shown to fail its named check and removed: the comparison of versions made to return
no message for an unequal pair (acceptance 1, the guard); one byte of a golden file changed, and one expected value
(acceptance 2); the clamp left out of the take inside the compiled function, which must then fail the edge
elements (acceptance 3); a block of the example edited away from row D22 (`docex`).

**Reported, not gated:** decision 12's table of which writers repeat; the fast gate's seconds before and after.
**Reserved for the maintainer:** the read of `mlx_clamp_indices` in the public block and in the reference; the two
sentences added to the compatibility page.

## 7. Common rules and stop conditions

- No file outside the table. No tolerance, bound, seed, fixture or count changed to pass; a failing gate is a
  diagnosis task. Git is read-only: nothing is committed or pushed.
- A new rule comes with its check in `scripts/check_rules.py` and its planted violation, in the same phase.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.

**Stops** (a report of what was found, its smallest case, the options and a recommendation):

- an existing test's status, message, digest, count or identity byte moves, the text of decision 4 apart;
- a second public name, or a change to an existing dummy list, would be needed;
- MLX's version cannot be read at the configure for a prefix the build supports, or `mlx_version` does not
  return that text on the pinned pair;
- a golden file exceeds decision 9's bounds, or the library cannot read back its own golden bytes on a device;
- the derivative through clamped indices misses the dell's floors;
- the base is not the commit that holds the user aids' result and the dell's, or the M5 holds another open run.

No ruling may waive: zero warnings in both builds, the unchanged statuses and messages, the identity set, the leak
gates, the off-state check of the toys.

## 8. Phases

### Phase 0: the base

Build Debug and Release from scratch, run the common gate and the release gates of Phase 5, record the hash, `git
status --short`, the counts (public names, guards, checks a suite) and the digests. Write into Progress: the text
`mlx_version` returns and the three macros, for each prefix on the machine; the sample values the tests already
freeze, if any; each format written twice in two processes on both devices, with the bytes equal or not
(decision 12); decision 25's gradient on both devices.

Exit: the gates pass on the base; the four inventories are in Progress.

### Phase 1: the version check

Decisions 4 to 8: the build fact, the comparison at the entry, the guard, the tests; contract sections 6 and 7,
page 3 of `docs/algorithms/` and the compatibility page's sentence.

Exit: acceptance 1 with its plant; every test's result is Phase 0's in both builds.

### Phase 2: the golden files

Decisions 9 to 14: the writer mode of the test executable, the nine files, the tester in `unit_io`; contract
section 17 names the set in one sentence, and the compatibility page under its promise on files.

Exit: acceptance 2 with its two plants, on both devices.

### Phase 3: `mlx_clamp_indices`

Decisions 15 to 18: the procedure, the re-export, its tests in `unit_ops`, its example for the reference (the user
aids' markers), the derivative through clamped indices in `unit_transforms`; contract section 10 and row D17.

Exit: acceptance 3 with its plant; the public block has 323 names.

### Phase 4: the two differences and the generator's sentence

Decisions 24, 25 and 28: row D22 with its evidence, the guidance rows, contract sections 13 and 14, the tests.

Exit: acceptances 4 and 5 with the plant of row D22.

### Phase 5: the additions for users, documents and the report

Decisions 33 and 34. The quickstart and the README name the version check and `mlx_clamp_indices` in a line each;
the release notes, the code map and the reference are current. Run the release gates. Write
`AI_notes/notes/completed/mlxf_safeguards_report.md` in the how-to's order, with the public block's diff,
the text for the roadmap's row (decision 36's candidates included) and the history's entry, and a commit message.

Exit: acceptance 6; every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_safeguards.md` | Progress | each |
| `cmake/mlxf_build_info.inc.in`, `cmake/Dependencies.cmake` | MLX's version as a build fact | 1 |
| `src/core/runtime/mlxf_device.f90`, `mlxf_version.f90` and their testers | the comparison at the entry; the description | 1 |
| `src/test/framework/mlxf_test_registry.f90` and the guard groups' tester | `guard_runtime_version`; rows for new suites; the guards of `mlx_clamp_indices` | 1, 2, 3 |
| `AI_notes/policies/api_compatibility_policy.md` | the sentence on the stop; the reference to the golden set | 1, 2 |
| `test/mlxf_test_exec.f90` | the mode `golden=<dir>` | 2 |
| `test/CMakeLists.txt` | the golden root and the `mlx-<version>` directories, given to the test executable | 2 |
| `test/golden/mlx-0.32.4/*.hex` | the nine golden files (new) | 2 |
| `src/core/io/mlxf_io_tester.f90`, `src/core/compile/mlxf_export_tester.f90`, `src/core/random/mlxf_random_tester.f90` | the golden reads, writes and values; the writer's description of a new directory | 2, 5 |
| `test/golden/golden.inf`, `test/golden/mlx-0.32.4/mlx-0.32.4.inf` | the golden directories' descriptions in the code map (new) | 5 |
| `src/core/ops/mlxf_ops_index.f90`, `mlxf_ops_index_tester.f90` | `mlx_clamp_indices` | 3 |
| `src/core/mlxf.f90`, `test/consumer/mlxf_api_names.f90` | the public block and its list | 3 |
| `scripts/check_rules.py` | `mlx_clamp_indices` in the names that keep an example (`EXAMPLE_FLOOR` of rule `apiex`) | 3 |
| `src/core/transforms/mlxf_transforms_tester.f90` | the derivative through clamped indices; decision 25's tests | 3, 4 |
| `test/consumer/mlxf_example_differences.f90`, `docs/guides/quickstart.md` | row D17's pointer; row D22, the guidance rows; in the quickstart (Phase 5), a line on the version check | 3, 4, 5 |
| `test/consumer/mlxf_example_user_safety.f90` | the blocks of the two new guidance rows (broadcasting, the gradient through `merge`) | 4 |
| `docs/guides/time.md`, `test/consumer/mlxf_example_timing.f90` | the trace count | 5 |
| `.github/ISSUE_TEMPLATE/bug.md` | the template (new) | 5 |
| `docs/reference/binding_contract.md` | sections 6, 7, 10, 13, 14 and 17 | 1, 2, 3, 4 |
| `docs/algorithms/03_devices_and_threads.md` | the version check | 1 |
| `docs/reference/api_reference.md`, `AI_notes/specification/code_base_map.md` | regenerated | 1, 2, 3, 4, 5 |
| `README.md`, `docs/release_notes/0.1.0.md` | a line for each addition | 5 |
| `AI_notes/notes/completed/mlxf_safeguards_report.md` | the report (new) | 5 |

## Progress

(one entry per phase, written by the run)

### Phase 0: the base (2026-12-02, 14:50 to 15:06 EST, run `mlxf_safeguards`)

Machine: the M5 Ultra (Apple M5 Ultra, 30 cores, 96 GB, macOS 27.2.1), load 1.8 to 3.7 during the phase (`uptime`
with each step, journal). Toolchain: Homebrew GCC 16.2.0 (`gfortran-16`, selected by the configure), CMake 4.5.1,
Python 3.15.2; MLX 0.32.4 and mlx-c 0.8.0 from Homebrew, FFTW 3.3.11. Base:
`1cf873bdd77f1c7c9cb91b4bf6e0d398b53852c2`, `git status --short` empty: the working tree is the base. Trees
configured by hand under the run's scratch directory (`-DBUILD_TESTS=ON -DFORTLS=OFF -DMLXF_WERROR=ON`), built with
12 jobs. Files changed: this Progress only.
Evidence below is under `/Users/hael/agent_runs/mlxf_safeguards/scratch/keep/base` (`logs/`, `identity/`, `d12/`,
`probes/`, `SHA256SUMS`).

**Gates on the base (exit item 1).**

- Debug and Release from scratch, no warning (*measured*: 0 lines with "warning",
  `logs/base_{Debug,Release}_build.log`). Fast gate 13 of 13 in both: Debug 61.5 s of ctest time (the 60 s budget's
  warning, as expected on this machine), 72.8 s for the script with the static gate; Release 30.4 s, 41.7 s
  (*measured*, `logs/base_{debug,release}_gate1.log`).
- `scripts/check_install.sh --require-gpu` passed (the differences program prints D1 to D21 `ok`, rows 3 and 15
  not being rows), `scripts/check_embed.sh` passed, `scripts/check_toy_offstate.sh --exec <base Release
  mlxf_test_exec>` passed (`logs/base_check_{install,embed,toy_offstate}.log`).
- `scripts/release_gate.sh --allow-dirty` passed, run in a scratch copy of the source tree, since it builds inside
  the tree it is run from: "RELEASE GATE PASSED: 1cf873b ... Debug and Release, on Apple M5 Ultra, 188 s"; its
  Debug gate took 71.7 s and its Release gate 30.6 s (*measured*, `logs/base_release_gate.log`).
- On the CPU-only MLX (`-DMLXC_ROOT=~/src/mlx-fortran/.deps/install-cpu`, `-DMLXF_REQUIRE_GPU=OFF`, Release): built
  and passing, fast gate 13 of 13 in 11.7 s, `check_install.sh` passed with D1 to D21 `ok` and GPU architecture
  "none" (`logs/base_cpu_{build,gate,check_install}.log`). Its link prints one linker warning, `building for
  macOS-27.0, but linking with dylib '@rpath/libmlxc.dylib' which was built for newer version 27.2`: the `.deps`
  library was built on a newer macOS than the one CMake targets; the base's, not this run's, and the Homebrew trees
  have none.

**Identity record.** Each of the fast gate's 13 entries was run twice in each build, each run in an empty working
directory with `MLX_ENABLE_TF32=0` (`identity_run.sh`), and recorded with its exit status and its output, the lines
that vary on the base masked by their form (`identity_mask.py`; `identity/{release,debug}/run{1,2}/identity.txt`,
10,328 lines in Release). The base executables are kept beside them (`mlxf_test_exec.{release,debug}`), with
SHA-256 sums of all of it in `SHA256SUMS` (Release executable `a80979e3...a7e`). All 52 statuses are 0; within each
build the two records are equal. What varies between two runs of the base, and is masked by its form:

| Form | Where | Why masked |
| --- | --- | --- |
| a suite's seconds, `PASS: <suite> (<n> checks, <t> s)` | every area | time; the count is kept |
| a cost with a unit of time or rate (`4.2 ns per operand`) | `unit_core`, others | time |
| the `registry` suite's count | `unit_core` | 35 to 37 on the base (the run's notes); 37 in all four runs here |
| the values of an error line of a GPU row (`error T6 graph gpu dens adjoint ...: <v> (<n> eps32)`), its label kept | `unit_kernels`: T1, T5 and T6 GPU rows | the GPU's sums vary from run to run; the rows' assertions stay in the counts |
| the GPU count `pull gpu: voxels whose bits differ from the graph form's: <a> of 6174` | `unit_kernels` (Debug) | 2986 to 2990 in four runs |
| the frames of a backtrace (`#<n>  0x...`), dropped | `object_contracts`'s children | addresses and depth vary |

The masks are wider than the run's notes named (T1 "exact ties" and T5 "corr oracle planes" only): the T5 seeded
corrected rows and the T6 adjoint rows of the GPU vary as well, as do the backtraces and the Debug count above.
Debug and Release differ from each other in the build type of `mlxf_build_description()` and in the last digits of
host-side errors; each build is judged against its own record. `mlxf_build_description()` is printed once, by the
`version` suite of `unit_core` (`mlx-fortran 0.1.0 (Release, GNU 16.2.0, mlx-c 0.8.0)`); it enters no digest. The
toys' digests (`digest ... <16 hex digits>`, on the host, the CPU and the GPU) are unmasked and equal in every run.
The row `T6 graph gpu dens adjoint` of `unit_kernels` did not fail in any of the eight runs of the phase.

**Counts on this base (*exact*).** Public names 322 (`scripts/list_public_api.py`; the plan's 322). Guard members 40,
all in the one group `object_contracts` (the plan's 35 was counted at `bcd64a2`; its status line already says 40, so
`guard_runtime_version` makes 41). Fast gate entries 13 (`MLXF_CTEST_BUDGET`). Checks a suite (Release, run 1):
`unit_core` 262 (version 7, device 18, memory 8, registry 37, error 21, abi 99, test_utils 29, test_random 10, stream
33); `unit_array` 262; `unit_ops` 3,206 (ops 393, ops_math 879, ops_logic 249, ops_create 205, ops_reduce 914,
ops_sort 72, ops_shape 268, ops_index 226); `unit_linalg` 724 (linalg 32, linalg_mm 62, linalg_products 101,
linalg_matrix 482, conv 47); `unit_fft` 245 (fft 57, fft_nd 141, test_fftw 47); `unit_compile` 67; `unit_transforms`
377 (transforms 257, export 96, test_grad 24); `unit_fast` 153 (fast 95, fast_layers 58); `unit_random` 488;
`unit_io` 1,248 (io 923, print 310, test_bench_io 15); `unit_distributed` 55; `unit_kernels` 7,807 in 30 suites;
`object_contracts` 40 members stopped with the hard-error status.

**The premises of section 2, read again.** They hold on this base, with one difference: `.github/` holds, besides
`workflows/ci.yml`, `workflows/upstream.yml` (the CPU plan's job), `ISSUE_TEMPLATE/performance.md` (the user aids')
and the skills; `ISSUE_TEMPLATE/bug.md` does not exist. `mlxf_enter` reads no version; mlx-c 0.8.0's
`mlx/c/version.h` declares `mlx_version` alone; `cmake/mlxf_build_info.inc.in` records four facts;
`mlx_check_indices` has four specifics and evaluates (`mlx_eval` of its bounds); no call under `src/test` uses
`mlx_clip`; `docs/guides/quickstart.md` has no "broadcast"; `git ls-files` holds no binary file (two empty `.gitkeep` and
the `.claude/skills` link apart). No decision rests on the difference.

**Inventory 1: MLX's version for each prefix (*read*, *measured*).**

| Prefix | `mlx/version.h` (MAJOR, MINOR, PATCH) | `mlx_version` at run time |
| --- | --- | --- |
| `/opt/homebrew` (mlx-c 0.8.0, Metal) | 0, 32, 4 | `0.32.4` on the CPU and the GPU |
| `~/src/mlx-fortran/.deps/install-cpu` (mlx-c 0.8.0, CPU only) | 0, 32, 4 | `0.32.4` |

Both headers sit beside mlx-c's in the include directory the configure reports (`mlx-c headers:`), so decision 4's
read has its input for both prefixes. The probe is `probes/probe_phase0.f90`
(`logs/probe_info_{cpu,gpu,cpuonly}.log`).

**Inventory 2: sample values the tests freeze (*read*).** No test freezes a value drawn by MLX's generator: draws are
compared with draws of the same run (`bits_equal`) or judged by their moments. What is frozen is the key of a seed:
`mlx_random_key(42)` is (0, 42), the key of 2**32 + 5 is (1, 5), the key of -1 is (2**32 - 1, 2**32 - 1) (`test_keys`
of `mlxf_random_tester.f90`). The toys' fixtures use the host's generator (`seeded_uniform`). Decision 13's values,
*measured* here for reference only, to be written in Phase 2 from a run of that phase's own build: the eight uint32 of
`mlx_random_bits([8], key=mlx_random_key(42))` are 2954079971, 2575172198, 1139032965, 1035738655, 3276725750,
1223413151, 173471767, 13772463, and the split of that key gives (2465931498, 3679230171) and (255383827, 267815257),
the same on the CPU, the GPU and the CPU-only MLX.

**Inventory 3: decision 12, which writers repeat (*measured*).** Each format of decision 9 written by the base's
Release library in two processes on each device (four writes a file; `d12/{cpu,gpu}{1,2}`, `logs/d12_write_*.log`):

| File | Bytes | Two processes, one device | CPU against GPU | Held in Phase 2 by |
| --- | --- | --- | --- | --- |
| `.npy` float32 (2, 3, 4), 1 to 24 | 180 | equal | equal | bytes and read |
| `.npy` complex64, rank 1 | 94 | equal | equal | bytes and read |
| `.npy` int64, rank 2 | 126 | equal | equal | bytes and read |
| `.npy` boolean, rank 1 | 74 | equal | equal | bytes and read |
| safetensors, two arrays and two pairs of metadata | 217 | equal | equal | bytes and read |
| GGUF, two arrays | 184 | equal | equal | bytes and read |
| `.mlxfn`, one function at fixed shapes | 639 | 55 bytes differ | differ | the read alone |
| `.mlxfn`, the same shapeless | 976 | 81 bytes differ | differ | the read alone |
| `.mlxfn`, an exporter of two signatures | 1,219 | 112 bytes differ | differ | the read alone |

The function files keep their length but differ between any two processes, also on one device, in 8-byte words
that read as addresses of the writing process; each also records MLX's version (`0.32.4`) in its header. Every
file is far under decision 9's bounds (*measured*: at most 1,219 bytes against 16 KiB; 3,709 bytes for the nine
against 64 KiB). Decision 11's floor for a function's outputs, *read* in `mlxf_export_tester.f90`: bit for bit
(`bits_equal`), on arithmetic that is exact on its fixtures (2 x + 1 and x x).

**Inventory 4: decision 25, the gradient through `merge` (*measured*).** `mlx_value_and_grad` of
`sum(merge(log(x), 0., x > 0.))` at x = (0, 0.5, 2, -1), float32: value 0, gradient (NaN, 2, 0.5, 0) on the CPU, the
GPU and the CPU-only MLX. The element at zero is NaN (the masked-out branch's derivative divides its zero
cotangent by x = 0); the negative element, where that division is finite, gives 0. With the argument masked,
`sum(merge(log(merge(x, 1., x > 0.)), 0., x > 0.))`, the gradient is (0, 2, 0.5, 0) on all three. Decision 25's
first branch applies: Phase 4 writes the contract's sentence with the masked spelling, both forms in
`unit_transforms` and a guidance row (`logs/probe_info_*.log`).

**Decisions taken under delegation.**

- The identity masks are those of the table above, each by its form, wider than the run's notes: without the GPU
  error lines of the T5 and T6 rows, the Debug count of differing voxels and the backtraces, two runs of the base
  differ.
- `scripts/release_gate.sh --allow-dirty` runs in a scratch copy of the source tree (it writes its build directory
  into the tree it is run from); the copy is the base, byte for byte.
- The CPU-only tree is configured with `-DMLXF_REQUIRE_GPU=OFF`, since that MLX has no GPU. A program built against
  its package must be given that prefix's `MLXC_DIR`: otherwise the package's search finds Homebrew's mlx-c, as the
  first probe did.
- The probe's files have the forms of decision 9 with contents of its own choosing; Phase 2 writes the set with its
  own literals, and the table above judges the formats, not those bytes.

**What it means, in short.** The base builds and passes every gate this run will be held to, on the GPU and on the
CPU-only MLX. Two runs of each build give the same record once the GPU's run-to-run noise, times and backtraces
are masked, so any later difference is a change. Both MLX prefixes on this machine are 0.32.4 in their headers and
at run time. The six array formats write the same bytes on every run and device and are held by bytes in Phase 2;
the function files are not and are held by their read alone. The gradient through `merge` at a masked zero is NaN
on every device, so Phase 4 documents and tests it.

### Phase 1: the version check (2026-12-02, 15:06 to 15:18 EST, run `mlxf_safeguards`)

Machine and toolchain as Phase 0; base `1cf873b`; load 1.8 to 4.7 (`uptime`, journal). Files changed:
`cmake/Dependencies.cmake`, `cmake/mlxf_build_info.inc.in`, `src/core/runtime/mlxf_device.f90`,
`src/core/runtime/mlxf_version.f90`, `src/core/runtime/mlxf_version_tester.f90`,
`src/test/framework/mlxf_test_registry.f90`, `docs/reference/binding_contract.md` (sections 6 and 7),
`docs/algorithms/03_devices_and_threads.md`, `AI_notes/policies/api_compatibility_policy.md`, and the regenerated
`docs/reference/api_reference.md` and `AI_notes/specification/code_base_map.md`. Logs under
`/Users/hael/agent_runs/mlxf_safeguards/scratch/keep/base/logs/` (`p1_*`), identity records under
`scratch/keep/p1/identity/`.

What was built. The configure reads `MLX_VERSION_MAJOR`, `_MINOR` and `_PATCH` from the `mlx/version.h` in mlx-c's
include directory into `BUILD_INFO_MLX`, prints `MLX: <version> (<header>)` beside mlx-c's lines, and fails with a
message when the header or a macro is missing. `mlxf_build_description()` ends `..., mlx-c 0.8.0, MLX 0.32.4)`.
In `mlxf_device`, `mlxf_version_mismatch(built, running)` (pure) returns the message of decision 6 or nothing,
`mlxf_require_mlx_version(proc, built)` reads `mlx_version` and stops through `mlxf_fail` (status 86, no class) on a
message, and `mlxf_enter` calls it once a process, after installing the error handler, with `BUILD_INFO_MLX`.
`mlx_runtime_version()` reads the version through the same procedure (`mlxf_mlx_version`). The guard
`guard_runtime_version` of `object_contracts` hands the check MLX 0.0.0 (41 members).

**Exit items (acceptance 1).**

- `mlxf_build_description()` names MLX's version, equal to `mlx_runtime_version()` here: `mlx-fortran 0.1.0
  (Release, GNU 16.2.0, mlx-c 0.8.0, MLX 0.32.4)` and `0.32.4` (*measured*; held by a new assertion of the
  `version` suite, which asserts `', MLX '//mlx_runtime_version()//')'` in the description).
- The comparison returns no message for equal versions and the message for three unequal pairs: 0.32.4 against
  0.32.5 (a patch), 0.33.0 (a minor) and `0.32.4.dev20261120+bd2d1fb4` (a suffix), and for a trailing blank;
  the `version` suite goes from 7 to 13 checks (*exact*).
- `mlxf_test_exec expect_abort guard_runtime_version`: `ok ... stopped with the hard-error status`; the child
  `guard=guard_runtime_version` exits 86 and prints `mlxf: guard_runtime_version: built against MLX 0.0.0,
  running on MLX 0.32.4; rebuild mlx-fortran against the MLX in use` (*measured*, identity records).
- The configure reads the version for both prefixes: `MLX: 0.32.4 (/opt/homebrew/include/mlx/version.h)` and
  `MLX: 0.32.4 (/Users/hael/src/mlx-fortran/.deps/install-cpu/include/mlx/version.h)`
  (`logs/p1_{Debug,cpu}_configure.log`). The CPU-only tree builds and passes its fast gate, 13 of 13 in 11.7 s,
  and its description names MLX 0.32.4 (`logs/p1_cpu_{build,gate,version}.log`; its link prints the base's
  linker warning of the `.deps` library, Phase 0).
- The compatibility page says, under the MLX and mlx-c of a release, that a library built against one MLX stops at
  its first call in a process that loads another, with the message; contract section 6 has the stop and that
  mlx-c's own version is not compared (decision 7), section 7 names the comparison in the entry, and page 3 of
  `docs/algorithms/` explains it.
- **Planted violation**, in a scratch copy of the tree: `mlxf_version_mismatch` made to return no message for an
  unequal pair. The `version` suite failed 4 of 13 checks (the three unequal pairs and the blank) and
  `expect_abort guard_runtime_version` failed (`command status 0, exit status 1`): the guard returned without
  stopping (`logs/plant1_{version,guard}.log`). The copy and its tree were deleted.

**Every test's result is Phase 0's.** Debug and Release from scratch with warnings as errors and no warning
(`logs/p1_{Debug,Release}_build.log`, and the rebuild after the last edit, `logs/p1_{debug,release}_rebuild.log`).
Fast gate 13 of 13: Debug 58.1 s, and 55.0 s on the final sources; Release 28.9 s and 30.5 s (*measured*,
`logs/p1_{debug,release}_gate{,2}.log`; Phase 0: 61.5 s and 30.4 s), so the phase adds nothing measurable to the
Debug gate. `scripts/check_tree.sh` passes; both formatters ran on the four Fortran files. The identity records of
both builds (`identity_run.sh`, one run of each) compared with Phase 0's under the same masks: every one of the 26
statuses is 0, every digest and every other line equal; the differences are exactly

- the line of `mlxf_build_description()` in the `version` suite, the one text the change may move (it is printed
  there once and enters no digest: the toys' digests hash arrays, and every digest line is unchanged);
- the new `test_version_comparison` and the suite's count, 7 to 13;
- the new guard's lines and `object_contracts`' count, 40 to 41 members.

**Decisions taken under delegation.**

- The comparison and the stop live in `mlxf_device`, which holds `mlxf_enter` and includes the build facts too
  (`mlxf_version` uses `mlxf_device`, so it cannot be called from the entry); `mlx_runtime_version()` reads the
  version through the same procedure, so there is one reading of `mlx_version`. gfortran warns about no unused
  private parameter of the included facts (checked with the build's flags).
- The comparison is of the exact text, length included: Fortran's blank-padded `==` alone would call `0.32.4` and
  `0.32.4 ` equal. A dev build of MLX made by Python's packaging reports a suffix (`.devYYYYMMDD+hash`) its header
  lacks and would stop; every build this repository makes or tests (Homebrew, `scripts/build_mlx_deps.sh`, the
  upstream job's CMake build) reports the header's triple (`mlx/CMakeLists.txt` sets `MLX_VERSION` from it).
- The configure stops when `mlx/version.h` or one of its macros is missing, since the library would otherwise have
  no version to compare.
- The guard calls the library's `mlxf_require_mlx_version` from the registry with the procedure name
  `guard_runtime_version` and the version 0.0.0; the prose of `object_contracts` in `test/CMakeLists.txt`, which
  the user aids' three guards did not extend either, is left as it is (the file is not in the table).
- The identity masker gains one form: the registry suite's line `the freed address was reused by a new object:
  T|F` and the `Assertions:` total of `unit_core`, which move with that suite's 35 to 37 checks. Eight runs of the
  base's Debug executable gave 35, 36 and 37 checks with that line F or T (*measured*, journal); the Debug record
  of this phase met it (37 to 35) before the mask. The base's records were re-recorded under the new masker and
  its two runs stay equal.

**What it means, in short.** A library built against one MLX now refuses, at its first call, to run on another,
naming both versions; on the MLX it was built against nothing else changed: every status, message, digest and
count of the base is the same but for the build description's added "MLX 0.32.4", the six new checks of the
comparison and the one new guard.

### Phase 2: the golden files (2026-12-02, 15:19 to 15:32 EST, run `mlxf_safeguards`)

Machine and toolchain as Phase 0; base `1cf873b`; load 1.9 to 5.3 (`uptime`, journal). Files changed:
`test/CMakeLists.txt` (added to the table's Phase 2 row first, below), `test/mlxf_test_exec.f90`,
`src/core/io/mlxf_io_tester.f90`, `src/core/compile/mlxf_export_tester.f90`, `src/core/random/mlxf_random_tester.f90`,
`src/test/framework/mlxf_test_registry.f90`, `docs/reference/binding_contract.md` (section 17),
`AI_notes/policies/api_compatibility_policy.md`, the regenerated `docs/reference/api_reference.md` and `AI_notes/specification/code_base_map.md`; new:
the nine `test/golden/mlx-0.32.4/*.hex`. Logs under `/Users/hael/agent_runs/mlxf_safeguards/scratch/keep/base/logs/`
(`p2_*`), identity records and the set's SHA-256 under `scratch/keep/p2/`.

What was built. `test/CMakeLists.txt` globs `test/golden/mlx-*` (again at each build) and gives the test executable
the root and the versions present as two compile definitions. `mlxf_test_exec golden=<dir>` makes
`<dir>/mlx-<version>` for the MLX it runs on (and refuses one that exists: a set is written once), sets the CPU as
the default device and writes the nine files as hexadecimal text, 32 bytes a line. The sub-suite `golden` of
`unit_io` (`mlxf_io_tester`) checks the bounds of every directory and, on each device, reads the six array files of
every directory through `mlx_load`, `mlx_load_safetensors` and `mlx_load_gguf` and holds each array's Fortran
shape, dtype and every value to its definition in the tester; for the directory of the MLX running it writes the
six again and holds them to its bytes. The sub-suite `golden_functions` (`mlxf_export_tester`) reads the three
function files of every directory and applies them to literal inputs (x = k/4 - 3/2), each output held bit for bit
to the host's real64 2 x + 1 and x x (decision 11's floor as read in Phase 0). `test_golden_generator` of
`unit_random` holds decision 13's eleven values. The fast gate keeps 13 entries.

**The set** (*measured*, written by this run's Release executable, `build_p1_release`, at MLX 0.32.4 and mlx-c 0.8.0
with the CPU as the default device, `logs/p2_golden_write.log`): `f32_rank3.npy` 180 bytes, `c64_rank1.npy` 94,
`i64_rank2.npy` 126, `bool_rank1.npy` 75, `two_arrays.safetensors` 229, `two_arrays.gguf` 184, `fixed.mlxfn` 639,
`shapeless.mlxfn` 976, `traces.mlxfn` 1,219: 3,722 bytes, 7,564 characters of text (bounds *chosen* in decision 9:
16 KiB a file, 64 KiB a set; held by the suite). `file` calls all nine ASCII text; `git status` shows no other new
file. Their definitions, written out in the tester: 1 to 24 in array element order, shape (2, 3, 4);
(1.5, -2), (0, 0.25), (-3, 4); the int64 (2, 3) array 1, -2, 3, 2**32, -5, 2**40 + 1; true, false, false, true,
true; weights (3, 2) = 0.5, -1, 2.25, 4, -8.5, 16 and bias = 7, -3, 0, 11 with the metadata (writer, mlx-fortran)
and (contents, golden).

**Decision 13's values are derived, not pasted.** The eleven literals were computed independently of MLX by
`scratch/keep/p2/threefry_golden.py`, Threefry-2x32 with 20 rounds and MLX's layout of a key's words, and agree with
Phase 0's measurement on the CPU, the GPU and the CPU-only MLX (*exact*).

**Exit items (acceptance 2).**

- `unit_io` reads the nine files of the one directory present, `mlx-0.32.4`, on both devices: `golden` 143 checks
  and `golden_functions` 66, passing in Debug and Release (`logs/p2_{release,debug}_golden{,_functions}.log`); on
  the CPU-only MLX 82 and 33 (`logs/p2_cpu_*.log`).
- The formats Phase 0 found repeatable (the four `.npy`, safetensors, GGUF) write the golden bytes again on each
  device; the function files, which Phase 0 found to differ between processes, are held by their read alone.
- The generator's eleven golden values are exact on both devices (`unit_random`, 488 to 494 checks) and on the
  CPU-only MLX.
- No file is binary; the bounds hold (above).
- The compatibility page names the set under its promise on files, and says its function files are read too
  without a promise across MLX versions; contract section 17 describes the set, its suites and a pin move.
- **Planted violations.** One byte of `f32_rank3.npy.hex` changed (a data byte, `0x40` to `0x41`): `golden` failed
  4 of 143, the value and the bytes on each device (`logs/p2_plant_byte.log`); the file was restored from its copy
  (SHA-256 `5d04728e...` again). One expected value changed in a scratch copy (the bias's 7 to 8, and the first
  word of the generator): `golden` failed 8 of 143 (the bias of both files and their bytes, on each device) and
  `unit_random` 2 of 494 (`logs/p2_plant_value_{golden,random}.log`). The copy and its tree were deleted.

**The common gate.** Debug and Release from scratch with warnings as errors and no warning
(`logs/p2_{Debug,Release}_build.log`, trees `scratch/build_{debug,release}`). Fast gate 13 of 13: Debug 58.1 s,
Release 27.5 s (*measured*, `logs/p2_{debug,release}_gate.log`; started at a load of 5.3 just after the builds;
Phase 0: 61.5 s and 30.4 s): `unit_io` takes 0.5 s and 0.4 s, so the new suites add well under 2 s.
`scripts/check_tree.sh` passes; both formatters ran on the five Fortran files. The identity records of both builds
(`scratch/keep/p2/identity/`) against Phase 1's: all 26 statuses 0, every digest and every other line equal; the
differences are the new suites' lines and the three counts they move (`random` 488 to 494, `unit_io` 3 to 5 groups
and 1,248 to 1,457 assertions). Against Phase 0 these add to Phase 1's differences only.

**Decisions taken under delegation.**

- `test/CMakeLists.txt` joined the file table for this phase: nothing else tells the test executable where the
  source tree is, and decision 14's "every `mlx-<version>` directory present" needs the list, which Fortran cannot
  read from a directory. The glob runs again at each build (`CONFIGURE_DEPENDS`), so a new directory is found
  without a reconfigure.
- The reads are two sub-suites of `unit_io` (`golden` in the io tester, `golden_functions` in the export tester,
  which imports the io tester's hexadecimal helpers): decision 14 puts the test in `unit_io`, and the function
  files belong to the export tester.
- The suite fails when the directory of the MLX running is missing: a pin move cannot then pass without adding its
  set, which is what decision 14 asks for.
- The writer refuses an existing directory and needs its parent to exist (`mkdir` of one level, as the io tester
  already calls it).
- The function files are the export tester's 2 x + 1 and x x, exported on the shape (3, 2), shapeless, and an
  exporter of the shapes (3) and (2, 2); the shapeless file is applied at (2, 5).
- The compatibility page keeps its words on `.mlxfn` ("not promised") and adds that a pin which no longer reads the
  set's function files decides that in its own release.

**What it means, in short.** The tree now carries, as text, the files this library writes at MLX 0.32.4, and every
build reads them back to the values they were written from, on both devices, and writes the six array files again
to the same bytes. A pin move that changes a format, a loader or the random generator fails a named test instead
of a user's program; the move adds its own directory and keeps the old ones.

### Phase 3: `mlx_clamp_indices` (2026-12-02, 15:32 to 15:43 EST, run `mlxf_safeguards`)

Machine and toolchain as Phase 0; base `1cf873b`; load 2.3 to 5.3 (`uptime`, journal). Files changed:
`src/core/ops/mlxf_ops_index.f90`, `src/core/ops/mlxf_ops_index_tester.f90`, `src/core/mlxf.f90`,
`test/consumer/mlxf_api_names.f90` (regenerated by `scripts/list_public_api.py --write`),
`src/core/transforms/mlxf_transforms_tester.f90`, `src/test/framework/mlxf_test_registry.f90` and
`scripts/check_rules.py` (both added to the table's Phase 3 rows first, below),
`test/consumer/mlxf_example_differences.f90` (row D17's comment), `docs/guides/quickstart.md` (rows D17 and S3),
`docs/reference/binding_contract.md` (section 10), and the regenerated `docs/reference/api_reference.md` and
`AI_notes/specification/code_base_map.md`. Logs under `/Users/hael/agent_runs/mlxf_safeguards/scratch/keep/base/logs/` (`p3_*`),
identity records under `scratch/keep/p3/identity/`.

What was built. `call mlx_clamp_indices(indices, extent, clamped, in_range[, size])` in `mlxf_ops_index` (five
dummies): after the entry (`mlxf_require_device`) and the operand's validation it stops, through `mlxf_fail`, on a
non-integer array, an extent below 1 and a size below 1 or above the extent; it clips with `mlxc_clip` between
integer scalars of the indices' own kind (`mlxf_integer_scalar`, exact; `mlx_clip`'s scalar forms make float32
scalars, which would promote integer indices), the upper bound `extent - size + 1` capped at the largest value of
int8, int16, uint8 and uint16, and sets `in_range = all(clamped == indices)`. Both results are `intent(out)`. It is
re-exported by `mlxf`; the public block has 323 names (*exact*, `scripts/list_public_api.py`), the one addition of
contract 2.

**Exit items (acceptance 3).**

- `test_clamp_indices` of `unit_ops` (sub-suite `ops_index`), per device: the eight integer kinds, ranks 0 to 3,
  slab sizes 1 and 3, indices below, inside and above the range (a mixed and an all-inside array at ranks 1 to 3,
  three rank-0 arrays), 145 cases a device each held in one assertion to the kind, the Fortran shape, the host's
  clip and the host's verdict; an int8 index under an extent of 1000, limited from below only; and the result
  equal to the recipe written out (`mlx_clip(idx, 1, 8)`, `all(idx >= 1)` and `all(idx <= 8)`). `ops_index` goes
  from 226 to 538 checks (*exact*).
- `test_clamp_lazy`: `mlx_built_since_eval()` grows across the call (it is not reset, so nothing was evaluated);
  the live count rises by the two results and returns to its value when they are released.
- `test_clamp_compiled`: inside `mlx_compile(mlx_function(clamped_take))`, a take of the indices -1000000, 3,
  1000000 and 0 clamped to an extent of 5 reads elements 1, 3, 5 and 1, and `in_range`, an output of the function,
  is false; indices inside give the plain take and true.
- The five program errors of decision 15 stop with the hard-error status and their messages: the guards
  `guard_clamp_kind`, `guard_clamp_extent`, `guard_clamp_size_low`, `guard_clamp_size_high` and
  `guard_clamp_empty` of `object_contracts` (41 to 46 members).
- The derivative through a take of clamped indices (-7, 2, 9, 0, 3, 100 clamped to an extent of 4, along dimension
  2 of a (5, 4, 3) float64 array) by `mlxf_test_grad` on the CPU device: forward 8.0e-11 against the floor 1e-7,
  reverse 1.2e-17 against 1e-12 (*measured*; floors *read*, the CPU plan's decision 19), in `unit_transforms`.
- The example for the reference is the region `!@example mlx_clamp_indices` of `test_examples` in the index
  tester, followed by its assertion; `mlx_clamp_indices` joins `EXAMPLE_FLOOR` of rule `apiex`, which may only
  grow. `docs/reference/api_reference.md` shows it.
- **Planted violation**, in a scratch copy: the clamp left out of the take inside the compiled function
  (`mlx_take(inputs(1), inputs(2))`). `ops_index` failed 2 of 538, "a take of clamped indices far outside the
  array reads the edge elements, inside a compiled function", on each device (`logs/p3_plant_take.log`; the
  process did not crash). The copy and its tree were deleted.

**The common gate.** Debug and Release from scratch with warnings as errors and no warning
(`logs/p3_{Debug,Release}_build.log`). Fast gate 13 of 13: Debug 53.8 s, Release 23.4 s (*measured*,
`logs/p3_{debug,release}_gate.log`; `unit_ops` 1.6 s and 1.4 s, inside the gate's longest entry).
`scripts/check_tree.sh` passes (its rule `arity` first found the test helper with seven dummies, now five); both
formatters ran on the five Fortran files. `scripts/check_install.sh --require-gpu` passed: the installed module
exports the 323 names and the differences program prints `D17: ok` (`logs/p3_check_install.log`). The identity
records against Phase 2's: all 26 statuses 0, every digest and every other line equal; the differences are the new
tests' lines and the counts they move (`ops_index` 226 to 538, `unit_ops` 3,206 to 3,518, `transforms` 257 to 259,
`object_contracts` 41 to 46).

Contract section 10 gains the procedure, its bounds, what stops, its use inside a compiled function and its form of
each recipe; row D17 of the quickstart names it beside `mlx_check_indices`, and so does row S3's remedy; the D17
block of the differences program says so in its comment.

**Decisions taken under delegation.**

- The bounds are exact integer scalars of the indices' kind, not `mlx_clip`'s weak real scalars, which are float32
  and would turn integer indices into floats; the last start is capped at a narrow kind's largest value, since a
  bound that does not fit the kind stops (`mlxf_integer_scalar`) and no index of that kind can exceed it.
- `in_range` is `all(clamped == indices)`: true exactly when no element was changed, as decision 15 defines it.
- The five stops are guard members (rows of `mlxf_test_registry.f90`, added to the table's Phase 3 row), since a stop
  the contract makes is tested in a child process.
- `scripts/check_rules.py` joined the table for one line: `mlx_clamp_indices` in `EXAMPLE_FLOOR`, so that its
  example cannot be dropped silently. No rule changed.
- The derivative test runs where the other derivative tests run, on the CPU device in float64.

**What it means, in short.** Indices computed inside a graph, even inside a compiled function, can now be limited to
the array before a take, gather or scatter reads with them, with a verdict the program reads when it evaluates;
nothing is evaluated, nothing that existed changed, and the public block grew by exactly this name.

### Phase 4: the two differences and the generator's sentence (2026-12-02, 15:44 to 15:55 EST, run `mlxf_safeguards`)

Machine and toolchain as Phase 0; base `1cf873b`; load 2.3 to 7.7 (`uptime`, journal). Files changed:
`docs/guides/quickstart.md` (row D22, guidance rows S8 and S9), `test/consumer/mlxf_example_differences.f90` (block D22),
`test/consumer/mlxf_example_user_safety.f90` (blocks S8 and S9; added to the table's Phase 4 row first, below),
`src/core/transforms/mlxf_transforms_tester.f90` (`test_merge_gradient`), `docs/reference/binding_contract.md`
(sections 13 and 14) and the regenerated `AI_notes/specification/code_base_map.md`. Logs under
`/Users/hael/agent_runs/mlxf_safeguards/scratch/keep/base/logs/` (`p4_*`), identity records under
`scratch/keep/p4/identity/`.

**Exit items (acceptances 4 and 5).**

- Row D22 of the quickstart's table: `x + y` with shapes (3, 1) and (1, 4), and `v + m` with shapes (3) and (3, 4),
  are not conformable in Fortran and are each a (3, 4) array here, the leading dimensions aligned. Its evidence is
  the block `! D22` of `mlxf_example_differences.f90`, which checks both shapes and every value against Fortran's
  `spread`. `mlxf_example_differences` prints `D22: ok` against the installed package on the GPU
  (`scripts/check_install.sh --require-gpu`, `logs/p4_check_install_gpu.log`) and on the CPU-only MLX ("every row
  holds, on the cpu", `logs/p4_check_install_cpu2.log`, below).
- The guidance rows (the table "write instead") gain S8, assert the shape you expect, and S9, mask the argument of
  a function under `merge`; each is a block of `mlxf_example_user_safety.f90`, as the quickstart says of every S
  row, and the program passes on both installations.
- Decision 25's measurement (Phase 0: NaN at the masked zero on the CPU, the GPU and the CPU-only MLX) is written:
  contract section 14 gains "Gradients through `merge`" with the masked spelling, and `test_merge_gradient` of
  `unit_transforms`, per device, holds both forms: NaN at x = 0 through the plain `merge` with 2, 0.5 and 0 at
  the other elements, and (0, 2, 0.5, 0) bit for bit with the argument masked (`transforms` 259 to 269 checks).
- Contract section 13 has decision 28's sentence: a sample is a function of the key, the shape and MLX's version,
  the same in every build of the library and on either device for one MLX, and the generator's golden values make
  a change at a pin move fail a test.
- **Planted violation:** the block's label edited away from its row (`! D22` to `! D23`). Rule `docex` failed with
  both findings, "row D22 has 0 blocks ! D22 ... and names no guard" and "the block ! D23 has no row"
  (`logs/p4_plant_docex.log`); the file was restored (same SHA-256) and the rule passes.

**The common gate.** Debug, Release and the CPU-only tree (`-DMLXC_ROOT=~/src/mlx-fortran/.deps/install-cpu
-DMLXF_REQUIRE_GPU=OFF`) from scratch with warnings as errors and no compiler warning (the CPU-only link prints the
base's linker warning of the `.deps` library, Phase 0). Fast gate 13 of 13: Debug 74.5 s at a load of 7.7 just
after three builds, and 54.5 s run alone (`logs/p4_debug_gate{,2}.log`), Release 27.5 s, the CPU-only tree 11.7 s
(*measured*; Phase 0: 61.5 s, 30.4 s and 11.7 s); `unit_transforms` 0.6 to 0.8 s. `scripts/check_tree.sh`
passes; both formatters ran on the three Fortran files. The identity records against Phase 3's: all 26 statuses 0,
every digest and every other line equal; the one difference is the new test and its count (`transforms` 259 to
269).

**A claim of Phase 0 corrected.** Phase 0 wrote that `scripts/check_install.sh` on the CPU-only tree passed "with
D1 to D21 `ok` and GPU architecture none". Its examples in fact ran on Homebrew's MLX ("every row holds, on the
gpu", `logs/base_cpu_check_install.log`, line 84): the consumer project finds mlx-c through CMake's package search,
which finds Homebrew's 0.8.0 first, and the package config accepts any mlx-c of the version it was built with; only
the pkg-config step ran on the CPU-only MLX. The same happened in this phase's first run
(`logs/p4_check_install_cpu.log`). Run again with `MLXC_ROOT` set to the CPU-only prefix for CMake's search (as the
package config's own message advises), the examples ran on the CPU-only MLX (`logs/p4_check_install_cpu2.log`). The
base's behaviour is not this plan's to change; the report lists it for the maintainer (an installed library and its
consumer can pair with different MLX installations of the same mlx-c version; at a different MLX version the stop
of Phase 1 now ends such a program at its first call).

**Decisions taken under delegation.**

- "The guidance rows" are read as the quickstart's table of safe spellings (S1 to S7), which gains S8 and S9; each
  of its rows is a block of `mlxf_example_user_safety.f90`, so that program joined the table for this phase.
- Row D22 checks the values as well as the shapes, both forms of decision 24 in one block, and prints one line.
- The CPU-only consumer check is run with `MLXC_ROOT` in its environment, a variable CMake reads, not the script.
- `test_merge_gradient` runs on every device, in float32: decision 25 was measured on both.

**What it means, in short.** A Fortran programmer is now told, with evidence that runs on both installations, that
arrays of different shapes broadcast instead of being refused, and that a gradient through `merge` is NaN where the
branch not taken has an infinite slope, with the spelling that avoids it; the contract says what a random sample
depends on and how a pin move that changes it is caught.

### Phase 5: the additions for users, documents and the report (2026-12-02, run `mlxf_safeguards`)

The phase ran in two parts around a power outage of the machine (about 16:02 to 16:07 EST; the controller's note
"Power outage" in the run's rulings): the first from 15:54 to the cut, the second from 16:14 to 16:33. The final
gates below are those of the second part, on trees built again from scratch after the restart; the first part's
gates were discarded. Machine and toolchain as Phase 0; base `1cf873b`; one-minute load 2.3 to 2.9 at the start of
every gate of the second part, the machine reindexing after its restart (five-minute load 3.7 to 4.4;
`logs/p5b_uptime.log`). Files changed: `test/consumer/mlxf_example_timing.f90`, `docs/guides/time.md`, `README.md`,
`docs/guides/quickstart.md`, `docs/release_notes/0.1.0.md`, `src/core/io/mlxf_io_tester.f90` (the writer's description of a
new pin's directory), the regenerated `docs/reference/api_reference.md` and `AI_notes/specification/code_base_map.md`; new:
`.github/ISSUE_TEMPLATE/bug.md`, `test/golden/golden.inf`, `test/golden/mlx-0.32.4/mlx-0.32.4.inf` (added to the
table first) and `AI_notes/notes/completed/mlxf_safeguards_report.md`. Logs under
`/Users/hael/agent_runs/mlxf_safeguards/scratch/keep/base/logs/` (`p5b_*` for the second part, `p5_*` for the
first), identity records under `scratch/keep/p5/identity/`; the gates' script is `scratch/keep/p5b_final.sh`.

**Exit items (acceptance 6, the gates of section 5, the report).**

- The timing program compiles `exp(matmul(a, a))` as a function, applies it once untimed, and reads
  `f%trace_count()` before and after a timed loop of ten applications; it prints both, and a warning if they
  differ (it judges no time). Against the installed package: "traces of the compiled function before and after its
  loop: 1 and 1" on the GPU and on the CPU-only MLX (*measured*, `logs/p5b_check_install_{gpu,cpu}.log`). The
  page's new section shows that block verbatim (rule `docex` passes) and its list of what a report contains names
  the counts.
- `.github/ISSUE_TEMPLATE/bug.md` asks for what happened, the smallest program, `mlxf_build_description()` and
  `mlxf_runtime_description()`, the text of `mlx_last_error()` with its class or the stop's message and status, and
  the machine.
- The README and the quickstart name the version check and `mlx_clamp_indices` in a line each (the README's
  "Before relying on it" and its table of names; the quickstart's paragraph after the safe spellings, beside rows
  D17 and S3); the release notes gain a bullet "Safeguards", the clamp under "Before relying on it" and the stop
  under the requirements, and count 30 examples in the reference (*exact*); the reference and the code map are
  current (`--check` of both generators).
- The gates of section 5, on the final sources: Debug, Release and the CPU-only tree from scratch with warnings as
  errors and no compiler warning (the CPU-only link prints the base's linker warning, Phase 0); fast gate 13 of 13
  in each: Debug 68.6 s and 67.8 s run again alone, Release 23.9 s, the CPU-only tree 11.9 s (*measured*,
  `logs/p5b_{debug,release,cpu}_fastgate.log`, `logs/p5b_debug_fastgate2.log`; the Debug difference from Phase 4's
  54.5 s is all in `unit_kernels`, which no phase of this run changed, on the machine just restarted);
  `scripts/check_tree.sh` passes; both formatters ran on the two Fortran files.
  `scripts/check_install.sh --require-gpu` passed (D22 `ok`, every row on the GPU, the user-safety program, the
  timing program); `scripts/check_install.sh` on the CPU-only tree, with `MLXC_ROOT` for CMake's search, passed with
  every row on the CPU; `scripts/check_embed.sh` and `scripts/check_toy_offstate.sh --exec` passed;
  `scripts/release_gate.sh --allow-dirty` on a copy of the final tree: "RELEASE GATE PASSED: 1cf873b-dirty ...
  Debug and Release, on Apple M5 Ultra, 177 s" (its Debug gate 61.9 s; `logs/p5b_release_gate.log`).
- The identity records of both builds equal Phase 4's (no line differs: this phase changed no test). Against Phase
  0's, all 26 statuses are 0 and every digest is equal; the differences are the build description's added
  "MLX 0.32.4", the new tests, guards and sub-suites, and the counts they move. The T6 GPU row did not fail in any
  run of the whole run.
- The report: `AI_notes/notes/completed/mlxf_safeguards_report.md`.

**The first part's release gate failed, and why.** `scripts/release_gate.sh --allow-dirty` stopped in 45 s at the
export's static gate: `AI_notes/specification/code_base_map.md` was out of date there (`logs/p5_release_gate.log`). The code map
leaves out a directory the repository does not track that holds no Fortran and no `.inf`, which `test/golden/` was
in the working tree; the export carries no repository and listed it, as the recorded tree would. The two golden
directories now have an `.inf` each, and the io tester's writer (`golden_prepare`) writes `mlx-<version>.inf` into a
new pin's directory, so the map is the same in the working tree, in the export and once the set is recorded. The
first part's Release fast gate had also lost its log to the release gate's log of the same name; the second part's
logs have names of their own.

**Decisions taken under delegation.**

- Decision 33 needs a compiled function, which the timing program did not have: it gains one, timed apart, and the
  counts are printed with a warning when they differ, never judged.
- The `.inf` files of `test/golden/` (above); `test/golden/` therefore holds them beside the nine `.hex` files.
- The bug template follows the performance template's form.

**Ruling F1 (the controller, under the standing delegation, 16:32).** The fence stopped the phase at its end on
`docs/guides/quickstart.md`, which the file table gave to Phases 3 and 4 only, while this phase's own text asks the
quickstart for a line on the version check. Ruled: the table's row of `test/consumer/mlxf_example_differences.f90`
and `docs/guides/quickstart.md` names Phases 3, 4 and 5, with the line Phase 5 writes there; nothing else of the phase
changed, and no build or gate was run again for it.

**What it means, in short.** Users who time a compiled function are told how to see that the loop did not trace,
and a bug report now carries the build and runtime descriptions and the last error. The final sources pass every
gate of section 5, the release gate included, on the GPU and on the CPU-only MLX, and every result of the base is
unchanged but where this plan said it would change.

### Interactive M2 portability correction, 2026-12-02

Base `bf8eb83`; Hans reported the fast gate failing after the pull. The baseline has the previously recorded
Cartesian host calibration failure and two new `golden` assertions, one per device: a rewritten safetensors file
differs from the M5's golden bytes. Two independent M2 writes put `weights` at offsets [0,24] and `bias` at
[24,40]; the committed file puts `bias` at [0,16] and `weights` at [16,40]. Names, dtypes, shapes, metadata and
each named tensor's payload bytes agree exactly. MLX 0.32.4's `save_safetensors` walks an `unordered_map` for
both offsets and payloads (`mlx/io/safetensors.cpp`, lines 240 to 258). Repeatability on one installation did
not establish a portable byte order.

1. **Contract:** apply decision 12 to this new evidence. Keep reading the unchanged golden files. Check a new
   safetensors write through the same exact named-array and metadata checks as the golden read; a valid tensor
   storage permutation may pass, a changed value or metadata may not. `.npy` and GGUF keep their byte checks.
   No library arithmetic, numerical tolerance, pinned golden file or public interface changes.
2. **Implementation:** share the existing golden-content checks between the committed-file read and the new
   safetensors write in `src/core/io/mlxf_io_tester.f90`. Keep cleanup and live-handle checks. The other edits
   are this living record and `AI_notes/history/2026-12.md`; preserve the owner's staged history and TSV files.
3. **Validation:** reproduce the old failure, then build Debug and Release with warnings as errors, run the
   golden suite and full fast gate on CPU and Metal, and run the formatters and static gate. In isolated copies
   of the writer, plant one wrong tensor value and one wrong metadata value; each must make the new checks fail
   with a nonzero exit. The existing Cartesian calibration failure remains separately reported and unchanged.

Progress: baseline `unit_io suite=golden device=all` fails 2 of 143 assertions; independent decoding confirms
the named contents agree. The shared content checker is implemented. Debug and Release build with warnings as
errors and no warnings; `golden` passes 161 assertions and `unit_io` passes 1,475 on both devices in each build.
The full fast gate passes 12 of 13 entries in both (99.33 s Debug, 46.69 s Release); its sole failure is still
the Cartesian host calibration, 7,806 of 7,807 assertions in `unit_kernels`. The working `build` executable was
also rebuilt, and its complete `unit_io device=all` passes 1,475 assertions and leaves no files.

Two isolated Debug writer variants preserve the expected values but change either the saved bias's first
element from 7 to 8 or the saved `contents` metadata from `golden` to `broken`. Each exits 1 with exactly the
two intended failures, one per device. Both formatters and the static gate pass. Hashes confirm all pinned
golden files, numerical definitions, both TSV files and the owner's complete staged diff are unchanged.
Evidence, the independent byte comparison, build logs, gate logs and both negative controls are under
`/tmp/mlxf_m2_latest_20261202`. The numerical calibration issue is not closed by this I/O correction.

Subsequently, the [catch-up plan's M2 follow-up](mlxf_toy_catchup.md#m2-host-calibration-follow-up-2026-12-02)
corrects that host summation without changing tolerances: both complete fast gates now pass 13 of 13.
