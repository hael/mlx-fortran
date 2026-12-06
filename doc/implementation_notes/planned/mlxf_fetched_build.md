# The library fetched and built by SIMPLE's build

Roadmap rank 2t. Base: `6db1f8a` with the working tree of 2026-12-06 (the joint search's result and its records,
not committed yet). Done in the session of 2026-12-06 on the M5, not by an agent run; this note is its plan and its
record. Machines: the M5 (macOS, gfortran 16.2.0, CMake 4.5.1, Homebrew's MLX 0.32.4 and mlx-c 0.8.0, and the
checkout's own CPU-only pair in `.deps/install-cpu`).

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
   in Progress, "After the walk-through".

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
| `doc/how2s/how2use_from_simple.md`, `doc/how2s/how2set_up_dev.md`, `doc/architecture_principles.md` | the fetched way, the setting, the register's entry | 1 |
| `doc/implementation_notes/planned/mlxf_roadmap.md`, `doc/implementation_notes/README.md`, `doc/history/2026-12.md` | rank 2t, decision 24, the index, the day's entry | 1 |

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
is fine, let's go with that". What this note's subject still owes SIMPLE's plan, none of it built yet:

- **A parent whose source moves:** the recipe of `scripts/check_fetched.sh` proves an archive built once. The
  same parent must also take a source directory, rebuild the library when a source changed and do nothing when
  none did, at the parent's build and not only at its configure. The check gains that case.
- **The commit in the record:** the installed package says which commit it was built from and whether its tree
  had uncommitted edits, so that SIMPLE's log and BENCH record can name it without a pin.
