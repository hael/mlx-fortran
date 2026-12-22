# Use the installed library

Use this guide to link an existing Fortran application against the installed package.
The [first program](../../README.md#a-first-program) and [quickstart](quickstart.md)
show how to create and use arrays. For complete signatures and behavior, see the
[API reference](../reference/api_reference.md) and the [binding contract](../reference/binding_contract.md).

## What it needs

| | supported | not supported |
| --- | --- | --- |
| compiler | GNU Fortran 14 or newer; a consumer uses **the exact compiler version** the library was built with (the package refuses another: "mlxf Fortran compiler mismatch") | other compilers (ifx, flang, LFortran): CMake refuses them |
| MLX | **shared** mlx-c matching the build, including the attention ABI (pinned commit `3a68346`, version 0.8.0, MLX 0.32.5) | a static `libmlxc`, another mlx-c release |
| platform | macOS on Apple silicon with Metal, Linux x86-64 with CUDA, or a CPU-only build on either platform | other platforms |
| threads | **one thread** builds and evaluates graphs; with OpenMP (on by default) every library call from a thread of a parallel region other than the program's initial thread, at any level, stops | calls from several threads: another host thread (pthreads, GCD, C++) is not detected |
| build | CMake 3.25 or newer, or pkg-config | |
| optional | Python 3.7 or newer, for the lifetime checker | |

A Metal or CUDA build needs a visible GPU even for CPU allocations. For a host without
one, configure with `-DMLXF_BUILD_MLX=CPU -DMLXF_REQUIRE_GPU=OFF` and no `MLXC_ROOT`.
See [dependency selection](set_up_dev.md#2-mlx-and-mlx-c) for the build tools and options.

CMake also checks the attention prototype in `mlx/c/fast.h`. Both known signatures report
mlx-c 0.8.0. For a moved installation, point `MLXC_ROOT` at the copied pair, including its
`mlxf_deps.txt`. Both builds must record the same commits, backend, recipe, patches and signature.
Rebuild mlx-fortran if the records are incomplete or disagree. Older recipe 2 installations work
in place. With pkg-config you must keep the original shared libraries yourself.

An OpenMP code keeps its parallel regions for its own host work and calls the library outside them, or inside
them from the initial thread alone (a `masked` block) while the team works on host data; data the library copied
out may be processed in parallel.

## Install and link

```bash
cmake -S . -B build_release -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=OFF -DFORTLS=OFF
cmake --build build_release --parallel
cmake --install build_release --prefix "$HOME/local/mlxf" --component mlxf
```

```cmake
find_package(mlxf CONFIG REQUIRED)               # -Dmlxf_DIR=$HOME/local/mlxf/lib/cmake/mlxf
target_link_libraries(my_application PRIVATE mlxf::mlxf)
mlxf_check_lifetime(my_application)              # optional: the lifetime checker before each build
```

Import only `mlxf`, with an `only:` list; it is the one installed module. pkg-config users read
`pkg-config --cflags --libs --static mlxf` and must check its `fortran_compiler_version` and `mlxc_version`
themselves (the CMake package checks both). The installed check, `scripts/check_install.sh`, does all of this
from a scratch prefix, and [using the library from SIMPLE](use_from_simple.md) gives the details of embedding.

## Precision and devices

Choose the default device with `mlx_set_default_device`. The GPU is normally the default
when present. Some operations, including factorizations and solvers, always use the
[CPU stream](../reference/binding_contract.md#selecting-a-device).

| Fortran kind | MLX dtype | Where to use it |
| --- | --- | --- |
| `real(real32)` | float32 | CPU or GPU. Set `MLX_ENABLE_TF32=0` before launch to request full float32 matrix products. |
| `real(real64)` | float64 | CPU only. A float64 operation built on the GPU stops. |
| `complex(real32)` | complex64 | CPU or GPU. MLX has no complex128 transfer. |
| Signed integers of 8, 16, 32 or 64 bits and `logical(c_bool)` | int8 to int64 and bool | CPU or GPU. Integer statistics such as `mlx_mean` use float32. |

These kinds transfer directly with `mlx_from`, `mlx_from_checked`, `mlx_to`, `mlx_to_alloc`,
`mlx_view`, `mlx_alloc` and `mlx_item`. Convert float16, bfloat16 and unsigned integers with
`mlx_astype` before transferring to Fortran.

Result storage and calculation precision can differ. On MLX 0.32.5 the CPU computes
float64 `exp`, `sin` and `cos` to double precision. FFTs still use float32 or complex64,
even with double-precision input. Consult the [precision limits](../reference/binding_contract.md#storage-dtype-and-calculation-precision)
and the [scalar promotion examples](quickstart.md#dtypes-and-results) when choosing input kinds.

## Errors

| When | What happens | What to do |
| --- | --- | --- |
| Uploading an array that MLX refuses to allocate | `mlx_from` stops. `call mlx_from_checked(x, a, status)` returns a nonzero status and leaves `a` unchanged. | Use the checked form where an allocation can fail. Check its required `status` before using `a`. |
| Building a graph with invalid inputs, such as incompatible shapes or float64 on the GPU | `error stop 86`. A later evaluation cannot catch the error. | Validate shapes and extents first. Check untrusted index values with `mlx_check_indices` because the operations can accept an invalid index silently. |
| Evaluating, copying out, using files, selecting devices or applying a function or kernel | A checked call returns a nonzero status on failure. Omitting an optional status requests a stop. | Pass `status=` and read `mlx_last_error()` immediately on failure. |
| Inside an `mlx_function` callback | The callback must return a status and never stop. | Validate inputs before using operations that could stop. |

The [error contract](../reference/binding_contract.md#6-errors) explains what is preserved
after a failure and which programming errors still stop even in a checked upload.

## Ownership

`type(mlx_array)` holds a counted handle: assignment shares it, finalization releases it, and `mlx_live_count()`
reports what is alive. gfortran mis-finalizes a few forms (a function result in a list of handles, `[a, exp(b)]`;
a result assigned to a whole array of handles, `v = exp(a)`; and others): the installed
`<prefix>/share/mlxf/check_consumer.py` (or `mlxf_check_lifetime` in CMake) reports each with its line and the
safe spelling, and lists what it cannot see. A pointer from `mlx_view(w, p)` is valid while the named array `w` is
unchanged; a buffer from `mlx_alloc` may be written only until the array is first passed to the library.

## Costs

A synchronous evaluation waits for the device, so a loop that calls `mlx_eval` at every step pays that wait
each time. Measured on an Apple M5 Ultra (MLX 0.32.4, `MLX_ENABLE_TF32=0`, a Release build), by
`mlxf_test_exec test=bench_user_costs suite=costs`, median of five repeats after a warm-up, with the range; a
measurement of this machine, not a promise:

| what | GPU | CPU device |
| --- | --- | --- |
| a small step (`a = a*0.999 + 0.001`, 4096 float32) evaluated at every step | 152 to 216 µs per step | 11.6 to 13.1 µs |
| the same steps evaluated once at the end | 6.5 to 7.3 µs per step | 4.4 to 4.9 µs |
| one element read by `mlx_item(mlx_slice(a, [i], [i]))` | 19.1 to 19.5 µs per element | 10.5 to 12.5 µs |
| all 4096 elements read by one `mlx_to` (evaluated array) | 0.15 µs per copy | 0.15 µs |
| `2*a` of 64 MiB in by `mlx_from` and out by `mlx_to` | 3.1 to 3.2 ms (42 GB/s of data in and out) | 2.8 to 2.9 ms (47 GB/s) |
| the same through a buffer from `mlx_alloc`, written once, read by `mlx_view` (no copy) | 4.5 to 4.8 ms (28 to 30 GB/s: allocating and filling the fresh buffer dominates) | 4.8 ms (28 GB/s) |
| `exp(x)*2 + 1` on 4096 values, called directly and evaluated | 157 µs per call | 13.6 to 15.1 µs |
| the same through `mlx_function`, and compiled (warm) | 157 µs, 142 µs | 15.2 to 15.6 µs, 11.4 to 11.5 µs |
| the compiled function's first application (its trace; cold) | 140 ms in a fresh process, 1.3 ms once MLX's kernel cache is warm | 0.35 to 0.38 ms |

The two values of each cell are the medians of two runs of the benchmark (load 3.7 to 4.0).

Group operations and evaluate at a batch boundary. Use one `mlx_to` to read many elements.
A loop of `mlx_item` calls pays the wait repeatedly. For long loops, watch `mlx_active_memory()`
and `mlx_peak_memory()` to keep unevaluated work within budget.

Compilation is most useful when a callback runs many times and the first call's cost is spread
across them. Similarly, `mlx_alloc` saves a copy when you produce data directly into its buffer.
On a discrete GPU, [transfers to host memory](../reference/binding_contract.md#transfers-on-cuda)
can still cost time even with a pointer view.
