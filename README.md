# mlx-fortran

A Fortran interface to [MLX](https://github.com/ml-explore/mlx), Apple's array framework for the unified memory of
Apple silicon, through [mlx-c](https://github.com/ml-explore/mlx-c), in Fortran's view (column-major, 1-based). The
arithmetic is MLX's: integer `/` is true division, `matmul` of integers stops, scalars are weak ([quickstart](doc/quickstart.md)).

<!-- example: test/consumer/mlxf_example_first.f90 -->
```fortran
!@descr: the README's first program: two arrays, exp(-matmul(a, b)) on MLX's default device, copied back with a status
program mlxf_example_first
use, intrinsic :: iso_fortran_env, only: real32
use mlxf, only: mlx_array, mlx_from, mlx_to_alloc, matmul, exp, mlx_last_error, mlxf_runtime_description
implicit none
type(mlx_array)           :: a, b, c
real(real32)              :: x(2, 3), y(3, 2)
real(real32), allocatable :: z(:,:)
integer                   :: status
x = reshape([1., 2., 3., 4., 5., 6.], shape(x)) / 10.
y = 0.5
a = mlx_from(x)                         ! a copy in MLX, still a (2, 3) array in Fortran's view
b = mlx_from(y)
c = exp(-matmul(a, b))                  ! a lazy graph: nothing is computed yet
call mlx_to_alloc(z, c, status=status)  ! evaluates on the default device, then copies into z
if( status /= 0 )then
    write(*,'(a)') 'mlxf_example_first: '//mlx_last_error()
    error stop 1
endif
write(*,'(a)') mlxf_runtime_description()
write(*,'(2f10.6)') transpose(z)
! MLX's GPU may multiply float32 matrices at reduced precision (TF32) unless MLX_ENABLE_TF32=0
if( .not. all(abs(z - exp(-matmul(x, y))) <= 1.e-3) ) error stop 'mlxf_example_first: wrong values'
end program mlxf_example_first
```

Build and install it (GFortran 14+, CMake 3.25+: `brew install gcc cmake mlx-c`), then compile that program:

```bash
cmake -S . -B build_release -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DFORTLS=OFF
cmake --build build_release --parallel
cmake --install build_release --prefix "$PWD/install"
cmake -S test/consumer -B build_examples -Dmlxf_DIR="$PWD/install/lib/cmake/mlxf"
cmake --build build_examples --target mlxf_example_first && build_examples/mlxf_example_first
```

Next: [quickstart](doc/quickstart.md), [installed use](doc/how2s/how2use_installed.md) (requirements, precision, errors,
ownership, threads, costs), the [API reference](doc/api_reference.md), [consumer](test/consumer/mlxf_consumer.f90),
[contributing](CONTRIBUTING.md); SIMPLE's integration notes: [how2use_from_simple](doc/how2s/how2use_from_simple.md).

**Before relying on it.** A few uses of the present library give a wrong answer, crash or leak without an
error: indices outside the array (check untrusted ones with `mlx_check_indices`), a function result inside a list of
handles (`[a, exp(b)]`; the installed `share/mlxf/check_consumer.py` reports such forms), long loops that never
evaluate. The quickstart's
[limits](doc/quickstart.md#limits-of-the-present-library-and-what-to-write-instead) give the safe spelling of each,
in a program the consumer check runs.

## What it is for

MLX builds lazy graphs of array operations and runs them on the CPU or the GPU of an Apple-silicon Mac
without copying data between the two. mlx-fortran expresses that model in Fortran's own terms:
column-major arrays, 1-based dimensions and indices, `matmul`, `sum` and `exp` that work on device arrays,
and handles whose lifetime the compiler manages. It is developed first for
[SIMPLE](https://github.com/hael/SIMPLE), the cryo-EM package, and its first kernels are SIMPLE's, but it
does not depend on SIMPLE.

## The Fortran view

- **Memory order and indices.** Shapes, dimensions, indices and positions are Fortran's: column-major and
  1-based. Translating to MLX's row-major, 0-based world is the library's job, never the user's.
- **Lifetime.** `type(mlx_array)` holds a counted MLX handle. Assignment adds a reference and finalization
  releases it. A few expression forms that gfortran fails to finalize are listed as unsupported, with
  reproducers in [`doc/compiler_issues/`](doc/compiler_issues/). `mlx_live_count()` reports handles still
  alive.
- **Evaluation.** Operations build a graph; `mlx_eval`, `mlx_async_eval`, `mlx_to`, `mlx_to_alloc` and
  `mlx_view` run it. `mlx_alloc` and `mlx_view` share memory with Fortran without a copy.
- **Borrowing.** `mlx_view(w, p)` points `p` at the storage of a named `mlx_array` `w`, valid while `w` is
  unchanged. Never view an expression (`mlx_view(exp(a), p)`): its result dies at the end of the statement
  and `p` dangles. Assign it first: `w = exp(a)`, then `call mlx_view(w, p)`.
- **One thread, one error handler.** Build and evaluate graphs from one thread; a library call inside an
  OpenMP parallel region stops. At its first call the library installs a process-wide mlx-c error handler
  that records MLX's messages; a program that installs its own handler takes those errors from the library.
- **Errors.** An error MLX reports while a graph is built is a program error and stops with
  `error stop 86`. The procedures that run a graph or move data take an optional `status`, and
  `mlx_last_error()` has MLX's message. MLX's exceptions never cross into Fortran.
- **Kinds and devices.** Transfers take eight kinds: `real32`, `real64`, `complex(real32)`, `int8`, `int16`,
  `int32`, `int64` and `logical(c_bool)`. The default device is the GPU (`MLX_DEVICES%gpu`); float64 runs only
  on the CPU, as in MLX. A CPU-only MLX (`mlx_metal_is_available()` and `mlx_cuda_is_available()` false) runs on
  the CPU device alone; a CUDA build of MLX has an NVIDIA GPU for its GPU device (first run on one Blackwell card;
  three assertions of the test gate fail there).

The full contract is [`doc/policies/binding_contract_policy.md`](doc/policies/binding_contract_policy.md).

## What is in `mlxf`

| area | names |
| --- | --- |
| arrays | `mlx_array`, `mlx_from`, `mlx_to`, `mlx_to_alloc`, `mlx_item`, `mlx_view`, `mlx_alloc`, `mlx_is_live`, `mlx_astype`, `mlx_copy`, `mlx_zeros`, `mlx_ones`, `mlx_full`, `mlx_zeros_like`, `mlx_ones_like`, `mlx_full_like`, `mlx_arange`, `mlx_linspace`, `mlx_identity`, `mlx_eye`, `mlx_tri`, `mlx_meshgrid`, `mlx_bartlett`, `mlx_blackman`, `mlx_hamming`, `mlx_hanning` |
| evaluation | `mlx_eval`, `mlx_async_eval`, `mlx_synchronize` (every device, or one `mlx_stream`) |
| operators | `+ - * / **`, `< <= > >= == /=`, `.and. .or. .not. .eqv. .neqv.` on arrays and scalars |
| elementwise | `abs`, `exp`, `sqrt`, `log`, `log10`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`, `erf`, `floor`, `ceiling`, `aint`, `modulo`, `min`, `max`, `merge`, `real`, `aimag`, `conjg`, `cmplx`, `mlx_round`, `mlx_sign`, `mlx_sigmoid`, `mlx_square`, `mlx_reciprocal`, `mlx_rsqrt`, `mlx_expm1`, `mlx_log1p`, `mlx_log2`, `mlx_erfinv`, `mlx_degrees`, `mlx_radians`, `mlx_logaddexp`, `mlx_floor_divide`, `mlx_divmod`, `mlx_clip`, `mlx_nan_to_num`, `mlx_stop_gradient` |
| tests and predicates | `mlx_isnan`, `mlx_isinf`, `mlx_isfinite`, `mlx_isposinf`, `mlx_isneginf`, `mlx_isclose`, `mlx_allclose`, `mlx_array_equal` |
| integers and bits | `iand`, `ior`, `ieor`, `not`, `shiftl`, `mlx_right_shift` (arithmetic) |
| shape and indexing | `reshape`, `transpose`, `mlx_permute`, `mlx_movedim`, `mlx_swapdims`, `mlx_squeeze`, `mlx_expand_dims`, `mlx_flatten`, `mlx_unflatten`, `mlx_atleast_1d`, `mlx_atleast_2d`, `mlx_atleast_3d`, `mlx_broadcast_to`, `mlx_broadcast_arrays`, `mlx_tile`, `mlx_repeat`, `mlx_pad`, `mlx_flip`, `cshift`, `mlx_concatenate`, `mlx_stack`, `mlx_unstack`, `mlx_split`, `mlx_slice`, `mlx_slice_update` (and `_add`, `_max`, `_min`, `_prod`), `mlx_take_along_dim`, `mlx_put_along_dim`, `mlx_take`, `mlx_gather`, `mlx_scatter` (and `_add`, `_max`, `_min`, `_prod`), `mlx_masked_scatter`, `mlx_searchsorted`, `mlx_unique`, `mlx_as_strided`, `mlx_bitcast`, `mlx_number_of_elements` |
| matrices | `mlx_diag`, `mlx_diagonal`, `mlx_trace`, `mlx_tril`, `mlx_triu` (diagonal k > 0 above the main diagonal of the Fortran matrix) |
| reductions | `sum`, `product`, `maxval`, `minval`, `all`, `any`, `count`, `maxloc`, `minloc`, `mlx_mean`, `mlx_median`, `mlx_var`, `mlx_std`, `mlx_logsumexp` (one dimension, a list or all; `keepdims`), `mlx_softmax` (`maxloc` and `minloc`: one dimension, or the whole array's subscripts) |
| scans and sorting | `mlx_cumsum`, `mlx_cumprod`, `mlx_cummax`, `mlx_cummin`, `mlx_logcumsumexp`, `mlx_diff`, `mlx_sort`, `mlx_argsort`, `mlx_partition`, `mlx_argpartition`, `mlx_topk` |
| products | `matmul` (batched), `mlx_addmm`, `mlx_gather_mm`, `mlx_block_masked_mm`, `mlx_segmented_mm` (products of chosen matrices, of masked blocks, of segments of the inner dimension), `mlx_inner`, `mlx_outer`, `mlx_kron`, `mlx_vecdot` (Fortran's `dot_product`, batched), `mlx_cross`, `mlx_tensordot`, `mlx_einsum` (subscripts in Fortran's dimension order), `mlx_hadamard_transform` |
| linear algebra | `mlx_inv`, `mlx_pinv`, `mlx_tri_inv`, `mlx_det`, `mlx_slogdet`, `mlx_cholesky`, `mlx_cholesky_inv`, `mlx_qr`, `mlx_lu`, `mlx_lu_factor`, `mlx_svd`, `mlx_eigh`, `mlx_eigvalsh`, `mlx_eig`, `mlx_eigvals`, `mlx_solve`, `mlx_solve_triangular` (a matrix is dimensions 1 and 2; these run on the CPU whatever the default device), `norm2`, `mlx_norm`, `mlx_norm_matrix` |
| convolutions | `mlx_conv1d`, `mlx_conv2d`, `mlx_conv3d`, `mlx_conv_general`, `mlx_conv_transpose1d`, `mlx_conv_transpose2d`, `mlx_conv_transpose3d` (input (C, W[, H[, D]], N); options in `mlx_conv_spec`, per spatial dimension, W first) |
| Fourier transforms | `mlx_fft`, `mlx_ifft`, `mlx_rfft`, `mlx_irfft`, `mlx_fft2`, `mlx_ifft2`, `mlx_fftn`, `mlx_ifftn`, `mlx_rfft2`, `mlx_irfft2`, `mlx_rfftn`, `mlx_irfftn` (the half-size dimension is the first listed), `mlx_fftshift`, `mlx_ifftshift`, `mlx_fftfreq`, `mlx_rfftfreq`, `MLX_FFT_NORMS` |
| random numbers | `mlx_random_seed`, `mlx_random_key`, `mlx_random_split`, `mlx_random_bits`, `mlx_random_uniform`, `mlx_random_normal`, `mlx_random_laplace`, `mlx_random_gumbel`, `mlx_random_truncated_normal`, `mlx_random_randint`, `mlx_random_bernoulli`, `mlx_random_multivariate_normal`, `mlx_random_categorical`, `mlx_random_permutation` (the sample's Fortran shape first; an optional `key`; categories and permutations one-based) |
| compilation | `mlx_function` (from a Fortran callback), `mlx_compile`, `mlx_enable_compile`, `mlx_disable_compile`, `mlx_set_compile_mode`, `MLX_COMPILE_MODES` |
| transforms | `mlx_value_and_grad` (a `mlx_grad_function`; positions among the inputs one-based), `mlx_vjp`, `mlx_jvp`, `mlx_custom_vjp`, `mlx_custom_function`, `mlx_checkpoint`, `mlx_stop_gradient`, `mlx_depends` |
| functions in files | `mlx_export_function`, `mlx_function_exporter` (several traces), `mlx_imported_function` |
| files | `mlx_save`, `mlx_load` (NumPy's `.npy`), `mlx_save_safetensors`, `mlx_load_safetensors`, `mlx_save_gguf`, `mlx_load_gguf`, `mlx_print_graph`, `mlx_export_to_dot` (a Fortran (m, n) array is a C-order (n, m) array on disk) |
| distributed | `mlx_group` (`rank`, `size`, `split`; ranks one-based), `mlx_distributed_init`, `mlx_distributed_is_available`, `mlx_all_sum`, `mlx_all_max`, `mlx_all_min`, `mlx_all_gather`, `mlx_sum_scatter`, `mlx_send`, `mlx_recv`, `mlx_recv_like` |
| custom kernels | `mlx_custom_kernel` (a kernel from Metal or CUDA source text, the one of the backend MLX was built with; GPU only), `mlx_custom_kernel_spec` |
| fused layers | `mlx_layer_norm`, `mlx_rms_norm`, `mlx_rope` (`mlx_rope_spec`), `mlx_scaled_dot_product_attention` (`mlx_attention_spec`), `mlx_cross_entropy` (features along dimension 1, positions along dimension 2, classes one-based) |
| devices and memory | `mlx_metal_is_available`, `mlx_cuda_is_available`, `mlx_device_count`, `mlx_device_is_available`, `mlx_default_device`, `mlx_set_default_device`, `mlx_device_info_*`, `mlx_active_memory`, `mlx_peak_memory`, `mlx_reset_peak_memory`, `mlx_cache_memory`, `mlx_clear_cache`, `mlx_memory_limit`, `mlx_set_memory_limit`, `mlx_set_cache_limit`, `mlx_set_wired_limit`, `mlx_buffer_size`, `a%nbytes()`, `a%itemsize()`, `mlx_metal_start_capture`, `mlx_metal_stop_capture` |
| streams | `mlx_stream`, `mlx_new_stream`, `mlx_default_stream`, `mlx_set_default_stream` (operations take no stream: they run on the default stream of the default device) |
| runtime | `mlx_last_error`, `mlx_live_count`, `mlx_runtime_version`, `mlxf_version_string`, `mlxf_build_description`, `mlxf_runtime_description`, `MLX_DTYPES`, `MLX_DEVICES`, `MLXF_HARD_ERROR_STATUS` |

Fortran intrinsics that the library extends (`matmul`, `sum`, `exp`, ...) keep their names. Everything that
is MLX-specific is `mlx_<x>`.

## Status

**Status: milestone 1 closed; the library is growing toward parity with mlx-c.** mlx-c 0.8.0 is bound at the
C level, generated at build time from the headers that are linked: 673 interfaces, and 7 names skipped with a
reason (variadic functions and structs that are not handles), checked against an independent list of the
headers' 680 names. That check is name coverage; the ABI is checked by an echo probe, C functions compiled by
Apple's clang that return what they receive, for every class of argument and result the generator maps (in a
register and on the stack), with the layout of every struct and the value of every enumerator (`unit_core`, sub-suite
`abi`; each class's line of the mapping table, mutated, fails the gate). On top of it, the Fortran layer has the
`mlx_array` type and its lifetime, data movement, evaluation and errors, plus the first operations: elementwise
arithmetic and comparisons, shape and indexing operations, reductions and scans, batched `matmul`, 1D and 2D
FFTs, and graph compilation of Fortran callbacks. That set covers the first SIMPLE-shaped pipeline (scoring
and shift maps of the polar table), measured on the M2 and M5 Ultra
([report](doc/implementation_notes/completed/mlxf_milestone1_report.md)); its test-only model is a miniature of
SIMPLE's `polarft_calc` with the table driver `eul_prob_tab`
([report](doc/implementation_notes/completed/mlxf_toy_architecture_report.md)), now with a fused tail of its dense
score ([K1](doc/implementation_notes/completed/mlxf_kernel_k1_report.md)) and a miniature of SIMPLE's `projector`
that reprojects the references on the GPU in a graph and a fused form and hands them to the calculator without
leaving the device ([K2](doc/implementation_notes/completed/mlxf_kernel_k2_report.md)), and a miniature of SIMPLE's PCG
reconstruction (`reconstructor_pcg` with its engine) that assembles and solves one half on the GPU
([K8](doc/implementation_notes/completed/mlxf_kernel_k8_report.md)). Its shift maps keep the Fourier-Bessel form
with compiled reductions: a shift lattice and fused reductions were built, measured and not kept
([K4](doc/implementation_notes/completed/mlxf_kernel_k4_report.md)). The polar toy also scores arbitrary reference
lists, with a neighbourhood driver after SIMPLE's (cones and the two-stage state fill) and a pair-list kernel for
sparse lists ([K3](doc/implementation_notes/completed/mlxf_kernel_k3_report.md)), and runs SIMPLE's classic
strategies (the best pair, the best peaks, the hill climb) under the correlation or the Euclidean objective on the
host and on the GPU in graph form ([K7](doc/implementation_notes/completed/mlxf_kernel_k7_report.md)). Its continuous refinement, SIMPLE's shift, joint and
view solves on polar sections cut from the Cartesian references, runs on the host and on the GPU in lockstep rounds;
each solve and form at its own tile; at three processes of ten threads the host route is faster than the shared GPU's
graph form, and with the two fused kernels, of the shift evaluation and of the cut, kept, the GPU is faster than the host
only for the view solve at box 160 ([K9](doc/implementation_notes/completed/mlxf_kernel_k9a_report.md),
[Part B](doc/implementation_notes/completed/mlxf_kernel_k9b_report.md),
[Part C](doc/implementation_notes/completed/mlxf_kernel_k9c_report.md)). For NVIDIA's GPUs the build, a
backend query, one kernel type for Metal and CUDA sources and a measurement session were prepared on Linux without a
GPU ([report](doc/implementation_notes/completed/mlxf_cuda_report.md)), and the library, its suite, the kernels and
the workflow benchmark have run on one Blackwell card
([report](doc/implementation_notes/completed/mlxf_cuda_blackwell_report.md),
[record](benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md)); the other measurements there come next. The three models have the file layout an
integration in SIMPLE would have: host files that build without MLX, glue submodules beside them and device
modules behind one opaque component
([report](doc/implementation_notes/completed/mlxf_toy_seam_report.md)). The API is still growing, so expect
it to change. The work to come is ranked in the
[roadmap](doc/implementation_notes/planned/mlxf_roadmap.md).
See the [implementation-notes index](doc/implementation_notes/README.md) for active work and completed records.

## Building

Requirements: macOS on Apple silicon, CMake 3.25+, GFortran 14+ (`brew install gcc cmake`; tested with 16.2.0,
and 14.4.0 for the library and its installed consumer), and mlx-c as a
shared library: `brew install mlx-c` (no Xcode needed), or none at all, and the configure builds the pinned pair
itself.

Nobody names mlx-c for a build of a clone: `./compile_clean.sh` takes the one it finds (a prefix under the clone's
`.deps`, Homebrew's, the system's), and where there is none it fetches GitHub's archives of MLX v0.32.4 and mlx-c
v0.8.0 (checked against pinned SHA-256), builds them once into `.deps` with the backend the machine has (Metal on a
Mac with Xcode's Metal toolchain, CUDA on Linux with NVIDIA's driver, CPU-only on Linux without), and goes on.
`scripts/build_mlx_deps.sh` is that recipe by hand, its settings arguments (`prefix=<dir>`, `mlx=<clone or
archive>`; `--help` lists them); `MLXC_ROOT` names an mlx-c installed elsewhere, and `-DMLXF_BUILD_MLX=OFF` stops
instead of building.

On Linux (x86-64) the library runs on the CPU device alone: GFortran 14+ and GCC (tested with 15.2 and 14.3 on Ubuntu
26.04), CMake 3.25+, and BLAS, LAPACK and LAPACKE's headers (Ubuntu: `libopenblas-openmp-dev liblapacke-dev`).
The pinned pair is built CPU-only there into `.deps/install-cpu`; MLX's CPU backend compiles the kernels of
compiled graphs with `g++` at run time, as on a Mac. Every test runs on the CPU device; the GPU-only checks skip.

On Linux with an NVIDIA GPU, MLX is built with its CUDA backend into `.deps/install-cuda`: CUDA 12.8, 12.9 or 13.0
and cuDNN 9, taken from loaded modules (the `nvcc` on `PATH`, the cuDNN on `LD_LIBRARY_PATH`), the toolkit
from `CUDA_HOME` (NVIDIA's variable), or found on the site with nothing loaded or named: through its modules
`cuda/<version>` and `cudnn/<version>` (read under `MODULEPATH`, never left loaded), or beside the tools on `PATH`
where a site keeps its software as `<root>/<name>/<version>` (a compiler at `/apps/gcc/15.2.0/bin` leads to
`/apps/cuda/13.0` and `/apps/cudnn/9.14.0-cuda13`). By hand, for a cuDNN outside the modules or a card the build
host does not have: `scripts/build_mlx_deps.sh --cuda cudnn=<dir>`, `--cuda-arch 100a` or `120a` (Blackwell).
The library and its tests build against it and have run on one card (an RTX PRO 5000 Blackwell, CUDA 13.0, Red Hat
8.10). The test gate was not green there: one failure is MLX's and is now counted apart, two are a kernel's whose
fix has not run on a card yet. Until it has, expect the compile scripts to install nothing on CUDA and give the
workflow driver the build tree's executable with `exec=` (the roadmap's rank 5;
[the setup guide](doc/how2s/how2set_up_dev.md), section 8).

```bash
./compile_clean.sh                        # Release build, static and fast test gates, install into build/
./compile_debug.sh                        # the same in Debug
./recompile.sh                            # incremental
build/bin/mlxf_test_exec test=unit_core   # one area: core, array, ops, linalg, fft, compile, fast, kernels
```

Both builds treat warnings as errors in CI (`-DMLXF_WERROR=ON`). Only `mlxf.mod` and the library are
installed. [`doc/how2s/how2set_up_dev.md`](doc/how2s/how2set_up_dev.md) has the details.

By default (`FORTLS=ON`) a build also installs the Fortran language server fortls (pip, into the build tree)
and registers its Claude Code plugin for this checkout; offline it only warns. Downstream and offline builds
can pass `-DFORTLS=OFF`.

The CI on GitHub's macOS arm64 runners, which open no Metal device, runs the fast gate and the installed-consumer
check against MLX built without Metal (`scripts/build_mlx_deps.sh --cpu-only`, cached), where the device tests run
on the CPU, in Debug and Release with GNU Fortran 15 and 16 (`scripts/ci_cpu_job.sh`), and builds the tree against
Homebrew's Metal MLX, whose device tests skip there. On GitHub's Ubuntu 24.04 runners the same CPU-only job runs
against MLX built on Linux, with GNU Fortran 14 and 15, followed by the embedding and off-state checks
(`scripts/ci_linux_job.sh`). A release needs `scripts/release_gate.sh` on an Apple-silicon
Mac with a GPU: a snapshot of the commit (`git archive`), Debug and Release from scratch with
`MLXF_REQUIRE_GPU=ON`, the fast gate and the installed-consumer check on each, the embedding check, and a
failure on any skip or editor side effect; its log names the commit, the toolchain, mlx-c and the device.

## Compare the CPU and the GPU on your machine

`scripts/run_workflow.sh` runs a workflow of the toys (`insert`: the insertion of particle planes into the Fourier
volume; `match`: the dense table of particles against references; `reproject`: the preparation of a state's
references from its volume; `pose`: the continuous refinement of particle poses; `pcg`: the assembly and the
iterative solve of a reconstruction; `all`: the five) twice in the same setting of
`nparts` processes of `nthr` threads: first on the toy's own CPU route (plain Fortran under OpenMP, FFTW where it
transforms, no GPU), then with the GPU shared by the processes, and prints the two side by side, stage by stage. The
CPU route mirrors the loops of SIMPLE's CPU code but is not SIMPLE: its seconds give a ballpark of what the GPU adds
to a job that would run with that many processes and threads on the CPU alone, not a comparison with SIMPLE.

```bash
brew install fftw                          # FFTW in single precision, for the CPU route (test executable only)
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON -DFORTLS=OFF
cmake --build build -j && cmake --install build
scripts/run_workflow.sh all nparts=3 nthr=10 size=bench   # the M5 Ultra's sizes (box 160)
scripts/run_workflow.sh all nparts=2 nthr=4 size=small    # box 64, for a 16 GB Mac
```

The table is `workflow_runs/BENCH/WORKFLOW_SUMMARY.md` (and `.tsv`), with every part's record beside it in SIMPLE's
report layout. Each mode runs twice, interleaved; the table gives their spread and marks one beyond 2.3 %, and a
second run into the same directory adds its invocations (repeats are the user's call). The scripts
start immediately and record machine load; the user controls the machine's state. Flags mark a weak baseline:
a CPU stage that ten threads do not make six times faster, or one slower per thread than a recorded reference.
`pcg` is one step of a job and runs as one process with all the threads of the setting. Without FFTW only `insert`
has a CPU pass; the GPU passes run.

`match` also runs at twelve 2D sizes, a bank of classes on the ring and band of a 2D search: `size=88l100` to
`size=128h500` (box 88 or 128 at 2.67 A a pixel with the default mask, the band of the first (`l`) or last (`h`)
low-pass limit, 100, 200 or 500 classes; 20,000 particles). At those sizes `form=` chooses how a row is filled:
`dense` (every class, the default), `prefix` (every class, then a keyed share of each particle's classes kept),
`pairs` (only that share scored), `greedy` or `shc` (every class reduced to one choice); `prefix` and `pairs` need
`keep=` (the share in percent):

```bash
scripts/run_workflow.sh match nparts=3 nthr=10 size=88h200 form=pairs keep=10
```
What the M5 Ultra measured, and what it means, is
[doc/algorithms/13_cpu_and_gpu.md](doc/algorithms/13_cpu_and_gpu.md).

## Layout

| path | what |
| --- | --- |
| `src/defs/` | `mlxf_defs`: constants and vocabularies more than one module uses |
| `src/core/` | the Fortran layer, by capability: `runtime/`, `array/`, `ops/`, `linalg/`, `fft/`, `compile/`, `transforms/`, `fast/`, `random/`, `io/`, `distributed/`; `mlxf.f90` is the user module |
| `src/test/` | test-only code, built only with tests: `framework/` (assertions, the suite registry, the ABI probe), `toys/` (the toys that mirror SIMPLE's classes, `polarft_calc`, `eul_prob_tab`, `projector`, `reconstructor_pcg`, one folder per toy), `oracles/`, `bench/` |
| `test/` | `mlxf_test_exec`, the one test executable, and the CTest entries |
| `scripts/` | the static gate, the formatters, the compile helpers, the dependency build, the C-layer generator |
| `build/gen/` | generated at build time: the `bind(c)` layer from the mlx-c headers that are linked, and the C signature classes of `scripts/mlxc_signatures.txt` |
| `doc/` | the binding contract and other policies, plans, history, how-tos, compiler issues, questions for the MLX team; `doc/code_base_map.md`, every directory and Fortran file with its description |

## License

MIT, as MLX and mlx-c. See [`LICENSE`](LICENSE).
