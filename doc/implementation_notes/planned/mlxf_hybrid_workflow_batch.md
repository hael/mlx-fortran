# PCG assembly, reference preparation and a connected hybrid workflow

Status: planned, 2026-11-29. Hans requested this next-batch plan with the existing accuracy requirements
unchanged. Implementation has not started. This is the batch's one living contract, plan and progress record;
the decisions below are proposed implementation defaults, not a claim that a run has been launched.
Amended the same day after Hans's read in the M5 session ("I agree, please update the plan accordingly"):
decisions 15 to 18 are ruled and change the order of the work, the insertion route, what is reported beside
the one-process chain, and add a hold with a bar for each optimization and time boxes. Decisions 19 and 20 are
proposed. Where an earlier decision or a phase's text differs from decisions 15 to 18, they stand. How this
batch's results cross to SIMPLE, and what SIMPLE's runs in flight change here, is
[the two repositories' note](mlxf_simple_crossings.md). From here on this plan is written in the M5 session
(Hans, 2026-11-29: "We are writing the hybrid plan from here on the M5"); the M2 does its half of the phases
and its points come back through Hans.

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

The binding contract remains [binding_contract_policy.md](../../policies/binding_contract_policy.md), including
the original design's decisions 8–9 (ownership/transfers), 12 (errors), 14 (one submitting thread), 15
(full precision), 29 (API scope), 39 (requests/arity), and 42 (real production baselines rather than an obsolete
proxy). The [toy policy](../../policies/toy_example_policy.md) and its host/glue/device boundary remain.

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
    10 of [the two repositories' note](mlxf_simple_crossings.md)). The CPU routes of `pcg`, of `reproject`'s
    `pad_fft` and of `pose`'s `set_ref` are mostly transforms, so every CPU/GPU ratio that rests on them may
    flatter the GPU by a factor nobody has measured on a Mac. Phase 0 times the padded cube's transform pair at
    the `bench` and `small` sizes under both plans, on both machines, in a scratch build. *Recommended:* if the
    measured plan is faster beyond the A/A spread, the CPU routes plan as SIMPLE's production does (measured,
    with the estimate kept for the identity tests, which need one algorithm in every process), ruled at the
    hold, and the standalone `pcg` and `reproject` rows of page 13 are measured again before anything is
    compared with them.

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

**Exit:** a single command executes an actual CPU/hybrid data chain, whose two iterations and every handoff are
checked; all negative controls fail as intended; the two modes run equal work; GPU results observed on M2 and
M5; complete timing and memory reports exist. Concatenated standalone timers cannot satisfy this exit.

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
`unit_kernels`, relevant named-only `projector_chain`, `reconstructor_pcg_n32`, `cartft_calc_n64` and new
connection/thread checks; `scripts/check_toy_offstate.sh --exec`; affected `bench_workflow mode=agree` cases.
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
| `src/test/toys/projector/mlxf_toy_projector.f90` and its existing host/glue implementations, if needed | Padded-transform plan/buffer lifetime only; enumerate exact files before editing. | 2 |
| `src/test/toys/projector/mlxf_toy_projector_tester.f90`, `src/test/toys/polar/mlxf_toy_polarft_calc_tester.f90` | Changed-reference, parity, lifecycle and downstream-score checks. | 2 |
| `src/test/toys/mlxf_toy_hybrid_cycle.f90` (new), `mlxf_toy_hybrid_cycle_tester.f90` (new) in the same folder | Host orchestration with explicit owned state; connection checks. | 3 |
| `src/test/toys/recon/mlxf_toy_reconstructor.f90`, `mlxf_toy_matcher_3drec.f90` in the same folder; existing reconstructor tester | Conditional validated padded raw-accumulator entry/driver, preserving old entry behavior. | 3 |
| `src/test/oracles/mlxf_oracle_hybrid_fixture.f90` (new, if existing fixture interfaces cannot supply it) | Common seeded physical inputs and independent representation checks; no copying implementation output into expected data. | 0, 3 |
| `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_pcg.f90`, `mlxf_bench_workflow_reproject.f90` in the same folder | Comparable profile groups, context and connection dispatch. | 0, 1, 2, 3 |
| `src/test/bench/mlxf_bench_workflow_hybrid.f90` (new) | Thin workflow adapter, fixed work, full timing boundary and actual route record. | 3 |
| `src/test/framework/mlxf_test_defs.f90`, `mlxf_test_registry.f90` in the same folder | Additive workload/request records and suite registration only; existing numerical constants are frozen. | 3 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | Named hybrid mode, one-process allocation, paired records, grouped rows and correct per-run caption. | 0, 3 |
| `scripts/toy_seam.txt`, `scripts/toy_mirror.txt`, relevant `.inf` files, `doc/code_base_map.md` | New driver ownership, mirrored interfaces and generated inventory. | 3 |
| `doc/algorithms/09_pcg_reconstruction.md`, `doc/algorithms/07_projection_and_insertion.md`, `doc/algorithms/13_cpu_and_gpu.md`, `doc/algorithms/README.md`, `README.md` | Measured methods, connection boundaries and runnable command. | 4 |
| `doc/policies/test_environment_policy.md` | Describe the added named benchmark and its failure/timing semantics. | 3, 4 |
| `doc/implementation_notes/planned/mlxf_hybrid_workflow_batch.md` | This plan: Progress, and a row of this table added before a necessary adjacent edit. | each |
| `doc/implementation_notes/planned/mlxf_roadmap.md`, `doc/implementation_notes/README.md`, `doc/history/2026-11.md` | Priority, index and history: written in the M5 session, never by a run. | controller |
| `doc/implementation_notes/completed/mlxf_hybrid_workflow_batch_a_report.md` (new) | Part A's report: the base, the profiles, the A/A spreads, the handoff table, the transforms' planning, the questions for the hold. | 0 |
| `doc/implementation_notes/completed/mlxf_hybrid_workflow_batch_report.md` (new at delivery) | One final report, with measurements, deviations and remaining work. | 4 |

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
