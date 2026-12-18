# K7 report: the cc objective and the classic strategies' reductions in the polar toy (run `mlxf_kernel_k7`)

Plan: [`completed/mlxf_kernel_k7.md`](mlxf_kernel_k7.md) (its Progress section holds every number with its
log). Machine: the M5 Ultra, in the session, 2026-11-28. Base: `6289153` (K6 committed); nothing is committed, the
change is the working tree. Diffs per phase: `/Users/hael/agent_runs/mlxf_kernel_k7/review/phase_N.diff`.
Rulings of the run (`spec/rulings.md`): the standing ruling on an MLX-centric design that ports to NVIDIA, the kernel
type's new name (`mlx_custom_kernel`), the standing delegation of float32-floor freezes (not needed), and R1 (the
controller: a file-fence omission of the host fixture's row, Phase 2).

## What was learned

- **Both objectives and every classic reduction match the oracle, on the host and on the device.** SIMPLE's
  `gen_objfun_vals` (the memoised correlation of `gen_corrs`, or the Euclidean score) is within 3.7e-7 of the double
  oracle on the host route and 4.2e-7 on both devices (tolerances frozen on seed 1: 2 x 2.49e-7 and 2 x 2.38e-7 on
  the host, 2 x 2.27e-7 and 2 x 3.45e-7 on the devices); the best pair, the best k (K 1, 3, 10, 50) and the hill climb
  are the oracle's reductions exactly, on the fixture and on handmade tables, with no near-tie to admit (all bounds
  0). The host route and the device agree; the device is repeatable over invocations (72 digest lines at the
  fixture, 32 part digests at bench size).
- **No fused form repays itself at SIMPLE's sizes.** At `2500_4` the products and inverse transforms are the pass
  (0.45 and 0.77 s of a barriered 1.77 s under cc), the pair stage about a fifth of the unbarriered pass, the
  reductions under 1 %. The ceilings (the stage replaced by a null one): the cc pair stage a SIMD group per pair at
  most 1.28, the reduction a SIMD group per particle 1.01, their fusion 1.27; K1's draw a SIMD group per pair
  (decision 27) 1.31 at one process of `2500_4` but 1.27 at three parts. None is built; K1's tail is unchanged; the
  graph forms of MLX's own operations are K7's kept forms, which port to CUDA as they are.
- **MLX's GPU `irfft` errs relative to the largest rows of its batch.** A signal a thousandth of its batch
  neighbours' gets a relative error of 2.1e-4 on the GPU (7.5e-8 on the CPU; `matmul` is not affected). The
  fixture's weak particle met it under cc (3.7e-5, above the ceiling); the correlation does not depend on the
  particle's scale, so its cross terms are staged divided by the root of twice its power, which brings it to 2.3e-7.
  Apple question 42. The Euclidean rows are not rescaled: a production particle of low power would meet it there.
- **Rates** at `2500_4`, one process: 1.3e7 to 1.8e7 pairs/s under cc, 1.9e7 to 3.0e7 under the Euclidean objective;
  a cc pass is 1.6 times a Euclidean one (H4's 1.6 just missed); one process saturates the GPU and splits add
  nothing but the hill climb's host work (its ranks of 10,000 keyed references per particle, 0.40 s a pass alone).
- **Hypotheses:** H1 holds (the graph reductions under 1 % of a pass), H2 is refuted (F1's ceiling 1.28), H3 holds
  (F2's ceiling 1.01), H4 is just refuted (1.61 at `2500_4`, 1.59 at `2500_1`), H5 holds (identical references give
  identical bits in one tile and in two, on both devices), H6 is refuted at the judged splits (1.27).
- **Two gaps in the tests that the planted violations found.** A padded reference scored 0 passed end to end,
  because the strategies drop a pick above the references; a term on a call counter passed, because every repeated
  search built a new calculator. Both are now caught (the device's raw reductions against the oracle with K above the
  references; one block queued twice on one calculator).

## What changed, phase by phase

| Phase | Diff | What |
| --- | --- | --- |
| 0 | `review/phase_0.diff` | the base measured: builds, counts (`unit_kernels` 5,566), the 364-line identity set twice (`e2d65e88...`), section 9's re-checks, SIMPLE read for the strategies, the oracle fed the fixture's rings (7.4e-15 against the ring oracle), the dense baseline (1.131 / 0.630 s at `2500_4`) |
| 1 | `review/phase_1.diff` | the host route: `gen_objfun_vals` (new submodule `mlxf_toy_polarft_corr`), the strategies `strategy3D_srch`, `_utils`, `_greedy`, `_shc`, the batch owner `strategy3D_batch` (host branch); `make_strategy3D_fixture`; the records and constants in `mlxf_test_defs`; sub-suites `polarft_objfun` and `strategy3D` with the shared test support `mlxf_strategy3D_tables`; the off-state lines; both ledgers; ten planted violations |
| 2 | `review/phase_2.diff` | the device in graph form: the cc tiles, `ft_ptcl_terms`, the compiled pair stage, the table, the three reductions (new device submodule `mlxf_toy_polarft_workspace_reduce`), the calculator's `set_block_reduction`, `set_prev_refs`, `collect_block_peaks`, the batch's MLX branch; the device gates on both devices; `seam`'s cycles and refusals; Apple question 42; ten planted violations; stopped once at the file fence and resumed under R1 |
| 3 | `review/phase_3.diff` | `suite=classic` of `bench_polar_table`; probe (c); the profile; the ceilings of F1, F2, F3 and T1 (in an instrumented scratch copy); the configurations frozen |
| 4 | `review/phase_4.diff` | not entered (no form admitted); the phase-end gates |
| 5 | `review/phase_5.diff` | decision 18's table of the graph forms (32 configurations); decision 21 at bench size; two planted violations |
| 6 | `review/phase_6.diff` | the families note (sections 2a, 3, 8, row K1), the roadmap (K7's row, decision 27's outcome), the policies, the index, the root README, the history, `offstate.inf`, the map; the last gates; this report |

## Decisions taken under delegation

Each is recorded in its phase's Progress entry of the plan with its reason.
- **Phase 0:** D1 K5's `OBJFUN_CC = 1`, `OBJFUN_EUCLID = 2` reused (SIMPLE's are 0 and 1; renumbering would make
  `OBJFUN_CC` K5's "no objective yet"); D2 the cc objective and the reductions on dense blocks only (K3's lists are
  reference subsets, section 4); D3 decision 27 taken as ruled yes by roadmap decision 18; D4 Apple questions from 42.
- **Phase 1:** E1 `gen_objfun_vals` on the host backend only; E2 the host correlation reads `ft_ctf2` and
  `ft_ptcl_ctf`; E3 one copy of the host kernel's transform (separate module procedures); E4 the block posterior
  refuses cc; E5 one strategy object per thread, the previous reference from `os`, the parameters copied; E6 invalid
  pairs not stored, `inpl_best` and a column path for handmade tables; E7 the batch's interface and checks; E8 the
  fixture; E9 the plan's "variate keyed by the place in the block" caught by a batch of other places, not the team
  gate (the place equals the particle in a batch of every particle); E10 the shared test support; E11 the off-state
  CMake list's pattern.
- **Phase 2:** F1 the device's tolerances under their own names (`_DEV`); F2 the cc cross terms staged at one scale
  (the GPU's `irfft`); F3 the pair stage compiled at the first classic block; F4 the table's entries; F5 the
  calculator's additions and their records; F6 the batch's MLX branch (blocks of one half, ranks by a stable merge
  sort, `take_solution`); F7 D2 enforced at both levels; F8 the in-invocation repeat on seed 1.
- **Phase 3:** G1 the null stages and the profile's barriers in an instrumented scratch copy switched by
  environment variables, never in the tree; G2 `suite=classic`'s blocks and keys; G3 the ceilings at one process
  and at the judged splits, rows held to K1's R1, an invalid row replaced by a third invocation; G4 T1 not built on
  its ceiling at three parts.
- **Phase 5:** H1 decision 21 at bench size on the `2500_4` rows; H2 the table's rate column.

## Deviations from the plan, and why

- **File table rows added** (each before its edit): `mlxf_toy_polarft_block.f90` in Phase 1, `mlxf_toy_polarft_core.f90`
  and `mlxf_strategy3D_tables.f90` (Phase 1), `AI_notes/policies/test_environment_policy.md` in Phase 2 (decision 23's
  excess), `AI_notes/specification/code_base_map.md` in Phase 3 (the bench's `!@descr:` line); the host fixture's row by ruling R1.
- **The objectives' values** are K5's (D1), not SIMPLE's 0 and 1 as decision 1 wrote; the names are SIMPLE's.
- **The fast gate** grew by 2.18 s in Release (11.23 to 13.41 s), 0.18 s above decision 23's 2.0 s: the oracle's
  double-precision rows of 1,760 pairs per seed and objective, which sub-suites may not share (no module state);
  the excess is explained in the test policy and the registry's rows.
- **Decision 6's cc tiles** are as written; the device's correlation divides the staged cross terms by the root of
  twice the particle's power (F2), which decision 14's formula does not have: a formulation for the GPU's
  transform, the score unchanged.
- **The null forms** of the ceilings are not keys of `suite=classic` (decision 18 lists `form=null` and `tail=null`):
  they live in a scratch copy (G1), as decision 27 already put the null tail.
- **Phases 4 and 5 shrank** by the ceilings: no fused source, spec, option or gate; no verdict runs; the six planted
  violations of Phase 4 have no form to plant in.
- **Phase 2 stopped once** at the driver's file fence (the fixture's row) and resumed under R1.

## Evidence against the baseline

- The 364-line identity set (the dense tables on both devices and tails, the device route, the shift maps, the host
  route's table, the off-state table) is byte for byte the base's at every phase's end (SHA-256
  `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5`).
- Every area's count is the base's (`unit_core` within its known 214 to 216); `unit_kernels` 5,566 to 6,093 (117
  `polarft_objfun`, 388 `strategy3D`, 22 in `seam`), every existing sub-suite its own count.
- Debug and Release built from scratch with `MLXF_WERROR` and no warning, the fast gate 13 of 13, the static gate and
  the off-state check at every phase's end; Phase 6's last gates below.
- The dense passes K7's rows are read against (Phase 0, *measured*): `2500_4` 1.131 s (graph) and 0.630 s (fused),
  `2500_1` 0.277 and 0.166 s; reproduced in Phase 3's ceiling runs (0.629 to 0.630 s).

- **Phase 6's last gates** (`scratch/keep/phase6/p6_final.log`): Debug and Release from scratch, the counts, the
  identity set twice (the base's), `scripts/check_toy_offstate.sh --exec` (810 strategy lines byte-equal),
  `scripts/check_embed.sh`, `scripts/check_install.sh --require-gpu`, `scripts/release_gate.sh --allow-dirty`
  ("RELEASE GATE PASSED: 6289153-dirty", Debug and Release, 121 s), and the Release fast gate 10 times of 10 (13.25
  to 13.47 s, the load at most 4 before each); the static gate passes.

## For a CUDA twin (the standing ruling)

No custom kernel is kept by K7: its forms are MLX operations (`matmul`, `mlx_irfft`, compiled elementwise graphs,
`maxloc`, `minloc`, `mlx_take_along_dim`, `merge`), which MLX's CUDA backend runs as they are; there is no platform
branch outside the tests' device checks. Had a form been kept, its twin would need: F1 (a SIMD group per pair,
`simd_max` and the least rotation among the maximal lanes): a warp reduction (`__shfl_down_sync` of the score and the
rotation, no shared memory); E3 (a SIMD group per particle, K entries in registers per lane, a merge over 32 lanes
with ties to the lower index): warp shuffles of the K lists, or shared memory for the merge; T1 (K1's draw a SIMD
group per pair, `simd_min` and a prefix of the weights): a warp min and a warp scan. Question 42 is about Metal's FFT;
cuFFT's accuracy on the same batch is to be checked on the CUDA run, where the staging at one scale (F2) applies as
well.

## Left open for the maintainer

- Reserved by the plan: whether a keyed order is acceptable in SIMPLE's `srch_shc` (decision 11: SIMPLE's random
  stream would change at integration); the oracles' Q42 (a non-positive power: the toy's NaN and invalid entry), Q8
  and Q10; the order among equals inside `maxnloc`'s first n (the toy's ascending index, SIMPLE's unstable heapsort);
  whether the miniatures read like SIMPLE.
- Apple question 42 (the GPU's `irfft` against the batch's largest rows), written, not sent; and whether the dense
  Euclidean route, which is not rescaled, should be for low-power particles.
- `OBJFUN_CC` and `OBJFUN_EUCLID` are 1 and 2 in the test tree (K5's); renumbering to SIMPLE's needs K5's "no
  objective yet" 0 moved first.
- The hill climb's ranks are made on the host (0.40 s a pass alone at `2500_4`); a device-side keyed order would take
  them off the pass if the hill climb becomes a consumer's hot path.
- The fast gate's 0.18 s above decision 23's allowance (policy text).
- Proposals for the skills (not edited): in `references/testing.md`, "a gate read end to end can miss a device
  output the host side filters: check the device's raw results too" and "a repeated search on a new object does not
  test a per-object counter: queue the same block twice on one object"; in `mlxf-modern-fortran`'s traps, "an
  object's last message is not a readiness flag: ask a predicate (`ref_tiles_current`)"; in the kernel notes, "MLX's
  GPU real FFT errs relative to its batch's largest rows: stage a scale-free quantity at one scale before it".

## Commit message

```
K7: the cc objective and the classic strategies' reductions in the polar toy (run mlxf_kernel_k7)

SIMPLE's gen_objfun_vals (the memoised correlation of gen_corrs, or the Euclidean score) and its classic strategies
strategy3D_greedy and strategy3D_shc, with their search object strategy3D_srch, extract_peak_ori(s) and a batch
owner strategy3D_batch, on the host route under a dynamic team and on the device in graph form: the correlation's
own resident tiles, a compiled pair stage, the block's table of in-plane bests, and the best pair, the best k and the
hill climb as maxloc, rounds masked by position and minloc. Both objectives are within 4.2e-7 of the double oracle
and the reductions are the oracle's exactly on the host and on both devices, repeatable over invocations. No fused
form is built (ceilings: the pair stage at most 1.28, the reduction 1.01, K1's draw a SIMD group per pair 1.27 at
three parts), so K1's tail is unchanged. The bench's suite=classic, sub-suites polarft_objfun and strategy3D, the
seam's cycles and refusals, the off-state lines, Apple question 42 (the GPU's irfft). Ruling R1.

New files:
  src/test/toys/polar/mlxf_strategy3D_tables.f90
  src/test/toys/polar/mlxf_toy_polarft_corr.f90
  src/test/toys/polar/mlxf_toy_polarft_objfun_tester.f90
  src/test/toys/polar/mlxf_toy_polarft_workspace_reduce.f90
  src/test/toys/polar/mlxf_toy_strategy3D_greedy.f90
  src/test/toys/polar/mlxf_toy_strategy3D_matcher.f90
  src/test/toys/polar/mlxf_toy_strategy3D_shc.f90
  src/test/toys/polar/mlxf_toy_strategy3D_srch.f90
  src/test/toys/polar/mlxf_toy_strategy3D_tester.f90
  src/test/toys/polar/mlxf_toy_strategy3D_utils.f90
  AI_notes/notes/completed/mlxf_kernel_k7_report.md
```
