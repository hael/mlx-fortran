```
   _______          _     _        _______ _______  ______  _______ ______  _______ __   _
   |  |  |  |        \___/   ____  |______ |     |  |_____/    |    |_____/ |_____| | \  |
   |  |  |  |_____  _/   \_        |       |_____|  |    \_    |    |    \_ |     | |  \_|   v0.1
```

# mlx-fortran — modern Fortran on the GPU of Apple silicon, through MLX

[![CI](https://github.com/hael/mlx-fortran/actions/workflows/ci.yml/badge.svg)](https://github.com/hael/mlx-fortran/actions/workflows/ci.yml)
![Platform](https://img.shields.io/badge/platform-macOS%20(Apple%20silicon)%20%7C%20Linux-lightgrey)
![Backends](https://img.shields.io/badge/backends-Metal%20%7C%20CUDA%20%7C%20CPU-blue)
![Compiler](https://img.shields.io/badge/compiler-gfortran%20%E2%89%A5%2014-orange)
![Language](https://img.shields.io/badge/language-modern%20Fortran-734f96)
![MLX](https://img.shields.io/badge/MLX-0.32.4%20%2F%20mlx--c%200.8.0-black)
![Version](https://img.shields.io/badge/version-0.1.0-brightgreen)
![License](https://img.shields.io/badge/license-MIT-green)

**mlx-fortran** gives a Fortran program the whole of [MLX](https://github.com/ml-explore/mlx), Apple's array
framework for the unified CPU/GPU memory of Apple silicon: lazy device arrays, fused compiled graphs, automatic
differentiation, FFTs, linear algebra and hand-written GPU kernels. It binds MLX's C API,
[mlx-c](https://github.com/ml-explore/mlx-c), and speaks Fortran, not C: arrays stay column-major, dimensions and
indices stay 1-based, and `matmul`, `sum` and `exp` keep their names and work on arrays that live on the GPU.

## Development and support

Development of mlx-fortran is a collaboration between the Elmlund lab at the National Institutes of Health (NIH)
and Samy Bengio and co-workers at Apple. It is supported by the Anthropic AI for Science program.

## What sets it apart

- **Fortran's view, at no cost.** Column-major order of a shape is row-major order of the reversed shape, so the
  library hands MLX the Fortran buffer as it is: no copy, no transpose, no 0-based index in user code.
- **All of mlx-c.** The C layer is generated at build time from the mlx-c headers that are linked (673 interfaces
  for 680 names, 7 skipped with a reason). In Fortran, 403 mlx-c functions are public, the rest are plumbing the
  library uses or deliberately excluded (quantization, fp8), and none is pending.
- **Handles that behave like values.** `type(mlx_array)` is reference-counted by assignment and finalization; MLX's
  C++ exceptions never cross into Fortran, and the forms GNU Fortran mishandles are caught at run time or, by an
  installed checker, before the build.
- **One code, three backends.** The same program runs on Metal on a Mac, on an NVIDIA GPU with MLX's CUDA backend,
  and on the CPU alone; a custom kernel is Metal or CUDA source text, and every kernel has a graph form that is its
  reference and fallback.
- **Measured on real science.** It was started for [SIMPLE](https://github.com/hael/SIMPLE), the cryo-EM package.
  Miniatures of SIMPLE's heaviest computations run on the GPU against double-precision references, and the same
  workflows timed on the CPU and the GPU are recorded below.

## A first program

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

Build and install the library (GFortran 14+, CMake 3.25+: `brew install gcc cmake mlx-c`), then compile that
program against the installed package:

```bash
cmake -S . -B build_release -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DFORTLS=OFF
cmake --build build_release --parallel
cmake --install build_release --prefix "$PWD/install"
cmake -S test/consumer -B build_examples -Dmlxf_DIR="$PWD/install/lib/cmake/mlxf"
cmake --build build_examples --target mlxf_example_first && build_examples/mlxf_example_first
```

The arithmetic is MLX's: integer `/` is true division, `matmul` of integers stops, scalars are weak (a double literal
keeps a float32 graph float32). The [quickstart](doc/quickstart.md) lists every such difference.

**Before relying on it.** A few uses of the present library give a wrong answer, crash or leak without an error:
indices outside the array (check untrusted ones with `mlx_check_indices`; limit indices computed inside a graph or a
compiled function with `mlx_clamp_indices`), a function result inside a list of
handles (`[a, exp(b)]`; the installed `share/mlxf/check_consumer.py` reports such forms), a view of an expression
(`mlx_view(exp(a), p)`), and long loops that never evaluate. The quickstart's
[limits](doc/quickstart.md#limits-of-the-present-library-and-what-to-write-instead) give the safe spelling of each,
in a program the consumer check runs. A library built against one MLX stops at its first call in a process that
loads another (a Homebrew upgrade under an installed build, another `MLXC_ROOT`), with a message naming both
versions: rebuild it against the MLX in use.

## What the GPU adds

`scripts/run_workflow.sh` runs five workflows of the SIMPLE miniatures as SIMPLE runs them, `nparts` processes of
`nthr` threads, once on a CPU route (plain Fortran under OpenMP, FFTW where it transforms, written after SIMPLE's
loops) and once with the GPU shared by the same processes. The ratio is CPU time over GPU time for a whole pass at
box 160, from the records in [`benchmarks/`](benchmarks/):

| Workflow | M2 Ultra (3 × 8) | M5 Ultra (3 × 10) | RTX PRO 5000 Blackwell (6 × 8) |
| --- | --- | --- | --- |
| `match`: the dense table of particles against references | 10.6 | 13.4 | 19.4 |
| `reproject`: a state's references from its volume | 6.9 | 5.9 | 4.7 (4 × 8) |
| `pose`: continuous refinement of particle poses | 4.3 | 5.0 | 4.4 |
| `pcg`: assembly and iterative solve of a reconstruction | 4.6 (1 × 24) | 3.1 (1 × 30) | 5.5 (1 × 8) |
| `insert`: particle planes into the Fourier volume | 0.67 | 0.83 | 1.16 |

Records: [M2 Ultra](benchmarks/M2_Nov30_26.md), [M5 Ultra](benchmarks/M5_Nov29_26.md),
[RTX PRO 5000 Blackwell](benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md). The CPU route is the miniature's, not
SIMPLE: a ratio is capacity the GPU adds to that allocation of cores, not the GPU against SIMPLE. The insertion
gains nothing on a shared Mac GPU; the two routes give the same sum bit for bit, so which one inserts is a question
of speed alone. [What the measurements mean](doc/algorithms/13_cpu_and_gpu.md), stage by stage, and how to run them
on your own machine (below).

## The Fortran view

- **Memory order and indices.** Shapes, dimensions, indices and positions are Fortran's: column-major and 1-based.
  Translating to MLX's row-major, 0-based world is the library's job, done inside the graph.
- **Lifetime.** `type(mlx_array)` holds a counted MLX handle. Assignment adds a reference and finalization releases
  it. A few expression forms that gfortran fails to finalize are listed as unsupported, with reproducers in
  [`doc/compiler_issues/`](doc/compiler_issues/). `mlx_live_count()` reports handles still alive.
- **Evaluation.** Operations build a graph; `mlx_eval`, `mlx_async_eval`, `mlx_to`, `mlx_to_alloc` and `mlx_view`
  run it. `mlx_alloc` and `mlx_view` share memory with Fortran without a copy.
- **Borrowing.** `mlx_view(w, p)` points `p` at the storage of a named `mlx_array` `w`, valid while `w` is
  unchanged. Never view an expression: assign it first, `w = exp(a)`, then `call mlx_view(w, p)`.
- **One thread, one error handler.** Build and evaluate graphs from one thread; a library call inside an OpenMP
  parallel region stops. At its first call the library installs a process-wide mlx-c error handler that records
  MLX's messages.
- **Errors.** An error MLX reports while a graph is built is a program error and stops with `error stop 86`. The
  procedures that run a graph or move data take an optional `status`, and `mlx_last_error()` has MLX's message.
- **Kinds and devices.** Transfers take eight kinds: `real32`, `real64`, `complex(real32)`, `int8`, `int16`,
  `int32`, `int64` and `logical(c_bool)`. The default device is the GPU (`MLX_DEVICES%gpu`) where MLX has one;
  float64 runs only on the CPU, as in MLX, and the GPU may multiply float32 matrices at TF32 unless
  `MLX_ENABLE_TF32=0`.

The full contract is [`doc/policies/binding_contract_policy.md`](doc/policies/binding_contract_policy.md); how and
why the mapping works is [How mlx-fortran works](doc/algorithms/README.md).

## What is in `mlxf`

Fortran intrinsics that the library extends (`matmul`, `sum`, `exp`, ...) keep their names. Everything that is
MLX-specific is `mlx_<x>`. The [API reference](doc/api_reference.md), generated from the source, has every
signature.

<details>
<summary>Every public name, by area</summary>

| area | names |
| --- | --- |
| arrays | `mlx_array`, `mlx_from`, `mlx_to`, `mlx_to_alloc`, `mlx_item`, `mlx_view`, `mlx_alloc`, `mlx_is_live`, `mlx_astype`, `mlx_copy`, `mlx_zeros`, `mlx_ones`, `mlx_full`, `mlx_zeros_like`, `mlx_ones_like`, `mlx_full_like`, `mlx_arange`, `mlx_linspace`, `mlx_identity`, `mlx_eye`, `mlx_tri`, `mlx_meshgrid`, `mlx_bartlett`, `mlx_blackman`, `mlx_hamming`, `mlx_hanning` |
| evaluation | `mlx_eval`, `mlx_async_eval`, `mlx_synchronize` (every device, or one `mlx_stream`) |
| operators | `+ - * / **`, `< <= > >= == /=`, `.and. .or. .not. .eqv. .neqv.` on arrays and scalars |
| elementwise | `abs`, `exp`, `sqrt`, `log`, `log10`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`, `erf`, `floor`, `ceiling`, `aint`, `modulo`, `min`, `max`, `merge`, `real`, `aimag`, `conjg`, `cmplx`, `mlx_round`, `mlx_sign`, `mlx_sigmoid`, `mlx_square`, `mlx_reciprocal`, `mlx_rsqrt`, `mlx_expm1`, `mlx_log1p`, `mlx_log2`, `mlx_erfinv`, `mlx_degrees`, `mlx_radians`, `mlx_logaddexp`, `mlx_floor_divide`, `mlx_divmod`, `mlx_clip`, `mlx_nan_to_num`, `mlx_stop_gradient` |
| tests and predicates | `mlx_isnan`, `mlx_isinf`, `mlx_isfinite`, `mlx_isposinf`, `mlx_isneginf`, `mlx_isclose`, `mlx_allclose`, `mlx_array_equal` |
| integers and bits | `iand`, `ior`, `ieor`, `not`, `shiftl`, `mlx_right_shift` (arithmetic) |
| shape and indexing | `reshape`, `transpose`, `mlx_permute`, `mlx_movedim`, `mlx_swapdims`, `mlx_squeeze`, `mlx_expand_dims`, `mlx_flatten`, `mlx_unflatten`, `mlx_atleast_1d`, `mlx_atleast_2d`, `mlx_atleast_3d`, `mlx_broadcast_to`, `mlx_broadcast_arrays`, `mlx_tile`, `mlx_repeat`, `mlx_pad`, `mlx_flip`, `cshift`, `mlx_concatenate`, `mlx_stack`, `mlx_unstack`, `mlx_split`, `mlx_slice`, `mlx_slice_update` (every dimension, or one: `mlx_slice(a, dim, lower, upper)`; and `_add`, `_max`, `_min`, `_prod`), `mlx_take_along_dim`, `mlx_put_along_dim`, `mlx_take`, `mlx_gather`, `mlx_scatter` (and `_add`, `_max`, `_min`, `_prod`), `mlx_masked_scatter`, `mlx_searchsorted`, `mlx_unique`, `mlx_as_strided`, `mlx_bitcast`, `mlx_number_of_elements`, `mlx_check_indices` (untrusted indices checked before use), `mlx_clamp_indices` (indices limited inside a graph) |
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
| inspecting | `mlx_print` (an array's dtype, Fortran shape and values, as text), `mlx_built_since_eval`, `mlx_set_build_limit` (the arrays built since the last evaluation, and a stop with a message beyond a limit) |
| runtime | `mlx_last_error`, `mlx_last_error_class`, `MLX_ERROR_CLASSES` (the kind of the last failure), `mlx_live_count`, `mlx_runtime_version`, `mlxf_version_string`, `mlxf_build_description`, `mlxf_runtime_description`, `MLX_DTYPES`, `MLX_DEVICES`, `MLXF_HARD_ERROR_STATUS` |

</details>

## Platforms

| Platform | Device | State |
| --- | --- | --- |
| macOS on Apple silicon, MLX with Metal | GPU and CPU | The reference: a release needs `scripts/release_gate.sh` here, with the GPU required (passed on the M5 Ultra and the M2 Ultra) |
| macOS on Apple silicon, MLX without Metal | CPU | The fast gate and the installed-consumer check in CI |
| Linux x86-64, MLX CPU-only | CPU | The fast gate and the installed-consumer check in CI |
| Linux x86-64, MLX with CUDA | NVIDIA GPU and CPU | Fast gate 13 of 13 on two RTX PRO 5000 Blackwell hosts (CUDA 13.0, GCC 15.2), with one known defect of MLX 0.32.4 counted apart; workflows recorded |

The Mac and NVIDIA builds share one implementation: the algorithms, precision, layouts, graphs and host scheduling
are common, and only the source text of a hand-written kernel differs
([backend consistency](doc/policies/backend_consistency_policy.md)).

## Building

Requirements: CMake 3.25+, GFortran 14+ (tested with 16.2.0, and 14.4.0 for the library and its installed
consumer), and mlx-c as a shared library. Nobody names mlx-c for a build of a clone: `./compile_clean.sh` takes the
one it finds (a prefix under the clone's `.deps`, Homebrew's, the system's), and where there is none it fetches MLX
v0.32.4 and mlx-c v0.8.0 (checked against pinned SHA-256), builds them once into `.deps` with the backend the
machine has (Metal on a Mac with Xcode's Metal toolchain, CUDA on Linux with NVIDIA's driver, CPU-only on Linux
without), and goes on.

```bash
./compile_clean.sh                        # Release build, static and fast test gates, install into build/
./compile_debug.sh                        # the same in Debug
./recompile.sh                            # incremental
build/bin/mlxf_test_exec test=unit_core   # one area: core, array, ops, linalg, fft, compile, transforms,
                                          # fast, random, io, distributed, kernels
```

The fast gate is the static gate (`scripts/check_tree.sh`, every rule reading can check) followed by thirteen CTest
entries; a failed gate installs nothing. Only `mlxf.mod` and the library are installed, with a CMake package
config, a pkg-config file and the consumer checker. By default (`FORTLS=ON`) a build also installs the Fortran
language server fortls into the build tree and registers its Claude Code plugin for the checkout; downstream and
offline builds pass `-DFORTLS=OFF`.

- **Linux, CPU only** (x86-64): GCC and GFortran 14+ (tested with 15.2 and 14.3), BLAS, LAPACK and LAPACKE's
  headers (Ubuntu: `libopenblas-openmp-dev liblapacke-dev`). The pinned pair is built CPU-only into
  `.deps/install-cpu`; every test runs on the CPU device and the GPU-only checks skip.
- **Linux with an NVIDIA GPU**: CUDA 12.8 to 13.0 and cuDNN 9, found from loaded modules, `CUDA_HOME`, the site's
  module tree or beside the tools on `PATH`; MLX is built with its CUDA backend into `.deps/install-cuda`. By hand:
  `scripts/build_mlx_deps.sh --cuda --cuda-arch 120a cudnn=<dir>` (`--help` lists the settings).
- **CI** (GitHub Actions): the fast gate and the installed-consumer check against a CPU-only MLX on macOS arm64
  (GNU Fortran 15 and 16) and Ubuntu 24.04 (GNU Fortran 14 and 15), in Debug and Release with warnings as errors,
  plus a build against Homebrew's Metal MLX. Hosted runners open no GPU, so a release also needs
  `scripts/release_gate.sh` on an Apple-silicon Mac: Debug and Release of a snapshot of the commit, the GPU
  required, and a failure on any skip.

[`doc/how2s/how2set_up_dev.md`](doc/how2s/how2set_up_dev.md) has the details.

## Compare the CPU and the GPU on your machine

```bash
brew install fftw                          # FFTW in single precision, for the CPU route (test executable only)
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON -DFORTLS=OFF
cmake --build build -j && cmake --install build
scripts/run_workflow.sh all nparts=3 nthr=10 size=bench   # the M5 Ultra's sizes (box 160)
scripts/run_workflow.sh all nparts=2 nthr=4 size=small    # box 64, for a 16 GB Mac
```

The workflows are `insert`, `match`, `reproject`, `pose`, `pcg` or `all`. The table lands in
`workflow_runs/BENCH/WORKFLOW_SUMMARY.md` (and `.tsv`), with every part's record beside it in SIMPLE's report layout.
Each mode runs twice, interleaved; the table gives their spread and marks one beyond 2.3 %, and flags a weak
baseline (a CPU stage that ten threads do not make six times faster, or one slower per thread than a recorded
reference). The scripts start immediately and record the machine's load; its state is yours to control. `match`
also runs at twelve 2D sizes, a bank of 100 to 500 classes (`size=88l100` to `size=128h500`), with `form=` choosing
how a row is filled (`dense`, `prefix`, `pairs`, `greedy`, `shc`; `keep=` the share in percent):

```bash
scripts/run_workflow.sh match nparts=3 nthr=10 size=88h200 form=pairs keep=10
```

`scripts/polar_kernel_session.sh` gathers, from one command after `./compile_clean.sh`, what decides and tunes the
two GPU kernels of the polar continuous solve on another machine: the gate's transcript, the solve's bench on one
process, the two kernels' verdict (graph form over fused form at both settings), the shift, joint and view workflows'
table at `nparts x nthr` (`table_one=yes` adds one process), and a sweep of their tiles (one scratch build, the test
executable rebuilt a tile). It waits for a quiet machine before each timed step, marks loaded ones, resumes when given
the same `out=`, and writes `REPORT.md` and a `.tar.gz` to carry home. It takes hours (an estimated three and a
half on the M5 Ultra):

```bash
nohup scripts/polar_kernel_session.sh nparts=3 nthr=8 out=$HOME/mlxf_evidence/polar_kernels_m2 > /dev/null 2>&1 &
```

## Status

Version 0.1.0 is drafted ([release notes](doc/release_notes/0.1.0.md)) and not yet tagged; the API is still growing,
so expect it to change. The C layer binds mlx-c 0.8.0's 680 names (673 interfaces, 7 skipped with a reason),
checked against an independent list of the headers and, for the ABI, by an echo probe (C functions that return
what they receive) for every class of argument and result. The Fortran layer reached parity with mlx-c: the ledger
`scripts/mlxc_parity.txt` has no pending line.

On top of the library, test-only miniatures of SIMPLE's classes model the GPU port before any SIMPLE source
changes: the polar calculator `polarft_calc` with the table driver `eul_prob_tab` (dense, neighbourhood and
pair-list scoring, SIMPLE's search strategies), the `projector` (reprojection on the GPU, handed to the calculator
without leaving the device), the insertion into the Fourier volume (a deterministic pull that reproduces the CPU's
bits), the continuous pose refinement (a fused kernel), and the PCG reconstruction. They have the file layout an
integration in SIMPLE would have: host files that build without MLX, glue submodules beside them and device
modules behind one opaque component. The polar continuous shift, joint and view solves now run on the host and
the GPU in lockstep rounds, with each solve and form using its own tile. On the M5 Ultra at three processes of
ten threads, the host is faster than the shared GPU's graph form; with the fused shift-evaluation and cut kernels,
the GPU is faster only for the view solve at box 160. See the [initial work](doc/implementation_notes/completed/mlxf_kernel_k9a_report.md),
[device implementation](doc/implementation_notes/completed/mlxf_kernel_k9b_report.md) and
[tile measurements](doc/implementation_notes/completed/mlxf_kernel_k9c_report.md).
The integration into SIMPLE comes after the review of those kernels. The
[roadmap](doc/implementation_notes/planned/mlxf_roadmap.md) ranks the work to come; the
[implementation-notes index](doc/implementation_notes/README.md) links active work and completed records.

## Documentation

| For | Read |
| --- | --- |
| a first program, and MLX's differences from Fortran | [quickstart](doc/quickstart.md) |
| using the installed package: requirements, precision, errors, ownership, threads, costs | [installed use](doc/how2s/how2use_installed.md) |
| every public signature, with examples for the names where Fortran and MLX differ most | [API reference](doc/api_reference.md) |
| timing a lazy, asynchronous computation correctly | [how2time](doc/how2s/how2time.md) |
| how the binding works and what the GPU kernels achieved, for reviewers | [How mlx-fortran works](doc/algorithms/README.md) |
| the binding contract | [`binding_contract_policy.md`](doc/policies/binding_contract_policy.md) |
| using it from SIMPLE, or as a BLAS replacement | [how2use_from_simple](doc/how2s/how2use_from_simple.md), [how2replace_blas](doc/how2s/how2replace_blas.md) |
| building, testing and contributing | [how2set_up_dev](doc/how2s/how2set_up_dev.md), [contributing](CONTRIBUTING.md) |
| every directory and Fortran file | [code-base map](doc/code_base_map.md) |

## How it is developed

Most of mlx-fortran's engineering is done by AI coding agents working under rules the maintainer sets
([`CLAUDE.md`](CLAUDE.md), [`AGENTS.md`](AGENTS.md) and the skills in [`.github/skills/`](.github/skills/)). The
house rules are SIMPLE's and XEMA's, adopted item by item in the
[architecture register](doc/architecture_principles.md), and every rule that reading can check is checked by the
static gate before a build starts. The working record, every plan, decision, delivered batch and negative result,
is kept in [`doc/implementation_notes/`](doc/implementation_notes/README.md) and [`doc/history/`](doc/history/);
questions and defect reports for the MLX team are in [`doc/collaboration/`](doc/collaboration/apple_questions.md).

## Layout

| path | what |
| --- | --- |
| `src/defs/` | `mlxf_defs`: constants and vocabularies more than one module uses |
| `src/core/` | the Fortran layer, by capability: `runtime/`, `array/`, `ops/`, `linalg/`, `fft/`, `compile/`, `transforms/`, `fast/`, `random/`, `io/`, `distributed/`; `mlxf.f90` is the user module |
| `src/test/` | test-only code, built only with tests: `framework/` (assertions, the suite registry, the ABI probe, the seeded generator), `toys/` (the miniatures of SIMPLE's classes: `polar/`, `cartft/`, `projector/`, `recon/`), `oracles/` (double-precision references), `bench/` |
| `test/` | `mlxf_test_exec`, the one test executable, the CTest entries, the installed-consumer programs and the off-state check |
| `scripts/` | the static gate, the formatters, the compile helpers, the dependency build, the C-layer generator, the workflow driver |
| `build/gen/` | generated at build time: the `bind(c)` layer from the mlx-c headers that are linked |
| `benchmarks/` | the workflow records of each machine |
| `doc/` | the method for people (`algorithms/`), the policies, plans, history, how-tos, compiler issues, release notes, questions for the MLX team |

## License

MIT, as MLX and mlx-c. See [`LICENSE`](LICENSE). mlx-fortran was started for
[SIMPLE](https://github.com/hael/SIMPLE); it does not depend on it.
