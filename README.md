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
![MLX](https://img.shields.io/badge/MLX-0.32.5%20%2F%20mlx--c%200.8.0-black)
![Version](https://img.shields.io/badge/version-0.1.0-brightgreen)
![License](https://img.shields.io/badge/license-MIT-green)

**mlx-fortran** gives a Fortran program access to [MLX](https://github.com/ml-explore/mlx), Apple's array
framework for the unified CPU/GPU memory of Apple silicon: lazy device arrays, fused compiled graphs, automatic
differentiation, FFTs, linear algebra and hand-written GPU kernels. It binds MLX's C API,
[mlx-c](https://github.com/ml-explore/mlx-c), and speaks Fortran, not C: arrays stay column-major, dimensions and
indices stay 1-based, and `matmul`, `sum` and `exp` keep their names and work on arrays that live on the GPU.

Version 0.1.0 is drafted ([release notes](docs/release_notes/0.1.0.md)) and not yet tagged. The API is still
growing, so expect it to change.

## Development and support

Development of mlx-fortran is a collaboration between the Elmlund lab at the National Institutes of Health (NIH)
and Samy Bengio and co-workers at Apple. It is supported by the Anthropic AI for Science program.

## A first program

<!-- example: test/consumer/mlxf_example_first.f90 -->
```fortran
!@descr: the README's first program: two arrays, exp(-matmul(a, b)) on MLX's default device, copied back with a status
program mlxf_example_first
use, intrinsic :: iso_fortran_env, only: real32
use mlxf,                          only: mlx_array, mlx_from, mlx_to_alloc, matmul, exp, mlx_last_error, &
                                         mlxf_runtime_description
implicit none
type(mlx_array) :: a, b, c
real(real32)    :: x(2, 3), y(3, 2)
real(real32), allocatable :: z(:,:)
integer :: status
x = reshape([1., 2., 3., 4., 5., 6.], shape(x)) / 10.
y = 0.5
a = mlx_from(x) ! a copy in MLX, still a (2, 3) array in Fortran's view
b = mlx_from(y)
c = exp(-matmul(a, b)) ! a lazy graph: nothing is computed yet
call mlx_to_alloc(z, c, status=status) ! evaluates on the default device, then copies into z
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

MLX's arithmetic is not always Fortran's: integer `/` is true division, `matmul` of integers stops, and scalars are
weak (a double literal keeps a float32 graph float32). The [quickstart](docs/guides/quickstart.md) walks through
this example and compares the arithmetic.

## Getting started

Use CMake 3.25+, Python 3.7+ and GNU Fortran 14+ (15+ for the full test suite on macOS).
On a Mac, install the build tools with
`brew install gcc cmake pkgconf fftw` and install Xcode with the Metal Toolchain for the first build.
CMake builds MLX 0.32.5 and [mlx-c at `3a68346`](https://github.com/ml-explore/mlx-c/commit/3a6834635226a4c3d72135ade8a5cbc8fd2cfd76)
as shared libraries and reuses them. The commit and the older mlx-c 0.8.0 tag report the same version
but have different attention signatures. Keep the pair used to build the library.
For CPU only, pass `-DMLXF_BUILD_MLX=CPU -DMLXF_REQUIRE_GPU=OFF`. To use a compatible Homebrew pair,
pass `-DMLXC_ROOT="$(brew --prefix)"`. See [dependency selection](docs/guides/set_up_dev.md#2-mlx-and-mlx-c).

```bash
./compile_clean.sh      # Release build, the static and fast test gates, install into build/
```

To use it from your own program, install the library and build against the package (CMake or pkg-config). This
builds and runs the program above:

```bash
cmake -S . -B build_release -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DFORTLS=OFF
cmake --build build_release --parallel
cmake --install build_release --prefix "$PWD/install"
cmake -S test/consumer -B build_examples -Dmlxf_DIR="$PWD/install/lib/cmake/mlxf"
cmake --build build_examples --target mlxf_example_first && build_examples/mlxf_example_first
```

[Installed use](docs/guides/use_installed.md) covers linking, precision, errors and costs;
[development setup](docs/guides/set_up_dev.md) covers Debug builds, the tests, Linux and CUDA.

## What sets it apart

- **Fortran's view, without a transpose.** Column-major order of a shape is row-major order of the reversed shape,
  so the library reverses shapes and translates indices without moving elements. `mlx_view` borrows a buffer
  for reading. `mlx_alloc` can share writable storage during initialization. On CUDA, budget for
  [device transfers](docs/reference/binding_contract.md#transfers-on-cuda).
- **C API coverage.** The C layer is generated at build time from the headers that are linked: 675 interfaces for 682
  names, 7 skipped with a reason, checked against an independent list and, for the ABI, by an echo probe. In
  Fortran 402 mlx-c functions are public and none is pending.
- **Handles that behave like values.** `type(mlx_array)` is reference-counted by assignment and finalization, and
  MLX's C++ exceptions never cross into Fortran.
- **One code, three backends.** Metal on a Mac, MLX's CUDA backend on an NVIDIA GPU, or the CPU alone. Only the
  source text of a hand-written kernel differs, and every kernel has a graph form as its reference and fallback.
- **Measured on real science.** Miniatures of the heaviest computations of
  [SIMPLE](https://github.com/hael/SIMPLE), the cryo-EM package it was started for, run on the GPU against
  double-precision references.

## What is in it

Fortran intrinsics the library extends keep their names; everything specific to MLX is `mlx_<x>`.

| Area | For example |
| --- | --- |
| arrays and data movement | `mlx_from`, `mlx_to`, `mlx_view`, `mlx_alloc`; eight kinds cross, from `int8` to `complex(real32)` |
| operators and elementwise | `+ - * / **`, comparisons, `exp`, `sqrt`, `merge` |
| shape and indexing | `reshape`, `cshift`, `mlx_slice`, `mlx_take`, `mlx_gather`, `mlx_scatter_add` |
| reductions, scans, sorting | `sum`, `maxloc`, `mlx_mean`, `mlx_cumsum`, `mlx_sort` |
| products and linear algebra | `matmul` (batched), `mlx_einsum`, `mlx_svd`, `mlx_solve` |
| transforms and convolutions | `mlx_fft` to `mlx_rfftn`, `mlx_conv1d` to `mlx_conv3d` |
| random numbers and files | `mlx_random_normal`, `mlx_save` (`.npy`), safetensors, GGUF |
| functions | `mlx_compile`, `mlx_value_and_grad`, `mlx_vjp`, `mlx_jvp` on a Fortran callback |
| custom kernels | `mlx_custom_kernel`, from Metal or CUDA source text |
| devices, memory, errors | `mlx_set_default_device`, `mlx_peak_memory`, `mlx_last_error` |

[Every public name, by area](docs/reference/api_by_area.md); [every signature](docs/reference/api_reference.md).

## What the GPU adds

The table compares four SIMPLE workflows at box 160, each run with `nparts` processes of `nthr` threads.
The CPU route uses Fortran with OpenMP and FFTW. On the GPU route the same processes share one GPU.
Each entry is the CPU time divided by the GPU time for a whole pass of the miniature.

| Workflow | M2 Ultra (3 × 8) | M5 Ultra (3 × 10) | RTX PRO 5000 Blackwell (6 × 8) |
| --- | --- | --- | --- |
| `match`: the dense table of particles against references | 10.6 | 13.4 | 19.4 |
| `reproject`: a state's references from its volume | 6.9 | 5.9 | 4.7 (4 × 8) |
| `pose`: continuous refinement of particle poses | 4.3 | 5.0 | 4.4 |
| `pcg`: assembly and iterative solve of a reconstruction | 4.6 (1 × 24) | 3.1 (1 × 30) | 5.5 (1 × 8) |

The CPU route is the miniature's, not SIMPLE, and each column is one machine against its own cores, not one
machine against another. Where the GPU does not win is recorded too: the insertion of particle planes into the
Fourier volume gained nothing on a shared Mac GPU (0.83 on the M5 Ultra; that workflow left with SIMPLE's gridding
reconstructor, [page 7](docs/algorithms/07_projection_and_insertion.md)), and in the polar continuous solves the host is faster on the M5 Ultra except for the view solve at box 160
([page 14](docs/algorithms/14_polar_continuous_solve.md)). Records: [M2 Ultra](benchmarks/M2_Nov30_26.md),
[M5 Ultra](benchmarks/M5_Nov29_26.md), [RTX PRO 5000 Blackwell](benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md);
[what the measurements mean](docs/algorithms/13_cpu_and_gpu.md), stage by stage.

On your machine:

```bash
brew install fftw                          # FFTW in single precision, for the CPU route (test executable only)
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON -DFORTLS=OFF
cmake --build build -j && cmake --install build
scripts/run_workflow.sh all nparts=3 nthr=10 size=bench   # the M5 Ultra's sizes (box 160)
scripts/run_workflow.sh all nparts=2 nthr=4 size=small    # box 64, for a 16 GB Mac
```

[How to run the workflows](docs/guides/run_workflows.md) explains the table this writes and the other sizes.

## Before relying on it

A few uses give a wrong answer, crash or leak without an error:

- **Indices outside the array.** Check untrusted ones with `mlx_check_indices`; limit indices computed inside a
  graph or a compiled function with `mlx_clamp_indices`.
- **A function result inside a list of handles** (`[a, exp(b)]`). Name the result first; the installed
  `share/mlxf/check_consumer.py` reports such forms.
- **A view of an expression** (`mlx_view(exp(a), p)`). Assign it to a named array first.
- **Long loops that never evaluate.** Evaluate inside the loop; `mlx_set_build_limit` makes a forgotten evaluation
  stop with a message.

And four limits:

- float64 runs only on the CPU device, as in MLX, and the GPU may multiply float32 matrices at reduced precision
  (TF32) unless `MLX_ENABLE_TF32=0`.
- Graphs are built and evaluated from one thread, the initial thread; a library call from another thread of an
  OpenMP parallel region stops.
- Unchecked errors while building a graph stop the program (`error stop 86`). Pass `status=` when evaluating
  or copying out, then read `mlx_last_error()` on failure. Use `call mlx_from_checked(x, a, status)` to
  handle a refused upload while preserving the previous contents of `a`.
- A library built against one MLX stops at its first call in a process that loads another, naming both versions:
  rebuild it against the MLX in use.

The quickstart's [limits](docs/guides/quickstart.md#limits-of-the-present-library-and-what-to-write-instead) give the safe
spelling of each, and the [binding contract](docs/reference/binding_contract.md) is the full rule set.

## Platforms

| Platform | Device | State |
| --- | --- | --- |
| macOS on Apple silicon, MLX with Metal | GPU and CPU | The release gate requires a GPU. The 0.32.5 pair passed the fast gate on M2 Ultra and M3 Pro. |
| macOS on Apple silicon, MLX without Metal | CPU | The fast gate and the installed-consumer check in CI |
| Linux x86-64, MLX CPU-only | CPU | The fast gate and the installed-consumer check in CI |
| Linux x86-64, MLX with CUDA | NVIDIA GPU and CPU | Fast gate 16/16 on an RTX PRO 5000 Blackwell with CUDA 13.0 and 13.5. The separate reproject comparison still misses its bound on one sample. |

The Mac and NVIDIA builds share one implementation
([backend consistency](AI_notes/policies/backend_consistency_policy.md)).

## Documentation

| For | Read |
| --- | --- |
| a first program, and MLX's differences from Fortran | [quickstart](docs/guides/quickstart.md) |
| using the installed package: requirements, precision, errors, ownership, threads, costs | [installed use](docs/guides/use_installed.md) |
| every public signature, with examples for the names where Fortran and MLX differ most | [API reference](docs/reference/api_reference.md) |
| every public name, by area | [names by area](docs/reference/api_by_area.md) |
| timing a lazy, asynchronous computation correctly | [timing](docs/guides/time.md) |
| the CPU and the GPU compared on your machine | [running the workflows](docs/guides/run_workflows.md) |
| how the binding works and what the GPU kernels achieved, for reviewers | [How mlx-fortran works](docs/algorithms/README.md) |
| the binding contract | [binding contract](docs/reference/binding_contract.md) |
| using it from SIMPLE, or as a BLAS replacement | [use from SIMPLE](docs/guides/use_from_simple.md), [replacing BLAS](docs/guides/replace_blas.md) |
| building, testing and contributing | [development setup](docs/guides/set_up_dev.md), [contributing](CONTRIBUTING.md) |
| every directory and Fortran file | [code-base map](AI_notes/specification/code_base_map.md) |

## How it is developed

Most of mlx-fortran's engineering is done by AI coding agents working under rules the maintainer sets
([`AGENTS.md`](AGENTS.md) and the skills in [`.github/skills/`](.github/skills/)). The
house rules are SIMPLE's and XEMA's, adopted item by item in the
[architecture register](AI_notes/specification/architecture_principles.md). The
[static gate](scripts/check_tree.sh) checks the tree before a build starts. The working record
of plans, decisions, delivered batches and negative results is kept in [`AI_notes/notes/`](AI_notes/notes/README.md) and [`AI_notes/history/`](AI_notes/history/);
questions and defect reports for the MLX team are in [`apple_questions.md`](AI_notes/notes/planned/apple_questions.md).

## License

MIT, as MLX and mlx-c. See [`LICENSE`](LICENSE). mlx-fortran was started for
[SIMPLE](https://github.com/hael/SIMPLE); it does not depend on it.
