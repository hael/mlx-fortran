# Set up mlx-fortran for development

Start with [the toolchain](#1-toolchain) and [the build commands](#3-build-and-test). On Linux, use
the platform instructions for [CPU-only MLX](#7-linux-cpu-only) or [CUDA](#8-linux-with-cuda-nvidia).
For a program that uses an existing installation, see [Use the installed library](use_installed.md).

## 1. Toolchain

You need CMake 3.25 or later, GNU Fortran 14 or later, and Python 3.7 or later. The compile scripts
select the newest versioned GNU Fortran on your path. In Pixi they respect the environment's
Fortran compiler when it sets `FC`. On Apple silicon, install the command line
tools and use GNU Fortran 15 or newer for the full test suite. GNU Fortran 14.4 builds the library on
macOS, but has known problems compiling and linking some testers. GNU Fortran 14.3 has passed the
suite on Linux.

On a Mac with Homebrew:

```bash
xcode-select --install
brew install gcc cmake pkgconf fftw
```

`pkgconf` supplies `pkg-config` for the installed-consumer check. Single-precision FFTW enables
the host transforms in the toys and workflows. It is an optional dependency of the test executable.

Inside Pixi, test builds compile FFTW 3.3.11 with `-O3 -fno-fast-math` and link its single-precision
and pthreads archives directly. The first build needs curl and access to www.fftw.org. For an
offline build, place `fftw-3.3.11.tar.gz` in `downloads/` under `MLXF_DEPS_ROOT` (default `.deps/`).
The build verifies the archive's SHA-256 and reuses the compiled libraries across clean builds.
Outside Pixi, the existing FFTW search applies. With `-DBUILD_TESTS=OFF` no FFTW is needed.

## 2. MLX and mlx-c

This checkout pins MLX **0.32.5** and mlx-c commit `3a6834635226a4c3d72135ade8a5cbc8fd2cfd76`.
The commit and the older v0.8.0 tag both report **0.8.0**. The commit uses the 11-argument
attention call. Rebuild installed consumers when changing pairs. CMake needs the shared mlx-c library and its
package configuration. By default it reuses or builds the pinned pair for the native backend.
Missing build tools stop the configure. The configure log and `build/mlxf_dependencies.txt` show
the selected paths, backend, attention argument count and whether the pair matches the pin.

| Goal | Build option |
| --- | --- |
| Use the pinned pair | Leave `MLXC_ROOT` unset. CMake verifies downloaded archives and checks the dependency record on reuse. |
| Use the pinned CPU build on any machine | `-DMLXF_BUILD_MLX=CPU -DMLXF_REQUIRE_GPU=OFF` with no root set |
| Use a specific shared installation | `-DMLXC_ROOT=/path/to/prefix` selects only that prefix, containing `share/cmake/MLXC`. An invalid root fails. |
| Use Homebrew | Install compatible shared libraries with `brew install mlx-c` and pass `-DMLXC_ROOT="$(brew --prefix)"`. |
| Search installed packages without downloading or rebuilding | `-DMLXF_BUILD_MLX=OFF` with no root searches existing installations, including Homebrew. |
| Restrict a parent build to its own pinned pair | `-DMLXF_OWN_MLX=ON` ignores `MLXC_ROOT` and system packages. Adding `-DMLXF_BUILD_MLX=OFF` requires the selected managed pair to exist already. |

For a Metal source build, install Xcode and the Metal Toolchain under Settings > Components.
Run `scripts/build_mlx_deps.sh --check-metal` to check the same compiler the build uses.
When `xcode-select -p` points to the standalone Command Line Tools, the build uses
`/Applications/Xcode.app` for MLX only, as SIMPLE does. It leaves the system selection alone.
An explicit `DEVELOPER_DIR` or a separately selected Xcode takes precedence.
Command Line Tools suffice for using the Homebrew
libraries and building mlx-fortran. Custom Metal kernels compile at runtime through Metal.
Xcode is also needed for Instruments profiling and viewing GPU captures.

### Building the pinned dependencies

The automatic build uses `.deps/install` for Metal, `.deps/install-cuda` for Linux with an NVIDIA
driver, and `.deps/install-cpu` for CPU-only Linux. The logs are in `.deps/build_mlx_<backend>.log`.
The CPU option uses `.deps/install-cpu` on macOS too.
`-DMLXF_DEPS_ROOT=<dir>` puts all of it (the three prefixes, the fetched archives, the logs) in another
directory than the checkout's `.deps`; a project whose build fetches the library sets it
([embedding in SIMPLE](use_from_simple.md)).

The automatic dependency build uses the Python interpreter CMake selected. If the system
`python3` is too old, you can select a newer interpreter with
`./compile_clean.sh -DPython3_EXECUTABLE=/path/to/python3.11`.

You can also run `scripts/build_mlx_deps.sh` directly. It reads the pinned refs from local clones
if available, or uses the archives in `.deps/downloads`. Pass `mlx=` and `mlxc=` to select other
clones or archives. It looks for Python 3.7 or newer on `PATH`, including versioned commands
such as `python3.11`. Use `python=/path/to/python3.11` to select one explicitly.
Use `prefix=` for the installation and `work=` for scratch space. The script
recreates its scratch directory on every run. Run it with `--help` for all options.

CMake checks the downloaded archives against the SHA-256 values in `CMakeLists.txt`. MLX's own
configure step can still need network access for its dependencies. Later builds reuse the
installation as long as its `mlxf_deps.txt` records the pinned refs, backend, and build recipe.
The script applies the patches of the pinned MLX tag in `scripts/patches/` and lists them, with
their checksums, in the same record.
When the record is missing or out of date, CMake rebuilds the prefix and replaces it after a
successful build. To try a different pair, set `mlx_ref=` and `mlxc_ref=` with a separate `prefix=`,
then select that prefix with `MLXC_ROOT`.

When updating the project pin, compare the archive trees with their source commits before recording the
new checksums. Update CMake, the dependency script, and CI together. The static gate checks that
they agree.

## 3. Build and test

Run these commands from the repository root:

```bash
./compile_debug.sh -DMLXF_WERROR=ON
./recompile.sh
./compile_clean.sh -DMLXF_WERROR=ON
```

Start with Debug for runtime checks, use `recompile.sh` after edits, and use the clean Release
build before handing over a change. The clean scripts recreate `build/`. Keep evidence you
want to retain outside that directory.

The build scripts run the static and fast test gates before installing. Use `--jobs N` to limit
parallel compilation, or `--exclude-tests` for a library-only build. Pass CMake options as
`-DNAME=value`. Use `-DFORTLS=OFF` for downstream or offline builds where you do not need the
editor integration.

```bash
build/bin/mlxf_test_exec test=list
build/bin/mlxf_test_exec test=unit_core device=cpu
build/bin/mlxf_test_exec test=unit_kernels suite=cartft_calc device=all
build/bin/mlxf_test_exec expect_aborts object_contracts
scripts/run_fast_gate.sh build
```

If the build completed but a test prevented installation, use `build/test/mlxf_test_exec`.
Use `test=list` to find areas and sub-suites, and `device=cpu|gpu|all` to select devices.
The default is `all`. The test policy in the maintainers' record (the `AI_notes` folder) describes the gate
environment, device skips, and larger named checks. The named `unit_core suite=recovery_half`
allocates half the GPU's maximum buffer length on each tested device. Check its memory cost
before using it.

`MLXF_REQUIRE_GPU` defaults to ON on Apple silicon and for a CUDA build. Leave it on when
validating the GPU. When no GPU opens, the tests stop before they start with one failure
that says what the GPU needs and how to build a suite that tests the CPU. A CUDA build
also warns at configure time when the NVIDIA driver is too old for the CUDA release MLX
was built with (a CUDA 13 MLX needs a driver whose `nvidia-smi` shows CUDA 13). For a
CPU-only build, for example:

```bash
scripts/build_mlx_deps.sh --cpu-only
./compile_clean.sh -DMLXC_ROOT="$PWD/.deps/install-cpu" \
  -DMLXF_REQUIRE_GPU=OFF -DMLXF_WERROR=ON -DFORTLS=OFF
```

For a consumer smoke test, run `scripts/check_install.sh` with the dependency prefix the
installation was built against. The install provides `mlxf.mod`, the library, CMake and
pkg-config metadata, and the consumer lifetime checker. Follow the
[installed-library guide](use_installed.md) for linking a program.

## 4. Claude Code

With `FORTLS=ON` (the default), the build installs `fortls` under `build/tools/fortls` and
registers its Claude Code plugin for the checkout. A failed download produces a warning.

The tracked `.claude/settings.json` holds what this repository shares with SIMPLE and XEMA: the Git
commands a session may not run (`git push` among them) and a hook that runs the static gate when a
session ends a turn on a changed tree. Keep your own command permissions in
`.claude/settings.local.json`. The project conventions are in [AGENTS.md](../../AGENTS.md), and
`REVIEW.md` at the top of the repository says what a review weighs. The same repository rules apply
when building and testing from a terminal.

A session never pushes. When it commits, the commit message ends with the line
`Review-before-push: none`, or with what you should read before pushing and why.
`scripts/house/push_review.py list` shows these marks for the commits that are not pushed yet. To
have git show them when you push, and refuse a session's commit without the line, run once in the
clone:

```shell
git config core.hooksPath scripts/house/githooks
```

## 5. Unattended runs (arun)

Use the `SETUP.md` and `templates/generic` in the `agent_runs` checkout. The repo's
[skill for agent runs](../../.github/skills/mlxf-agent-runs/SKILL.md) covers preparing, launching,
and reviewing runs. The run plan supplies source pins, machine-specific settings, and the
allowed file table. Use a machine with the device the run needs.

## 6. New Mac for a run

Build and test from a session with access to the Metal GPU. Check that `unit_core` reports a GPU
and prints its name and architecture. For a release check, use:

```bash
scripts/release_gate.sh
```

First build the pinned Metal pair. The gate requires its record at `.deps/install/mlxf_deps.txt`
or in the prefix named by `MLXC_ROOT`. It never searches for a system package.
The release gate builds a snapshot of the current commit in Debug and Release, requires the GPU,
and checks for skips and compiler warnings. It expects a Git checkout with clean tracked files.
Use `--allow-dirty` to check proposed changes in the working tree. If you only have a source
export, configure separate Debug and Release builds with `BUILD_TESTS=ON`, `MLXF_REQUIRE_GPU=ON`,
`MLXF_WERROR=ON`, and `FORTLS=OFF`. Run the fast gate on each and inspect the CTest log for skips.

For benchmarks, use [the workflow guide](run_workflows.md). Set `MLX_ENABLE_TF32=0` before
launch to request full float32 matrix products, as CTest does. When checking Metal NAX dispatch,
record the macOS version and GPU architecture and inspect a trace of the actual operation.
The [runtime description](../reference/binding_contract.md#floating-point-precision) reports
capabilities and environment settings. It cannot identify the kernel used by an operation.

## 7. Linux, CPU only

On Ubuntu, install GNU Fortran 14 or newer and the C/C++ and numerical dependencies:

```bash
sudo apt install gcc g++ gfortran cmake python3 pkg-config \
  libopenblas-openmp-dev liblapacke-dev libfftw3-dev
./compile_clean.sh -DMLXF_WERROR=ON -DFORTLS=OFF
```

Check that the compiler and CMake meet the minimum versions in section 1. On a machine without
an NVIDIA driver, the automatic dependency build uses CPU-only MLX. CTest runs the CPU device
checks and reports skips for tests that require a GPU. Run `scripts/ci_linux_job.sh Debug gfortran-15`
(or `Release`) to reproduce the Linux CI job, including the embedding and off-state checks.
On macOS, `scripts/ci_cpu_job.sh` runs the CPU-only build, fast gate, and installed-consumer check.
CI also builds against Metal on macOS. The hosted jobs do not exercise a physical GPU.

MLX can compile CPU graph kernels with `g++` at runtime and load them from its cache under
`TMPDIR`. If `/tmp` is mounted `noexec`, run the test executable with a `TMPDIR` on a
filesystem that allows loading those objects. CTest on Linux uses `.deps/tmp` for this reason.
On RHEL 8, put a Python 3.7 or newer interpreter on your path for scripts run by hand.

## 8. Linux with CUDA (NVIDIA)

For the pinned pair, use CUDA 12.8 or newer up to 13.x, except 13.1, which MLX 0.32.5 refuses, and
cuDNN 9 for the selected CUDA major. The driver must support the toolkit (CUDA 13 needs driver 580 or
newer). The dependency script selects a compatible host C++ compiler, the newest GCC that the
toolkit's `crt/host_config.h` accepts (GCC 14 for CUDA 12.8 and 12.9, GCC 15 for 13.0 and 13.2),
independently of mlx-fortran's GNU Fortran.
The tested hardware, driver and software versions are listed in the maintainers' record (the `AI_notes` folder).

On a host with the driver, the first build can discover the toolkit and cuDNN through the shell,
system paths, or the site's module and software directories. For an explicit build, for example
on an RTX-class Blackwell host:

```bash
scripts/build_mlx_deps.sh --cuda --cuda-arch 120a
./compile_clean.sh -DMLXF_REQUIRE_GPU=ON -DMLXF_WERROR=ON -DFORTLS=OFF
```

Use `CUDA_HOME` to select the toolkit, `cudnn=/path/to/cudnn` for an unpacked cuDNN, or
`host_cxx=/path/to/g++` to override the host compiler. The script prints the paths it selected
and records the versions and architectures in `.deps/install-cuda/mlxf_deps.txt`. On a build
host without the target GPU, specify the architecture explicitly (`100a` for B200 or GB200,
`120a` for RTX Blackwell, or `'100a;120a'` for both).

On Linux, the CUDA build uses `ldd` on `libmlx.so` to find the libraries the system loads.
This lets a compiler in a Pixi environment link against the host's NVIDIA driver and BLAS
while keeping the environment's C++ runtime. The Fortran compiler's own library directories
come before the system's, so a program's other libraries from the environment link against
the environment's copies of what they need. The CMake target and `pkg-config --static`
supply the link paths automatically. There is no need to add system directories to
`LD_LIBRARY_PATH`. For runtime kernel compilation, the build also looks for the CUDA
headers in the toolkit's `targets/<architecture>-linux/include` directory when they
are absent from `include`.

A host without NVIDIA's `libcuda.so.1` can link a build for inspection by passing both
`-DMLXC_ROOT="$PWD/.deps/install-cuda"` and
`-DMLXF_CUDA_STUB_DIR="$PWD/.deps/install-cuda/cuda-stub"` to CMake. This is a build-only setup.
Use `scripts/check_cuda_sources.sh --help` to compile kernel sources with NVRTC without a GPU.
Use `scripts/cuda_session.sh --gate` on the GPU host for release validation. Set
`CUDA_VISIBLE_DEVICES` when you need to select a card.

If CUDA 12.x fails to compile the system math headers with glibc 2.41 or later, the dependency
script diagnoses the declaration mismatch and prints the header fix for the toolkit owner.
CUDA 13.0 includes the fix. For runtime problems, check the selected toolkit paths and NVRTC
logs. Kernel compilation uses the toolkit headers and `libnvrtc-builtins`. MLX caches its own
kernels under `TMPDIR`. Custom kernels are cached only in a directory that `MLX_PTX_CACHE_DIR`
names: CTest names `.deps/tmp/kernel_cache`, and a program calls `mlx_set_kernel_cache_dir`
([binding contract](../reference/binding_contract.md#the-compiled-kernel-cache-on-cuda)).
Remove the directory to time a cold start.

The pinned CUDA build has no expected test failures. The separate reproject workflow
comparison can still miss its bound on one sample on Blackwell. Record the FFTW build
when comparing results. Fast math in a prebuilt FFTW can shift the CPU reference for this check.
