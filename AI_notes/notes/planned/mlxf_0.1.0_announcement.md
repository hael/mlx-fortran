# mlx-fortran 0.1.0: the announcement

Draft updated 2026-12-23 for Hans to review. Unposted. Follow the
[release plan](mlxf_0.1.0_release.md) and [check the claims](mlxf_0.1.0_release.md#checking-the-claims)
against the tagged README and [release notes](../../../docs/release_notes/0.1.0.md).

## GitHub release

For Hans to publish against the verified tag. Title **mlx-fortran 0.1.0**. Copy the text
between the rules and add the final commit's verification results from the
[release checklist](mlxf_0.1.0_release.md#release-checklist).
The preview links follow `main`. Once the tag is on GitHub, replace `/blob/main/` with
`/blob/v0.1.0/` in the release text and open all three links before publishing.

---

**mlx-fortran 0.1.0** brings MLX arrays, FFTs, linear algebra, automatic differentiation and
custom GPU kernels to modern Fortran. Import `mlxf` and keep column-major arrays, one-based
indices and familiar operations such as `matmul`, `sum` and `exp`.

[SIMPLE uses mlx-fortran](https://github.com/hael/mlx-fortran/blob/main/docs/guides/simple_gpu.md)
for cryo-EM particle matching, projection and reconstruction. You can try the library on its own
with [a small matrix product](https://github.com/hael/mlx-fortran/blob/main/README.md#getting-started).

Build from source with GNU Fortran 14 or newer, CMake 3.25 or newer and Python 3.7 or newer.
The default build selects MLX 0.32.5 and mlx-c commit `3a68346`. Use Metal on Apple silicon,
CUDA on supported NVIDIA hardware under Linux, or a CPU-only build on either platform.
Use the CPU for float64 and submit work from the program's initial thread.

Read the [release notes](https://github.com/hael/mlx-fortran/blob/main/docs/release_notes/0.1.0.md)
for platform checks, compatibility and known limitations. The library is MIT licensed.

---

## Community posts

Before either post goes up:

- The tag and GitHub release exist. Check the links at the tag.
- The numbers and the sentence on CUDA are read again against the README and the release notes of the commit
  that was tagged. Confirm the pin, GPU checks and application links.
- The engineers Hans is in contact with at Apple have read the text. The sentence on
  the collaboration is the README's and names them.
- The thread of 2023 linked from the first post is opened and read; it was found in a search, not read in full.
  Avoid claiming priority for access to the Mac GPU from Fortran.
- The program in the first post is `test/consumer/mlxf_example_first.f90` without its first line, which the
  install check compiles and runs; if that file changes, the post follows it.

## 1. Fortran Discourse

**Title:** mlx-fortran 0.1.0: modern Fortran on the GPU of Apple silicon, through MLX

---

I would like to announce the first release of **mlx-fortran**, a modern Fortran interface to
[MLX](https://github.com/ml-explore/mlx), Apple's open-source array framework for the unified CPU/GPU memory of
Apple silicon. A
[thread here in 2023](https://fortran-lang.discourse.group/t/exposing-metal-acceleration-libraries-on-macos-for-fortran/5030)
asked how Fortran could reach the GPU of a Mac; this is one answer, by way of MLX.

[Get mlx-fortran 0.1.0 on GitHub](https://github.com/hael/mlx-fortran/releases/tag/v0.1.0) (MIT).

**What it looks like.** A program imports one module, `mlxf`, and works with device arrays in Fortran's own
terms: column-major shapes, 1-based dimensions and indices, and `matmul`, `sum` and `exp` under their intrinsic
names.

```fortran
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

**What is in it.**

- **Fortran's view without a transpose.** Column-major order of a shape is row-major order of the reversed
  shape, so the library reverses shapes and translates dimensions and indices, and moves no element to do it.
  `mlx_alloc` and `mlx_view` share memory with a Fortran array where MLX allows it; `mlx_from` and `mlx_to` copy.
- **A generated C layer.** The `bind(c)` interfaces to MLX's C API (mlx-c 0.8.0) are generated at build time from
  the headers that are linked: 675 interfaces for 682 names, 7 skipped with a reason, checked against an
  independent list of the headers.
- **Handles that behave like values.** `type(mlx_array)` is reference-counted by defined assignment and
  finalization. MLX's C++ exceptions never cross into Fortran. Graph construction errors normally stop the
  program. Use `mlx_from_checked` to handle an allocation refusal on upload. Pass `status=` when evaluating
  a graph or copying results back to handle errors in your program.
- **MLX's function transforms, from Fortran.** A Fortran callback becomes a function that MLX compiles
  (`mlx_compile`) and differentiates (`mlx_value_and_grad`, `mlx_vjp`, `mlx_jvp`).
- **Custom GPU kernels** from Metal or CUDA source text (`mlx_custom_kernel`). A single specification can
  include sources for both GPU backends.
- Operators and elementwise functions, shape and indexing, reductions, sorting, linear algebra, convolutions,
  Fourier transforms in one to n dimensions, random numbers and files (`.npy`, safetensors, GGUF).

[SIMPLE](https://github.com/hael/SIMPLE-Cryo) uses mlx-fortran for cryo-EM.
Follow [the application code](https://github.com/hael/mlx-fortran/blob/v0.1.0/docs/guides/simple_gpu.md)
from particle preparation through matching and reconstruction.

**What to know before relying on it.**

- The 0.1 series preserves the public API. A future 0.2 release may change it.
- GNU Fortran 14 or newer only, so far.
- float64 runs only on MLX's CPU device, as in MLX. The GPU may multiply float32 matrices at reduced precision
  (TF32) unless `MLX_ENABLE_TF32=0`.
- Four uses give a wrong answer, crash or leak without an error (indices outside the array, a function result
  inside a list of handles, a view of an expression, long loops that never evaluate). The quickstart gives the
  safe spelling of each, and an installed checker reports the forms it can see in your sources.
- Build and evaluate graphs from the program's initial thread, including inside OpenMP regions.
- The reference platform is macOS on Apple silicon with Metal. CPU-only builds run on macOS and Linux x86-64.
  The binding tests passed on an RTX PRO 5000 Blackwell with CUDA 13.0 and 13.5.
  The new FFT energy check has yet to run on CUDA.

**Trying it.** Use GNU Fortran 14 or newer and CMake 3.25 or newer. On a Mac, install the tools with
`brew install gcc cmake pkgconf` and install Xcode with the Metal Toolchain. The default build fetches
MLX 0.32.5 and mlx-c at commit `3a68346`. From the unpacked source directory, run the following commands.

```bash
cmake -S . -B build_release -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DFORTLS=OFF
cmake --build build_release --parallel
cmake --install build_release --prefix "$PWD/install"
cmake -S test/consumer -B build_examples -Dmlxf_DIR="$PWD/install/lib/cmake/mlxf"
cmake --build build_examples --target mlxf_example_first && build_examples/mlxf_example_first
```

Development of mlx-fortran is a collaboration between the Elmlund lab at the National Institutes of Health (NIH)
and Samy Bengio and co-workers at Apple. It is supported by the Anthropic AI for Science program.

Reports of what breaks, what is missing and what reads badly are very welcome, here or as issues on GitHub (the
bug template asks for the build's and the runtime's descriptions and the last error).

---

## 2. MLX discussions, "Show and tell"

For `ml-explore/mlx`. mlx-c has no discussions, so this is the one post.

**Title:** mlx-fortran: MLX from modern Fortran, through mlx-c

---

**mlx-fortran** is a Fortran interface to MLX, built on mlx-c. [Version 0.1.0](https://github.com/hael/mlx-fortran/releases/tag/v0.1.0) is available under the MIT license. Much scientific simulation code is written in Fortran, and
this gives it MLX's arrays, transforms and custom kernels on the GPU of Apple silicon.

How it sits on MLX:

- **Generated bindings to mlx-c 0.8.0.** The `bind(c)` layer is generated at build time from the mlx-c headers that
  are linked: 675 interfaces for 682 names, 7 skipped with a reason. In Fortran, 402 mlx-c functions are public.
  The rest cover internal operations and intentionally omitted features such as quantization and fp8.
- **Fortran's view.** Arrays stay column-major and 1-based for the user. Column-major order of a shape is
  row-major order of the reversed shape, so the library reverses shapes and translates axes and indices, and
  moves no element to do it.
- **Lifetime.** A Fortran `type(mlx_array)` holds a counted handle: assignment adds a reference and finalization
  releases it.
- **Errors.** Every mlx-c status is checked and no C++ exception crosses into Fortran. Graph construction
  errors normally stop the program. `mlx_from_checked` reports a refused allocation on upload, and evaluation
  and transfers offer a status argument.
- **Transforms and kernels from Fortran.** A Fortran callback is compiled (`mlx_compile`) and differentiated
  (`mlx_value_and_grad`, `mlx_vjp`, `mlx_jvp`, custom derivatives); `mlx_custom_kernel` takes Metal or CUDA
  source text.
- **One MLX per build.** The library checks MLX's version at its first call and stops, naming both versions, in
  a process whose MLX is not the one it was built against (MLX 0.32.5 and mlx-c `3a68346` by default).

[SIMPLE](https://github.com/hael/SIMPLE-Cryo) uses mlx-fortran for cryo-EM.
Follow [the application code](https://github.com/hael/mlx-fortran/blob/v0.1.0/docs/guides/simple_gpu.md)
from particle preparation through matching and reconstruction.

The reference platform is macOS on Apple silicon with Metal. CPU-only builds run on macOS and Linux x86-64.
The binding tests passed on an RTX PRO 5000 Blackwell with CUDA 13.0 and 13.5.
The new FFT energy check has yet to run on CUDA.
Use the CPU device for float64 and build with GNU Fortran 14 or newer.

Development of mlx-fortran is a collaboration between the Elmlund lab at the National Institutes of Health (NIH)
and Samy Bengio and co-workers at Apple. It is supported by the Anthropic AI for Science program.

---

## 3. Left out on purpose

- Any comparison of a Mac with the NVIDIA card, and any single figure for "the speedup".
- SIMPLE's speed depends on the dataset, build and route. The prototype measurements are historical.
- "Legacy Fortran", "zero-copy" without its limits, and grids beyond a discrete card's memory: not shown yet.
