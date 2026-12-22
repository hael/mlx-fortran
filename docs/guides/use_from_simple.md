# Using mlx-fortran from SIMPLE

This guide is for developers linking SIMPLE or another parent project to mlx-fortran.
See the [installed library guide](use_installed.md) for general requirements, devices,
precision and ownership, and the [API reference](../reference/api_reference.md) for signatures.

Build with GNU Fortran 14 or newer and CMake 3.25 or newer, with shared mlx-c available as described in
[the setup guide](set_up_dev.md). The installed package records its producing compiler ID and full
version, the mlx-c version and the scaled dot-product attention signature.
`find_package(mlxf)` checks all three. The managed mlx-c commit `3a68346` takes 11 arguments and the
v0.8.0 tag takes 10. Both report 0.8.0.
Rebuild mlx-fortran when changing the compiler or mlx-c build. `mlxf.pc` reports version numbers
(`fortran_compiler_version`, `mlxc_version`) and cannot check the headers.
The examples pass `-DFORTLS=OFF` to keep the source tree and editor settings untouched.

Install into a separate prefix, then link the exported target:

```bash
cmake -S . -B build_consumer_release -DCMAKE_BUILD_TYPE=Release -DFORTLS=OFF
cmake --build build_consumer_release --parallel 2
bash scripts/run_fast_gate.sh build_consumer_release
cmake --install build_consumer_release --prefix "$HOME/local/mlxf" --component mlxf
cmake -S test/consumer -B /tmp/mlxf_consumer \
  -DCMAKE_Fortran_COMPILER="$(command -v gfortran)" \
  -Dmlxf_DIR="$HOME/local/mlxf/lib/cmake/mlxf"
cmake --build /tmp/mlxf_consumer --parallel 2
MLX_ENABLE_TF32=0 /tmp/mlxf_consumer/mlxf_consumer
```

Run the checks from a GPU-visible Terminal session. The explicit install check
`bash scripts/check_install.sh build_consumer_release` installs into a disposable prefix containing
spaces, builds and runs the consumer outside the repository, rejects a package config naming another compiler
version or another mlx-c version, checks that internal modules cannot be imported, and checks pkg-config
linking. It requires `pkg-config`. `--require-gpu` (the release gate's mode) makes a session without a GPU a
failure instead of a skip; `mlxf_consumer require-gpu` does the same for the consumer alone. `--keep`
retains its temporary directory and diagnostics. `scripts/release_gate.sh` runs
the install check on its Debug and its Release build, from a snapshot of the commit.

In an application whose project has enabled Fortran:

```cmake
find_package(mlxf CONFIG REQUIRED)
target_link_libraries(my_application PRIVATE mlxf::mlxf)
```

`mlxf::mlxf` supplies the installed module directory and discovers shared mlx-c and, when used by the
producer, OpenMP. By default the package looks for the recorded mlx-c first. If you move the pair,
set `MLXC_ROOT` to its new prefix. Keep `mlxf_deps.txt` with the pair. Moving requires matching
commits, backend, recipe, patch digests and attention signature in both records. Rebuild mlx-fortran
at the destination if either record lacks this information.
Keep the MLX and mlx-c shared libraries installed at runtime. CMake supplies the consumer build's
runtime search path. Applications that install their own executables should preserve dependency
search paths, for example with `CMAKE_INSTALL_RPATH_USE_LINK_PATH=ON`.

Before porting code, read the quickstart's [limits of the present library](quickstart.md#limits-of-the-present-library-and-what-to-write-instead):
unchecked indices, handle lists and long unevaluated loops each have a safe spelling there, run by `test/consumer/mlxf_example_user_safety.f90`.

The package installs a lifetime checker for your own sources, `<prefix>/share/mlxf/check_consumer.py` (Python 3.7,
standard library): it reports the handle forms gfortran leaks or copies bitwise (`[a, exp(b)]`, `v = exp(a)`,
`call mlx_view(exp(a), p)`, ...) with their file, line and safe spelling, and `--rules` lists what it cannot see.
In CMake, `mlxf_check_lifetime(my_application)` runs it on the target's sources before each build:

```cmake
find_package(mlxf CONFIG REQUIRED)
target_link_libraries(my_application PRIVATE mlxf::mlxf)
mlxf_check_lifetime(my_application)
```

Import only `mlxf` with an explicit `only:` list. The installation contains the static Fortran library,
`mlxf.mod`, CMake package files and pkg-config metadata. Internal, generated and test modules are private.
Project warning, debug and trap flags remain local to the library build.

For a build system using pkg-config, add `<prefix>/lib/pkgconfig` to `PKG_CONFIG_PATH` and use
`pkg-config --cflags --libs --static mlxf`. The `--static` flag supplies the Fortran archive's shared
mlx-c and optional OpenMP dependencies; mlx-c itself remains dynamically linked. The variables
`fortran_compiler_id`, `fortran_compiler_version` and `mlxc_version` record module and interface
compatibility. That build system must check them against its compiler and its mlx-c before compiling; the
CMake package performs both checks automatically.

Embedding instead of installing: a parent project may `add_subdirectory()` the library; its targets that link
`mlxf` see `mlxf.mod` alone (the build tree's `include/mlxf`), as an installed consumer does
(`scripts/check_embed.sh` builds and runs such a parent program and proves a private import refused).

## Fetched by the consumer's own build

With MLX enabled, SIMPLE builds mlx-fortran from its own clone of `main` using SIMPLE's compilers.
On both Mac and Linux it requests the MLX and mlx-c pair pinned by that checkout and keeps it
under `.deps/mlx`. Leave `MLXC_ROOT` unset to use that pair. On Apple silicon, install Xcode and
its Metal toolchain before the first build. Pixi supplies the build tools, and Xcode supplies
the Metal compiler.

To try a local checkout, including uncommitted edits, run this from the SIMPLE directory.

```bash
pixi run build -DSIMPLE_MLXF_SOURCE_DIR="$HOME/src/mlx-fortran"
```

`pixi run recompile` keeps that selection. A fresh `pixi run build` without the option returns
to SIMPLE's clone. On a Linux node with a driver supporting CUDA 13, SIMPLE automatically
selects the CUDA environment. To select it explicitly, use `pixi run -e cuda build` with the same options.

### A pinned release

A parent project can also pin a release archive by its SHA-256, verify and extract it at configure time,
then build and install the library in a persistent cache. The parent finds the package in that prefix.

```cmake
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${source}" -B "${scratch}" -DCMAKE_BUILD_TYPE=Release
    -DBUILD_TESTS=OFF -DFORTLS=OFF "-DMLXF_DEPS_ROOT=${deps}" "-DCMAKE_INSTALL_PREFIX=${prefix}"
    -DCMAKE_INSTALL_LIBDIR=lib "-DCMAKE_Fortran_COMPILER=${CMAKE_Fortran_COMPILER}"
    "-DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}" RESULT_VARIABLE status)
execute_process(COMMAND "${CMAKE_COMMAND}" --build "${scratch}" --parallel RESULT_VARIABLE status)
execute_process(COMMAND "${CMAKE_COMMAND}" --install "${scratch}" --component mlxf RESULT_VARIABLE status)
find_package(mlxf CONFIG PATHS "${prefix}" NO_DEFAULT_PATH)
target_link_libraries(my_application PRIVATE mlxf::mlxf)
```

- `MLXF_DEPS_ROOT` is the dependency directory: where the library keeps the MLX and mlx-c it builds itself, the
  archives it fetched for them, and their logs. In a checkout it is `.deps`; an extracted archive goes with the
  build tree, so the parent names a directory of its own (for SIMPLE, under its `.deps`) and MLX is built once.
- SIMPLE sets `MLXF_OWN_MLX=ON` for its normal build, which selects the pinned native backend.
  If you explicitly name a shared installation with `MLXC_ROOT`, SIMPLE passes that prefix instead.
  Use the default for production. The installed target supplies mlx-c, OpenMP and any CUDA link requirements.
- The library in Release without tests builds in about ten seconds; MLX itself, where it must be built, in one
  to about ten minutes by its backend, once.
- The parent keys its cache by the system and the Fortran compiler's version, because a module file is the
  compiler's: the package refuses another.

`scripts/check_fetched.sh` writes such a parent project in full (the pin, the recipe, the logs of each step) and
proves it from an archive of the tree: the extracted source is not written to, the parent's program runs, and a
second build tree of the parent builds nothing of the library.

### A source that moves

SIMPLE follows mlx-fortran's `main` or a local checkout, including uncommitted edits.
That source tree pins MLX and mlx-c. The parent project refreshes mlx-fortran at each build.

- **At the configure** the three steps above run on the source directory, with the library's build tree in the
  cache beside its prefix instead of in the parent's build tree. They build what changed, so a second build
  tree of the parent builds nothing. A recipe beside it (source directory, compilers, dependency directory)
  starts the library's build afresh when one of those changes.
- **At every build** a target the parent's programs depend on builds and installs the library again:

  ```cmake
  add_custom_target(mlxf_refresh
      COMMAND "${CMAKE_COMMAND}" -E env --unset=MAKEFLAGS --unset=MFLAGS --unset=MAKELEVEL
              "${CMAKE_COMMAND}" --build "${library_build}" --parallel "${jobs}"
      COMMAND "${CMAKE_COMMAND}" --install "${library_build}" --component mlxf VERBATIM)
  add_dependencies(my_application mlxf_refresh)
  ```

  With nothing changed it compiles nothing, leaves every file of the prefix with its time, and nothing of the
  parent is built again. After an edit it compiles what the edit reaches and the parent's programs are linked
  again; they are compiled again only when the library's interface changed, because `mlxf.mod` is rewritten
  only then. A new source file, as a pull brings, is found by the library's build itself.
- **The inner build is a make of its own.** Given the outer make's flags it warns at every build that it leaves
  the outer job server, so the flags are taken out of its environment and it gets its own job count.
- **Which commit runs.** The library reads its source commit at every build.
  `mlxf_build_description()` ends with `commit <12 hexadecimal digits>`, with
  `with uncommitted edits` where the tree had any (a file git neither tracks nor ignores counts, since sources
  are globbed), or with `no commit recorded` for an extracted archive. The package gives the parent's
  configure the same as `mlxf_SOURCE_COMMIT` (the full hash) and `mlxf_SOURCE_DIRTY`. A program's log and a
  benchmark's record should carry the description, which is the linked library's own.
- **Two facts of macOS** that the library's build takes care of and a parent need not: CMake's install runs
  `ranlib` on an installed archive even when it installed nothing, which would have every program linked again
  after every refresh, so the library's install gives the archive the time of the build's back; and Apple's
  clang and GNU Fortran can default to different deployment targets. The build targets the same macOS
  release for both C and Fortran, using `CMAKE_OSX_DEPLOYMENT_TARGET` if specified, otherwise the
  system's major release.
- **One fact of Linux** that is the parent's: GNU ld writes the dependency file CMake asks of it at a link with
  a path's spaces unescaped, so where the cache's path holds a space make looks for two files that do not exist
  and links every program again at every build. `set(CMAKE_LINK_DEPENDS_USE_LINKER OFF)` after the parent's
  `project()` leaves CMake's own link dependencies, which name the library's archive correctly.
- **One limit:** the make of macOS compares whole seconds. A build that follows another within the same second
  sees nothing to link; a person does not do that, a script must wait a second.

`scripts/check_fetched.sh` proves all of it on a copy of the tree made a git repository in its scratch
directory: the commit named, nothing built or touched when nothing changed, an edit and then a new file compiled
and linked at the parent's build, the edits reported and then the new commit, no warning from any build, and
nothing written into the source directory.

The consumer exercises array transfer, `exp(-matmul(a,b))`, checked copy-out and explicit handle release
on CPU and GPU. The examples beside it are the documents' programs: `mlxf_example_first.f90` (the README's),
`mlxf_example_differences.f90` (the dtype-and-result table of the [quickstart](quickstart.md), which also
lists what the caller must do and what the library enforces) and `mlxf_example_errors.f90` (a status, the named
owner of a view, the three device sessions). Follow the [binding contract](../reference/binding_contract.md)
for ownership, supported expressions and the one-submitting-thread rule.

## Whether a part can use the GPU

Check device availability before allocating arrays. The installed-consumer check exercises
`gpu_usable` in [the errors example](../../test/consumer/mlxf_example_errors.f90), which
shows the four steps below and returns a reason on failure.

To share compiled CUDA kernels across processes, make `call mlx_set_kernel_cache_dir(dir, status=st)`
the first library call, before the probe. The [kernel cache](../reference/binding_contract.md#the-compiled-kernel-cache-on-cuda)
requires a compatible MLX build and a private directory.

1. **A GPU device opens:** `mlx_device_count(MLX_DEVICES%gpu) > 0`. It is 0 with a CPU-only MLX, on a node
   without a GPU, and in a headless or sandboxed session. Ask this before anything else: on a Metal or CUDA
   build without a device MLX cannot allocate at all, and the first operation that allocates stops.
2. **It can be selected:** `call mlx_set_default_device(MLX_DEVICES%gpu, status=st)`.
3. **It takes an upload and evaluates:** `call mlx_from_checked(h, m, st)` on a small array, a product
   `c = matmul(m, m)`, then `call mlx_to(r, c, status=st)`.
4. **Its driver compiles and runs a kernel:** `call k%new(spec, status=st)`, `call k%apply([m], outs, status=st)`,
   `call mlx_to(r, outs(1), status=st)`. A source is compiled at the first evaluation of its result, so the status
   that tells is the last one. A program whose kernels each have a graph form may run without this step's yes.

When a step fails, `mlx_last_error()` holds MLX's message, and that is what to print beside the route taken, for
instance "the GPU cannot be used: no GPU device opens in this session" or "the GPU cannot allocate or evaluate:"
followed by the message. The procedure leaves the default device as it found it.

SIMPLE selects one route for all parts. With `mlx=auto` it chooses the route once for the run.
After GPU selection, a part that cannot use the GPU stops with the reason. The master's map
reconstruction is a separate decision. If the card cannot hold it, reconstruction runs on the CPU
even under `mlx=yes`, and the parts continue on the GPU.

A successful probe establishes that a small kernel can run. Each distinct source still
requires compilation, and a full-size upload can fail. Check `status` at both boundaries
and read `mlx_last_error()` before making another library call.

On a Mac a memory limit is not a refusal. `mlx_set_memory_limit` guides the allocator and unified memory pages
before it fails, so a part that would not fit is not told so by any call; size it from `mlx_peak_memory()` and a
budget. A buffer is refused only beyond `max_buffer_length` of `mlx_device_info_size`.

On CUDA, account for the memory of every process sharing the card. The NVIDIA driver library
is required to load the program. A CUDA build with no visible GPU cannot allocate on either
device. See [device selection](../reference/binding_contract.md#selecting-a-device) and
[recovery after an evaluation failure](../reference/binding_contract.md#recovering-after-evaluation-fails).

## Follow the implementation

See [Using the GPU in SIMPLE](simple_gpu.md) for the current interfaces, device code
and examples of keeping data resident across calculations.
