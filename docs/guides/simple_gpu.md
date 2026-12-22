# Using the GPU in SIMPLE

[SIMPLE](https://github.com/hael/SIMPLE-Cryo) uses mlx-fortran for cryo-EM image processing.
To build a Fortran application against the same library, start with
[linking from a parent project](use_from_simple.md). To understand or change an application
algorithm, follow the links below to SIMPLE's current development branch.

## Follow a particle through the calculation

Start with SIMPLE's descriptions of [refinement](https://github.com/hael/SIMPLE-Cryo/blob/master/docs/algorithms/refine3d.md)
and [solving a 3D structure](https://github.com/hael/SIMPLE-Cryo/blob/master/docs/algorithms/solve3d.md).
A refinement iteration compares images with candidate projections, refines their orientations
and uses them to update the volume. Each stage has its own data layout and memory budget.

| Stage | What to look for in SIMPLE |
| --- | --- |
| Prepare a particle | [Particle preparation](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/image/mlx/simple_ptcl_prep_device_mlx.f90) chains normalisation, cropping, shifts and Fourier transforms. Follow the buffers that stay on the device. |
| Project a reference | Compare the [projector interface](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/image/simple_projector_device.f90) with its [MLX implementation](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/image/mlx/simple_projector_device_mlx.f90). A kernel interpolates a batch of directions from the volume. |
| Match images to references | [Polar matching](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/pftc/mlx/simple_pftc_match_device_mlx.f90) scores candidates and screens shifts. The [view calculation](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/pftc/mlx/simple_pftc_view_device_mlx.f90) evaluates continuous changes in orientation. |
| Insert particle data | [Fourier insertion](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/volume/mlx/simple_rec_insert_device_mlx.f90) assigns work by output voxel. Compare that ownership with projection, where each output samples an existing volume. |
| Reconstruct the volume | Read the [reconstruction method](https://github.com/hael/SIMPLE-Cryo/blob/master/docs/algorithms/reconstruction.md) alongside the [preconditioned conjugate gradient (PCG) iteration](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/opt/simple_pcg_solver.f90). The [device implementation](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/volume/mlx/simple_rec_device_mlx.f90) keeps the vectors for one half map on the GPU and performs the device steps. |

## Decide what runs on the GPU

A small upload can succeed even when the master's PCG solve needs more memory than the card has.
SIMPLE's [`rec_device_fit`](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/volume/simple_rec_device.f90) checks the padded working set and the
largest buffer. The [refinement planner](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/resources/simple_refine3D_demand.f90) uses that check
in `master_gpu_fit` and `plan_allowed`. At run time the
[reconstruction factory](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/volume/simple_rec_device_factory.f90) signals `no_room` to
[`compute_route`](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/mlx/simple_compute_route.f90) if the solve cannot fit.
The master then solves on the host while particle processes can continue on the GPU.

The [memory budget](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/mlx/simple_gpu_budget.f90) sizes tiles and caps the cache.
Route selection stays separate. See the [device probe](use_from_simple.md#whether-a-part-can-use-the-gpu)
for the checks a caller can make through mlx-fortran.

For a new application, compare results with an independent host calculation at the same
precision and input scale. Measure the whole iteration, including transfers and waits.
SIMPLE's [traffic counters](https://github.com/hael/SIMPLE-Cryo/blob/master/src/main/mlx/simple_gpu_traffic.f90)
show where to count them. For costs specific to the binding, use the
[timing guide](time.md) and [BLAS comparison](replace_blas.md).

## Earlier experiments

The [reference calculations](../algorithms/05_reference_implementations.md) and
[CPU and GPU measurements](../algorithms/13_cpu_and_gpu.md) document the prototypes that
informed this work. Their executables have been retired. Their timings compare two routes
through each prototype and cannot predict a production run. Changes to the algorithms,
their validation on real data and performance measurements now belong in SIMPLE.
