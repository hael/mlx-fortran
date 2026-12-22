# mlx-fortran roadmap: what comes first, and which plan owns it

Status, 2026-11-24: ruled. Hans ruled decisions 1 to 10 on 2026-11-24, decision 6 as amended (the PCG solve
is in; gridding insertion is an easy win), and added decision 11 the same day (toys mirror SIMPLE's
architecture; rank 0b). Rank 0 is carried out in the same change. An advisory review of the same day
([`mlxf_roadmap_review.md`](../completed/mlxf_roadmap_review.md)) is taken up in decisions 12 to 15. Hans approved
decision 12 that day; decisions 13 to 15 await ruling. Written at `3a13403`,
with SIMPLE read at `d354efee2`. This is not an implementation plan: it ranks the work, names the
plan that owns each item, and lists the rulings each one needs. An item becomes work only through its own
plan, written to `AI_notes/guides/how2write_agent_plans.md`.

## 1. Where we stand

- **The library.**
  - The generated layer covers the 680 names of mlx-c 0.8.0's headers: 673 interfaces and 7 names skipped with
    a reason (*exact*, `build/gen/mlxc_coverage.txt` and the generator's count). Name coverage, not ABI
    verification.
  - The Fortran layer offers 324 public names (*exact*, `scripts/list_public_api.py`, 2026-12-07, with
    `mlx_from_checked` of rank 2u; 323 at `f3e3795`; 315 on 2026-11-26).
  - The parity ledger (`scripts/mlxc_parity.txt`) counts 402 mlx-c functions public, 101 plumbing, 101
    internal, 76 excluded and **none pending** (*exact*, 2026-12-07; 399, 90, 101 and 90 on 2026-11-26, after
    run `mlxf_parity_rest`; it stood at 125 public and 274 pending when this roadmap was written).
- **Milestone 1 is delivered and closed** (`completed/mlxf_milestone1_report.md`, run `mlxf_m1_m5`).
  On the M5 Ultra, against SIMPLE `0a8b0903e` on 30 threads (*measured*):
  - dense polar scoring runs at 4.69 times SIMPLE's rate;
  - the Fourier-Bessel shift maps, built from graph operations, run at 0.971 (screen) and 0.683 (window);
  - none of the graph alternatives for the maps earned its place;
  - the accelerated mode (TF32, NAX) fails the accuracy bounds and gains 0.3 to 3.5 %.
- **How those numbers are to be read.** SIMPLE never runs as one 30-thread process against the GPU. It runs
  as several part processes at once (`nparts` × `nthr`: 3 × 10 or 6 × 5 on 30 cores), and every part would
  use the GPU at the same time. The ratios above compare standalone rates: the GPU alone against 30 threads
  alone. They bound what the GPU could add to busy cores; they do not measure it. Two measured facts point
  at the gap: under a concurrent 30-thread memory-streaming load the GPU path slowed by 18 %, and one
  benchmark process had a footprint of 21 to 23 GB, which six parts would multiply.
- **SIMPLE's bottlenecks** (Hans, 2026-11-24):
  1. the probabilistic search;
  2. reconstruction.

  Further:
  - the reprojection model is a good GPU target;
  - continuous refinement is dominated by reprojection on the fly;
  - the insertion of `rec_backend=gridding` is an easy win, since SIMPLE already holds GPU code that
    demonstrates its acceleration;
  - the PCG solve is made for a GPU, and if it runs fast enough SIMPLE might use it all the time;
  - the nonuniform filter and the volume assembly are not bottlenecks.
- **The design that follows from it: four GPU kernel families.** They are polar matching, the gather from
  the 3D Fourier volume, the scatter into it, and the PCG solve.
  [`mlxf_kernel_families.md`](../completed/mlxf_kernel_families.md) is their design note.
- **Since milestone 1** (the state on 2026-12-07; each item has its row in section 3):
  - the toy kernels K1 to K9 are delivered with their verdicts, and the workflows set each toy's CPU route
    beside the GPU at SIMPLE's `nparts` × `nthr` (ranks 2 and 2i to 2m);
  - the joint search of rotation and shift runs on the device (rank 2r) and the device's Fourier-Bessel maps
    are removed (rank 2s). It was the last toy work: no toy or oracle is added (decision 22);
  - the library builds on Linux on the CPU device and with MLX's CUDA backend, and has run on a Blackwell
    card in three visits (ranks 2h and 5), the third on 2026-12-07: the rows bit for bit on CUDA, 2 or 3 parts a
    48 GB card under the rows' forms, so memory per part is a design input (Hans);
  - SIMPLE's build takes the library as a package it builds itself, following `main` (decisions 24 and 26,
    ranks 2t and 2v);
  - construction errors that a correct program can meet are statuses for the first seam (rank 2u, delivered
    and committed on 2026-12-07);
  - next: rank 4 (SIMPLE's integration, in SIMPLE). SIMPLE's CPU screen is rows since its `de5630b5b`; rank 4's
    plan there was updated on 2026-12-07 for it, for C7 and for memory per part, and awaits Hans's read.

## 2. Rules the ranking follows

1. **The library comes first.** A toy kernel is written against the public `mlxf` module, as a user writes.
   A kernel that needs a missing wrapper waits for the wrapper; no kernel gets a private binding.
2. **Toys before SIMPLE.** mlx-fortran holds only toy examples for development: test-only code in
   `src/test/`. No SIMPLE source changes until a family's toy has passed its correctness gates and its
   performance contract on the M5.
   - **A toy looks like SIMPLE** (decision 11; `AI_notes/policies/toy_example_policy.md`): SIMPLE's classes,
     method names, data conventions and layering, so that integration can be designed on it.
   - The library is the opposite: no SIMPLE type, constant or naming enters it.
3. **Judge the GPU as SIMPLE runs.** Each toy is timed alone and as 3 and 6 simultaneous processes. Results
   are reported as capacity added, never as GPU against all cores.
4. **No new measurement of SIMPLE without a gap.** SIMPLE's costs come from the maintainer's benchmark
   records of the latest code. A new workload, when one is needed, is simulated by SIMPLE's own programs.
5. **One item at a time per set of files.** The maintainer reviews and commits between items.

## 3. The ranking

| Rank | Item | Owning plan | Depends on | Done when |
| --- | --- | --- | --- | --- |
| 0 | **Close milestone 1's hold** (done 2026-11-24; committed in `09da56c`) | [`mlxf_milestone1.md`](../completed/mlxf_milestone1.md), section 9, and its report, section 6 | decision 2 | both plans in `completed/`; the failed experiments gone; the benchmark's arguments fixed; `README.md` status current; gates pass |
| 0b | **Refactor milestone 1's toy to SIMPLE's architecture**, with the dense-driver baseline before and after (see below) (delivered 2026-11-24 by run `mlxf_toy_arch`: [report](../completed/mlxf_toy_architecture_report.md); committed in `1e0ae97`) | [`mlxf_toy_architecture.md`](../completed/mlxf_toy_architecture.md) | rank 0 committed; decisions 11 and 12 | the polar toy is a miniature `polarft_calc` with its driver; the mirror ledger and rule `mirror` exist; the kernel suites keep their counts; both builds are free of warnings |
| 1a | **Parity Phases 2 and 3**, then the API hold (delivered 2026-11-24 by run `mlxf_parity`; the hold released by Hans the same day) | [`mlxf_mlxc_parity.md`](../completed/mlxf_mlxc_parity.md) | rank 0 (its base), decision 4 | no `pending 2` or `pending 3` line; the maintainer has read the API |
| 1b | **The wrappers the kernels need, ahead of their turn** (see below) | the parity plan, its decisions 27 and 28 (Phase 10; run `mlxf_parity_wrappers`; the hold is released, so it starts when rank 0b's result lands) | rank 1a, decision 5 | the named ledger lines are public and their area tests pass on both devices |
| 1c | **Housekeeping** (see below) | this note, then the notes it names | rank 0 | each sub-item closed or handed to a plan |
| 2 | **The toy kernels**, deliverables K1 to K8 | [`mlxf_kernel_families.md`](../completed/mlxf_kernel_families.md), then one plan per deliverable or family: [K1](../completed/mlxf_kernel_k1.md), [K2](../completed/mlxf_kernel_k2.md) and [K8](../completed/mlxf_kernel_k8.md) are planned and ruled (2026-11-25); K1 is delivered and kept ([report](../completed/mlxf_kernel_k1_report.md)); K2 is delivered, its fused gather and device route kept ([report](../completed/mlxf_kernel_k2_report.md)); K8 is delivered in its graph form under rulings R1 and R2 ([report](../completed/mlxf_kernel_k8_report.md)); K4 is delivered with nothing kept ([report](../completed/mlxf_kernel_k4_report.md)); [K3](../completed/mlxf_kernel_k3.md) is delivered (2026-11-27), its list route kept for cones and the `state` fill and its pair-list kernel kept for cones ([report](../completed/mlxf_kernel_k3_report.md)); [K5](../completed/mlxf_kernel_k5.md) is delivered (2026-11-27, rulings R1 to R4), its fused pose kernel kept beside the graph default (6.5 times at one process, 9 at three; [report](../completed/mlxf_kernel_k5_report.md)); [K6](../completed/mlxf_kernel_k6.md) is delivered (2026-11-27, rulings R1 to R6), its pull with a stencil pre-pass kept as the deterministic GPU form (the insertion 0.7 times the atomic kernel, the host route's bits reproduced; [report](../completed/mlxf_kernel_k6_report.md)); [K7](../completed/mlxf_kernel_k7.md) is delivered (2026-11-28), the cc objective and SIMPLE's classic strategies on the host and the device in graph form, no fused form built by its ceiling, K1's tail unchanged by its decision 27 ([report](../completed/mlxf_kernel_k7_report.md)); K7 (and [K4](../completed/mlxf_kernel_k4.md), K5, K6) were drafted (2026-11-26), revised the same day after ranks 2d to 2f (paths, counts, SIMPLE's memo layout at `28c753993`, the kernel forms measured by run `mlxf_kernel_forms`), ruled as recommended by Hans the same day with the run order K4, K3, K5, K6, K7 (decision 18), and wait behind rank 2g (decisions 16 and 17) | each deliverable's own wrappers (design note, section 8), not the whole of rank 1b; decisions 6 to 9 | each deliverable's exit in the design note |
| 2b | **Release hardening** (from the outside review of `c6ea867`; Hans, 2026-11-25: "Yes, plan it"): the installed package as the artifact under test, the mlx-c version in the package config, a CPU-only device mode, feedback on pull requests, a dtype table and quickstart, a contributor's path, ABI checks of representative signatures | [`mlxf_release_hardening.md`](../completed/mlxf_release_hardening.md); delivered 2026-11-25 by run `mlxf_release_hardening` ([report](../completed/mlxf_release_hardening_report.md)): the release gate passes in `--allow-dirty` mode on the M5 and in release mode on the M2 Ultra (2026-11-27); closed. When to tag a release is the maintainer's decision, outside the plans (Hans, 2026-11-27) | the review's five release fixes verified (2026-11-25); after K2 on the M5 | the plan's release criterion: from a clean committed tree an outside program installs, links and passes the installed-consumer test on an Apple-silicon GPU, with the documented dtype and failure behaviour |
| 2c | **The follow-up review's four fixes, then the toys take the shape of SIMPLE's integration** (the fixes: Codex's review of `0071f5a`, findings F1 to F4, as the run's Phase 1; the shape: Hans, 2026-11-25: "implement the toy examples in mlx-fortran in the same way so that we can model safely over here and make the integration easier downstream"): host files free of MLX, glue submodules beside them under `USE_MLX` with stubs, device modules behind one opaque component, a build without the library, the polar fill's two branches (delivered 2026-11-26 by run `mlxf_toy_seam`: [report](../completed/mlxf_toy_seam_report.md); its Phase 6 stop was ruled in the session under the maintainer's go, rulings R1 to R6, open to his review; committed in `b2c43a4`) | [`mlxf_toy_seam.md`](../completed/mlxf_toy_seam.md) | rank 2b committed (shared files); K1, K2 and K8 delivered | the review's four regression tests pass and the Release fast gate passes 20 times of 20; rule `seam` passes with no `pending` line; the device route byte for byte unchanged; the off-state project builds and runs without the library |
| 2d | **Refactoring of the library and of the test tree** (Hans, 2026-11-26, decision 16): `mlxf_array` and `mlxf_ops` split by concern and made readable; every `.inf` with its `!@descr:`; the code-base map generated as in SIMPLE and XEMA; `src/test/` in subfolders; what `mlxf_linalg` offers against BLAS stated, with a decision on a BLAS-shaped layer | [`mlxf_refactor.md`](../completed/mlxf_refactor.md) (run `mlxf_refactor`); delivered on the M5 Ultra, 2026-11-26, [report](../completed/mlxf_refactor_report.md); committed in `6a1a03e` | the two delivered runs committed | its plan's exit; no public name of `mlxf` changes unless the plan's API read says so |
| 2e | **The polar toys catch up with SIMPLE's memo layout** (Hans, 2026-11-26, decision 16): SIMPLE's `23eb95cc2` (2026-11-25) replaced `ft_ref`, `ft_ref2` and `ft_ref_bins` by `ft_ref_terms (2nk, pftsz+1, nrefs, half)` and added the particle terms; the toys mirror the layout of `d354efee2` | [`mlxf_toy_layout.md`](../completed/mlxf_toy_layout.md) (run `mlxf_toy_layout`); delivered on the M5 Ultra, 2026-11-26, [report](../completed/mlxf_toy_layout_report.md): one reference memo `ft_ref_terms` and the particle terms in SIMPLE's layout, tiles made by `memoize_refs`, ledger pinned at `28c753993`; every digest bit for bit; the dense times 4 to 10 % shorter; committed in `bb59c21` | rank 2d (the test tree's folders) | the toys, their oracles' fixtures and the benches read the new layout; the mirror ledger's pin moves; the dense baselines measured again |
| 2f | **Review against mlx3D, with experiments on the ways of writing a kernel** (Hans, 2026-11-26, decision 16): [`mlxf_mlx3d_lessons.md`](../completed/mlxf_mlx3d_lessons.md) is the starting note; mlx3D is in `~/src/mlx3D` at `7101ec3` | [`mlxf_kernel_forms.md`](../completed/mlxf_kernel_forms.md) (run `mlxf_kernel_forms`); delivered on the M5 Ultra, 2026-11-26, [report](../completed/mlxf_kernel_forms_report.md): the named-only bench `bench_kernel_forms` (seven suites); a SIMD group per pair makes K1's tail kernel 3.3 times faster, a threadgroup tree makes K5's reduction 8 times faster than one thread per evaluation, a SIMD group per particle makes K7's selection 2 to 4 times faster than the graph, sizes as an int32 input cost nothing per launch and 3 ms instead of 42 ms per new value, one wait per pass beats one per tile 2.4 times, and the pulled insertion is exact but 6 to 15 times slower than the atomic push at small n; no toy default changed; committed in `ae7d623` | rank 2e for the polar kernels | each kernel form in use here set beside mlx3D's form of the same pattern and measured; the drafts of K3 to K7 revised by what was found |
| 2g | **User-facing hardening from Claude's and Codex's prospective-user reviews**: integer statistics, failed-save preservation, explicit index/lifetime safeguards, numerical boundaries and user guidance | [`mlxf_user_hardening.md`](mlxf_user_hardening.md), C1–C14; local hardening delivered on the M5, second-architecture validation closed on the M2 on 2026-11-27 ([report](../completed/mlxf_user_hardening_report.md)); benchmark correctness follow-up validated. C7 remains deferred. RB1 (empty host-array constructors) closed and RB2 (a tagged gate) withdrawn on 2026-11-27 | rank 2f (one run at a time on the M5; 2d→2e→2f keep decision 16's order); decision 17. Rank 4 waits for its Phases 0 to 2 | the plan's local P1 actions and release gates pass; deferred API changes and open upstream issues remain explicit |
| 2h | **Linux, CPU only, on dell2** (Hans, 2026-11-26, decision 19): MLX and mlx-c built on Linux, the library and its suite on the CPU device, the install checks, a Linux CI job, and the inventory of Apple assumptions the CUDA step meets (delivered on dell2, 2026-11-26, by run `mlxf_linux`, no ruling: [report](../completed/mlxf_linux_report.md) with the CUDA inventory; every unit area passes on Linux's CPU device in Debug and Release, five GPU-only skips, no Linux-only one; three portability fixes, one of them a real bug of file checks on Linux; the macOS gates passed on the M5 in every from-scratch verification since (K5 to K7, CUDA Part B); committed in `07b86bc`) | [`mlxf_linux.md`](../completed/mlxf_linux.md) (run `mlxf_linux`, on dell2) | nothing on the M5: it runs beside the K runs; `liblapacke-dev` on dell2 (its decision 3) | its plan's acceptance; the macOS gates unchanged when the result is fetched |
| 2i | **The CPU and GPU workflows** (Hans, 2026-11-28: "I am happy with this. [...] Make a plan"): one command per toy that runs its workflow in a given `nparts` × `nthr` setting on the toy's own OpenMP host route and then with the GPU, with stage reports in SIMPLE's BENCH layout; no dependency on SIMPLE; FFTW optional and for the test executable only; three toy classes gain the host route they lack (planned and ruled as recommended 2026-11-28; Part A delivered the same day: the framework, `insert` and `match`) | [`mlxf_cpu_gpu_workflows.md`](../completed/mlxf_cpu_gpu_workflows.md) | Part B after Part A's commit and its hold | the summary table of five workflows at 3 × 10 on the M5 Ultra, the page `docs/algorithms/13_cpu_and_gpu.md`, both reports |
| 2j | **The toy reconstructor's CPU insertion threaded over the batch** (Hans, 2026-11-28: "Toy first"): the host route's batch entry gives each thread slabs of the volume and walks the batch in today's order, for today's bytes; measured in a prototype on the M5 at 0.039 s per 500 planes with 10 threads against 0.240 s for the per-plane loop with its colours, which does not scale there (it does on Linux); the form is the maintainer's to lift to SIMPLE afterwards | [`mlxf_insert_host_slabs.md`](../completed/mlxf_insert_host_slabs.md) | **Delivered 2026-11-28** (run `mlxf_insert_slabs`; [report](../completed/mlxf_insert_host_slabs_report.md)) | delivered: the stage 2.888 s to 0.494 s at one part of ten threads (box 160); the workflow `insert` at 3 × 10 takes 0.228 s a pass on the CPU route and 0.325 s with the shared GPU (ratio 0.70, was 7.4); the bytes are the per-plane loop's; open for the maintainer: what the comparison says about insertion now |
| 2k | **PCG assembly, reference preparation and a connected hybrid workflow** (Hans, 2026-11-29: write the next-batch plan, keeping existing accuracy requirements unchanged; amended the same day in the M5 session, its decisions 15 to 18 ruled): P0 baseline and handoff contract, then a hold; P3 the one-process data-connected CPU/hybrid benchmark, inserting on the CPU or the GPU, with the parts' phase reported beside it; then P1 (order-preserving PCG assembly) and P2 (reference preparation) in the order the connected profile gives them, each under its bar and time box; three runs | [`mlxf_hybrid_workflow_batch.md`](mlxf_hybrid_workflow_batch.md) | delivered ranks 2i/2j and FFTW/M2 repairs; the catch-up of the toy's batch insertion to SIMPLE's form before the connected benchmark ([the two repositories' note](mlxf_simple_crossings.md), crossing 2); decisions 19 and 20 proposed, ruled at the hold. **At the hold:** Phase 0 done on the M5 (Part A, [report](../completed/mlxf_hybrid_workflow_batch_a_report.md)); the M2's half ran the same evening and Hans ruled the hold that night (decisions 21 to 23: the padded-lattice entry, measured cube plans for the timed CPU passes, the two bars with their bracket); **Part B (Phase 3) is done on the M5** (run `mlxf_hybrid_b`, 2026-12-02 21:51 to 2026-12-03 00:49 on Hans's "Launch it", base `871e045`; [report](../completed/mlxf_hybrid_workflow_batch_b_report.md); rebuilt at the read on `bf8eb83` and on the M2's `97d9eb5`; committed on Hans's "Commit it"): the connected CPU/hybrid chain with its fixture and checks, `suite=hybrid`, `plan=estimate|measure`; at `bench` on the M5 the pass takes 22.5 s on the CPU route and 5.56 s with the GPU at one process of 30 (4.05 times), 62.5 against 5.78 s at one of 8, the parts' phase at three of ten 10.6 against 1.68 s; the host insertion leads the hybrid pass (2.72 s of 5.56), which neither P1 nor P2 touches; decision 18's ceilings on the M5 are 1.047 (P1) and 1.034 (P2), both under 1.05. **Next: the chain on the Blackwell card** (decision 38, Hans, 2026-12-03: "I am not sure we should be optimizing based on the old M2. What about the Blackwell? That is more important than the M2"; the Blackwell host takes the M2's place for the bars, the M2 runs the gates): `scripts/hybrid_phase3/run_half.sh out=<dir> nthr=8 nparts=6` at the Blackwell plan's second visit (its decision 28), whose ceilings with the M5's say what Part C builds; the kit gained the parts profile, the ceilings and Linux's lines for it | unchanged accuracy/identity gates, measured component changes and a real connected benchmark on M2 and M5; raw insertion/PCG handoff independently checked; timings non-gating |
| 2l | **The workflow `match` at 2D sizes** (decision 5 of [the modes note](mlxf_modes_and_integration.md), ruled by Hans on 2026-11-29): twelve sizes of the workflow (box 88 and 128, the band at the start and at the end of `solve2D`'s schedule, 100, 200 and 500 classes), and five ways of filling a row behind a key of the bench (every class; every class then the keyed prefix; the prefix's pairs alone; the best pair; the first improvement), CPU route beside GPU; no new toy class, no file under `src/test/toys/`; one run | [`mlxf_match2d_preset.md`](../completed/mlxf_match2d_preset.md) | rank 2i; the M5 quiet (it competes with rank 2k's Part B and rank 2m); **done 2026-11-30** (run `mlxf_match2d`, [report](../completed/mlxf_match2d_preset_report.md); rebuilt and merged in the M5 session, committed in `332c642`): on the GPU the dense fill is the faster form above 12 to 18 % of a 2D bank; the GPU gains 2.7 to 7.2 times a pass at three parts of ten, and the particles' memoization, host work in both modes, is then 43 to 64 % of its pass; the first improvement (`shc`) and lists under a tenth of the bank gain nothing from the GPU; the toy's host lists stay cheaper than its block kernel to half the bank | the table at the twelve sizes; the crossover between the dense fill and the pair-list kernel at 2D sizes, written into the modes note's decision 1; on the toy's host route, where the block kernel on every class beats a particle's own list (crossing 13) |
| 2m | **K9, the polar continuous solve** (decision 7 of [the modes note](mlxf_modes_and_integration.md), ruled by Hans on 2026-11-29): the toy `polarft_cont_calc` (sections cut on polar samples from the Cartesian toy's bank, with their tilt derivatives), the three evaluators and the toy `pftc_shsrch_grad` in its `lm` forms (shifts at a grid rotation, shifts and a fractional rotation, those with the view's tilts), in lockstep on K5's engine, against a new double-precision oracle; three workflows, CPU route beside GPU; two runs with a hold between (the host route and the oracle, then the device) | [`mlxf_kernel_k9.md`](../completed/mlxf_kernel_k9.md) | K5 and rank 2i; after rank 2l on the M5 (recommended); **drafted and ruled as recommended, 2026-11-29 (nineteen decisions); committed in `afae8d1`; Part A delivered 2026-11-30** (run `mlxf_kernel_k9a`, [report](../completed/mlxf_kernel_k9a_report.md), rulings R1 and R2; rebuilt and merged in the M5 session, committed in `e75045a`): the oracle and the host route of the shift, joint and view solves under `lm`; the three evaluations within 3.2e-7 of the double oracle, recovery within the ceilings of the oracle's minimiser, the solves repeatable over batches, teams and invocations; at box 160 on 30 threads 1.9e5 shift, 1.1e4 joint and 1.2e3 view solves a second; an evaluation with its matrix costs 1.38, 1.13 and 1.44 times one without; **the hold ruled as recommended 2026-11-30 (R3 to R7); Part B delivered the same day** (run `mlxf_kernel_k9b`, [report](../completed/mlxf_kernel_k9b_report.md), ruling R8; rebuilt and merged in the M5 session, committed in `33b0b37`): the device route and the three workflows. The graph form is within four times seed 1's frozen terms on both devices, planted poses are recovered within the ceilings, and the solves of a lockstep batch (tiles of 16) are bit-repeatable over batches and teams. At three processes of ten threads the host route is faster than the GPU at every workflow and size (1.7 to 33 times). The shift evaluation's kernel is kept (1.69 and 1.57 times the graph form's pass at three and one processes), the view's cut kernel was deleted (2.14 and 1.17). Break-evens of the matrix on the device 1.09, 1.96 and 1.24 (host 1.38, 1.13, 1.44); the shifted row is half a shift evaluation; SIMPLE's interpolated objective puts its minimiser up to 3e-2 px from a pose the in-frame model recovers to 1e-8. **Part C delivered 2026-12-01** ([`mlxf_kernel_k9c.md`](../completed/mlxf_kernel_k9c.md), run `mlxf_kernel_k9c` on the M5, on Hans's word, [report](../completed/mlxf_kernel_k9c_report.md), ruling R1; rebuilt and merged in the M5 session, committed in `f9843fb`): the tile of 16 had been swept on the view solve alone, so each solve and form now has its own (shift 64 graph and 256 fused, joint 32, view 16 graph and 64 fused, each swept from 4 to 512 on its workflow's pass; no bit moves with a tile), the cut's kernel is restored, and both kernels pass the 30 % rule at their own tiles (the shift evaluation 4.21 and 2.99 times the graph form's pass at three processes and one, the cut 3.29 and 2.73, where Part B had deleted it at 1.17). At three processes of ten threads the host route remains faster than the GPU's graph form at every workflow and size (1.1 to 14 times) and than the fused shift evaluation at box 160 (1.2 times); the GPU with the cut's kernel is 2.0 times faster than the host for the view solve at box 160. Break-evens of the matrix on the device 1.12, 1.85 and 1.24; the shifted row is 0.31 of a graph shift evaluation. Open: one constant a solve does not serve the small size or one process (the joint solve at the small size 0.88 s at 32 against 0.36 at 256), a tile that depends on the size is not built; the two kernels' CUDA sources are written and never run. What remains besides is the maintainer's choice of solver and of route; Part A's finding 6: SIMPLE's shift and joint solves run L-BFGS-B today, only `cont_view=lm` runs `lm` | every route within its frozen bounds of the oracle, planted poses recovered, the transaction exact, a solve's result independent of its batch; the three workflows' table; a verdict per fused form by the 30 % rule; the cost of the alternating shift mode's row measured for the hold |
| 2n | **The toys catch up with SIMPLE** (Hans, 2026-12-01: "We should plan the next big M5 chunk", "Yes, draft both", "Rule as recommended"): SIMPLE changed 16 of the files the mirror ledger names since the pins, seven of them in code the toys carry, on every stage the connected benchmark runs; the toys take SIMPLE's form at `5cab4f524` or declare the difference. One run on the M5, ahead of rank 2p (Hans, the same day, as dell2 goes to another plan of his: "M5, first"; the plan's decision 31): Part A (the gridding reconstructor's batch entry with SIMPLE's dummy list and slab rule, the PCG's host dot product, the PCG toy's `accumulate_batch`, the polar host rows), then Part B (the Cartesian objective's residual form, the 3e-5 stops, the shift maps' reduction, the rim of the disk, the timings, one pin, the pages); the gather's change `612a93509` only after the maintainer's own check. Comes before rank 2k's Part B, which calls the accumulation it builds (delivered 2026-12-02 on the M5 by run `mlxf_catchup`, unattended, 00:50 to 04:07, Phases 0 to 5, 10 to 15 and 17; Phase 16 not run: `612a93509` awaits the maintainer's check; rebuilt at the read: [report](../completed/mlxf_toy_catchup_report.md); four frozen numbers moved by the plan's decision 9, at most 2.54 times; the fused pose kernel 5.4 to 16.5 times its graph form; the CUDA source written, not compiled; committed in `c4b6c88`) | [`mlxf_toy_catchup.md`](../completed/mlxf_toy_catchup.md) | K9 Part C committed; the M5 free | every mirrored member has SIMPLE's name and dummy list or a declared difference; the identities kept (the plane by plane loop's bytes, the pull's, the teams'); the accumulation within the lattice oracle at N = 8, 16, 32; no calibration moved but by the plan's decision 9; the ledger names one commit; page 13's rows timed again |
| 2o | **Safeguards that need no GPU** (Hans, 2026-11-30: "Yes, split it", then "Go"): derivatives through 20 wrappers held to central differences, the API compatibility page with rule `apicompat`, the weekly job against upstream MLX with rule `upstream` (delivered 2026-12-01 on the dell by run `mlxf_safeguards_cpu`, one stop ruled R1 and confirmed by Hans the same day; rebuilt on the M5 at the read: [report](../completed/mlxf_safeguards_cpu_report.md); committed in `f572bf2`) | [`mlxf_safeguards_cpu.md`](../completed/mlxf_safeguards_cpu.md) | nothing | the 20 derivatives at their floors in each mode MLX has; the page, `--freeze` and rule `apicompat`; `upstream.yml` and rule `upstream`; `ci.yml` unchanged; the dell's list unchanged |
| 2p | **User aids taken from the comparison with ArrayFire** (Hans, 2026-11-30: "Happy to plan 1-6", "Rule as recommended"): a failed comparison says why and where, the class of an error, a counter and a limit on unevaluated graphs, `mlx_print`, one dimension of a section, examples in the reference, timing guidance; five public names (ruled; delivered 2026-12-02 on the M5 by run `mlxf_user_aids`, unattended, 06:49 to 09:27, Phases 0 to 7, on Hans's "Launch it"; Phase 3 stopped twice on decision 15's cost band and was judged under his rulings R1 and R2, the ratio of interleaved medians 0.993 to 1.035; rebuilt at the read on `2b9175f`: [report](../completed/mlxf_user_aids_report.md); 322 public names, every digest unchanged; committed in `811ab10`). The rest of the safeguards is rank 2q | [`mlxf_user_aids.md`](../completed/mlxf_user_aids.md) | K9 Part C and rank 2o committed; after rank 2n on the M5 | the plan's seven acceptance items; no existing status, message, digest or count moved; 322 public names; the release gates |
| 2q | **Safeguards taken from the comparison with JAX** (Hans, 2026-11-30: "Yes, draft it", "Rule as recommended", "Yes, split it"): the check of MLX's version at the library's first entry, golden files of every format at each pin, `mlx_clamp_indices` for indices computed in a graph, rows D22 (broadcasting) and S8, S9 (the gradient through `merge`, NaN at a masked zero), the generator's sentence and golden values, the trace count in the timing page and a bug template; one public name (delivered 2026-12-02 on the M5 by run `mlxf_safeguards`, unattended, 14:50 to 16:33, Phases 0 to 5, base `1cf873b`, on Hans's "Launch it"; a power outage cut Phase 5 at 16:02 and the run was resumed at 16:14 on his word; the fence stopped Phase 5 once on a file its table omitted, ruled F1 under the standing delegation; rebuilt at the read: [report](../completed/mlxf_safeguards_report.md); 323 public names, every existing digest unchanged; committed in `871e045` on Hans's word). Candidates of the comparison with no plan: a check for NaN at an evaluation; tables of accuracy in units in the last place by function and device; a test that fails when a suite leaves the default device, the compile mode or a limit changed. Hybrid Part B (rank 2k, run `mlxf_hybrid_b`) followed it on the M5 the same evening | [`mlxf_safeguards.md`](../completed/mlxf_safeguards.md) | rank 2p committed; one project on the M5 | the plan's six acceptance items; no existing status, message, digest or count moved; 323 public names; the release gates |
| 2r | **The joint search of rotation and shift on the device: the last toy work** (Hans, 2026-12-05: "I thought SIMPLE was doing a joint solve when the disc is on and unless we do that on the GPU we will not be able to port the matching at all", "Reopen, draft plan", then "We need to fix the joint search, though. We cannot move forward without it"; decisions 21 and 22): with the shift map on, the screen of maps and the searches in their cells are 24.7 of the 24.75 s of the bench's pass and run on the host. Part A: the screen as rows of shifted particles (K4's particle-side lattice at today's pools of 1,466), checked against SIMPLE's maps where the lattices coincide and judged after the refinement. Part B: the searches as a square patch of shifted references, judged by the judged set's frozen bars. Both are MLX graphs in the polar workspace; no oracle, fixture module, host twin or kernel source is added. One run on the M5, `mlxf_joint_search` (ruled 2026-12-05, "Go as recommended": its 20 decisions stand as written; delivered 2026-12-06, unattended, 2026-12-05 17:16 to 2026-12-06 09:50, Phases 0 to 5, base `6db1f8a`, no stop, the time boxes waived by Hans; rebuilt at the read: [report](../completed/mlxf_joint_search_report.md); committed in `b449d00`). **Result:** the screen as rows of shifted particles stays on the window and the disk (the pass 1.78 and 2.70 times faster; admitted by the plan's decision 5); the search as a patch of shifted references stays on the window (1.52 times again; inside `JUDGED_BARS`) and not on the disk (1.10 times). `match` at `size=bench` takes `refine=map_rows`, `refine=joint_rows` and `screen=`. Read and ruled by Hans on 2026-12-06 (decision 23) | [`mlxf_joint_search.md`](../completed/mlxf_joint_search.md) | run `mlxf_fill_bc` committed (`59b5f0b`); the M5 free | each form kept only at 1.30 times the layout before it, or removed with its numbers on record; `refine=none`, `map` and `map_device` print the base's digests; the report is integration's brief for the joint search |
| 2s | **The device's Fourier-Bessel maps removed** (Hans, 2026-12-06, decision 23: "map_device: Remove it now"; the joint search's decision 19): `refine=map_device`, `bench_polar_table suite=shiftmap`, the form `fb` on an MLX-backend calculator and the toy table's stage of candidate maps go with their tests, about 1,600 lines; the host route's maps stay the reference, and the layouts L0, L1, L3 and L4 keep their digests. One run on the M5, `mlxf_map_device_removal` (planned 2026-12-06 from an inventory of the working tree; 14 decisions, two of them rulings, the other twelve ruled as recommended the same day, "Launch it"; delivered 2026-12-06, unattended, 16:20 to 22:27, Phases 0 to 4, base `9e01126`, no stop, the time boxes waived by Hans: [report](../completed/mlxf_map_device_removal_report.md); read by the controller on `d334d1f`, committed by the maintainer as `46d2279` on 2026-12-07, the hosted CI green). **Result:** the form is gone with its key, its benchmark suite, its stage in the toy table and its tests: 2,083 lines removed and 311 added in 23 files of `src` and `scripts`, one file deleted; a calculator on the device makes the rows of shifted particles and refuses any other form by name; the eighteen digest lines of L0, L1, L3 and L4 and of the maps' benchmark are the base's after every phase; the gate fell from 46 to 35 s (Release) and from 65 to 53 s (Debug); the bracket of L1, L3 and L4 on the window gives 0.993, 0.999 and 0.997 of the base's seconds | [`mlxf_map_device_removal.md`](../completed/mlxf_map_device_removal.md) | rank 2r's result committed; the M5 free. Rank 4 does not wait for it | the gates pass with the form gone, the digests of the layouts that stay are the base's, and the report lists what covers each removed test's subject |
| 2t | **The library fetched and built by SIMPLE's build** (Hans, 2026-12-06, decision 24: "The OpenBLAS way"): the dependency directory is one setting (`MLXF_DEPS_ROOT`, `deps=` of `scripts/build_mlx_deps.sh`; rule `depsroot`), so that a library extracted from a release archive keeps its MLX outside the source; the installed package records the mlx-c it was built with and a consumer that names nothing links that one; `scripts/check_fetched.sh` is a parent project that takes the library from an archive, builds it at its configure into a cache and finds it there, run by the release gate and the Linux CI job. Done in the session of 2026-12-06 | [`mlxf_fetched_build.md`](../completed/mlxf_fetched_build.md) | none; rank 4's plan takes its recipe | the gates of the note's section 5 pass, the release gate among them (2026-12-06, 207 s); its decisions 4 and 5 were ruled the same day (decision 26); what the rulings ask for is rank 2v, delivered the same day; committed in `b449d00`; on Linux the hosted CI's job runs the check (its parent repaired for a path with a space in `d334d1f`) and passed at `46d2279` |
| 3 | **The rest of parity** (the rest of Phase 4, the random half of Phase 5, Phase 6, the other `fast` functions, Phases 8 and 9) (delivered 2026-11-26 by run `mlxf_parity_rest`, committed in `b2c43a4`: [report](../completed/mlxf_mlxc_parity_report.md), section 10; the ledger has no pending line; rulings R5 and R6 were taken in the session under the maintainer's go, open to his review; the API of Phases 5 to 8 was not read at a hold and awaits his read) | the parity plan | rank 1b and rank 2b (Hans, 2026-11-25: release hardening before parity's remaining phases); after rank 2c (Hans, 2026-11-25: "Yes, go" on the plan's order: the next kernels and SIMPLE's integration build on the toys' shape) | no `pending` line; the parity report |
| 2v | **A parent whose source moves** (Hans, 2026-12-06, decision 26: "The important thing is not to pin it to any particular commit because there will be a lot of back-and-forth development between mlxf and SIMPLE"): a parent that takes a source directory and refreshes the library at its build when a source changed, and does nothing when none did; the library naming the commit it was built from and whether its tree had uncommitted edits | [`mlxf_fetched_build.md`](../completed/mlxf_fetched_build.md), decisions 9 to 13 and the Progress entry "rank 2v"; done in the session as rank 2t was | the commit of ranks 2r and 2t (`b449d00`) | **Delivered 2026-12-06** (decision 27), committed in `9e01126`: `scripts/check_fetched.sh` proves the case (24 s), five planted violations fail it, the release gate passed (216 s). On Linux the check passed in the hosted CI at `46d2279`. Rank 4's Phase 1 takes the recipe |
| 2u | **Construction errors as statuses for the procedures the first seam calls (C7)** (the modes note's decision 10, ruled as recommended on 2026-11-29: C7 is planned before the first class is integrated, its plan written when the hold is lifted; due since 2026-12-06, decisions 23 and 25): checked forms with an explicit status, the existing operators unchanged. Today a failed construction stops the process with status 86 | [`mlxf_checked_construction.md`](../completed/mlxf_checked_construction.md), delivered on the M5 on 2026-12-07 (run `mlxf_checked_construction`, base `f3e3795`), read by the controller and committed by the maintainer the same day; [report](../completed/mlxf_checked_construction_report.md). Measured: of the 35 procedures only the upload stops while a graph is built for a reason a correct program cannot rule out (an array beyond the allocator's maximum buffer), so one name was added, `mlx_from_checked` (324 public names); a computed buffer too large, a kernel that does not compile and an absent GPU were statuses already, and a memory limit on a Mac refuses nothing. The start recipe is `gpu_usable` of `test/consumer/mlxf_example_errors.f90`; the toy calculator's `new` returns a refused upload as a status. Not measured: a CUDA card (the report's list). The design and prototype it took up are in [`mlxf_user_hardening.md`](mlxf_user_hardening.md) (Phase 4, C7) | rank 4's plan, which names the procedures its seam calls (the workspace's construction, the tiles, a block's submission and collection, the rows of a screen) | its plan's. Rank 4's measuring phases do not wait for it (a part that cannot use the GPU stops with the library's message); a fall-back to the CPU route in production does |
| 2w | **Qualify MLX 0.32.5 with mlx-c `3a68346`** (decision 28). Check both attention signatures and add CUDA target and Metal NAX diagnostics. | [Upgrade plan](mlxf_mlx_0325_upgrade.md) | **Reopened for qualification** (Hans, 2026-12-21). SIMPLE already requests the managed pair on Mac and Linux. Both pairs passed macOS CPU Debug and Release under Pixi. Phase 1 implements pinned selection and installed ABI checks on 0.32.4. Blackwell validation remains open. | Both backends pass the binding, cache and workflow checks, Blackwell confirms the fix for exception 40, and the checkout and SIMPLE reproduce the tested pair with Homebrew present. |
| 4 | **SIMPLE's integration**, designed and measured on the Mac with the seam's bytes per part recorded (decision 20) | a SIMPLE plan, written by SIMPLE's rules: `AI_notes/notes/planned/mlx_backend_polar_matching.md` there, for the first class, the polar calculator's dense fill and shift screen (decision 25) | ranks 2d, 2e and 2f (decision 16) and Phases 0 to 2 of rank 2g (decision 17), then rank 2 for the family concerned; **held** (Hans, 2026-11-28) until his review of the delivered kernels and the CUDA parts and first Blackwell experiments (rank 5, Part C); the hold ended on 2026-12-06 (decision 23). SIMPLE's `polar_shift_rows_and_patch.md`, which the run waited for, is committed there (`de5630b5b`, 2026-12-07: the CPU screen is rows for both maps, the CPU patch dropped); ranks 2r, 2t and 2u are committed here | drafted 2026-12-06 at SIMPLE `3a4dbfd95` as one new file and committed there by Hans with the CPU plan (`302f78766`, "Plan the CPU shift screen as rows and the patch search, and the MLX backend of the polar calculator"); the six decisions it reserved for him were ruled the same day (decision 26); updated on 2026-12-07 in SIMPLE's working tree (Hans: "Yes, update it"): its base `df6812bd8`, the CPU rows as the device screen's reference and definition, C7's checked start and fall-back under `mlx=auto`, and a decision 29 that sizes a part's tiles and MLX's cache from its share of the device, SIMPLE's calculator owning that budget (Hans, 2026-12-07: "SIMPLE's calculator"; no procedure for it in the library); committed there on his word ("Yes, commit it"; `39b91ae44` after his rebase, which also replaced its base `df6812bd8` by `5bc720ee1`); not run. The toys' last cross-check against SIMPLE before it ([report](../completed/mlxf_toys_vs_simple_check.md), 2026-12-07) found no difference of definition to close in the toys and one gap of SIMPLE's map path (a particle without a valid distance screened against nearly the whole bank, and stopping the run when its image is not a number), closed the same day in SIMPLE with a test (`45d64a3a0`). Done when the class runs in SIMPLE on the Mac behind its key with the real-data read made, and the ledger holds both commits of the transfer |
| 4a | **The two repositories: what is done in SIMPLE, what in mlx-fortran, and how work crosses** (Hans, 2026-11-29: "a careful plan about what should be done within SIMPLE and what should be done within mlx-fortran"): the division by kind of work, four kinds of crossing (a lift, a finding, a catch-up, the integration), the ledger of the twelve crossings open or closed today, the machines of both sites, and the order of work across both repositories | [`mlxf_simple_crossings.md`](mlxf_simple_crossings.md) | nothing; it governs the two SIMPLE runs in flight (`rec_slabs`, `f32_pcg`) and what must hold before rank 4 takes a class | proposed; ruled 2026-11-29: two runs in flight per repository, the M5 as master and writing site, SIMPLE's half in a note of its own in SIMPLE's repository; the other decisions not ruled; on their ruling the ledger moves to `AI_notes/notes/planned/simple_crossings.md` with rule `crossings`, and a drift listing of the mirror's pin is added |
| 4b | **After the kernels: small reference sets, 2D, cont_view, FLEX, and where the toys stop** (Hans, 2026-11-29: five questions across both repositories, among them "Do we do an exhaustive evaluation on the GPU and deal with the sampling afterwards?" and "At what point do we stop with the toys and move on to integration and testing within SIMPLE?"; then "Yes, write it"): every search mode of SIMPLE with what it scores today and its recommended GPU form (dense then select above a crossover of 7 % of the bank, exact where the subset is a keyed prefix); why the fill is not the bottleneck at small banks; no class-averager toy and no FLEX toy before a record asks; the polar continuous solve as the next toy (proposed rank 2m) and a 2D size preset of the workflow `match` (proposed rank 2l), both beside the first integration; no further toy kernel as a condition of integration; the library's remaining need, errors of graph construction as statuses (C7) | [`mlxf_modes_and_integration.md`](mlxf_modes_and_integration.md) | nothing; it reads the delivered ranks 2 to 2k and SIMPLE at `211c6a24d` | ruled, 2026-11-29 (Hans: "Rule as recommended", decisions 1 to 11); ranks 2l and 2m have their rows and plans; C7's section of the user hardening plan is written when the hold on rank 4 lifts or earlier at Hans's word |
| 5 | **CUDA on NVIDIA Blackwell** (Hans, 2026-11-26, decision 19; split 2026-11-27, decision 20): MLX's CUDA backend under mlx-fortran, the suite on the CUDA device, one kernel type for Metal and CUDA sources, CUDA twins of the kept fused kernels judged by the 30 % rule against their graph forms, and the measurements rank 4 needs from a PCIe card (transfer costs, parts sharing one card) | [`mlxf_cuda.md`](../completed/mlxf_cuda.md) (ruled 2026-11-27: the kernel type `mlx_custom_kernel`, the toolkit chosen at work): Part A `mlxf_cuda_prep` on dell2 (rank 5a), Part B `mlxf_cuda_twins` on dell2 after K7, Part C `mlxf_cuda_blackwell` on a Blackwell machine at work with Claude Code there | rank 2h; dell2's CUDA 12.9 toolkit and cuDNN (installed 2026-11-27); for Part C, Hans at a Blackwell machine | its plan's acceptance |
| 5a | **CUDA, Part A: the preparation on dell2, without a GPU**: `build_mlx_deps.sh --cuda`, the backend query `mlx_cuda_is_available` and the fourth test session, the kernel type `mlx_custom_kernel` for Metal and CUDA sources (the old `mlx_metal_kernel` renamed), the CUDA sources compiled as MLX compiles them, the card's memory in `run_parts.sh`, the session script for work, the record (delivered on dell2, 2026-11-27, by run `mlxf_cuda_prep`, ruling R1: [report](../completed/mlxf_cuda_report.md); CPU-only counts unchanged, the CUDA build links with zero warnings, nothing run on a GPU; Apple question 40 found; the macOS gates passed on the M5 before its commit, `b534f37`) | [`mlxf_cuda.md`](../completed/mlxf_cuda.md), Part A (Phases 0 to 5) | rank 2h; dell2's CUDA 12.9 and cuDNN 9 | its plan's acceptance 1; the macOS gates unchanged when the result is fetched |
| 5b | **CUDA, Part B: the kept kernels' CUDA sources, on dell2 without a GPU**: a CUDA source beside the unchanged Metal one for each of the six kept kernels (K1's tail and rows variant, K3's pair-list kernel, K2's gather, K5's pose evaluation, K6's pull and pre-pass), each compiled for `sm_100a` and `sm_120a` as MLX compiles it; decision 18's fallback (a refused kernel runs its graph form, testers skip a fused form whose kernel does not build, one GPU test per kernel, the pair-list kernel's 32-bit guard); GCC 15.2's three warnings in the cartft toy cleared (delivered on dell2, 2026-11-28, by run `mlxf_cuda_twins`: [report](../completed/mlxf_cuda_report.md), Part B; CPU-only counts unchanged with warnings as errors, the CUDA build links with zero warnings, nothing run on a GPU; the macOS gates passed on the M5 before its commit (unit_kernels plus the five fallback tests, the toys' identity set unchanged), `6102d7f`) | [`mlxf_cuda.md`](../completed/mlxf_cuda.md), Part B (Phases 10 to 12) | K7 committed; rank 5a | its plan's acceptance 2; the macOS identity set unchanged when the result is fetched |
| 5c | **CUDA, Part C: the first session on a Blackwell card** (Hans, 2026-11-29: "write an independent doc for Claude running on the machines with the Blackwells and I can head over there"; its goal: "get to a stage where we can run scripts/run_workflow.sh on the Blackwell machines so we get a benchmark for that as well", a record in `benchmarks/` beside the Macs', which comes first): bring-up of the suite and the six CUDA kernels on the card, correctness and precision before any timing, the cost of a byte across the bus, the five workflows on the card stage by stage against the Macs' records, parts sharing one card without and with MPS, the graph forms at SIMPLE's sizes, a verdict per fused kernel by the 30 % rule, and what else differs; code is modified there where the work needs it and committed by Hans on a branch of its own, with a list of what the M5 must check on a Mac (ruled 2026-11-29); the connected hybrid chain is the next visit's | [`mlxf_cuda_blackwell.md`](mlxf_cuda_blackwell.md), self-contained for a Claude Code session at work; it supersedes Part C of [`mlxf_cuda.md`](../completed/mlxf_cuda.md) | ranks 5a and 5b; Hans at a Blackwell machine with Claude Code allowed there, a driver of 575 or newer and a card free while it is timed | its acceptance; its report opens with the findings for the M5; decision 15 ruled (code modified at work), the others as recommended. **First visit done, 2026-11-29** (an RTX PRO 5000 Blackwell, CUDA 13.0, Red Hat 8.10; branch `cuda-blackwell`, merged on the M5 as `e52746a` and checked on the Mac: both builds without warnings, the static and fast gates, the report's Mac list): Phases 0 and 1, Phase 2's item 2, Phase 4's items 1 and 2, one row of Phase 7 ([report](../completed/mlxf_cuda_blackwell_report.md); the record is `benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md`). The library, the suite and the six kernels run on the card; CPU over GPU at 8 threads a part: `match` 19.4, `pcg` 5.5, `reproject` 4.7, `pose` 4.4, `insert` 1.16 at 6 parts and 0.80 at 12. Open: two assertions of the fused pose evaluation (correlation objective; the Metal source's contraction-off pragma had no CUDA equivalent; a fix is in the CUDA source, compiled on dell2 and not run on a GPU), `reproject`'s one sample past its gate, `insert`'s corrected halves (MLX's CUDA complex divide, Apple question 43). **Phases 3 and 5 to 8 open: the second visit, the plan's section 10**, whose decision 27 (added 2026-12-02) lists what K9, the toys' catch-up, the user aids and the safeguards left for a card, and whose decision 28 (added 2026-12-03) runs the hybrid batch's connected chain there as the first of the visit's timings, for the two ceilings the hybrid plan's decision 38 reads. Ruled 2026-11-29 and written on the M5, not run on a card: the gate counts MLX's known CUDA defects apart (`CUDA_EXPECTED`, rule `xfail`; one line, Apple question 40), and the workflow driver seeds and guards each mode from its own series, takes `one_nthr=` and records `logical cores` (decisions 22 and 23) **Second visit done 2026-12-03 and 04** ([report](../completed/mlxf_cuda_blackwell_report_2.md); committed on `main` as `91e7790`; its ten open items not ruled). **Third visit prepared 2026-12-06** (Hans: "Yes, prepare it"; the plan's section 11, decisions 30 to 35, as recommended and open to his read; not run): the card check at the new base, the fetched build on Linux with a CUDA MLX, the joint search's forms on the card (the new steps `fetched` and `rows` of `scripts/cuda_session.sh`), the M2's gates beside it; about two hours, guessed. Its numbers give rank 4 the part count per card. One command a machine: `scripts/work_visit.sh`. **Third visit done 2026-12-07** at `2f474dc`, the M2's gates beside it, all passed ([report](../completed/mlxf_cuda_blackwell_report_3.md)): the rows bit for bit on CUDA; a 48 GB card holds 2 parts of `joint_rows` (9.71 s a pass, the M5 9.2 at 3 x 10) and 3 of `map_rows` on the disk (10.10 s, the M5 8.4); the fetched build passes on Linux (the second visit's item 7 answered). Found: `eul_prob_tab_screen_judged` skipped on CUDA, its gate asking for Metal; changed on the card to `gpu_present()` and run there after the visit (10 of 10, both grids admitted); rule `devquery` grown at the read. A part holds 11 to 17 GB of the card under the rows' forms, so memory per part decides the throughput on NVIDIA (Hans, 2026-12-07): rank 4 sizes its tiles and caps MLX's cache from a part's budget of the card |

**Rank 0b: the refactoring.** Milestone 1's kernels model a GPU workspace beside SIMPLE's calculator, under
their own names. The refactoring turns them into a miniature of SIMPLE's `polarft_calc`, with a driver that
stands for the table fill:

| Today (`polar_table`) | SIMPLE's counterpart | After |
| --- | --- | --- |
| type `polar_table` | type `polarft_calc` | toy type `polarft_calc`, its MLX state in one workspace component |
| `new`, `invalidate`, `kill` | `new`, `kill`; the memo generations | `new`, `kill`; invalidation inside the memoisation |
| reference tiles prepared from `polar_table_refs` | `set_ref_pft`, `memoize_refs` | the same two names |
| particle blocks (`polar_table_block`) | `set_ptcl_pft`, `memoize_ptcls`, `pinds` | the same names |
| `score`, or `submit` and `collect` | `score_block_posterior` | `score_block_posterior`; submission and collection as recorded additions |
| `prepare_maps` | `setup_shiftmaps` | `setup_shiftmaps` |
| `score_maps` | `gen_shiftmap` then `shiftmap_mode`, per pair | the same names, in a batched form recorded as a difference |
| the loops in the tester and the benchmark | `eul_prob_tab%fill_tab_range` | a toy `eul_prob_tab` with `fill_tab_range` |

It touches `src/test/` only, so it can run beside parity (rank 1a) on a disjoint file table. It comes before
K1, because every family-A deliverable builds on this code. Each later toy is written under the policy from
the start.

**The dense-driver baseline** (decision 12, from the review). The refactoring is bracketed by one
measurement with the scorer already in hand: a fixed total workload, split among one, three and six
simultaneous processes, timed until the last one finishes. It answers what no kernel timing can: how parts
share the GPU and the memory. It also checks the refactoring for what the suites cannot see, an extra host
wait or a second resident copy.

**Rank 1b: the wrappers the kernels need.**
- **The custom Metal kernel:** `mlx_metal_kernel_spec` and `type(mlx_metal_kernel)` with `apply` (the kernel
  half of parity Phase 7, 2 pending lines plus their internal helpers). Every fused kernel of the
  families needs it, so it is the single most valuable wrapper.
- **The n-dimensional FFTs:** `mlx_rfftn`, `mlx_irfftn`, `mlx_fftn`, `mlx_rfft2`, `mlx_irfft2` (the FFT half
  of parity Phase 5). They serve the volume transforms of the gather and scatter toys, and they are all the
  PCG solve needs.
- **The gathered and masked matrix products:** `mlx_gather_mm`, `mlx_block_masked_mm`, `mlx_segmented_mm`
  (from parity Phase 4). They serve polar matching over arbitrary reference sets.

Phases 2 and 3 already deliver the rest: `mlx_argpartition`, `mlx_topk`, `mlx_argsort`, the scans, `mlx_take`
without a dimension, `mlx_gather` and the `mlx_scatter` family.

**Rank 1c: housekeeping.**
- **The run machine.** The M5 Ultra is the development machine and runs parity from here on (decision 4
  below; the parity plan's decision 26). Done with the rulings.
- **The preparation follow-up**
  ([`mlxf_m5_preparation_followup.md`](../completed/mlxf_m5_preparation_followup.md)). Its launch audit is
  delivered. Its Phase 5, the combined validation after parity Phase 3, closes with rank 1a. Closed and moved
  to `completed/` on 2026-12-07; its status line says what became of Phase 5.
- **The record's wording.** The milestone report and the fusing note judged the maps as GPU against 30
  cores. Decision 3 restates them as capacity. Done with the rulings.
- **The Apple questions** ([document](apple_questions.md)): the 44 original items were
  reviewed 2026-11-30 against MLX 0.32.5/current source, with targeted M2 reproductions. The outgoing document
  keeps four reproduced reports, questions 45 to 48, outstanding mlx-c questions and the IRFFT docstring
  correction. Questions 4 and 27 now document the two incompatible attention signatures under version
  0.8.0 (2026-12-20). [User hardening](mlxf_user_hardening.md) records the local remedies.
  [Rank 2w](mlxf_mlx_0325_upgrade.md) owns the upgrade checks and the test policy owns CUDA exception 40.
  Nothing was sent by either review.
- **`CLAUDE.md`'s "Where the decisions are"** gains a line for this note (done with the rulings).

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

## 5. Not planned

- Any change to SIMPLE before rank 4.
- New toys, oracles, fixture modules and host twins of device forms, after rank 2r (decision 22).
- The nonuniform filter and the volume assembly on the GPU.
- More graph-level work on the Fourier-Bessel maps themselves. Family A replaced their formulation in neither
  of K4's lattices (run `mlxf_kernel_k4`: the particle-side one failed the decision-level test, the
  reference-side one its ceiling), nor did fused reductions (1.23). The particle-side lattice and its test left
  this list on 2026-12-05 (decision 21, rank 2r); the reference-side lattice and the fused reductions stay here.
- The accelerated mode (TF32, NAX).
- New profiling runs of SIMPLE.
- A single process that owns the GPU and serves every part. It is decided only after the toys' multi-process
  timings show how well parts share the GPU.
- Compilers other than gfortran (the parity plan's section 4 stands for them). Linux and CUDA left this list on
  2026-11-26 (decision 19).

## 6. Keeping this note current

When an item closes, its row gains the commit and the report's path, and the next row's "depends on" is
checked. A ruling is written into its decision here and applied in the plan it names in the same change. A
new item enters only with a rank and an owning plan.
