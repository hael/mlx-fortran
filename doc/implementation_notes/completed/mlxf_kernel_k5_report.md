# Run `mlxf_kernel_k5`: the pose objective of continuous refinement (B2), report

Run of [the K5 plan](mlxf_kernel_k5.md) on the M5 Ultra, in the session, 2026-11-27, in the working tree at base
`3745b11` (nothing committed). The plan's Progress section holds every number with its origin and log; this report
is the summary to read in one sitting. Each phase's diff is in the run's review directory
(`~/agent_runs/mlxf_kernel_k5/review/phase_N.diff`), the cumulative diff in `full_after_N.diff`.

## What was built and what it gave

- **The toy calculator `cartft_calc`** (host, glue, device; SIMPLE's names and dummies): `set_ref` prepares the
  reference on the host (embedded, weighted by the envelope ratio in double, rounded once) and the device transforms
  and expands it to a full cube (E = M + 3) with the Friedel mate's conjugate, so a tap needs no wrap and no branch;
  the slots are staged on the full disk by `set_ptcl` (no library call: a team may fill them) and packed on the
  pixel table at the first evaluation; `predict`, `pose_normal_terms`, `shift_normal_terms` and the addition
  `pose_normal_terms_batch` (many (particle, pose) entries in one evaluation) return SIMPLE's objective, gradient,
  scaled Gauss-Newton matrix and scale from float32 partials added in double and SIMPLE's finalisers.
- **Two forms of the evaluation**: the graph of library operations (the default and the CPU path) and a fused
  kernel (`mlxf_toy_cartft_workspace_fused`: one threadgroup per entry, compensated per-thread partials,
  `simd_sum`, a fixed sum of the SIMD groups), GPU only, kept by the verdict.
- **The toy optimizer `cartft_pose_opt`** with the resumable engine `mlxf_toy_lm_solver` (SIMPLE's `lm_solve`,
  its rules one by one, with the evaluation the caller's: `lm_begin`, `lm_advance`, `lm_answer`): SIMPLE's
  transaction (seed, joint solve within trs and 10 degrees of the seed, commit only a finite and strictly lower
  objective), run in lockstep over a batch (one evaluation of every proposed trial a round, converged particles
  out of the launch, the shell residual once at the end).
- **The pose oracle's self-check asserted** (`oracle_pose`, 33 checks), the fixtures through its public
  interface (`mlxf_cartft_fixture`), the sub-suites `cartft_calc`, `cartft_pose_opt` and the named-only
  `cartft_calc_n64`, the bench `bench_cartft` (`time`, `sweep`, `stages`, `accuracy`).

**The verdict** (decision 20, each form at its canonical configuration, *measured*): the fused form is **kept**,
the graph form stays the default.

| | 1 process (median of five pair ratios) | 3 processes (go to last exit) | 6 processes (reported) |
| --- | --- | --- | --- |
| graph over fused | 6.527, 6.527 | 8.767, 9.045 | 10.607, 10.287 |
| evaluations per second (graph / fused) | 10,000 / 69,000 | 12,350 / 110,000 to 115,000 | 12,470 / 130,000 to 136,000 |

Decision 20's ceiling (the graph pass over the same pass with stored partials) was 23.3 and 23.8; the GPU's
evaluation is 96 % of a graph pass. In SIMPLE's units at one process: graph 2,716 and fused about 18,800
transactions per second, 3.70 passes per solve, 8.1 and 1.2 ns per pixel-evaluation. Neither condition of roadmap
decision 12 holds for either form (no split below 0.8 of one process's rate; the summed footprint at six at most
4.27e10 B for the graph, 2.68e10 B for the fused form).

## Phase by phase

- **Phase 0** (`phase_0.diff`, the plan only): the base built clean and passed; the queue's premises re-checked
  (rank 2g raised `unit_transforms`, not `unit_core`, and touched test files; `BENCHES` 7, `NAMED_ONLY` 5,
  `unit_kernels` 4,076, `seam` 116, Apple questions up to 40); SIMPLE's five open points settled (the FFT's 1/N, the
  wrap of period 2 box, the predicted-reduction floor, one band per batch, rule `mirror` reads names only). Probe A
  (the tree at K5's real gather) built, exact to 7.4e-7 and bit-repeatable; probes C, D (the oracle's 320³ transform
  33.4 s, 1.32 GB) and E (transform and expansion 4.8 ms). Fixed: the tree; the bench's accuracy at box 160.
- **Phase 1** (`phase_1.diff`): the calculator in the graph form, the fixture, the oracle's tester. Stopped once:
  the prediction's per-pixel measure varied five times between seeds; **ruling R1** judged it by a local measure
  (pixels whose gather is at least 1 % of the largest |f|) and a global one. Frozen on seed 1: the terms
  (objective 2.37e-7, gradient 1.26e-7, matrix 1.00e-6, scale 8.67e-7), the prediction (4.68e-6 local, 4.54e-7
  global), the middle fixture (8.80e-6, 7.88e-7), `CARTFT_PARTIALS` 32 from the accumulation table; controls 1, 2,
  3, 4, 6, 11.
- **Phase 2** (`phase_2.diff`): the resumable engine, the optimizer, the seam and off-state checks. The solve alone
  takes the oracle's 4 accepted steps and ends within 6e-16 of its pose. Stopped twice on recovery: SIMPLE's own
  10 degree guard sent one start in eight to another minimum, and the correlation cannot resolve a pose closer
  than about 1e-4 rad in float32; **ruling R2** (starts the reference solve recovers; the correlation's noise-free
  recovery at a fixed 1e-3) and then **ruling R3** (the four recovery and noisy numbers, float32 floors, judged at
  four times their seed-1 values) let it finish. Controls 5, 7, 8, 9, 10.
- **Phase 3** (`phase_3.diff`): the bench; the graph tile 32 frozen from the sweep (0.553 s a batch of 1,500
  against 1.53 s at 64); the bench's accuracy at box 160 frozen (2.38e-5 local, 1.78e-6 global); the canonical
  driver at 1, 3 and 6 processes.
- **Phase 4** (`phase_4.diff`): the ceiling; the fused kernel and its settings; P = 1 for it from its table.
  Stopped once: judged with the graph's numbers its terms reached 2.06 times them on one seed (the per-pixel
  rounding of one compiled loop); **ruling R4** judged the fused terms at four times. Controls 1, 5, 9 on it; the
  sweep (threadgroup 512, quantum 32, all within 5 %), the plain partials not faster: canonical configuration
  frozen.
- **Phase 5** (`phase_5.diff`, the plan only): the verdict above, through the launcher.
- **Phase 6**: the documents (families note, roadmap, toy and test policies, history, index), the last gates,
  this report; the plan moved to `completed/`.

## Evidence against the baseline

- Every existing area keeps Phase 0's count (core 214, array 232, ops 3,132, linalg 714, fft 194, compile 63,
  transforms 308, fast 152, random 486, io 917, distributed 55); `unit_kernels` 4,076 → 4,861 (`oracle_pose` 33,
  `cartft_calc` 269, `cartft_pose_opt` 459, `seam` 116 → 140); the new sub-suites cost 1.50 s in Release (decision
  24's bound 3.0 s).
- Debug and Release from scratch with `MLXF_WERROR`, zero warnings, the fast gate 13 of 13 at every phase's end
  (Release 10.47 s at the base, 10.51 to 11.59 s after); `check_tree` passes (rules `seam`, `mirror`, `arity`,
  `defs`, `nanmax`, `publist`); `SEAM_PENDING` 0.
- Phase 6's gates (`scratch/keep/p6/`): `check_embed.sh`, `check_install.sh --require-gpu`,
  `check_toy_offstate.sh --exec`, `release_gate.sh --allow-dirty` (Debug and Release fast gate 13 of 13): every one exit 0; `check_tree` passed after the last edit.
- Repeatability: every digest equal over invocations (terms, lockstep, the bench at each split and form).

## Decisions taken under delegation

Each is recorded in the plan's Progress under its phase.

- Phase 0: the probes timed one 500-entry launch; the fast gate's time read as the Release CTest total.
- Phase 1: the fixture's blobs 0.6 to 1.2 voxels wide (the first width put the band's edge 8 orders down, where
  the prediction's measure judged near-zeros); the shell residual implemented with its optional dummy in Phase 1;
  a slot whose band or objective differs from the batch's first refused at the upload; full-disk per-slot staging;
  `set_ptcl_cc` and `set_ptcl_euclid` public with mirrored lines (rule `arity`); P frozen over both devices'
  tables; R1's global measure taken per planted pose; control 4 as the planted violation of both prediction
  measures; control 11 as a limit set to half its measured error.
- Phase 2: `lm_options`, `lm_outcome` and the statuses in `mlxf_test_defs.f90` (rule `defs`); the resumable form's
  three procedures; the team's region calls the engine on a concrete array (dispatch inside, nothing allocated);
  OpenMP's default team (no `params` in SIMPLE's `new`); `refine_pose` a batch of one; the shell residual once,
  `passes` counting SIMPLE's; the off-state quadratic in a new host file (decision 23); `cartft_pose_problem` made
  public so the fixture's reference solve uses the one copy of SIMPLE's rules; SIMPLE's policy constants in defs;
  `cartft_judge` takes [frozen, factor].
- Phase 3: the bench's accuracy judged by two numbers like the middle fixture; the sweep skips an over-budget tile;
  phase-flipped observations and unit `sigma2`; the bench's case one record (five dummies); the IEEE overflow note
  at exit recorded, not chased.
- Phase 4: the ceiling's null form records and replays the partials (scratch only); the fused and the graph forms in
  two modules of one folder; the fused form evaluates all active entries in one launch; threadgroup 512 as the
  sweep's best though all were within 5 %; the bench's fused keys and columns.
- Phase 5: the one-process pairs also through the launcher; six processes twice.
- Phase 6: no new wrapper fact for the binding contract (MLX's safe math for custom kernels was inferred from equal
  digests, not measured by a test) and no Apple question (the run met no MLX or mlx-c question).

## Deviations from the plan

- The four rulings R1 to R4 and the standing delegation (`spec/rulings.md`, recorded under decisions 14 and 15).
- The plan's table put `lm_options` and `lm_outcome` in the solver module; rule `defs` put them in defs.
- Files added to the table during the run (each with its phase): the calculator's tester (2, 3), the calculator's
  three files and the mirror ledger (3), `mlxf_toy_cartft_lm_quadratic.f90` (2, decision 23).
- The calculator gained `eval_seconds`, `set_eval_kernel` and `eval_kernels` beside the plan's additions; the batch
  record gained the shell residual.
- Section 5's "Release fast gate 10 of 10" is 13 of 13 at this base.
- The fused form's predict, and the shell residual's launch, stay the graph's (one launch a particle).

## For a CUDA twin

One kernel was kept: the fused pose evaluation (`mlxf_toy_cartft_workspace_fused.f90`, the sources `HEAD`,
`PIXEL`, `TREE`, `cartft_fused_spec`). Its Metal-specific features and their CUDA counterparts:

- `threadgroup float shm[NSG * NS]` (at most 16 x 27 floats, 1,728 B): `__shared__ float shm[...]`.
- `threadgroup_barrier(mem_flags::mem_threadgroup)`: `__syncthreads()`.
- `simd_sum`, `thread_index_in_simdgroup`, `simdgroup_index_in_threadgroup`: a warp of 32 (`threadIdx.x % 32`,
  `threadIdx.x / 32`) and a `__shfl_down_sync` tree or `cg::reduce(tile, x, cg::plus<float>())` (float, so not
  `__reduce_add_sync`); the fixed order of the warps' sums carries.
- `metal::rint`, `metal::precise::cos` and `sin`: `rintf`, and `cosf`/`sinf` without `--use_fast_math`.
- `complex64_t` reads: `float2` (MLX's CUDA complex type).
- No atomics; the early return of a threadgroup past the count is uniform per block, as on Metal. The kernel's
  inputs and outputs are MLX arrays; `cuda_source` is left empty (the CUDA plan's Part B).

## Left open for the maintainer

- Whether the fused form becomes the default (section 6 reserves it); the graph form is the reference and the
  CPU path.
- Whether SIMPLE's plan for B2 is opened (families note, section 9). What such a plan would have to do: a
  resumable `lm_solve` (the loop inverted at each evaluation request), one serial call per batch whose rounds
  thread the host part, the upload of the batch's slots at the first evaluation after the team's `set_ptcl`, and
  the shell residual once per particle.
- For SIMPLE: its 10 degree guard about the start trapped one start in eight on seeds 1 and 2 of the recovery
  fixture, ending 3 to 11 degrees from the truth (R2's note).
- The ratios that the rulings chose after seeing the judged seeds: R1's 1 % cut, R3's and R4's factor 4.
- The IEEE overflow note printed at the test executable's exit (seen since Phase 1, no check fails).

## Proposals for the skills and the register (not applied)

- `mlxf-modern-fortran`: gfortran 16.2 reports `-Wuninitialized` on a local derived-type fixture with allocatable
  components passed to an `intent(out)` builder and read afterwards; a function returning the record avoids it.
- `mlxf-modern-fortran`, Threading: say whether dispatch through a polymorphic dummy inside a region (no
  allocation) is allowed; the run read the rule as against allocation and construction.
- A plan whose gates freeze numbers at a float32 floor should name its judging factor up front (four of this run's
  stops were such spreads).

## Commit message

```
K5: the pose objective of continuous refinement (run mlxf_kernel_k5)

The toys cartft_calc and cartft_pose_opt model SIMPLE's continuous
refinement: the references expanded on the device, the normal terms of both
objectives for many (particle, pose) entries in one evaluation, and SIMPLE's
transaction run in lockstep through a resumable form of lm_solve. The terms
agree with the double-precision pose oracle to about 1e-6 on both devices,
planted poses are recovered, and the lockstep is independent of batch and
team bit for bit. A fused kernel (one threadgroup per entry, a simd_sum tree)
is kept beside the graph form, which stays the default: 6.5 times faster at
one process and about 9 times at three on one part's share of a pass at box
160. Rulings R1 to R4 set the judging of the float32 floors.

New files:
  src/test/toys/cartft/cartft.inf
  src/test/toys/cartft/mlxf_cartft_fixture.f90
  src/test/toys/cartft/mlxf_toy_cartft_calc.f90
  src/test/toys/cartft/mlxf_toy_cartft_calc_mlx.f90
  src/test/toys/cartft/mlxf_toy_cartft_calc_tester.f90
  src/test/toys/cartft/mlxf_toy_cartft_workspace.f90
  src/test/toys/cartft/mlxf_toy_cartft_workspace_fused.f90
  src/test/toys/cartft/mlxf_toy_lm_solver.f90
  src/test/toys/cartft/mlxf_toy_cartft_lm_quadratic.f90
  src/test/toys/cartft/mlxf_toy_cartft_pose_opt.f90
  src/test/toys/cartft/mlxf_toy_cartft_pose_opt_tester.f90
  src/test/oracles/mlxf_oracle_pose_tester.f90
  src/test/bench/mlxf_bench_cartft.f90
  doc/implementation_notes/completed/mlxf_kernel_k5.md (moved from planned/)
  doc/implementation_notes/completed/mlxf_kernel_k5_report.md
```
