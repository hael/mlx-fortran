# Retirement of the SIMPLE miniatures

The maintainer retired the toys after SIMPLE took over development. The last tree with the
complete experiments is `443c8c06ea478ebade5d9214b7d7f44bc48f3d49`. Use that revision for paths,
measurements and commands in earlier records. SIMPLE owns application tests, route selection,
hardware qualification and performance. This library owns the Fortran interface and its tests.

## Scope and review

- Remove the replicas, fixtures, benchmarks and independent application references together.
  Drop their registry, split processes, FFTW installation, off-state build, scripts and ledgers.
  Keep every binding suite, the ABI and installed-consumer checks, and the BLAS and user-cost benchmarks.
- Keep the general numerical checks. The FFT testers already implement independent direct sums.
  Adapt the old reference's Parseval check to exercise the binding on packed real spectra.
  Export the binding's own custom kernels for offline CUDA checks without application sources.
- Replace the walkthroughs with links to the production owners, separating plans from delivered
  implementations. Retain the dated measurements and the numbered decisions as historical records.
- Verify clean Debug and Release builds with warnings as errors, all surviving fast entries, the
  Parseval energy check on each available device, the named source exporter, installed consumers, static
  checks, command-line rejection of retired suites and link targets against the SIMPLE checkout.

## Work in SIMPLE

For the current status open [SIMPLE's index](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/README.md).
At SIMPLE `8a6c7d039` the following distinguish existing work from proposed experiments.

| Owner | Where to continue |
| --- | --- |
| Domain interfaces and tests | [GPU porting guide](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/guides/how2port_to_gpu.md), [backend policy](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/policies/mlx_backend_policy.md) and [implementation map](../../../docs/guides/simple_gpu.md) |
| Particle preparation, matching, view solves and insertion | [Particle flow](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/planned/gpu_particle_flow.md) and [report](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/planned/gpu_particle_flow_report.md) |
| Master lifetime, memory and reconstruction | [Master flow](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/planned/master_gpu_flow.md) and [report](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/planned/master_gpu_flow_report.md) |
| Scheduling and residency experiments | [Whole-run plan](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/planned/gpu_whole_run_flow.md) |
| Other proposed work | [FLEX fitting](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/planned/flex_fit_gpu.md) and [continuous pose](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/notes/planned/continuous_pose_gpu.md) |

Use the [historical workflow comparison](../../../docs/algorithms/13_cpu_and_gpu.md) only to interpret
the earlier results. A route tried in the prototypes need not be present in SIMPLE.

## Result and verification

- Removed the 38 application rows of `unit_kernels`, the FFTW wrapper's test and the workflow
  report reader's test. Comparing the two registries left the same 45 other suite names and
  entry points. The three application processes account for the budget change from 16 to 13.
  The source gate now checks 100 Fortran files under `src/` and `test/`, down from 218.
  The public library and generated API are unchanged.
- Clean Debug and Release builds in separate scratch trees used GNU Fortran 16.2.0,
  MLX 0.32.5, mlx-c `3a68346`, warnings as errors and a required GPU. Each fast gate
  passed 13/13 without skips on CPU and one Apple M3 Pro GPU (`applegpu_g15s`).
  The entries were `unit_core`, `unit_array`, `unit_ops`, `unit_linalg`, `unit_fft`,
  `unit_compile`, `unit_transforms`, `unit_fast`, `unit_random`, `unit_io`,
  `unit_distributed`, `object_contracts` and `kernel_cache`.
- The FFT sub-suite passed 145 checks in each build. An isolated build with the plane
  weights removed failed exactly four checks, odd and even lengths on each device.
  The kernel exporter wrote ten records per build. The old area, part argument and
  workflow benchmark each returned status 2. The static checks rejected planted FFTW
  dependencies in Fortran and CMake. The Release test executable no longer links FFTW.
- Both installed consumers and examples passed on CPU and Metal. The embedded and fetched
  parent checks passed. The BLAS crossover ran through square size 32 and the batched
  product. The user-cost benchmark passed all 318 checks. Both manual timings reported
  the IEEE overflow flag at process exit, also reproduced on the earlier Release binary.
  A [temporary probe](../planned/mlxf_mlx_0325_upgrade.md#benchmark-overflow-investigation)
  traced the flag to the initial GPU count on the M3 Pro. After a diagnostic clear,
  neither benchmark raised it again on the calling thread in separate CPU and Metal runs.
- Checked source links against SIMPLE at `8a6c7d039`. Checked the Linux session's step
  selection with `scripts/check_cuda_session.sh`. Before the fix, `--gate tier=full` lost
  the parent build and `--gate steps=build` returned success. The static gate now checks
  the full plan and requires status 2 for the conflicting options. No Linux, CPU-only MLX,
  NVRTC or NVIDIA hardware run was made for this change.
