# Run `mlxf_catchup`: the toys catch up with SIMPLE `5cab4f524`, report

Run of [the catch-up plan](../planned/mlxf_toy_catchup.md) on the M5 Ultra, unattended, 2026-12-02 00:51 to 04:15
EST, in the working tree at base `8f3106c` (nothing committed). Part A (Phases 0 to 5) and Part B (Phases 10 to 15
and 17) ran as one run (the plan's decision 31); Phase 16 did not run (decision 3: `612a93509` is not confirmed).
The plan's Progress section holds every number with its origin and log; this report is the summary to read in one
sitting. Each phase's diff is `/Users/hael/agent_runs/mlxf_catchup/review/phase_N.diff`, the cumulative diff
`full_after_N.diff`; the records are under `/Users/hael/agent_runs/mlxf_catchup/scratch/keep/records/`.

## What changed, phase by phase

- **Phase 0** (`phase_0.diff`, Progress only): the base built clean and passed 13 of 13 with the GPU on both
  builds; every count, digest and decision 10's table recorded twice; every premise of Part A's rows holds at
  `5cab4f524`; the base executable kept.
- **Phase 1** (`phase_1.diff`): the gridding reconstructor's batch entry is SIMPLE's `insert_planes_batch` (its
  dummy list with `nslabs` and `axis`, its slab rule: the second or third index chosen per batch from the planes'
  normals, `min(n/3, 2 t)` slabs of equal thickness, the plane by plane loop under two threads or when the heaviest
  slab would carry more than 1.5 times a thread's share); the worker `insert_planes_slabs` public with a layout the
  tests force. The bytes stay the plane by plane loop's at every team and layout; the host tables are the base's.
- **Phase 2** (`phase_2.diff`): the PCG's host inner product is SIMPLE's float32 line sums added in double
  (1.4e-8 from the double sum); team identity kept; the ledger declares `mres_at_exit`, `d_raw` and the serial
  density statistics (decision 5).
- **Phase 3** (`phase_3.diff`): the PCG toy accumulates as SIMPLE's workers do, in the new submodule
  `mlxf_toy_reconstructor_pcg_accum` (the per-particle loop over slabs and the batch walk over ranges, equal byte
  for byte at every team, range and chunk tried); within the lattice oracle at N = 8, 16, 32 (largest 1.51e-6);
  the accumulated half solves within the solve's existing tolerances; the device backend refuses accumulation.
- **Phase 4** (`phase_4.diff`): the polar host rows take SIMPLE's float32 distances (reciprocal rounded once) and
  draw (`exp_neg_array`, compensated sum and prefix, float32 variate); every gate and bit identity holds.
- **Phase 5** (`phase_5.diff`): Part A's record; the policies; the list of the pages' stale sentences.
- **Phase 10** (`phase_10.diff`, Progress only): the after-Part-A executable kept; decision 10's table for every
  constant of Part B; the first bracket.
- **Phase 11** (`phase_11.diff`): the GPU pull is asserted equal, word for word, to the host batch inserted by
  slabs (team 4, 7 slabs); its plant (one word moved one unit) fails exactly that.
- **Phase 12** (`phase_12.diff`): the Cartesian calculator's correlation is SIMPLE's residual form on the host, in
  the graph and in the fused kernel (Metal run; CUDA written, see below); the host's sums are SIMPLE's float32
  blocks of 64 pixels. The correlation's largest pose-recovery error fell from 8.6e-4 to 2.4e-7.
- **Phase 13** (`phase_13.diff`): both pose solves stop at `CARTFT_LM_RELATIVE_TOL = 3e-5`, in the toy, the
  fixture's reference solve and the pose oracle's own solve (the one ruled oracle change). Noisy solves end one or
  two passes sooner; nothing frozen moved.
- **Phase 14** (`phase_14.diff`): the shift maps' three device graphs take `shiftmap_draw`'s steps (the shared
  energy removed before rounding, a two-pass maximum, moments about the physical mode, compensated sums); the
  width's variance error fell two to three times.
- **Phase 15** (`phase_15.diff`): a joint or view solve that ends at the disk's rim is valid and not improved;
  the tester asserts it and its plant fails it; every digest and number of the solver is Phase 10's.
- **Phase 17** (`phase_17.diff`): the ledger names one commit and declares the gather's difference; the pages and
  policies describe the forms with the new times; decision 25; the last bracket; the release gates; this report.

## Decisions taken under delegation

Each is recorded, with its reason, in the plan's Progress under its phase.

- *Phase 1:* the slab rule's cases at teams 10 and 30 use boxes 32 and 96 (at box 16 the rule cannot send those
  teams to slabs); `slab_layout` in `mlxf_test_defs`; the worker takes SIMPLE's `rmats`; SIMPLE's line cut; the
  tester grows to about 1,100 lines (no new tester file in Part A).
- *Phase 2:* a bitwise check of the host dot against SIMPLE's arithmetic; no `!$omp simd` on the line sum.
- *Phase 3:* `accumulate_walk`, `set_sym` and `get_raw_accum` public and mirrored; records for the walk's helpers'
  dummies; one weight multiplication; the gate's measure and ceiling (1e-5); the oracle fed through its public
  interface; SIMPLE's chunk and window constants; `abs(...) > 0` for SIMPLE's `==`; the accessor's record allocated
  by the caller; the carried solve on three seeds and both systems.
- *Phase 4:* SIMPLE's `simple_math` procedures as private procedures of the block submodule; the toy's dummy lists
  where SIMPLE's exceed five.
- *Phase 5:* one tester comment added to the phase's row.
- *Phase 10:* the first bracket ran on the CPU route only.
- *Phase 11:* the host batch's team is `REVERSE_TEAM` (4).
- *Phase 12:* the observation's scale as a ninth entry row and the model's power and scale as two more device
  sums; the host's correlation gathers each pixel twice (no allocation in the team's loop); decision 9's maximum
  includes the host route; the device forms keep their own partials.
- *Phase 13:* the oracle imports `CARTFT_LM_RELATIVE_TOL`; the fixture's reference solve takes the stops;
  `test_solve_alone` needed no change.
- *Phase 14:* the tile carries the construction's parts; the physical map built at the physical temperature; a
  pairwise compensated float32 tree where SIMPLE adds rows in double; the rows' loss differences from differences
  of the parts.
- *Phase 15:* `shift_inside_disk` deleted (no caller left); one more assertion (the solve improves without the disk).
- *Phase 17:* decision 25 on both objectives at one and three processes of ten threads; the ledger's comments say
  "the header's commit"; page 13 keeps and labels the rows not timed again.

## Deviations from the plan, and why

- **Files added to a phase's row** (each its own scope, the reason in Progress): Phase 5, the polar host tester's
  comment; Phase 13, `src/test/oracles/mlxf_oracle_pose.f90` (the ruled oracle change lives there, and its
  self-check replays the stop); Phase 14, `mlxf_toy_polarft_workspace.f90` and
  `mlxf_toy_polarft_workspace_shiftmap.f90` (the shared energy can only be removed before the loss is rounded,
  which the construction did).
- **Decision 17's cases** at boxes 32 and 96 rather than 16 (Phase 1, *derived*: impossible at box 16).
- **Decision 9 moves** (each under 4 times, frozen on seed 1 before seeds 2 and 3 were judged): Phase 3's new gate
  `accumulators` 1.18445e-6 to 3.0134e-6 (the error grows with the box); Phase 12 `CARTFT_OBJ_ERR` 2.371977086e-7
  to 2.718100659e-7 (the host's 64-pixel float32 blocks), `CARTFT_MAT_ERR` 1.004261184e-6 to 1.004509048e-6,
  `CARTFT_NOISY_ROT` 1.102257080e-7 to 1.259594049e-7. No other frozen number moved.
- **The device forms' differences from SIMPLE**, declared in the ledger: no double on the GPU (the maps' rows added
  by a compensated float32 tree; the PCG and pose partials added in double on the host); MLX's exponential in the
  maps; no profile counters; the gather's `612a93509` not taken.
- **Timing scope:** the first bracket ran `mode=cpu` (Part A changed host code only); decision 25 ran at ten
  threads a process; page 13's `reproject` rows, six-process column and small sizes were not timed again (decision
  30), and its flags keep the first measurement's one-thread runs.
- **Phase 16** did not run (decision 3).

## The evidence against the baseline

- **Correctness:** every suite the phases touched passes on the CPU device and the GPU in Debug and Release; the
  release gate passed (`gates/`): Debug and Release from scratch, 13 of 13 with the GPU, the installed package with
  `--require-gpu`, the embedded build, the off-state project (with `--exec` too). `unit_kernels` has 4,235
  assertions on the CPU device and 5,674 on the GPU, against the base's 3,923 and 5,360 (*measured*, Phase 0's
  `counts/`): the new tests; no count of a suite fell. Every plant failed its named check.
- **Identities kept:** the plane by plane loop's bytes at every team and layout; the pull's bytes equal the host
  route's, now also through slabs; the walk's bytes equal the loop's; the teams' identities; the solver's digests
  equal Phase 10's.
- **Precision:** the correlation's pose recovery 2.7e-8 to 2.4e-7 (was up to 8.6e-4); the maps' variance error at
  most 2.4e-7 (was up to 6.8e-7); the accumulation within 1.51e-6 of the lattice oracle at N = 32.
- **Times** (CPU route, 3 x 10, `size=bench`, seconds a pass; brackets judge, bases within 5 %): base to after Part
  A `insert` 1.131, `pcg` 0.788, `match` 1.089, `pose` 0.994; after Part A to final 1.001, 1.021, 0.997, 0.831;
  base to final (*derived*) 1.13, 0.80, 1.09, 0.83. The insertion and the polar fill pay for SIMPLE's forms; the
  PCG's float32 line sums and the pose solves' stops save time.
- **Decision 25:** the fused pose kernel over its graph form 5.44 and 7.54 (Euclidean, one and three processes of
  ten threads), 8.32 and 16.52 (correlation): kept.
- **Page 13:** `match` 14.9, `pose` 4.5, `pcg` 2.4 times with the GPU at 3 x 10; the insertion 1.3 times faster on
  the CPU route, now also at one process of 30 threads.

## The state of the CUDA source

The fused pose kernel's CUDA source (`src/test/toys/cartft/mlxf_toy_cartft_workspace_fused.f90`, `CUDA_HEAD`,
`CUDA_POWER`, `CUDA_PIXEL`, `CUDA_TREE`) was changed with the Metal source in Phase 12 (the ninth entry row, the
model's first pass, the residual correlation, `__fmul_rn` wherever a product feeds an addition) and read line by
line against it; `scripts/check_tree.sh` (rule `kcontract`) passes. **It has not been compiled.** The controller,
on a machine with the CUDA toolkit (dell2, or another the maintainer names), runs
`scripts/check_cuda_sources.sh <build> mlx=<MLX tree>` to compile it as MLX does, then on a CUDA device
`mlxf_test_exec test=unit_kernels suite=cartft_calc device=gpu` (with `suite=cartft_pose_opt` and
`suite=cartft_calc_n64`), measures the `CARTFT_*` errors there as the constants' comment asks, and times
`bench_cartft suite=time form=fused` against `form=graph`.

## What is left open for the maintainer

- **`612a93509`** (the gather's centre coefficient): its check, and Phase 16 if confirmed.
- **The CUDA source's compilation and run** (above).
- **A proposal:** freeze the correlation's noise-free recovery as the Euclidean's is (it now sits at 2.7e-8 to
  2.4e-7), in place of the fixed ceiling 1e-3 that the cancelling form needed.
- **A proposal:** the tester's correlation recovery line could name its form (graph or fused): Phase 10's
  condensed table merged them (the 8.6e-4 was the fused form's).
- **A proposal for a check:** rule `mirror` could hold the ledger's header to one commit (acceptance 7 checks it by
  hand today).
- **The insertion and the polar fill** are 13 % and 9 % slower on the CPU route than at the base: the price of
  SIMPLE's forms, which the toys now have.

## Text for the roadmap's row 2n

Delivered 2026-12-02 on the M5 Ultra by run `mlxf_catchup` (unattended, Phases 0 to 5, 10 to 15 and 17; Phase 16 not
run: `612a93509` awaits the maintainer's check), [report](../completed/mlxf_toy_catchup_report.md): the toys take
SIMPLE's forms at `5cab4f524` (the gridding batch entry and slab rule, the PCG's host inner product and its
accumulation in the new submodule `mlxf_toy_reconstructor_pcg_accum`, the polar host rows, the Cartesian residual
correlation and 64-pixel host sums, the solves' 3e-5 stops, the maps' reduction, the rim of the disk); every
identity kept; four frozen numbers moved by decision 9 (at most 2.54 times); the ledger names one commit; page 13
timed again; the fused pose kernel 5.4 to 16.5 times its graph form; the release gate passes; the CUDA source
written, not compiled; awaits the maintainer's read.

## Text for the history (2026-12-02)

- **The toys catch up with SIMPLE `5cab4f524`** (run `mlxf_catchup`, the M5 Ultra, 00:51 to 04:15, unattended;
  nothing committed). Part A: SIMPLE's batch insertion and slab rule, the PCG's float32 line sums and its
  accumulation (`mlxf_toy_reconstructor_pcg_accum`), the polar host rows' single-precision arithmetic. Part B: the
  Cartesian correlation's residual form (recovery error 8.6e-4 to 2.4e-7), SIMPLE's 64-pixel host sums, the pose
  solves' 3e-5 stops (the pose oracle's solve too, as ruled), `shiftmap_draw`'s reduction in the maps' graphs (the
  width's error two to three times smaller), a solve at the disk's rim valid and unimproved. Decision 9 moved
  `accumulators` (new), `CARTFT_OBJ_ERR`, `_MAT_ERR` and `_NOISY_ROT`. On the CPU route at 3 x 10 the insertion is
  1.13 and the polar fill 1.09 times slower, the PCG 0.80 and the pose refinement 0.83 times as long; the fused
  pose kernel stays 5.4 to 16.5 times its graph form. The gather's `612a93509` is not taken until the maintainer's
  check; the CUDA source is not compiled.

## Text for the crossings ledger

- **Crossing 2** (SIMPLE's batch entry differs from the toy's): **closed** by run `mlxf_catchup` (2026-12-02): the
  toy's `insert_planes_batch` has SIMPLE's dummy list, slab rule and constants, its worker is forced on both axes by
  the tests, the bytes are the plane by plane loop's at every team, and the ledger's line is mirrored.
- **Crossing 9** (the pin has drifted): **closed** by the same run: every diff since the old pins was read against
  the toys' members (the plan's section 2, re-checked in Phase 0); the changes in code the toys carry were taken,
  those in code they trim move the pin only, and the ledger names `5cab4f524` alone.
- **The lift the plan's decision 5 offers:** the toy keeps the PCG's density statistics serial, so that `end_accum`
  does not depend on the team; the order-preserving assembly of the hybrid plan's decision 2 is offered to SIMPLE as
  a lift, for SIMPLE's plan to measure there.

## The commit message

```
The toys catch up with SIMPLE 5cab4f524: batch insertion, PCG sums and accumulation, polar rows, residual correlation, stops, maps, rim

Part A (host routes): the gridding reconstructor's insert_planes_batch takes SIMPLE's dummy list and slab rule
(the slabs' axis and count per batch, the plane by plane loop under two threads or when a batch cannot be
balanced), with its worker public and forced by the tests; the PCG's host inner product is SIMPLE's float32 line
sums added in double; the PCG toy accumulates prepared planes as SIMPLE's workers do (the per-particle loop and the
batch walk); the polar host rows take SIMPLE's single-precision distances and draw.

Part B (device forms): the Cartesian calculator's correlation is SIMPLE's residual form on the host, in the graph
and in the fused kernel's Metal and CUDA sources (the CUDA source not compiled), and its host sums SIMPLE's float32
blocks of 64 pixels; both pose solves, and the pose oracle's solve, stop at CARTFT_LM_RELATIVE_TOL = 3e-5; the shift
maps' graphs take shiftmap_draw's reduction; a joint or view solve at the disk's rim is valid and not improved.

The mirror ledger names one commit and declares the gather's change 612a93509 as not taken; the pages and
policies describe the new forms and times; four frozen numbers moved by the plan's decision 9.

New files: src/test/toys/recon/mlxf_toy_reconstructor_pcg_accum.f90,
doc/implementation_notes/completed/mlxf_toy_catchup_report.md.
```
