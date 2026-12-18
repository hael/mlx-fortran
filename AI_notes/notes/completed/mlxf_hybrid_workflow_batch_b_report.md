# Hybrid workflow batch, Part B (Phase 3): report

Run `mlxf_hybrid_b`, on the M5 Ultra, 2026-12-02 from 21:51 EST, unattended. Base `871e045` (K9's three parts, the
toys' catch-up, the user aids and the safeguards). The plan is
[mlxf_hybrid_workflow_batch.md](../planned/mlxf_hybrid_workflow_batch.md); its Progress section (the entry of
2026-12-02, steps 1 to 10) holds the detail and every log path. Evidence is under
`/Users/hael/agent_runs/mlxf_hybrid_b/scratch/keep` (written `keep/` below). The phase's diff is
`/Users/hael/agent_runs/mlxf_hybrid_b/review/phase_3.diff`. Nothing is committed.

**In short.** The connected CPU/hybrid chain exists, runs and is checked: two iterations a pass on one common
fixture, every handoff of Part A's table checked by its number, each route equal to its plain composition word for
word, seven planted defects each caught by its own check, and the existing workflows' identity, agreement outputs
and records' deterministic lines unchanged under `plan=estimate`. On the M5 Ultra at `bench` the connected pass
takes 22.5 s on the CPU route and 5.56 s with the GPU at one process of 30 threads (4.05 times), 62.5 against 5.78 s
at one process of 8 (10.8 times); the parts' phase at three of ten, 10.6 against 1.68 s (6.3 times). In the hybrid
pass the host insertion leads (2.72 s of 5.56), then matching (1.39), pose (0.88), the PCG (0.38) and the reference
preparation (0.19). Decision 18's ceilings on the M5: P1 (`end_accum`) 1.047 and P2 (the reference preparation)
1.034, both under the 1.05 bar; P1's verdict waits on the M2, where `end_accum` weighs more. Measured FFTW plans
make the CPU `pcg` pass 7 % faster and leave `reproject` and `pose` as they were. The `reproject` CPU pass's
unexplained two states turned out to follow the process's environment (its run directory's name) together with
the executable, not the code. Phase 3 ends DONE on the M5; the M2's half is the command below.

## What changed

Phase 3 only (Part B is this one phase; `review/phase_3.diff`):

- **The planner's key** (decision 22, narrowed by 31). `fftw_plan%new_r2c_3d` and `%new_c2r_3d` take an optional
  `measure`; `parameters%l_fftw_measure` carries the choice to the three owners of a cube plan; `fftw_forget_wisdom`
  is new for the tester. `bench_workflow plan=estimate|measure` (default `estimate`) for `pcg`, `reproject`,
  `pose` and `hybrid`, refused by the others with its reason; the record gains `plan` and the planning's seconds,
  outside the passes. `scripts/run_workflow.sh` passes `plan=measure` by default to those workflows and names the
  plan in their series and runs; `scripts/workflow_summary.py` keeps `plan`, `pcg_iters` and `phase` apart.
- **The padded-lattice entry's checks** (decisions 21, 30, 35). The PCG toy's tester counts the pixels its
  `accumulate_batch` takes from Part A's fixture planes (49 and 197, both parities) and, named-only
  (`reconstructor_pcg_teams`), holds the loop and the walk to one thread's bytes at teams 30 and 8.
- **The common fixture** `src/test/oracles/mlxf_oracle_hybrid_fixture.f90` (decisions 5, 8, 24, 33): one image a
  particle, its Cartesian form its transform, its polar section sampled from that transform by the projector's
  stencil on the exact padded transform; persistent identifiers, halves, CTF, noise, shifts, two initial maps.
- **The chain** `src/test/toys/mlxf_toy_hybrid_cycle.f90` with its tester (decisions 5, 7 to 10, 25 to 27, 34): two
  connected iterations of reference preparation, matching, pose, the PCG toy's host insertion and the PCG, on the
  toys' classes; the hybrid route hands the packed accumulators to the device's PCG. Every edge of Part A's
  handoff table has its check by number; each route equals its plain composition word for word.
- **The workflow** `src/test/bench/mlxf_bench_workflow_hybrid.f90`: `suite=hybrid mode=cpu|hybrid|agree`,
  `pcg_iters=2|5`, `insert=cpu` (`gpu` refused: no pull exists for the padded lattice), `phase=chain|parts`,
  `profile=parts`; the launcher and the summary know it (decision 36).
- **Ledgers, inventories and policies**: `scripts/toy_seam.txt`, `scripts/toy_mirror.txt`, the `.inf` files and
  `AI_notes/specification/code_base_map.md`; the seam tester and the off-state program cover the driver; `toy_example_policy.md` and
  `test_environment_policy.md` describe it; the registry has the fast `hybrid_cycle` and the named-only
  `hybrid_cycle_checks` and `reconstructor_pcg_teams` (CTest budget unchanged, 13).
- **The M2's half** `scripts/hybrid_phase3/` (`run_half.sh`, its steps, `README.md`, `hybrid_phase3.inf`).
- **Page 13** (`docs/algorithms/13_cpu_and_gpu.md`): the standalone rows under measured plans beside the estimated
  ones, and how the CPU routes plan.

No file under `src/core`, `src/defs` or `build/gen` changed; nothing of SIMPLE is linked, included or copied.

## Decisions taken under delegation

Each is recorded in Progress where it was taken (the step named).

1. *Step 3.* The planner's choice travels in `parameters` (`l_fftw_measure`), the specification the three owners
   already take, and reaches `fftw_plan` as an optional dummy of `new_r2c_3d`/`new_c2r_3d` (`new_cube` keeps five
   dummies and reads the plan's own flag). The process keeps FFTW's wisdom after a measured planning, as Part A's
   measured executable did (a `reproject` pass makes its padded projector again and plans it from the wisdom in
   milliseconds); `fftw_forget_wisdom` (new) lets the tester restore the estimate's world.
2. *Step 3.* `reproject` makes its measured plan once in `prepare` (a probe projector), so the measurement is
   outside the passes; under `estimate` nothing of its path changes. The records' added lines (`plan`, the
   planning's seconds) are additive; the deterministic lines are otherwise the base's.
3. *Step 4.* The pixel count through the entry probes each stored pixel below k = 0 alone and each pixel of the
   k = 0 row with its mate: the accumulators keep the half h >= 0, so a lone k = 0 pixel whose window lies below
   the fold deposits nothing while its mate deposits for both.
4. *Step 4.* The loop-against-walk identity at the chain's teams is a named-only sub-suite (a team of 30 is not a
   fast, one-thread test); the chain's own planes repeat it in `hybrid_cycle_checks`.
5. *Step 5, decision 33's nearest form.* `mlxf_polar_cont_fixture` makes polar sections from the oracle's model
   and gives the Cartesian calculator only the volume, so no fixture of the tree makes one image with two forms.
   The common fixture is new and built the same way (the oracles' public interfaces, the framework's seeded
   draws); its phantom is a sum of Gaussian blobs whose transform is analytic. Its guessed constants (noise share 1,
   the initial maps' noise 0.05, the blobs) and the tiny case's band (shells 2 and 3) are in `mlxf_test_defs.f90`.
6. *Step 5.* Decision 24's bound is measured, not `PROJ_FIXTURE_ERR`: that constant holds the toy's gather to the
   oracle's on one lattice, while decision 24 measures the stencil itself against the exact transform. The margin
   rule (ten percent over the measurement, rounded up) is the same for decision 25's bound.
7. *Step 6.* Decision 26's convention is 1: the image in the Cartesian calculator's normalization, taken by the
   PCG's numerator of factor 8 as it is. Nothing is multiplied at the handoff.
8. *Step 7.* The MLX backend of `reconstructor_pcg` refuses the host accumulation, so the hybrid route
   accumulates in a host reconstructor and hands its accumulators, packed as the PCG takes summed ones
   (`pack_raw_accum`, the layout of the toy's own fold), to the device's reconstructor. The handoff's copy and
   packing are part of the hybrid pass's PCG stage.
9. *Step 7.* The explicit, unoptimized composition is the driver with `l_plain` (the per-particle loop a particle
   at a time, a pose batch of one particle a thread); it is the same-backend reference in the tester and in
   `mode=agree`. The routes' agreement with each other is reported, not judged (their discrete decisions may
   differ; at `small` they did not).
10. *Step 7.* The matching's table is made again in every iteration on that iteration's references (the toy
    refuses a table on references other than the memoized ones); its draws are keyed by the fixture's seed and the
    persistent identifiers; temperatures 1; each particle takes its first smallest drawn distance.
11. *Step 7, decision 34's fallback.* Matching runs unshifted in both iterations: `shifted_ptcl_terms` takes a
    caller's shifted transform in the memos' layout, which only a new numerical routine could make.
12. *Step 7.* The GPU's forms of the chain are those the standalone workflows choose (the fused gather and pose
    kernel where they build; the matching's block the larger half, at most 128 at `small`).
13. *Step 7.* A timed pass starts from the fixture's maps (`set_maps`), the shifts' starts zero; the ten stages are
    summed by name in the record; each iteration's seconds of the last pass are recorded.
14. *Step 7.* The parts' phase is `phase=parts`: one iteration's first four stages on a contiguous share of the
    identifiers; the launcher runs it at nparts x nthr and the chain at one process (decision 36 puts `hybrid` in
    `ALL_WORKFLOWS` and `ONE_PROCESS`, overriding decision 9's "not in all").
15. *Step 8.* The seven controls are temporary mutations of the driver, planted, run and removed by a script
    (`keep/tools/plant.py`), not permanent tests; the checks they fail are permanent.
16. *Step 8.* An independent review of the diff ran before the final gate; its fixes are listed in Progress.
17. *Step 8.* The missing-FFTW refusals ran from a scratch copy whose search names an absent library (the build
    has no switch to drop FFTW).
18. *Step 8.* `profile=parts` for `suite=hybrid`, so that decision 18's ceilings are read from the connected pass.
19. *Steps 9 and 10.* The M5's timing matrix ran through `scripts/hybrid_phase3/`'s steps, with this run's
    executables placed in `out` by hand (the final one is the working tree's, not a commit); the kit reuses Phase
    0's `timed.sh`.
20. *Step 9.* The hybrid parts' phase at `bench`, refused by `run_parts.sh`'s memory guard from its one-part seed,
    was given a two-part split (two of ten, measured and kept) as the guard's second point, after which three of
    ten ran; the refused invocations are kept with their reason. No setting was made smaller.
21. *Step 9.* The look at `reproject`'s two states used about an hour, within the plan's bound, and stopped at the
    finding that the state follows the run directory's name together with the executable.

## Deviations from the plan

- **Two bounds were seen beside their larger cases before they were written.** The exploratory run that measured
  decision 24's box 16 also printed box 32, and the one that measured decision 25's box 32 (two iterations) also
  printed box 64 and five iterations. Each bound is the smallest case's number by the margin rule; nothing of the
  larger cases entered it. The steps say "frozen before box 32 is run"; that order was not kept.
- **The seed, subsets and tie policy** were in the code from its first form and were written into Progress at step
  5, after the exploratory chain runs on box-32 and tiny fixtures of the same seed (which checked conventions and
  found the polar normalization's error). No value was chosen from those runs.
- **`RECON_PCG_TOLERANCES` has 17 entries at this base**, not the 16 the plan names (the catch-up's `accumulators`).
- **Decision 25's "existing bound"** does not exist for a map against its phantom; the bound was measured (run
  rules: "where none does, the bound is measured once on the smallest case").
- **The reference preparation's route records the form asked.** A run-time fallback of the fused gather to the
  graph is printed by the projector but leaves nothing a caller can read; a query belongs to
  `mlxf_toy_projector.f90`, which this phase may edit for the planner's choice only. The pose stage does check
  the form it ran.
- **The measured 64-cube plans of the FFTW tester** gave the estimated plans' transforms with difference 0 (the same
  algorithm chosen at that size, one thread); the check is real (the estimated plans are made first), but it does
  not show two algorithms agreeing.
- **A CPU-only MLX** is not on this machine; that refusal case was not run.

## Evidence against the baseline

- **The base** (step 1): Debug and Release from scratch, no warning, fast gate 13 of 13; `check_tree.sh`; the
  agreement modes of the nine workflows; the identity set and the off-state check; one record of each workflow at
  `small` (both modes) and its deterministic lines; the frozen correctness ledger (`keep/ledger`, manifest SHA-256
  `7e0fee85d395b21e7009acb05e826c073749307f813ae99b5336d18516ed3dd3`); the base's Release executable
  `keep/base/mlxf_test_exec_release`, `3e6a33894a6c6c76db527fc659f35859532f6dfde9e8f00353d1cde40e06355c`.
- **Shown unchanged under `plan=estimate`** (steps 3 and 8, the final executable
  `keep/final/mlxf_test_exec_release`, `4008598e266746bd6c461c33551a1f184f57abe6fcb7990b4c95c0e896d956ec`): the
  identity set and the off-state table byte for byte; the nine agreement logs line for line; the eighteen records'
  deterministic lines but for the added `plan : estimate`; no tolerance, ceiling, seed, fixture, oracle, precision
  mode or stopping rule moved (the ledger's file hashes; `mlxf_test_defs.f90` gained lines only). The CPU pass of
  `pcg` and `pose` in a bracket base, final, base: the same seconds; `reproject`'s difference follows the run
  directory's name with the executable (interleaved in directories named alike, base and final run alike).
- **The gate on the final sources** (step 8): formatters, `check_tree.sh`, Debug and Release with warnings as
  errors, fast gate 13 of 13, `unit_kernels` 7,897 of 7,897, the named-only `reconstructor_pcg_n32`,
  `cartft_calc_n64`, `hybrid_cycle_checks` and `reconstructor_pcg_teams`, `check_toy_offstate.sh --exec`, the
  agreement modes of ten workflows (and under `plan=measure`, and the chain at `pcg_iters=5`), the missing-FFTW
  refusals.
- **The new checks' numbers** (frozen in Progress): decision 24, box 16 0.2758 and 0.1885 against
  `HYBRID_POLAR_ERR` 0.31, box 32 0.1326 and 0.0863; decision 25, box 32 0.1834 and 0.1778 against
  `HYBRID_MAP_RESID` 0.21, box 64 0.1813 and 0.1778 (two iterations), 0.1111 and 0.1094 (five); decision 26, the
  amplitude 0.914 and 0.905 at box 32, 0.960 and 0.959 at box 64 (5.1 and 6.0 % apart, under the stop's 10 %);
  the device's maps from the handed accumulators 6.1e-7 from the host's (bound 3.3e-5); the entry's pixels 49 and
  197 (*exact*).
- **The raw records** are under `keep/records/<dir>` and `keep/step9/records`, each with its manifest
  `keep/SHA256SUMS.<dir>`; the manifests themselves are listed with their SHA-256 in `keep/SHA256SUMS.manifests`
  (its own SHA-256 `7cbe0a5e2e46c8dc3b0039809c43c6e8dc7f2fd8d02243fb10c26b0a20756b0f`, 29 manifests). The command
  lines are the scripts under `keep/tools` and `scripts/hybrid_phase3`; each timed step's command and machine state
  are its `.state` file.
- Seconds beside Part A's or the catch-up's were taken before the machine's restart of 16:07 (the rulings' note);
  this run's fast gate ran at 25 to 32 s (Release) and 58 to 64 s (Debug).

## What is left open

- **The M2's half** (below): the same steps at three of eight and one process of 24 (and of 8). P1's ceiling is to
  be read there too (decision 18: "on the machine where it is larger").
- **The reference preparation's route record** names the gather form asked; a run-time fallback to the graph is
  printed but not queryable (a query belongs to `mlxf_toy_projector.f90`, outside this phase's allowance).
- **Matching without shifts** (decision 34's fallback): with the fixture's true shifts of up to 3 pixels the
  matching's starts are poorer (on a clean box-32 fixture the median start error is 41 degrees with shifts, 13.7
  without); at `bench` the starts are 8.8 to 8.9 degrees from the truth (median) and the pose refines them to 1.6
  (CPU route) and 1.8 degrees (hybrid). A shifted matching needs a numerical routine that makes the shifted
  particle's memos, which decision 27 rules out for this batch.
- **The hybrid route's insertion is the host's** (decision 21: `insert=gpu` refused, no padded pull) and is the
  largest stage of the hybrid pass at `bench` (2.72 of 5.56 s, at both team sizes). A padded pull is a second code
  path under the 1.30 rule, the maintainer's to propose.
- **The `reproject` CPU pass's two states**: shown to follow the process's environment with the executable, not
  the code; the placement that causes it is not traced. Comparisons of that pass across executables should hold
  the run directories' names fixed (the launcher now names its runs with the plan).
- **The hybrid parts' phase at `bench` needed a two-part split** before `run_parts.sh`'s guard would run three
  parts (its one-part seed predicts every part holding all the particles' memory, MLX's cache 17.5 GB of each
  part's 25.4 GB). The M2 (192 GB) is not affected; a 96 GB machine is near the guard's share.
- **Proposals, not applied** (the skills and CLAUDE.md are not this run's): the static gate could check that no
  code comment quotes a measured number (the review found two), and a launcher could pass `mem_share=` through.
- **CPU-only MLX**: the refusal case was not run (no such MLX here).

## For the launch of Part C

The connected hybrid pass at `bench` on the M5 (one process of 30, two PCG iterations, `plan=measure`; the profile
pass of the parts profile, `keep/step9/records/profile`; seconds over both iterations), stages ranked:

| Rank | Stage | Seconds | Share of the pass |
| --- | --- | --- | --- |
| 1 | insertion (the host's `accumulate_batch` of 6,000 planes, twice) | 2.716 | 48.9 % |
| 2 | matching (the dense table, 6,000 particles against 2,500 references a half, twice) | 1.393 | 25.1 % |
| 3 | pose refinement | 0.880 | 15.8 % |
| 4 | PCG (the handoff, `end_accum`, two iterations, both halves, twice) | 0.380 | 6.8 % |
| 5 | reference preparation | 0.186 | 3.4 % |

The pass: 5.566 s (median of nine), profile pass 5.555 s. At five PCG iterations the PCG stage is 0.478 s and the
pass 5.675 s; at one process of 8 the order is the same (insertion 2.691, matching 1.434, pose 1.059, PCG 0.388,
references 0.181; pass 5.781 s).

**Decision 18's ceilings** (the pass over the pass less the part the phase could remove, the whole operation taken
as removable, so each is an upper bound):

- **P1, `end_accum`**: 0.247 s in the pass (both halves, both iterations: the two serial statistics traversals
  0.160, the waits 0.087) → ceiling 5.555 / (5.555 − 0.247) = **1.047**, under the 1.05 bar on the M5 (*derived*).
  The M2's standalone `end_accum` is 0.157 s with the GPU against 0.106 on the M5 (Part A), so its ceiling may cross
  the bar: P1 is measured out on the M5 and waits on the M2's half.
- **P2, the reference preparation** (`prepare_references_total` in the pass, the padded transforms, expansions,
  projections and the memoization with its tiles): 0.185 s → ceiling **1.034**, under the bar (*derived*); the
  M2's GPU preparation is 0.189 s against the M5's 0.13 standalone (Part A), which on a slower M2 pass is not
  expected to cross 1.05, but the M2's half decides.
- **Neither is measured in on the M5.** The stage that leads the connected pass is the insertion, which neither
  phase touches; its lever is a padded pull (decision 21's second route), a second code path for the maintainer to
  propose under the 1.30 rule.

**Decisions 24 to 28, what was found** (for the review):

- **24** (one image a particle): the fixture makes it (new, decision 33's nearest form); the polar section against
  the image's transform is within the bound measured at box 16 (0.31; 0.28 and 0.19 there, 0.13 and 0.09 at box
  32), the projector's kernel without deapodization being most of that difference. Its first polar normalization
  was wrong by the padding's 8 and made matching random; found by the chain, fixed before anything was frozen.
- **25** (planes from posed particles): CTF X with the shift removed and CTF**2 at the pose's rotation, through the
  entry; with the true poses the maps meet the phantom within the bound measured at box 32 (0.21), at boxes 32 and
  64 and at 2 and 5 iterations; the planted skipped update fails it.
- **26** (the map's scale): convention 1, nothing multiplied; the amplitude 0.91 at box 32 and 0.96 at box 64
  (two iterations), 5 to 6 % apart, no stop.
- **27** (shifts and the pose's start): the start blockdiag(M^T(irot), 1) R_ref holds to 1e-12; the shifts are zero
  in the first iteration and the first's refined ones in the second; matching runs unshifted (decision 34).
- **28** (the pull's unit gate): present at the base (the catch-up's), passing on both builds.

## The M2's half

One command, after Part B is committed (the kit builds its final executable from the checkout's HEAD and refuses
a HEAD that is the base or a checkout with uncommitted changes), on the M2 Ultra at work:

```bash
scripts/hybrid_phase3/run_half.sh out=$HOME/hybrid_phase3 nthr=8
```

It is the M2's setting: three parts of eight (`nparts=3` by default), the chain and `pcg` as one process of 24,
and the chain also as one process of 8 (`one=8` by default, the allocation both machines share). It builds the base
(`871e045`) and the final executable, runs the final one's `hybrid_cycle` checks and the chain's agreement at
`small`, then `step_plans.sh` (the standalone `pcg`, `reproject` and `pose` at `bench` in the bracket base, final,
base and the bracket estimate, measure, estimate), `step_chain.sh` (the chain at `bench` and `small`, CPU and hybrid,
`pcg_iters=2` and `5`, one process of 24 and of 8) and `step_parts.sh` (the parts' phase, three of eight, `bench`
and `small`), and writes `PHASE3_TABLES.txt` in `out`, the one file to bring back. Its exit status is 1 when an
invocation failed. The M5 ran the same steps at `nthr=10` (three of ten, one process of 30 and of 8). On the M5
the matrix took 87 minutes (23:11 to 00:38); the M2 has fewer and slower cores, so the chain's CPU passes at one
process of 8 are its longest part (on the M5 62.5 s a pass at `bench`).

## Commit message

```
Hybrid batch Part B: the connected CPU/hybrid chain, its checks and the planner's key (run mlxf_hybrid_b)

The connected chain of an iteration on the toys' classes (reference preparation, matching, pose, the PCG toy's
host insertion through accumulate_batch, the PCG), two iterations a pass, the second on the first's maps, on the
CPU route or with the GPU's stages (the packed accumulators handed to the device's PCG); its common fixture, one
image a particle with its Cartesian and polar forms; every edge of the handoff table checked by number, each route
equal to its plain composition word for word, seven planted defects each failing its own check; bench_workflow
suite=hybrid mode=cpu|hybrid|agree with pcg_iters=, insert=cpu (gpu refused: no pull exists for the padded
lattice), phase=chain|parts and profile=parts; plan=estimate|measure for the workflows that transform a padded
cube, run_workflow.sh passing plan=measure by default; the M2's half as one script; page 13's rows under measured
plans. Under plan=estimate the identity set, the agreement outputs and the records' deterministic lines are the
base's.

New files:
  src/test/toys/mlxf_toy_hybrid_cycle.f90
  src/test/toys/mlxf_toy_hybrid_cycle_tester.f90
  src/test/oracles/mlxf_oracle_hybrid_fixture.f90
  src/test/bench/mlxf_bench_workflow_hybrid.f90
  scripts/hybrid_phase3/run_half.sh
  scripts/hybrid_phase3/common.sh
  scripts/hybrid_phase3/build_exes.sh
  scripts/hybrid_phase3/step_plans.sh
  scripts/hybrid_phase3/step_chain.sh
  scripts/hybrid_phase3/step_parts.sh
  scripts/hybrid_phase3/tables.sh
  scripts/hybrid_phase3/README.md
  scripts/hybrid_phase3/hybrid_phase3.inf
  AI_notes/notes/completed/mlxf_hybrid_workflow_batch_b_report.md
```
