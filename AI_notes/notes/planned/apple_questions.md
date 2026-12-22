# MLX reports and mlx-c questions

SIMPLE is a cryo-EM package in modern Fortran. We are developing mlx-fortran on top of mlx-c for its
matching and reconstruction workloads. Four reports below reproduce directly through Python MLX,
without Fortran or mlx-c. We would appreciate guidance on fixes or supported alternatives.

**Verified 2026-11-30:** Apple M2 Ultra (`applegpu_g14d`), macOS 26.7.3, Python 3.14.6,
`mlx==0.32.5`, `mlx-metal==0.32.5`, NumPy 2.5.5; `MLX_ENABLE_TF32=0` set before starting Python.
Current MLX source was also checked at `854d7940f98f`; main was not built. mlx-c questions refer to
0.8.0 / `a26f2d584a14`. CUDA was not rerun. Questions 4 and 27 also cover the mlx-c development
revision `3a6834635226`, checked against the release headers on 2026-12-20.

Question numbers are retained from the earlier correspondence list.

## Four reproduced reports

### Question 29 Reusing an exporter after a failed trace segfaults.

Status: reproduced in 0.32.5.

The first call raises the intended exception; the second call of the same exporter receives SIGSEGV
(shell exit 139). Could a failed trace roll back its table entry, or leave an exporter that refuses
further calls safely? [Source: insertion before tracing, without rollback][export-source].

Run this example in its own process; it deliberately reproduces the crash:

```python
import resource
import tempfile
import mlx.core as mx
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))

def fail_trace(x):
    raise ValueError("intentional trace failure")

scratch = tempfile.mkdtemp(prefix="mlxf_export_review_")
exporter = mx.exporter(scratch + "/failed.mlxfn", fail_trace)
for attempt in (1, 2):
    print("attempt", attempt, flush=True)
    try:
        exporter(mx.array([1.0]))
    except ValueError as error:
        print(error, flush=True)
```

### Question 30 A singleton RoPE offset is accepted but not broadcast correctly on Metal.

Status: reproduced in 0.32.5.

Scalar and length-one rank-1 offsets agree on CPU; their maximum absolute difference on the M2 GPU
is **1.2716826**. Could the singleton case use a zero offset stride, or be rejected consistently?
[The Metal code chooses a nonzero stride based on rank, not size][rope-source].

```python
import mlx.core as mx
import numpy as np
for device in (mx.cpu, mx.gpu):
    with mx.stream(device):
        x = mx.array(np.arange(60, dtype=np.float32).reshape(5, 3, 4) / 60)
        options = dict(dims=4, traditional=False, base=10000., scale=1.)
        scalar = np.array(mx.fast.rope(x, offset=mx.array(1, mx.int32), **options))
        singleton = np.array(mx.fast.rope(x, offset=mx.array([1], mx.int32), **options))
        print(device, np.max(np.abs(scalar - singleton)))
```

### Question 42 A weak signal loses relative accuracy when IRFFT batches it with stronger signals.

Status: reproduced in 0.32.5.

For the same weak row, `max(abs(error)) / max(abs(reference))` is **8.46e-5** on GPU in a mixed-amplitude
batch, versus **1.09e-7** alone. CPU gives **8.84e-8** in both cases. A zero row also acquires nonzero
output on GPU (L2 norm **6.54e-8**; zero on CPU). The [real-transform kernel packs
adjacent pairs into one complex transform][fft-source]; finite-precision mixing is a plausible
explanation. Is there an accuracy-preserving route for large amplitude differences, or could this
tradeoff be documented? Full Hermitian expansion followed by complex IFFT avoided both effects in this
fixture (weak-row relative error **1.21e-7** on GPU); is that the recommended workaround? This matters
for low-power particles in scientific scoring.

```python
import mlx.core as mx
import numpy as np
rng = np.random.default_rng(20261130)
z = (rng.normal(size=(8, 17)) + 1j*rng.normal(size=(8, 17))).astype(np.complex64)
z[2] *= np.float32(1e-3)
z[4] = 0
reference = np.fft.irfft(z.astype(np.complex128), n=32, axis=-1)
for device in (mx.cpu, mx.gpu):
    with mx.stream(device):
        batch = np.array(mx.fft.irfft(mx.array(z), n=32, axis=-1))
        alone = np.array(mx.fft.irfft(mx.array(z[2:3]), n=32, axis=-1))[0]
    scale = np.max(np.abs(reference[2]))
    print(device, np.max(np.abs(batch[2]-reference[2]))/scale,
          np.max(np.abs(alone-reference[2]))/scale, np.linalg.norm(batch[4]))
```

### Question 24 A float64 CPU convolution silently computes with float32 precision.

Status: reproduced in 0.32.5.

A one-tap identity convolution returns exactly 1 while retaining float64 dtype, losing the representable
residual `2**-30`. Could this path compute in float64 or reject that dtype explicitly?
[Source: CPU convolution][conv-source].

```python
import mlx.core as mx
with mx.stream(mx.cpu):
    x = mx.array([1 + 2**-30], dtype=mx.float64).reshape(1, 1, 1)
    y = mx.conv1d(x, mx.ones((1, 1, 1), dtype=mx.float64))
    print(y.dtype, y.item() - 1)
    # Observed: mlx.core.float64 0.0
    # Expected residual: 9.313225746154785e-10
```

## Related RFFT behavior question

### Question 45 Can a batched RFFT column depend on its paired neighbor?

Status: reported on M5 Ultra with MLX 0.32.4 on 2026-11-30; not rerun in the 0.32.5 review above.

For a float32 batch of shape `(32, 15, 64)` in Fortran order, RFFT along the first dimension gives
slightly different bits when the 64 batch entries are reversed and the outputs reordered for comparison.
All 64 entries differ in their last bits. Repeating the same order gives identical bits; using complex
FFT with zero imaginary input also gives identical column bits across the two batch orders.

Does the real-transform path pack neighboring real columns into one complex transform, making rounding
depend on the pairing? This is the forward counterpart of question 42. Could the behavior and the complex
FFT alternative be documented? The observation concerns batch-order dependence, not an established
violation of an accuracy bound.

Original Fortran reproducer: `scratch/keep/probe/bitprobe.f90` from the recorded M5 run, seed 3,
960 columns of length 32, reversing the last batch axis. The
[measurement report](../completed/mlxf_kernel_k9b_report.md) records the finding;
its polar evaluations already use complex FFT for real columns to avoid this dependence.

## Two MLX questions on versions and keys

### Question 46 Is a `.mlxfn` file written by one version of MLX read by the later ones?

Status: open, not sent; read 2026-12-01 in MLX 0.32.4.
`export_function` writes MLX's version string as the first field of a `.mlxfn` file's header, and
`import_function` reads it without using it, so a file written by another version is parsed as if it were
this one's. Is reading a file of an earlier version a promise? If not, could the import compare the
recorded version with its own and refuse a file it cannot read, naming both versions?
[Source: `write_header` and `ImportedFunction`][export-header]. Meanwhile our compatibility policy promises
nothing for a `.mlxfn` file read by another MLX than the one that wrote it.

### Question 47 Can a key be derived from a key and an integer, as JAX's `fold_in` does?

Status: open, not sent; read 2026-12-01 in MLX 0.32.4 and mlx-c 0.8.0.
MLX's generator offers `key(seed)`, `split(key)` and `split(key, num)`. JAX's `fold_in(key, data)` also
derives a key from a key and an integer, so that an index (a particle's number, an iteration) names its
own stream without knowing in advance how many there will be. Is there a supported way to do this with
MLX's Threefry generator, and would MLX consider a `fold_in`? [`mlx/random.h`][random-header]. Meanwhile
a program that needs one stream per index splits a key into as many keys as it needs and takes key i.

## An MLX question on CUDA custom kernels

### Question 48 Could custom CUDA kernels be written to the disk cache, safely for processes that start together?

Status: open, not sent; found 2026-12-01 with MLX 0.32.4 and CUDA 13.0 on an RTX PRO 5000 Blackwell
(`sm_120a`); MLX main checked at `6371f1ce7` (2026-11-29).
`CustomKernel::eval_gpu` passes `use_disk_cache=false` to `get_jit_module`, so NVRTC compiles a custom
kernel again in every process, although `JitModule` already looks for it in the cache. Each custom kernel's
source opens with `mlx/backend/cuda/device/utils.cuh` and `<cooperative_groups.h>`, so a compile costs
about 1.3 s whatever the kernel's size. Our workload runs many processes on one GPU (a cryo-EM refinement
splits its particles into parts of about eight CPU threads each), and every part compiles the same kernels
when it starts. Would you take an opt-in write for custom kernels (an environment variable, or a parameter
of `cuda_kernel`)? Three properties would make the cache safe for processes that start together, for MLX's
own kernels too:

1. write to a temporary file in the cache directory and rename it into place, so that a reader never loads
   a partial file;
2. put the compute capability and the NVRTC version in the key or the file name, so that one directory
   serves different GPUs and toolkits;
3. remove an entry that cannot be read or that `cuModuleLoadData` rejects and compile again, rather than
   throw, with a hash of the binary stored beside it to catch a truncated file.

ArrayFire's CUDA backend does all three (`src/backend/cuda/compile_module.cpp`: a temporary file and
`rename`, files named `KER<hash>_CU_<cc>_AF_<version>.bin`, an FNV-1a hash of the cubin checked on load).
[Source: the `false` in `custom_kernel.cpp`][cuda-custom-kernel]; [the cache's read, write and load in
`jit_module.cpp`][cuda-jit-module]. Meanwhile mlx-fortran keeps no cache of its own and does not patch MLX:
a kernel compiles once per process, and a kernel that fails to run is held refused for its shape rather
than compiled again at every evaluation.

## Questions for mlx-c

### Question 1 CMake package name.

Status: source confirmed.
Could [`MLXCConfig.cmake`][cmake-config] pass `MLXC`, rather than `MLX_C`, to
`find_package_handle_standard_args`? The mismatch produces a developer warning for consumers.

### Question 2 Static package dependencies.

Status: source confirmed; support question.
The exported config does not discover MLX. Is static consumption supported, and if so could it call
`find_dependency(MLX)`? PRIVATE linkage alone is not the issue: static consumers still need the
transitive link dependency to be discoverable. We currently require shared mlx-c.

### Question 4 Compatibility policy.

Status: open. Both the [0.8.0 release][release-build] and [development revision][dev-build] default
to `MLX_C_VERSION 0.8.0`, but [PR 148][attention-change] changed the C calling convention of
`mlx_fast_scaled_dot_product_attention` under the same symbol.

| mlx-c revision | MLX selected by default | Parameters after `values` | Total arguments |
| --- | --- | --- | --- |
| [v0.8.0 (`a26f2d5`)][release-fast] | 0.32.4 | `float scale, const char* mask_mode, …` | 10 |
| [`3a68346`][dev-fast] | 0.32.5 | `float scale, int window_size, const char* mask_mode, …` | 11 |

A C11 syntax check accepts the ten-argument call only with the release header. Inserting `-1`
after `scale` reverses the result. A previously compiled caller can still resolve the symbol
against the other library and pass arguments in the wrong positions.

What ABI compatibility should bindings expect between releases and on development builds?
Could an incompatible change get a distinct ABI identifier or a new symbol when it lands?
How should bindings determine which MLX versions a given mlx-c revision supports?

### Question 27 mlx-c version identification.

Status: API request.
Could mlx-c expose its own build/runtime version? [`mlx_version`][c-version] reports MLX's version.
For the two builds in question 4, the mlx-c package version alone cannot identify the attention
signature. Could a header constant and a runtime query report matching ABI identifiers, so a
binding can check the loaded library against the headers it used before calling that symbol?

### Question 9 Runtime precision configuration through C.

Status: API gap.
MLX 0.32.5 has [`config.update` / `scoped_update`][config-source], including `MLX_ENABLE_TF32`.
Could mlx-c expose these, with guidance on when lazy evaluation and compiled kernels read the setting?
We need explicit precision control without weakening our scientific accuracy requirements.

### Question 21 Custom Metal kernel math mode.

Status: API gap.
Could mlx-c expose MLX's `compile_options` math mode through an ABI-compatible API? Its constructor
currently uses the default. We would keep safe mode as default and validate any alternative.
[mlx-c implementation][c-fast].

### Question 31 Iterator and stream contracts.

Status: documentation request.
Could the map-iterator headers document **0 = item, 2 = end, 1 = error**? Could load/distributed headers
also explain CPU-stream requirements on Metal? Explicit GPU streams can select unsupported primitives;
CUDA capabilities differ. [Iterator implementation][c-map].

### Question 38 Unused object in a public header.

Status: source confirmed; cleanup request.
Could [`static mlx_array mlx_array_empty;`][c-array] be removed or replaced? An otherwise empty C consumer
including `mlx/c/mlx.h` fails under GCC `-Wall -Werror` because of the unused object. The prior Linux
reproduction used GCC 15.2; Linux was not rerun in this review.

## One remaining MLX documentation correction

### Question 19 IRFFT default length.

Status: docstring defect confirmed.
[The Python docstring][fft-doc] still says `a.shape[axis] // 2 + 1`; the inferred real output length is
`2 * (a.shape[axis] - 1)`. Odd output lengths need explicit `n`.

[export-header]: https://github.com/ml-explore/mlx/blob/v0.32.4/mlx/export.cpp
[random-header]: https://github.com/ml-explore/mlx/blob/v0.32.4/mlx/random.h
[cuda-custom-kernel]: https://github.com/ml-explore/mlx/blob/v0.32.4/mlx/backend/cuda/custom_kernel.cpp
[cuda-jit-module]: https://github.com/ml-explore/mlx/blob/v0.32.4/mlx/backend/cuda/jit_module.cpp
[export-source]: https://github.com/ml-explore/mlx/blob/854d7940f98f8e108f60c80c0be9bb5413729c1a/mlx/export.cpp#L793
[rope-source]: https://github.com/ml-explore/mlx/blob/854d7940f98f8e108f60c80c0be9bb5413729c1a/mlx/backend/metal/rope.cpp#L147
[fft-source]: https://github.com/ml-explore/mlx/blob/854d7940f98f8e108f60c80c0be9bb5413729c1a/mlx/backend/metal/kernels/fft/readwrite.h#L475
[conv-source]: https://github.com/ml-explore/mlx/blob/v0.32.5/mlx/backend/cpu/conv.cpp
[cmake-config]: https://github.com/ml-explore/mlx-c/blob/a26f2d584a14ec619ae8db9a09be03becd47598a/mlx-c.pc.in
[release-build]: https://github.com/ml-explore/mlx-c/blob/a26f2d584a14ec619ae8db9a09be03becd47598a/CMakeLists.txt#L10-L39
[dev-build]: https://github.com/ml-explore/mlx-c/blob/3a6834635226a4c3d72135ade8a5cbc8fd2cfd76/CMakeLists.txt#L10-L39
[attention-change]: https://github.com/ml-explore/mlx-c/pull/148
[release-fast]: https://github.com/ml-explore/mlx-c/blob/a26f2d584a14ec619ae8db9a09be03becd47598a/mlx/c/fast.h#L205-L215
[dev-fast]: https://github.com/ml-explore/mlx-c/blob/3a6834635226a4c3d72135ade8a5cbc8fd2cfd76/mlx/c/fast.h#L205-L216
[c-version]: https://github.com/ml-explore/mlx-c/blob/a26f2d584a14ec619ae8db9a09be03becd47598a/mlx/c/version.h
[c-fast]: https://github.com/ml-explore/mlx-c/blob/a26f2d584a14ec619ae8db9a09be03becd47598a/mlx/c/fast.cpp
[c-map]: https://github.com/ml-explore/mlx-c/blob/a26f2d584a14ec619ae8db9a09be03becd47598a/mlx/c/map.cpp
[c-array]: https://github.com/ml-explore/mlx-c/blob/a26f2d584a14ec619ae8db9a09be03becd47598a/mlx/c/array.h
[config-source]: https://github.com/ml-explore/mlx/blob/v0.32.5/python/src/config.cpp
[fft-doc]: https://github.com/ml-explore/mlx/blob/v0.32.5/python/src/fft.cpp
