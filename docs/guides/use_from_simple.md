# Use the installed library from Fortran

The general guide is [how2use_installed.md](use_installed.md) (requirements, precision and devices, errors,
ownership, threads, costs) and every name is in the [API reference](../reference/api_reference.md); this page keeps the
installation details and the notes for an integration in SIMPLE.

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
to SIMPLE's clone. For SIMPLE's Linux CUDA environment, use `pixi run -e cuda build` with the
same options.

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

While the library and its consumer are developed together nothing is pinned: the parent builds a source
directory as it is (a clone that follows `main`, or a developer's checkout with its uncommitted edits) and
refreshes the library at every build. This is how SIMPLE takes it for now. The same parent project carries it:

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
- **Which commit runs** is the library's to say, since nothing is pinned. It reads its source's commit at every
  build, not at its configure: `mlxf_build_description()` ends with `commit <12 digits>`, with
  `with uncommitted edits` where the tree had any (a file git neither tracks nor ignores counts, since sources
  are globbed), or with `no commit recorded` for an extracted archive. The package gives the parent's
  configure the same as `mlxf_SOURCE_COMMIT` (the full hash) and `mlxf_SOURCE_DIRTY`. A program's log and a
  benchmark's record should carry the description, which is the linked library's own.
- **Two facts of macOS** that the library's build takes care of and a parent need not: CMake's install runs
  `ranlib` on an installed archive even when it installed nothing, which would have every program linked again
  after every refresh, so the library's install gives the archive the time of the build's back; and Apple's
  clang compiles for the release that runs while GNU Fortran links for the major release, so where clang is
  the parent's C compiler the library's one C source is compiled for the linker's target and the link prints
  no warning.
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

A program that has a CPU route asks once, at its start, whether this process can use the GPU, and takes the CPU
route with a line in its log when it cannot. The question is four checked calls, none of which can stop the
process; `gpu_usable` of `test/consumer/mlxf_example_errors.f90` is the sequence as one procedure, run by the
install check on every platform, and it can be lifted as it is:

A program whose parts are separate processes names the kernel cache before the question, as its
first call of the library: `call mlx_set_kernel_cache_dir(dir, status=st)`. On CUDA every process
otherwise compiles each custom kernel again, over a second a kernel
([binding contract](../reference/binding_contract.md#the-compiled-kernel-cache-on-cuda)).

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

In SIMPLE's terms: under `mlx=auto` a part calls the procedure when it starts and sets `l_mlx` from its answer;
under `mlx=yes` the same answer, when it is no, is the message the part stops with.

A GPU that is there may still refuse the device state of a class. For the polar calculator, what `new` does on
the device is upload the reference tiles, compile the tail and evaluate the tiles:

| Step of the calculator's `new` | What a refusal is |
| --- | --- |
| the reference tiles' upload (`mlx_from_checked`) | a status from `new` with "the reference tiles could not be uploaded:" and MLX's message; the workspace holds nothing |
| the fused tail's kernel object | a line in the log, and the compiled tail runs instead |
| the tiles' evaluation (`mlx_eval(..., status)`) | a status from `new` with its message; the workspace holds nothing |

After a status from `new` the calculator holds no device state and the library is usable: the part takes the CPU
route. What is not turned into a status is a failure inside a step that has started. A block's uploads use
`mlx_from` and its submissions `mlx_async_eval` without a status, so an allocation refused there, or a kernel
source the driver compiles only at the first block and rejects, stops the process: a step does not change route
half way. Step 4 above is what rules the second case out before a class is built.

On a Mac a memory limit is not a refusal. `mlx_set_memory_limit` guides the allocator and unified memory pages
before it fails, so a part that would not fit is not told so by any call; size it from `mlx_peak_memory()` and a
budget. A buffer is refused only beyond `max_buffer_length` of `mlx_device_info_size`.

On a CUDA card the same four steps apply, and these remain to be measured there, since nothing of this page
has run on NVIDIA: what an upload does when another process holds the card's memory (whether `mlx_from_checked`
returns a status, with the class memory, or the runtime ends the process); where a kernel source NVRTC rejects is
reported; what `mlx_device_count` and the selection return on a node without NVIDIA's driver, where the library
may not load at all; and whether a memory limit refuses there.

SIMPLE production integration needs its own reviewed performance verdict and integration plan. A future
integration should keep reference tiles and their lifecycle with the calculator; its build fetches and builds the
library as the section above describes and links the installed target. This guide establishes the generic package
interface.

## The shape an integration takes

The toys under `src/test/toys/` model the file layout a SIMPLE class has once it can run on MLX
(the toy-example policy of the maintainers' record sets it out): host files that import no MLX name, a glue
submodule `<unit>_mlx` beside each host unit that crosses to the device (its body under `#ifdef USE_MLX`, stubs
under `#else`), device modules behind one opaque component, and a backend chosen at `new`. The tables below are
the record an integration reads: what each toy file stands for in SIMPLE (read at `d354efee2`), and what each
mirrored host procedure gained. `scripts/toy_seam.txt` and `scripts/toy_mirror.txt` are the checked lists.

| Toy file (`src/test/toys/`) | Class | Stands for in SIMPLE |
| --- | --- | --- |
| `mlxf_toy_device_work.f90` | host | a new module: the abstract type a class holds its device state as |
| `mlxf_toy_polarft_calc.f90` | host | `src/main/pftc/simple_polarft_calc.f90`, which gains the component `ws(:)`, the member `l_mlx` and the "MLX" interface block |
| `mlxf_toy_polarft_core.f90`, `_memo.f90`, `_block.f90`, `_shiftmap.f90` | host | `simple_polarft_core.f90`, `_memo.f90`, `_block.f90`, `_shiftmap.f90`, each gaining guarded calls |
| `mlxf_toy_polarft_core_mlx.f90`, `_memo_mlx.f90`, `_block_mlx.f90`, `_shiftmap_mlx.f90` | glue | new submodules beside those four |
| `mlxf_toy_polarft_workspace.f90` and its submodules `_lifecycle`, `_score`, `_tail`, `_shiftmap` | device | a new module: the calculator's device state and kernels |
| `mlxf_toy_eul_prob_tab.f90` | host | `src/main/strategies/search/probabilistic/simple_eul_prob_tab.f90`, whose fill gains the MLX branch beside its OpenMP loop |
| `mlxf_toy_projector.f90`, `mlxf_toy_projector_pft_batch.f90` | host | `src/main/image/simple_projector.f90`, `simple_projector_pft_batch.f90` |
| `mlxf_toy_projector_mlx.f90`, `mlxf_toy_projector_pft_batch_mlx.f90` | glue | new submodules beside those two |
| `mlxf_toy_projector_workspace.f90` | device | a new module: the padded transform, the expanded cube, the gather's kernels, the bank handed to the calculator |
| `mlxf_toy_reconstructor.f90` | host | `src/main/volume/simple_reconstructor.f90` (with the members of `simple_rec_lattice.f90` it reads) |
| `mlxf_toy_reconstructor_mlx.f90` | glue | a new submodule beside it: the device forms of the operator, the adapter, the transfers |
| `mlxf_toy_reconstructor_workspace.f90` | device | a new module: the spectra, envelopes, mask and right-hand side |
| `mlxf_toy_pcg_solver.f90` | host | `src/main/opt/simple_pcg_solver.f90`, for the record `pcg_solver_outcome` (SIMPLE's host engine is not modelled) |
| `mlxf_toy_pcg_solver_mlx.f90` | device | a new module beside it: `pcg_operator` and `pcg_solve` on device vectors |

What each mirrored host procedure gained. "A guarded call" is `if( self%l_mlx ) call <name>_mlx(self, ...)`; where
the toy has no host route the other branch is a refusal.

| Host procedure | What it gained |
| --- | --- |
| `polarft_calc%new` | the backend from `params%l_mlx`; a guarded call that makes the two workspaces; on the host backend, the per-thread work of the block kernel |
| `polarft_calc%kill` | `kill` on each element of `ws(:)` before the deallocation |
| `vol_pad2ref_pfts_opt` | on the device route a guarded call that passes the projector's bank on as `class(device_work)`; the host route as in SIMPLE |
| `polarft_calc%memoize_refs`, `%memoize_ref_bins` | a guarded call each (the tiles and the memos of the device route); on the host backend SIMPLE's sums per angular bin |
| `polarft_calc%score_block_posterior` | a guarded call on the MLX backend; on the host backend SIMPLE's block kernel (no change of its dummy list) |
| `polarft_calc%new_shiftmap`, `%kill_shiftmap`, `%shiftmap_mode` | a guarded call each: on the MLX backend the maps are the rows of shifted particles and no other form; on the host backend SIMPLE's maps, unchanged |
| `eul_prob_tab%fill_tab_range` | one selection: the host branch calls `score_block_posterior` from inside `!$omp parallel do` over the blocks; the MLX branch submits and collects serially from one thread |
| `projector%new` | the backend (an optional `params`); a guarded call that makes the device state; a refusal on the host backend |
| `projector%get_cmat`, `%pad_fft`, `%expand_cmat`, `%is_expanded`, `%kill_expanded` | a guarded call each |
| `projector%kill` | `kill` on `ws` before the deallocation |
| `fproject_polar_batch_opt` | a guarded call that projects on the device and copies the bank to `pfts_refs` |
| `reconstructor%new` | the backend (an optional `params`); a guarded call that makes the device state and sends the envelopes; a refusal on the host backend |
| `reconstructor%set_window_sphere` | a guarded call that sends or clears the hard support |
| `reconstructor%end_accum` | two guarded calls: the right-hand side with a view of the raw density for the host's statistics, and the finalisation's wait; its private steps `update_lambda_from_density`, `finalize_density_accum`, `finalize_khat` and `calibrate_kernel` one each |
| `reconstructor%mask_mul`, `%apply_normal`, `%apply_normal_kernel`, `%apply_precond`, `%dot_real_volume` | SIMPLE's host arrays kept; a guarded call each, whose glue sends the volume, applies the device form and brings the result back (in an integration these keep their host bodies, and the solve alone crosses) |
| `reconstructor%solve_accum` | a guarded call: the start sent, the device engine run through the glue's adapter, the solution brought back unless the solve is given up; the window at the start and at the exit stays host code |
| `reconstructor%kill` | `kill` on `ws` before the deallocation |

The build without MLX is `test/offstate/` (`scripts/check_toy_offstate.sh`): the same host and glue files without
`USE_MLX` and without the library.
