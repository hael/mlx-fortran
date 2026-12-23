# mlx-fortran roadmap: what comes first, and which plan owns it

This note ranks work and records rulings. The [index](../README.md) lists all active plans and
completed reports. The owning plan gives the next action and the evidence for it.

## 1. Where we stand

Toy retirement reviewed against mlx-fortran `443c8c0` and SIMPLE `8a6c7d039`.

- **Library.** Rank 2w is the active dependency qualification. Decision 28 selects the managed
  MLX pair. Read the [upgrade plan](mlxf_mlx_0325_upgrade.md) for validation on each host.
  The [generated public API](../../../docs/reference/api_reference.md) counts Fortran names.
  The [parity ledger](../../../scripts/mlxc_parity.txt) classifies C functions, with none pending.
  These are different counts. Header coverage is in `build/gen/mlxc_coverage.txt` for the selected build.
- **SIMPLE.** Decisions 22 and 23 ended new toy development and released the integration hold.
  SIMPLE now owns its production GPU code, measurements and tests. See its
  [GPU porting guide](https://github.com/hael/SIMPLE-Cryo/blob/master/AI_notes/guides/how2port_to_gpu.md)
  and the [active projects](../completed/mlxf_toy_retirement.md#work-in-simple).
- **First release.** See the [0.1.0 release plan](mlxf_0.1.0_release.md) for checks and announcements.
  Only unresolved upstream issues belong in [Apple questions](apple_questions.md).

The original ranking was written at `3a13403` with SIMPLE at `d354efee2`. The
[review](../completed/mlxf_roadmap_review.md) led to decisions 12–15. Section 4 retains the
numbered decisions, including amendments. The prior detailed ranking and launch dependencies
are preserved in [section 3 of the roadmap at `6e1ed6b`](https://github.com/hael/mlx-fortran/blob/6e1ed6b09fae454635d4d1dd62a83e230a0a9585/AI_notes/notes/planned/mlxf_roadmap.md#3-the-ranking).

## 2. Rules the ranking follows

1. Keep the public library general. Its test programs use the same public module as consumers.
2. [SIMPLE owns the application workflows](../completed/mlxf_toy_retirement.md). Keep
   test utilities here when they exercise a binding contract independently.
3. Report timings for the code and hardware measured. The historical prototype measurements
   do not measure SIMPLE's current performance.
4. Use existing measurements unless an identified gap requires another run.
5. Keep work on the same files sequential so the maintainer can review each change.

## 3. The ranking

Rank numbers are stable references. Read the relevant plan before acting on a rank.

| Rank | Subject | Owning plan or result |
| --- | --- | --- |
| 2w | Managed dependency selection and qualification | [Upgrade](mlxf_mlx_0325_upgrade.md), decision 28. Selection `e4a4296`, pin `2401386` |
| 5c | Hardware validation and memory per part | [Blackwell](mlxf_cuda_blackwell.md), [CUDA cache](mlxf_kernel_disk_cache.md) and [third visit](../completed/mlxf_cuda_blackwell_report_3.md) |
| 2g | User safeguards | [Hardening](mlxf_user_hardening.md), original delivery `90f5932` |
| 2k | Retired under decision 29 | [Historical results](../completed/mlxf_hybrid_workflow_batch.md), Parts A and B in `719123c` and `4121792` |
| 4 | Integration in SIMPLE | SIMPLE's `AI_notes/notes/README.md` tracks its GPU work. [Last cross-check here](../completed/mlxf_toys_vs_simple_check.md), `c7f3058` |
| 4a | Ownership and transfers | [Crossings](mlxf_simple_crossings.md) |
| 4b | Search modes and where the toys stop | [Mode decisions](mlxf_modes_and_integration.md), delivered through 2l, 2m and 2u |

Earlier deliveries are indexed below. The reports retain the measurements, controls and limitations.

| Rank | Record | Delivery |
| --- | --- | --- |
| 0, 0b | [Milestone 1](../completed/mlxf_milestone1_report.md) and [toy architecture](../completed/mlxf_toy_architecture_report.md) | `09da56c`, `1e0ae97` |
| 1a, 1b, 3 | [mlx-c parity](../completed/mlxf_mlxc_parity_report.md) | `c129772`, `ad62c4b`, `b2c43a4` |
| 1c | [M5 preparation](../completed/mlxf_m5_preparation_followup.md) and [upstream follow-up](mlxf_user_hardening.md) | Decisions 3 and 4 |
| 2 | [Kernel families K1–K8](../completed/mlxf_kernel_families.md) | [Reports by kernel](../README.md#completed-work) |
| 2b, 2c | [Release hardening](../completed/mlxf_release_hardening_report.md) and [toy interfaces](../completed/mlxf_toy_seam_report.md) | `6f1af0d`, `b2c43a4` |
| 2d, 2e, 2f | [Refactoring](../completed/mlxf_refactor_report.md), [layout](../completed/mlxf_toy_layout_report.md), [kernel forms](../completed/mlxf_kernel_forms_report.md) | `6a1a03e`, `bb59c21`, `ae7d623` |
| 2h | [Linux CPU](../completed/mlxf_linux_report.md) | `07b86bc` |
| 2i, 2j | Workflows [A](../completed/mlxf_cpu_gpu_workflows_a_report.md) and [B](../completed/mlxf_cpu_gpu_workflows_b_report.md), [threaded insertion](../completed/mlxf_insert_host_slabs_report.md) | `247239c`, `3315e55`, `dff8010` |
| 2l, 2m | [2D sizes](../completed/mlxf_match2d_preset_report.md), K9 [A](../completed/mlxf_kernel_k9a_report.md), [B](../completed/mlxf_kernel_k9b_report.md), [C](../completed/mlxf_kernel_k9c_report.md) | `332c642`, `e75045a`, `33b0b37`, `f9843fb` |
| 2n | [Toy catch-up](../completed/mlxf_toy_catchup_report.md) | `c4b6c88` |
| 2o, 2p, 2q | [CPU safeguards](../completed/mlxf_safeguards_cpu_report.md), [user aids](../completed/mlxf_user_aids_report.md), [safeguards](../completed/mlxf_safeguards_report.md) | `f572bf2`, `811ab10`, `871e045` |
| 2r, 2s | [Joint search](../completed/mlxf_joint_search_report.md) and [removal of device maps](../completed/mlxf_map_device_removal_report.md) | `b449d00`, `46d2279` |
| 2t, 2v | [Parent build and source refresh](../completed/mlxf_fetched_build.md) | `b449d00`, `9e01126` |
| 2u | [Checked uploads](../completed/mlxf_checked_construction_report.md) | `7407805` |
| 5, 5a, 5b | [CUDA preparation and kernel sources](../completed/mlxf_cuda_report.md) | `b534f37`, `6102d7f` |

## 4. Decisions and rulings

1. (2026-11-24, Hans: "the ranking looks good to me") **The ranking of section 3 and the rules of section 2.**
2. (2026-11-24, Hans: "do it, yes to all four") **Milestone 1's hold**, as one interactive change before
   anything else.
   - Move `mlxf_milestone1.md` and `mlxf_m1_m5.md` to `completed/` and rewrite the links to them (the
     parity plan cites milestone 1).
   - Update the status line of the root `README.md`, which still says "milestone 1, early".
   - Remove the failed experiments from the test code. The report's section 6 names the files:
     - formulation C;
     - the real-weights contraction and the Hermitian direction transform of the maps;
     - the candidate-tile, order-tile and compact-radius options.
   - Fix the benchmark:
     - `suite=shiftmap` reads `nthr` or rejects it;
     - it prints `mlx_cache_memory` beside the peak;
     - `arg_int` initialises its status.
   - Done on 2026-11-24 (history entry of that day). Left open: a key that a suite does not read is still
     ignored, so a removed key such as `contraction=2` runs the control without a word. The refactoring of
     rank 0b rewrites the benchmark's driver and takes a per-suite key check with it.
3. (2026-11-24, Hans: yes) **Restate the M5 verdicts as capacity.** One paragraph in the milestone report and in the fusing note:
   the ratios are what the GPU adds to the cores, and SIMPLE runs as several parts sharing it.
   The measured numbers do not change. Wording refined after the review: the ratios compare standalone
   rates, which bound what the GPU could add to busy cores and do not measure it.
4. (2026-11-24, Hans: "nothing exists that need to be brought over. This is the machine we are working on
   now") **Parity continues on the M5 Ultra.** This replaces the M2 Ultra in the parity plan's decision 4
   (its decision 26). No output of parity Phases 2 or 3 exists elsewhere.
5. (2026-11-24, Hans: yes) **Parity's order after the Phase 3 hold.**
   - Order: the custom Metal kernel first; then the n-dimensional FFTs; then `gather_mm`, `block_masked_mm`
     and `segmented_mm`; then everything else, in the plan's order.
   - The ledger rule already allows this: a phase's lines may become public before the phase closes, and
     the count of pending lines only shrinks.
   - It is the parity plan's decision 27.
6. (2026-11-24, Hans: yes, amended) **Milestone 2 is the kernel families.**
   [`mlxf_scientific_examples.md`](../completed/mlxf_scientific_examples.md) is re-scoped by
   [`mlxf_kernel_families.md`](../completed/mlxf_kernel_families.md):
   - example 1 (polar matching and shift maps) grows into family A;
   - example 3 (Fourier projection and its adjoint) becomes families B and C, with its fixtures and oracle
     design kept;
   - example 2 splits: its PCG solve becomes family D, with its fixture and oracle design kept; its filter
     bank is deferred without a date, since the nonuniform filter is not a bottleneck;
   - the tutorials follow the kernels they describe.

   The amendments, in Hans's words:
   - "we should not forget about rec_backend=gridding, we already have GPU code in the library demonstrating
     acceleration of this step, so it would be an easy win" (family C);
   - "The PCG solve should definitely go on the GPU. It is made for it. If it can be made to run very fast,
     we might just use it all the time" (family D).
7. (2026-11-24, Hans: accept) **The order of the toy deliverables** K1 to K7 (design note, section 8). K8,
   the PCG solve, entered with decision 6's amendment; its slot is the design note's proposal and is open
   to a veto.
   - (2026-11-25, Hans: "Go", on the recommendation) **The first three run K1, K8, K2**, one at a time on the
     M5 Ultra: K8 is independent of the polar toy's files, and K2 shares nine files with K1. The plans are
     [`mlxf_kernel_k1.md`](../completed/mlxf_kernel_k1.md), [`mlxf_kernel_k8.md`](../completed/mlxf_kernel_k8.md) and
     [`mlxf_kernel_k2.md`](../completed/mlxf_kernel_k2.md).
8. (2026-11-24, Hans: yes) **What a toy must agree with:**
   - an independent host oracle in double precision, within tolerances frozen before the judged run;
   - repeatability on one GPU configuration, as a separate gate;
   - SIMPLE's CPU code is a comparator only through SIMPLE's own matched benchmarks.
9. (2026-11-24, Hans: yes) **The performance contract of a toy:**
   - timed alone, and as 3 and 6 simultaneous processes;
   - the resident memory of one process reported, since it multiplies by `nparts`;
   - a second code path kept only above a measured 30 % gain (the standing rule);
   - a graph form always kept as the reference beside a fused kernel.
10. (2026-11-24, Hans: yes) **Where planning lives.** This note is the entry point for priorities. Each ranked item keeps its own
    plan. `AI_notes/notes/README.md` stays the index of notes.

11. (2026-11-24, Hans: "make the toy code that is supposed to emulate SIMPLE look a whole lot more like it
    looks in SIMPLE so that we can begin to think about how this would be integrated on an architectural
    level as well. We should fit that refactoring into the plan and make it a policy for any new toy examples
    that come in") **Toys mirror SIMPLE's architecture.**
    - The policy is `AI_notes/policies/toy_example_policy.md`.
    - The refactoring of milestone 1's toy is rank 0b, with its own plan.
    - (2026-11-24, Hans: "Accept all three") The policy's section 7 stands: the module prefix `mlxf_toy_`,
      the arity exemption for mirrored procedures, and a driver per strategy under the strategy's name.

12. (2026-11-24, from the review; Hans: "Approve") **The dense-driver baseline in rank 0b.**
    - **Workload:** the M5 run's case `2500_4` (2,000 particles against 10,000 references, both halves), with
      the driver's host preparation and collection, at the canonical tile plan and full precision.
    - **Splits:** the particles divided among 1, 3 and 6 simultaneous processes. Each process holds all the
      references, as a SIMPLE part does.
    - **Recorded:** the time until the last process finishes; pairs per second in total and per process;
      each process's footprint and MLX peak; the machine's peak memory use. Run twice, before and after the
      refactoring.
    - **The refactoring's bound:** at no split may the refactored driver be slower than the original by more
      than twice the spread of the two before-runs (*measured* when taken), and its footprint may not grow.
    - **What reopens the question of one GPU-owning process,** fixed before the first run:
      - the total rate at 3 or 6 processes falls below 0.8 of one process's rate (*guessed*);
      - or the processes' summed footprint exceeds half the machine's memory (*guessed*: 51.5 GB of 103 GB).
    - Results are toy throughput, not SIMPLE speedup.
13. (2026-11-24, proposed from the review; **ruled B** on 2026-11-26 by decision 18: decision-level agreement
    accepted) **What K4's maps must agree with, decided before any timing.**
    - The reference-side variant is judged cell by cell against the Fourier-Bessel oracle, in any case.
    - The particle-side variant changes which cells exist, so a correct calculation can still change which
      candidates survive screening. It is admitted only with a decision-level test frozen before timing:
      the mode's displacement and the retention of candidates, on representative and near-tie fixtures,
      against a stated bound.
    - To rule: are SIMPLE's exact cells required (then the reference-side variant is the kernel), or is
      decision-level agreement accepted?
    - **Outcome (run `mlxf_kernel_k4`, 2026-11-27,
      [report](../completed/mlxf_kernel_k4_report.md)):** the particle-side variant failed the frozen test (its
      start shifts moved more often than a half-step control's plus one in 2 of 12 judged rows), so the plan went
      on as under exact cells; the reference-side variant reproduces the oracle's cells but reaches 0.18 of the
      Fourier-Bessel form's ceiling and was removed. The particle-side variant was the fast one (1.29 times the
      Fourier-Bessel graph). The fused map reductions gave 1.23, below 1.30, and were removed; the Fourier-Bessel
      maps with the graph reductions stay.
14. (2026-11-24, proposed from the review; stands as recommended since the maintainer's go of that day, open to
    the review) **K6's repeatability, and an early probe.**
    - Bitwise repeatability on one GPU configuration is a gate for the form that is kept (the family rule).
      Reproducing the CPU's summation order is a separate property and is not required unless ruled.
    - Right after K2, one protected update is tried on a collision-heavy fixture: numerator, density,
      repeatability and peak scratch memory. SIMPLE's offload insertion shows the opportunity; its
      shared-voxel updates are unprotected, so it does not show the speed of a correct scatter. The probe
      tests the premise of an easy win without moving K6 forward.
    - Recommended: yes.
    - Measured by K2's probe (2026-11-25): one thread per (pixel, plane) with atomic float32 additions inserts
      1,000 planes at n = 160 (2.84e8 deposits) in 0.037 s per batch of 500; plain additions lose 59 % to 98 % of
      the mass. Against the gridding oracle its error is 1.07e-4 of a voxel's terms, above the probe's cap 1e-5
      (outcome C by the letter), but the same deposits in double precision from float32 coordinates are 1.09e-4
      off: the coordinates set the floor, and the update itself varies by at most 2.4e-6 and is not bit-repeatable
      (B in character). **Ruled B** (Hans, 2026-11-25: "B for the probe, keep the defaults"): K6 needs a deterministic form, with the atomic kernel as
      its speed reference and its cap judged against a reference on the kernel's own float32 coordinates.
    - Outcome (run `mlxf_kernel_k6`, 2026-11-27): the deterministic form is a pull, one thread per voxel with its
      stencil from a pre-pass, repeatable over repeats, invocations, batch splits and tile shapes, and equal bit for
      bit to the host route's float32 sum in SIMPLE's order (the identity this decision did not require is
      reached); its insertion takes 0.026 s a batch of 500 at n = 160, 0.69 to 0.70 times the atomic kernel's
      seconds of the same session; `mlx_scatter_add` is repeatable on the CPU only
      ([report](../completed/mlxf_kernel_k6_report.md)).
15. (2026-11-24, proposed from the review; ruled 2026-11-25 with the K1 plan, Hans: "Go") **The 30 % rule's
    denominator.** K1's check found that the arithmetic below takes the barriered stages as additive; the
    driver's pass without barriers takes 1.13 s, so K1 judges on that pass's median and measures the ceiling
    first (its decisions 15, 18 and 19). A second code path
    is kept on the canonical driver's elapsed time at equal work and accuracy, with submission,
    synchronisation and collection included. A stage's own timing explains the result; it does not decide.
    - For K1: the tail took 0.90 of 1.93 s with a barrier after each stage. Taking those as additive, the
      tail must run about twice as fast for the whole score to gain 30 % (*derived*: 1.93 / (1.03 + 0.90/x)
      = 1.3 at x ≈ 2.0).
    - Recommended: yes.
    - Measured by K1 (2026-11-25): the compiled tail is about 0.65 s of the 1.13 s unbarriered pass (the
      ceiling 2.98 and 2.31 at the judged splits) and the fused tail takes the pass to 0.63 s. Summed
      per-process medians over-count when parts on the shared GPU drift apart; a rate of several parts is
      read on the time from go to the last exit. Per-part memory is reported, not judged: SIMPLE trades it
      against the number of parts (Hans, 2026-11-25).

16. (2026-11-26, Hans) **Integration is not next; three things come first.** "I do not agree that we will be ready
    for integration so soon." In his order: (1) refactoring (rank 2d): `mlxf_array` and `mlxf_ops` are very large
    and read as piled up, with interfaces set without a line between them; the `.inf` files lack `!@descr:`; the
    code-base map machinery of XEMA and SIMPLE is lifted over; `mlxf_linalg` is looked at against the aim of
    replacing BLAS; the test folder is divided into subfolders. (2) The toy tests catch up with SIMPLE's new
    memory layout of the polar Fourier transforms, so that tests and benchmarks run on the same layout (rank
    2e). (3) The developments are reviewed against mlx3D, with experiments on different ways of writing the
    kernels (rank 2f). The drafts of K3 to K7 wait behind these and are revised by them.

17. (2026-11-26, Hans requested the consolidation and prioritized plan; ordering below **recommended, not ruled**)
    **User-facing hardening has one owning plan:** [`mlxf_user_hardening.md`](mlxf_user_hardening.md).
    Its C1–C14 reconcile Claude's ten findings with Codex's integer-statistics, failed-save, numeric-range
    and empty-reduction findings, distinguishing MLX defects, gfortran limitations and library API choices.
    Recommend its baseline/guidance, integer-statistics/save fixes and explicit bounds/lifetime safeguards
    before another public release. Source work is serialized immediately before rank 2d if it is unstarted,
    otherwise remapped after it; this proposal does not silently override the already authorized rank-2d
    slot or reorder 2d→2e→2f. Reference generation and cost measurements consume their results. Upstream
    reports are prepared alongside local work; no submission or implementation launch is authorized by
    this planning request. The new API/semantic choices are recommendations in the owning plan.
    - Placed 2026-11-26 at Hans's request ("put this in the appropriate place in the dev plan"): **rank 2g,
      the run after rank 2f**, the whole plan as one run. Rank 2d was delivered first, so the plan's file table
      was remapped to the delivered owners (`src/test/framework/`, `mlxf_calls`, the eight `mlxf_ops_*`
      modules), as its decision 2 asks. Why after 2f: decision 16's order stands, and 2e and 2f touch only
      `src/test/` while this plan changes `src/core/`, so nothing of it is undone by them. Why before K3 to K7:
      Phases 1 and 2 are silent wrong results and lost checkpoints, which come before new kernels. Rank 4
      waits for Phases 0 to 2 (the plan's own recommendation); Phase 6's second-architecture
      check may stay open without holding K3. Alternative: run it between 2e and 2f, which puts the P1 fixes a
      run earlier at the cost of decision 16's order. Its API choices (the plan's decisions 3 to 9) were ruled as
      recommended by Hans the same day.
    - Closed 2026-11-27 at Hans's request: Phase 6's second-architecture condition now has M5 and M2
      evidence, including RoPE and installed consumers. RB1 (empty host-array constructors at the
      compiler/transfer boundary) was closed the same day under Hans's ruling (a): `mlx_from` refuses an array
      of unknown size. RB2 (a clean tagged release gate) is withdrawn: when to tag a release is the maintainer's decision, outside the plans (hans, 2026-11-27).
      No upstream submission was made.

18. (2026-11-26, Hans: "Rule as recommended") **The K3 to K7 plans, as revised after ranks 2d to 2f.** Every
    decision of section 3 of each plan stands as recommended, the K7 plan's reserved decision 11 (a keyed hill-climb
    order, which changes SIMPLE's random stream at integration) and its new decision 27 (K1's tail judged inside K7)
    included. The runs go K4, K3, K5, K6, K7, one at a time on the M5 Ultra, after rank 2g's result is committed;
    each from the commit holding the previous run's verified result.
    - Outcome of decision 27 (run `mlxf_kernel_k7`, 2026-11-28): K1's draw a SIMD group per pair (T1) was not built;
      its ceiling on the dense canonical driver, the fused tail replaced by a null one, is 1.31 at one process of
      `2500_4` but 1.27 at three parts of `2500_4` (and 1.27 at one process of `2500_1`), below the 1.30 it needed at
      every judged split. K1's kept tail and the dense digests are unchanged. K7's fused pair stage (ceiling at most
      1.28) and fused reduction (1.01) were not built either; its graph forms are kept
      ([report](../completed/mlxf_kernel_k7_report.md)).

19. (2026-11-26, Hans) **Linux and CUDA come off the not-planned list.** "Yes, Linux and CUDA should come off the
    not-planned list, I have three machines at work with Blackwell GPUs but no one right here now. Any prep work we
    can do on dell2 would be useful, however." Rank 2h is the CPU-only Linux build on dell2, beside the K runs;
    rank 5 is CUDA, planned from rank 2h's inventory when a Blackwell machine is reachable. The graph forms the
    toys keep (decision 15) are the portable path; each kept fused Metal kernel needs a CUDA twin or falls back.
    - **The design stays MLX-centric** (Hans, the same day: "We want an MLX-centric design, however, with minimal
      code changes to transfer to NVIDIA chips. I understand the metal kernels will have to be replaced, but we
      should try and stay as close to the MLX philosophy as possible"). In practice: MLX operations and `fast`
      functions first, a custom kernel only where the 30 % rule keeps it; a kept kernel is MLX's custom-kernel
      mechanism (source text plus a launch spec, inputs and outputs MLX arrays), never a hand-written host path
      around it; its source, its spec and its graph form sit together so that the CUDA step adds a CUDA source
      and spec beside the Metal one and changes nothing else; no toy or library code branches on the platform
      outside the kernel's source and the device checks of the tests. Each K run reports what its kept kernels
      would need for a CUDA twin.

20. (2026-11-27, Hans: "1. PCIe. 2. no. 3. Both, but Mac has priority") **SIMPLE's platforms, and what that means
    for ranks 4 and 5.** The Blackwell machines at work are PCIe cards in x86 hosts; none can be reached from here;
    SIMPLE will run on both platforms, the Mac first. Hence (recommended, not ruled):
    - **Rank 4 is designed and measured on the Mac** and does not wait for rank 5. Two rules keep the NVIDIA
      platform open: the references a part needs stay on the GPU across the calls of an iteration, and each call
      does a large piece of work; and the integration plan measures, on the Mac, the bytes that cross the seam
      between SIMPLE and the library per part per iteration. Over PCIe those bytes are the cost, so rank 5's
      measured seconds per byte predict the NVIDIA price before integration is ported. One GPU state per part
      process, as all the Mac work assumes; a shared GPU server is a question for discrete cards, answered by rank
      5's parts measurement if at all.
    - **Rank 5 in three runs** ([`mlxf_cuda.md`](../completed/mlxf_cuda.md), ruled by Hans the same day: option A for the
      kernel type, the toolkit chosen at work by the plan's rule, every other decision as recommended): what needs no GPU is done on dell2 first (the
      CUDA build, the backend query, a fourth test session, one kernel type, the memory guard, a session script),
      the kernels' CUDA sources after K7, and the session at work is bring-up and measurement, with Claude Code on
      that machine since nothing there is reachable from here.
    - dell2 holds a compile-only CUDA setup (Hans, 2026-11-27): CUDA 12.9 in `/opt/cuda-12.9` (the runfile's
      components; its installer needs `libxml2.so.2`, absent on Ubuntu 26.04), cuDNN 9.28 in
      `/opt/cudnn-9-cuda12`, `gcc-14`, and six declarations of `crt/math_functions.h` given `noexcept (true)` for
      glibc 2.43.
21. (2026-12-05, Hans: "Reopen, draft plan") **K4's particle-side lattice is reopened, with its test drawn
    again.** From the read of the second Blackwell visit: with the shift map on, SIMPLE's matching is a joint
    search of rotation and shift (the screen of maps, then the searches in their cells), and the GPU mode that
    fills the rows alone gains 2 % on the pass (Hans: "unless we do that on the GPU we will not be able to port
    the matching at all").
    - Decision 13's ruling stands: decision-level agreement is accepted for the particle-side form.
    - What that agreement means is set anew by the owning plan,
      [`mlxf_joint_search.md`](../completed/mlxf_joint_search.md)
      (its decisions 4 to 6): the cells against SIMPLE's maps where the two lattices coincide, and the
      decisions after the refinement against SIMPLE's maps on the same particles, worse against better. K4's
      test (start shifts in rows of 32 pairs, the control plus one pair) and its outcome stay on record.
22. (2026-12-05, Hans) **The toys and oracles stop; the joint search is the exception; then integration.** "I
    think we should stop with toys and oracles. Once we get this dev sorted it will be integrations time and we
    will move into SIMPLE for development of GPU code." And: "We need to fix the joint search, though. We cannot
    move forward without it."
    - Rank 2r is the last toy work: the screen and the searches on the device, in the existing polar toy, with
      the yardsticks that exist. A first draft with new oracle entries, a paired set in double precision and a
      host twin was withdrawn the same day.
    - Rank 2r's plan was ruled the same day ("Go as recommended": its 20 decisions as written) and launched
      as run `mlxf_joint_search` on the M5. That ruling is on the plan's decisions; the last bullet below
      stays unruled.
    - The run ended on 2026-12-06 with both forms kept (the screen on both grids, the searches on the window)
      and was rebuilt at the read. Hans's read of its report is the read the next bullets name; the plan's
      decision 19 and what integration builds first are his.
    - No new toy, oracle, fixture module or host twin of a device form is planned after it (section 5).
    - Rank 4 follows rank 2r's read. GPU code is then developed in SIMPLE: the CPU form of a new device form
      and its read on real data are written there. The hold of 2026-11-28 on rank 4 ends with that read.
    - Recommended, not ruled: the open items of ranks 2k (Part C's bars) and 5c (the visit report's ten) are
      closed or handed to rank 4 at the same read, so that nothing of the toys is left in flight.
23. (2026-12-06, Hans, at the read of rank 2r; seven rulings sent from the walk-through's menus, each as
    recommended) **The read of the joint search.**
    - The toy workflow's GPU mode keeps its default and the chain keeps refusing the device forms ("Keep
      today's default", "Leave the chain as it is": the first two questions of the plan's decision 19).
    - `refine=map_device` is removed with its tests ("Remove it now": the third question), in a run of its own
      (rank 2s, [`mlxf_map_device_removal.md`](../completed/mlxf_map_device_removal.md), drafted the same day;
      done, `46d2279`).
    - Integration builds the screen first and the patch after the screen's read on real data ("The screen
      first, the patch after its read").
    - The device route uses the rows' widths, and integration counts on real data the particles whose choice
      of disk or window differs ("Use the rows' widths and count the flips").
    - The plan for SIMPLE's CPU path measures in SIMPLE and builds only what clears 1.30 there ("Measure in
      SIMPLE, build what clears 1.30"); it is drafted from the M5 session as one new untracked file in SIMPLE
      ("This session, as one new untracked file in SIMPLE"). It is the lift of crossings 16 and 17.
      Drafted the same day: `doc/implementation_notes/planned/polar_shift_rows_and_patch.md` in SIMPLE, at
      `3a4dbfd95`, for his commit and read there.
    - With this read the hold of 2026-11-28 on rank 4 ends (decision 22). Before rank 4's plan is written, how
      SIMPLE's build takes the library is decided (Hans, the same day: "Before we make a SIMPLE integration
      plan we need to decide on how the mlx-fortran library is going to be integrated", "BLAS integration is
      possibly the most relevant one to look at").
    - Decision 22's last bullet (ranks 2k and 5c) stays unruled.
24. (2026-12-06, Hans, asked which way SIMPLE's build takes the library, after the three ways were laid out:
    "The OpenBLAS way") **SIMPLE's build fetches and builds the library itself.** As SIMPLE does OpenBLAS, and
    gtk-fortran behind `USE_GTK`: a pinned release of mlx-fortran with its SHA-256, fetched once, built with
    SIMPLE's own compilers by `ExternalProject_Add` into SIMPLE's `.deps/`, reused by clean builds and linked by
    full path with its module directory, behind an option of SIMPLE's build. Nobody names mlx-c or a path. Not
    taken: `add_subdirectory` of a vendored copy (the two projects share option names and CMake module file
    names, and SIMPLE vendors nothing) and `find_package` of a library installed by hand.
    - What the library needs for it is rank 2t ([`mlxf_fetched_build.md`](../completed/mlxf_fetched_build.md)): a
      dependency root the parent sets, an install that says where its mlx-c is, and a gate check that builds
      the library the way SIMPLE will. A tagged release with its SHA-256 is the maintainer's. Delivered the
      same day, with two findings that bear on this decision's wording and await his read there: the parent
      builds the library at its configure and finds the installed package, not by `ExternalProject_Add` with
      a full-path link, because what a program links (the mlx-c the search took, and a CUDA MLX's needs) is not
      known before the library is configured, and it costs about ten seconds (its decision 4); and the library
      takes Homebrew's mlx-c before it builds its own, since an own Metal build needs Xcode's Metal toolchain,
      which the M5 does not have (its decision 5, reserved).
    - Standing as recommended, open to his review, for SIMPLE's plan to take up: the option is `USE_MLX`, OFF
      by default, with no detection; every `compile_*.sh` takes a flag for it; master pins a release, and a
      cache variable names a local checkout while the integration is in flight; `libmlx`'s own BLAS
      (Accelerate on a Mac, a system BLAS on Linux) is an exception SIMPLE's BLAS policy must state, with a
      check that SIMPLE's calls still reach its bundled OpenBLAS; the shared `libmlxc` and `libmlx` need a run
      path from SIMPLE's executables.
    - The installed package and `add_subdirectory` stay supported for other consumers.
25. (2026-12-06, Hans, asked whether rank 4's plan should be written now as a new untracked file in SIMPLE: "Yes,
    write it") **Rank 4's plan is drafted, for the first class.**
    `doc/implementation_notes/planned/mlx_backend_polar_matching.md` in SIMPLE, at `3a4dbfd95`, one new untracked
    file and nothing else touched there, for his commit and read. It puts the library into SIMPLE's build behind
    `USE_MLX` (decision 24's standing points are its decisions 9 to 14), gives `polarft_calc` a device state, and
    runs the dense rows and the screen as rows of the map path's fill on the GPU behind a run-time key that is off
    by default; the patch on the window is its last phase, held for his read of the screen on real data
    (decision 23). Bgal and streptavidin on the M5, ten seeds a route, are its real-data read.
    - Reserved for him in that plan (ruled the same day, decision 26): how the library is built by SIMPLE (the fetched build's decision 4) and which
      mlx-c it takes (its decision 5); the run-time key (`mlx=yes|no`, default `no`, recommended); what a part
      does when the GPU cannot be used; a platform CTest entry; whether master takes the code before release 4.
    - Its run is on the M5 and waits for two things: ranks 2r and 2t committed here (the plan pins that commit,
      and later a release), and SIMPLE's `polar_shift_rows_and_patch.md` committed or dropped, because both edit
      the calculator's files. Its build phase may run beside that plan.
    - What the first read of SIMPLE's call chain found, which the toys did not model: a part is a new process
      each iteration, so a device state lives one iteration and every part pays MLX's start-up, the kernels'
      compilation and the reference tiles each iteration; the plan measures that cost before anything else on
      the device. And a batch holds at most 50 particles a thread, so the batches' boundaries depend on the team:
      a row whose last bits depended on its tile would break SIMPLE's thread identity, which the plan gates.
    - **C7's plan was due** (the modes note's decision 10) and is drafted the same day: rank 2u,
      [`mlxf_checked_construction.md`](../completed/mlxf_checked_construction.md). It adds a checked form only for a call
      of the seam that a measurement shows stopping while the graph is built for a reason a correct program
      cannot rule out (memory, the device, a kernel), which is expected to be the uploads; it runs on the M5
      after rank 2s.
26. (2026-12-06, Hans, walked through the reserved decisions of rank 4's plan by menus) **How SIMPLE takes and
    runs the library.**
    - "As a package is fine. The important thing is not to pin it to any particular commit because there will be
      a lot of back-and-forth development between mlxf and SIMPLE", then "Follow main, local override":
      SIMPLE's configure builds the library and finds its package (the fetched build's decision 4, ruled). No
      commit or release is pinned while the two are developed together: SIMPLE's build clones this repository and
      follows `main`, a flag names a local checkout that is built as it is, and each `make` refreshes the
      library. This sets aside decision 24's "pinned release with its SHA-256" for that time; builds and BENCH
      records name the commit instead.
    - "The build's own only", and then, with what that asks for laid out (a new mode of the library, Xcode's
      Metal toolchain on every Mac that builds, every number so far measured on Homebrew's), "I guess homebrew
      is fine, let's go with that": SIMPLE links the mlx-c the library's search takes, Homebrew's on a Mac that
      has it (the fetched build's decision 5, ruled as recommended). The mode that builds its own MLX only (its
      decision 6) stays unbuilt. Decision 28 supersedes this bullet for rank 2w.
    - What the first bullet asks of the library is rank 2v.
    - "Ultimately we would like one build to support both the MLX and the standard CPU path in order to be able
      to run SIMPLE from one binary on heterogeneous architectures", then "Strict yes, plus auto": the key is
      `mlx=no|yes|auto`, default `no`. `yes`: a part gets its GPU or stops with the library's message. `auto`:
      a part takes the MLX route where its node has a usable GPU and the CPU route elsewhere, and says which.
      A part whose GPU is there but cannot be used falls back under `auto` once rank 2u exists.
    - A platform CTest entry `mlx` in SIMPLE, registered only with `USE_MLX=ON`; master takes the plan's code
      phase by phase after each read, before release 4 ("Phase by phase, after each read").
    - What it means for this repository beyond ranks 2u and 2v: a program linked with the library must start
      and run without a GPU. On a Mac it does. On Linux with a CUDA MLX and no NVIDIA driver on the node it is
      not known: on the work site's list, and a plan of its own if it does not.
27. (2026-12-06, the session; Hans: "commit the mlx-fortran batch") **The batch committed, and rank 2v done in
    the session.**
    - Ranks 2r and 2t, the notes of the day and C7's plan are one commit, `b449d00` (61 paths, not pushed: its
      hash changes if a pull rebases it).
    - Rank 2v followed at once, as rank 2t was done: in the session, on the M5, with its decisions (9 to 13 of
      [`mlxf_fetched_build.md`](../completed/mlxf_fetched_build.md)) standing as recommended and open to the
      review. The library reads its source's commit at every build and ends `mlxf_build_description()` with
      it; the package carries it; the fetched check's parent takes a source directory and refreshes at every
      build.
    - The check's new case found three defects, fixed in the same change: a CMake warning of the change
      itself, `ranlib` dating the installed archive anew at every install on macOS (every program of a parent
      linked again at every refresh), and the linker's warning about the library's C object where Apple's
      clang is the parent's C compiler (there since rank 2t, in a log the check did not read). The check now
      refuses a warning.
    - No public name was added.

28. (2026-12-20, Hans) **Choose the MLX pair independently of Homebrew.** Development, benchmarks
    and SIMPLE production builds use the project's pinned MLX and mlx-c by default. External users
    can select a compatible Homebrew installation. Keep the Homebrew compatibility job separate from
    qualification of the pin. This replaces decision 26's Homebrew preference. SIMPLE still follows
    mlx-fortran `main` or a local checkout. [Rank 2w](mlxf_mlx_0325_upgrade.md) owns the change, including
    verification with SIMPLE's build. Land selection separately on MLX 0.32.4, then qualify the
    upgrade. Deferred on 2026-12-20 pending CUDA need, reopened on 2026-12-21 as SIMPLE now
    uses Pixi and requests the managed pair on both platforms (`MLXF_OWN_MLX`, mlx-fortran
    `59ec9cf`, SIMPLE `286b15777`). Phase 1 applies that default to standalone builds.
    The plan tracks relocation and CI coverage of the pinned Metal pair.

29. (2026-12-22, maintainer) **Retire the SIMPLE toys.** This supersedes the earlier
    retention of the replicas, their dedicated gates and further benchmark work here.
    The [retirement record](../completed/mlxf_toy_retirement.md) identifies the archived
    source, surviving checks and owners of the production implementations.

## 5. Not planned

- New toys, oracles, fixture modules and host twins of device forms, after rank 2r (decision 22).
- The nonuniform filter and the volume assembly on the GPU.
- More graph-level work on the Fourier-Bessel maps themselves. Family A replaced their formulation in neither
  of K4's lattices (run `mlxf_kernel_k4`: the particle-side one failed the decision-level test, the
  reference-side one its ceiling), nor did fused reductions (1.23). The particle-side lattice and its test left
  this list on 2026-12-05 (decision 21, rank 2r); the reference-side lattice and the fused reductions stay here.
- The accelerated mode (TF32, NAX).
- New profiling runs of SIMPLE.
- Process and GPU sharing strategies for SIMPLE. Its whole-run work owns that question.
- Compilers other than gfortran (the parity plan's section 4 stands for them). Linux and CUDA left this list on
  2026-11-26 (decision 19).

## 6. Keeping this note current

Give new work a rank and an owner. Record each ruling in section 4 and apply it in the
owning plan. Keep progress and outstanding checks there. When work closes, link the report
and commit here and check the next item's dependencies.
