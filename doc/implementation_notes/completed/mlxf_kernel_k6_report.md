# K6 report: the insertion of particle planes into the Fourier volume (run `mlxf_kernel_k6`)

Plan: [`planned/mlxf_kernel_k6.md`](../planned/mlxf_kernel_k6.md) (its Progress section holds every number with its
log). Machine: the M5 Ultra, in the session, 2026-11-27. Base: `913f560` (K5 committed); nothing is committed, the
change is the working tree. Diffs per phase: `/Users/hael/agent_runs/mlxf_kernel_k6/review/phase_N.diff`.
Rulings of the run (`spec/rulings.md`): R1 and R4 (Hans: the ceilings of T1, T5, T2 and T3), R2 and R3 (the
controller, under the standing delegation: the adjoint's float32 floor), R5 and R6 (file-table rows).

## What was learned

- **A deterministic GPU insertion costs nothing.** The kept form, a pull (one thread per voxel adds the batch's
  terms in SIMPLE's order, each voxel written once) whose stencil comes from a pre-pass (one thread per pixel and
  plane copy), inserts a batch of 500 planes at n = 160 in 0.026 s, 0.69 to 0.70 times the atomic kernel's seconds of
  the same session (*measured*). The plan's estimates did not hold: 1.66 (extrapolated from n = 64 and 96 by run
  `mlxf_kernel_forms`) and the draft's 27 (plain pull), 6 (pre-pass) and 3.5 (pre-pass and lists). The plain pull
  alone measured 1.04 to 1.09.
- **SIMPLE's order is reproducible on the GPU.** The pull equals the host route (SIMPLE's loop in single precision,
  with its colours of h lines) bit for bit at n = 16 and n = 160 on every fixture. Decision 9 asked only for
  repeatability; the identity came from pinning every `a b + c` to one rounding on both sides (`fma`,
  `precise::divide`) and adding in the same order. An integration can take the host route's bits as its acceptance.
- **The kept form is repeatable** over repeats, invocations, batch splits (500, 250, 1) and tile shapes (8 x 8 x 8,
  4 x 8 x 8, 4 x 4 x 4): one digest, `43DDACE992EEDB5E`. `mlx_scatter_add` is repeatable on the CPU device and not on
  the GPU (1.16e6 to 1.17e6 of 2.34e6 voxels differ between runs).
- **Accuracy sits at the float32 floor** of the window's edge: voxels at the lattice's outer edge, whose terms all
  come from taps where one unit of a coordinate moves a weight about 14 times as much per axis. The guessed ceilings
  of T1, T2, T5 and T3 were below twice what float32 gives; Hans ruled 2e-5 (T1, T3, T5) and 1e-5 (T2).
- **Two traps, one compiler and one Metal.** (1) A test reference written to round once in double precision
  (`real(real(a, real64) * b, real32)` and a sum) was folded back to single precision and contracted into an fma by
  GNU Fortran at `-O3`; it judged the graph form 50 float32 units off until its intermediates were `volatile`.
  (2) On a grid that is not a multiple of the threadgroup, Metal reports the smaller `threads_per_threadgroup` of an
  edge group, so a tile placed as `group index x size` lands in the wrong place; the pull takes its tile from
  `thread_position_in_grid - thread_position_in_threadgroup` and its size from `par`. n = 16 did not show it; n = 160
  did (errors of 1.0 in 4,864 voxels).
- **What did not pay**: tile lists made on the host (0.92 to 0.94 of the kept form), tiles of 4 x 8 x 8 and 4 x 4 x 4
  against the pre-pass (1.09 to 1.21, under the 30 % rule), a plain wait instead of the asynchronous submission
  (14 % slower: 0.0418 against 0.0367 s a batch).

## What changed, phase by phase

- **Phase 0** (`review/phase_0.diff`): the bench `mlxf_bench_reconstructor` with suite `probe` (scatter-add, the
  coordinate's bits, a kernel object's inputs, the null walk, `argsort`); the registry, `bench.inf`, the map. The
  queue re-checked (order K4, K3, K5, K6, K7 corrected; Apple questions end at 40).
- **Phase 1** (`phase_1.diff`): the records of decision 3 and the tolerance table in `mlxf_test_defs.f90`; the
  fixture `mlxf_oracle_insert_fixture` (the probe's fixture moved, the probe and the kernel-forms bench re-pointed,
  their tables reproduced); the class `reconstructor` with its host route, the driver `calc_3Drec`
  (`mlxf_toy_matcher_3drec`), the glue, the workspace with the graph form; the tester (`reconstructor`,
  `reconstructor_n16`, `reconstructor_host`, `oracle_gridding`); the seam's cycles and refusals; both ledgers; the
  off-state program, its CMake list and `check_toy_offstate.sh` (the host table); the host fixture; the bench's
  `accuracy`, `repeat`, `driver`. Three stops for rulings (R1, R2/R3, R4).
- **Phase 2** (`phase_2.diff`): the pull (`mlxf_toy_reconstructor_workspace_pull`), the forms of the insertion
  (`REC_FORMS`, `set_insert_form`), the driver's stages timed, the null insertion; the pull on the GPU in every
  test; the batch splits; the remaining controls.
- **Phase 3** (`phase_3.diff`): the variants built and judged; the pre-pass kept, the lists and the plain pull's
  in-kernel stencil removed; the part protocol of `run_parts.sh` in the bench; R5.
- **Phase 4** (`phase_4.diff`): the inquiry `kernels_made`; decision 24's table, the parts at 1, 3 and 6 processes,
  decisions 28, 29 and 14; R6.
- **Phase 5** (`phase_5.diff`): the Apple questions (12 amended, 41 new), the families note (family C, row K6, 2a
  row C), the roadmap (rank 2's item, decision 14's outcome), the history, the toy and test policies, the index, this
  report, the last-phase gates.

## Decision 24's table (laid out without a verdict)

One half of `calc_3Drec` at n = 160, two batches of 500, median of 6 of 9 passes, load 1.0 to 2.5 (*measured*):

| | seconds per batch of 500 | plane copies per second |
|---|---|---|
| kept form, GPU (insertion split 0.026) | 0.0367 / 0.0369 | 13,644 / 13,538 |
| graph form, GPU | 0.432 / 0.475 | 1,158 / 1,052 |
| graph form, CPU | 6.540 / 6.727 | 76.5 / 74.3 |
| atomic kernel, same session | 0.0375 | |
| SIMPLE, *derived* and unmeasured (decision 26) | about 0.05 on 30 threads at perfect scaling | |

Parts (`run_parts.sh`): 13,600 to 13,700 plane copies per second at one process, 21,600 to 22,600 summed at three,
23,000 to 27,600 at six; a process's footprint 4.2e9 to 4.4e9 B, MLX's peak 8.3e8 B.

## Decisions taken under delegation

Each is recorded in Progress under its phase:
- Phase 0: the probes as items of suite `probe`; the triples and seeds of the coordinate probe; the scatter's
  deposits made on the host; the null walk's tile reach; the bench in `BENCHES` only (`NAMED_ONLY` lists
  sub-suites).
- Phase 1: the host route pins every `a b + c`; a copy's rotation is rounded once from double precision; the planes'
  limits that make the insertion read k up to nyq - 1; SIMPLE's two floors in `compress_exp` and the oracle's density
  floor in `sampl_dens_correct`; the dummy `parts` of `write_state_half_partial`; the weight a member of `ori`; the
  window's coefficients a third statement in the host module; `INSERT_PROBE_SEED`; the gate as twice the frozen
  error with unfrozen rows run on seed 1 only; the host fixture as a new file; the GPU's T3/T4 freeze as the
  largest of three runs; controls planted in scratch copies; `kill` forgets the last refusal; `volatile` in the
  fixture's coordinate; the driver's module in lowercase (decision 2's fallback).
- Phase 2: the pull judged by the graph form's frozen GPU rows; `REC_FORMS` with `auto`; the null insertion in the
  pull's submodule; the tile's extents in `par`; the stages timed in the host class.
- Phase 3: the variants behind `REC_FORMS` codes while judged; the lists judged with the pre-pass; the pre-pass's
  object sized at its first batch; the part protocol in the bench; RUN_PARTS_LOAD = 4; the plain pull's in-kernel
  stencil removed as the losing path.
- Phase 4: decision 14's alternative measured in a scratch copy only; decision 29's per-object cost bounded, not
  separated; RUN_PARTS_LOAD = 4.

## Deviations from the plan, and why

- **The tolerance ceilings** of T1, T2, T3 and T5 were changed by rulings R1 and R4 (the guessed ceilings sat under
  twice the float32 floor); T6 by R2 and R3 (a float32 floor, not repeatable on the GPU, frozen over forms, devices and
  30 GPU runs, about 2,100 times under its ceiling for the numerator and 500 times for the density).
- **The control "the colour order reversed" is caught by no gate**: accuracy and the batch-split identity cannot see
  the order of addition; only the reported identity with the host route moves (0 to 2,318 of 6,174 voxels).
  Decision 21 names decision 11's gate for it, which cannot catch it, and decision 9 keeps the identity a report;
  acceptance 7 is therefore met for every control but this one. A gate on the host route's bits would catch it
  (proposal below).
- **The pull is judged by the graph form's frozen GPU rows** rather than rows of its own (the stricter reading of
  "against the frozen tolerances").
- **The plain pull's code is gone**: the kept form is the pre-pass, so the plain stencil is the losing path; its
  bits and times stay in Progress.
- **The driver's module is `mlxf_toy_matcher_3drec`** (decision 2's named fallback; the off-state build reads the
  seam ledger in lowercase).
- **File-table rows** grew where the work needed (R5, R6, and the host fixture's new row in Phase 1).
- The plan stays in `planned/` (its file-table row); the index says it moves to `completed/` after the read.

## Evidence against the baseline

- Base, Phase 0: Debug and Release green, `unit_kernels` 4,861, fast gate 10.4 s (`scratch/keep/phase0/`).
- End: Debug and Release from scratch with MLXF_WERROR, zero warnings; `unit_kernels` 5,566 (+705: `seam` 24, the four
  new sub-suites 681), every other area unchanged; the static gate, `check_toy_offstate.sh --exec` (the polar,
  neighbourhood and gridding host tables byte for byte), `release_gate.sh --allow-dirty` (install, embed, off-state on
  an export, Debug and Release) and the Release fast gate 10 times of 10 (`scratch/keep/phase5/`).
- The probe's K2 table and the kernel-forms digest `69E0B77A01359E6B` reproduced after the fixture's move.
- All 18 rule controls of Phase 1 and the pull's controls of Phase 2 caught, but the colour order (above).

## For a CUDA twin (the standing ruling)

Two kept kernels, both built through `mlx_custom_kernel` with MLX arrays only and no host path around them; their
sources, launch specs and graph form are together in `mlxf_toy_reconstructor_workspace_pull.f90`; `cuda_source` is
empty (the CUDA plan's Part B). Neither uses threadgroup memory, SIMD-group functions or atomics. What a twin needs:
- the thread's place: `thread_position_in_grid` and `thread_position_in_threadgroup` become `blockIdx * blockDim +
  threadIdx` and `threadIdx`; the grid's edge needs the same bounds guards (CUDA launches whole blocks);
- `metal::fma` becomes `fmaf`, `metal::round` `roundf` (both half away from zero), `metal::precise::divide` an IEEE
  division (`__fdiv_rn`, or the default without fast math), `metal::floor` `floorf`;
- `complex64_t` is MLX's complex type on both backends;
- the host route's bits are the twin's acceptance test (the same pinned statements give the same float32 sum).

## Left open for the maintainer

- Whether the insertion is worth a plan for SIMPLE, from decision 24's table (no verdict drawn).
- The colour-order control: gate the pull's identity with the host route (it holds at every fixture measured), or
  keep decision 9's report and accept the uncaught control.
- Decision 29: the kept form remakes its two kernel objects every half (construction 2.6 % of a half; with the
  objects' first evaluations about 7 to 8 %, *derived*), above the 1 % that raises proposal 5 (`apply` with its own
  launch, or objects kept across halves) again. Run `mlxf_kernel_forms`'s proposed skill line for `mlxf-binding`
  (sizes that change per call in an int32 input, not a template) is borne out: one object for batches of 500, 250,
  3 and 1 copies.
- Decision 30's follow-up: to serve `reconstructor_pcg`'s scatter the pull needs the coordinate factor 2, a wrap in
  place of the halo, the numerator's scale 8 and the disc `nyq*nyq`, a plan of its own.
- Proposals for the skills (not edited): in `references/testing.md`, "a reference that rounds once in double
  precision is contracted by `-O3` unless its intermediates are `volatile` (or the fma is explicit)"; in
  `mlxf-binding` or the kernel notes, "on a grid that is not a multiple of the threadgroup, place a tile from the
  thread's first position, never from `threads_per_threadgroup`".
- Apple question 41 (scatter-add's repeatability) and question 12's amendment, written, not sent.

## Commit message

```
K6: the insertion of particle planes into the Fourier volume (run mlxf_kernel_k6)

The toy gridding reconstructor (reconstructor, calc_3Drec) in the integration shape with a host route, a graph
form (the reference and the CPU's form) and a pull kernel with a stencil pre-pass, kept as the deterministic GPU
form: it reproduces the host route's float32 sum in SIMPLE's order bit for bit, is repeatable over repeats,
invocations, batch splits and tile shapes, and inserts a batch of 500 planes at n = 160 in 0.026 s, 0.7 times the
atomic kernel. Rulings R1 to R6. The bench bench_reconstructor, the fixture moved out of the insertion probe, the
sub-suites reconstructor, reconstructor_n16, reconstructor_host and oracle_gridding, the off-state host table.

New files:
  src/test/bench/mlxf_bench_reconstructor.f90
  src/test/oracles/mlxf_oracle_insert_fixture.f90
  src/test/toys/recon/mlxf_reconstructor_host_fixture.f90
  src/test/toys/recon/mlxf_toy_matcher_3drec.f90
  src/test/toys/recon/mlxf_toy_reconstructor.f90
  src/test/toys/recon/mlxf_toy_reconstructor_mlx.f90
  src/test/toys/recon/mlxf_toy_reconstructor_tester.f90
  src/test/toys/recon/mlxf_toy_reconstructor_workspace.f90
  src/test/toys/recon/mlxf_toy_reconstructor_workspace_graph.f90
  src/test/toys/recon/mlxf_toy_reconstructor_workspace_pull.f90
  doc/implementation_notes/completed/mlxf_kernel_k6_report.md
```
