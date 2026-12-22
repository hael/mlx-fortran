# Notes

Start with the [roadmap](planned/mlxf_roadmap.md) for priorities. Open the owning note for its
current status, evidence and next decision. Dates and instructions within older run records apply
to the base named in that record.

## Active work

| Subject | Owning note |
| --- | --- |
| Priorities and numbered rulings | [Roadmap](planned/mlxf_roadmap.md) |
| Pinned dependencies, installation and platform qualification | [MLX and mlx-c upgrade](planned/mlxf_mlx_0325_upgrade.md) |
| CUDA measurements and outstanding card checks | [Blackwell visits](planned/mlxf_cuda_blackwell.md) |
| CUDA cache patch, validation and upstream proposal | [Compiled kernel cache](planned/mlxf_kernel_disk_cache.md) |
| Deferred user safeguards | [User hardening](planned/mlxf_user_hardening.md) |
| SIMPLE integration background | [Division of work and transfers](planned/mlxf_simple_crossings.md) and [mode decisions](planned/mlxf_modes_and_integration.md) |
| Unresolved questions for MLX engineers | [Apple questions](planned/apple_questions.md) |
| Paper and release preparation | [Publication](planned/mlxf_publication.md) and [announcement draft](planned/mlxf_0.1.0_announcement.md) |

## Completed work

The reports below describe their own commits. Follow the active note above for later developments.
A completed batch may leave its parent milestone open.

See [retirement of the SIMPLE prototypes](completed/mlxf_toy_retirement.md) for the last
source revision, retained tests and links to active developments in SIMPLE.

### Library and consumers

| Record | Scope |
| --- | --- |
| [Core design](completed/mlxf_design.md), [report](completed/mlxf_design_report.md) | Handle ownership and original design decisions |
| [Parity Phases 0–1](completed/mlxf_mlxc_parity_phase1.md) | Header probes, elementwise wrappers and calibration |
| [mlx-c parity](completed/mlxf_mlxc_parity.md), [report](completed/mlxf_mlxc_parity_report.md) | Coverage by operation and closure of the parity ledger |
| [Refactoring of the library and the test tree](completed/mlxf_refactor.md), [report](completed/mlxf_refactor_report.md) | Library modules, submodules and test layout |
| [Release hardening](completed/mlxf_release_hardening.md), [report](completed/mlxf_release_hardening_report.md) | Installed package, ABI probe and CPU tests |
| [User-facing hardening report](completed/mlxf_user_hardening_report.md) | User safety and benchmark correctness on two Metal architectures |
| [CPU-only safeguards](completed/mlxf_safeguards_cpu.md), [report](completed/mlxf_safeguards_cpu_report.md) | Derivative checks, compatibility policy and weekly upstream comparison |
| [ArrayFire-inspired user aids](completed/mlxf_user_aids.md), [report](completed/mlxf_user_aids_report.md) | Error classes, graph limits, slicing and tested examples |
| [JAX-inspired safeguards](completed/mlxf_safeguards.md), [report](completed/mlxf_safeguards_report.md) | Runtime version, golden files, index clamping and gradients |
| [Construction errors as statuses for the first seam (C7)](completed/mlxf_checked_construction.md), [report](completed/mlxf_checked_construction_report.md) | Checked uploads and probing device availability |
| [The library fetched and built by SIMPLE's build](completed/mlxf_fetched_build.md) | Parent configuration, dependency directory and source refresh |

### Builds and devices

| Record | Scope |
| --- | --- |
| [dell2 bring-up](completed/mlxf_dell2_bringup.md) | Agent setup and plain Fortran on Linux |
| [Linux, CPU only, on dell2](completed/mlxf_linux.md), [report](completed/mlxf_linux_report.md) | CPU-only MLX build, suite and consumer |
| [CUDA on NVIDIA Blackwell](completed/mlxf_cuda.md), [report](completed/mlxf_cuda_report.md) (Parts A and B) | CUDA build and kernel sources before testing on hardware |
| Blackwell visits [one](completed/mlxf_cuda_blackwell_report.md), [two](completed/mlxf_cuda_blackwell_report_2.md) and [three](completed/mlxf_cuda_blackwell_report_3.md) | Bring-up, connected workflow, memory per part and joint search |
| [Missing FFTW and M2 test repairs](completed/mlxf_ci_m2_repairs.md) | Optional FFTW, pose launch, rounding, fallback and route checks |

### Measurements and SIMPLE integration

| Record | Scope |
| --- | --- |
| [Milestone 1](completed/mlxf_milestone1.md), [M5 run](completed/mlxf_m1_m5.md), [report](completed/mlxf_milestone1_report.md) | Dense scoring and Fourier-Bessel maps on the M5 Ultra |
| [M2 milestone record](completed/mlxf_milestone1_m2.md), [M2 report](completed/mlxf_milestone1_m2_report.md) | Earlier implementation, checks and measurements on the M2 Ultra |
| [The CPU and GPU workflows](completed/mlxf_cpu_gpu_workflows.md), [Part A](completed/mlxf_cpu_gpu_workflows_a_report.md) and [Part B](completed/mlxf_cpu_gpu_workflows_b_report.md) | Process and thread layouts, CPU baselines and stage timings |
| [The toy reconstructor's CPU insertion, threaded over the batch](completed/mlxf_insert_host_slabs.md), [report](completed/mlxf_insert_host_slabs_report.md) | Threaded CPU baseline for the former insertion workflow |
| [Hybrid workflow](completed/mlxf_hybrid_workflow_batch.md), [Part A](completed/mlxf_hybrid_workflow_batch_a_report.md) and [Part B](completed/mlxf_hybrid_workflow_batch_b_report.md) | Baseline, handoff and connected CPU and hybrid passes |
| [The workflow `match` at 2D sizes](completed/mlxf_match2d_preset.md), [report](completed/mlxf_match2d_preset_report.md) | Small reference sets and the crossover between list and dense scoring |
| [Toy architecture](completed/mlxf_toy_architecture.md), [report](completed/mlxf_toy_architecture_report.md) | Polar calculator, memory layout and driver baseline |
| [The review's fixes, then the toys in the shape of SIMPLE's integration](completed/mlxf_toy_seam.md), [report](completed/mlxf_toy_seam_report.md) | Four review fixes and the boundary between host and device code |
| [The polar toys on SIMPLE's memo layout](completed/mlxf_toy_layout.md), [report](completed/mlxf_toy_layout_report.md) | Reference and particle memo layout |
| [The toys catch up with SIMPLE](completed/mlxf_toy_catchup.md), [report](completed/mlxf_toy_catchup_report.md) | Insertion, accumulation, scoring, correlation and map conventions |
| [The toys after SIMPLE's PCG-only reconstruction, and the table fill as SIMPLE runs it](completed/mlxf_toy_fill_catchup.md), reports of [Part A](completed/mlxf_toy_fill_catchup_a_report.md) and [Parts B and C](completed/mlxf_toy_fill_catchup_report.md) | PCG reconstruction, table fill and shift searches |
| [The joint search of rotation and shift on the device: the last toy work](completed/mlxf_joint_search.md), [report](completed/mlxf_joint_search_report.md) | Device screening and refinement on the window and disk |
| [The device's Fourier-Bessel maps removed](completed/mlxf_map_device_removal.md), [report](completed/mlxf_map_device_removal_report.md) | Removal of the device Fourier-Bessel route and its benchmarks |
| [The toys against SIMPLE before rank 4: the last cross-check](completed/mlxf_toys_vs_simple_check.md) | Definition check and differences to consider during the port |

### Kernel studies and independent references

| Record | Scope |
| --- | --- |
| [Scientific examples](completed/mlxf_scientific_examples.md) | Initial scope of the three examples |
| [Scientific preparation](completed/mlxf_scientific_examples_preparation.md), [review](completed/mlxf_scientific_examples_review.md) | Design review and host-reference evidence |
| [Host oracles](completed/mlxf_oracles.md), [report](completed/mlxf_oracles_report.md) | DFT, projection and reconstruction |
| [Host oracles II](completed/mlxf_oracles2.md), [report](completed/mlxf_oracles2_report.md) | Polar objectives, shift map and pose objective |
| [Host oracles III](completed/mlxf_oracles3.md), [report](completed/mlxf_oracles3_report.md) | Gridding and associated controls |
| [Kernel families](completed/mlxf_kernel_families.md) | Polar matching, projection, insertion and reconstruction |
| [Fusing roadmap](completed/mlxf_fusing_note.md) | Original M5 profile of the Fourier-Bessel maps |
| [mlx3D lessons](completed/mlxf_mlx3d_lessons.md) | Proposals for the gather, binning and selection kernels |
| [The review against mlx3D, and kernel forms measured](completed/mlxf_kernel_forms.md), [report](completed/mlxf_kernel_forms_report.md) | Kernel variants and measurements against the original implementations |
| [K1, the fused tail](completed/mlxf_kernel_k1.md), [report](completed/mlxf_kernel_k1_report.md) | Polar scoring and posterior draw |
| [K2, the polar projection](completed/mlxf_kernel_k2.md), [report](completed/mlxf_kernel_k2_report.md) | Projection and preparation of device references |
| [K3: reference lists](completed/mlxf_kernel_k3.md), [report](completed/mlxf_kernel_k3_report.md) | List tiles, selection and pair-list kernel |
| [K4: shift lattice](completed/mlxf_kernel_k4.md), [report](completed/mlxf_kernel_k4_report.md) | Comparison of shift lattices and fused reductions |
| [K5: pose objective](completed/mlxf_kernel_k5.md), [report](completed/mlxf_kernel_k5_report.md) | Batched objective, fused kernel and lockstep solver |
| [K6: insertion](completed/mlxf_kernel_k6.md), [report](completed/mlxf_kernel_k6_report.md) | Deterministic pull and stencil preparation |
| [K7: cc and classic reductions](completed/mlxf_kernel_k7.md), [report](completed/mlxf_kernel_k7_report.md) | Correlation objective, peaks and greedy and stochastic strategies |
| [K8, the PCG solve](completed/mlxf_kernel_k8.md), [report](completed/mlxf_kernel_k8_report.md) | Reconstruction solver and comparisons with the host reference |
| [K9: the polar continuous solve](completed/mlxf_kernel_k9.md), reports of [Part A](completed/mlxf_kernel_k9a_report.md) and [Part B](completed/mlxf_kernel_k9b_report.md) | Host and device versions of the shift, joint and view solves |
| [K9 Part C: a tile for each solve and form](completed/mlxf_kernel_k9c.md), [report](completed/mlxf_kernel_k9c_report.md) | Tile sweeps and measurements of the two kernel forms |

### Reviews and preparation

| Record | Scope |
| --- | --- |
| [Code quality review](completed/mlxf_quality_review.md) | Initial audit against MLX and mlx-c at `c6ea867` |
| [Code quality follow-up](completed/mlxf_quality_review_followup.md) | Review of K1, K2, K8 and fixes at `0071f5a` |
| [Code quality review: hardening, toys and parity](completed/mlxf_quality_review_parity.md) | CPU-only configuration and ring collective checks at `b2c43a4` |
| [A newcomer's review](completed/mlxf_user_review.md) | Thirteen installed-package programs at `96c5c5c` |
| [Code quality review: numerical hardening, consumer tools and Linux port](completed/mlxf_quality_review_hardening.md) | Numerics, consumer tooling and Linux through `07b86bc` |
| [Roadmap review](completed/mlxf_roadmap_review.md) | Findings behind decisions 12 to 15 |
| [CI/setup/compiler/planner work](completed/mlxf_m1_codex.md) | Milestone build and test preparation |
| [Laptop preparation](completed/mlxf_m5_preparation.md), [report](completed/mlxf_m5_preparation_report.md) | Consumer packaging, host references and launch preparation |
| [M5 preparation follow-up](completed/mlxf_m5_preparation_followup.md) | Launch and comparator audit for the M5 run |
