# PCG assembly, reference preparation and a connected hybrid workflow

Status, 2026-12-22. Parts [A](mlxf_hybrid_workflow_batch_a_report.md) and
[B](mlxf_hybrid_workflow_batch_b_report.md) were committed in `719123c` and `4121792`.
The second Blackwell visit supplied the missing profile. The ceilings for Phases 1 and 2
fall below decision 38's 1.05 threshold using the recorded seconds. See [Progress](#8-progress) for the rounding at the threshold.
The maintainer retired the prototype before the remaining Phase 4 assessment.
[Decision 29](../planned/mlxf_roadmap.md#4-decisions-and-rulings) closes this work without claiming that run.

Original request, 2026-11-29. Hans requested this next-batch plan with the existing accuracy
requirements unchanged.
Amended the same day after Hans's read in the M5 session ("I agree, please update the plan accordingly"):
decisions 15 to 18 are ruled and change the order of the work, the insertion route, what is reported beside
the one-process chain, and add a hold with a bar for each optimization and time boxes. Decisions 19 and 20 are
proposed. Where an earlier decision or a phase's text differs from decisions 15 to 18, they stand. How this
batch's results cross to SIMPLE, and what SIMPLE's runs in flight change here, is
[the two repositories' note](../planned/mlxf_simple_crossings.md). From here on this plan is written in the M5 session
(Hans, 2026-11-29: "We are writing the hybrid plan from here on the M5"); the M2 does its half of the phases
and its points come back through Hans.
Amended on 2026-12-01 for Part B's launch (decisions 29 to 37 of section 3, **ruled by Hans that day together
with decisions 24 to 28: "Rule as recommended"**): Part B launches after
[the toys' catch-up](mlxf_toy_catchup.md), from the commit that holds that plan's verified result; the padded-lattice entry of decision 21 is the catch-up's, on the
PCG toy; the file table and Phase 3's opening are corrected to the tree as it is.

Base: `872cbb4494d0f468c04025c3c928a95113784f46` for the sources; the commits after it up to Part A's launch
change documents and the benchmark records only, so Part A (run `mlxf_hybrid_a`, Phase 0, on the M5) launches
from the commit that holds this plan and records the base it got. On the M2 the worktree also contains the
owner's untracked `workflow_runs/`; preserve it. Record the implementation base and its diff before work
starts. Depends on the delivered workflow Parts A/B, the CPU insertion slabs, and the FFTW/M2
repairs (validated by their records and the November 29 measurements). Supersedes no numerical decision.
This batch owns the PCG/reference-preparation follow-ups and connected benchmark previously left outside
[the workflow plan](mlxf_cpu_gpu_workflows.md); that plan's historical results remain intact.

## 1. Why and priorities

The November 29 [M2](../../../benchmarks/M2_Nov29_26.md) and
[M5](../../../benchmarks/M5_Nov29_26.md) measurements show useful GPU acceleration in four workflows and
a faster CPU insertion. They also identify work outside the accelerated kernels:

| Priority | Observation, measured unless marked derived | Deliverable |
| --- | --- | --- |
| P0 | The reports use different CPU allocations, and pose's work grows with thread count. Reprojection's CPU and GPU stage boundaries account for memoization differently. | A pinned baseline, immutable correctness ledger, comparable stage groups and a checked connection contract. |
| P1 | GPU PCG `end_accum`: 0.1488 s on M2, 0.1057 s on M5; about 42–43% of summed profile-stage times (derived). | Faster assembly, beginning with host density statistics, preserving each sum's order and all PCG behavior. |
| P2 | GPU reference memoization: 0.1048 s on M2, 0.06265 s on M5. With `pad_fft`, about 80% of summed reprojection profile-stage times (derived). | Less preparation, allocation and layout-conversion work, with explicit ownership and cache invalidation. |
| P3 | GPU matching gains 10.55x/13.38x and pose 4.37x/4.95x on M2/M5; insertion ratios are 0.64/0.83. | An actual data-connected CPU/hybrid comparison, with CPU insertion and measured handoff costs. |

The table names the deliverables; decision 15 sets the order they run in: P0, a hold, P3, and then P1 and P2
in the order the connected profile gives them, each built only if it clears the bar frozen at the hold. The
table ranks P1 and P2 by their share of their own workflow, and a share of a standalone workflow says nothing
of an iteration: on the M5 they aim at 0.106 s and 0.063 s, beside a match pass of 0.52 s and a pose pass of
1.18 s with the GPU (the M5 report). Only the connected run says what an iteration is made of. Standalone
times are never added to claim a connected speedup. Neither report is a measurement of SIMPLE itself.

Evidence snapshots read when this plan was written:

- M2 report SHA-256: `9bc27c1b8106b6aff607d4bfb0b09f8afa2235868e8019e5309075fba3249d32`.
- M5 report SHA-256: `9686dca4914bb4ea8dbd13ca7a7bd87d460de909a9d260b503ccd6c32c87db55`.
- M2 raw records in `workflow_runs/BENCH`: MLX 0.32.4, FFTW 3.3.10, three parts of eight threads;
  PCG uses one part of 24. The M5 report uses three parts of ten, PCG one of 30. Obtain the M5 raw records
  for the implementation baseline; do not infer compiler, precision mode or actual kernel route from a headline.
- M5 CPU insertion spread is 24.42%, M5 CPU matching 9.80%, M2 GPU matching 7.13%. Preserve these observations;
  they are motivation for paired measurements, not grounds to reject a run automatically.
- Added 2026-11-29 from the M5 session (history entry of that day, the one-pass gather): the Release executable
  of `872cbb4` ran `reproject` again at three parts of ten. Its CPU pass took 0.665, 0.664 and 0.665 s where the
  M5 report has 0.845 s; the GPU pass agrees (0.150 against 0.144 s). The difference is not explained, so the M5
  report's `reproject` CPU row is not a baseline; Phase 0's repeat with its A/A control is. The M5's raw records
  behind its report are not on the M5 (the report is the summary alone). Timed apart at that setting, the CPU
  stage `vol_pad2ref_pfts_opt` is 0.465 s of gather and 0.123 s of setting and memoizing the references, whose
  copies one thread makes: decision 3's premise, measured.

## 2. Contract

The binding contract remains [binding_contract_policy.md](../../../docs/reference/binding_contract.md), including
the original design's decisions 8–9 (ownership/transfers), 12 (errors), 14 (one submitting thread), 15
(full precision), 29 (API scope), 39 (requests/arity), and 42 (real production baselines rather than an obsolete
proxy). The [toy policy](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/AI_notes/policies/toy_example_policy.md) and its host/glue/device boundary remain.

- No existing tolerance, ceiling, seed, fixture, oracle, precision mode, accumulation convention, stopping
  rule or expected failure is weakened. No recalibration of accuracy thresholds in Phase 0 or later.
- `MLX_ENABLE_TF32=0` throughout correctness and comparative performance work. Keep the repaired Metal
  multiply/add behavior. No fast-math, reduced-precision substitutes or nondeterministic atomic accumulation.
- PCG retains real64 host statistics and scalars, float32 vectors, its absolute/relative ridge definitions,
  floor/threshold formulas, support and envelopes, and current operator and preconditioner. Production cases
  still run exactly 2 and 5 iterations; the existing residual/step stopping cases remain tested separately.
- Existing byte-identity guarantees remain byte identity. Other comparisons keep the exact existing error
  metric, normalization and frozen bound; passing a looser family ceiling is insufficient.
- The installed library, generated bindings and dependency versions do not change. All implementation belongs
  to test toys, their existing owners, and the one test executable. No SIMPLE checkout or production data is
  required to run the connected benchmark. SIMPLE integration is a later, separately measured change.
- With the new benchmark unselected, existing workflow commands, sizes, work counts and output meaning remain.
  Optimized routines must reproduce the base's deterministic outputs; host-only execution creates no MLX array.
  No library call occurs inside an OpenMP region. Borrowed device views are evaluated before host access and
  remain live and immutable until the host team joins.
- Accuracy failures, nonfinite scientific outputs, malformed handoffs and failed/refused requested routes
  cause nonzero exit. Timing values never determine benchmark/CTest exit status.

### Frozen correctness ledger

Phase 0 copies the full named constants and their values to evidence and hashes the existing fixtures/oracles.
This table identifies owners, not replacement tolerances:

| Area | Unchanged requirements |
| --- | --- |
| PCG | All 16 `RECON_PCG_TOLERANCES` entries, using `frozen`, not `ceiling`; `PCG_LAMBDA`, density floor/sample fractions, envelope/support constants, solver options and stop reasons. Operator, spectra, ridge, RHS, preconditioner, iterates, residual histories and repeatability checks in `reconstructor_pcg`, `reconstructor_pcg_n32` and the solver testers. |
| Projection and references | `PROJ_FIXTURE_ERR`, `PROJ_BENCH_ERR`, `PROJ_CHAIN_ERR_HOST`, `PROJ_CHAIN_ERR_DEVICE`; existing section, dense-chain, repeatability, tile and parity tests. |
| Polar scoring and decisions | Existing `POLAR_SCORE_TOL`, `POLAR_SCORE_TOL_DEV`, `POLAR_CC_TOL`, `POLAR_CC_TOL_DEV`, oracle draw/selection checks and deterministic keyed draws. No replacing a decision check with a loss-only check. |
| Pose, used unchanged by P3 | Existing `CARTFT_*` objective/gradient/matrix, recovery, noisy-fixture and larger-fixture bounds; `CARTFT_SOLVE_TOL` keeps its current role. No new interpretation of it as a CPU/GPU endpoint tolerance. |
| Insertion | Current host/pull identity, batch-split and thread-count guarantees, gridding/adjoint oracle checks. Existing insertion defaults and algorithms are not retuned in this batch. |
| Workflow agreement | The base's `mode=agree` assertions and formulas remain, including already-established sums of route bounds. No new multiplicative safety factor for the connected chain. |

New connection checks use exact layout/count/identity checks where possible and existing stage-oracle bounds
on identical stage inputs. A whole-chain difference is never excused by inventing a larger endpoint tolerance.
Compare each backend's connected path with its own explicit reference composition; compare CPU/GPU stages on
the same captured inputs so an upstream discrete decision difference cannot conceal a downstream defect.

## 3. Decisions and proposed defaults

1. **Ownership and scope.** Keep PCG statistics in `reconstructor_pcg`; reference preparation in
   `polarft_calc`, `polarft_workspace` and `projector`; orchestration in one new host toy driver and one
   `bench_workflow` submodule. Reuse the existing builders, orientation records and reconstruction driver.
   No parallel numerical implementation hidden in the benchmark and no new installed API.
2. **P1 preserves order.** First profile the two statistics traversals, elementwise finalization, transforms
   and waits separately. Prefer parallelism over independent outputs. If shell sums dominate, prototype
   stable shell index lists: one owner per shell, visiting that shell's voxels in the original `m,k,h` order.
   Keep the native-shell `ceiling` classification for ridge scaling distinct from the padded-shell `nint`
   classification for floors. Do not replace either sum by OpenMP reductions or per-thread partial sums.
   Geometry may be cached by box/padding/support metadata; density values and sums are always recomputed.
   Validate invalid-density reporting outside the worker region, with no shared mutable error string.
3. **P2 measures equivalent work.** Retain existing rows and add `prepare_references_total` covering padded
   transform, expansion, projection, memoization and ready-to-score tiles. Also group projection plus
   memoization; CPU reference setters already flush memos during the projection stage. Do not interpret the
   existing approximately 67x projection row as an isolated equivalent-work gain.
4. **P2 candidates, in order.** Measure allocation/packing, ring transforms, tile construction, evaluation
   and copies. Reuse owned buffers/plans, remove proven redundant layout materializations, and preserve device
   sections/memos until their consumer is done. Optimize unchanged-reference reuse only as a separately
   reported case: each primary timed pass updates references and pays the corresponding rebuild cost.
   Cache validity includes every input that affects the cached value, including reference generation/parity,
   dimensions/band, route, objective and tile configuration. A setter or failed preparation cannot leave a
   stale cache marked valid. A new packing kernel is considered only after profiling and the 30% rule below.
5. **A real connected chain.** The named suite is `hybrid`. One common seeded fixture supplies two initial
   half maps and particles with persistent IDs, parity, CTF, noise and weights. The chain is reference
   preparation -> matching/assignment -> pose refinement -> CPU raw insertion -> PCG assembly/solve -> next
   iteration's half maps. Matching's selected reference and in-plane rotation initialize the actual pose;
   pose outputs control the actual insertion. No stage substitutes a fresh standalone fixture.
6. **Validate the insertion/PCG boundary first.** Today's insertion workflow returns `(N/2+1,N,N)` packed
   grids; PCG consumes raw `(N+1,2N,2N)` grids for native box N. The insertion uses a factor-4 numerator
   convention while the PCG fixture states factor 8. Neither resizing the packed arrays nor multiplying a
   result by an unexplained constant is a valid connection. P0 must specify and check the native/padded
   coordinate scale, frequency support, numerator/CTF normalization, shifts, parity and Hermitian packing
   against the existing gridding and reconstruction oracles. Extend the toy's request/driver for the padded
   raw form only if that mapping is established; the old entry/default stays identical. Never density-correct
   or deapodize the raw accumulators before PCG. An unresolved mathematical mismatch blocks P3, not P1/P2,
   and is reported with a minimal case rather than covered by a new tolerance.
7. **One process initially, fixed global work.** The first connected benchmark runs one process, using the
   total requested CPU allocation: a requested `3x8` becomes `1x24`, `3x10` becomes `1x30`, as PCG already
   does. The report shows both settings. It measures computation and CPU/device handoffs, not distributed
   part-file assembly. Multi-process connected execution is outside this batch; standalone `3x8`/`3x10`
   measurements remain for context. Do not present the new number as a full distributed SIMPLE iteration.
8. **Connected sizes and iterations** (proposed workload choices, not accuracy limits): `small` uses native
   box 64, 256 particles total, 1,000 references per half and the existing small match band/ring dimensions;
   `bench` uses native box 160, 6,000 particles total, 2,500 references per half and the existing bench band.
   Counts are independent of threads. Each pass contains two connected iterations; the second uses the first's
   reconstructed references. Run 2-iteration PCG and 5-iteration PCG as separately labelled cases, not as two
   solves added to one purported production iteration. Freeze the fixture seed (proposed 6000), particle
   subsets and tie policy before the first candidate run. A tiny box-8 fixture with 64 particles and 32
   references supplies inexpensive connection tests; its band/layout are checked against existing oracles
   before use. Fixture amendments are recorded before any optimization, never selected to make a failure pass.
9. **Modes and CLI.** Proposed launcher: `scripts/run_workflow.sh hybrid nparts=3 nthr=8 size=bench
   pcg_iters=2 mode=both out=<fresh-dir>`, with `pcg_iters=2|5` legal only for this suite. Its executable entry
   is `test=bench_workflow suite=hybrid mode=cpu|hybrid|agree`. CPU uses the host routes throughout; hybrid
   explicitly uses the kept GPU routes for preparation/matching/pose/PCG and the host route for insertion.
   `both` pairs CPU and hybrid. Report the actual route at each stage and reject a silently substituted route
   for a claimed GPU timing. Do not change existing suites' `gpu` label or add `hybrid` to `all` in this batch.
10. **Timing boundary.** Time both complete iterations, including resetting the starting maps for a repeat,
    changed-reference preparation, transfers, CPU insertion, PCG and final evaluated host maps. Fixture
    generation and one-time JIT warm-up are outside; report cold setup separately. Reuse capacities/plans
    honestly while rebuilding changed values. Record total pass and per-iteration wall time, fixed work counts,
    per-stage routes and one separate profile pass with evaluation boundaries. Profile-stage sums are not the
    headline and asynchronous time is never charged to whichever later stage first happens to wait.
11. **Measurement matrix.** Reproduce the standalone `pcg` and `reproject` settings on M2 (`3x8`, PCG `1x24`)
    and M5 (`3x10`, PCG `1x30`), at `small` and `bench`. Run the connected CPU/hybrid cases at `1x24` and
    `1x30`, with identical work across machines; add `1x8` on both as a common-allocation comparison.
    Primary acceptance is per-machine base/candidate, not a chip-generation ratio. Never reuse pose's old
    thread-scaled work counts as fixed-work evidence.
12. **Sampling and retention.** Launch immediately and record machine state; no load wait, foreign-job veto,
    discarded-because-busy status or quiet retry. Use the current workflow's warm-up and nine timed passes,
    preserving every pass and its current headline aggregation. Pair base/candidate invocations twice,
    interleaved; use the existing 2.3% spread trigger for one third invocation, retaining all results.
    Record an unchanged-code A/A control before judging candidate changes. High spread makes a performance
    claim inconclusive, not incorrect. A second implementation of the same operation needs measured speedup
    greater than 1.30 under the repository rule; ordinary simplifications need a demonstrated benefit with
    no unexplained regression. These are engineering retention decisions, never timing assertions in CI.
13. **Memory and reproducibility.** Record commit plus dirty patch/source hashes, executable hash, build
    type/flags, compiler, MLX/mlx-c/FFTW, OS/chip, effective team sizes, TF32 mode, seeds, dimensions, counts,
    route, load and all samples. Record live allocations, allocator cache, process footprint and observed
    machine memory pressure separately. Summed per-process peaks are not simultaneous physical memory.
    Repeated passes must not grow retained live state; test `new`/`kill`, reference changes and failed rebuilds.
14. **No new CTest process.** Add tiny deterministic checks under `unit_kernels` and larger/thread-stress
    checks as named-only sub-suites in the same executable. Keep `MLXF_CTEST_BUDGET` at its base value (13).
    No test depends on timing, load, available core count or the existence of the owner's benchmark files.

Ruled by Hans on 2026-11-29 ("I agree, please update the plan accordingly", on the M5 session's four points):

15. **The order: P0, a hold, P3, then the optimizations the connected profile ranks.** Replaces the order
    "P1 and P2, then P3" of section 1 and of the phase list. The phases keep their numbers and their content;
    they run 0, 3, then 1 and 2 in the order of their stages' seconds in the connected hybrid pass at `bench`
    (the larger first), then 4. A driver runs its phases in the order it is given and cannot reorder them, so
    the batch is three runs, each from the commit that holds the previous one's verified result: **Part A**
    (Phase 0, which ends in the hold of decision 18), **Part B** (Phase 3), **Part C** (Phases 1 and 2 in the
    ranked order, each under decision 18's bar, then Phase 4). Phase 0's checks of the P3 interfaces stand as
    written. Why: P1 and P2 were ranked by standalone shares; the connected pass is the only measurement of
    what an iteration is made of, and it may rank a third stage above both.
16. **The insertion's route is measured in the setting it runs in.** Amends decisions 5 and 9, which fix CPU
    insertion. That choice rests on three processes sharing the GPU (M5: 0.228 s on the CPU route against
    0.326 s, page 13); in one process of 30 threads the GPU's deterministic pull was the faster (0.412 against
    0.497 s), and the connected chain is one process (decision 7). So `suite=hybrid` takes `insert=cpu|gpu`,
    legal for this suite only, default `cpu` (SIMPLE's setting, several parts). The one-process report times
    the chain with both routes and names the route of every number; neither is called the hybrid without its
    route. The pull gives the host route's bits, so the handoff contract of decision 6 is checked once on the
    host form and by identity on the device form. The parts' phase of decision 17 runs `insert=cpu`.
17. **The parts' phase is reported beside the one-process chain.** Amends decision 7, whose one process
    stays the connected benchmark and its correctness contract. Matching and pose refinement gain more when
    parts share the GPU than in one process (M5: 10.1 against 14.0 times, and 3.1 against 5.0), so a number
    at one process of 30 threads understates what SIMPLE's setting gives, and it is the one that will be
    quoted. The report therefore also carries **the parts' phase**: reference preparation, matching, pose
    refinement and insertion of the same fixed work, cut into `nparts` shares and run as `nparts` processes of
    `nthr` threads on one go file (`scripts/run_parts.sh`, as the standalone workflows run), CPU and hybrid,
    timed from go to the last exit, at three of eight on the M2 and three of ten on the M5. Each part prepares
    all the references, as a SIMPLE part does. The parts hand nothing to each other and nothing to the PCG:
    the transfer of accumulators between processes stays out of scope, and no iteration time is composed from
    the parts' phase and a one-process PCG without the table saying that it is composed.
18. **A hold after Phase 0, a bar for each optimization, and time boxes.**
    - **The hold.** Part A ends with Progress holding the profiles of `end_accum` and of the reference
      preparation in their parts, the A/A spreads on both machines, the handoff table, and every question
      that blocks P3. Hans rules there: the insertion to PCG mapping (decision 6), decisions 19 and 20, and the
      two thresholds below, which are frozen before any candidate is built.
    - **Measured out.** After Part B, an optimization phase is built only if its ceiling on the connected
      hybrid pass at `bench` is at least 1.05 (*guessed*; the ceiling is the pass's seconds over the pass's
      seconds less the part of the stage the phase could remove, read from the profile pass on the machine
      where it is larger). Below it the phase ends with the Progress entry "measured out" and no source edit.
    - **Kept.** A candidate that replaces today's code is kept if the complete operation it serves
      (`end_accum`; `prepare_references_total` with the first score that uses the references) takes at least
      10 % less time and the gain exceeds twice that operation's A/A spread, on both machines, with no stage of
      the connected pass slower beyond its spread (*guessed*, on the precedent of SIMPLE's `f32_pcg`, decision
      6). A second code path beside today's needs the repository's 1.30 on the complete operation, its extra
      preparation and memory included. Otherwise the candidate is removed and recorded with its mechanism.
    - **Time boxes** (*guessed*; Part B of the workflows overran its timing box of 150 minutes by 37): Phase
      0 four hours a machine; Phase 3 sixteen hours and its timing matrix three hours a machine; an
      optimization phase six hours; Phase 4 three hours a machine. A box that is reached is written into
      Progress with what is left; the run finishes the step in hand, and stops for a ruling if what is left
      needs more than half the box again.

Proposed in the M5 session, to be ruled at the hold:

19. **The CPU route's reference setting belongs to P2.** `vol_pad2ref_pfts_opt` on the host route copies each
    section through a double-precision temporary into the staging, one section at a time on one thread, and
    memoizes every 64 (0.123 s of the stage's 0.59 s on the M5 at three of ten, *measured*). P2's words ("less
    preparation, allocation and layout-conversion work") cover it; "unrelated CPU-baseline tuning" (section 6)
    could be read to exclude it. *Recommended: in scope,* because the comparison's CPU side is weak there by
    the toy's own doing (SIMPLE writes the gather straight into its reference array), and a weak baseline
    flatters the hybrid. The bits of the memos must not move.
20. **Phase 0 measures how the CPU routes' transforms are planned.** The toys plan every FFTW transform with
    `FFTW_ESTIMATE` (`mlxf_test_fftw`: the same algorithm in every process). SIMPLE plans with `FFTW_MEASURE`
    in production and with `FFTW_ESTIMATE` only under a fixed seed, and its run `f32_pcg` found the PCG's
    transforms 4.2 times slower under the estimate at box 128 on the dell (*measured* there, in SIMPLE; crossing
    10 of [the two repositories' note](../planned/mlxf_simple_crossings.md)). The CPU routes of `pcg`, of `reproject`'s
    `pad_fft` and of `pose`'s `set_ref` are mostly transforms, so every CPU/GPU ratio that rests on them may
    flatter the GPU by a factor nobody has measured on a Mac. Phase 0 times the padded cube's transform pair at
    the `bench` and `small` sizes under both plans, on both machines, in a scratch build. *Recommended:* if the
    measured plan is faster beyond the A/A spread, the CPU routes plan as SIMPLE's production does (measured,
    with the estimate kept for the identity tests, which need one algorithm in every process), ruled at the
    hold, and the standalone `pcg` and `reproject` rows of page 13 are measured again before anything is
    compared with them.

Ruled by Hans at the hold on 2026-11-29 ("As recommended", on the four decisions as the M5 session laid them out
after both machines' halves of Phase 0; the last Progress entries before Part B's hold the numbers):

21. **The insertion reaches the PCG through a padded-lattice entry** (closes decision 6; Part A's H1 and H2).
    The accumulators cannot be handed over by reindexing, so the insertion toy gets a second entry that deposits
    where the PCG's lattice oracle does: coordinate 2 (h, k, 0) R; the full disc h² + k² ≤ (N/2)², each Friedel
    mate its own pixel; three taps a dimension, wrapping modulo 2N; packed (N+1, 2N, 2N), with no conjugate
    fold. It is checked plane by plane against `oracle_recon_lattice` (`mlxf_oracle_recon_pcg`) at N = 8, 16
    and 32. The numerator is deposited with the PCG's stated factor, so nothing is multiplied at the handoff.
    The old entry, its default and its bits stay (the insertion's identity set shows it). The entry is the
    host route's only: **`insert=gpu` is refused in `suite=hybrid` with its reason** ("no pull exists for the
    padded lattice"), which leaves decision 16's second route unmeasured and said so in every table; a padded
    pull is a second code path, proposed after Part B under the 1.30 rule, never built inside it.
22. **The timed CPU passes plan their cube transforms by measurement** (closes decision 20). *Measured:* the
    CPU `pcg` pass is 6 to 11 % faster on the M5 and 7 % on the M2 with `FFTW_MEASURE` on the padded cube's two
    plans, and `reproject` is not shown to move on either. `bench_workflow` takes `plan=estimate|measure`,
    default `estimate`; `scripts/run_workflow.sh` passes `plan=measure` to its timed invocations and writes the
    plan into every record, and takes `plan=estimate` to repeat an earlier record. The agreement modes, the
    identity set and every unit test keep the estimate, which is the one algorithm in every process. The choice
    travels in the plan's specification from the benchmark's configuration: no module-level state and no
    environment variable. Only the padded cube's two plans change; the one-dimensional plans made on a
    caller's buffer stay estimated, since a measured planning overwrites its arrays. A measured planning is
    made before its arrays hold data and outside every timed pass; its seconds are reported apart (*measured*
    1.1 to 4.2 s for the first planning of a process at `bench`).
23. **The two bars are frozen, and a comparison is judged inside a bracket** (closes decision 18's
    thresholds). Frozen as decision 18 states them: 1.05 on the connected hybrid pass at `bench` for a phase to
    be built; 10 % and more than twice the operation's A/A spread, on both machines, for a replacement to be
    kept; 1.30 for a second code path. *Measured:* on the GPU routes at `bench` the spreads are at most 3.3 %
    on both machines; the CPU `reproject` pass has two states 20 to 25 % apart on both machines, cause not
    found. So a base and a candidate are compared only as base, candidate, base in one window. A bracket whose
    two base invocations differ by more than 5 % (*guessed*) judges nothing: it is kept in the record and one
    more bracket is run; a second such bracket makes the comparison inconclusive (decision 12's word), never a
    pass or a fail. Where the pass has the two states, the operation's own stage row is read beside it.
    Decision 19 is ruled with these: the host route's reference setting is in scope under P2.

Set in the M5 session for Part B, each standing as recommended and open to the review (Part A's report, "What
else blocks P3", gives the smallest case of each):

24. **One image a particle, both forms from it** (handoff edge 3). The common fixture of decision 5 makes each
    particle once, as one real image of box N: the phantom's projection at the particle's pose and shift, its
    CTF, its seeded noise. The pose's Cartesian form is that image's transform; the matching's polar section is
    sampled from the same transform. Neither form is generated from the phantom a second time. *Check, frozen
    before the first chain run:* at box 16 and 32, for one particle of each parity, the polar section against
    the image's direct transform at the same sample points (`mlxf_oracle_dft`, double precision), within the
    interpolation bound the projection fixture already has (`PROJ_FIXTURE_ERR` where the kernel is the
    projector's; otherwise the bound is measured once at box 16, written into Progress as *measured* with its
    margin, and frozen before box 32 is run). Fixture generation is outside the timed region (decision 10).
25. **Planes from posed particles** (edge 5). The chain's insertion planes are CTF·X and CTF² of the particle's
    Cartesian form, with the pose's shift applied in the plane and the pose's rotation as the plane's
    orientation, in the existing `fplane_type`. The seeded random planes of `suite=insert` stay that suite's.
    *Check:* with noise off and the true poses, two half maps reconstructed through decision 21's entry and the
    PCG agree with the fixture's phantom within the reconstruction fixture's existing bound; the planted
    "skipped pose-to-insertion update" of Phase 3's step 4 fails it.
26. **The map's scale is a convention fixed once, never a fit** (edges 1 and 8). No rescaling on the Euclidean
    route (ruling). With noise off, CTF off and the true poses, the amplitude of the PCG's map over the
    phantom's (least squares inside the support) is measured at N = 32 and 64, at 2 and at 5 iterations. The
    numerator's convention is the one whose ratio is nearest 1; it is exact (a power of two, H2) and is
    written into the fixture, and what remains is reported, not corrected. **Stop** (section 7, second item)
    if the ratio at N = 32 and at N = 64 differ by more than 10 % (*guessed*): a scale that depends on the box
    is a missing normalization, and no constant may cover it.
27. **Shifts and the pose's start** (edge 4). A particle enters matching with its current shift estimate: zero
    in the first iteration, the pose's refined shift in the second, applied to its polar section by the polar
    toy's existing shift of a particle section. Matching searches no shift (the 3D strategies have none). The
    pose starts at R_start = blockdiag(Mᵀ(irot), 1) R_ref with that shift (H5, exact on the oracles). The
    fixture's true shifts are drawn as the pose fixture draws them today. If the polar toy has no entry that
    shifts a particle's section, matching runs unshifted in both iterations and the report says so; no new
    numerical routine is written for it.
28. **The pull's identity gets its unit gate.** The insertion tester asserts what it prints today: 0 words of
    the pull differ from the host route's (`mlxf_toy_reconstructor_tester`); a planted one-word difference is
    shown to fail it.

Set on 2026-12-01 for Part B's launch after [the toys' catch-up](mlxf_toy_catchup.md), and **ruled by
Hans that day together with decisions 24 to 28 ("Rule as recommended")**, all fourteen as written. Where one of
them differs from an earlier decision or from a phase's text, it stands.

29. **Part B launches from the caught-up toys.** Its base is the commit that holds the verified result of the
    catch-up's Part B (and with it K9's three parts and the two M5 runs before it); the run records the base it
    got. The frozen correctness ledger of section 2 is captured again at that base, in Phase 3's first step,
    and is the ledger Part B and Part C are judged by: the catch-up changes host sums, and a calibration it
    moved by its decision 9 is in that capture. The chain's stages are decision 5's; the continuous polar
    solves (`shift`, `joint`, `view`) are not in it.
30. **Decision 21's entry is the PCG toy's `accumulate_batch`** (amends 21). The padded-lattice entry is not a
    second entry of the insertion toy: it is the mirror of SIMPLE's `reconstructor_pcg%accumulate_batch`, which
    the catch-up builds and checks against `oracle_recon_lattice` at N = 8, 16 and 32 (its decisions 6, 20 and
    21). Part B calls it and adds no entry. The chain's insertion stage is therefore the PCG object's
    accumulation of the posed planes, on the host route; the gridding toy's insertion, its pull and
    `suite=insert` are untouched and are not a stage of the chain. `insert=gpu` stays refused in `suite=hybrid`
    with decision 21's reason. What Part B checks itself: the pixels taken from Part A's fixture planes through
    the entry (49 and 197 at N = 8 and 16, *exact*), and that the entry's two forms (the particle by particle
    loop and the batch walk) hand the chain the same bytes at the chain's team.
31. **Decision 22's key, narrowed** (amends 22 and Phase 3's opening). `plan=` is accepted by the suites that
    own a cube plan (`pcg`, `reproject`, `pose`, `hybrid`) and refused with its reason by the others. "Bit for
    bit under `plan=estimate`" means: the identity set, the outputs of `mode=agree` and the deterministic lines
    of a record (counts, digests, outcomes) are the base's; a record's seconds are not compared. The summary
    keeps records of different `plan=` and of different `pcg_iters=` apart, as it keeps `form=` apart today.
32. **Decision 12's third invocation is void.** No invocation is repeated because of its spread; every one is
    kept, and a comparison is a bracket of decision 23 (the test environment policy and the launcher run no
    third invocation since the Blackwell followers).
33. **Decision 24's fixture stands on the fixtures that exist** (amends 24). The polar continuous solve's
    fixture (`mlxf_polar_cont_fixture`) already makes a particle once on the pose fixture's volume and gives the
    polar and the Cartesian calculator each its form of it. The common fixture is built the same way, through
    the oracles' public interfaces, and adds what the chain needs beyond it (seeded noise, the two halves, the
    particles' IDs); a second generator of the same particle is not written. Decision 24's check and its freeze
    are unchanged.
34. **Decision 27 names its entry.** The polar toy's one entry that shifts a particle is
    `polarft_calc%shifted_ptcl_terms`, which returns shifted terms and stores no shifted section. If the
    matching's dense scores cannot take their particle through it without a new numerical routine, decision
    27's last sentence applies: matching runs unshifted in both iterations, and the report says so.
35. **Decision 28 is carried out by the catch-up** (its decision 28, on the M5): the catch-up changes where the
    host route runs slabs, so the gate belongs with that change. Part B confirms that the assertion is in the
    insertion tester at its base and passes; it edits nothing for it.
36. **The tree at Part B's base, where this plan's text is older.** FFTW is optional since `d8f270a`:
    `suite=hybrid` joins the workflows that need it (`needs_fftw`) and skips with the diagnosis where it is
    absent, as they do. `projector_chain` runs in its unit area and is not named-only. The launcher has eight
    workflows and one that runs as one process (`pcg`): the hybrid mode joins both lists (decisions 7 and 17).
    The M2's half is `scripts/hybrid_phase3/`, in the form of `scripts/hybrid_phase0/`.
37. **Decision 2 stands, with SIMPLE's form known.** SIMPLE sums the density statistics in per-thread partial
    sums reduced in thread order, so its bytes depend on the team; the toy keeps its serial order as a declared
    difference (the catch-up's decision 5). P1 remains an order-preserving assembly whose bytes do not depend
    on the team, and Part C's report says what of it SIMPLE could take.
38. **The second machine of the bars is the Blackwell host, not the M2** (Hans, 2026-12-03, after Part B's read:
    "I am not sure we should be optimizing based on the old M2. What about the Blackwell? That is more important
    than the M2"; then "Yes, amend"). Amends decisions 18 and 23 where they say "the machine where it is larger"
    and "both machines", decision 15's trigger of Part C, and the phases' exits that name the M2.
    - **Built.** An optimization phase is built when its ceiling on the connected hybrid pass at `bench` is at
      least 1.05 on the M5 or on the Blackwell host. The ceiling is read from the chain's parts profile
      (`scripts/hybrid_phase3/step_profile.sh`; `tables.sh` prints both ceilings), on the card at the second
      visit of [the Blackwell plan](../planned/mlxf_cuda_blackwell.md) (its decision 28). The M2's ceiling builds nothing.
    - **Kept.** A candidate is kept when the complete operation it serves takes at least 10 % less time, the gain
      above twice that operation's A/A spread, on the machine whose ceiling called for the phase, and no stage of
      the connected pass is slower beyond its spread on the other of the two. Both are measured in a bracket
      (decision 23). The 1.30 for a second code path stands. *The controller's reading of "in the M2's place",
      open to Hans's read:* decision 18 asked the gain of both machines; here the machine that did not call for
      the phase must only not lose, since a host-side gain on an x86 host need not show on the M5, and the other
      way round. Changes go into the common path and are validated on both backends
      ([the backend policy](../../policies/backend_consistency_policy.md)); the bar authorizes no fork.
    - **The M2.** It runs the gates: a second Apple GPU, compiler and FFTW installation, which found two defects
      on 2026-12-02. Its half of Phase 3 is optional and judges nothing; where it is run its tables are kept.
      Phase 1's team checks run at the M5's teams and at the Blackwell host's (2, 4, 8 and its one process).
    - **Where the bars stand on 2026-12-03.** On the M5, P1 is 1.047 and P2 1.034 (Part B's report): neither is
      called for there. Part C therefore waits for the card's profile. If both are under 1.05 there too, Phases 1
      and 2 end with the Progress entry "measured out" and no source edit, and Part C is Phase 4 alone. A stage
      the card's profile ranks above both (decision 15) is reported, as the host insertion is on the M5, and is
      Hans's to propose.
    - **Why.** CPU-only machines and the new Macs come first, NVIDIA second (Hans, 2026-11-28); the M2 is
      neither, and the one thing its half could change is to lift P1 over the bar because its cores are slower
      (`end_accum` 0.157 s against the M5's 0.106 with the GPU, Part A). On a card the GPU's stages are another
      share of the pass, the host is x86 and bytes cross a bus: its ranking is not known, and it is the second
      opinion production needs.
    - **What the kit lacked.** Part B's `scripts/hybrid_phase3/` ran the chain, the parts' phase and the brackets
      but not the parts profile the ceilings are read from (the run made the M5's with a tool of its own), and it
      recorded the machine with macOS's commands. Added in the M5 session on 2026-12-03: `step_profile.sh` in the
      half, the ceilings in `tables.sh`, Linux's machine and card state in `timed.sh` and `tables.sh`, the CUDA
      prefix and `sha256sum` in `build_exes.sh`. Tested on the M5 (below, Progress); never run on a card.

## 4. Implementation phases and exits

Run order (decision 15): Phase 0 and the hold; Phase 3; Phases 1 and 2 as the connected profile ranks them,
each under decision 18's bar; Phase 4. The phases below are in their numbered order, not in run order.

### Phase 0 — Baseline and connection design, P0

1. Preserve dirty files and pin the implementation tree. Build Debug/Release with warnings as errors; run
   the common gate, current agreement modes, the deterministic identity set and off-state check. Retain a
   base executable for paired comparisons. Capture the frozen correctness ledger before any numerical edit.
2. Repeat the November 29 PCG/reprojection workloads, retaining raw records and A/A spread. Instrument only
   diagnostic/profile passes for statistics, memoization and layout costs. Verify the instrumentation leaves
   outputs and unprofiled timing boundaries intact. Do not rerun unrelated benchmark sweeps.
3. Write a handoff table in Progress: producer, consumer, shape/kind, scale, lifetime, parity/ID semantics and
   check for every P3 edge. In particular, independently test the padded raw-accumulator mapping, polar/Cartesian
   particle representations, and reference/rotation-to-pose mapping. Reuse existing primitives before adding
   a connector. Record any necessary fixture-generation code outside the timed region.

**Exit:** base gates and existing failures recorded; immutable ledger/evidence hashes saved; command lines
verified; profile costs attributed; every connection either supported by a checked mapping or explicitly
blocking P3. P1/P2 may proceed while a P3-only scientific question remains unresolved.

### Phase 1 — PCG assembly, P1

1. Implement the simplest measured improvement in the existing owner. Separate geometry caching from
   density-dependent statistics. Preserve sum order, empty-shell fallback, invalid-density behavior, ridge,
   floors, cutoffs and finalization ordering. Keep private scratch per object, never global or per invocation
   when capacity is unchanged. Account for any cached index-list memory and its construction time.
2. Compare base/candidate assembly intermediates on identical accumulators, including sparse/empty shells,
   invalid values and absolute/relative ridge. Check one thread and teams 2, 4, 8, 24 on M2 and 2, 4, 10, 30
   on M5 outside CTest's team cap. Repeat to exercise races. No MLX call inside a host team.
3. Re-run PCG operator/solver suites, both fixed iteration counts and existing stopping cases. Measure complete
   `end_accum` and complete PCG passes, including cold construction, not only the statistics loop.

**Exit:** existing gates unchanged and passing; serial and deterministic identities preserved; all intermediate
and refusal checks pass; paired before/after times and memory on both machines recorded. Retain an improvement
or record a negative result and remove the failed candidate. No numerical requirement moves to obtain speed.

### Phase 2 — Reference preparation, P2

1. Add comparable grouped profile rows without changing legacy row meanings. Separate device ring transforms,
   packing/materialization, evaluation and allocation. Identify changed-reference versus unchanged-reference
   costs before choosing an optimization.
2. Reuse storage and eliminate redundant conversions in the existing lifecycle. Maintain the generation and
   parity contract. Test a changed map in either half, a changed section/band/tile/objective/route where supported,
   repeated unchanged preparation, partial reference updates, refusal followed by recovery, and `kill`/`new`.
3. Compare projected sections, ready-to-score reference contents, dense scores and keyed decisions with the
   base. Run the existing host/device projection-chain checks and their oracles at frozen bounds. Measure the
   entire preparation path and the first score using those references, so work cannot disappear into the consumer.

**Exit:** valid cache behavior demonstrated by positive and planted stale-cache cases; existing identities and
oracles pass; complete preparation/first-use time and memory recorded on M2/M5. Changed references stay inside
the primary timing. Retain a justified improvement or document the failed hypothesis without a new code path.

### Phase 3 — Connected benchmark and handoff checks, P3

Part B runs this phase on the M5. Before step 1, in this order, each with its check passing before the next:
the ledger captured at the base (decision 29) and the pull's gate confirmed there (decisions 28 and 35); the
planner's key (decisions 22 and 31), shown to leave the identity set, the agreement outputs and every record's
deterministic lines as they are under `plan=estimate` and to pass the agreement modes under `plan=measure`; the
padded-lattice entry at the chain's planes (decisions 21 and 30); the common fixture with both forms of a
particle (decisions 24 and 33); the planes from posed particles (decision 25); the map's scale (decision 26). A check that cannot pass is a stop of section 7, written up with its
smallest case. Time boxes (decision 18): sixteen hours for the phase, three more for its timing matrix.

1. After the P0 handoff contract passes, implement the host driver and its workflow adapter using existing
   class APIs. Validate an explicit, unoptimized composition first and retain its outputs as a same-backend
   regression reference alongside independent oracle checks. The reference is not the sole correctness oracle.
2. Exercise both parities and actual assignments/refined poses. Feed raw CPU insertion outputs into PCG and
   the resulting maps into iteration two. Check IDs, counts, shapes, finite values, iteration outcomes,
   reference generations and output sensitivity at each edge. Run CPU-only without an MLX allocation;
   require a real Metal route for the hybrid measurement.
3. Add the named launcher/summary support. Keep PCG's iteration counts separate, work fixed, the single-process
   limitation visible, and setup/copies/waits in the declared timing. Record all scientific failures through
   `mlxf_test_utils` and propagate them through the shell exit status.
4. Plant and remove: stale second-iteration references; swapped parity; a skipped pose-to-insertion update;
   a corrupt raw accumulator; a wrong padding/normalization mapping; a nonfinite map; and an unexpected graph
   fallback labelled as a fused run. Each must fail its specific check, not merely a downstream timeout.

5. The timing matrix, after the last source edit, Release, on the M5: the chain at `bench` and `small`, CPU
   and hybrid, `pcg_iters=2` and `5`, at one process of 30 threads and of 8 (decision 11); the parts' phase of
   decision 17 at three of ten; and the standalone `pcg`, `reproject` and `pose` rows of page 13 again under
   `plan=measure`, each beside its `plan=estimate` row in one window (decision 22). Page 13 takes the new
   standalone rows, and nothing else of it changes in this phase.
6. The M2's half as one command with arguments, as `scripts/hybrid_phase0/run_half.sh` is, under
   `scripts/hybrid_phase3/`: the report gives the command lines for three of eight and one of 24, and Hans runs
   them at work.

**Exit:** a single command executes an actual CPU/hybrid data chain, whose two iterations and every handoff are
checked; all negative controls fail as intended; the two modes run equal work; GPU results observed on M2 and
M5; complete timing and memory reports exist. Concatenated standalone timers cannot satisfy this exit. Part B's
own exit is this one on the M5, with the M2's observation named as what is left; the report ranks the stages of
the connected hybrid pass at `bench` by their seconds and gives each of P1 and P2 its ceiling against the 1.05
bar (decision 18), which is what Part C is launched from.

### Phase 4 — Integration assessment and handover

Run the final matrix after the last code change. Attribute gains separately to P1, P2 and changed connection/
lifetime behavior. Preserve raw records, negative results and the immutable base. Report actual routes, counts,
stage boundaries, precision and peak-memory definitions with the tables. Record remaining CPU-baseline warnings
and variability; do not remove either to make the comparison stronger.

**Exit:** Debug/Release and static gates pass, accuracy ledger unchanged, both-architecture evidence complete,
and the report identifies what can be transferred to SIMPLE, where its real I/O/distributed assembly still
needs measurement, and whether any proposed optimization failed. Update algorithm pages only with measured
results. Implementation delivery is not production-SIMPLE validation.

## 5. Validation and acceptance

| Phase | Change type | Required correctness evidence |
| --- | --- | --- |
| 0 | Measurement/instrumentation only | Unchanged outputs; recorded baseline gates and accuracy ledger. |
| 1 | Order-preserving numerical implementation | Base/candidate identity where established; exact shell counts and classifications; unchanged PCG oracle/iterate/history/stop checks; multi-thread stress. |
| 2 | Lifetime/layout optimization | Exact moved data and same-backend deterministic outputs; unchanged projection/scoring oracle gates; stale-cache, parity and recovery controls. |
| 3 | Additive driver, fixture and representation handoffs | Independent mapping checks, existing stage bounds on common inputs, same-backend reference composition, dataflow controls and nonzero failure exits. |
| 4 | Measurement/documentation | Both architectures at the final source fingerprint; no missing required validation described as complete. |

Common gate after implementation changes: format touched Fortran with both repository formatters;
`scripts/check_tree.sh`; Debug/Release builds with `MLXF_WERROR=ON`, zero warnings and the fast gate;
`unit_kernels` (with `projector_chain`), the relevant named-only `reconstructor_pcg_n32` and `cartft_calc_n64`,
and the new connection/thread checks; `scripts/check_toy_offstate.sh --exec`; affected `bench_workflow mode=agree` cases.
Use the actual built executable path, not an older installed binary. Run relevant CPU-only MLX and no-FFTW
refusal cases, retaining the missing-FFTW diagnosis. Test timings are not acceptance assertions.

Keep new correctness cases small enough for the existing process/time budget; large box-160 measurements
and unrestricted-team checks stay named-only. A numerical failure is investigated before timing resumes;
no tolerance change, fixture removal, reduced iteration count or silent fallback can satisfy this plan.

Performance outcomes are measured benefits, negative results, or inconclusive comparisons. They do not change
correctness verdicts. For a proposed second code path, evaluate the existing greater-than-30% retention rule on
the complete affected operation with paired samples, including its extra preparation and memory. Do not keep
an architecture-specific branch merely to hide a regression without evidence supporting that branch.

## 6. File table

Paths below are relative to the repository. A new file is marked new; conditional rows authorize only the
stated need. The last column lists every phase by its number (a run's fence reads the numbers, not ranges).
An implementation run adds a specific row before a necessary adjacent edit and records why.

| Files | Purpose | Phase |
| --- | --- | --- |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg.f90` | Statistics, owned geometry/scratch, unchanged assembly semantics. | 0, 1 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg_mlx.f90`, `mlxf_toy_reconstructor_pcg_workspace.f90` in the same folder | If profiling requires an existing assembly wait/lifetime improvement. | 0, 1 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg_tester.f90`, `mlxf_toy_reconstructor_pcg_tester_solve.f90` in the same folder | Intermediate, failure and thread checks; existing assertions retained. | 1 |
| `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `mlxf_toy_polarft_memo.f90`, `mlxf_toy_polarft_memo_mlx.f90`, `mlxf_toy_polarft_workspace.f90`, `mlxf_toy_polarft_workspace_lifecycle.f90` in the same folder | Owned reference preparation, invalidation and layout. | 0, 2 |
| `src/test/toys/polar/mlxf_toy_polarft_core.f90`, `mlxf_toy_polarft_core_mlx.f90` in the same folder | Added in Phase 0: the profile rows of `vol_pad2ref_pfts_opt`, which lives here (the host gather apart from the setting of the references; the device projection's graph, its wait and the sections' placement). | 0 |
| `src/test/toys/projector/mlxf_toy_projector.f90` and its existing host/glue implementations, if needed | Padded-transform plan/buffer lifetime only; enumerate exact files before editing. | 2 |
| `src/test/toys/projector/mlxf_toy_projector_tester.f90`, `src/test/toys/polar/mlxf_toy_polarft_calc_tester.f90` | Changed-reference, parity, lifecycle and downstream-score checks. | 2 |
| `src/test/toys/mlxf_toy_hybrid_cycle.f90` (new), `mlxf_toy_hybrid_cycle_tester.f90` (new) in the same folder | Host orchestration with explicit owned state; connection checks. | 3 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg_tester.f90` | Decision 30's two checks of the padded-lattice entry at the chain's planes. The entry itself and the pull's gate are the catch-up's: Phase 3 edits neither the gridding reconstructor nor its tester. | 3 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | The driver's line where the seam's tester lists the toys' modules. | 3 |
| `test/offstate/mlxf_offstate_exec.f90`, `test/offstate/CMakeLists.txt` | The driver's host half in the project without MLX (the CPU-only chain allocates nothing of MLX): its sources and its line of the table; nothing else. | 3 |
| `AI_notes/policies/toy_example_policy.md` | The driver as a toy: what it mirrors, what is its own. | 3 |
| `scripts/hybrid_phase3/` (new: `run_half.sh`, `README.md`, `hybrid_phase3.inf`, and the helpers it needs in the form of `scripts/hybrid_phase0/`) | The M2's half as one command with arguments. | 3 |
| `src/test/framework/mlxf_test_fftw.f90`, `mlxf_test_fftw_tester.f90` in the same folder | The planner's choice for the cube plans (decision 22; `new_cube` already has five dummies, so it does not travel as a sixth) and its test; nothing else of the module. | 3 |
| `src/test/toys/recon/mlxf_toy_reconstructor_pcg.f90`, `src/test/toys/projector/mlxf_toy_projector.f90`, `src/test/toys/cartft/mlxf_toy_cartft_calc.f90` | The three owners of a cube plan: only to pass decision 22's planner choice to the plans they make. | 3 |
| `scripts/run_parts.sh` | Only if the parts' phase of decision 17 needs a key passed through to the executable. | 3 |
| `src/test/oracles/mlxf_oracle_hybrid_fixture.f90` (new) | Common seeded physical inputs and independent representation checks, built as `mlxf_polar_cont_fixture` is (decision 33); no copying implementation output into expected data. | 0, 3 |
| `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_pcg.f90`, `mlxf_bench_workflow_reproject.f90` in the same folder | Comparable profile groups, context and connection dispatch. | 0, 1, 2, 3 |
| `src/test/bench/mlxf_bench_workflow_pose.f90` | Only to pass decision 22's planner choice from the benchmark's configuration to the pose toy. | 3 |
| `src/test/bench/mlxf_bench_workflow_hybrid.f90` (new) | Thin workflow adapter, fixed work, full timing boundary and actual route record. | 3 |
| `src/test/framework/mlxf_test_defs.f90`, `mlxf_test_registry.f90` in the same folder | Additive workload/request records and suite registration only; existing numerical constants are frozen. | 3 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | Named hybrid mode, one-process allocation, paired records, grouped rows and correct per-run caption. | 0, 3 |
| `scripts/toy_seam.txt`, `src/test/toys/toys.inf`, `src/test/bench/bench.inf`, `src/test/oracles/oracles.inf`, `AI_notes/specification/code_base_map.md` | New driver ownership, mirrored interfaces and generated inventory. | 3 |
| `scripts/toy_mirror.txt` | Phase 0: the ledger's addition lines of the profile inquiries (rule `mirror`); Phase 3: the new driver's mirrored interfaces. | 0, 3 |
| `docs/algorithms/09_pcg_reconstruction.md`, `docs/algorithms/07_projection_and_insertion.md`, `docs/algorithms/README.md`, `README.md` | Measured methods, connection boundaries and runnable command. | 4 |
| `docs/algorithms/13_cpu_and_gpu.md` | Phase 3: the standalone `pcg`, `reproject` and `pose` rows measured again under `plan=measure` (decision 22), and how the CPU routes plan; Phase 4: the connected results. | 3, 4 |
| `AI_notes/policies/test_environment_policy.md` | Describe the added named benchmark and its failure/timing semantics. | 3, 4 |
| `AI_notes/notes/completed/mlxf_hybrid_workflow_batch.md` | This plan: Progress, and a row of this table added before a necessary adjacent edit. | 0, 1, 2, 3, 4 |
| `AI_notes/notes/planned/mlxf_roadmap.md`, `AI_notes/notes/README.md`, `AI_notes/history/` | Priority, index and history: written in the M5 session, never by a run. | controller |
| `AI_notes/notes/completed/mlxf_hybrid_workflow_batch_a_report.md` (new) | Part A's report: the base, the profiles, the A/A spreads, the handoff table, the transforms' planning, the questions for the hold. | 0 |
| `AI_notes/notes/completed/mlxf_hybrid_workflow_batch_b_report.md` (new) | Part B's report: the checks before the chain, the chain and its controls, the timing matrix on the M5, the ranking of the stages with P1's and P2's ceilings, the M2's command lines. | 3 |
| `AI_notes/notes/completed/mlxf_hybrid_workflow_batch_report.md` (new at delivery) | One final report, with measurements, deviations and remaining work. | 4 |

Out of scope: `src/core`, `src/defs`, generated bindings, upstream MLX/FFTW changes, existing oracle formulas,
accuracy-constant edits, SIMPLE production changes, scientific method/selection changes, PCG solver redesign,
GPU insertion redesign, CUDA performance claims, multi-process connected IPC, and unrelated CPU-baseline tuning.
No new policy/skill rules or global flags are introduced by this plan.

## 7. Stop conditions and non-waivable checks

- A required numerical bound, identity, seed, stopping rule, normalization or precision mode would need to
  change: stop that candidate and preserve the reproducer. This request authorizes no accuracy relaxation.
- Padded insertion cannot supply the PCG operator's stated raw inputs under the existing mathematical
  conventions: stop P3 and state the missing decision. Do not replace it with a separately seeded PCG solve.
- A connected stage ignores its predecessor, or its timed region excludes necessary preparation/transfer:
  fix the driver before reporting a connected speedup.
- A required oracle/correctness gate fails on the base: record and diagnose it; do not redefine the gate.
- A file or library/API change crosses the stated ownership/scope: update the plan before proceeding; a
  scientific or installed-API change requires a separate decision.
- Missing M5 access does not block M2 implementation, but dual-architecture validation remains open until
  the same final source is observed there. No simulated or CPU-only run stands for a Metal test.
- Insufficient memory invokes the existing capacity guard and a recorded unmet case, never silently smaller
  work. Load or another job is not a stop condition.

Non-waivable: the existing frozen accuracy requirements; independent oracle checks; current identity and
repeatability promises; finite scientific results; diagnosed failures; ownership/leak tests; host-only
off-state; one submitting thread; actual-route evidence; and nonzero correctness-failure exit status.

## 8. Progress

### 2026-12-22 — Decision 38 applied to the second Blackwell visit

**Phases 1 and 2 measured out.** The M5 ceilings in Part B were 1.047 and 1.034.
For Blackwell use the hybrid profile at 48 threads in the
[second visit's table](mlxf_cuda_blackwell_report_2_phase3_tables.txt),
lines 507–555, measured at `20c2cf1`. The [table script](https://github.com/hael/mlx-fortran/blob/443c8c06ea478ebade5d9214b7d7f44bc48f3d49/scripts/hybrid_phase3/tables.sh)
divides the profile pass by that pass less the time of the operation.

| Operation | Seconds removed from 14.27947 s | Recomputed ceiling | Printed |
| --- | ---: | ---: | ---: |
| PCG assembly | 0.679469 | 1.049961 | 1.050 |
| Reference preparation | 0.635240 | 1.046557 | 1.047 |

Compare before rounding to three decimals. Neither reaches 1.05. These are calculations
on the archived profile, with no new timing or source change. Matching led that profile
at 5.834829 s, followed by pose and insertion at about 3 s each. The [second report](mlxf_cuda_blackwell_report_2.md)
records the original hardware and load. Phase 4 has no final matrix or handover report here.

### Original run record

- 2026-11-29, planning on M2 Ultra at `872cbb4`: inspected both dated reports, M2 raw records, current workflow
  and toy owners, the parent plan/report, and accuracy constants. Corrected three planning premises: pose
  work is thread-scaled; host reference memoization is charged partly to projection; standalone gridding
  accumulators cannot be handed directly to padded PCG. No implementation or benchmark rerun in this task.
  The owner's untracked results are preserved. Planning checks passed: `scripts/check_tree.sh`
  (`/tmp/mlxf_hybrid_plan_2026-11-29_static.log`), local link resolution and diff whitespace checks. Both
  benchmark-report hashes still match the evidence above. Only the plan, roadmap, index and history changed.
- 2026-11-29, amended in the M5 session at `1408fda` after Hans's read: decisions 15 to 18 ruled (the order
  P0, hold, P3, then the ranked optimizations, as three runs; the insertion's route measured in its setting;
  the parts' phase beside the one-process chain; the hold, the two bars and the time boxes), decisions 19 and
  20 proposed for the hold, the M5 session's `reproject` measurements added to the evidence. No phase text was
  rewritten: where it differs from decisions 15 to 18, they stand. No implementation and no benchmark rerun.
- 2026-11-29, M5 session, launch preparation of Part A (Hans: "Commit the plan files and go on Phase 0"): the
  base line and the file table brought to the form the run's fence reads (phases listed by number; the plan's
  own row; Part A's report; the roadmap, the index and the history left to the M5 session). Decision 20's
  measurement runs in Phase 0 on that go; what follows from it, and decision 19, are ruled at the hold. The
  M2's half of Phase 0 starts from the same commit when Hans starts it at work.
- **2026-11-29 12:20 to 13:30 EST, Part A (run `mlxf_hybrid_a`), Phase 0 on the M5 Ultra** (macOS 27.2.1, 30 cores
  (10 "Super", 20 "Performance"), 96 GB; Homebrew GCC 16.2.0, CMake 4.5.1, MLX 0.32.4, mlx-c 0.8.0, FFTW 3.3.11
  with `fftw3f_threads`; `MLX_ENABLE_TF32=0`). Base `9badaae4bc645c7fd4f2ff8618d3c6ef579f7861` (the commit that
  holds this plan; its sources are `872cbb4`'s), working tree clean at the start. Evidence is under
  `/Users/hael/agent_runs/mlxf_hybrid_a/scratch/keep` (written `keep/` below); every directory of raw records has its
  manifest `keep/records/SHA256SUMS.<dir>`. The time box of four hours from the first build (12:21) was not reached.
  - **Files changed.** The plan (this entry; the file table: a row for `mlxf_toy_polarft_core.f90` and
    `mlxf_toy_polarft_core_mlx.f90`, phase 0, because `vol_pad2ref_pfts_opt`, whose parts the profile times, lives
    there; `scripts/toy_mirror.txt` split from the phase-3 row into its own row, phases 0 and 3, because rule
    `mirror` needs an addition line for each new profile inquiry). `scripts/toy_mirror.txt` (seven addition lines).
    `src/test/bench/mlxf_bench_workflow.f90`, `_pcg.f90`, `_reproject.f90`; in `src/test/toys/recon/`
    `mlxf_toy_reconstructor_pcg.f90`, `_pcg_mlx.f90`, `_pcg_workspace.f90`; in `src/test/toys/polar/`
    `mlxf_toy_polarft_calc.f90`, `_core.f90`, `_core_mlx.f90`, `_memo.f90`, `_memo_mlx.f90`, `_workspace.f90`,
    `_workspace_lifecycle.f90`. No file
    under `src/core`, `src/defs` or `build/gen`; no new file in the repository.
  - **What the instrumentation is.** A new key of `bench_workflow`, `profile=parts` (modes cpu and gpu), runs one
    more pass after everything the record already holds has been read (the existing profile pass, its rows, the MLX
    peak and cache): each stage ends evaluated, the toy times the parts inside its stages, and the record gains lines
    beginning with `parts ` (never `stage `, so `workflow_summary.py` reads none of them). Without the key nothing of
    the run changes: the toys' profile flags are off and every added statement is under them. PCG
    (`reconstructor_pcg%set_profile`, `%profile_seconds`): `end_accum` as `stats_ridge` and `stats_floors` (the two
    traversals of the density), `elementwise` and `transforms` (the host route's loops and its three FFTW
    executions), `graphs` (the device graphs built on the host), `wait_density` (with the right-hand side's graph
    before it), `wait_rhs`, `wait_precond`, `wait_kernel` (the device route's finalisation evaluated in three parts,
    under the profile only, through `reconstructor_pcg_workspace%eval_part`). Reference preparation
    (`polarft_calc%set_prep_profile`, `%prep_profile_seconds`, the device part through
    `polarft_workspace%set_prep_profile`, `%prep_seconds`): host route `gather`, `set_refs` (the sections' copy
    through double precision into the staging, less the flushes) and `flush_memos` (the memos' transforms of every
    flush, also those of `memoize_refs`); device route `project` (the projector hands its bank over evaluated),
    `wait_project`, `set_sections`, `wait_sections` (each bank evaluated again under the profile: about a microsecond,
    which shows nothing was pending), `ring_graph`, `wait_ring`, `tiles_graph`, `tail`, `wait_tiles`; and the grouped
    rows `parts prepare_references_total` (the pass's four stages: the padded transforms, the expansions, the
    projections, the memoization with the device's tiles) and `parts projection_and_memoize`. The clock is the
    toys' `system_clock` in seconds since the epoch: its quantum is about 1 microsecond (*exact*: the spacing of
    real64 there), so a part below it reads 0.
  - **Exit: base gates and existing failures recorded.** Debug and Release from scratch with `MLXF_WERROR=ON`, zero
    warnings, fast gate 13 of 13 on both (`scratch/logs/base_build_{Debug,Release}.log`); `scripts/check_tree.sh`
    passed (`scratch/logs/check_tree_base.log`); GPU devices 1 (`unit_core`); `mode=agree size=small nthr=10` of
    `insert`, `match`, `reproject`, `pose`, `pcg`: 4 of 4 assertions each (`keep/records/agree_small_base`); the
    identity set (14 invocations, status 0) and the off-state check passed (`keep/records/identity_base`). No failure
    on the base. Base executables, SHA-256: `keep/base/mlxf_test_exec_release`
    `b1f576551b12c1ff285bfe5a0b3a6d8ca8c4b6033b5889e33f1e6fb9a3dbccd5`, `keep/base/mlxf_test_exec_debug`
    `3a2ff6a4155e76dd1cd7780dee79b6a9612923ee69e1bf9f1e70695773229406`.
  - **Exit: immutable ledger and evidence hashes saved.** `keep/ledger`: `ledger_constants.txt` (every named constant
    of `mlxf_test_defs.f90` with its value, 242 lines, among them the 16 `RECON_PCG_TOLERANCES`, `PCG_LAMBDA`,
    `PCG_RHO_FLOOR_FRAC`, `PCG_RHO_SAMPLED_FRAC`, `PROJ_*_ERR`, `POLAR_*_TOL*`, `CARTFT_*`), the file itself,
    `other_tolerance_constants.txt` (59 tolerance, error, floor and ceiling constants of other test files),
    `fixtures_oracles.sha256` (21 files) and `base_sources.sha256` (281 files).
  - **Exit: command lines verified.** Step 2: `MLXF_TEST_EXEC=<exe> scripts/run_workflow.sh <pcg|reproject>
    nparts=3 nthr=10 size=<small|bench> passes=9 mode=both out=<dir>` (pcg runs as 1 x 30), through
    `keep/tools/step2.sh`, each step wrapped by `keep/tools/timed.sh` (uptime, `OMP_*`/`MLX_*`, `pmset -g therm`, the
    processes above 5 % CPU, before and after: the `.state` files). Steps 3 and 4: `keep/tools/step3_fftw.sh`,
    `step3_workflows.sh`, `step4_ab.sh`, `step4_parts.sh` (the parts' profile: `RUN_PARTS_BENCH=bench_workflow
    RUN_PARTS_SUITE=<wf> RUN_PARTS_UNIT=units scripts/run_parts.sh <exe> <nparts> <nthr> <dir> mode=<cpu|gpu>
    size=<s> passes=9 profile=parts`).
  - **Step 2, the November 29 workloads again** (`keep/records/step2_base`, 12:27 to 12:33, load 1.2 to 10;
    `mediaanalysisd` at 125 to 190 % CPU throughout, a system process, recorded and not touched). Seconds a pass,
    each invocation, the headline (median), the A/A spread (*measured*):
    `pcg` small CPU 1.104, 1.110 (1.107, 0.48 %), GPU 0.2549, 0.2466, 0.2647 (0.2549, 7.34 %); `pcg` bench CPU
    0.7780, 0.7775 (0.7778, 0.06 %), GPU 0.2564, 0.2505, 0.2575 (0.2564, 2.79 %); `reproject` small CPU 0.06555,
    0.06877, 0.06645 (0.06645, 4.91 %), GPU 0.01298, 0.01843, 0.02088 (0.01843, 60.9 %); `reproject` bench CPU
    0.6757, 0.6747 (0.6752, 0.15 %), GPU 0.1466, 0.1472 (0.1469, 0.41 %).
  - **The `reproject` CPU pass of 0.845 against 0.665 s.** Both states appeared in this one session, from the base
    executable: 0.675 s at 12:29 (step 2), 0.840 to 0.850 s at 12:59 to 13:02 (step 4, rounds B1 and B2), every part
    alike, `pcg` meanwhile unchanged (0.778 and 0.769 s). The slow state spends 73 to 77 user-seconds a part where
    the fast one spends 60 (`time -l` in each part's `time.log`), as did the run behind `benchmarks/M5_Nov29_26.md`
    (`~/agent_runs/mlxf_workflows_b/scratch/keep/phase14`: 72 to 77 user-seconds, every record line of context the
    same). So the difference is a state of the machine in which the threads of three processes of ten run the
    gather 25 % slower, not the code; which state (cluster placement, clock) was not found within the hour, and
    `pmset -g` shows low power mode off and no thermal warning (`keep/records/session_state_1255.txt`). Consequence:
    only interleaved pairs compare; a number from another half-hour is not a base.
  - **Step 3, decision 20's measurement.** Against FFTW alone (`keep/fftw_plan/fftw_plan_bench.f90`, the toys'
    planner calls: single precision, out of place, dimensions reversed, the team's threads; median of nine after a
    warm execution; `keep/records/step3_fftw`, 12:42 to 12:46). The pair r2c + c2r, seconds (*measured*): 128³ at 10
    threads estimate 1.73e-3, measured 1.69e-3 then 1.32 to 1.37e-3 in four fresh plannings; 128³ at 30 estimate
    1.52e-3, measured 1.29 to 1.32e-3; 320³ at 10 estimate 2.53e-2, measured 2.17e-2 to 2.86e-2 (five fresh
    plannings do not settle on one speed); 320³ at 30 estimate 1.156e-2, measured 0.99e-2 to 1.16e-2. A measured
    planning costs 1.1 s (128³, 10 threads) to 4.2 s (320³, 30) a plan; made again in the process with its wisdom, 0.3
    to 2 ms. In a scratch copy whose cube plans are `FFTW_MEASURE` (`scratch/src_measure`, only the two cube planner
    calls of `mlxf_test_fftw.f90`; executable `keep/fftw_plan/mlxf_test_exec_measure_release`), paired in step 4
    with the base in the same window: `pcg` bench CPU 0.7183, 0.7256, 0.7193, 0.7254 (0.722 and 0.7224) against the
    base's 0.7687 and 0.7687, 6.0 % less, the spreads 0.2 to 1.0 %; `end_accum` 0.1261/0.1251 against 0.1297/0.1295,
    `solve_2` 0.1777/0.1781 against 0.1891/0.1897, `solve_5` 0.4107/0.4126 against 0.4456/0.4431. `reproject`
    bench CPU 0.8373, 0.8374 against 0.8448, 0.8442 (within the spreads of 0.6 to 1.2 %; `pad_fft` 0.057 to 0.058 s
    on both). An earlier unpaired pair (`keep/records/step3_measure`, 12:47) agrees: 0.7395 and 0.6532 s.
  - **Step 4, the profiles** (`keep/records/step4_parts`, the instrumented executable, 13:02 to 13:06, two
    invocations each, the slowest part's seconds; the parts sum to their stages within 0.1 % for the PCG and 0.5 %
    for the references, the rest being the calculator's work between the parts). `end_accum` at bench, one
    process of 30: CPU 0.1321/0.1297 = stats_ridge 0.0462/0.0465 + stats_floors 0.0324/0.0328 + elementwise
    0.0167/0.0164 + transforms 0.0368/0.0340; GPU 0.1060/0.1061 = stats_ridge 0.0463 + stats_floors 0.0325 + graphs
    0.0001 + wait_rhs 0.0068 + wait_precond 0.0069 + wait_kernel 0.0134. At small (24 half maps): CPU 0.1497 =
    0.0305 + 0.0237 + 0.0416 + 0.0540; GPU 0.0852 = 0.0307 + 0.0238 + waits 0.0080, 0.0080, 0.0138. So the two
    serial traversals are 61 % (CPU) and 74 % (GPU) of `end_accum` at bench (*derived*). Reference preparation at
    bench, three processes of ten: CPU route `vol_pad2ref_pfts_opt` 0.731/0.734 = gather 0.610 + set_refs
    0.032/0.034 + flush_memos 0.095; `prepare_references_total` 0.794/0.804. GPU route: project 0.0158/0.0105,
    wait_project, set_sections, wait_sections about 2e-6 each, ring_graph 5e-5 to 7e-5, wait_ring 0.0323/0.0301,
    tiles_graph 6e-5, tail 1e-4, wait_tiles 0.0328/0.0273; `memoize_refs` 0.065/0.051, `prepare_references_total`
    0.130/0.126 (pad_fft 0.060/0.052 and expand_cmat 0.019/0.018 included). At small the shares are alike (GPU
    0.0124/0.0106 total, of it ring 0.004/0.003 and tiles 0.004/0.003; CPU gather 0.058 of 0.084). The parts pass
    differs from the profile pass by the added waits (GPU `end_accum` at small 0.085 against 0.074), never by work.
  - **Step 4, nothing else moved.** The identity set of the instrumented executable (first build,
    `keep/instr_v1/mlxf_test_exec_release`, `5c5719aca782b7c32ce9596ceed823bf7d22bee3e1bd18f7acedd16c136d9979`) equals the base's
    byte for byte, off-state check included (`keep/records/identity_instr`); the agreement modes pass and `pcg`'s and
    `reproject`'s print the same lines (`keep/records/agree_small_instr`); the maps with the profile on and off are
    the same bits on both routes at 2 and 5 iterations (`keep/handoff/h0_profile_bits.out`, box 64); Debug and
    Release with the final sources build without a warning and pass the fast gate (`scratch/logs/
    instr_build2_{Debug,Release}.log`), `check_tree.sh` passes, both formatters were run on the 13 Fortran files.
    Unprofiled passes, base (B) and instrumented (I) interleaved B I B I (`keep/records/step4_ab`, 12:49 to 13:02),
    headlines: `pcg` small CPU B 1.107/1.101, I 1.106/1.101; GPU B 0.2503/0.2493, I 0.2529/0.2511; `pcg` bench CPU B
    0.7687/0.7687, I 0.7671/0.7680; GPU B 0.2514/0.2516, I 0.2517/0.2515; `reproject` small CPU B 0.08352/0.08528,
    I 0.08438/0.08563; GPU B 0.01298/0.01276, I 0.01259/0.01293; `reproject` bench CPU B 0.8448/0.8442, I
    0.8316/0.8374; GPU B 0.1450/0.1469, I 0.1435/0.1451. Every I lies within the B pair's own range widened by its
    spread in the same window, the largest step 1.0 % (`pcg` small GPU, whose A/A spread is 1.9 to 7.3 %); against
    step 2's spreads, measured in the machine's fast state, `reproject` bench CPU's I is 1.2 % lower than B where step
    2's A/A was 0.15 %: lower, in the slow state, where the base pair itself spread 1.1 to 1.2 %.
  - **The review round, and the final executable.** An independent read of the diff found no statement with an
    effect on the unprofiled path and none that moves a number under the profile, and four slips on the profile's
    error paths, fixed: a failed profiled wait of the PCG now returns at once with its reason (before, the next
    statistics pass cleared the message), and the glue's own refusal is no longer overwritten (`profile_wait` takes
    a status); a failed profiled evaluation of the projected bank no longer goes on to place the sections, and the
    status of that evaluation can no longer stand in for the placement's; a comment that had slipped from
    `stage_seconds` is back above it; two comment lines rewrapped. The final executable
    (`keep/instr/mlxf_test_exec_release`, `fcc382fa6c91daceec744403979117e938077d1469bc94a7effe543cb6565fcd`), built
    from the final sources with the gate passing on Debug and Release (`scratch/logs/instr_build4_*.log`) and
    `check_tree.sh` passing, was verified again: the identity set equals the base's byte for byte
    (`keep/records/identity_final`), the agreement modes pass (`keep/records/agree_small_final`), the maps are the
    same bits with the profile on and off (`keep/handoff/h0_profile_bits_final.out`), and its unprofiled passes,
    interleaved with the base's B F B F at bench (`keep/records/step4_ab_final`, 13:20 to 13:27), are: `pcg` CPU B
    0.7668/0.7740, F 0.7691/0.7769; GPU B 0.2519/0.2516, F 0.2515/0.2515; `reproject` CPU B 0.8383/0.8455, F
    0.8434/0.8401; GPU B 0.1446/0.1463, F 0.1474/0.1459, each within the base pair's range and spread. One parts'
    invocation of each at bench with it repeats the profile's shape (`end_accum` 0.1294 CPU and 0.106 GPU, the parts
    summing to the stage). The profiles and the first A/B above are of the first build, whose profiled and
    unprofiled code differs from the final one only on those error paths.
  - **Step 5, the handoff table** (decision 5's chain; programs and outputs in `keep/handoff`, built by
    `build_prog.sh` against `scratch/build_Release`'s modules and the test objects; H1, H5 on the oracles alone).

    | Edge | Producer → consumer | Shape and kind | Scale and convention | Lifetime | Parity and identifiers | Check | State |
    | --- | --- | --- | --- | --- | --- | --- | --- |
    | 1 | fixture (iteration 1) or PCG maps (iteration 2) → reference preparation (`projector%new`, `set_rmat`, `pad_fft`) | (N, N, N) real32 per half | real-space map; its absolute scale is the PCG's (row 6) and the Euclidean objective reads it unscaled (ruling: no rescaling) | host array until `set_rmat` | half = parity; state 1 | shape, finiteness, generation | open: the map's scale against the particles' (P3 question 4) |
    | 2 | `vol_pad2ref_pfts_opt` + `memoize_refs` → matching (`polarft_calc` blocks) | memos (2nk, pftsz+1, nrefs) complex32; device tiles | as today | until the next setter; `ref_gen`, `ref_gen_tiles` | iref = (state − 1) nspace + i; `iseven` per half | existing projection-chain and polar tests | supported (existing) |
    | 3 | one particle image → polar section (matching) and Cartesian transform (pose) | (pftsz, nk) complex32; (box_crop) Cartesian | polar: signed CTF, k/σ² weights, shifts in box pixels in the reference's frame; pose: \|CTF\|, 1/σ², shifts in box_crop pixels in the particle's frame | per batch | persistent particle id, parity | none possible today | **blocking P3**: no code makes both forms from one image (the match and pose fixtures are separate) |
    | 4 | matching (ref, irot) → pose start | R (3, 3) real64, shift (2) | R_start = blockdiag(Mᵀ, 1) R_ref, M = `oracle_polar_frame(irot, nrots)`, i.e. ψ = 360° − (irot − 1) 360 / nrots; shift 0 (the 3D strategies search none), a shift map's shift u_ref enters the pose as Mᵀ u_ref scaled box_crop / box | per particle | reference index from `oris%ref` with its parity | `h5_inplane`: exact to 1e-15 for ψ on the grid of 48 rotations at 0, 7.5, 52.5, 150, 232.5°, the nearest rotation off it | supported on the oracles; the toys' conventions are the oracles' by their existing tests |
    | 5 | pose (R, shift) → insertion planes | `ori` rmat real32, planes `fplane_type` (CTF·X, CTF²) | the shift applied in the plane; CTF from the particle | per batch | eo from the particle | none possible today | **blocking P3**: the workflow's planes are seeded random numbers; no code prepares planes from posed particles |
    | 6 | insertion → PCG raw accumulators (decision 6) | insertion: packed (N/2+1, N, N) native grid; PCG: (N+1, 2N, 2N) padded lattice, complex32 + real32 | see H1, H2 below | until `end_accum` | per half | `h1_lattices`, `h2_numerator_scale` | **blocking P3**: not a reindexing (H1); the numerator's factor is an exact map scale (H2) |
    | 7 | insertion route `insert=gpu` (decision 16) → the same accumulators | as the host route's | the pull hands over the packed numerator and density in one copy | — | — | `bench_workflow suite=insert mode=agree`: 0 differing words of 811,008 (small) and 12,441,600 (bench) | supported for the native form; no pull exists for the padded form of row 6 |
    | 8 | PCG solve → next iteration's half maps (row 1) | (N, N, N) real32 per parity after the window | as row 1 | host | parity | finiteness, the solve's iteration counts | supported; scale open (row 1) |

    H1 (`h1_lattices.out`, double precision, one fixture plane): at N = 8 and 16, planes 1 and 2, the gridding oracle
    takes 64 and 220 pixels (k = −N/2 .. N/2 − 1, h² + k² ≤ (N/2)(N/2 + 1), k > 0 from the mate), the lattice oracle
    49 and 197 (the disc h² + k² ≤ (N/2)², each mate its own); the numerator's totals differ by 1.557 to 1.583, not
    2, and the density's by 0.742 to 0.837, not 1; reindexing the native density (h, k, l) to the padded (2h, 2k, 2l)
    with the best scale leaves a relative residual of 0.42 to 0.64, and 67 % of the padded density lies on voxels
    with an odd index, which no native voxel maps to (*measured*). The smallest case is N = 8, plane 1. H2
    (`h2_numerator_scale.out`, the PCG toy at N = 32): the numerator 2b and b/2 with the density unchanged give 2x
    and x/2 bit for bit on both routes at 2 and 5 iterations: the factor 4 against 8 is a map scale a connection can
    carry exactly; the density's geometry is what does not match.
  - **Rulings applied** (`spec/rulings.md`): decisions 15 to 18 as this plan holds them (Part A is Phase 0 alone and
    ends in the hold; nothing of Phases 1 to 4 was built); the PCG judged at 2 and 5 iterations only (H0, H2); no
    SIMPLE source was read, linked or copied, and no output names a time SIMPLE's.
  - **Decisions taken under delegation.** (1) The parts are timed in an extra pass behind a new key rather than
    inside the existing profile pass, whose rows, the record's other lines and the run's exit time thereby stay
    what they were (adding waits inside that pass would have changed its stages' seconds). (2) The file table's two
    additions above, within the phase's own scope. (3) The device parts are separated by evaluating intermediates
    apart under the profile only; shown not to move a bit (H0) and, on the polar route, to be no-ops (about a
    microsecond). (4) Step 3's scratch copy changes the two cube planners only: the memos' rank-1 plans can be made
    on the caller's buffers, which a measured planning would overwrite, and they are not decision 20's object. (5)
    The agreement modes at `nthr=10`. (6) The comparison of base and instrumented executables as run_workflow
    invocations interleaved B I B I, with the measured-plan executable after each I at bench, so that decision 20's
    pair shares the window. (7) The hunt for the 0.845 s stopped at about 25 minutes, once both states were in one
    session. (8) The raw records' SHA-256 are listed per directory in manifests (3,511 files); the report lists the
    manifests.
  - **What it means, in short.** On this machine the PCG's assembly is mostly two serial host traversals of the
    density (0.079 of 0.106 s with the GPU at bench), and the device's reference preparation is half ring transforms,
    half the packing of the tiles, the projection itself a tenth; the host route's reference setting is 0.126 s of
    its 0.73 s stage. Measured FFTW plans make the CPU `pcg` pass 6 % faster, not 4 times. The CPU `reproject` pass
    has two machine states 25 % apart within one session. The insertion's accumulators cannot be handed to the PCG
    by reindexing, so P3 waits on decision 6's ruling, on a common particle fixture and on plane preparation from the
    posed particles. Phase 0 is done on the M5; the M2's half and the hold remain.
- **2026-11-29, Part A fetched and reviewed in the M5 session.** The run's diff as delivered was rebuilt in a
  scratch copy: Debug and Release from scratch with `MLXF_WERROR=ON`, no warning, the static gate passing and the
  fast gate 13 of 13 on each. The read of the diff found nothing that touches a number or the unprofiled path, and
  four slips of layout, fixed here before the diff went into the checkout: two comment lines of 158 and 185
  columns rewrapped (`mlxf_toy_polarft_calc.f90`, `mlxf_toy_reconstructor_pcg.f90`); the parts' index constants
  written one a line, which also gives `mlxf_toy_polarft_calc.f90`'s existing constants their columns back (a
  line naming several constants makes the formatter drop the block's alignment); the two new components of
  `polarft_calc` aligned with their neighbours; the arms of the inner `select type` of
  `vol_pad2ref_pfts_opt_mlx` indented. No token changed. The checkout with these was rebuilt the same way (Debug
  and Release from scratch, no warning, static gate, 13 of 13 on each), and `bench_workflow` was run at `small`
  for `pcg` and `reproject` on both routes with and without `profile=parts`, and `mode=agree`: the `parts ` rows
  appear only with the key and sum to their stage (`end_accum` with the GPU 0.085075 of 0.085080 s), and the
  agreement modes pass 4 of 4. **Left as it is, noted:** the count of the device workspace's parts is written
  twice, `NPREP_WS` in the calculator and `prep_s(6)` in the workspace, since the calculator's parent module
  cannot import the workspace; the compiler holds the two to each other (the shapes are constant), and the shared
  home would be `mlxf_test_defs.f90`, the file of the frozen ledger. The static gate checks neither the arms of a
  `select` nor a comment's length; both checks are proposed, not added. **Not done:** the run's timings were not
  repeated here; they are the run's records under its `scratch/keep`.
- **2026-11-29, the M2's half of Phase 0 made one command** (M5 session; Hans: "what do you need me to run on the
  M2?"). The run's step scripts and its FFTW probe were outside the repository, with the M5's paths and thread
  counts written in. They are now `scripts/hybrid_phase0/`, with the machine's setting as variables:
  `scripts/hybrid_phase0/run_half.sh out=<dir outside the repository> nthr=8` exports the two pinned commits
  (`2edf95f` the base, `719123c` with the profile rows), builds the three Release executables and the probe, runs
  steps 2 to 4 and writes one text file, `PHASE0_TABLES.txt` in `out`, which is what comes back from the M2. The
  setting is given as arguments, as `run_workflow.sh` takes its own; the scripts read no environment variable of
  their own (the first form, with `K` and `NT` in the environment, was replaced on Hans's objection). **Run through on the M5
  at the M2's setting** (three parts of eight, `pcg` as one process of 24; 17:03 to 17:25 EST, 21.5 minutes; load
  1.2 before): all 50 timed steps returned 0. *Measured* there, at bench, in seconds a pass:
  - the base against the instrumented executable, unprofiled: `pcg` CPU 0.855 and 0.857 against 0.850 and 0.849,
    GPU 0.2514 and 0.2521 against 0.2504 and 0.2504; `reproject` CPU 0.758 and 0.774 against 0.757 and 0.763, GPU
    0.1450 and 0.1474 against 0.1473 and 0.1458. The profile rows cost nothing that shows when they are off.
  - **measured plans, `pcg` CPU:** 0.769, 0.777, 0.769 against the base's 0.852, 0.855, 0.857: 10 % faster at one
    process of 24 (6 % at one of 30 in Part A).
  - **measured plans, `reproject` CPU:** 0.929, 0.946, 0.955 against the base's 0.750, 0.758, 0.774: 23 to 25 %
    **slower**, in seven invocations against ten of the base and the instrumented executable, interleaved. The
    transform's own stage did not move (`pad_fft` 0.063 against 0.064); the time is in the references' stage
    (`vol_pad2ref_pfts_opt` 0.826 against 0.67 to 0.70), which makes no cube transform. The size is that of the
    machine's two states Part A met (0.845 against 0.665). **Corrected by the last Progress entry: the slow
    state is not the measured plans'.** As first written: here the slow state came with the executable that
    plans by measurement, and Part A's "unchanged" for `reproject` compared two runs that were both in it. The
    cause is not found; that the measured planning's threads change where the pass's threads then run is a guess,
    not a result.
  - against FFTW alone, the pair at 320: 0.0311 (estimate) against 0.0271 to 0.0306 (measured) at 8 threads,
    0.0138 against 0.0113 to 0.0116 at 24.
  **Repeated with the arguments' form of the kit** (17:45 to 18:09 EST, 23.6 minutes, 50 of 50 steps returned 0):
  the same pair of rows. `pcg` CPU with measured plans 0.757, 0.786, 0.800 against the base's 0.852, 0.855, 0.873
  (two of the three measured-plan runs needed a third invocation, spreads 2.7 and 4.6 %); `reproject` CPU 0.936,
  0.951, 0.956 against 0.759, 0.760, 0.763.
  **For the hold, decision 20:** the M5 session's agreement with the run's lean to measured plans is withdrawn
  until the M2's half shows the same pair of rows and the slow state's cause is known; a measured plan that is 10 %
  faster in one workload and comes with a pass 24 % slower in another is not a setting to adopt.
- **2026-11-29, the M2's half of Phase 0, and a correction** (M5 session). Hans ran
  `scripts/hybrid_phase0/run_half.sh out=$HOME/hybrid_phase0 nthr=8` on the M2 Ultra at work (24 cores, 192 GB,
  macOS 26.7.3, GCC 16.2.0, mlx-c 0.8.0, FFTW 3.3.10; checkout `11449a4`; 18:19 to 18:52 EST) and brought the
  directory back. All 50 timed steps returned 0; the builds had no warning. Its text records are kept on the M5
  under `~/agent_runs/mlxf_hybrid_a/scratch/keep/m2_3x8/`. **The M2 was not quiet:** in the 100 recorded states
  the other processes above 5 % of a core sum to a median of 4.3 cores (1.2 to 7.6: security agents, a backup, a
  screen-sharing encoder), against 0.2 on the M5. The CPU passes use all 24 cores, so the M2's CPU spreads are an
  upper bound. Everything below is *measured* on the M2 at bench unless marked, in seconds a pass.
  - **Baseline** (base executable): `pcg` CPU 1.526, GPU 0.3496; `reproject` CPU 1.700, GPU 0.2014. The morning's
    record (`benchmarks/M2_Nov29_26.md`) had 1.567 and 0.3506, 1.406 and 0.2034: three of the four agree within
    3 %, and the `reproject` CPU pass is 21 % slower than in the morning.
  - **A/A spreads** (decision 18), over steps 2 and 4: `pcg` bench CPU 0.05 to 0.92 %, GPU 0.72 to 3.3 %; `pcg`
    small CPU 0.09 to 2.9 %, GPU 0.04 to 2.4 %; `reproject` bench CPU 0.45 to 7.5 % and one of 24.9 % (invocations
    1.667, 1.393, 1.740), GPU 0.16 to 1.7 %; `reproject` small CPU 0.10 to 8.3 %, GPU 0.46 to 4.9 %.
  - **Base against instrumented, unprofiled:** `pcg` CPU 1.541 and 1.514 against 1.519 and 1.517, GPU 0.3481 and
    0.3472 against 0.3481 and 0.3468; `reproject` CPU 1.652 and 1.667 against 1.676 and 1.651, GPU 0.2019 and
    0.2031 against 0.2021 and 0.2027. No cost that shows.
  - **`end_accum`:** CPU 0.226, of which the two serial density traversals are 0.108 to 0.110 (48 %; 61 % on the
    M5); with the GPU 0.156 to 0.157, of which they are 0.117 to 0.119 (75 %; 74 % on the M5).
  - **Reference preparation, host route:** `vol_pad2ref_pfts_opt` 1.51 and 1.58: gather 1.19 and 1.13, set_refs
    0.045 and 0.041, flush_memos 0.28 and 0.43. Setting and memoizing are 0.32 to 0.47 of a pass of 1.61 to 1.69,
    so decision 19's ceiling on the pass is 1.24 to 1.41 here (derived; 1.18 on the M5), from two invocations on a
    busy machine.
  - **Reference preparation with the GPU:** `prepare_references_total` 0.189 and 0.191: wait_tiles 0.047 to
    0.061, wait_ring 0.036 to 0.044, project 0.019 to 0.021.
  - **Measured plans** (decision 20): `pcg` CPU 1.434, 1.417, 1.418 against the base's 1.526, 1.541, 1.514, 7 %
    faster, beyond spreads under 1 %. `reproject` CPU 1.691, 1.735, 1.686 against 1.700, 1.652, 1.667: no
    difference beyond its spread. Against FFTW alone, the pair at 320: 0.0500 against 0.0470 to 0.0505 at 8
    threads, 0.0272 against 0.0242 to 0.0251 at 24.

  **The correction.** The entry above read the M5's `reproject` CPU loss of 23 to 25 % as coming with the
  measured-plan executable (14 slow invocations of 14 against none of 20, in two run-throughs). A direct test on
  the M5 after the M2's file came (19:02 to 19:06 EST, `reproject` at bench, `mode=cpu`, the same executables)
  moved it: the base at three parts of eight ran at 0.973 and 0.966, and the measured-plan executable at 0.769 and
  0.759, then 0.771 and 0.772. So **the slow state is the machine's, not the plans'**, on the M5; it holds for
  both invocations of one call and has now been seen with either executable. The M2 shows the same two states in
  the same pass (1.37 to 1.45 in the morning and one 1.393 in the evening, against 1.62 to 1.74), about 20 %
  apart. With OpenMP's wait policy set to passive the pass was fast in four calls of four on the M5 (0.778, 0.768,
  0.766 at three of eight; 0.688 at three of ten), and with the default in three of four; that is too few to call
  the policy the cause. The cause is not found. The records are under
  `~/agent_runs/mlxf_hybrid_a/scratch/keep/m5_reproject_states/`.

  **For the hold, as it stands after both halves:**
  - *Decision 20.* Measured plans make the CPU `pcg` pass 6 to 11 % faster on the M5 and 7 % on the M2, and are
    not shown to change `reproject` on either. The M5 session's withdrawal above is itself withdrawn: the run's
    lean (measured plans for the timed CPU passes, the estimate for the identity tests) stands as the
    recommendation.
  - *Decision 18.* On the GPU routes at bench both bars are above the spreads on both machines (at most 3.3 %).
    On the `reproject` CPU pass they are not: the two states are 20 to 25 % apart on both machines, far above the
    1.05 bar. Recommendation: keep both bars; judge only on pairs bracketed by a base invocation before and
    after, and discard a bracket whose two base invocations differ by more than 5 %; for the `reproject` CPU pass
    judge the operation's own stage row beside the pass.
  - *Decision 19.* The ceiling is larger on the M2 (1.24 to 1.41 derived) than on the M5 (1.18), which
    strengthens "in scope under P2"; it is judged on the pass that has the two states, so the bracket rule above
    applies to it first.
  - *Decision 6 and what P3 lacks:* unchanged from Part A's report; the M2's half adds nothing to them.

  **Not done:** the cause of the two states; a quiet M2 run.
- **2026-11-29, the hold ruled; Part B's launch preparation** (M5 session). Hans, on the four decisions as laid
  out after both halves: "As recommended". Written into section 3 as decisions 21 (the padded-lattice entry;
  `insert=gpu` refused in the chain until a padded pull exists), 22 (measured cube plans for the timed CPU
  passes, by the key `plan=`, the estimate kept for identity and agreement) and 23 (the two bars frozen, the
  bracket of base, candidate, base, and decision 19 in scope under P2). Decisions 24 to 28 are the M5
  session's, for what Part A found P3 to lack (one image a particle with both forms from it; planes from posed
  particles; the map's scale as a convention fixed once, with its stop; shifts and the pose's start; the pull's
  unit gate): each stands as recommended and is open to the review. Phase 3 gained its order before step 1, the
  timing matrix (step 5), the M2's half as one command with arguments (step 6) and Part B's own exit. The file
  table gained `mlxf_test_fftw.f90`, the three owners of a cube plan, `run_parts.sh` (conditional), page 13
  for Phase 3 and Part B's report. **Not launched:** the checkout holds another session's uncommitted work in
  files Part B edits (`mlxf_bench_workflow.f90`, `run_workflow.sh`, `workflow_summary.py`, `mlxf_test_defs.f90`,
  `mlxf_test_registry.f90`), one of them with an untracked companion; Part B launches from the commit that holds
  that work and this plan, on Hans's go, as run `mlxf_hybrid_b` (its four files are prepared under arun's
  `runs/`).
- **2026-12-02 from 21:51 EST, Part B (run `mlxf_hybrid_b`), Phase 3 on the M5 Ultra** (macOS 27.2, 30 cores, 96 GB;
  Homebrew GCC 16.2.0, CMake 4.5.1, MLX 0.32.4, mlx-c 0.8.0, FFTW 3.3.11 with `fftw3f_threads`; `MLX_ENABLE_TF32=0`).
  Base `871e045233d3471631d8d86693502e63d6247a48`, the working tree clean at the start. Evidence is under
  `/Users/hael/agent_runs/mlxf_hybrid_b/scratch/keep` (written `keep/` below), logs under `scratch/logs`. The time
  box of decision 18 runs from the first build, 21:51. Builds: hand-configured trees `scratch/build_{Debug,Release}`
  (`keep/tools/build.sh`: `-DBUILD_TESTS=ON -DFORTLS=OFF -DMLXF_WERROR=ON`, `-j 12`, the fast gate, install).
  - **Step 1, the base and its ledger (decision 29).** Debug and Release from scratch, no warning, fast gate 13 of 13
    on both (Release 32.3 s, Debug 63.5 s with the gate's note that 60 s is exceeded: the slower state since the
    outage the rulings record; `scratch/logs/base_build_{Debug,Release}.log`); `scripts/check_tree.sh` passes
    (`scratch/logs/check_tree_base.log`); GPU devices 1 (`unit_core`). `mode=agree size=small nthr=10` of the nine
    workflows (`null`, `insert`, `match`, `reproject`, `pose`, `pcg`: 4 of 4 assertions each; `shift`, `joint`,
    `view`: 6 of 6; `keep/records/agree_small_base`). The identity set (14 invocations, status 0, and the polar
    host table) and the off-state check (status 0) pass (`keep/records/identity_base`; built from
    `scratch/src_base`, a copy of the base sources checked against the ledger's hashes, since the off-state program
    builds from the source tree and the checkout already held step 3's first edits). One record of each of the nine
    workflows at `small`, `mode=cpu` and `gpu`, one part of 10 threads, one pass, all status 0, and its deterministic
    lines (`keep/records/records_small_base/*/deterministic.txt`: every line but seconds, clocks, bytes and load).
    The frozen correctness ledger captured at this base (`keep/ledger`, `keep/tools/ledger.sh`): every named
    constant of `mlxf_test_defs.f90` with its value (297 lines, continuation lines joined: `RECON_PCG_TOLERANCES`
    has 17 entries at this base, the catch-up's `accumulators` gate beside the 16 the plan names, `PCG_LAMBDA`,
    the density fractions, `PROJ_*_ERR`, `POLAR_*_TOL*`, `CARTFT_*`), the file itself, 72 tolerance, error, floor,
    ceiling, bound, margin and limit constants of the other test files, the SHA-256 of 34 fixtures, oracles and
    golden files, and of the 358 tracked sources outside `doc/`; manifest `keep/ledger/SHA256SUMS` (its own SHA-256
    `7e0fee85d395b21e7009acb05e826c073749307f813ae99b5336d18516ed3dd3`). The base's Release executable:
    `keep/base/mlxf_test_exec_release`, `3e6a33894a6c6c76db527fc659f35859532f6dfde9e8f00353d1cde40e06355c`. No
    failure on the base. Load at 21:58: 5.35 (the run's own jobs), no thermal warning.
  - **Step 2, the pull's unit gate confirmed (decisions 28 and 35).** The assertion is the catch-up's, in
    `test_batch_split` of `src/test/toys/recon/mlxf_toy_reconstructor_tester.f90` (the slab count asserted at line
    1043, the zero differing words at 1044 and 1045), run by sub-suite `reconstructor_n16`. On both builds of the
    base: "pull gpu: the host route's batch with a team of 4 takes 7 slabs on index 2; voxels whose bits differ
    from it: 0", 386 of 386 assertions (`keep/records/step2_pullgate`). Nothing was edited for it.
  - **Step 3, the planner's key (decisions 22 and 31).** `fftw_plan%new_r2c_3d` and `%new_c2r_3d` take an optional
    `measure` (four and five dummies; `new_cube` keeps five and reads the plan's own flag); `parameters` gains
    `l_fftw_measure` (default false), which the three owners of a cube plan (`reconstructor_pcg%new`, `projector%new`,
    `cartft_calc%new`) pass to their plans; no module-level state. A measured planning runs on the planner's own
    arrays, never a caller's; the process keeps FFTW's wisdom (a `reproject` pass makes its padded projector again
    and plans it from the wisdom, as Part A's measured executable did), and `fftw_forget_wisdom` (new, public)
    drops it, which the tester does after its measured plans so that every later estimated plan of the process is
    every process's. `bench_workflow plan=estimate|measure` (default `estimate`) is read by `pcg`, `reproject` and
    `pose` and refused with its reason by the others ("plan= is a key of the workflows that transform a padded cube
    on the host ... plans no cube"); `hybrid` joins them in step 7. The record gains `plan` and, on the CPU route,
    `FFTW planning (s)` (the owners' construction, outside the passes: `reproject` plans its padded cube once in
    `prepare` under `measure`). `scripts/run_workflow.sh plan=measure|estimate` passes `plan=measure` by default to
    the three workflows' invocations (and refuses the key for a named workflow without a cube), and the plan is in
    the names of their series and runs; `scripts/workflow_summary.py` keeps records of different `plan` and
    `pcg_iters` lines apart, as `form`. Checks (`keep/step3/mlxf_test_exec_release`,
    `35379c8bc1a909dda34e92cc693a023ef42f175dc593e2f6e3273ae233757312`): under `plan=estimate` the identity set and
    the off-state check equal the base's byte for byte (`keep/records/identity_step3_estimate`), the nine agreement
    logs equal the base's line for line (`keep/records/agree_small_step3_estimate`), and the deterministic lines of
    the eighteen records at `small` are the base's, the line `plan : estimate` added to those of `pcg`, `reproject`
    and `pose` (`keep/records/records_small_step3_estimate`); under `plan=measure` the agreement modes of `pcg`,
    `reproject` and `pose` pass (`keep/records/agree_small_step3_measure`); the FFTW tester's new
    `test_cube_measure` (58 of 58, `keep/records/step3/fftw_tester_R.log`): the caller's arrays, filled before the
    measured planning, are its bits after it, and the measured forward and inverse 64-cube plans give the estimated
    plans' transforms to `FFTW_DIRECT_TOL` (difference 0 here, *measured*). The gate passes on both builds (fast gate
    13 of 13, `scratch/logs/step3_gate_{Debug,Release}.log`; `check_tree.sh` after both formatters).
    **Brackets** (decision 23; `keep/records/step3_brackets`, 22:04 to 22:08, load 4.5 to 15.7 from the run's own
    passes, no thermal warning; seconds a pass, *measured*): `pcg` bench CPU at one process of 30: estimate 0.6157 and
    0.6027, measure 0.5624 and 0.5636, estimate 0.6044 and 0.6029. The bases differ by 0.9 % (valid); the measured
    plans are 7.6 % faster (stage `solve_5` 0.3005 against 0.3272, `end_accum` 0.1257 against 0.1292); their planning
    took 8.16 s (two reconstructors, both plans of the 320-cube). `reproject` bench CPU at three of ten: estimate
    0.8434
    and 0.8375, measure 0.8282 and 0.8384, estimate 0.8341 and 0.8376; the bases differ by 0.5 % (valid); no
    difference beyond the spreads (`pad_fft` 0.0592 against 0.0588), planning 3.8 to 4.1 s. Both passes were in the
    machine's fast `reproject` state (vol_pad2ref_pfts_opt 0.74 s).
  - **Step 4, the padded-lattice entry at the chain's planes (decisions 21 and 30).** The catch-up's accumulation
    tests pass at the base: `reconstructor_pcg` 445 of 445 on the base's Release executable and on the Debug build
    (`keep/records/step4/pcg_base_R.log`, `pcg_step3_D.log`). Added to `mlxf_toy_reconstructor_pcg_tester.f90`:
    `test_accum_pixels` (in the sub-suite `reconstructor_pcg`, where FFTW is): the gridding oracle's fixture planes 1
    and 2 (Part A's H1 planes), the first in an even half's reconstructor, the second in an odd half's, each stored
    pixel (h, k < 0) accumulated alone through `accumulate_batch` and each pixel (h, 0) with its mate (-h, 0) (the
    accumulators keep the half h >= 0, so one of such a pair may deposit for both: probed alone, 3 and 7 pixels of
    plane 1's k = 0 row seemed untaken, which this form of the probe explains); taken: 49 of 49 at N = 8 and 197 of
    197 at N = 16 on both planes, none beyond the disc (*exact*); 453 of 453 on both builds
    (`pcg_step4_{R,D}.log`). The named-only sub-suite `reconstructor_pcg_teams` (new, `NAMED_ONLY`): the fixture's
    planes at box 16 (seed 1, c1), at teams of 30 and of 8, the per-particle loop and the batch walk (16 and 8
    ranges) give the bytes of the loop on one thread, 4 of 4 on both builds (`pcg_teams_{R,D}.log`); the same
    identity on the chain's own planes is the chain tester's edge 6. `insert=gpu` refused in `suite=hybrid`: checked
    in step 7, where the suite exists. The gate passes on both builds (`scratch/logs/step4_gate_{Debug,Release}.log`).
  - **Step 5, one image a particle, both forms from it (decisions 24 and 33).** `mlxf_polar_cont_fixture` makes its
    particles as polar sections of the oracle's model and gives the Cartesian calculator only the volume, and the
    pose workflow makes Cartesian particles by the calculator's prediction: neither is one image with two forms, so
    the common fixture is `src/test/oracles/mlxf_oracle_hybrid_fixture.f90` (new), built the same way, through the
    oracles' public interfaces (`oracle_proj_stencil`, `oracle_neigh_spiral`, `oracle_idft_1d`) and the test
    framework's seeded draws, with its records in `mlxf_test_defs.f90` (`hybrid_fixture_spec`, `hybrid_fixture`).
    Per particle one real image of the box: the phantom's projection at the particle's pose (a sum of seeded Gaussian
    blobs, whose transform on the plane (h, k, 0) R / box is analytic), its signed CTF (the pose workflow's form),
    its shift's phase exp(+2 pi i (h s1 + k s2) / box) (the pose oracle's sign), its seeded Hermitian noise, in the
    Cartesian calculator's normalization (a volume's transform over box**3). The Cartesian form is that transform
    (the Nyquist lines zero); the polar section is sampled from it: the image's transform on the twice-padded lattice
    (exact: the image's trigonometric interpolant, A X A^T), read at 2 (k sin a, -k cos a) by the projector's
    three-tap stencil per axis, as the references are read. Neither form is made from the phantom a second time.
    **Frozen before the first chain run** (constants in `mlxf_test_defs.f90`): the seed `HYBRID_SEED` = 6000 (the
    plan's proposal), the draws in the order phantom, maps' noise, then per particle rotation, shift, CTF, noise;
    the halves by the persistent identifier (odd identifiers even, the first even), the parts' shares contiguous in
    the identifiers; the tie policy: the first reference of the smallest drawn distance (`minloc`); the true
    shifts uniform in [-3, 3] pixels a coordinate (`HYBRID_PLANT_SHIFT`, as the pose workflow draws them); the noise
    a share 1 of the signal's mean power per pixel in the band (`HYBRID_NOISE_SHARE`, *guessed*); the initial half
    maps the phantom plus 0.05 of its largest value of seeded uniform noise each (`HYBRID_MAP_NOISE`, *guessed*); the
    references a half on the spiral of `oracle_neigh_spiral` as the `reproject` workflow's; the tiny case
    `HYBRID_TINY` (box 8, 64 particles, 32 references a half, half ring 8, shells 2 and 3); `small` and `bench` as
    decision 8 (`WORKFLOW_SIZES`: box 64, 256 particles, 1,000 references a half, half ring 72, shells 2 to 25;
    box 160, 6,000, 2,500, 182, 2 to 62). **Decision 24's check**: one particle of each half, its polar section
    against its image's direct transform (the inverse of the Cartesian form by `oracle_idft_1d`, then the direct sum
    at each sample, double precision), the largest difference over the largest value. The kernel is the projector's
    but the measure is not `PROJ_FIXTURE_ERR`'s (that bound holds the toy's gather to the oracle's on the same
    lattice; here the stencil itself, without deapodization, is measured against the exact transform), so the bound
    was measured at box 16: 0.2758 (even) and 0.1885 (odd), *measured*; frozen as `HYBRID_POLAR_ERR` = 0.31 (ten
    percent over the larger, rounded up). At box 32: 0.1326 and 0.0863, within it. **Deviation, stated:** the
    exploratory run that measured box 16 printed box 32 in the same invocation (`keep/records/explore/
    explore1_D.log`), before the bound was written; the bound is the box-16 number with the margin rule above,
    nothing of box 32 entered it. The exploration also found the fixture's first polar normalization wrong by the
    padding's 8 (the toy's gather scales its references back from the padded cube's to the box's): with it,
    matching was random (median start error 123 degrees on a clean box-32 fixture); without it, 13.7 degrees, the
    pose refining to 3.9 (`explore4_D.log`). Checks pass on both builds: sub-suite `hybrid_cycle` (fast, one
    thread: the fixture made twice is the same bits, identifiers, halves, finiteness, zero Nyquist lines, the polar
    CTF of a shell, decision 24 at box 16) and the named-only `hybrid_cycle_checks` (box 32)
    (`keep/records/step5/hybrid_cycle_{R,D}.log`, `hybrid_cycle_checks_{R,D}.log`).
  - **Step 6, planes from posed particles and the map's scale (decisions 25 and 26).** The chain's planes
    (`hybrid_cycle%insert`) are CTF X exp(-2 pi i (h s1 + k s2) / box) and CTF**2 of the particle's Cartesian form on
    the disc h**2 + k**2 <= (box/2)**2, k <= 0, at the pose's rotation, in `fplane_type`, through the PCG toy's
    `accumulate_batch`. **Decision 25**: no existing bound compares a map with its phantom (every
    `RECON_PCG_TOLERANCES` entry holds the toy to the oracle on identical inputs), so the bound was measured on the
    smallest case, box 32 at two iterations (noise off, CTF and shifts on, the true poses, 256 particles): relative
    residual after the least-squares amplitude inside the support 0.1834 (even) and 0.1778 (odd), *measured*; frozen
    as `HYBRID_MAP_RESID` = 0.21. Judged: box 32 at 5 iterations 0.1404 and 0.1413; box 64 (512 particles) at 2,
    0.1813 and 0.1778, at 5, 0.1111 and 0.1094. The planted skipped pose-to-insertion update is step 8's. **Decision
    26** (noise and CTF off, true poses): the maps' amplitude over the phantom's, the halves' mean, *measured*:
    box 32 0.9137 (2 iterations) and 0.9047 (5); box 64 0.9601 and 0.9586; change between the boxes 5.1 % and 6.0 %,
    under the stop's 10 % (`HYBRID_SCALE_SPREAD`, the decision's *guessed* number, asserted). The convention nearest
    1 is 1 (the image in the Cartesian calculator's normalization, which the PCG's numerator of factor 8 takes as it
    is): it is the fixture's (`mlxf_oracle_hybrid_fixture.f90`'s header) and nothing is multiplied anywhere; the 4 to
    10 % that remains (the maps are low by it: two and five iterations, a sphere's support, finite coverage) is
    reported, not corrected. **Deviation, stated:** as in step 5, the exploratory invocation printed box 64 and five
    iterations beside box 32 before `HYBRID_MAP_RESID` was written; the bound is box 32's at two iterations by the
    margin rule. Checks: `hybrid_cycle_checks`, 24 of 24 on both builds (`keep/records/step5/
    hybrid_cycle_checks_{R,D}.log`; with the edge-6 identity at teams 30 and 8 of step 7).
  - **Step 7, the chain (decisions 5, 7 to 10, 27, 34 and 36).** The host driver
    `src/test/toys/mlxf_toy_hybrid_cycle.f90`
    (new; seam class `host`, every binding an addition in `scripts/toy_mirror.txt`; `toy_example_policy.md` says what
    it is) on the toys' existing classes: per iteration `prep_refs` (per half `projector%new`, `set_rmat`, `pad_fft`,
    `expand_cmat`, `vol_pad2ref_pfts_opt`, then `memoize_refs`), `match` (the particles' polar forms set and
    memoized, `eul_prob_tab%new_pipeline` on these references, `fill_tab_range`, `batch_entries`, each particle's
    first smallest drawn distance and its rotation, the pose's start blockdiag(M^T(irot), 1) R_ref), `refine`
    (`cartft_calc%set_ref` from the current maps, the Cartesian forms phase-flipped by the sign of their CTF staged by
    the team, `cartft_pose_opt%refine_pose_batch` from the starts, the shifts the last iteration's), `insert` (per
    half `prep_particles`, `begin_accum`, `accumulate_batch` of the refined poses' planes, the batch walk by its
    rule) and `reconstruct` (on the CPU route `end_accum` and `solve_accum` on the same host reconstructor; on the
    hybrid route `get_raw_accum`, packed as the PCG takes summed accumulators (`pack_raw_accum`) and handed to the
    MLX backend's reconstructor; the solve from zero at `pcg_iters`, the maps the next iteration's). The explicit,
    unoptimized composition is the same driver with `l_plain` (the per-particle loop a particle at a time, a pose
    batch of one particle a thread): each route's chain hands over its composition's assignments, poses and maps
    word for word, on both routes (the tester, and `mode=agree`). **Decision 34's fallback applies**:
    `polarft_calc%shifted_ptcl_terms` takes a caller's shifted transform in the memos' layout, which the chain could
    only make with a new numerical routine, so matching runs unshifted in both iterations (decision 27's last
    sentence); the pose starts from zero shifts in the first iteration and from the first's refined ones in the
    second. With the true shifts of up to 3 pixels this costs matching: on a clean box-32 fixture with shifts the
    median start error is 41 degrees against 13.7 without (*measured*, `keep/records/explore/explore4_D.log`).
    The adapter `src/test/bench/mlxf_bench_workflow_hybrid.f90` (new): `suite=hybrid mode=cpu|hybrid|agree`
    (`mode=gpu` refused; `mode=hybrid` refused by the other suites), `pcg_iters=2|5` (default 2), `insert=cpu`
    (`insert=gpu` refused with decision 21's reason), `phase=chain|parts` (the parts' phase: a part's share through
    one iteration's first four stages, no PCG), `plan=`; `needs_fftw` and `plans_cubes` include it. The fixture is
    made in `prepare`, outside the passes; a pass starts from the fixture's maps (`set_maps`) and runs two
    iterations, ten stages summed by name in the record; the record holds each stage's route as it ran (a pose
    evaluation in another form than asked is a refusal), the fixture, the iterations' seconds of the last pass, the
    poses' median angle to the truth and the accepted count, and the digests of the assignments, the poses and the
    maps. `scripts/run_workflow.sh`: `hybrid` joins `ALL_WORKFLOWS`, `ONE_PROCESS` and the cube planners (decision
    36), its GPU mode is named `hybrid`, it takes `pcg_iters=`, `insert=` (refusing `gpu`) and `phase=` (the parts'
    phase at nparts x nthr), with their tags in the names; `scripts/workflow_summary.py` reads the `HYBRID` records
    into the GPU's column and keeps `phase` apart beside `plan` and `pcg_iters`. The tester
    `mlxf_toy_hybrid_cycle_tester.f90` (new; sub-suites `hybrid_cycle` and the named-only `hybrid_cycle_checks`)
    checks every edge of Part A's table by its number: 1 (the references are the starting maps' generation; other
    maps give other poses; matching on the last iteration's references is refused), 2 (every particle assigned a
    reference and a rotation of its ring), 3 (the polar section against its image's transform), 4 (the start
    blockdiag(M^T, 1) R_ref to 1e-12; zero shifts, then the first's refined shifts bit for bit), 5 (the insertion took
    the refined rotations and shifts bit for bit, each plane in its own half; the true poses' maps against the
    phantom), 6 (the packed accumulators handed over give the reconstructor's own fold's maps bit for bit on the host,
    and on the device within twice the iterate's frozen tolerance: 6.1e-7 against 3.3e-5, *measured*; the loop and the
    walk at teams 30 and 8 on the chain's planes), 7 (the insertion is the host's on both routes), 8 (the solves ran
    `pcg_iters` on both halves, the maps finite and the PCG's). The seam tester's `test_hybrid_cycle` (cycles of new
    and kill with two iterations leave the live handles on both devices) and the off-state program (the MLX
    backend's refusal reported, the CPU route refused for want of FFTW, stages after a refused new do nothing).
    Evidence (`keep/step7/mlxf_test_exec_release`; `keep/records/step7`): `hybrid_cycle` 70 of 70, the seam 224 of
    224, `check_toy_offstate.sh` passes; the refusals above with exit status 2 and their reasons
    (`refuse_*.log`, `lrefuse_*.log`); `mode=agree size=small` under `plan=estimate`, `plan=measure` and at
    `pcg_iters=5`, 4 of 4 each (both routes their compositions; the routes assign the same pair to 256 of 256
    particles, median refined angle 5.35 degrees, maps 1.6e-3 apart); the launcher's chain at small (one of 10,
    `pcg_iters=5`: CPU 0.4035, hybrid 0.1404 s a pass) and parts' phase (three of four: CPU 0.1666, hybrid 0.0344 s),
    *measured*, untimed setting. The gate passes on both builds (`scratch/logs/step7_gate_{Debug,Release}.log`).
  - **Step 8, the negative controls and the gate.** Each control is planted as a temporary mutation of the driver,
    the Release tree rebuilt, the chain's sub-suites run and the source restored byte for byte and rebuilt
    (`keep/tools/plant.py`; `keep/records/step8/plant_<n>.log` and `plant_<n>_<suite>.out`); each fails its own
    check: (1) stale second-iteration references (references prepared in the first iteration only): matching
    refuses them, "the references are not those of the current maps (generation 0, maps 1)" (edge 1); (2) swapped
    parity (each half accumulates the other's particles): edges 5 and 6, "each half's accumulators are those of its
    own particles' planes at their refined poses", and "each particle's plane went to its own half"; (3) a skipped
    pose-to-insertion update (the insertion takes the start): the same check of edges 5 and 6, "the insertion took
    the refined poses", and in `hybrid_cycle_checks` decision 25's bound; (4) a corrupt raw accumulator (one word of
    the packed numerator): edge 6, the handoff's word-for-word identity on the host and the device's bound; (5) a
    wrong padding mapping (the Nyquist mate read at +n): edge 6 the same; (6) a nonfinite map: the driver's refusal
    "the map is not finite" (edge 8); (7) an unexpected graph fallback labelled as a fused run (the pose evaluation
    forced to the graph): the refusal "the pose evaluation ran in another form than the one asked" (the GPU route).
    **The review round** (an independent read of the diff before the final gate) found eleven points; fixed: the
    edge checks of parity and pose that could not fail on their own (the driver's bookkeeping checked against
    itself) now have the independent check of edges 5 and 6 above, built by the tester from the fixture and the
    refined poses (plants 2 and 3 were run again and fail it); the second pose's dependence on the starts it is
    handed is now shown (a chain handed zero starts ends elsewhere); the FFTW tester makes both estimated plans
    before any measured planning (the estimate would otherwise have reused the measured wisdom); `scripts/
    hybrid_phase3/run_half.sh` and its steps carry a failed invocation into their exit status, and `build_exes.sh`
    refuses a HEAD that is the base or a checkout with uncommitted changes; the fixture is a `target` wherever the
    driver points into it; matching before any reference preparation is refused (the generation starts at -1); the
    host reconstructors of the hybrid route plan by the estimate (their transforms never run there); the chain's
    record calls its planning line "construction, FFTW planning included"; the parts' phase writes no empty PCG
    rows under `profile=parts`; a split chain (`phase=chain` with nparts > 1) and `pcg_iters=` with `phase=parts`
    are refused (executable and launcher); no measurement is quoted in a code comment, and the tester names its
    edges itself. **Left open, reported:** the reference preparation's route records the gather form asked; the
    projector's run-time fallback from the fused gather to the graph prints its line in the run's log but leaves no
    query a caller could read, and adding one is an edit of `mlxf_toy_projector.f90` beyond this phase's allowance
    for that file (the planner's choice only). Added in the same round: `profile=parts` for `suite=hybrid` (the
    PCG's `end_accum` parts on the reconstructors that solve, and the references' preparation parts, over the
    pass), which decision 18's ceilings are read from.
    **The common gate on the final sources** (`keep/tools/step8_gate.sh`, 22:58 to 23:10; `keep/records/step8_gate`;
    the first run, before the review's fixes, is `step8_gate_first`): both formatters on every touched Fortran file
    and `scripts/check_tree.sh` pass (its one warning: the four new source files are not yet tracked); Debug and
    Release from scratch with `MLXF_WERROR=ON`, no compiler warning, fast gate 13 of 13 (Release 25.3 s, Debug 57.8 s;
    `scratch/logs/final_build_{Debug,Release}.log`); on both builds `unit_kernels` 7,897 of 7,897 (with
    `projector_chain` and the new `hybrid_cycle`), the named-only `reconstructor_pcg_n32` 144 of 144,
    `cartft_calc_n64` 182 of 182, `hybrid_cycle_checks` 24 of 24 and `reconstructor_pcg_teams` 4 of 4;
    `check_toy_offstate.sh --exec` passes (its tables equal `mlxf_test_exec`'s byte for byte); `mode=agree size=small
    nthr=10` of the ten workflows pass, their logs of the nine existing ones line for line the base's, and of
    `pcg`, `reproject`, `pose` and `hybrid` under `plan=measure`, and `hybrid` at `pcg_iters=5`; the identity set
    and the off-state table equal the base's byte for byte (`keep/records/identity_final`); the eighteen records'
    deterministic lines at `small` are the base's but for the added `plan : estimate`
    (`keep/records/records_small_final`). Without FFTW (a scratch copy whose search names an absent library,
    `scratch/src_nofftw`): `hybrid_cycle` passes on its refusal path, and `suite=hybrid` refuses `mode=cpu`,
    `hybrid` and `agree` with exit status 2 and the missing-FFTW diagnosis. A CPU-only MLX is not on this machine;
    that case is not run (the CPU route's own record holds its MLX peak at 0, asserted). The final Release
    executable: `keep/final/mlxf_test_exec_release`,
    `4008598e266746bd6c461c33551a1f184f57abe6fcb7990b4c95c0e896d956ec`. The time box of steps 1 to 8 (sixteen hours
    from 21:51) was not reached: the steps ended at 23:10.
  - **Step 9, the timing matrix** (23:11 to 00:38 EST, Release, after the last source edit; through the steps of
    `scripts/hybrid_phase3/` at `out=keep/step9 nthr=10` with this run's base and final executables placed there,
    `keep/tools/step9.sh`; every step through Phase 0's `timed.sh`, the states beside the records; load 3.2 to 28.7,
    the run's own passes, `mediaanalysisd` and `mdworker_shared` the other processes above 5 %, no thermal or
    performance warning; manifests `keep/SHA256SUMS.step9_records` and `keep/SHA256SUMS.records_*`). Seconds a pass,
    *measured*; every invocation kept.
    **The standalone rows, two brackets each** (`keep/step9/records/plans`; bench; `pcg` one process of 30, the
    others three of ten; base executable through the base's launcher, final through the final's): `pcg` CPU base
    0.6024 and 0.6045, final (estimate) 0.6030 and 0.6022, base 0.6024 and 0.6023: the same; then final estimate
    0.6022 and 0.6060, measure 0.5719 and 0.5558, estimate 0.6029 and 0.6207 (bases 1.3 % apart, valid): measured
    plans 7.3 % faster (`solve_2` 0.128 against 0.137, `solve_5` 0.303 against 0.327, `end_accum` 0.126 against
    0.129); the GPU pass 0.2511 throughout. `pose` CPU base 4.830 and 4.834, final 4.840 and 4.834, base 4.831 and
    4.852: the same; estimate 4.843 and 4.842, measure 4.849 and 4.839, estimate 4.847 and 4.846: no change; GPU
    1.07. `reproject` CPU base 0.6486 and 0.6573, final (estimate) 0.8349 and 0.8354, base 0.6575 and 0.6524: a
    valid bracket (bases 0.3 % apart) with the final executable 28 % slower, all of it in `vol_pad2ref_pfts_opt`
    (0.572 against 0.752; `pad_fft`, `expand_cmat` and the GPU pass the same); estimate 0.8354 and 0.8361, measure
    0.8374 and 0.8253, estimate 0.8373 and 0.8384: the plans change nothing. **The `reproject` CPU pass's two
    states, looked at for the bounded hour** (00:40 to 00:55): interleaved through `run_parts.sh` in directories
    named alike, base and final ran B F B F B F at 0.65 s each with `profile=parts` (the gather 0.39 to 0.47 s,
    the setting 0.03, the memos' flushes 0.09; `keep/records/reproject_states`); the key `plan=estimate` alone
    changes nothing (`reproject_key`); through the two launchers again, base 0.6542, 0.6571, 0.6512, 0.6562 and
    final 0.838, 0.8288, 0.8356, 0.8415 (`reproject_launchers`); and with the run directories' names swapped, the
    final executable from a directory named as the base's runs ran at 0.64 s and from its own launcher's name at
    0.83 s, the base from the final's name at 0.65 s (`reproject_dirs/table.txt`). So the slow state follows the
    combination of the executable and the process's environment (its run directory's name), not the code: a
    placement of the gather's data in memory, which Part A's two states, met with one executable in other
    settings, fit. Not traced further (the bound). The final launcher names its runs with the plan
    (`reproject_bench_estimate_3x10_cpu_<k>`), which is how the final executable met the slow state in every
    launcher invocation of this run; a comparison of `reproject` across executables should hold the run
    directories' names fixed.
    **The chain** (`keep/step9/records/chain`; `plan=measure`; CPU, hybrid, CPU / hybrid, two invocations each):
    | Size, PCG iterations | One process of 30 | One process of 8 |
    | --- | --- | --- |
    | bench, 2 | 22.54 (22.49, 22.58) / 5.561 (5.557, 5.565) / 4.05 | 62.47 (62.53, 62.41) / 5.781 (5.763, 5.799) / 10.8 |
    | bench, 5 | 23.01 (22.93, 23.10) / 5.675 (5.639, 5.710) / 4.05 | 62.74 (62.92, 62.57) / 5.889 (5.886, 5.891) / 10.7 |
    | small, 2 | 0.3174 / 0.1757 / 1.81 | 0.3941 / 0.1199 / 3.29 |
    | small, 5 | 0.3812 / 0.1900 / 2.01 | 0.4509 / 0.1336 / 3.38 |
    Profile stages at bench, two iterations, one of 30, CPU and hybrid: references 0.576 / 0.182, matching 15.42 /
    1.364, pose 3.339 / 0.867, insertion 2.682 / 2.709, PCG 0.532 / 0.378; at one of 8: 1.322 / 0.181, 48.58 /
    1.434, 8.696 / 1.059, 2.702 / 2.691, 0.986 / 0.388. The hybrid route's insertion is the host's in both modes
    and at both team sizes the same 2.7 s. At small, 30 threads are slower than 8 (the insertion 0.082 against
    0.039 s). Peak footprint at bench, one of 30: CPU 9.7 GB, hybrid 13.4 GB (MLX peak 12.4 GB).
    **The parts' phase** (`keep/step9/records/parts`; three of ten; one iteration's references, matching, pose and
    insertion of each part's share; no PCG): bench CPU 10.59 and 10.56, hybrid 1.700 and 1.659 (6.3); small CPU
    0.1054 and 0.1077, hybrid 0.0393 and 0.0399 (2.7). The hybrid route at bench was first not run by
    `run_parts.sh`'s memory guard: from
    the one-part seed (all 6,000 particles, 29.4 GB) it predicted 88 GB for three parts, above its 0.8 share; a
    split of two parts of ten was run (1.948 and 1.843 s; 26.4 GB a part) to give the guard its line, after which
    three of ten ran (25.4 GB a part, of it MLX's cache 17.5 GB; the four invocations are kept, the two refused
    ones with their reason).
    **The chain's parts profile** (`keep/step9/records/profile`; bench, one of 30, two iterations,
    `profile=parts`): hybrid pass 5.566 s (profile pass 5.555): `end_accum` 0.247 s over both halves and both
    iterations (the two statistics traversals 0.093 and 0.067, the waits 0.087), the references' preparation 0.185
    s (its parts 0.117: the ring transforms' wait 0.047, the tiles' 0.054, the projection 0.015); CPU pass 22.52 s:
    `end_accum` 0.260, the references' preparation 0.575 (gather 0.328, setting 0.061, flushes 0.108).
    **Page 13** takes the three standalone rows under both plans and one paragraph on how the CPU routes plan,
    nothing else. The time box of step 9 (three hours from 23:11) was not reached.
  - **Step 10, the report**:
    [mlxf_hybrid_workflow_batch_b_report.md](mlxf_hybrid_workflow_batch_b_report.md)
    (what changed, the decisions taken under delegation, the deviations, the evidence with the records' manifests,
    what is left open, "For the launch of Part C" with the stages ranked and P1's and P2's ceilings, decisions 24
    to 28 as found, the M2's half, the commit message). The M2's half is `scripts/hybrid_phase3/run_half.sh
    out=$HOME/hybrid_phase3 nthr=8` (three of eight, one process of 24 and of 8), the same steps the M5 ran at
    `nthr=10`.
  - **Files changed.** New: `src/test/toys/mlxf_toy_hybrid_cycle.f90`,
    `src/test/toys/mlxf_toy_hybrid_cycle_tester.f90`,
    `src/test/oracles/mlxf_oracle_hybrid_fixture.f90`, `src/test/bench/mlxf_bench_workflow_hybrid.f90`, the nine
    files of `scripts/hybrid_phase3/` (`run_half.sh`, `common.sh`, `build_exes.sh`, `step_plans.sh`,
    `step_chain.sh`, `step_parts.sh`, `tables.sh`, `README.md`, `hybrid_phase3.inf`) and Part B's report. Changed:
    `src/test/framework/mlxf_test_fftw.f90`, `mlxf_test_fftw_tester.f90`, `mlxf_test_defs.f90`,
    `mlxf_test_registry.f90`; `src/test/toys/recon/mlxf_toy_reconstructor_pcg.f90` and its tester,
    `src/test/toys/projector/mlxf_toy_projector.f90`, `src/test/toys/cartft/mlxf_toy_cartft_calc.f90` (the planner's
    choice only), `src/test/toys/mlxf_toy_seam_tester.f90`; `src/test/bench/mlxf_bench_workflow.f90`, `_pcg.f90`,
    `_reproject.f90`, `_pose.f90`; `test/offstate/mlxf_offstate_exec.f90`; `scripts/run_workflow.sh`,
    `scripts/workflow_summary.py`, `scripts/toy_seam.txt`, `scripts/toy_mirror.txt`; `src/test/toys/toys.inf`,
    `src/test/bench/bench.inf`, `src/test/oracles/oracles.inf`, `AI_notes/specification/code_base_map.md`;
    `AI_notes/policies/toy_example_policy.md`, `AI_notes/policies/test_environment_policy.md`,
    `docs/algorithms/13_cpu_and_gpu.md`; this plan (Progress only). No file under `src/core`, `src/defs` or
    `build/gen`; `test/offstate/CMakeLists.txt` needed no change (the seam ledger brings the driver in).
  - **Frozen numbers** (in `mlxf_test_defs.f90`, each from its smallest case): `HYBRID_POLAR_ERR` 0.31 (*measured*
    0.2758 at box 16, margin 12 %), `HYBRID_MAP_RESID` 0.21 (*measured* 0.1834 at box 32, two iterations, margin
    15 %), `HYBRID_SCALE_SPREAD` 0.10 (decision 26's *guessed* stop); the fixture's seed 6000 and its *guessed*
    constants as step 5 lists them. **Rulings applied** (`spec/rulings.md`): decisions 21 to 37 as written
    (24 to 37 ruled on 2026-12-01); the base `871e045` as the rulings' note of fact says; the PCG judged at 2 and 5
    iterations only; no rescaling on the Euclidean route (decision 26's convention 1); no environment variable of a
    script's own (the kit takes `key=value` arguments; rule `scriptargs` holds it); nothing of SIMPLE read, linked
    or copied, no output naming a CPU time SIMPLE's; the fence's reading of the table's row of
    `scripts/hybrid_phase3/` as the rulings' note gives it (nothing of `scripts/hybrid_phase0/` or the root's
    `README.md` edited). **Decisions taken under delegation**: the report's list (21 items).
  - **What it means, in short.** The connected chain is real and checked: one fixture, two iterations, the second on
    the first's maps, every handoff checked by its number and caught when broken, each route its own composition's
    bits, nothing of the existing workflows moved. With the GPU the connected pass at `bench` is 4 times faster at one
    process of 30 threads and 11 times at one of 8, the parts' phase 6 times at three of ten; but half of the hybrid
    pass is now the host's insertion, which neither P1 (`end_accum`, ceiling 1.047) nor P2 (the reference
    preparation, 1.034) touches: on the M5 both are under the 1.05 bar, P1 narrowly, and the M2 decides it. Measured
    FFTW plans help the CPU `pcg` by 7 % and nothing else. The `reproject` CPU pass's two states are an effect of
    the process's environment and memory layout, not of the code.
- **2026-12-03, Part B fetched, rebuilt and committed; decision 38 and the kit's additions** (M5 session). The
  run ended `DONE` at 00:49 with no stop. Rebuilt from scratch at the read on `bf8eb83` and on the M2's `97d9eb5`
  (the diff applies to both unchanged): Debug and Release with warnings as errors, 0 warnings, the fast gate 13 of
  13 in each, `unit_kernels` 7,897 (7,900 on `97d9eb5`), the named-only suites, the agreement modes under both
  plans, the refusals, the formatters, the off-state and install checks; against a CPU-only MLX the gate passes
  and `mode=hybrid` is refused with exit 2 (the case the run could not do). Committed on Hans's "Commit it" (the
  commit "Hybrid batch Part B"; [the history](../../history/2026-12.md) has the read in full).
  Then Hans: the Blackwell matters more than the M2 (decision 38, "Yes, amend"). **The kit as Part B delivered it
  could not have decided the ceilings on any second machine:** it had no parts profile (the run made the M5's with
  a tool of its own under its scratch directory), which the read did not notice. Added here: `step_profile.sh`
  (the chain at `bench`, one process of nparts x nthr, both modes, `profile=parts`, as the run's tool ran it), the
  two ceilings in `tables.sh`, Linux's lines in `timed.sh`, `tables.sh` and `build_exes.sh`. **Tested on the M5**
  with the Release executable of `97d9eb5` plus Part B placed in `out` by hand: both invocations return 0 and the
  table gives the hybrid pass's ceilings as 1.048 (the PCG's assembly) and 1.033 (the reference preparation),
  against the run's 1.047 and 1.034; the pass itself was 5.93 s against the run's 5.57 (the session was editing
  beside it: a test of the kit, not a measurement). The Linux commands of the machine's lines were tried on
  dell2, which has no card; `build_exes.sh` was not run again, and nothing of the kit has run on a card. The
  static gate passes.
