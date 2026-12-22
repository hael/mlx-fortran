# How mlx-fortran works

Follow a calculation from a Fortran array to a device result.

1. [Fortran's view](00_fortran_view.md) covers memory order, dimensions, indices and Fourier layout.
2. [Handles, lifetime and errors](01_lifetime_and_errors.md) explains copying a handle, releasing it and recovering from failures.
3. [Evaluation and memory](02_evaluation_and_memory.md) describes when work runs and how much data stays live.
4. [Devices and threads](03_devices_and_threads.md) covers streams, OpenMP and sharing a GPU.
5. [Compilation and custom kernels](04_compilation_and_kernels.md) shows how a callback becomes a graph and how a kernel sees its inputs.

See the [binding contract](../reference/binding_contract.md) for the guarantees a caller can rely on.
For an application, [follow the production code in SIMPLE](../guides/simple_gpu.md).

## Historical studies

These experiments preceded the integration in SIMPLE. The code and run scripts were retired.
The methods and measurements below describe the prototypes at the time of each experiment.

| Question | Study |
| --- | --- |
| How were the experiments judged? | [Reference implementations](05_reference_implementations.md) and [CPU and GPU comparisons](13_cpu_and_gpu.md) |
| How were images matched? | [Polar matching](06_polar_matching.md), [pose refinement](08_pose_refinement.md) and [continuous search](14_polar_continuous_solve.md) |
| How was a volume reconstructed? | [Projection and insertion](07_projection_and_insertion.md) and [PCG reconstruction](09_pcg_reconstruction.md) |
| Which numerical choices mattered? | [Kernel forms](10_kernel_forms.md), [precision](11_precision.md) and [determinism](12_determinism.md) |
