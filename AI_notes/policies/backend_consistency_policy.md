# Backend Consistency Policy

Mac and NVIDIA use one MLX-based implementation strategy. Work motivated by either platform improves the
common implementation; NVIDIA-specific optimization is not a separate pipeline or algorithm development
track. Metal and CUDA kernels implement the same operations through MLX's custom-kernel interface.

This policy records Hans's direction of 2026-11-30 and makes the roadmap's MLX-centric decision 19 explicit.
It applies to the library, its tests and benchmarks alongside the
[binding contract](../../docs/reference/binding_contract.md) and [test requirements](test_environment_policy.md).
[SIMPLE](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/policies/mlx_backend_policy.md) owns application integration.

## 1. What stays shared

The two GPU backends share:

- the algorithm, objective, stopping rules and meaning of each result;
- the precision strategy, including which quantities use float32 and which finish in double on the host;
- public interfaces, array layouts at kernel boundaries, ownership, lifetimes and cache invalidation;
- graph construction, batching policy, host scheduling and the sequence of workflow stages;
- the policy for data residency, evaluation, synchronization and host/device transfers;
- the correctness contract, reference definitions and failure behavior.

An implementation change outside the kernels is made in the common path and checked on both platforms.
A CUDA benchmark does not authorize a separate NVIDIA graph, host algorithm, cache lifecycle or scheduler.
The same rule applies to a proposed Mac-only implementation fork. The existing 30 % performance rule for
keeping an alternative kernel form does not override this policy.

MLX remains the execution layer. Do not bypass it with a separate CUDA host pipeline or a second interface
to vendor compute libraries. MLX's own backend implementation is outside this repository's ownership.

## 2. What may differ

- **Kernel implementation.** Metal and CUDA source, threadgroup/block geometry, SIMD/warp primitives,
  local memory and internal reduction trees may differ. They preserve the shared operation, boundary layout
  and precision contract and must pass the applicable accuracy and repeatability checks.
- **Platform plumbing.** Dependency discovery, compilation, device discovery, launch-limit queries and
  required runtime setup may differ where the platform requires it. Keep those differences at their owners;
  they do not select a different scientific workflow.
- **Resource values.** Device memory and launch limits are inputs to common policies. A different batch
  capacity or kernel launch size may follow from those inputs without introducing a platform-specific
  algorithm or scheduling policy. Performance tuning of a kernel's launch stays with that kernel.
- **Availability.** A refused or unavailable custom kernel may use its existing graph fallback under the
  common selection policy. Reports identify the form actually executed and any fallback.

PCIe transfer costs and unified memory can produce different timings. Measurements of those costs may
motivate a shared residency or batching improvement; they do not justify a separate NVIDIA workflow.

## 3. Numerical consistency

Consistency means the same scientific contract and precision strategy. It does not require bit-identical
floating-point results between Metal and CUDA: their reductions, transforms and instructions may round
differently. Existing exact-identity requirements still apply wherever the operation promises them.

Use the existing independent references, accuracy ceilings and repeatability requirements on each backend.
This policy grants no permission to relax tolerances, remove checks, hide a fallback or enable reduced
precision to obtain a speed gain. Existing, explicitly ruled device-specific calibrations and upstream
expected failures remain governed by the test policy and their owning decisions; they do not authorize
divergent algorithms. A newly failing check is investigated and reported under those rules.

## 4. How changes are evaluated

For a change to the shared implementation, its plan or report states the common behavior being changed,
any kernel or platform-plumbing differences, and the affected checks on both backends. Validate the touched
operations and workflow behavior on Metal and CUDA, with the existing build and test requirements. A build
without a GPU proves compilation only; an unrun device check remains explicitly pending.

Measure performance on both platforms when judging an optimization, with the workload, settings, executed
form and spread recorded. A gain on one platform does not establish a gain on the other. Report any tradeoff
and judge it under the owning plan's existing criteria; do not resolve it by silently keeping different
high-level implementations. Timings retain their existing non-gating status except for an explicitly ruled
kernel-selection or optimization criterion.

The shared implementation boundary is a design-review requirement. Static checks and tests support that
review; passing them alone does not establish that two implementation strategies are consistent.

## 5. Examples

| Proposed change | Application of this policy |
| --- | --- |
| Keep references resident to reduce PCIe transfers | Use the same ownership and residency lifecycle on Mac and NVIDIA. |
| Fuse a gather or reduction | Keep the common operation and boundary layout, with Metal and CUDA implementations and the existing graph fallback. |
| Fit work into a smaller device memory budget | Derive capacity through the common resource policy. |
| Reorder the stages or change the precision to improve NVIDIA throughput | Evaluate it as a common change on both backends; do not add an NVIDIA-only route. |

The decision's origin is recorded in [the architecture register](../specification/architecture_principles.md) and
[the November history](../history/2026-11.md). Plans reference this policy rather than restating a separate
backend-consistency contract.
