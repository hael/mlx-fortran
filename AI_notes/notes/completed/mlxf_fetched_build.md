# The library fetched and built by SIMPLE's build

Status, 2026-12-07: closed and moved to `completed/`. Rank 2t is in `b449d00` and rank 2v in `9e01126` (both
2026-12-06). The Linux half, which both left to the hosted CI, has run there: the Linux job runs
`scripts/check_fetched.sh`, `d334d1f` repaired the check's parent under a path with a space, and the job passed
at `46d2279`. Still unbuilt, by ruling: the mode that builds its own MLX only (decision 6).

Roadmap rank 2t. Base: `6db1f8a` with the working tree of 2026-12-06 (the joint search's result and its records,
not committed yet). Done in the session of 2026-12-06 on the M5, not by an agent run; this note is its plan and its
record. Rank 2v (a source that moves, decisions 9 to 13) was done the same day in the same way, from `b449d00`.
Machines: the M5 (macOS, gfortran 16.2.0, CMake 4.5.1, Homebrew's MLX 0.32.4 and mlx-c 0.8.0, and the checkout's own
CPU-only pair in `.deps/install-cpu`).

## 1. Why

Hans, 2026-12-06, asked which way SIMPLE's build takes the library, after three ways were laid out: "The OpenBLAS
way" (roadmap decision 24). SIMPLE fetches a pinned OpenBLAS with its SHA-256, builds it with its own compilers
into `.deps/`, outside `build/`, keyed by the toolchain, and links it by full path; a clean build finds it again
and nobody installs or names anything (`cmake/Dependencies.cmake` of SIMPLE at `3a4dbfd95`, and gtk-fortran the
same way behind `USE_GTK`). The library was not ready to be taken that way:

- **Everything it fetched and built went into the source tree.** The prefixes of its own MLX and mlx-c, the
  archives, the scratch and the logs were `${PROJECT_SOURCE_DIR}/.deps`, in 18 places of the CMake files and 6 of
  `scripts/build_mlx_deps.sh`. A fetched library's source tree is an extracted archive inside the parent's build
  tree: a clean build removes it, and MLX would go with it and be built again (about a minute for the CPU-only
  MLX on the M5, about ten with CUDA by the configure's own message).
- **The installed package did not know where its mlx-c was.** `find_package(MLXC)` in the package's config ran
  CMake's plain search. A library built against an mlx-c outside the default places (its own, under `.deps`) was
  found by a consumer only if the consumer named that place again with `MLXC_ROOT`; where another mlx-c of the
  same release sat on the default path (Homebrew's), the consumer linked that one in silence, against a library
  whose layer was generated from the other's headers.
- **No check built the library the way SIMPLE will.** `scripts/check_install.sh` installs a build of the checkout
  and `scripts/check_embed.sh` adds the checkout with `add_subdirectory`; neither starts from an archive.

## 2. Contract

1. A build of the checkout with nothing set behaves as before: the same search, the same prefixes under the
   checkout's `.deps`, the same messages. No library source, public name, test or kernel changes, and
   `scripts/build_mlx_deps.sh` builds the same thing into a prefix (`RECIPE` stays 1).
2. With `MLXF_DEPS_ROOT` set, nothing is written into the source tree.
3. A consumer of the installed package that names nothing links the mlx-c the library was built with.
4. A parent project can take the library from a release archive with the steps of section 3, decision 4, and a
   second build tree of the parent builds nothing of it.

## 3. Decisions

1. **SIMPLE's build fetches and builds the library itself; nobody names mlx-c or a path.** Hans, 2026-12-06:
   "The OpenBLAS way".
2. **The dependency directory is one setting.** `MLXF_DEPS_ROOT` (a cache path; default the checkout's `.deps`)
   holds the prefixes `install`, `install-cuda` and `install-cpu`, `downloads/`, the scratch, the logs and, off
   macOS, the tests' temporary files. `scripts/build_mlx_deps.sh` takes it as `deps=<dir>`, and the configure
   passes it. A parent names a directory of its own that outlives its build tree. Rule `depsroot` in
   `scripts/check_rules.py` holds every other line of the CMake files and of that script to the setting.
   Recommended; open to the review.
3. **The installed package records the mlx-c it was built with and takes it first.** A consumer that names one
   (`MLXC_ROOT` in the cache or the environment, or `MLXC_DIR`) is searched as it says; a package whose recorded
   mlx-c is gone (moved to another machine) falls back to CMake's search; the version check that was there judges
   what was found. Recommended; open to the review.
4. **The parent builds the library at its configure and finds the installed package in its cache prefix alone.**
   The steps, which `scripts/check_fetched.sh` carries as a parent project of about sixty lines of CMake: check
   the archive against the pinned SHA-256; if the recipe written beside the cached install is not the present one
   (version, sum, Fortran compiler, dependency directory), extract the archive into the build tree, run the
   library's configure (`-DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DFORTLS=OFF -DMLXF_DEPS_ROOT=<dir>
   -DCMAKE_INSTALL_PREFIX=<cache prefix> -DCMAKE_INSTALL_LIBDIR=lib` and the parent's two compilers), its build
   and its install, each with a log, and write the recipe; then `find_package(mlxf CONFIG PATHS <cache prefix>
   NO_DEFAULT_PATH)` and link `mlxf::mlxf`.
   This is the OpenBLAS way in all but the moment of the build, which SIMPLE has at the first `make` through
   `ExternalProject_Add`, with the library's path written into the link line beforehand. Why not that here:
   - what a program links with the library is the package's to say and is not known beforehand: the mlx-c the
     library's search took (decision 5: Homebrew's or the build's own), OpenMP, and with a CUDA MLX the toolkit's
     NVRTC builtins and their run path, which the library's configure reads from `libmlx.so`. Built at the first
     `make`, none of it exists when the parent writes its link lines, and SIMPLE's CMake would have to repeat the
     library's search and its CUDA logic by hand;
   - the package also checks the Fortran compiler's version and the mlx-c release for the parent, and brings
     `mlxf_check_lifetime()` for SIMPLE's own sources;
   - it costs seconds: the library in Release without tests is 74 Fortran objects, and the whole check (two
     parent configures, the library's build and install, two programs built and run) took 11.9 s with 12 jobs
     (*measured*, 2026-12-06, the M5, with a 30-thread job of the session running beside it);
   - the library builds MLX at its own configure for the same reason (the register, "the build provides its heavy
     dependency itself").
   *Ruled, 2026-12-06 (Hans: "As a package is fine").* It had been recommended and open to the review,
   because the ruling's template is `ExternalProject_Add`. What the other
   answer needs is decision 6.
5. **A fetched library searches for mlx-c as a checkout does:** `MLXC_ROOT`, the dependency directory's GPU
   prefixes, the system's (Homebrew's), the CPU-only prefix, and a build of its own when all of that finds
   nothing. On a Mac with Homebrew's mlx-c, SIMPLE therefore links Homebrew's. Reason: MLX's own Metal build
   needs Xcode with its Metal toolchain, which this M5 does not have (*read*, 2026-12-06: `xcrun -sdk macosx
   metal` finds no compiler), while Homebrew's needs neither; and every number of this project was measured on
   Homebrew's MLX 0.32.4. This is not SIMPLE's rule for BLAS, which never takes a
   system library. **Reserved for Hans:** whether SIMPLE's MLX must be the build's own only.
   *Ruled as recommended, 2026-12-06 (Hans: in the walk-through "The build's own only"; then, with what that
   asks for laid out, "I guess homebrew is fine, let's go with that"):* SIMPLE links what this search takes,
   Homebrew's mlx-c on a Mac that has it.
6. **Not built: a mode that takes the build's own MLX only.** It would make the library ignore the system's mlx-c
   and build the backend the parent names, into a prefix the parent then knows beforehand. Decision 5's other
   answer needs it, and so does a build by `ExternalProject_Add`; it adds a setting to the configure and, on a
   Mac, Xcode's Metal toolchain to what SIMPLE's users install. Built when ruled. *Not asked for: decision 5 was
   ruled as recommended (2026-12-06), so nothing needs this mode.*
7. **The check is the recipe.** SIMPLE's plan takes the parent project of `scripts/check_fetched.sh` as its
   starting text; the check never builds MLX (`-DMLXF_BUILD_MLX=OFF`), so it runs in seconds on any machine
   that has an mlx-c.
8. **The release is the maintainer's:** the tag `v<version>` and the SHA-256 of GitHub's archive of it, with
   `scripts/release_gate.sh --require-tag` as its gate. Until there is one, the cache variable of roadmap
   decision 24 that names a local checkout is how SIMPLE builds against the library.
   *Amended, 2026-12-06 (Hans: "The important thing is not to pin it to any particular commit because there
   will be a lot of back-and-forth development between mlxf and SIMPLE", then "Follow main, local
   override"):* while the two are developed together SIMPLE pins nothing. Its build clones this repository
   and follows `main`, or builds a named local checkout as it is, and refreshes the library at each `make`.
   A release and its sum are for a release of SIMPLE that wants them. What that asks of this repository is
   in Progress, "After the walk-through", and decisions 9 to 13.
9. **The library reads its source's commit at every build, not at its configure** (rank 2v). A parent that
   refreshes the library runs its build and never its configure, so a record taken at the configure names the
   commit of the first build for ever. A target every build runs (`mlxf_source_record`,
   `cmake/SourceRecord.cmake`) writes the record, and rewrites neither of its two files while the record is
   the same, so a build of an unchanged source compiles and installs nothing. Recommended; open to the review.
10. **What is recorded:** the full hash of `HEAD` when the source directory is the top directory of a git
    checkout, and whether `git status --porcelain` lists anything: a modified, deleted or added file, and a
    file git neither tracks nor ignores, because the build globs its sources and compiles it. An extracted
    archive, a directory inside another repository (an archive extracted in a parent's tree is not the parent's
    commit), a checkout git refuses to read and a machine without git have no commit; the record says so and
    the build never fails for it. git is asked without optional locks, so the source directory is not written
    to. Recommended; open to the review.
11. **Where it is read: no new public name.** `mlxf_build_description()` ends with `commit <12 digits>`, with
    `with uncommitted edits`, or with `no commit recorded`; the installed package sets `mlxf_SOURCE_COMMIT`
    (the full hash, or empty) and `mlxf_SOURCE_DIRTY` (`TRUE`, `FALSE`, or empty) from a file written at the
    build and installed with it. The constant is local to the function, so the module file is the same for
    every commit and nothing that imports the module is compiled again. A consumer's log and record carry the
    description. Recommended; open to the review (a function that returns the hash alone is added when a
    consumer needs one).
12. **The refresh is the parent's target and two commands:** the library's build, then its install, before
    the parent's own files compile (the recipe in `scripts/check_fetched.sh` and
    `docs/guides/use_from_simple.md`). For that the library's install must leave an unchanged prefix
    untouched, and on macOS it did not: CMake runs `ranlib` on an installed archive whether or not it installed
    it, the archive's new time had every program of the parent linked again, and CMake has no setting for it.
    The library's install gives the archive the time of the build's back (`touch -r`, macOS only). The inner
    build gets its own job count with make's flags taken out of its environment. Why not a target of the
    library that installs only when something changed: it would list by hand what the install rules already
    know. Recommended; open to the review.
13. **What Apple's clang compiles for a GNU Fortran link is compiled for the linker's target.** GNU Fortran
    links for the system's major release, clang compiles for the release that runs, and the linker reports
    every object of clang's as built for a newer macOS. `MLXF_MACOS_TARGET` in `cmake/CompilerConfig.cmake`
    is the one place that says so; the library's C source takes it where clang is the C compiler (a parent's
    choice; the checkout's own builds use GCC), and the tests' ABI probe, which had its own copy, reads it.
    Recommended; open to the review.
    Extended 2026-12-21: the Fortran sources take it too, and a `CMAKE_OSX_DEPLOYMENT_TARGET` the caller names
    replaces it. GCC 15's driver takes Darwin 27 for macOS 28, so its objects were reported at every link. The
    package's link option for a Metal MLX comes with the same compile option for the consumer's own sources.

## 4. Not in this plan

- Anything in SIMPLE: its option, its compile scripts' flag, its policy text and its CMake are rank 4's plan.
- An own Metal build of MLX under a parent's directory: the code path is the checkout's, only its place moved,
  and this machine cannot build it (decision 5).
- The CUDA side beyond what the edits share with every platform: see "Left open".

## 5. Gates

| Gate | Command | Where |
| --- | --- | --- |
| The static gate with the new rule | `scripts/check_tree.sh` | the checkout |
| The rule's planted violations | four, listed in Progress | the checkout |
| The library inside a parent | `scripts/check_embed.sh` | the checkout |
| The installed package, nothing named | `scripts/check_install.sh <tree built against .deps/install-cpu>` | a scratch tree |
| The fetched build | `scripts/check_fetched.sh`, with Homebrew's mlx-c and with `MLXC_ROOT=.deps/install-cpu` | the checkout |
| Everything from scratch | `scripts/release_gate.sh --allow-dirty` (Debug and Release with warnings as errors, both fast gates, the install check with the GPU required, the embed, fetched and off-state checks) | the working tree's export |

## 6. Acceptance

1. Every gate of section 5 passes; no compiler warning in Debug or Release.
2. With the package's record of mlx-c taken out, the fetched check and the install check both fail and say which
   mlx-c was found instead.
3. Each of the rule's planted violations is reported with its file and line.
4. The extracted source of the fetched check is byte for byte the archive's after the library was built from it.

## 7. Stop conditions

A gate that fails for a reason other than the machine's load; a message of the configure that names a place
under the source tree after the edits; a change of what `scripts/build_mlx_deps.sh` builds.

## 8. Phases

One sitting: the dependency directory; the package's record; the check with its rule and its hooks in the
release gate and the Linux CI job; the documents.

### File table

| File | Change | Phase |
| --- | --- | --- |
| `CMakeLists.txt` | the cache path `MLXF_DEPS_ROOT` | 1 |
| `cmake/Dependencies.cmake`, `cmake/BuildMLX.cmake`, `test/CMakeLists.txt` | every path into `.deps` from the setting; the messages name it | 1 |
| `scripts/build_mlx_deps.sh` | the argument `deps=` | 1 |
| `cmake/mlxfConfig.cmake.in` | the recorded mlx-c, taken first | 1 |
| `scripts/check_install.sh` | the consumer is configured with no `MLXC_ROOT` and must find the library's mlx-c | 1 |
| `scripts/check_fetched.sh` | new: the fetched build | 1 |
| `scripts/check_rules.py` | rule `depsroot` with its self-test; the new script's `MLXC_ROOT` in `scriptargs` | 1 |
| `scripts/release_gate.sh`, `scripts/ci_linux_job.sh` | run the new check | 1 |
| `scripts/check_tree.sh`, `CONTRIBUTING.md` | name the rule and the check | 1 |
| `docs/guides/use_from_simple.md`, `docs/guides/set_up_dev.md`, `AI_notes/specification/architecture_principles.md` | the fetched way, the setting, the register's entry | 1 |
| `AI_notes/notes/planned/mlxf_roadmap.md`, `AI_notes/notes/README.md`, `AI_notes/history/2026-12.md` | rank 2t, decision 24, the index, the day's entry | 1 |
| `cmake/SourceRecord.cmake` | new: the record of the source's commit, as a script of the configure and of every build | 2 (rank 2v) |
| `CMakeLists.txt`, `src/CMakeLists.txt`, `cmake/mlxfConfig.cmake.in` | the target `mlxf_source_record`, the library's dependence on it, the record installed and read by the package; on macOS the installed archive's time | 2 |
| `cmake/CompilerConfig.cmake`, `test/CMakeLists.txt` | `MLXF_MACOS_TARGET`, for the library's C source under clang and for the ABI probe | 2 |
| `src/core/runtime/mlxf_version.f90`, `src/core/runtime/mlxf_version_tester.f90`, `docs/reference/api_reference.md` | the description's last item and its test; the reference regenerated | 2 |
| `scripts/check_fetched.sh` | one parent for both ways of taking the source; the case of a source that moves; no warning allowed | 2 |
| `docs/guides/use_from_simple.md`, `CONTRIBUTING.md`, `docs/reference/binding_contract.md` | the moving source and its recipe; the check's line; the description's commit | 2 |

## Progress

### 2026-12-06, the M5, base `6db1f8a` with the working tree

What changed:

- `MLXF_DEPS_ROOT` in `CMakeLists.txt`; 14 paths of `cmake/Dependencies.cmake`, 2 of `cmake/BuildMLX.cmake` and
  2 of `test/CMakeLists.txt` read it; three messages that said ".deps" name the directory. `deps=<dir>` in
  `scripts/build_mlx_deps.sh`: the default of the archives, of `prefix=` and of `work=`, the directory whose
  prefixes are kept to one build, and one more place a named scratch directory may not hold.
- `cmake/mlxfConfig.cmake.in`: the build's `MLXC_DIR` is recorded and searched first with `NO_DEFAULT_PATH`
  unless the consumer set `MLXC_ROOT` or `MLXC_DIR`; CMake's search follows. Probed on a project of five lines:
  recorded and nothing named, the recorded one; recorded but gone, Homebrew's; `MLXC_ROOT` naming Homebrew's,
  Homebrew's.
- `scripts/check_install.sh` configures the consumer with `MLXC_ROOT` taken out of its environment and compares
  the consumer's `MLXC_DIR` with the build's.
- `scripts/check_fetched.sh`, new, run by `scripts/release_gate.sh` (with the checkout's `.deps` as the
  dependency directory) and by `scripts/ci_linux_job.sh`.
- `scripts/check_rules.py`: rule `depsroot`, with a self-test that plants three paths and one comment on every
  run.

What was run, and the results (logs under the session's scratch directory, not kept in the repository):

- `scripts/check_fetched.sh` with nothing named: passed in 11.9 s; the library's configure took Homebrew's
  mlx-c, the parent found the same through the package, the extracted source was unchanged, the second build tree
  reused the cache (`_deps` absent from it). The archive of the working tree is 4.2 MB; `libmlxf.a` 0.98 MB.
- The same with `MLXC_ROOT` naming the checkout's `.deps/install-cpu`: passed; the parent, to which nothing was
  named, found that mlx-c and not Homebrew's.
- With the package's record planted out: the fetched check failed with "the parent found mlx-c at
  /opt/homebrew/share/cmake/MLXC, not the one the library was built with (…/.deps/install-cpu/share/cmake/MLXC)",
  and the install check on a tree built against `.deps/install-cpu` failed with the same finding. Its program had
  run: the mix links and runs when the two are one release, which is why it went unseen.
- `scripts/check_install.sh` on that tree (Release, warnings as errors, no warning), nothing named: passed.
- `scripts/check_embed.sh`: passed.
- Rule `depsroot`, planted in the tree and restored: a path in `cmake/Dependencies.cmake` (reported at its
  line), the script's prefix built from the checkout again (reported at its line), the default's line changed
  (reported as found 0 times); and `scriptargs` with the new script's entry removed (reported at the line that
  reads `MLXC_ROOT`).
- `scripts/build_mlx_deps.sh --cpu-only deps=<a scratch directory>`, from the clones: MLX 0.32.4 and mlx-c 0.8.0
  built in 61 s into `<directory>/install-cpu` with its scratch in `<directory>/work-cpu`, reported as the
  dependency directory's own prefix; the checkout's `.deps` was not touched. A configure with
  `-DMLXF_DEPS_ROOT=<directory>`, nothing named, no build allowed and Homebrew's prefix hidden
  (`-DCMAKE_IGNORE_PREFIX_PATH`) took that mlx-c. With an empty directory instead it stopped, and both of its
  messages (nothing found; no Metal compiler to build with) name the directory given and no place in the source.
  The fetched check with `deps=<directory>` and that mlx-c named to the library alone: passed.
- `scripts/check_tree.sh`: passed.
- `scripts/release_gate.sh --allow-dirty`: queued behind the session's two-hour judged set of the searches,
  because the gate's budgets are wall time. **Passed** when that set ended (14:16:33 to 14:20:00, 207 s):
  `RELEASE GATE PASSED: 6db1f8a-dirty (mlx-fortran 0.1.0, mlx-c 0.8.0), Debug and Release, on Apple M5 Ultra`.
  Debug and Release from scratch with no test reporting a skip and one GPU device opened; the install check on
  both builds with the GPU required; the embed check; the fetched check (the archive extracted, built with
  `MLXF_DEPS_ROOT` at the checkout's `.deps` and installed at the parent's configure, the source untouched,
  Homebrew's mlx-c found through the package, a second build tree reusing the cache); the off-state check in
  Debug and Release; no side effect in the snapshot. Acceptance 1 is met on the M5.

Left open, and whose it is:

- **Linux.** The edits are CMake and shell that every platform runs, and no Linux machine here builds the
  library. The Linux CI job runs the new check and the changed install check at the next push; the work site's
  list is: a clean build with nothing set finds `.deps/install-cuda` as before; `scripts/check_install.sh` and
  `scripts/check_fetched.sh` pass against it.
- **A login node without NVIDIA's driver.** A program links a CUDA MLX there only through the toolkit's stub
  (`-DMLXF_CUDA_STUB_DIR`), which the library puts on its own executables and not on the exported target. A
  parent that links its programs on such a node needs the same option: for rank 4's plan, with a check at the
  work site.
- **An installed SIMPLE.** Its executables need a run path to `libmlxc` and `libmlx` (roadmap decision 24); the
  build tree gets one from CMake.
- **Decisions 4 and 5** await Hans's read; decision 6 is built on his word. *Read on 2026-12-06: see below.*
- **The release** (decision 8).

### 2026-12-06, after the walk-through of rank 4's reserved decisions

Hans ruled decision 4 as recommended ("As a package is fine") and set the pin aside ("not to pin it to any
particular commit"; "Follow main, local override"). On decision 5 he first chose the build's own MLX ("The
build's own only") and, once what that asks for was laid out (decision 6's mode, Xcode's Metal toolchain on
every Mac that builds, every number so far measured on Homebrew's), ruled it as recommended: "I guess homebrew
is fine, let's go with that". What this note's subject still owed SIMPLE's plan (built the same day: the next
section):

- **A parent whose source moves:** the recipe of `scripts/check_fetched.sh` proves an archive built once. The
  same parent must also take a source directory, rebuild the library when a source changed and do nothing when
  none did, at the parent's build and not only at its configure. The check gains that case.
- **The commit in the record:** the installed package says which commit it was built from and whether its tree
  had uncommitted edits, so that SIMPLE's log and BENCH record can name it without a pin.

### 2026-12-06, rank 2v: a source that moves, base `b449d00`

In the session on the M5, after the batch of ranks 2r and 2t was committed. Decisions 9 to 13.

What changed:

- `cmake/SourceRecord.cmake`, new, run by the configure and by the target `mlxf_source_record` at every build:
  `gen/mlxf_source_info.inc` (one constant) and `mlxfSourceRecord.cmake` in the build tree, installed beside
  the package's config, which includes it.
- `mlxf_build_description()` ends with the record; `mlxf_version_tester` holds the three forms. The Debug build
  of this checkout says `commit b449d00c71b5 with uncommitted edits`.
- `scripts/check_fetched.sh`: the parent project takes a pin or a source directory. For the second it keeps the
  library's build tree in its cache and refreshes at every build. The check copies the tree, makes the copy a
  git repository in its scratch directory (an identity of its own, no signing, no hooks; no other repository
  is written to) and walks it through: first build, a build with nothing changed, an edit, a new file, a
  commit, a second parent build tree. It now refuses any warning in the library's logs and the parent's.

Three defects the new case found, all fixed:

- **A warning of CMake at the library's configure** (mine, from this change): a file a target merely produces
  on the side may not be installed. The record file is no longer named as the target's product.
- **`ranlib` at every install on macOS** (decision 12): before the fix the build with nothing changed
  installed `libmlxf.a` anew and linked the parent's program again.
- **The linker's warning about the library's C object** (decision 13): `was built for newer 'macOS' version
  (27.2) than being linked (27.0)`, at every link of the parent's program. It was in the logs of rank 2t's
  check too, which nobody read; the check had looked at exit statuses only.

What was run, and the results:

- `scripts/check_fetched.sh`, nothing named: passed twice, 24.1 s each (*measured*, the M5, default jobs; it
  was 11.9 s before the second case).
- Five planted violations, each restored and compared byte for byte afterwards, each failing the check:
  - clang's deployment target taken out: the linker's warning, printed with its line;
  - the record taken at the configure only (the build's target made empty): after the edit, "the library's
    description does not end with '), commit … with uncommitted edits'";
  - the installed archive left with `ranlib`'s time: "a build with nothing changed in the source wrote the
    files above" (`libmlxf.a`, `parent_program`);
  - make's flags left in the inner build's environment: `make[4]: warning: -jN forced in submake: disabling
    jobserver mode.`;
  - the record file named as the target's product: CMake's warning at `CMakeLists.txt`'s install line.
- The first form of the new case put the edit and the new file in one step and passed with the record taken at
  the configure only, because a new file makes the library configure again. They are two steps now, and the
  build after the commit waits a second: make on macOS compares whole seconds, and a build that followed the
  last link within the second linked nothing.
- `./compile_debug.sh`: from scratch, no warning, the static gate and 15 of 15 fast entries passed;
  `mlxf_test_exec test=unit_core`: 269 assertions, 269 passed.
- `scripts/release_gate.sh --allow-dirty`: **passed** (16:06:58, 216 s): `RELEASE GATE PASSED: b449d00-dirty
  (mlx-fortran 0.1.0, mlx-c 0.8.0), Debug and Release, on Apple M5 Ultra, 216 s`. Debug and Release from scratch
  with warnings as errors, no test reporting a skip, one GPU device opened; the install check on both; the
  embed check; the fetched check with both cases (its archive case says `no commit recorded`, its scratch
  repository's commits are named); the off-state check; no side effect in the snapshot. The two scripts'
  comments and one heading that name the check were reworded after this run; no command changed.

Left open, and whose it is:

- **Linux.** The record, the refresh and the check's new case are CMake, shell and git that every platform
  runs; the archive's time is macOS only. The Linux CI job ran the check at the next push (`863d7a9`) and all
  four Linux legs failed it: a build with nothing changed linked the parent's program again. GNU ld writes the
  dependency file CMake asks of it with the scratch path's space unescaped, so make looked for two files that do
  not exist; the parent now sets `CMAKE_LINK_DEPENDS_USE_LINKER OFF` (and the how-to says so), and the check
  passed on dell2 with GNU Fortran 15.2 and 14.2 (binutils 2.46, make 4.4.1) and again on the M5. The work
  site's list gains: `scripts/check_fetched.sh` passes there.
- **Ninja.** Not tried: this machine has none and SIMPLE builds with make. A parent that generates for Ninja
  must name the prefix's archive and module file as the refresh target's products.
- **The clone that follows `main`** (its fetch, the build without a network) is SIMPLE's, in its plan's Phase 1.

