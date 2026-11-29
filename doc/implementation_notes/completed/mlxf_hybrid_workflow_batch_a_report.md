# Hybrid workflow batch, Part A (Phase 0 on the M5): report

Run `mlxf_hybrid_a`, M5 Ultra, 2026-11-29 12:20 to 13:30 EST, base `9badaae4bc645c7fd4f2ff8618d3c6ef579f7861`
(the sources of `872cbb4`). Plan: [mlxf_hybrid_workflow_batch.md](../planned/mlxf_hybrid_workflow_batch.md); its
Progress entry of this run holds every number with its log. Evidence lives under
`/Users/hael/agent_runs/mlxf_hybrid_a/scratch/keep` (`keep/` below). The diff is
`/Users/hael/agent_runs/mlxf_hybrid_a/review/phase_0.diff`. Phase 0 is done. The run stops at the hold of
decision 18; the M2's half of Phase 0 is still to run.

## What changed

Phase 0 adds measurement only: profile rows in a pass that runs only when asked for. No numerical routine, default,
timing boundary or existing output changed. The identity set and the agreement modes give the same output as the
base, and the unprofiled passes run in the base's time.

- `bench_workflow` takes a new key, `profile=parts` (modes cpu and gpu). With it, one more pass runs after the
  record's existing lines are read, and the record gains lines that begin with `parts `. Without it, every added
  statement sits behind a toy flag that is off.
- `reconstructor_pcg` splits `end_accum` into the two traversals of the density, the host's elementwise work, its
  transforms, the device's graphs and four waits. On the device the finalisation is evaluated in three parts, under
  the profile only. The new bindings are `set_profile`, `profile_seconds` and `reconstructor_pcg_workspace%eval_part`.
- `polarft_calc` and `polarft_workspace` split the reference preparation:
  - on the host: the gather, the setting of the sections, and the memos' transforms;
  - on the device: the projection, the sections, the ring transforms' graph and wait, the tiles' graph, the tail,
    and the tiles' wait.

  The grouped rows `prepare_references_total` and `projection_and_memoize` are added beside them. The new bindings
  are `set_prep_profile`, `prep_profile_seconds` and `polarft_workspace%set_prep_profile` / `%prep_seconds`.
- `scripts/toy_mirror.txt` has seven new addition lines.
- The plan's file table has two changes:
  - a row giving `mlxf_toy_polarft_core.f90` and `_core_mlx.f90` to Phase 0, because `vol_pad2ref_pfts_opt` lives
    there;
  - `toy_mirror.txt` moved to its own row, for phases 0 and 3.

Thirteen Fortran files and two text files changed. The only new file is this report.

An independent review of the diff found no effect on the unprofiled path and no numerical effect under the profile,
and four slips on the profile's error paths: a lost reason, an overwritten reason, a failed evaluation that went on,
and a misplaced comment. All four were fixed, and the final executable was verified again.

## Decisions taken under delegation

All are recorded in the plan's Progress entry.

1. The parts are timed in a pass of their own, so the existing profile pass, its rows and the exit times stay as
   they were.
2. The two file-table additions above.
3. The device parts are separated by evaluating intermediates apart, under the profile only. The maps come out the
   same bits with the profile on and off, on both routes (`keep/handoff/h0_profile_bits.out`). On the polar route
   the extra evaluations take about a microsecond: they are no-ops.
4. Decision 20's scratch copy changes only the two planner calls for the padded cube. The memos' one-dimensional
   plans may be made on the caller's buffers, which a measured planning would overwrite.
5. The agreement modes run at 10 threads.
6. Base and instrumented executables were run interleaved, base, instrumented, base, instrumented. At bench the
   measured-plan executable ran after each instrumented run, so that decision 20's comparison shares the same time
   window.
7. The search for the cause of 0.845 s against 0.665 s stopped at about 25 minutes, once both values had appeared
   in this one session.
8. The raw records' SHA-256 are listed per directory in manifests; the manifests are listed below.

## Deviations

- The machine section's configure flags `-DNICE=OFF -DUSE_ARCHOPT=ON` are SIMPLE's options, which this
  `CMakeLists.txt` does not have. The run's own command lines were used, with `cmake --build -j 12`.
- I did not run a build without FFTW. Its refusal case belongs to the implementation phases' common gate, and
  nothing in this phase touches it.
- Step 4 asks that the instrumented passes fall within step 2's spread. For `reproject` at bench on the CPU route,
  step 2's spread (0.15 %) was measured in the machine's fast state, and step 4 ran in the slow one. There the base's
  own pair spread 1.1 to 1.2 %, and the instrumented runs came out 1.2 % faster. Every other workload was within
  the base pair's own range in the same window, the largest step being 1.0 %.

## Evidence against the base

| Check | Result | Where |
| --- | --- | --- |
| Debug and Release from scratch, warnings as errors, fast gate | base and final sources: 0 warnings, 13 of 13 | `scratch/logs/base_build_*.log`, `instr_build2_*.log` |
| `scripts/check_tree.sh` | passes, base and final | `scratch/logs/check_tree_base.log`, the gate logs |
| `mode=agree` at `small`, five workflows | 4 of 4 assertions each; on the instrumented executable `pcg`'s and `reproject`'s output is identical to the base's | `keep/records/agree_small_{base,instr}` |
| Identity set and off-state check | instrumented equals base byte for byte | `keep/records/identity_{base,instr}/identity.txt` |
| Unprofiled passes, base against instrumented, interleaved | within the base pair's spread in the same window | `keep/records/step4_ab` |
| Profile on against off, PCG maps at 2 and 5 iterations | 0 differing words, host and device | `keep/handoff/h0_profile_bits.out`, `h0_profile_bits_final.out` |
| After the review's fixes: final executable | identity set equal to the base's, agreement modes pass, unprofiled passes within the base pair's spread (B F B F at bench) | `keep/records/identity_final`, `agree_small_final`, `step4_ab_final` |

Executables, SHA-256:

- base Release `b1f576551b12c1ff285bfe5a0b3a6d8ca8c4b6033b5889e33f1e6fb9a3dbccd5`;
- base Debug `3a2ff6a4155e76dd1cd7780dee79b6a9612923ee69e1bf9f1e70695773229406`;
- instrumented Release, first build (the profiles and the first A/B)
  `5c5719aca782b7c32ce9596ceed823bf7d22bee3e1bd18f7acedd16c136d9979`;
- instrumented Release, final build after the review's fixes `fcc382fa6c91daceec744403979117e938077d1469bc94a7effe543cb6565fcd`.

Manifests, SHA-256 (each lists every file of its directory under `keep/records`, or of `keep/<dir>`):

| Manifest | SHA-256 |
| --- | --- |
| `records/SHA256SUMS.step2_base` | `5845187b9783d85d1fb0bf2c38a675ce073978e01a4d3ceb6783109575eaed1f` |
| `records/SHA256SUMS.step3_fftw` | `4cd4dbe673ba647a601b9256e1119fe3828fbefd5529f417227a9df9c736f0d7` |
| `records/SHA256SUMS.step3_measure` | `224920cfc67f9cb0e72adbe3042865b8349e22958f547c399754a03e69b7b324` |
| `records/SHA256SUMS.step4_ab` | `1f19b55ee668cc732e7b6e053d55d2f0bc4c288badbc5998a3d6b4adb86f110e` |
| `records/SHA256SUMS.step4_ab_final` | `97b9f7dd57ef350b2d1feeaff5cb871aee0a873191c0fff3c71bf0b544b147b3` |
| `records/SHA256SUMS.step4_parts` | `212de80eaaa676b63c06d3d06514f266861e0615fabc860d4409e252703982a2` |
| `records/SHA256SUMS.identity_base` | `d6a58d375af6ac6e11d7f063e7e6fab657ebdf9bea030ba0b2e7ce8ccf81503b` |
| `records/SHA256SUMS.identity_instr` | `3281407df131066d92587884963722775e47dc11e2935780f9b63ceb1e849607` |
| `records/SHA256SUMS.identity_final` | `d1686cde225e68d492f9230a8cdea9e7d6393328db077530e82aa380a6ab3c6d` |
| `records/SHA256SUMS.agree_small_base` | `cbe6ff9df418fa91281db9f4485f1ba388fa5bb1687262e2f1dbb60ddd2c9665` |
| `records/SHA256SUMS.agree_small_instr` | `d9c413d3d7256e18fbfae90a6922512f23790e8aa6a01b168417903a943f21e9` |
| `records/SHA256SUMS.agree_small_final` | `49854385778fe6b8357be8425ac4d72abbcabab1e3eb26d5ccddf24adeaccef6` |
| `records/SHA256SUMS.parts_try` | `095c45e120775bac864ad423ba74933ac12d41b04665be8836fb71f212bf6d85` |
| `records/session_state_1255.txt` | `74ebf67d16c12b8fa0ea98aabbea96e19a21eec3113d1455ef89e313f98bf96a` |
| `handoff/SHA256SUMS` | `2437823b1cbed4ba47bb8a41ecf1d12c85b17bc9d906dc55e59d451c451cbaa7` |
| `fftw_plan/SHA256SUMS` | `6bda4c4d32cea7f95da6d332d4c2f03adb2331e7f251e5571f38c6d839f7d6e7` |
| `tools/SHA256SUMS` | `ec4ae0fd9346c40d230e6a9e4fc524449d9934f324028068e665d201768965e1` |
| `ledger/SHA256SUMS` | `6da621c60d6158b916dc0dd48b2d35cfddb83eccffe4552b72f91ca98db7a348` |
| `instr/SHA256SUMS`, `instr_v1/SHA256SUMS` | `4ea449a58ae9391e1c93c56d3de4b466b2353bdfa2e9501c8cadd85b60733081`, `dcbfa524534268f914ca832c6c69a157e25ffe0bf4a5a90acccfe9bd56391e09` |

## For the hold

Every number is *measured* on the M5 unless marked otherwise. The M2's half has not run. Decision 18 asks for the
A/A spreads on both machines, so these rulings can be prepared now but not closed.

### 1. The insertion-to-PCG mapping (decision 6): blocks P3

- **H1** (oracles, double precision; smallest case N = 8, one plane). The two conventions take different pixels:
  64 against 49. The numerator totals differ by 1.56 to 1.58, not by the 2 of the factors 4 and 8. The density
  totals differ by 0.74 to 0.84, not 1.
- Reindexing native voxel (h, k, l) to padded voxel (2h, 2k, 2l) with the best scale leaves a relative residual of
  0.42 to 0.64. 67 % of the padded density lies on odd voxels, which no native voxel maps to.
- **H2** (the PCG toy, N = 32). The factor is an exact map scale: 2b gives 2x and b/2 gives x/2, bit for bit, on
  both routes, at 2 and 5 iterations.
- So the geometry does not match, while the scale is harmless.

*Recommendation:* in P3, give the insertion toy a padded-lattice entry that deposits as the PCG's lattice oracle
does:

- coordinate 2 (h, k, 0) R;
- the full disc h² + k² ≤ (N/2)², each Friedel mate its own pixel;
- three taps that wrap modulo 2N;
- packed (N+1, 2N, 2N), without the conjugate fold.

Check it against `oracle_recon_lattice`. Keep the old entry and its default as they are. Carry the numerator's
factor exactly: either deposit with 8, or deposit with 4 and multiply by an exact 2 at the handoff (H2 shows that
the two agree).

For decision 16 there is a second question. Today's GPU pull exists for the native grid only. So `insert=gpu` in
the hybrid chain needs either a padded pull (new device work, measured under the 1.30 rule), or `insert=gpu` stays
on hold until one exists.

### 2. Decision 19: the host route's reference setting

At bench, three processes of ten (slow state, `keep/records/step4_parts`), `vol_pad2ref_pfts_opt` takes 0.731 to
0.734 s:

| Part | Seconds |
| --- | --- |
| gather | 0.610 |
| `set_refs` (the sections' copy through double precision into the staging) | 0.032 to 0.034 |
| `flush_memos` (the memos' transforms, one section at a time on one thread) | 0.095 |

The setting and memoizing together are 0.126 s, which agrees with the plan's 0.123 s.

*Recommendation:* in scope, as the plan proposes. The ceiling is (*derived*) about 1.18 on this pass if all
0.126 s could go, and 1.04 if only the copy could. So the gain is in parallelizing or merging the flushes rather
than in the copy. The memos' bits must not move.

### 3. Decision 20: how the CPU routes plan their transforms

The plan's premise was a 4.2× slowdown under FFTW's estimate, measured on the dell. It does not hold on this Mac.

Standalone, the padded cube's transform pair:

| Cube, threads | Estimated plan (s) | Measured plan, five fresh plannings (s) |
| --- | --- | --- |
| 320³, 10 | 0.0253 | 0.0217 to 0.0286 (does not settle) |
| 320³, 30 | 0.01156 | 0.0099 to 0.0116 |
| 128³, 10 | 1.73e-3 | 1.32 to 1.69e-3 |
| 128³, 30 | 1.52e-3 | 1.29 to 1.32e-3 |

One measured planning costs 1.1 to 4.2 s; a second one, with FFTW's accumulated wisdom, costs milliseconds.

In the workflows, paired in the same window:

- **CPU `pcg` at bench:** 0.722 and 0.722 s against the base's 0.769 and 0.769 s, 6.0 % faster. The spreads are 0.2
  to 1.0 %, so the gain is beyond them: `solve_5` −7 %, `solve_2` −6 %, `end_accum` −3 %.
- **CPU `reproject` at bench:** 0.837 and 0.837 s against 0.845 and 0.844 s, within the spread. `pad_fft` did not
  move.

*Recommendation:* the measured plan is faster beyond the spread for `pcg` only, by 6 %. By decision 20's own rule,
the CPU routes would plan as SIMPLE's production does: measured, with the estimate kept for the identity tests.
Page 13's `pcg` row would become about 0.72 / 0.25 s, a ratio of 2.9 instead of 3.1 (*derived*). `reproject`'s rows
stay as they are. Because 6 % is small and measured planning breaks bit identity between processes, the
alternative is to keep the estimate and state the 6 % on page 13. I lean to the measured plan: it is fairer to the
CPU, and the code change is one flag behind a switch.

### 4. Decision 18's two thresholds against this machine's noise

A/A spreads, two or three invocations of one executable (step 2 and the base pairs of step 4):

| Workload | CPU | GPU |
| --- | --- | --- |
| `pcg` bench | 0.06 to 0.23 % | 0.38 to 2.8 % |
| `pcg` small | 0.07 to 0.94 % | 1.9 to 7.3 % |
| `reproject` bench | 0.15 to 1.2 % | 0.41 to 5.8 % |
| `reproject` small | 0.3 to 4.9 % | 0.16 to 61 % |

- **The bar of 1.05 on the pass** is above the noise at bench on the CPU route, and above most of the GPU route's
  (`reproject` GPU reaches 5.8 %). At small it is not above the noise.
- **The bar of 10 % with twice the spread on the operation** is above it:
  - `end_accum`'s spread across invocations is 1.5 % (CPU) and 0.2 % (GPU);
  - `prepare_references_total` follows the whole `reproject` pass (CPU 1.2 %, GPU up to 5.8 %).
- **A larger effect is the machine's state.** On the CPU route `reproject` has two states 25 % apart within one
  session (0.675 s at 12:29, 0.84 s at 13:00, same executable, all parts alike, 25 % more user time). The 0.845 s
  of the November report is the slow state.

*Recommendation:* keep both bars, judge them only on interleaved pairs at bench, and add to the protocol a base
invocation before and after each candidate. A comparison across half-hours, or with a number from another session,
is not a base.

### 5. What else blocks P3

- **One particle in both forms** (handoff edge 3). No code makes the polar section and the Cartesian transform from
  one image. The match and pose fixtures are separate.
  Smallest case: one particle at box 16, its polar samples against its Cartesian transform interpolated at the same
  (h, k), within the interpolation's bound.
- **Planes from posed particles** (edge 5). The workflow's insertion planes are seeded random numbers. P3 needs CTF·X
  and CTF² prepared from the posed, shifted particle.
- **The map's scale.** The PCG's map is read unscaled by the Euclidean objective, and the ruling forbids rescaling
  on that route. So the numerator's factor (H2) has to be chosen so that the map's amplitude matches the particles'.
  Smallest case: the fixture's solve at N = 32, five iterations, against its phantom by least squares.
- **Shifts** (edge 4). Matching's 3D strategies return no shift. A shift-map shift enters the pose as Mᵀ u, scaled
  by box_crop / box. The pose's start rotation is established on the oracles (H5):
  R_start = blockdiag(Mᵀ(irot), 1) R_ref, that is ψ = 360° − the irot angle.
- **The pull's identity has no unit gate.** Only `mode=agree` asserts it: 0 differing words of 12,441,600 at bench.
  The unit tester prints the count but does not assert it.

### 6. What the M2's half must repeat

Use the same commit, `MLX_ENABLE_TF32=0`, three parts of eight in place of three of ten, and one of 24 in place of
one of 30.

- **Step 2:** `MLXF_TEST_EXEC=<base exe> scripts/run_workflow.sh <pcg|reproject> nparts=3 nthr=8
  size=<small|bench> passes=9 mode=both out=<dir>`. `keep/tools/step2.sh` with `nthr=8`; `pcg` runs as 1 × 24.
- **Step 3:** `fftw_plan_bench <128|320> <8|24> <estimate|measure> <1|5>` (`keep/fftw_plan/fftw_plan_bench.f90`,
  linked `-lfftw3f_threads -lfftw3f`, or `_omp` where that is what the build finds). Then a scratch copy with the
  two cube planners set to `FFTW_MEASURE`, and `run_workflow.sh <pcg|reproject> nparts=3 nthr=8 size=bench
  mode=cpu`, interleaved with the base.
- **Step 4:** `keep/tools/step4_ab.sh` and `step4_parts.sh` with `3 8` and `1 24`. The parts' runs are
  `RUN_PARTS_BENCH=bench_workflow RUN_PARTS_SUITE=<wf> RUN_PARTS_UNIT=units scripts/run_parts.sh <exe> <np> <nt>
  <dir> mode=<cpu|gpu> size=<s> passes=9 profile=parts`.
- **Every timed step:** record `uptime`, `pmset -g therm` and the processes above 5 % CPU before and after
  (`keep/tools/timed.sh`), and each part's user time from `time.log`.

## Left open

- The hold's rulings above, and the M2's half.
- Proposals, none of them applied:
  - `doc/policies/test_environment_policy.md` (phases 3 and 4) could name `profile=parts`;
  - the skill `mlxf-agent-runs` could note the machine's two states for 3 × 10 CPU passes and the
    before-and-after base invocation.

## Commit message

```
Hybrid batch Part A, Phase 0 on the M5: profile rows of end_accum and of the reference preparation, behind
bench_workflow's new key profile=parts; the baseline, A/A spreads, FFTW planning measurement and handoff table
recorded in the plan's Progress

The parts' profile runs as one more pass after the record's existing lines, only with profile=parts; without it
every added statement sits behind a toy flag that is off, and the identity set, the agreement modes and the
unprofiled timings match the base. reconstructor_pcg times end_accum's two density traversals, elementwise work,
transforms, graphs and waits; polarft_calc and polarft_workspace time the gather, the setting, the memos'
transforms, the projection, the ring transforms and the tiles, with the grouped rows prepare_references_total and
projection_and_memoize. scripts/toy_mirror.txt gains the seven addition lines; the plan's file table gives
mlxf_toy_polarft_core(.f90, _mlx.f90) and toy_mirror.txt to Phase 0.

New file: doc/implementation_notes/completed/mlxf_hybrid_workflow_batch_a_report.md
```
