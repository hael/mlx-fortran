---
name: Performance report
about: A computation slower than expected, or a timing to compare. doc/how2s/how2time.md shows how to time it.
labels: performance
---

<!-- Time as doc/how2s/how2time.md shows: evaluate and synchronize inside the clock, one untimed pass first,
     repeats so that a sample lasts at least 50 ms, ten samples, the median and the range. -->

**What is slow, and what you expected**

**The program** (the smallest one that shows it; the operations, shapes and dtypes)

**The timing**

- evaluations per sample, and the number of samples:
- median and range per evaluation:
- the transfers to and from Fortran, timed apart:
- peak memory of one evaluation (`mlx_peak_memory`):

**The machine and the build**

- chip, memory, operating system:
- `mlxf_runtime_description()` (MLX's version, the device, `MLX_ENABLE_TF32`):
- mlx-fortran's version (`mlxf_version_string()`) or commit:
- compiler and build type (Debug or Release):
- the machine's load while timing (`uptime`), and other programs using the GPU:
