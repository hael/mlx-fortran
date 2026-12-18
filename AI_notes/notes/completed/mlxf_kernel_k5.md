# K5: the pose objective of continuous refinement (B2) as a toy `cartft_calc` with its driver `cartft_pose_opt` (run `mlxf_kernel_k5`, on the M5 Ultra)

Status, 2026-11-26: planned; ruled as recommended by Hans, 2026-11-26 ("Rule as recommended"), every decision of section 3 and the run order K4, K3, K5, K6, K7; revised after ranks 2d to 2f (runs `mlxf_refactor`, `mlxf_toy_layout`,
`mlxf_kernel_forms`).

Base: the commit that holds this plan, after rank 2g's result and K3's (the run pins its hash in Phase 0). The
revision was checked against `ae7d623` (ranks 2d to 2f committed) with the three uncommitted document edits of
2026-11-26; the draft was written at `b2c43a4`. SIMPLE is pinned at `28c753993`, the mirror ledger's pin since
rank 2e, read through `git show` and `git grep` only; of the SIMPLE files this plan reads, only
`simple_linalg.f90` (a new `cdotc_sub`, beside `spd_solve_rel`) and `simple_strategy3D_matcher.f90` (the block
kernel's memory terms) changed between the draft's pin `d354efee2` and this one, neither in what K5 reads.

Depends on:

- `mlx_metal_kernel` (`src/core/fast/mlxf_fast.f90`; binding contract policy, section 12). Validated: yes for
  complex64 inputs, float32 and complex64 outputs of rank 2, two-dimensional grids, template integers
  (`unit_fast`; the toy projector's fused gather), and through run `mlxf_kernel_forms`
  (`completed/mlxf_kernel_forms_report.md`): `threadgroup` arrays up to 32,768 B with `threadgroup_barrier`,
  `simd_sum` and the other SIMD-group functions exact and bit-repeatable, and at K5's own shape (500
  evaluations, 23 sums, 6,144 terms) a threadgroup tree with `simd_sum` 8.1 times faster than one thread per
  evaluation (suites `probe` and `reduce`, Apple question 26). Validated: no for the tree's threads looping
  over pixels with 27 gathered reads each (Phase 0, probe A).
  *Ruling of 2026-11-27 (the CUDA plan's decision 6, run `mlxf_cuda_prep`), applied from Phase 0:* the type was
  renamed before this run's base; wherever this plan says `mlx_metal_kernel` or `mlx_metal_kernel_spec`, read
  `mlx_custom_kernel` and `mlx_custom_kernel_spec` (`src/core/fast/mlxf_fast.f90`, `src/defs/mlxf_defs.f90`).
  The spec keeps its fields (the Metal source in `source`) and adds `cuda_source` and `shared_memory`;
  `cuda_source` stays empty here (the CUDA plan's Part B writes the twins after K7).
  *Standing ruling of 2026-11-26 (roadmap decision 19), applied from Phase 0:* MLX operations and `fast`
  functions first; a custom kernel only where decision 20's keep rule keeps it, its inputs and outputs MLX
  arrays and no host path around it; its source, launch spec and graph form kept together; no platform branch
  outside the kernel source and the tests' device checks; the report gains a section "For a CUDA twin" (per
  kept kernel the Metal-specific features it uses and the CUDA counterpart each needs).
- `mlx_rfftn`, `mlx_take`, `mlx_round`, `cos`, `sin`, `cmplx`, `real`, `aimag`, `sum`, `reshape`, `mlx_to`,
  `mlx_synchronize`, `mlx_peak_memory`: public in `src/core/mlxf.f90` (read). Validated: yes (their areas).
- `mlxf_oracle_pose` (`src/test/oracles/mlxf_oracle_pose.f90`). Validated: standalone only (32 checks, largest error
  7.8e-15 on identities, *measured*, `completed/mlxf_oracles2_report.md`); no tester asserts
  `oracle_pose_selfcheck` yet (*exact*: `rg oracle_pose src test scripts` finds the oracle alone).
- `scripts/run_parts.sh` with `RUN_PARTS_BENCH`, `RUN_PARTS_SUITE`, `RUN_PARTS_UNIT`. Validated: yes (K2).
- The seam's pieces: `mlxf_toy_device_work`, rules `seam`, `mirror`, `arity`, `scripts/check_toy_offstate.sh`,
  `test/offstate/`. Validated: yes (`completed/mlxf_toy_seam_report.md`).
- Rank 2g's result (read in Phase 0: it changes `src/core/` and may add assertions to unit areas; nothing
  K5 calls changes its result: `sum` keeps its semantics).
- Roadmap decisions 7 (order), 8 (oracle and repeatability), 9 and 15 (the performance contract and the 30 %
  rule's denominator), 11 (toys mirror SIMPLE), 12 (the conditions that reopen one GPU-owning process), 16 and
  17 (ranks 2d to 2g before the K plans).

## 1. Why

Continuous refinement (`refine=cont`) polishes each particle's pose by a damped Gauss-Newton solve on five
parameters: a rotation-vector increment applied on the right and two shifts. Every trial pose costs one pass
over the particle's band of the Fourier plane: at each pixel a 27-voxel quadratic B-spline gather of the
reference with its three derivatives, a phase, and the products that sum to an objective, a gradient of five
numbers and a symmetric matrix of fifteen. In SIMPLE one thread carries one particle through its whole solve
(`srch_cont` of `simple_strategy3D_cont.f90`), at most 41 passes per particle (*exact*: one seed pass in
`refine_pose`, at most one pass per iteration of `lm_solve`, 40 iterations).

The pass is about 520 flop per pixel (*derived*: about 376 for the coordinates, the nine weights and slopes,
27 complex reads and the separable contraction to a value and three derivatives; about 142 for the model,
the three Jacobians and 23 sums), so about 3.2 Mflop per pass at 6,136 pixels (*exact* count of the half
plane's pixels on shells 2 to 62 of a box of 160). The families note guessed 0.5 kflop and 3 Mflop: confirmed.

K5 delivers the pass as a device evaluation of many (particle, pose) pairs at once and the solve as a
lockstep loop: one launch and one host wait per iteration for all particles of a batch, the 5 by 5 solve of
each particle on the host in double precision. It reports what a SIMPLE plan needs: the accuracy float32
arithmetic reaches against a double-precision oracle, the recovery of planted poses, and evaluations per
second alone and as 3 and 6 processes sharing the GPU.

## 2. Contract

**Deliverable.** A toy `cartft_calc` (SIMPLE's `src/main/cftc/simple_cartft_calc.f90`) with `new`, `kill`,
`set_ref`, `new_ptcls`, the particle setters, `predict`, `pose_normal_terms` and `shift_normal_terms`, driven
by a toy `cartft_pose_opt` (`simple_cartft_pose_opt.f90`), all test-only code in `src/test/` against the
public `mlxf`. No file under `src/core` or `src/defs` changes; a missing wrapper is a stop.

**Exit** (families note, section 8): the objective, the gradient and the matrix match the host oracle; planted
poses are recovered; evaluations per second are timed, alone and as 3 and 6 processes.

**In the integration shape from the start:** host files import no MLX name; the device state is one
`class(device_work)` component; glue is a submodule `<unit>_mlx` with stubs under `#else`; both ledgers; the
off-state program asks the new class for the MLX backend; cycles and refusals in sub-suite `seam`.

### What the check found

Read on 2026-11-26 (SIMPLE at `28c753993`, the tree at `ae7d623`). A premise of the families note or the
mlx3D note that the code contradicts is marked **differs**.

1. **differs.** `gather_packed_bspline3_window_grad` is in `src/main/interp/simple_cartesian_fourier.f90`, not in
   `cftc/simple_cartft_calc.f90` (families note, section 4). The calculator's private `gather` calls it.
2. **differs.** The optimizer's step control is in a third file the notes do not name:
   `src/utils/math/simple_lm_solver.f90` (`lm_solve`, `lm_scale_system`, the abstract `lm_problem`), with
   `spd_solve_rel` of `src/utils/math/simple_linalg.f90`. `simple_cartft_pose_opt.f90` and its submodule
   `simple_cartft_pose_opt_system.f90` hold the transaction and the problem's bindings.
3. **differs.** One evaluation does not reduce "21 numbers". `pose_normal_terms` accumulates 23 sums for the
   Euclidean objective (the residual's power, 5 gradient sums, 15 matrix sums, and the two sums of the
   regression slope, `weighted_power` and `weighted_cross`) and 27 for the correlation (the cross term, the
   prediction's power, 5 gradient sums, 3 sums of the model's gradient, 15 matrix sums, the two slope sums),
   plus one sum per shell when `shell_residual` is present. `refine_pose` always asks for the shell residual.
4. SIMPLE's arithmetic: the gather runs in single precision at coordinates rounded to single precision; the
   phase tables, the products and all sums are double precision; the finalisers
   (`finalize_euclid_normal_terms`, `finalize_cc_normal_terms`, `curvature_scale`) are double. SIMPLE's own
   sums therefore carry the floor single-precision coordinates set. The oracle is double throughout: stricter.
5. **differs.** SIMPLE has no lockstep. `lm_solve` is a loop that calls the problem's `eval` itself; a
   transaction of one particle runs to its end on one thread. A lockstep needs the loop inverted: a solve
   that stops at each evaluation request and resumes with the answer. The families note states the lockstep
   as the design; it does not say that `lm_solve` has no such form.
6. One `eval` returns the objective, the gradient and the matrix of the trial together, so a rejected trial
   costs one pass and an accepted one costs no second pass (`pose_problem_eval`). At most 41 passes.
7. **differs.** The oracle's `solve` (`pose_solve`) is not `lm_solve`: it tests the gradient before the
   pivots where `lm_solve` tests observability first; a failed damped factorisation ends it where SIMPLE
   counts a rejection; its rejection multiplier has no cap; it has no cumulative bounds (`trs`,
   `athres_cont`), no `active` mask and no priors; its statuses are its own. On its fixture none of these
   acts (four accepted steps, no rejection, the gradient's stop: *measured*, oracle report, finding 5).
8. **missing in the oracle.** The fixture's inputs (`fixture_volume`, `fixture_ctf`, `fixture_sigma2`) are
   private, so a toy cannot be fed the oracle's own fixture; a problem holds one particle; `pose_new` asks
   `kto` below `box/2`; there is no shell residual. The public interface (`new`, `set_particle`, `model`,
   `objective`, `derivatives`, `shift_derivatives`, `scale`, `power`, `solve`, `oracle_pose_reference`,
   `oracle_pose_gather`, `oracle_pose_euler`, `oracle_pose_rotate`) is enough to build fixtures (decision 13).
9. (Revised 2026-11-26.) `threadgroup` memory, `threadgroup_barrier` and the SIMD-group functions are
   measured through the wrapper by run `mlxf_kernel_forms` (suite `probe`, in the named-only bench
   `src/test/bench/mlxf_bench_kernel_forms.f90`): exact group sums for 32 to 1,024 threads with the barriers
   and wrong ones from 256 threads up without them, `simd_sum` exact, a fixed tree bit-repeatable over
   processes, arrays up to 32,768 B (65,536 B refused). Apple question 26 carries the numbers and still asks
   whether MLX supports the feature. No toy uses it yet.
10. SIMPLE's batch is `nthr` times `BATCHTHRSZ` = 50 particles (`simple_strategy3D_matcher.f90`,
    `simple_defs.f90`): 1,500 at 30 threads, 500 at 10, 250 at 5 (*derived*). Defaults in
    `simple_parameters.f90`: `athres_cont` 10 degrees, `trs` 0 (with `trs = 0` only the rotation is active),
    `cont_prior` 'none'.
11. `scripts/run_parts.sh` waits for a one-minute load of at most 2 by default; the rule of the kernel plans
    is 4. The run sets `RUN_PARTS_LOAD=4`. The launcher reads the rate in column 20 of the bench's table, the
    work in 21, the MLX peak and cache in 26 and 27, the median pass in 30: the new bench keeps that layout.
12. The pose oracle's record is `completed/mlxf_oracles2_report.md` (run `mlxf_oracles2`).
13. `set_ptcl_cc` and `set_ptcl_euclid` take the CTF's parameters (`ctfparms`); `refine` takes an `ori`;
    `set_ref` takes a real cube `(box, box, box)`; `predict` returns the phase times the gathered reference on
    the full disk, without the transfer. The objective is a property of the slot (cc or Euclidean).
14. No `cartft` or pose name exists in `mlxf_test_registry.f90`, `mlxf_test_defs.f90`, either ledger or
    `test/offstate/` (*exact*, `rg`). No note under `doc/` holds a SIMPLE timing of continuous refinement
    (*exact*, `rg` for `cont_refine`, `pixel-evaluation`, `passes per solve`): no record in hand.

Not verified at writing, read by the run in Phase 0: the scaling of SIMPLE's `image%fft` (the oracle's
1 / box**3 is the specification here); the period of `cyci_1d` over `loop_lims(3)` in `set_ref`'s wrap table
(the oracle wraps with period 2 box); the floor in `lm_solve`'s predicted-reduction test; whether SIMPLE's
callers ever give two slots of a batch different `kfromto`; what rule `mirror` reads of a dummy list.

### The queue

Ranks 2d, 2e and 2f are delivered and committed (`ae7d623`); rank 2g, the user-facing hardening, runs next and
before this batch (roadmap decision 17). K5 is third of the batch (roadmap decision 7: K3, K4, K5, K6, K7) and
starts from the commit that holds K4's verified result. K3 and K4 edit the polar toy; K5 brings new classes in
a new folder `src/test/toys/cartft/` and touches none of the polar toy's files. The files K5 shares with every
earlier run are `src/test/framework/mlxf_test_defs.f90`, `src/test/framework/mlxf_test_registry.f90`,
`src/test/toys/toys.inf`, `src/test/oracles/oracles.inf`, `src/test/bench/bench.inf`, `AI_notes/specification/code_base_map.md`,
`src/test/toys/mlxf_toy_seam_tester.f90`, `scripts/toy_mirror.txt`, `scripts/toy_seam.txt`,
`test/offstate/mlxf_offstate_exec.f90` and the families note. Rank 2g changes `src/core/` and no test file: it
may raise the counts of `unit_ops`, `unit_io`, `unit_linalg`, `unit_array` and `unit_core`, and changes no
operation K5 calls (integer statistics, norms, floating means, empty extrema, integer-scalar operators, saves,
an index validator). Phase 0 re-checks exactly these premises:

- rank 2g's report: the operations and the counts it changed;
- the extents of `AREAS` (12), `BENCHES` (6) and `NAMED_ONLY` (4) in the registry at `ae7d623`, and the
  `run_bench` cases;
- the members of `parameters` (`box`, `box_crop`, `nthr`, `trs`, `nstates`, `l_mlx` are used here);
- the count of `unit_kernels` (1,953 at `ae7d623`, before K3 and K4) and of its sub-suite `seam` (88), the
  fast gate's entries (13) and its time (10.44 to 10.51 s in Release at the end of run `mlxf_kernel_forms`,
  against the bound 38.74 s);
- the last number in `AI_notes/notes/planned/apple_questions.md` (36 at `ae7d623`);
- `SEAM_PENDING = 0` and the ledgers' line forms; the off-state program's checks;
- the launcher's column layout and settings.

A changed number is recorded in Progress and replaces the plan's; a changed form (a ledger's line form, the
registry's tables, the launcher's columns) is followed. Nothing in K5 depends on K3's or K4's results.

## 3. Decisions and rulings

Numbered, never renumbered. A decision the maintainer has not ruled carries the recommendation the run takes.

**1. Scope.** Two classes and one solver module. `cartft_calc`: the prepared references, the particle slots,
`predict`, `pose_normal_terms`, `shift_normal_terms`, and a batched evaluation (an addition). `cartft_pose_opt`:
`refine_pose` and a batched lockstep transaction (an addition). `mlxf_toy_lm_solver`: SIMPLE's damped solve in
a resumable form. Both objectives (cc and Euclidean) are carried: the oracle has both, the per-pixel products
are shared, and the difference is the list of sums and a host finaliser.

**2. Modules.** Folders of rank 2d's test tree: the toy's modules, its fixture and its testers in a new folder
`src/test/toys/cartft/` (with its `cartft.inf`, and `toys.inf` naming it); `mlxf_oracle_pose_tester` in
`src/test/oracles/`; `mlxf_bench_cartft` in `src/test/bench/`.

| Module (file `<module>.f90` in its folder) | Class | Holds |
| --- | --- | --- |
| `mlxf_toy_lm_solver` | host | `lm_problem`, `lm_options`, `lm_outcome`, `lm_scale_system`, `spd_solve_rel`, the resumable solve |
| `mlxf_toy_cartft_calc` | host | the type, the host staging of references and slots, the finalisers in double |
| `mlxf_toy_cartft_calc_mlx` | glue | the `_mlx` procedures; stubs under `#else` |
| `mlxf_toy_cartft_workspace` | device | the reference bank, the slots, the pixel table, the graph form |
| `mlxf_toy_cartft_workspace_fused` | device | the fused kernel's source, spec and launch (deleted with its ledger lines if the verdict is "delete") |
| `mlxf_toy_cartft_pose_opt` | host | the type, the pose problem, the transaction, the lockstep, `right_increment_rotation` |
| `mlxf_cartft_fixture` | test | seeded volumes, particles and poses through the oracle's public interface |
| `mlxf_oracle_pose_tester` | test | asserts `oracle_pose_selfcheck`: each error within its limit |
| `mlxf_toy_cartft_calc_tester`, `mlxf_toy_cartft_pose_opt_tester` | test | sub-suites `cartft_calc`, `cartft_pose_opt` |
| `mlxf_bench_cartft` | test | `test=bench_cartft` |

`cartft_pose_opt` has no device state and no glue: every MLX object is the calculator's.

**3. Names and dummies are SIMPLE's.** Types are `real32` and `real64` where SIMPLE writes `real` and `dp`.

| Toy procedure | SIMPLE | Difference |
| --- | --- | --- |
| `cartft_calc%new( self, nstates, box, nptcls, params )` | `new` | optional last `params` names the backend, as `projector%new` |
| `kill`, `ref_exists`, `ptcl_is_valid`, `get_ptcl_npix`, `get_ptcl_power`, `new_ptcls( self, nptcls )` | same names | none |
| `set_ref( self, state, iseven, volume )` | `set_ref` | none: a real cube `(box, box, box)` |
| `set_sigma2( self, kfrom, sigma2 )` | `set_sigma2` | none |
| `set_ptcl` => `set_ptcl_cc( self, iptcl, observed, ctf, kfromto )`, `set_ptcl_euclid( self, iptcl, observed, ctf, half, kfromto )` | same names | the fourth dummy is the CTF's values on the pixels, where SIMPLE passes `ctfparms`: the toy has no CTF model |
| `predict( self, state, iseven, rotmat, shift, prediction )` | `predict` | none |
| `pose_normal_terms( self, state, iseven, iptcl, rotmat, shift, objective, gradient, hessian, shell_residual )` | same | none (10 dummies, exempt as mirrored) |
| `shift_normal_terms( self, state, iseven, iptcl, rotmat, shift, objective, gradient, hessian )` | same | none |
| `cartft_pose_opt%new( self, box, box_crop, trs, rotation_bound, maxits, rotation_scale, shift_step_bound )` | `new` | none |
| `refine_pose( self, calc, state, iseven, iptcl, rotmat, shift )`, `kill`, `get_status`, `get_objectives`, `get_shell_residual` | same names | none |
| `right_increment_rotation`, `lm_scale_system`, `spd_solve_rel` | same names | none |
| `lm_problem` with `limit_step`, `propose`, `accept`, `penalty`, `observable`, `free`, `negligible_step` | `lm_problem` | no `eval`: the evaluation is the caller's (decision 11) |

Additions (ledger lines with their reasons; five dummies at most, a record beyond):
`cartft_calc%pose_normal_terms_batch( self, batch, terms )`, `set_eval_form`, `set_eval_tile`, `eval_counts`,
`message`; `cartft_pose_opt%refine_pose_batch( self, calc, batch )`, `message`; `lm_state`, `lm_begin`,
`lm_advance`, `lm_answer`. The records `cartft_pose_batch` (per entry: slot, state, half, rotation, shift; out:
status, the seed's and the final objective, the passes) and `cartft_pose_terms` (per entry: objective,
gradient, matrix, curvature scale, optional shell residual) stand in `mlxf_test_defs.f90`, as `fproject_spec`
does. Statuses carry SIMPLE's names (`CARTFT_*`, `LM_*`) and values.

**4. The backend: `cartft_calc` refuses the host; `cartft_pose_opt` has no switch.** `new` takes
`params%l_mlx` (default true). With `l_mlx = .false.` the calculator refuses with "the toy has no host route",
as the projector and the reconstructor do. Reason: SIMPLE's host kernel exists and is validated by SIMPLE's own
testers; a miniature of it would be a second copy of the oracle's formulas in single precision, would prove
nothing this plan needs, and its timing would not be SIMPLE's. `cartft_pose_opt` is host code throughout: it
drives whatever calculator it is given and returns that calculator's refusal. The off-state program asks
`cartft_calc` for both backends ("built without MLX", "no host route") and runs the resumable solve on a
five-parameter quadratic it evaluates itself, so the optimizer's host part is shown to work without MLX.
The alternative, a host route in SIMPLE's arithmetic (about 200 lines), is not built.

**5. The prepared reference.** `set_ref` embeds the cube at the centre of the padded box M = 2 box and
multiplies it by the Kaiser-Bessel envelope over the B-spline's along each axis, on the host in double,
rounded once to float32 (SIMPLE: `center_embed_real3d`, `ref_weight`). The device transforms it (`mlx_rfftn`,
times 1 / box**3 in single precision) and expands the half spectrum to a full cube of side E = M + 3, logical
index q of -(M/2+1) .. M/2+1 at q + M/2 + 2, by device gathers with the Friedel mate's conjugate where the
first index is negative and period M on each axis (the oracle's wrap; the toy projector's `expand` is the
pattern). The kernel then reads without a wrap or a conjugate branch: with shells at most box/2 a coordinate
is at most M/2 in modulus and a tap at most M/2 + 1 (*derived*). The cubes of all states and halves are
stacked into one bank `(E, E, E, 2 nstates)` at the first evaluation after a `set_ref`.
Sizes (*derived*): at box 160, E = 323, one cube 323**3 x 8 B = 269,586,136 B, two halves 539,172,272 B; the
packed half SIMPLE keeps is 131,891,200 B a cube. At the fixture's box 16, E = 35 and a cube is 343,000 B.

**6. The particles.** A batch has one band and one objective; a slot whose `kfromto` or kind differs from
the batch's first is refused with a message (a difference from SIMPLE, whose slots are independent). The
pixel table is the half plane of the band in SIMPLE's loop order (k outer, h from 0 or 1), then the central
pixel when the band starts at shell 0, padded with zero-weight pixels to a multiple of the block length: per
pixel h, k and a multiplicity (2 for a half-plane pixel, 1 for the centre, 0 for padding). `set_ptcl` runs
SIMPLE's `fill_ptcl` on the host for its slot only (weights by `rsqrt_sigma2`, the CTF's modulus, the power in
double) and calls no library procedure, so a team may fill slots as SIMPLE's does. The upload of all stale
slots is one serial step at the first evaluation after a `set_ptcl`: `observed (npix, nptcls)` complex64 and
`transfer (npix, nptcls)` float32. At 500 slots of 6,144 pixels that is 36,864,000 B (*derived*).

**7. The evaluation's arithmetic.** Per entry (one particle at one pose) the host sends the slot's index,
the reference's index, the two rotation rows times the padding factor and the shift: 2 integers and 8 float32
numbers, computed in double and rounded once. Per pixel, in float32 on the device: the coordinate, the
nearest lattice point and the offset t, the weights and slopes of SIMPLE's quadratic B-spline, 27 reads, the
value and three derivatives, the phase from `cos` and `sin` of 2 pi (h s1 + k s2) / box, the model, the three
rotation Jacobians (the cross product of the derivative with the coordinate), and the products of finding 3.
Two differences from SIMPLE's arithmetic, both below the floor SIMPLE's own single-precision coordinates set:
the coordinate is a float32 product of float32 rows (SIMPLE rounds a double product once), and the phase is
float32 (about 1.0e-6 rad at shell 62 and a shift of 5 pixels, *derived*: 2 pi / 160 x 6e-8 x 62 x 5 x sqrt 2).
The coordinate's unit in the last place is 7.6e-6 near 124 and 9.5e-7 near 14 (*exact*). The B-spline and its
first derivative are continuous where the nearest point changes (at t = 1/2 the weights are 0, 1/2, 1/2 and
the next stencil's are 1/2, 1/2, 0 on the same voxels, *derived*), so no sample is excluded as a near tie;
control 6 of decision 16 checks it. The fallback named in advance, if the phase sets the measured floor:
SIMPLE's separable phase tables, computed on the host in double and uploaded (188 complex numbers an entry at
shell 62).

**8. Accumulation: partials in float32, added in double on the host** (the maintainer's choice a, first
half; revised 2026-11-26 by run `mlxf_kernel_forms`). The device reduces each sum of an entry to P partials in
a fixed order; the host adds them in real64 and runs SIMPLE's finalisers in real64, as K8 answered its inner
products (within 6.4e-9, *measured*, K8). In the graph form the P partials are MLX's `sum` over P blocks of the
pixel dimension; in the fused form they are the sums of the threadgroup's SIMD groups (P = 8 at 256 threads)
or the tree's float32 total (P = 1, decision 10). P is frozen per form from a measured table: the error of the
objective, the gradient and the matrix against the oracle at the middle fixture, for P in {1, 8, 32, 128} in
the graph form (Phase 1) and P in {1, 8} in the fused form (Phase 4); the smallest P within 1.5 times the best
is taken (`CARTFT_PARTIALS`, `CARTFT_PARTIALS_FUSED`). If P = 1 is within 1.5 times the best, the report says
that double partials buy nothing measurable and the maintainer may rule for P = 1.
- *Expected, now measured on K5's shape* (suite `reduce`: 500 evaluations, 23 sums, 6,144 terms; errors
  relative to the sum of |terms| on seed 1, *measured*): the threadgroup tree's float32 total 8.6e-9, MLX's
  graph `sum` 8.5e-9, a serial float32 sum 2.4e-7, a compensated serial sum 3.2e-9. The draft's *guessed*
  outcome P = 32 is withdrawn: P = 1 is now the expected outcome in both forms. SIMPLE's stops are relative
  reductions of 1e-6, a hundred times above the tree's error.
- *Compensation, a choice of this plan's tolerances* (recommended: compensated per-thread partials in the
  fused form). Each thread's partial over its strided pixels (24 at 6,144 pixels and 256 threads) is a
  compensated sum: compensation cost 2.8 % where the kernel is bound by other work (K1's tail, suite `tail`,
  equivalent) and 14 % where the sums are the kernel (suite `reduce`, R1, for 50 to 90 times the accuracy);
  K5's pass is bound by its 27 gathered reads and about 520 flop a pixel (section 1), not by its 23
  additions. A plain partial replaces it only if Phase 4's sweep measures it more than 5 % faster on the
  canonical driver with decision 14's frozen numbers still met. The wrapper's safe math mode honours
  compensated sums (*measured*, binding contract policy).
- *Cost of the copy:* 23 x P x 4 B an entry and round for the Euclidean objective: 736 B at P = 8, 368,000 B
  for 500 entries; 27 sums and 432,000 B for the correlation (*derived*); 2,944 B and 1,472,000 B at the
  graph form's largest P of 32.

**9. What the toy returns and what the oracle judges** (choice d). `pose_normal_terms` returns what SIMPLE
returns: the normalised objective, the gradient, and the Gauss-Newton matrix times the clamped regression
slope (`curvature_scale`, clamped to 0.05 .. 20), from the raw sums by SIMPLE's two finalisers on the host.
The batched addition returns the same per entry and also the scale. The oracle judges the objective
(`objective`), the gradient and the scaled matrix (`derivatives`), the scale (`scale`), and through it the
plain Gauss-Newton matrix (the matrix over the scale). The clamp's three branches are reached by Euclidean
particles that are a multiple c of the model at the planted pose, where the slope equals c (*derived* from
the two slope sums): c = 0.02, 1, 2.5 and 40. For the correlation the slope's argument is 1 for every multiple
at the planted pose (*derived*); its fixtures use c = 2.5 at three poses, and the report says which branches
they reached. The clamp is one private function, as in SIMPLE.

**10. Two forms; the fused launch is one threadgroup per entry, a fixed tree with `simd_sum`** (choice b;
revised 2026-11-26 by run `mlxf_kernel_forms`, which measured this choice at K5's shape).

- *Graph form* (the reference, the CPU path, always kept): per tile of entries, the coordinates, weights and
  27 positions as arrays, one `mlx_take` on the bank, the per-pixel products, and `sum` over blocks of the
  pixel dimension, giving `(sums, P, entries)`. About 4.6 MB live per entry at 6,144 pixels (*derived*: 27
  gathered complex values, four float32 weight arrays of 27, the int32 positions), so a tile of 64 entries is
  about 0.3 GB and a tile of 500 about 2.3 GB.
- *Fused form* (GPU only), the tree of suite `reduce` (R2): one threadgroup of 256 threads per entry,
  `grid = [256 x entries, 1, 1]`, threadgroup `[256, 1, 1]`. Thread t of an entry loops over the pixels t,
  t + 256, ... in that order with a compensated partial per quantity (decision 8); `simd_sum` reduces the
  partials within each SIMD group; the 8 SIMD groups' sums go to a `threadgroup` array (8 x 27 x 4 = 864 B,
  under the 32,768 B the wrapper admits) between barriers, and are written out as P = 8 partials or summed by
  one thread in a fixed order to P = 1 (decision 8). No two threads write one element, nothing is atomic, and
  the order is fixed: the form is repeatable by construction (R2 bit-repeatable over processes, *measured*).
  The threadgroup in {128, 256, 512} and the entry quantum are swept in Phase 4.
- *Why the tree* (*measured*, suite `reduce`, 500 evaluations of 23 sums over 6,144 terms, median of five
  interleaved pairs, two invocations): 8.13 / 8.08 times faster than one thread per evaluation (R0, 2.07 ms
  against 0.255 ms), and about 2.8 times faster than MLX's graph `sum` (R3; its direct verdict inconclusive by
  R3's own A-A floor of 10 to 19 %, every direct pair at 2.03 or above). The draft's choice, one thread per
  block of `npix / PK` pixels writing PK partials, launches between R0 and R2 in width and was not measured;
  it becomes the first fallback. The mlx3D note's section 4 proposed the tree; the draft did not build it
  because it rested on one scratch probe, which suite `probe` has replaced.
- *Fallback named in advance.* If probe A shows that the tree fails to build, is not exact or is not
  repeatable with K5's 27 gathered reads a pixel, the fused form is the draft's: `grid = [PK, entries, 1]`, one
  thread per block of `npix / PK` consecutive pixels with a compensated sum per quantity, a device `sum`
  folding PK / P adjacent blocks, PK in {32, 128, 512}. If that fails too, one thread per pixel writing its
  products `(sums, npix, entries)` and a device `sum` over blocks: 23 x 6,144 x 4 B = 565,248 B an entry,
  282.6 MB a round of 500 entries (*derived*), which is why it is last.

**11. The lockstep and the converged particles** (choice a, second half). SIMPLE's rules are kept one by
one: the scaled system, the observability test before the stationary test, the damping
(`LM_INITIAL_DAMPING` 1e-3, the diagonal's floor), an unreliable damped solve as a rejection, the step's caps
(0.1 rad, 1 pixel), the predicted reduction's tests, the acceptance ratio 0.25, the relaxation at 0.75, the
rejection multiplier from 4 with its cap, eight consecutive rejections, 40 iterations, the cumulative bounds,
the `active` mask, and the transaction's commit rule (the final objective finite and strictly below the
seed's, else the seed returned bit for bit with its status). The form differs: `lm_begin` takes the seed's
terms, `lm_advance` runs the host-only part of the iterations until a trial pose is proposed or the solve
ends, `lm_answer` takes the trial's terms. A round is: every active particle advanced (an OpenMP loop over
particles with `params%nthr` threads, no library call inside), one evaluation of all proposed trials, one
host wait at the copy of the partials, every answer fed. At most 41 rounds a batch (*exact*).
*Converged particles leave the launch.* A round evaluates the active entries only; the device takes their
slot indices as an input. In the fused form the grid's entry extent is the active count rounded up to a
multiple of 32 (*guessed*), the count is an int32 input and threads beyond it return at once, so a batch of
500 needs at most 16 kernel objects, each costing 2.6 to 3.1 ms at its first evaluation and none recompiled
(MLX keys its kernel library by the source, never by the launch configuration; *measured*, run
`mlxf_kernel_forms`, suite `sizes`), at most about 50 ms a process. The
work a fixed launch would waste, 1 - (evaluations / (particles x rounds)), is reported from the counters; a
fixed-shape variant is not built. Invalid slots (power at or below `NUMERIC_FLOOR`) get
`CARTFT_INVALID_PREPARATION` without an evaluation.

**12. The seam** (choice c).

| Question | Answer |
| --- | --- |
| Who owns the device state | `cartft_calc%ws`, a `class(device_work)` whose type is `cartft_workspace`; `cartft_pose_opt` owns none |
| Resident, and from when | the reference bank, from the first evaluation after `set_ref` to `kill`; the batch's slots and the pixel table, from the first evaluation after `set_ptcl` to `new_ptcls` or `kill`; the kernel objects, to `kill` |
| What crosses per round | in: 40 B an active entry; out: the partials (decision 8) |
| What stays on the host | the staging of references and slots, the addition of partials, the finalisers, the clamp, every decision of the solve, the 5 by 5 damped solve by `spd_solve_rel` in double, the poses and statuses |
| Where the host waits | once a round, at the copy of the partials (a wait costs 0.17 ms, *measured*, K8); once at each `set_ref` and upload |
| What a part process holds | 2 nstates cubes (0.54 GB at box 160 and one state), its batch's slots (37 MB at 500), the transform's working memory while a reference is prepared, a tile's intermediates in the graph form |
| What SIMPLE's loop becomes | the team's loop over particles in `simple_strategy3D_matcher.f90` becomes one serial call per batch whose rounds thread the host part; the preparation loop is unchanged |

The alternative for the reference, SIMPLE's packed half with the wrap and the conjugate in the kernel, saves
275 MB a state (*derived*) and is not built: memory per part is reported, never a reason (ruling of 2026-11-25).

**13. Fixtures** (choice e). All are built by `mlxf_cartft_fixture` through the oracle's public interface
(finding 8): a seeded cube of five Gaussian blobs, a seeded CTF array, a seeded noise spectrum, planted poses
from seeded Euler angles and shifts, and particles that are `model` at the planted pose times a multiple,
values computed in double and rounded once. Seeds 1, 2, 3.

| Fixture | Box (padded) | Shells | Pixels | Entries | Where |
| --- | --- | --- | --- | --- | --- |
| small, terms | 16 (32) | 1 .. 7 Euclidean, 0 .. 7 cc | 88, 89 (*exact*) | 4 particles (c = 1, 2.5, 0.02, 40) x 3 poses | fast gate, both devices |
| small, recovery | 16 (32) | same | same | 8 particles, noise-free, starts 0.05 to 0.15 rad and 0.5 to 2 pixels away | fast gate, both devices |
| small, noisy | 16 (32) | same | same | 4 particles, noise power 0.1 of the model's | fast gate, both devices |
| middle | 64 (128) | 2 .. 25 | 1,022 (*exact*) | 8 particles x 2 poses | named-only `cartft_calc_n64` |
| bench | 160 (320) | 2 .. 62 | 6,136 (*exact*) | batches of 1,500, 500, 250 | `test=bench_cartft` |

The starts stay inside `rotation_bound` = 10 degrees (SIMPLE's default `athres_cont`, 0.1745 rad) and
`trs` = 5 pixels (*guessed*; SIMPLE's default 0 makes the solve rotation-only, which one case of the recovery
fixture covers). The oracle's transform is by explicit sums: 3 x 128**4 = 8.1e8 complex products at the
middle fixture and 3 x 320**4 = 3.1e10 at the bench's size (*derived*); probe D decides whether the bench's
accuracy suite runs at box 160 or reports the middle fixture only.

**14. Error measures and tolerances.** With G the oracle's matrix over its scale and f0 the sum of the
model's and the particle's powers over the particle's power (the objective's scale before cancellation):

| Quantity | Measure | Ceiling on seed 1 (a larger number is a stop) |
| --- | --- | --- |
| `predict` | a pixel's error over the sum of the moduli of its 27 terms (K2's measure) | 1e-5 (*guessed*; K2's projection fixture measured 1.5e-6) |
| objective | Euclidean: the error over f0; cc: the error itself | 1e-5 (*guessed*) |
| gradient | the largest of an entry's errors over sqrt(2 G(a,a) f0) | 1e-5 (*guessed*) |
| matrix | the largest of an entry's errors over sqrt(H(a,a) H(b,b)) | 1e-5 (*guessed*) |
| scale | the relative error | 1e-5 (*guessed*) |
| shift terms | as the gradient and the matrix, on the 2 and 2 by 2 block | 1e-5 (*guessed*) |
| middle and bench sizes | the same measures | 1e-4 (*guessed*; K2 measured 1.45e-5 a sample at coordinates near 124) |

*Ruling R1 (2026-11-27, Hans, after the Phase 1 stop), applied from Phase 1:* `predict` is judged by two measures,
on the small fixture and folded into the middle fixture's number alike, each frozen on seed 1, judged on seeds 2
and 3 at twice, each with its planted violation: **local**, K2's measure over the disk's pixels whose gather of
|f| is at least `CARTFT_PRED_CUT` = 1e-2 of the reference's largest |f| (*chosen*, after seeds 2 and 3 were seen);
**global**, the largest error over the disk over the largest gather of |f| on the disk. `CARTFT_PRED_ERR` and
`CARTFT_N64_ERR` are the local measures; `CARTFT_PRED_GLOBAL_ERR` and `CARTFT_N64_GLOBAL_ERR` the global ones.
Reason: K2's measure divides the float32 transform's global rounding by local magnitudes, which at the rim are
about 1e-3 of max |f|, and so varies five times between seeds.

*Ruling R4 (2026-11-27, Hans, after the Phase 4 stop), applied from Phase 4:* the fused form's terms
(objective, gradient, matrix, scale) are judged on every seed at `CARTFT_POSE_FLOOR_FACTOR` = 4 times the graph
form's frozen numbers (R3's factor), not twice; measured worst before the ruling 2.06 times (GPU, seed 3,
Euclidean matrix and scale: the per-pixel float32 rounding of one compiled loop against MLX's separate element-wise
operations). No new frozen numbers; every other fused gate keeps its factor.

Each is measured on seed 1 on both devices, frozen in `mlxf_test_defs.f90` (`CARTFT_PRED_ERR`,
`CARTFT_OBJ_ERR`, `CARTFT_GRAD_ERR`, `CARTFT_MAT_ERR`, `CARTFT_SCALE_ERR`, `CARTFT_N64_ERR`,
`CARTFT_BENCH_ERR`) and in Progress, and judged on seeds 2 and 3 at twice the frozen number
(`POLAR_ROW_FACTOR`, the factor the projection's gates use). The fused form is judged with the same numbers.

**15. Recovery and its bound.** Errors are the oracle plan's: the rotation's
2 asin(|R - R_true|_F / (2 sqrt 2)) in radians, the shift's Euclidean norm in pixels.

- *The solve alone.* The resumable solve, fed the oracle's double-precision terms by the tester, against the
  oracle's `solve` on the noise-free fixture: the same number of accepted steps, and final poses within 1e-10
  rad and 1e-10 pixel (*guessed*; both are double; finding 7's differences do not act there).
- *Noise-free.* The lockstep recovers each planted pose within `CARTFT_REC_ROT` and `CARTFT_REC_SHIFT`,
  measured on seed 1 on both devices, frozen, judged at twice on seeds 2 and 3. Ceilings 1e-5 rad and 1e-5
  pixel (*guessed*: a hundred times the estimate 1e-7 of a float32 model's error over the fixture's lever
  arm; the oracle recovers to 1.5e-10 rad and 3.8e-11 pixel in double). Statuses and step counts are
  reported, not gated: near a zero residual float32 ends on rejections where the oracle ends on the gradient.
- *Ruling R2 (2026-11-27, Hans, after the Phase 2 stop), applied from Phase 2:* the noise-free recovery
  fixture's starts are drawn in the seed's fixed sequence until the reference solve (the resumable solve with
  SIMPLE's rules and the transaction's guard, 10 degrees and 5 pixels about the start, fed the oracle's double
  terms) ends within `CARTFT_START_TOL` = 1e-6 of the planted pose; the planted pose stays the judge and the
  guard stays in; the fixture counts the trapped draws and where they ended (a note for SIMPLE). The
  correlation's noise-free recovery has a fixed ceiling `CARTFT_CEIL_REC_CC` = 1e-3, not frozen; the Euclidean one
  keeps 1e-5, frozen on seed 1 and judged at twice. Control 8 must fail under both.
- *Ruling R3 (2026-11-27, Hans, after the second Phase 2 stop), applied from Phase 2:* `CARTFT_REC_ROT`,
  `CARTFT_REC_SHIFT`, `CARTFT_NOISY_ROT` and `CARTFT_NOISY_SHIFT` are frozen on seed 1 and judged on seeds 2 and 3
  at `CARTFT_POSE_FLOOR_FACTOR` = 4 times (*chosen*, after seeds 2 and 3 were seen at 2.95 and 2.13 times); every
  other number keeps twice. A standing delegation of the same day lets the controller rule a float32-floor freeze
  stop (at least ten times under its ceiling) by its recommended option.
- *Noisy.* The toy's final pose against the oracle's `solve` from the same start: within
  `CARTFT_NOISY_ROT` and `CARTFT_NOISY_SHIFT`, measured and frozen the same way (ceilings 1e-3 rad and 1e-3
  pixel, *guessed*); every transaction ends committed.
- *Independence.* A particle's pose, status and passes do not depend on the other particles of its batch or
  on `nthr`: bit for bit in the fused form; in the graph form bit for bit if Phase 2 measures it so on
  seed 1, within the frozen recovery numbers otherwise.

**16. Controls.** Each gate has a planted violation, built in a patched copy, shown to fail, removed.

| # | Planted | Fails |
| --- | --- | --- |
| 1 | the sign of one slope weight in the device gather | the gradient and the matrix against the oracle |
| 2 | the central pixel counted twice | the correlation's objective (band from shell 0) |
| 3 | the clamp removed | the matrix and the scale of the c = 40 and c = 0.02 particles |
| 4 | the reference's envelope left out of `set_ref` | `predict` against the oracle's gather |
| 5 | the active list shifted by one after the first particle ends | independence and recovery |
| 6 | a pose planted with a coordinate within 1e-6 of a half-integer, then the stencil's base forced one down | the terms at that pose (first shown to pass unforced) |
| 7 | `LM_INITIAL_DAMPING` set to 0.1 | the solve alone against the oracle's steps |
| 8 | the shift gradient's sign | recovery |
| 9 | one bit of the second invocation's rotation rows | repeatability |
| 10 | an MLX name imported by a host file; a ledger line removed; a stub's message changed | rules `seam` and `mirror`; `check_toy_offstate.sh --exec` |
| 11 | one limit of `oracle_pose_selfcheck` halved below its measured error | sub-suite `oracle_pose` |

**17. Repeatability** (roadmap decision 8). On the GPU, for each form at its default configuration: the
partials of the small terms fixture and the poses, statuses and passes of the small recovery fixture are equal
bit for bit between two evaluations in one process and between two invocations of the executable (a digest
line each prints, compared by the run). A form that fails is not kept. A wrong or varying result that the
toy's code does not explain is treated as MLX issue #4603 until shown otherwise: reduced, recorded, stopped.

**18. The bench.** `mlxf_test_exec test=bench_cartft suite=<mode>`, keys `form`, `tile`, `blocks`, `tg`,
`batch`, `nbatch`, `objfun`, `nthr`, `nparts`, `part`, `go`, `seed`, `passes`; a key a suite does not read
stops it. Suites: `time` (the canonical driver), `sweep` (tile, blocks and threadgroup, one batch),
`accuracy` (the oracle at 8 particles and 2 poses, at box 160 if probe D allows), `stages` (seconds of
staging, upload, evaluation, copy, host solve, apart).
*The canonical driver:* one part's share of a pass of continuous refinement, from the first `set_ptcl` of the
first batch to the last pose on the host: per batch, the slots staged by a team, the upload, the lockstep to
every status. The references are set before the window; `set_ref`'s seconds are reported apart. The work is
30,000 particles a pass in every split (*guessed* size): 20 batches of `50 nthr` particles per part, so 1,500
at one process and 30 threads, 500 at three and 10, 250 at six and 5 (*derived* from SIMPLE's batch rule).
Phase 3 may scale `nbatch` so that the graph form's pass lasts between 2 s and 60 s; it is frozen then.
*Data:* 1,500 distinct particles made once before the window: the toy's `predict` at seeded planted poses,
times the CTF array, plus seeded noise at ten times the model's power per pixel (*guessed*); starts displaced
by up to 3 degrees and 2 pixels (*guessed*); `objfun` Euclidean for the verdict, cc timed and reported. If
fewer than 95 % of the transactions commit, the noise is lowered to the model's power and that is recorded
(95 % is the share SIMPLE's `cont_refine3D_1jxy` asks in the basin).
*Units:* evaluations per second (one entry over the band; the launcher's rate, `RUN_PARTS_UNIT=evals`), and
SIMPLE's own from `cartft_pose_work%write_bench`: transactions per second, passes per solve, ns per
pixel-evaluation. Five passes after one untimed pass; the median pass and the best are printed; digests are
computed after the last pass and their seconds printed (K2 found the go window dominated by digests).
Protocol: Release, nothing else built or run, one-minute load at most 4 with `uptime` recorded, MLX peak and
one process's footprint recorded, `mlx_synchronize()` before memory samples.

**19. One, three and six processes.** `scripts/run_parts.sh` with `RUN_PARTS_BENCH=bench_cartft`,
`RUN_PARTS_SUITE=time`, `RUN_PARTS_UNIT=evals`, `RUN_PARTS_LOAD=4`, for each kept form: 1 x 30, 3 x 10, 6 x 5
threads. Reported: the total rate, the rate per process, the seconds from go to the last exit, one process's
footprint and MLX peak, and roadmap decision 12's two conditions (a total rate at 3 or 6 below 0.8 of one
process's; a summed footprint above 51.5e9 B). Estimate of one process (*derived*): the bank 0.54 GB, a
reference's preparation bounded by K2's whole MLX peak at this padded box (1.94e9 B, *measured*, K2's report),
a graph tile of 64 entries 0.3 GB: under 4.5 GB, so 27 GB at six, below the launcher's guard of 82.46e9 B.
The bench refuses a tile whose derived live size is above `CARTFT_BUDGET_B` = 8e9 B (*guessed*).
Memory is reported, never a reason to reject a form.

**20. Keep or delete, and what stands for SIMPLE** (choice g). The fused form is compared with the graph
form, each at its canonical configuration (tile, blocks, threadgroup) frozen from the `sweep` suite before
the verdict runs, on the canonical driver. *Ceiling first* (start of Phase 4, before the kernel is written):
the graph form's pass over the same pass with the evaluation replaced by stored partials (a null form in a
scratch copy); below 1.30 the fused form gets no phase and the run goes to Phase 6. *Verdict:* kept if the
graph form's time is at least 1.30 times the fused form's in both invocations, at one process (the median of
five interleaved pairs' ratios of median passes) and at three (go to last exit), at equal work and with the
fused form inside the accuracy, recovery and repeatability gates; six processes are reported. Kept means
selectable by `set_eval_form` with the graph form the default; deleted means the fused module and its
ledger lines are removed.
*SIMPLE's cost:* no record in hand, and none is invented. The verdict does not use one. The report prints
the toy's rates in SIMPLE's units so that a `cont_refine3D_bench` record made later compares directly, and,
labelled as context and not as a comparator, the families note's 1.9 GFLOP/s a thread over 3.2 Mflop: about
1.7 ms a pass and thread (*derived* from two derived figures).

**21. The shell residual.** Carried, once per particle: after the lockstep ends, one more launch at the
committed poses returns the residual's power by shell (the block sums of a pixel table ordered by shell, or a
product with the shells' membership matrix), added in double; `get_shell_residual` returns it and
`pose_normal_terms` fills its optional dummy the same way. SIMPLE gets it in every pass; the solve never
reads it, so the result is the same and 61 sums a pass are saved. Judged against shell sums the tester forms
in double from the oracle's `model` (the oracle has none), within `CARTFT_OBJ_ERR` per shell over f0.

**22. The mlx3D note's proposed kernel decisions, as applied here.** Sizes that change per launch (the active
count) go in an int32 input; sizes fixed for a run (the pixels, the block length, E, the strides) are template
integers (its proposed decision 4, *measured* by run `mlxf_kernel_forms`: equal per launch, a new value 3 ms
in an input against 42 ms as a template; the bench's sizes do not change within a run). Its proposed decision
5 waits for a measured rebuild cost: a new object of an existing source costs about 3 ms (*measured*, same
suite); this run reports the kernel objects built per batch and their seconds.

**23. A file the table does not name.** The run may add a row for a new
`src/test/toys/cartft/mlxf_toy_cartft_*.f90`, `src/test/toys/cartft/mlxf_cartft_*.f90` or a tester of them
before its first edit, with its ledger lines and the map regenerated. Any other unnamed file is a stop.

**24. Counts and the fast gate's cost.** Existing sub-suites keep the counts Phase 0 finds. `unit_kernels`
gains `oracle_pose`, `cartft_calc`, `cartft_pose_opt`, and `seam` grows by the new class's cycles and
refusals; the run records each count. The new sub-suites add at most 3.0 s to `unit_kernels` in Release
(*guessed*: the oracle's self-check ran in 0.13 to 1.02 s standalone, *measured*, oracle report); an entry
above 0.5 s says why in the registry. Named-only: `cartft_calc_n64`. The process budget stays 13.

**25. Differences from SIMPLE, all recorded in the files' headers and the report.** No `ori`, so no `refine`;
no priors, stages or `refine_shift` (`shift_normal_terms` is carried and judged); the CTF as values; one band
and one objective per batch; the resumable solve; the lockstep and its serial batch call; float32 coordinates
and phases; the shell residual once; `sigma_contribution`, `score`, `write`, `read`, `set_refvol`,
`gather_ref`, the full-disk variants and `cartft_pose_work`'s type are not carried (its counters are the
batch record's). The toy clips a band at box/2 as SIMPLE does.

### Defaults taken without a question

- The expanded full cube and the stacked bank (decision 5); the pixel table in SIMPLE's loop order.
- The upload at the first evaluation after a `set_ptcl`, never inside a team's region.
- `shift_normal_terms` uses the pose evaluation's launch and keeps the shift's sums: no second kernel.
- The records in `mlxf_test_defs.f90`; `CARTFT_FORMS` beside `PROJ_FORMS`; default form `graph`.
- The oracle is not edited. Its fixture stays its own; K5's fixtures restate nothing of it but the constants
  of the solve, which are SIMPLE's.
- Probes are scratch programs outside the copy of the checkout; their numbers go to Progress.

### The choices that are the maintainer's

- **4**: `cartft_calc` refuses the host backend (recommended) or carries a host route in SIMPLE's arithmetic.
- **8** (revised): partials added in double with P from a measured table per form (recommended; P = 1, the
  tree's float32 total, now expected from the measured 8.6e-9), and compensated per-thread partials inside the
  tree (recommended), or plain partials.
- **9**: the toy returns SIMPLE's scaled matrix and the scale beside it (recommended), or the plain matrix.
- **10** (revised): the fused launch is one threadgroup per entry reducing by a fixed tree with `simd_sum`
  (recommended, *measured* 8.1 times faster than one thread per evaluation at K5's shape), with the draft's
  one thread per block of pixels as the first fallback.
- **11**: converged particles leave the launch through an active list (recommended), or a fixed launch.
- **12**: what is resident and where the host waits, as the table says.
- **13, 15, 18**: the fixtures, the recovery bounds' ceilings, the bench's size, data and units.
- **20**: the fused form against the graph form; nothing stands for SIMPLE unless the maintainer supplies a
  `cont_refine3D_bench` record at box 160 before Phase 5.
- **1, 21**: both objectives; the shell residual once per particle.

## 4. Not in this plan

- Any change of `src/core`, `src/defs`, the generator or the parity ledger (315 public names at `ae7d623`,
  none pending; rank 2g's additions are its own).
- A measurement of SIMPLE, a change of SIMPLE, or SIMPLE's plan for this family (families note, section 9).
- A CTF model, an `ori` class, image preparation (`prepimg4align_cart`), the sigma update, symmetry, states
  above what `nstates` already allows, priors.
- B1 (the discrete search of the Cartesian objective) and the choice of seeds for the solve.
- `mlx_custom_function`: the gradient is analytic in the kernel (mlx3D note, section 4).
- A change of the polar toy, the projector, the reconstructor, or of any oracle.
- A second fused form beside the one decision 10 keeps (the fallbacks are built only in its place).

## 5. Change types and gates

| Phase | Change | Gates at the phase's end |
| --- | --- | --- |
| 0 | none in the repository | the base builds in Debug and Release from scratch with zero warnings; the fast gate passes in both; counts and times recorded |
| 1 | new test-only modules in `src/test/toys/cartft/`, ledgers, defs, registry, the folders' `.inf` files, the code-base map | the gates of every phase (below); `oracle_pose` and `cartft_calc` on both devices; controls 1, 2, 3, 4, 6, 11; repeatability of the graph form; tolerances frozen |
| 2 | the solver, the driver, the off-state program, sub-suite `seam` | every phase's gates; `cartft_pose_opt` on both devices; controls 5, 7, 8, 9, 10; `scripts/check_toy_offstate.sh --exec` |
| 3 | the bench with the graph form | every phase's gates; the bench's keys refuse what they do not read; the splits recorded |
| 4 | the fused form | every phase's gates; decisions 14, 15 and 17 on the fused form; controls 1, 5 and 9 repeated on it |
| 5 | the verdict; removal if "delete" | every phase's gates; the ledgers equal the code |
| 6 | documents | every phase's gates; `scripts/check_embed.sh`, `scripts/check_toy_offstate.sh --exec`, `scripts/check_install.sh`, `scripts/release_gate.sh --allow-dirty`; the Release fast gate 10 of 10 |

The gates of every phase: Debug and Release from scratch in hand-configured trees
(`-DMLXF_WERROR=ON -DFORTLS=OFF -DBUILD_TESTS=ON`), zero warnings; the fast gate in both; `scripts/check_tree.sh`;
`scripts/restyle_fortran.py` and `scripts/format_use_blocks.py` on every touched Fortran file (the static gate
includes rank 2d's rules `publist` and `size`, the `.inf` descriptions and the code-base map); the existing
unit areas keep the counts Phase 0 finds on the base (at `ae7d623`, *measured*: core 214 to 216, array 193,
ops 2,462, fft 194, linalg 632, compile 63, fast 152, random 486, transforms 274, io 846, distributed 55,
kernels 1,953; rank 2g, K3 and K4 may have changed them), kernels plus this plan's sub-suites.

## 6. Acceptance

1. `oracle_pose`: the 32 checks of `oracle_pose_selfcheck` within their limits, asserted (*exact* count).
2. `predict`, the objective, the gradient, the matrix, the scale and the shift terms of both objectives
   within twice the numbers frozen on seed 1, on seeds 2 and 3, on both devices, in each kept form
   (decision 14); every frozen number below its ceiling.
3. The clamp: the scale of the c = 0.02 particle is 0.05 and of the c = 40 particle 20 within
   `CARTFT_SCALE_ERR`; the branches the correlation's fixtures reached are named.
4. The solve alone equals the oracle's steps (decision 15, first item).
5. Recovery, noisy agreement and independence (decision 15), on both devices, in each kept form.
6. Repeatability bit for bit, two evaluations and two invocations, each kept form (decision 17).
7. The accumulation table (decision 8) measured, P frozen, the table in the report.
8. The seam: host files import no MLX name; the off-state build compiles the new host and glue files and its
   program's new checks pass; `SEAM_PENDING` stays 0; both ledgers equal the code.
9. Every control of decision 16 shown to fail and removed, each with its output line in Progress.
10. Timings: the canonical driver at 1, 3 and 6 processes for each kept form, with the rates in decision 18's
    units, footprints, MLX peaks, `uptime`, and decision 12's two conditions evaluated.
11. The verdict by decision 20's rule, from configurations frozen before the verdict runs.
12. The fast gate within its bound (38.74 s) and the new cost within decision 24's 3.0 s, or the reason.

Reported, not gated: the middle and bench accuracy; statuses and step counts; passes per solve; the share of
work the active list saves; the kernel objects built per batch and their first evaluations (about 3 ms each,
*measured* by run `mlxf_kernel_forms`); cc's timings; `set_ref`'s seconds; the stage seconds; the first
evaluation of a new kernel source (about 42 ms, *measured*, same run).

Reserved for the maintainer: the rulings of section 3; whether a kept fused form becomes the default; whether
SIMPLE's plan for B2 is opened (families note, section 9); what is committed.

## 7. Common rules and stop conditions

The run works on the M5 Ultra only (30 cores, 103.1 GB, the only GPU), in the session, in a copy of the
checkout, one run at a time; nothing else is built or run while a step is timed. Git is read-only: nothing
is committed or pushed. SIMPLE is read through `git -C ~/src/SIMPLE show 28c753993:<path>` only and is not
measured. No production data. A finding about MLX or mlx-c becomes a numbered entry of
`AI_notes/notes/planned/apple_questions.md` after the last one Phase 0 finds (36 at `ae7d623`), written, never sent.

Stops (the run records the state, leaves the tree at the last passing phase, and reports):

- a wrapper the toy needs is missing from `mlxf`, or a `src/core` change would be needed;
- a seed-1 measurement above its ceiling (decisions 14 and 15), or a judged seed above twice the frozen number;
- the oracle and the toy disagree and the oracle is the suspect: the oracle is not edited here;
- a result that varies between runs or is wrong without a cause in the toy (MLX issue #4603 as the suspect);
- probe A fails and the named fallback fails too;
- the fused source does not compile after two corrections informed by `mlx_last_error()`;
- a file outside the file table and outside decision 23 would have to change;
- a phase passes 1.5 times its box without its exit;
- the machine cannot be made quiet for a timed step within the launcher's wait.

Gates no ruling may waive: the oracle as judge and the toy importing no oracle; tolerances frozen before the
run they judge; a planted violation for every gate; repeatability; zero warnings in Debug and Release; the
static gate; both ledgers; no MLX name in a host file; the graph form kept whatever the verdict; the 30 % rule
on the canonical driver's elapsed time with submission, waits and collection included.

## 8. Phases

### Phase 0: the base, the premises and the probes (box: 90 min)

1. Pin the base's hash. Build Debug and Release from scratch; run the fast gate in both; record the counts of
   every unit area, of `unit_kernels`' sub-suites, the fast gate's time and entries.
2. Re-check the queue's premises (section 2) and the items listed as not verified there.
3. Probe A: decision 10's tree at K5's gather: `grid = [256 x 500, 1, 1]`, threadgroup 256, each thread
   looping over 24 pixels at stride 256, reading 27 voxels of a 323**3 complex64 cube at seeded coordinates,
   keeping 23 compensated partials, `simd_sum` and the fixed sum over the 8 SIMD groups: it builds, its sums
   equal a host double sum within 1e-6 of the terms' moduli, two runs give equal bits; seconds at
   threadgroups of 128, 256 and 512, and the draft's block form at PK = 32 and 128 beside it.
4. Probe B of the draft (the `threadgroup` array, the barrier and `simd_sum` alone) is not run: suite `probe`
   of run `mlxf_kernel_forms` measured them (Apple question 26), and probe A re-checks them at K5's shape.
5. Probe C: `mlx_take` of 27 x 6,144 x T positions from a bank of two 323**3 cubes: seconds and MLX peak at
   T = 16, 64, 250, 500.
6. Probe D: `oracle_dft_3d` on a 320**3 cube: seconds and resident size.
7. Probe E: `mlx_rfftn` of a 320**3 real cube and the expansion to 323**3: seconds and MLX peak.

**Exit:** the base passes as found; every premise is confirmed or its new value recorded; probes A, C, D, E
have numbers; the fused design (the tree or a fallback of decision 10) and the bench accuracy's size are fixed
in Progress.

### Phase 1: the calculator in the graph form on the small and middle fixtures (box: 240 min)

1. `mlxf_cartft_fixture`, `mlxf_oracle_pose_tester` with its registry row (acceptance 1, control 11).
2. `mlxf_toy_cartft_calc`, its glue and workspace: `new`, `kill`, `set_ref`, `ref_exists`, `new_ptcls`,
   `set_sigma2`, `set_ptcl`, the getters, `predict`; the ledgers' lines; `cartft.inf`, `toys.inf`,
   `oracles.inf` and the regenerated `AI_notes/specification/code_base_map.md`.
3. `predict` against the oracle's reference and gather on the full disk, the rim included (control 4).
4. The batched evaluation in the graph form, `pose_normal_terms`, `shift_normal_terms`, the finalisers.
5. The accumulation table (decision 8) at the middle fixture; P frozen.
6. Tolerances measured on seed 1 on both devices, frozen; seeds 2 and 3 judged; controls 1, 2, 3, 6.
7. Repeatability of the graph form (control 9's plant is shown in Phase 2 with the poses).

**Exit:** acceptance 1, 2, 3 and 7 hold for the graph form; `cartft_calc_n64` runs by name; the gates of
every phase pass; the frozen numbers are in Progress.

### Phase 2: the resumable solve, the lockstep and recovery (box: 210 min)

1. `mlxf_toy_lm_solver`: the rules of decision 11; the solve alone against the oracle (control 7).
2. `mlxf_toy_cartft_pose_opt`: the pose problem, `refine_pose`, `refine_pose_batch`, the active list, the
   commit rule, the statuses, the counters, the shell residual (decision 21).
3. Recovery, noisy agreement and independence on seed 1, frozen; seeds 2 and 3; controls 5, 8, 9.
4. The off-state program's checks; sub-suite `seam`'s cycles and refusals; control 10.

**Exit:** acceptance 4, 5, 6 and 8 hold for the graph form; `scripts/check_toy_offstate.sh --exec` passes;
the gates of every phase pass.

### Phase 3: the bench and the graph form's timings (box: 180 min)

1. `mlxf_bench_cartft` with its suites and keys, its table in the launcher's column layout, the `go` file.
2. The `sweep` suite for the graph form's tile; the canonical tile frozen. `nbatch` frozen.
3. The `stages` suite; the `accuracy` suite at the size probe D fixed; `CARTFT_BENCH_ERR` frozen.
4. The canonical driver at 1, 3 and 6 processes, two invocations each.

**Exit:** the graph form's rates, footprints and peaks at the three splits are in Progress with `uptime`;
the bench refuses keys it does not read; the gates of every phase pass.

### Phase 4: the fused form (box: 210 min)

1. The ceiling of decision 20 in a scratch copy. Below 1.30: record it and go to Phase 6.
2. `mlxf_toy_cartft_workspace_fused` in the design Phase 0 fixed; `set_eval_form`, `set_eval_tile`; refusal on
   the CPU device with a message.
3. Decisions 14, 15 and 17 on the fused form with the numbers frozen in Phases 1 and 2; controls 1, 5, 9.
4. The accumulation table of decision 8 for the fused form (P in {1, 8}); P frozen.
5. The `sweep` suite over the threadgroup, the entry quantum and decision 8's plain-partial variant; the
   canonical configuration frozen.

**Exit:** the fused form passes acceptance 2, 5 and 6, or it is removed here with the reason; its canonical
configuration is in Progress before any verdict run; the gates of every phase pass.

### Phase 5: the verdict (box: 150 min)

1. Interleaved pairs graph, fused at one process, five pairs, two invocations; the same at three processes
   through the launcher (go to last exit); six processes reported.
2. The rule of decision 20 applied.
3. Kept: the default stays `graph`. Deleted: the fused module, its tests and its ledger lines removed, the
   build and gates repeated.

**Exit:** the verdict with every ratio it rests on is in Progress; the tree holds exactly what the verdict says; the
gates of every phase pass.

### Phase 6: the record (box: 75 min)

1. `completed/mlxf_kernel_k5_report.md`: the numbers of section 6, the findings of section 2 as they ended,
   what a SIMPLE plan for B2 would have to do (the resumable solve, the serial batch call, the upload point).
2. The families note (B2's row, the open decisions closed, the flop count), the roadmap, the toy and test
   policies, the binding contract policy's "Measured by the toys" if a wrapper fact was measured, a new Apple
   entry after the last if the run met an MLX or mlx-c question, the history, the notes' README; the
   folders' `.inf` files and `AI_notes/specification/code_base_map.md` for what was kept.
3. The last gates of section 5. The report ends with a commit message, without an attribution or co-author
   line, that names every new file.

**Exit:** every gate of section 5 passes; this plan moves to `completed/` with its Progress filled.

### File table

| File | What | Phases |
| --- | --- | --- |
| `src/test/toys/cartft/mlxf_cartft_fixture.f90` | new: seeded fixtures through the oracle's public interface | 1, 2, 3 |
| `src/test/oracles/mlxf_oracle_pose_tester.f90` | new: asserts the pose oracle's self-check | 1 |
| `src/test/toys/cartft/mlxf_toy_cartft_calc.f90` | new: host (Phase 3: `eval_seconds`, the stages' clocks) | 1, 2, 3, 4 |
| `src/test/toys/cartft/mlxf_toy_cartft_calc_mlx.f90` | new: glue | 1, 2, 3, 4 |
| `src/test/toys/cartft/mlxf_toy_cartft_workspace.f90` | new: device, the graph form | 1, 2, 3, 4 |
| `src/test/toys/cartft/mlxf_toy_cartft_workspace_fused.f90` | new: device, the fused form (removed on "delete") | 4, 5 |
| `src/test/toys/cartft/mlxf_toy_cartft_calc_tester.f90` | new: sub-suites `cartft_calc`, `cartft_calc_n64` (Phase 2: its band sums move to the fixture, shared with the optimizer's tester; Phase 3: its oracle measures move to the fixture, shared with the bench's accuracy suite) | 1, 2, 3, 4 |
| `src/test/toys/cartft/mlxf_toy_lm_solver.f90` | new: host | 2 |
| `src/test/toys/cartft/mlxf_toy_cartft_pose_opt.f90` | new: host | 2 |
| `src/test/toys/cartft/mlxf_toy_cartft_pose_opt_tester.f90` | new: sub-suite `cartft_pose_opt` | 2, 4 |
| `src/test/toys/cartft/mlxf_toy_cartft_lm_quadratic.f90` | new (decision 23, Phase 2): host, a five-parameter quadratic `lm_problem` its caller evaluates, for the off-state program's run of the resumable solve | 2 |
| `src/test/bench/mlxf_bench_cartft.f90` | new: `bench_cartft` | 3, 4, 5 |
| `src/test/framework/mlxf_test_defs.f90` | the records, `CARTFT_FORMS`, the frozen numbers and defaults | 1, 2, 3, 4, 5 |
| `src/test/framework/mlxf_test_registry.f90` | rows of the sub-suites, `NAMED_ONLY`, `BENCHES`, `run_bench` | 1, 2, 3 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | the new class's cycles and refusals | 2, 4 |
| `src/test/toys/cartft/cartft.inf` | new: the folder's description (rule of every source folder) | 1, 2, 4, 5 |
| `src/test/toys/toys.inf` | names the new toy folder `cartft/` | 1 |
| `src/test/oracles/oracles.inf` | names the pose oracle's tester | 1 |
| `src/test/bench/bench.inf` | names the new bench | 3 |
| `AI_notes/specification/code_base_map.md` | regenerated by `scripts/generate_codeoverview.py` in each phase that adds or removes a Fortran file or edits an `.inf` (the static gate checks it) | 1, 2, 3, 4, 5, 6 |
| `scripts/toy_mirror.txt` | the new modules' lines; the header's list of SIMPLE files read | 1, 2, 3, 4, 5 |
| `scripts/toy_seam.txt` | the new stems with their classes | 1, 2, 4, 5 |
| `test/offstate/mlxf_offstate_exec.f90` | the calculator's refusals; the solve on a quadratic | 2 |
| `test/offstate/offstate.inf` | its description, if the program's line there names its checks | 2 |
| `doc/implementation_notes/planned/mlxf_kernel_k5.md` | Progress; moved to `completed/` at the end | 0, 1, 2, 3, 4, 5, 6 |
| `AI_notes/notes/completed/mlxf_kernel_k5_report.md` | new: the report | 6 |
| `AI_notes/notes/completed/mlxf_kernel_families.md` | B2 as delivered | 6 |
| `AI_notes/notes/planned/mlxf_roadmap.md` | K5's state | 6 |
| `AI_notes/notes/README.md` | the index | 6 |
| `AI_notes/policies/toy_example_policy.md` | the new classes and their backend answers | 6 |
| `AI_notes/policies/test_environment_policy.md` | the new sub-suites, the named-only one, the bench | 6 |
| `docs/reference/binding_contract.md` | "Measured by the toys", only if a wrapper fact was measured | 6 |
| `AI_notes/notes/planned/apple_questions.md` | a finding about MLX or mlx-c, if any | 6 |
| `AI_notes/history/2026-11.md`, or `AI_notes/history/2026-12.md` if the run ends in December | the batch as delivered | 6 |

Not in the table and not to be touched: every file under `src/core`, `src/defs`, `build/gen`; the oracles;
the polar toy, the projector and the reconstructor; `scripts/check_rules.py` (no new rule is planned: the
existing rules `seam`, `mirror` and `arity` read the new lines; a rule that turns out to be needed is a stop
with its proposal); `scripts/run_parts.sh` (its settings suffice).

## Progress

(one entry per phase, written by the run)

### Phase 0: done 2026-11-27, 15:30 to 15:40 (the M5 Ultra, macOS, 30 cores, the Apple GPU, in the session)

**Base** `3745b1120ee8c263fb484c65d67adb1931011fd4` (holds K4's `9581e64` and K3's `7be8a12` results, the Linux
run, CUDA Part A and its review). SIMPLE read at `28c753993` through `git show` and `git grep` only.
**Files changed:** this plan only (the two rulings recorded under "Depends on"; this entry). Logs and probe
sources under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/` (below `keep/`). Toolchain: Homebrew
gfortran 16.2.0, CMake 4.5.1, Homebrew mlx-c 0.8.0 (shared) with MLX 0.32.4; trees configured by hand as the
run's recipe says (`keep/build.sh`, `keep/gate.sh`).

**Exit items.**

1. *The base passes as found.* Debug and Release built from scratch with `MLXF_WERROR=ON`: zero warnings
   (`keep/p0_build_debug.log`, `keep/p0_build_release.log`); the fast gate 13 of 13 in both, run one after the
   other (`keep/p0_gate.log`, `keep/p0_ctest_fast_{debug,release}.log*`): CTest 17.91 s Debug and 10.47 s
   Release, the whole gate with the static gate 24.4 s and 17.0 s (*measured*, one-minute load 2.8 and 3.3);
   bound 38.74 s. GPU devices 1 (`unit_core`).
2. *Counts on the base* (Release, *measured*, `keep/p0_counts.log`, `keep/p0_unit_kernels_full.log`); these
   replace section 5's numbers: core 214, array 232, ops 3,132, linalg 714, fft 194, compile 63,
   transforms 308, fast 152, random 486, io 917, distributed 55, kernels 4,076 (polarft_calc 333,
   polar_shiftmap 834, eul_prob_tab 111, polarft_tail 55, oracle_projection 44, oracle_polar 46,
   oracle_neigh 7, projector 100, projector_chain 91, pcg_solver 86, reconstructor_pcg 192, seam 116,
   polarft_host 65, eul_prob_tab_neigh 1,996; 14 sub-suites, 8.76 s).
3. *The queue's premises* (section 2), each confirmed or replaced:
   - Rank 2g (report and commits `90f5932`, `1d7f09d`, `e445512`): integer means, variances and deviations in
     float32, `norm2` and floating means scaled, empty extrema as Fortran's identities, default-integer scalars
     on the operators, saves through a temporary, `mlx_check_indices`, `mlx_from` refusing an unknown size. No
     operation K5 calls changes its result (`sum` unchanged). **Differs:** it raised `unit_transforms`
     (274 to 283) and not `unit_core`, and it touched test files (`BENCHES` gained `user_costs`,
     `USER_COST_TOL` in `mlxf_test_defs.f90`). The later runs and `3745b11` raised the counts to item 2's.
   - Registry: `AREAS` 12 (as planned); **`BENCHES` 7** (`user_costs` added; `run_bench` cases polar_table,
     recon_pcg, projector, insert_probe, blas, kernel_forms, user_costs); **`NAMED_ONLY` 5**
     (`kernel_sources` added). K5's additions raise them to 8 and 6. Table forms unchanged.
   - `parameters` holds `box`, `box_crop`, `nthr`, `trs`, `nstates`, `l_mlx` (*exact*).
   - **`unit_kernels` 4,076 and `seam` 116** (were 1,953 and 88); fast gate 13 entries; time in item 1.
   - **Apple questions: last number 40**; K5's first new entry is 41.
   - `SEAM_PENDING = 0` (`scripts/check_rules.py`); ledger forms unchanged (`toy_mirror.txt`:
     `<toy module> <name> <SIMPLE module> <name>` or `<toy module> <name> addition <reason>`, the SIMPLE
     commit in the header; `toy_seam.txt`: `<stem> <class>`, 31 lines). The off-state program now also writes
     the `neigh_host` tables and checks the neigh driver's refusal; a new class follows that pattern (own line
     prefix, "built without MLX" refusal).
   - Launcher (`scripts/run_parts.sh`): columns 20 (rate), 21 (work), 26 and 27 (MLX peak and cache), 30
     (median pass) unchanged; 24 columns on a Mac; defaults `RUN_PARTS_LOAD` 2, `RUN_PARTS_MEM_SHARE` 0.8,
     `RUN_PARTS_LOAD_WAIT` 1,800 s; the run sets `RUN_PARTS_LOAD=4` as planned.
   - Followed from CUDA Part A: the kernel type is `mlx_custom_kernel` (ruling, under "Depends on"); test code
     asks for a GPU only through `mlxf_test_utils` (`test_devices`, `gpu_present`, `gpu_check_runs`,
     `metal_check_runs`; rule `devquery`): a Metal-only check of the fused form uses `metal_check_runs`.
4. *The items not verified at writing* (SIMPLE at `28c753993`):
   - `image%fft` (`fwd_ft`, `simple_image_fft.f90`) divides by `product(ldim)`; `set_ref` multiplies the padded
     transform by `padf**3`: net 1 / box**3, as the oracle (confirmed).
   - `set_ref`'s wrap table: `cyci_1d` over `loop_lims(3)` row 2 of the padded image, `[-boxpd/2, boxpd/2-1]`:
     period `boxpd` = 2 box, as the oracle (confirmed).
   - `lm_solve`'s predicted reduction: `predicted <= 0` is a rejection (damping raised, the loop continues,
     eight in a row end it); `predicted < predicted_tol * max(|f|, LM_NUMERIC_FLOOR)`, `predicted_tol` 1e-6 and
     `LM_NUMERIC_FLOOR = epsilon(1d0)**2`, ends the solve before the trial is evaluated with
     `rejection_terminal_status`; a non-finite prediction ends it with `proposal_status`. The solver holds no
     step cap: the caps are the problem's `limit_step` (`simple_cartft_pose_opt_system.f90`).
   - Every slot of a batch gets `params%kfromto` (`prep_cart_batch`, `simple_matcher_ptcl_batch.f90`); mixed
     bands occur only in SIMPLE's tester: decision 6's one band per batch loses nothing SIMPLE's production
     uses.
   - Rule `mirror` reads names only; a mirrored procedure's dummy list is never compared with SIMPLE's, and
     its only effect is the exemption from rule `arity`.
5. *Probes* (each correctness run untimed first; the timed sequence `keep/probes/timed.sh` alone on the
   machine, one-minute load 1.53 before and 1.51 after, `keep/p0_probes_timed.log`; times *measured*, medians
   of 9 (A) or 7 (C, E) after one warm evaluation):
   - **Probe A** (`keep/probes/probe_a.f90`): 500 entries, 6,144 pixels (6,136 of shells 2 to 62 and 8 of zero
     weight), 27 gathered complex64 reads a pixel from one 323**3 cube at seeded rotations times 2 and seeded
     shifts, 23 compensated per-thread partials, `simd_sum`, the fixed sum over the SIMD groups. It builds;
     largest error over the sum of the terms' moduli against a host double sum of the same terms from the same
     float32 inputs 7.4e-7 at every threadgroup and P (limit 1e-6; the P = 1 and P = 8 results differ by
     2.6e-9, so the error is the float32 per-pixel arithmetic, not the reduction); two evaluations and two
     invocations give equal bits (digest `45F403948A910802` at 256 both times).

     | Form | median ms | best ms | first evaluation ms |
     | --- | --- | --- | --- |
     | tree, threadgroup 128 | 1.906 | 1.377 | 95 |
     | tree, threadgroup 256 | 1.256 | 0.904 | 59 |
     | tree, threadgroup 512 | 1.178 | 0.867 | 94 |
     | block, PK 32, with the device fold | 1.947 | 1.280 | 91 |
     | block, PK 128, with the device fold | 1.946 | 1.459 | 92 |

     MLX peak 0.29 to 0.30 GB (the cube 0.27 GB). About 2.4 microseconds an entry, 0.4 ns a pixel-evaluation
     at threadgroup 256 (*derived*).
   - **Probe C** (`keep/probes/probe_ce.f90 take`): `mlx_take` of 27 x 6,144 x T positions from a bank of two
     323**3 cubes (0.54 GB), the positions resident: T = 16: 1.00 ms, peak 0.59 GB; T = 64: 3.04 ms (best
     1.40), 0.71 GB; T = 250: 4.85 ms, 1.20 GB; T = 500: 9.49 ms, 1.87 GB.
   - **Probe D** (`keep/probes/probe_d.f90`, the oracle modules built standalone at the test build's `-O3`):
     `oracle_dft_3d` of a 320**3 cube 33.4 s, maximum resident 1.32 GB; of 128**3 (the middle fixture's
     padded box) 0.82 s, 88 MB.
   - **Probe E** (`keep/probes/probe_ce.f90 fft`): `mlx_rfftn` of a 320**3 real cube times 1 / 160**3:
     1.68 ms, peak 0.79 GB; the expansion to 323**3 by decision 5's gathers (period M, the mate's conjugate):
     3.34 ms, peak 1.60 GB; both 4.76 ms, peak 2.13 GB. The expanded cube matches a direct double sum at four
     voxels (the origin, an interior one, and two at the extremes -161 and 161 of the logical range) within
     4.1e-7 of moduli up to 4.0.
6. *Fixed for the later phases:*
   - **The fused design is decision 10's tree** (one threadgroup per entry, compensated per-thread partials,
     `simd_sum`, a fixed sum over the SIMD groups): probe A met all three conditions (builds, exact within
     1e-6, repeatable), so no fallback is built. The threadgroup (128, 256, 512) is swept in Phase 4; at
     probe A's shape 256 and 512 are within 7 % and 128 is 1.5 times slower.
   - **The bench's accuracy suite runs at box 160**: one reference costs the oracle 33.4 s and 1.3 GB, about
     35 s with the oracle's embedding (*derived*), within a named suite's reach.

**Decisions taken under delegation.**

- The probes' seconds are of one 500-entry launch with its evaluation, not of a lockstep round; the block
  form's include its device fold to P = 1. Reason: decision 10 asks for the forms side by side at one shape.
- The fast gate's time is the Release CTest total of the gate run on the base (10.47 s); the gate's own
  wall time with the static gate is recorded beside it.

**What it means, in short (Phase 0).** The base builds clean and passes; every queue premise holds or has its new
number above. The tree reduction works at K5's real gather: exact to 7.4e-7, bit-repeatable, about 1.2 ms
for 500 evaluations. The bank and the expansion cost milliseconds and about 2 GB at peak. The oracle can
judge box 160 in about half a minute a reference.

### Phase 1, first session: stopped 2026-11-27 (the M5 Ultra, in the session; base `3745b11`); answered by ruling R1

**Stop (section 7, "a judged seed above twice the frozen number"):** `predict`'s measure (decision 14, K2's: a
pixel's error over the sum of |w f| of its 27 terms) varies five times between seeds on this fixture; frozen on
seed 1 (4.68e-6, the GPU, *measured*) it fails seed 2 (2.33e-5 on the GPU, 9.4e-6 on the CPU, *measured*). The
same holds for `CARTFT_N64_ERR`, whose folded number is `predict`'s (GPU: seed 1 1.61e-5, seed 2 5.00e-5).
**Neither is frozen** (`CARTFT_PRED_ERR = CARTFT_N64_ERR = 0`: seed 1 is held to its ceiling only, which it meets).
*Evidence* (a diagnostic print in a scratch build, removed): every pixel above 5e-6 lies on shells 7 and 8 (the
rim), where the 27 taps' |f| are about 1e-3 to 2e-3 of the reference's largest; the absolute errors are at most
8e-10, 5e-8 of max |f| (*measured*), the float32 transform's rounding. The toy's arithmetic is sound; the measure
divides a global rounding by local magnitudes, so its value is where the seed's spectrum is lowest at the rim.
*Ruling needed* (recommended first): (a) `predict`'s measure with the transform's rounding in its denominator,
|err| / (sum |w f| + eps32 max |f|), K2's measure unchanged where the spectrum is not small; (b) freeze
`CARTFT_PRED_ERR` and `CARTFT_N64_ERR` from the largest of seeds 1 to 3 (the seeds then judge nothing);
(c) a broadband fixture for `predict` alone (spikes, as K2's phantom).

**Files changed:** new `src/test/toys/cartft/` (`cartft.inf`, `mlxf_toy_cartft_calc.f90`,
`mlxf_toy_cartft_calc_mlx.f90`, `mlxf_toy_cartft_workspace.f90`, `mlxf_cartft_fixture.f90`,
`mlxf_toy_cartft_calc_tester.f90`), new `src/test/oracles/mlxf_oracle_pose_tester.f90`; `mlxf_test_defs.f90`
(`CARTFT_FORMS`, `OBJFUN_*`, the pixel quantum, the tile and partials, the tolerances and ceilings, the records
`cartft_pose_batch`, `cartft_pose_terms`, `cartft_eval_entries`, `cartft_fixture`), `mlxf_test_registry.f90`
(rows `oracle_pose`, `cartft_calc`, `cartft_calc_n64`; `NAMED_ONLY` 6), `toys.inf`, `oracles.inf`,
`scripts/toy_mirror.txt`, `scripts/toy_seam.txt`, `AI_notes/specification/code_base_map.md`, this plan.

**What is sound** (logs under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/`):

- Debug and Release from scratch with `MLXF_WERROR`, zero compiler warnings, the fast gate 13 of 13 in both
  (`p1_build_debug.log`, `p1_build_release.log`; Release CTest 10.53 s, `unit_kernels` 8.41 s); `check_tree`
  passes (rules `seam`, `mirror`, `arity`, `nanmax` included).
- Acceptance 1: `oracle_pose` 33 checks (the count and the 32 limits), 0.06 s (`p1_unit_kernels.log`).
- `cartft_calc` 156 checks, 0.25 s, on both devices: the normal terms of both objectives against the oracle,
  `shift_normal_terms`, `pose_normal_terms` bit-equal to the batch, the near tie (control 6's fixture: a
  coordinate 6e-7 above 4.5), the shell residual (1.5e-7 over the power times f0, *measured*), refusals and the
  release of every handle. `unit_kernels` 4,265 checks (4,076 plus 33 plus 156).
- Accumulation table (decision 8, acceptance 7; `p1_n64.log`, middle fixture seed 1, errors of objective /
  gradient / matrix, *measured*):

  | P | CPU euclid | CPU cc | GPU euclid | GPU cc |
  | --- | --- | --- | --- | --- |
  | 1 | 3.70e-7 / 4.06e-7 / 1.92e-6 | 9.66e-7 / 4.53e-7 / 1.81e-6 | 1.49e-7 / 3.63e-7 / 5.88e-7 | 1.35e-7 / 2.84e-7 / 6.43e-7 |
  | 8 | 1.78e-7 / 2.51e-7 / 4.90e-7 | 2.36e-7 / 2.06e-7 / 7.51e-7 | 1.32e-7 / 3.64e-7 / 5.82e-7 | 1.72e-7 / 2.86e-7 / 7.20e-7 |
  | 32 | 7.67e-8 / 2.50e-7 / 3.66e-7 | 1.26e-7 / 2.06e-7 / 5.31e-7 | 1.17e-7 / 3.65e-7 / 5.87e-7 | 1.46e-7 / 2.84e-7 / 6.58e-7 |
  | 128 | 7.98e-8 / 2.51e-7 / 3.67e-7 | 1.39e-7 / 2.06e-7 / 5.16e-7 | 1.24e-7 / 3.63e-7 / 5.76e-7 | 1.61e-7 / 2.83e-7 / 6.71e-7 |

  **`CARTFT_PARTIALS` = 32** (frozen): the smallest P within 1.5 times the best for every quantity on both
  devices. On the GPU P = 1 is within 1.5 times (MLX's GPU `sum` is a tree); on the CPU it is not (the matrix
  5.2 times the best: MLX's CPU `sum` is serial), so double partials buy something on the CPU only.
- Frozen at P = 32 from seed 1, both devices and objectives, the tie included (`p1_calib_P32.log`, *measured*):
  `CARTFT_OBJ_ERR` 2.371977086e-7, `CARTFT_GRAD_ERR` 1.264699382e-7, `CARTFT_MAT_ERR` 1.004261184e-6,
  `CARTFT_SCALE_ERR` 8.670418551e-7, all below the ceiling 1e-5; seeds 2 and 3 within twice each on both devices
  (`p1_judge_terms.log`, 156 of 156).
- Acceptance 3: the c = 0.02 and c = 40 particles' scales are 0.05 and 20 by the oracle and the toy; the
  correlation's fixtures reached the inside branch on seeds 1 and 2 (12 of 12) and the low branch twice on
  seed 3 (2 low, 10 inside).
- Repeatability of the graph form (GPU): two evaluations bit-equal in one process; digests equal over two
  invocations (euclid `F9FF55BAF6EC3F2A`, cc `C09C02AF7EA18FFD`).
- Middle fixture terms (without `predict`): within 1e-6 on both devices.

**Not done in the first session** (done after ruling R1, next entry): `CARTFT_PRED_ERR` and `CARTFT_N64_ERR` frozen and judged; controls 1, 2,
3, 4, 6 and 11 shown to fail.

**Decisions taken under delegation.**

- The fixture's blobs are 0.6 to 1.2 voxels wide, not 6 to 12 % of the box (the first draft). Reason: at the
  first width the spectrum falls by about 8 orders by the band's edge; the first run measured `predict` 2.67e-5
  (CPU) and 3.32e-5 (GPU) on seed 1 at rim pixels whose |f| were about 1e-4 of the largest, with absolute errors
  1e-10 (4e-9 of max |f|): the measure judged float32 representations of near-zeros, not the toy.
  The terms' errors were below 1.3e-6 at both widths.
- The shell residual (decision 21) is implemented with the optional dummy in this phase and tested, so that no
  dummy of a mirrored signature is left unset; the lockstep's once-per-particle use is Phase 2's.
- A slot whose band or objective differs from the batch's first valid slot is refused at the upload (marked
  invalid, with a message), and the evaluation of the other slots goes ahead.
- The per-slot staging is SIMPLE's full disk ((box + 1)**2 per slot), packed on the pixel table at the upload, so
  that `set_ptcl` writes only its slot and a team may fill a batch.
- `set_ptcl_cc` and `set_ptcl_euclid` are public bindings with mirrored ledger lines (SIMPLE's are private): rule
  `arity` exempts a mirrored procedure only through its own line.
- `CARTFT_PARTIALS` is frozen over both devices' tables (P = 32), the CPU's being the one that needs it.

**What it means, in short.** The calculator's graph form computes SIMPLE's objective, gradient, matrix and scale
to within about 1e-6 of the double oracle on both devices, and is repeatable. Only the prediction's per-pixel
measure stops the phase: at the rim, where the reference is a thousandth of its peak, the float32 transform's
rounding over that small magnitude varies five times between seeds. A ruling on the measure lets the phase finish
with its controls.

### Phase 1, resumed under ruling R1: done 2026-11-27, 16:08 to 16:30 (the M5 Ultra, in the session; base `3745b11`)

**Ruling applied:** R1 (`predict` judged by a local and a global measure), recorded under decision 14. The
first session's entry above stands for everything but its stop.
**Files changed in this session:** `src/test/framework/mlxf_test_defs.f90` (`CARTFT_PRED_GLOBAL_ERR`,
`CARTFT_N64_GLOBAL_ERR`, `CARTFT_PRED_CUT`, the four frozen numbers), `src/test/toys/cartft/mlxf_toy_cartft_calc_tester.f90`
(the two measures), this plan, `AI_notes/specification/code_base_map.md` (regenerated). The phase's whole file list is the first
session's.

**Exit items** (logs under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/`):

- *Acceptance 1:* `oracle_pose` 33 checks within their limits (`p1_unit_kernels.log`).
- *Acceptance 2* (the graph form, both devices, seeds 2 and 3 within twice the seed-1 numbers):
  `p1_r1_small.log` (calibration) and `p1_r1_judge_small.log` (judged; `cartft_calc` 184 checks in the full run), `p1_r1_n64.log` and `p1_r1_judge_n64.log` (`cartft_calc_n64` by name,
  88 checks, 19.9 to 22.2 s). The `predict` numbers, *measured* (the run's own; the controller's probe in R1 agrees
  to within 8 %):

  | measure | small CPU s1 / s2 / s3 | small GPU s1 / s2 / s3 | middle CPU s1 / s2 / s3 | middle GPU s1 / s2 / s3 |
  | --- | --- | --- | --- | --- |
  | local (>= 1 %) | 2.16e-6 / 3.14e-6 / 1.59e-6 | 4.68e-6 / 3.67e-6 / 1.87e-6 | 6.77e-6 / 8.81e-6 / 1.00e-5 | 8.80e-6 / 8.35e-6 / 1.06e-5 |
  | global | 3.95e-7 / 2.23e-7 / 3.18e-7 | 4.54e-7 / 3.44e-7 / 3.18e-7 | 6.40e-7 / 4.62e-7 / 4.71e-7 | 7.88e-7 / 6.03e-7 / 5.53e-7 |

  (The middle fixture's local number is the fold of all its measures, which `predict` sets.)
- **Frozen numbers** (seed 1, the larger device; all below their ceilings 1e-5 small, 1e-4 middle):
  `CARTFT_PRED_ERR` 4.681636174e-6, `CARTFT_PRED_GLOBAL_ERR` 4.540504890e-7, `CARTFT_N64_ERR` 8.797353025e-6,
  `CARTFT_N64_GLOBAL_ERR` 7.884616913e-7; and, from the first session, `CARTFT_OBJ_ERR` 2.371977086e-7,
  `CARTFT_GRAD_ERR` 1.264699382e-7, `CARTFT_MAT_ERR` 1.004261184e-6, `CARTFT_SCALE_ERR` 8.670418551e-7,
  `CARTFT_PARTIALS` 32. Every judged seed is within twice its number on both devices.
- *Acceptance 3:* as in the first session (the c = 0.02 and c = 40 scales 0.05 and 20; the correlation's branches:
  inside on seeds 1 and 2, two low on seed 3).
- *Acceptance 7:* the accumulation table, P = 32 frozen (first session).
- *Repeatability:* digests equal over three invocations (euclid `F9FF55BAF6EC3F2A`, cc `C09C02AF7EA18FFD`);
  two evaluations in a process bit-equal.
- **Controls** (each planted in a scratch copy `scratch/ctl_src`, Release, the suite run, the copy restored and
  shown equal to the tree; `keep/controls/plant.py`, `run_controls.sh`, `control_<n>.log`, `summary.txt`):

  | # | Planted | Failed (lines of the log) |
  | --- | --- | --- |
  | 1 | the slope weight of the first tap negated in the device gather | `cartft euclid/cc gradient` and `matrix` within twice their tolerance (6 each) |
  | 2 | the central pixel's multiplicity 2 | `cartft cc objective` (and the cc gradient, matrix, scale; 6 each) |
  | 3 | the clamp removed (`curvature_scale` returns the slope) | `the toy's scale is clamped ...` (12), `cartft euclid matrix` and `scale` (6 each) |
  | 4 | the reference envelope left out of `set_ref` | `cartft predict` and `predict global` (12 each), and on the middle fixture `n64 ... ` and `n64 ... predict global` (6 each, `control_4_n64.log`): each of R1's two measures has its planted violation |
  | 6 | the stencil's base forced one down where abs(t) > 0.49999 | `cartft tie objective`, `gradient`, `matrix` (above the ceiling and twice the tolerance); the unforced tie passes in every run |
  | 11 | `TOL_PRINTED` set to 1.07e-8, half the measured 2.14e-8 of `kb weights printed` | `oracle_pose self-check kb weights printed within its limit` |

- *Gates of every phase:* Debug and Release from scratch with `MLXF_WERROR`, zero compiler warnings, the fast gate
  13 of 13 in both (`p1_build_debug.log`: CTest 18.56 s; `p1_build_release.log`: 10.53 s, `unit_kernels` 8.33 s,
  `p1_ctest_fast_release.timing.txt`; load 2.0 to 2.4); `check_tree` passes; both formatters on every touched
  Fortran file. Counts: every existing area as Phase 0 found it; `unit_kernels` 4,293 = 4,076 + `oracle_pose` 33
  + `cartft_calc` 184; the new sub-suites cost 0.31 s in Release (decision 24's bound 3.0 s); `NAMED_ONLY` 6.

**Decisions taken under delegation (this session).**

- The global measure is taken per planted pose (the largest error over that pose's disk over the largest gather
  on that disk), and its largest over the particles reported: the ruling's "over the disk" read as each
  prediction's disk.
- Control 4 serves as the planted violation of both `predict` measures, as its log shows both failing on both
  fixtures; no second plant was built.
- Control 11's plant is the limit set to half the measured error (halving any limit of the self-check leaves it
  above its error, the margins being two orders or more).

**What it means, in short.** The calculator's graph form passes the oracle on both devices: its terms to about
1e-6 and its prediction to 5e-6 where the reference is not small and 5e-7 of the largest value everywhere, both
frozen and held on the judged seeds; every gate has a planted violation shown to fail. Phase 2 (the solve and the
lockstep) starts from here.

### Phase 2: STOPPED 2026-11-27, 16:35 to 17:30 (the M5 Ultra, in the session; base `3745b11`)

**Stop (section 7, "a seed-1 measurement above its ceiling", decision 15):** noise-free recovery on seed 1 misses
planted poses by up to 5.6e-2 rad and 0.83 pixel (Euclidean) and 0.16 rad and 1.87 pixels (correlation), against
the ceilings 1e-5 (*measured*, `scratch/keep/p2_try1.log`, both devices alike). Every transaction commits
(`CARTFT_ACCEPTED`). Two causes, each shown apart:

1. *SIMPLE's bounded solve, not the toy.* One or two particles a seed and objective (euclid seed 1 particle 4,
   seed 2 particle 5; cc seed 1 particle 7, seed 2 particle 5) end at another minimum. The resumable solve with
   SIMPLE's rules **fed the oracle's double-precision terms** and with the transaction's cumulative guard (10
   degrees and 5 pixels about the start) ends at the same wrong poses to every printed digit (euclid seed 1
   particle 4: 5.579e-2 rad both ways, 40 iterations, 19 bound hits; `scratch/keep/p2_diag_guard.log`). The same
   solve fed the oracle's terms without the guard, and the oracle's own solve, recover every particle to 5e-7 or
   better in 4 to 10 iterations. With the guard widened (trs 50, 170 degrees) the toy's Euclidean recovery is
   at most 4.3e-7 rad and 4.1e-7 pixel on all seeds and both devices (`scratch/keep/p2_widebounds.log`). The
   starts are 0.05 to 0.15 rad and 0.5 to 2 pixels from the planted pose as decision 13 says; the solve's path
   leaves the 10 degree basin about the start before it reaches the planted pose.
2. *The correlation's float32 floor.* Without the guard the correlation still ends 3e-6 to 1.4e-4 rad and up to
   1.9e-4 pixel short on the CPU and 3.2e-6 to 7.1e-5 rad, 3.5e-6 to 2.6e-5 pixel on the GPU (seed 1 GPU shift
   1.63e-5, already above 1e-5), where the double terms reach 1e-6 (`p2_widebounds.log`, `p2_diag_guard.log`).
   One minus a correlation near 1 cancels: its float32 error (about 1e-7, `CARTFT_OBJ_ERR`) is the objective a
   pose 1e-4 rad from the minimum still has, and the solve stops on the predicted or relative reduction there.
   The Euclidean objective has no cancellation at zero residual and reaches 1e-7.

**Ruling needed** (recommended first):

- (a) Noise-free recovery judged against the reference solve: the toy's resumable solve with SIMPLE's rules and
  bounds fed the **oracle's double-precision terms** from the same start (what SIMPLE's arithmetic would reach),
  with the planted pose reported and the particles whose reference solve misses it counted; or (a') starts drawn
  until the reference solve recovers the planted pose (within 1e-6), so that the planted pose stays the judge.
- (b) For the correlation, a noise-free ceiling at the noisy one (1e-3) or a measured floor frozen as the plan's
  numbers are; the Euclidean ceilings stay 1e-5.
- (c) Alternatively, recovery with the cumulative bounds set wide in this fixture only (SIMPLE's 10 degrees
  then tested by a fixture of its own).

**Files changed** (Phase 2): new `src/test/toys/cartft/mlxf_toy_lm_solver.f90`, `mlxf_toy_cartft_pose_opt.f90`,
`mlxf_toy_cartft_lm_quadratic.f90` (decision 23, added to the file table), `mlxf_toy_cartft_pose_opt_tester.f90`;
`mlxf_cartft_fixture.f90` (recovery and noisy fixtures; the band sums and the seed judge moved here from the
calculator's tester, which was added to Phase 2 in the file table), `mlxf_toy_cartft_calc_tester.f90`,
`src/test/framework/mlxf_test_defs.f90` (`LM_*` and `CARTFT_*` statuses, the requests, `lm_options`, `lm_outcome`,
the recovery tolerances and ceilings, `CARTFT_SOLVE_TOL`, the batch's shell residual), `mlxf_test_registry.f90`
(row `cartft_pose_opt`), `src/test/toys/mlxf_toy_seam_tester.f90` (`test_cartft`),
`test/offstate/mlxf_offstate_exec.f90`, `scripts/toy_mirror.txt`, `scripts/toy_seam.txt`, `cartft.inf`,
`AI_notes/specification/code_base_map.md`, this plan.

**What is sound** (logs under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/`):

- *Acceptance 4:* the solve alone, fed the oracle's terms on its fixture, takes the oracle's 4 accepted steps
  (euclid and cc) and ends within 5.8e-16 rad and 1.1e-16 pixel of its pose (`p2_try1.log`).
- *Noisy agreement:* every transaction commits; the toy ends within 6e-8 to 2.7e-7 (rad and pixel) of the
  oracle's solve on seeds 1 to 3, both objectives and devices (*measured*; the ceiling 1e-3). Not frozen: the
  recovery numbers are frozen together after the ruling.
- *Rotation only* (trs = 0): the rotation recovered to 5.7e-8 (CPU) and 7.8e-8 (GPU) rad; shifts bit for bit.
- *Independence:* bit for bit, a particle alone against its batch, and one thread against a team of four, both
  objectives and devices (the graph form measured so on seed 1).
- *Repeatability* (GPU): two runs in a process bit-equal; digest `FB6778B58707787D` printed for invocations.
- *Shell residual* (decision 21) at the committed poses against the oracle's model: 1.4e-8 and 3.0e-8 over the
  power times f0.
- *Seam and off-state (acceptance 8):* `seam` 138 checks (116 plus the Cartesian calculator's cycles and refusals);
  `scripts/check_toy_offstate.sh --exec` passes in Debug and Release (`p2_offstate.log`): the calculator refuses
  both backends, the optimizer evaluates nothing on a refused calculator, the resumable solve reaches a quadratic's
  minimum without MLX; `SEAM_PENDING` stays 0; both ledgers equal the code (`check_tree` passes).
- *Controls* (`keep/controls/run_controls2.sh`, `control_<n>.log`, `summary_p2.txt`): 5 (the active list loses
  an entry after the first solve ends) fails independence and the commits; 7 (`LM_INITIAL_DAMPING` 0.1) fails
  the solve alone (5 and 6 accepted steps against 4, and the final poses); 9 (one bit of every second batch's
  first rotation) fails the repeatability and both independence checks; 10 fails rule `seam` (an MLX import in
  the optimizer's host file), rule `mirror` (a ledger line removed) and `check_toy_offstate.sh` (the stub's
  message changed). Control 8 (the shift gradient's sign) waits for the recovery ruling it targets.
- *Builds:* Debug and Release from scratch with `MLXF_WERROR`, zero warnings (`p2_build_{debug,release}.log`);
  the fast gate 12 of 13: `unit_kernels` fails on the 8 recovery assertions alone (`p2_unit_kernels.log`: 4,419
  checks, 8 failed, all `recovery ... on seed 1 below its ceiling`).

**Decisions taken under delegation.**

- `lm_options`, `lm_outcome` and the `LM_*` and `CARTFT_*` statuses stand in `mlxf_test_defs.f90`, not in the
  solver (the plan's table): rule `defs` refuses a constant or behaviourless type that another module imports.
- The resumable form is `lm_begin` (a logical function: false for inconsistent options), `lm_advance` (with a
  request: none, the trial, or the current point after an accept that changed it) and `lm_answer`.
- The team's region calls `lm_advance` on the elements of a concrete array of problems; the dispatch to the
  problem's bindings happens inside it (a table look-up, nothing allocated). The skill's line against class
  dispatch in a region is read as against allocation and construction there; the report names it.
- The rounds' team is OpenMP's default (`omp_set_num_threads`, as SIMPLE's `nthr` sets it): `cartft_pose_opt%new`
  keeps SIMPLE's dummies and takes no `params`.
- `refine_pose` is a batch of one; the shell residual is computed once after the solves for every evaluated
  entry (a second launch of the calculator), and `passes` counts SIMPLE's (the seed and the trials).
- A quadratic `lm_problem` for the off-state program stands in a new host file `mlxf_toy_cartft_lm_quadratic.f90`
  under decision 23: a program cannot hold a type with bindings, and the off-state build compiles only the files
  the seam ledger names.

**What it means, in short.** The resumable solve is SIMPLE's (it reproduces the oracle's steps to 1e-16), the
lockstep is independent of batch and team, and the noisy fixture ends where the oracle does. Recovery from the
plan's starts fails for two reasons outside the toy's arithmetic: SIMPLE's own 10 degree guard about the start
sends a few starts to another minimum, and the correlation cannot resolve a pose closer than about 1e-4 rad in
float32. The maintainer's choice of what recovery is judged against lets the phase finish (control 8 and the
frozen numbers).

### Phase 2, resumed under ruling R2: STOPPED again 2026-11-27, 16:40 to 17:15 (the M5 Ultra; base `3745b11`)

**R2 applied** (recorded under decision 15): the recovery fixture selects its starts with the reference solve
(`select_starts` and `reference_solve` in `mlxf_cartft_fixture.f90`, which uses the optimizer's
`cartft_pose_problem`, made public with mirrored ledger lines so that one copy of SIMPLE's problem serves both);
SIMPLE's default policy and the testers' bounds moved to `mlxf_test_defs.f90` (`CARTFT_DEFAULT_*`, `CARTFT_TRS`,
`CARTFT_ROTATION_BOUND`); `CARTFT_CEIL_REC_CC`, `CARTFT_START_TOL`, `CARTFT_START_MAX_DRAWS`; the fixture record
counts the trapped draws.

**Stop (section 7, "a judged seed above twice the frozen number"):** with every test passing against its ceiling,
two of the four numbers to freeze fail their judged seeds (`scratch/keep/p2_r2_try1.log`, *measured*):

| number | seed 1 (the larger device) | judged seeds, largest | ratio |
| --- | --- | --- | --- |
| `CARTFT_REC_ROT` (Euclidean recovery, rad) | 1.527e-7 (GPU) | 4.502e-7 (GPU, seed 3) | 2.95 |
| `CARTFT_REC_SHIFT` (pixels) | 2.638e-7 (GPU) | 3.838e-7 (GPU, seed 3) | 1.46 |
| `CARTFT_NOISY_ROT` (rad, both objectives) | 1.102e-7 (CPU, cc) | 2.345e-7 (GPU, cc, seed 2) | 2.13 |
| `CARTFT_NOISY_SHIFT` (pixels) | 2.673e-7 (GPU, euclid) | 2.052e-7 (GPU, cc, seed 2) | 0.77 |

All four are float32 floors (about 1e-7, a hundred times below the ceilings 1e-5 and 1e-3) whose value over seeds
varies by up to three times, as the prediction's did before R1. None is frozen: the tree holds zero for each, so
seed 1 is held to its ceiling and every seed passes. *Ruling needed* (recommended first): (a) judge these four at
a factor of 4 rather than `POLAR_ROW_FACTOR` (the measured ratios are at most 2.95); (b) hold them, like the
correlation's recovery, to fixed ceilings only (1e-5 and 1e-3), the terms' frozen numbers doing the fine judging
of the float32 arithmetic; (c) freeze each from the largest of seeds 1 to 3.

**What R2 gave** (`p2_r2_try1.log`): the guard trapped one start a seed and objective on seeds 1 and 2 (their
reference solves ended 5.58e-2, 0.169 rad (euclid) and 0.158, 0.190 rad (cc) from the planted pose: 3.2 to 10.9
degrees), none on Euclidean seed 3, and one on cc seed 3 that ended 1.07e-6 rad away (just outside
`CARTFT_START_TOL`); identical on both devices (the selection runs in double on the host). Euclidean recovery is
then 8.6e-8 to 4.5e-7 rad and 1.1e-7 to 3.8e-7 pixel; the correlation's 3.2e-6 to 1.4e-4 rad and 3.5e-6 to 1.9e-4
pixel, within its fixed ceiling 1e-3 on every seed and device; every transaction commits.

**Control 8** (the shift gradient's sign, planted in both finalisers; `keep/controls/control_8.log`): fails the
Euclidean recovery against its ceiling (0.135 rad, 1.96 pixels on seed 1) and the correlation's against its fixed
ceiling 1e-3 on all three seeds (0.121 to 0.146 rad, 1.76 to 1.96 pixels), and the noisy agreement and the
commits: R2's condition holds.

**Gates** (`p2_build_{debug,release}.log`, `p2_unit_kernels.log`): Debug and Release from scratch with
`MLXF_WERROR`, zero warnings, the fast gate 13 of 13 (Release CTest 10.47 s, Debug 20.14 s); `check_tree` passes;
`unit_kernels` 4,605 checks (`cartft_pose_opt` 290, `seam` 138). Everything listed as sound in the first Phase 2
entry stands (solve alone, rotation only, independence, repeatability, shell residual, off-state, controls 5, 7,
9, 10).

**Decisions taken under delegation (this session).**

- `cartft_pose_problem` is public (SIMPLE keeps it private) so that the fixture's reference solve runs SIMPLE's
  rules through the one copy the toy has; its six names have mirrored ledger lines.
- The fixture's reference solve uses the toy's resumable engine fed the oracle's terms (host, double): R2's
  "the resumable solve with SIMPLE's rules".
- A start drawn at most `CARTFT_START_MAX_DRAWS` = 50 times; reaching the limit fails an assertion (never reached:
  at most two draws were needed).

### Phase 2, resumed under ruling R3: done 2026-11-27, 16:45 to 17:05 (the M5 Ultra, in the session; base `3745b11`)

**Ruling applied:** R3 (factor 4 for the four float32-floor pose numbers), recorded under decision 15; the two
earlier Phase 2 entries stand for everything but their stops.
**Files changed in this session:** `mlxf_test_defs.f90` (`CARTFT_POSE_FLOOR_FACTOR`, the four frozen numbers),
`mlxf_cartft_fixture.f90` (`cartft_judge` takes `[frozen, factor]`), both cartft testers (their calls),
`mlxf_test_registry.f90` (the row's reason for its 0.99 s), this plan, `AI_notes/specification/code_base_map.md` (regenerated). The
phase's whole file list is the first Phase 2 entry's plus R2's.

**Frozen numbers** (seed 1, the largest over both devices and objectives; `scratch/keep/p2_r2_try1.log`,
*measured*): `CARTFT_REC_ROT` 1.526873134e-7 rad, `CARTFT_REC_SHIFT` 2.637782925e-7 pixel, `CARTFT_NOISY_ROT`
1.102257080e-7 rad, `CARTFT_NOISY_SHIFT` 2.673065556e-7 pixel; judged at 4 times on seeds 2 and 3 (largest
ratios 2.95, 1.46, 2.13, 0.77). The correlation's noise-free recovery: fixed ceiling 1e-3 (R2), met on every seed
and device (largest 2.5e-4 rad, GPU seed 3).

**Exit items** (logs under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/`):

- *Acceptance 4:* the solve alone equals the oracle's steps (4 of 4, final poses within 5.8e-16), first entry.
- *Acceptance 5:* recovery (Euclidean within 4 times the frozen numbers, the correlation within 1e-3, every
  transaction committed), noisy agreement within 4 times on seeds 2 and 3, both devices; independence bit for bit
  (batch and team); `p2_r3_cartft_pose_opt.log` (328 checks).
- *Acceptance 6:* repeatability: two runs in a process bit-equal; digest `28A84B84D44AE05B` equal over two
  invocations (`p2_r2_try1.log`, `p2_r3_cartft_pose_opt.log`).
- *Acceptance 8:* host files import no MLX name (rule `seam`); the off-state build compiles the new host and glue
  files and its program's new checks pass (`p2_offstate.log`, `scripts/check_toy_offstate.sh --exec`);
  `SEAM_PENDING` 0; both ledgers equal the code (`check_tree` passes).
- *Controls* 5, 7, 8, 9, 10 shown to fail and removed (`keep/controls/summary_p2.txt`, `control_<n>.log`); control
  8 again under the frozen numbers: every recovery and noisy gate fails at 4 times, the correlation's at 1e-3.
- *Gates of every phase:* Debug and Release from scratch with `MLXF_WERROR`, zero warnings, the fast gate 13 of 13
  (`p2_build_debug.log` CTest 20.27 s, `p2_build_release.log` 10.48 s, `unit_kernels` 9.27 s; the registry's
  comment line added afterwards, built incrementally); `check_tree` passes; both formatters on every touched file.
  Counts: every area as Phase 0 found it; `unit_kernels` 4,643 = 4,076 + `oracle_pose` 33 + `cartft_calc` 184 +
  `cartft_pose_opt` 328 + `seam`'s 22 new checks (138); the new sub-suites cost 1.35 s in Release (decision 24's
  bound 3.0 s).

**Decision taken under delegation (this session).** `cartft_judge`'s third dummy is the pair [frozen, factor], so
that the factor is named at each call and the routine keeps five dummies.

**What it means, in short.** The resumable solve and the lockstep finish Phase 2: SIMPLE's transaction runs on
the device's terms batch by batch, recovers planted poses to float32's floor (the correlation to 1e-4, as its
cancellation allows), agrees with the oracle's solve on noisy particles to 2e-7, and depends on neither its batch
nor its team. The note for SIMPLE: on this fixture its 10 degree guard trapped one start in eight on seeds 1 and
2, 3 to 11 degrees from the truth.

### Phase 3: done 2026-11-27, 17:10 to 18:05 (the M5 Ultra, in the session; base `3745b11`)

**Files changed:** new `src/test/bench/mlxf_bench_cartft.f90`; `src/test/bench/bench.inf`;
`src/test/framework/mlxf_test_registry.f90` (`BENCHES` 8, `run_bench` case `cartft`); `mlxf_test_defs.f90`
(`cartft_term_errors`; `CARTFT_TILE_DEFAULT` 32 from the sweep; `CARTFT_BENCH_ERR`, `CARTFT_BENCH_GLOBAL_ERR`; the
bench's pool, noise, starts, batches, budget and sweep grid); `mlxf_cartft_fixture.f90` (the bench's accuracy
fixture; the oracle measures and `cartft_batch_of` moved here from the calculator's tester, which was added to Phase
3 in the file table, as were the calculator's three files and the mirror ledger); `mlxf_toy_cartft_calc.f90`,
`_calc_mlx.f90`, `_workspace.f90` (`eval_seconds`: the upload, evaluation and copy clocks); `scripts/toy_mirror.txt`;
`AI_notes/specification/code_base_map.md`; this plan.

**Exit items** (logs under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/`):

- *The bench:* `mlxf_test_exec test=bench_cartft suite=<time|sweep|stages|accuracy>`; the table `bench_cartft.tsv`
  in the launcher's layout (column 20 evaluations per second, 21 evaluations, 26 and 27 MLX peak and cache, 30 the
  median pass), the go file, the digest after the last pass with its seconds. A key a suite does not read stops it
  (`suite=time tg=64`: "does not read tg=64", error stop 2). `form` reads `graph` only until Phase 4.
- *The sweep* (`p3/sweep.log`, one process, 30 threads, one batch of 1,500 Euclidean particles, median of 5 passes
  after one, *measured*; load 1.34 before, 1.38 after):

  | tile | 16 | 32 | 64 | 128 | 256 | 512 | 1,500 |
  | --- | --- | --- | --- | --- | --- | --- | --- |
  | median s | 0.588 | **0.553** | 1.530 | 1.848 | 2.358 | 2.516 | over the budget (1.19e10 B derived), not run |

  partials at tile 32: P = 1 0.553, 8 0.557, 32 0.553, 128 0.563 s: no measurable cost, so P stays 32 (the
  accuracy table's). **Frozen: `CARTFT_TILE_DEFAULT` = 32** (the calculator's suites give the same digests at 32
  as at 64, `p3_tile32_*.log`). **`nbatch` = 20 kept:** a pass at one process lasts 11.0 to 11.2 s, within 2 to 60 s.
- *Stages* (`p3/stages.log`, one pass of 20 batches, load 2.29 / 2.04): 11.75 s = staging 0.066, upload 0.034,
  evaluation 11.25 (96 %), copy 0.009, host solve and the rest 0.39 s; `set_ref` of both halves 0.072 s, outside.
- *Accuracy at box 160* (`p3/accuracy_seed1.log`, `p3/accuracy_seeds23.log`; probe D's size): **frozen on seed 1,
  the larger device (GPU): `CARTFT_BENCH_ERR` 2.378467586e-5** (the prediction's local measure, which sets the fold;
  terms 1.4e-7 to 3.5e-6), **`CARTFT_BENCH_GLOBAL_ERR` 1.777179487e-6**, both below the ceiling 1e-4; seeds 2 and 3
  within twice on both devices (largest 2.889e-5 and 1.732e-6). The local prediction error is K2's 1.45e-5 at the
  same coordinates near 124, as decision 14 expected.
- *The canonical driver at 1, 3 and 6 processes* (`scripts/run_parts.sh`, `RUN_PARTS_BENCH=bench_cartft`,
  `RUN_PARTS_SUITE=time`, `RUN_PARTS_UNIT=evals`, `RUN_PARTS_LOAD=4`, `passes=5`; series
  `p3/parts_graph/run_parts.tsv`, per split `p3/parts_graph/p<n>_<a|b>/summary.txt`; Euclidean, 20 batches of 50
  nthr particles per part, *measured*):

  | split | total evaluations/s (a / b) | per process | go to last exit s (a / b) | footprint per process B | MLX peak B | load before |
  | --- | --- | --- | --- | --- | --- | --- |
  | 1 x 30 | 10,047 / 9,975 | the same | 67.4 / 67.3 | 6.94e9 | 1.71e9 | 2.05 / 3.53 |
  | 3 x 10 | 12,050 / 11,925 | 3,953 to 4,057 | 56.9 / 58.1 | 7.32e9 | 1.64e9 | 2.95 / 2.83 |
  | 6 x 5 | 11,152 / 10,533 | 1,699 to 1,881 | 64.4 / 71.6 | 7.12e9 (summed 4.27e10) | 1.60e9 | 3.30 / 2.59 |

  In SIMPLE's units at one process: 2,716 transactions per second, 3.70 passes per solve, 8.1 ns per
  pixel-evaluation (6,136 pixels a pass); every transaction committed (the 95 % rule holds at the noise of 10
  times the model's power, which stays); the work a fixed launch would waste 38 % (1 x 30), 31 % (3 x 10), 29 %
  (6 x 5). Digests equal over the two invocations of each split (`9A2BF81A6F89024E`, `4B42652FCEF5C727`,
  `2BE6AE55DE30B9F9`). **Roadmap decision 12:** neither condition holds: the total rate at 3 and 6 processes is
  1.19 to 1.20 and 1.06 to 1.11 times one process's (not below 0.8), and the summed footprint at 6, 4.27e10 B, is
  below 5.15e10 B.
- *Gates of every phase:* Debug and Release from scratch with `MLXF_WERROR`, zero warnings, the fast gate 13 of 13
  (`p3_build_debug.log` 20.39 s, `p3_build_release.log` 11.59 s, `unit_kernels` 9.64 s); `check_tree` passes;
  `check_toy_offstate.sh --exec` passes (`p3_offstate.log`); `unit_kernels` 4,643 checks, every count as Phase 2
  left it.

**Decisions taken under delegation.**

- The bench's accuracy suite judges two numbers, as R1 has the middle fixture: the prediction's local measure
  folded with the terms' measures, and its global measure (`CARTFT_BENCH_GLOBAL_ERR`). No planted violation of
  its own: it runs the measures the calculator's tests run, whose controls (1 and 4) fail them.
- The sweep refuses a tile whose derived bytes are above `CARTFT_BUDGET_B` and goes on with the others (decision
  19 refuses a tile); the tile of 1,500 was not run.
- The particles' observations are the prediction times the CTF's modulus (phase-flipped, as SIMPLE's
  observations are) plus Hermitian noise; `sigma2` is 1 on every shell (whitening does not change the work).
- The bench's case (calculator, optimizer, particles) is one record, so that its procedures keep five dummies; the
  three bench numbers that came before that refactor were re-checked by a smoke run (5,548 passes for a batch, as
  before).
- The IEEE overflow flag note printed at exit (also printed by the Phase 1 and 2 test runs) is recorded, not
  chased: no result depends on it and every check passes.

**What it means, in short.** The graph form refines 30,000 particles' poses in 11 s at one process (10,000
evaluations a second, 8 ns a pixel-evaluation); the GPU's evaluation is 96 % of a pass and the host's lockstep
3 %. Three processes gain 20 % in total and six 6 to 11 %, so sharing the GPU among parts neither helps much
nor triggers decision 12. Phase 4 measures whether the fused kernel cuts the 96 %.

### Phase 4: STOPPED 2026-11-27, 18:10 to 18:50 (the M5 Ultra, in the session; base `3745b11`)

**Stop (section 7, "a judged seed above twice the frozen number"):** the fused form, judged with the graph form's
frozen numbers as decision 14 says, fails two gates on the small fixture, GPU, seed 3, Euclidean
(`scratch/keep/p4_try2.log`, *measured*): the matrix 2.063e-6 against 2 x `CARTFT_MAT_ERR` = 2.009e-6 (2.05
times), the scale 1.787e-6 against 2 x `CARTFT_SCALE_ERR` = 1.734e-6 (2.06 times). Every other fused gate passes
(below). The graph form on the same run gives 1.329e-6 and 1.044e-6 (1.32 and 1.20 times). Not a float32-floor
case for the standing delegation: 2.06e-6 is 4.9 times under its ceiling 1e-5, not ten.
*What it is not:* the accumulation (with one partial per SIMD group added in double on the host, P = 8, the same
seed gives 2.163e-6 and 1.817e-6, `p4_fused_P8_info.log`, a scratch build); the phase's trigonometry (MLX's
`cos` and `sin` are `metal::precise::` and so is the kernel's now, with identical digests: MLX compiles custom
kernels in its safe math mode). It is the fused kernel's per-pixel float32 arithmetic (one compiled loop, which may
contract products into fused multiply-adds) against the graph's separate MLX element-wise operations: both are
float32 roundings of the same formulas, and on this one fixture the fused one rounds about 1.6 times further.
*Ruling needed* (recommended first): (a) judge the fused form's terms at a factor of 4 of the graph form's frozen
numbers (R3's factor; the measured ratio is 2.06); (b) freeze the fused form's own numbers on seed 1 (its seed 1
matrix is 6.09e-7, so seed 3 would be 3.4 times it: this needs (a) as well); (c) hold the fused form's terms to
the ceilings only, its recovery, noisy and middle gates (which pass at the graph's numbers) doing the judging.

**Done** (logs under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/`):

- *Decision 20's ceiling* (step 1, `p4/ceiling.log`, a scratch copy that records every evaluation's partials in
  one pass and replays them in the timed ones; one process, 30 threads, Euclidean, load 3.18 before, 2.73 after):
  graph median pass 11.231 / 11.196 s, the same pass with stored partials 0.481 / 0.470 s: **ceiling 23.3 and
  23.8**, above 1.30, so the fused form gets its phase. Both give the digest `9A2BF81A6F89024E` (the same path).
- *The fused form* (step 2): `mlxf_toy_cartft_workspace_fused.f90` (device): the kernel (probe A's tree with the
  graph form's per-pixel arithmetic and order of sums: one threadgroup per entry, compensated per-thread partials,
  `simd_sum`, a fixed sum of the SIMD groups, P = 1 or one per SIMD group), its spec (`cartft_fused_spec`) and its
  launch (`cartft_fused_evaluate`); the workspace's `set_form`, `set_kernel`, `get_kernels`, a cache of up to 64
  kernel objects keyed by launch shape (the active count rounded up to the entry quantum), the refusal off the GPU;
  the calculator's `set_eval_form`, `set_eval_kernel`, `eval_kernels`; the launch record `cartft_fused_launch` and
  the defaults `CARTFT_FUSED_TG` 256, `CARTFT_FUSED_QUANTUM` 32, `CARTFT_FUSED_COMPENSATED`, the sweep's grids, in
  `mlxf_test_defs.f90`; ledger lines (the fused module `device`). The shell residual's launch stays the graph's.
- *Accumulation table of the fused form* (step 4, `p4_n64_table.log`, middle fixture, GPU, seed 1; objective /
  gradient / matrix, *measured*): euclid P = 1 1.234e-7 / 3.509e-7 / 5.244e-7, P = 8 1.317e-7 / 3.510e-7 /
  4.565e-7; cc P = 1 1.512e-7 / 2.725e-7 / 5.584e-7, P = 8 1.707e-7 / 2.725e-7 / 4.864e-7. **`CARTFT_PARTIALS_FUSED`
  = 1** (the smallest P within 1.5 times the best on every quantity): the tree's float32 total, as decision 8
  expected.
- *Decisions 14, 15, 17 on the fused form* (step 3), with the graph's frozen numbers: the middle fixture's two
  numbers on seeds 1 to 3 pass (`p4_n64_table.log`, 80 checks); recovery (Euclidean within 4 times, the correlation
  within 1e-3), noisy agreement within 4 times, independence bit for bit (batch and team) and repeatability pass
  (`p4_pose_fused.log`, 303 checks; digest `EB9846275C868CDE`); the small fixture's terms pass on seeds 1 and 2 and
  on the correlation's seed 3, and fail as above on the Euclidean seed 3; repeatability of the terms in a process
  (digests `45D7719B1461B263`, `C473209BD28F7F37`); the fused form refused on the CPU device with a message.

**Not done** (waiting for the ruling): controls 1, 5 and 9 on the fused form; the bench's fused keys and step 5's
sweep (threadgroup, entry quantum, plain partials); the canonical configuration. The tree builds and `check_tree`
passes; the fast gate's `unit_kernels` fails on the two assertions above.

**Decisions taken under delegation.**

- The ceiling's null form records and replays the evaluations' partials (in a scratch copy, never in the tree),
  so that the null pass takes the graph pass's path exactly (equal digests).
- The fused kernel and its graph twin stand in two device modules of the same folder (the plan's file table); the
  fused module's header names the graph form's tile it reproduces (the standing ruling's "kept together").
- The fused form evaluates every active entry in one launch (the graph's tile does not apply); its kernel objects
  are cached per launch shape and released by `set_eval_kernel` and `kill`.

### Phase 4, resumed under ruling R4: done 2026-11-27, 17:41 to 18:05 (the M5 Ultra, in the session; base `3745b11`)

**Ruling applied:** R4 (the fused form's terms at `CARTFT_POSE_FLOOR_FACTOR` = 4 times the graph's frozen numbers),
recorded under decision 14; the first Phase 4 entry stands for everything but its stop. The worst measured ratio,
2.06 (GPU, seed 3, Euclidean matrix and scale), and its cause (the per-pixel float32 rounding of one compiled loop
against MLX's separate element-wise operations) go to the report.
**Files changed in this session:** `mlxf_toy_cartft_calc_tester.f90` (the factor of the fused terms),
`mlxf_toy_cartft_pose_opt_tester.f90` and the bench (the fused form's runs and keys), `mlxf_test_defs.f90`
(`CARTFT_FUSED_TG` 512), `src/test/toys/mlxf_toy_seam_tester.f90` (the fused kernel objects released by `kill`),
`cartft.inf`, `AI_notes/specification/code_base_map.md`, this plan. The phase's whole file list: the first Phase 4 entry's plus these.

**Exit items** (logs under `/Users/hael/agent_runs/mlxf_kernel_k5/scratch/keep/`):

- *Acceptance 2, 5, 6 on the fused form* (GPU; `p4_tg512_cartft_calc.log` 269 checks, `p4_tg512_cartft_pose_opt.log`
  459, `p4_tg512_cartft_calc_n64.log` 124, all passing at the canonical launch): the terms within 4 times the graph's
  frozen numbers on seeds 1 to 3 (R4), the prediction unchanged (the graph's), the middle fixture's numbers within
  twice; recovery, noisy agreement within 4 times (R3), the correlation's recovery within 1e-3 (R2); independence bit
  for bit (batch and team); repeatability: two evaluations and two runs of the lockstep bit-equal in a process, and
  digests equal over invocations (terms `45D7719B1461B263` / `C473209BD28F7F37`, lockstep `EB9846275C868CDE`, in
  `p4_r4_*.log` and `p4_tg512_*.log`). The fused form is refused off the GPU with a message.
- *Controls on the fused form* (`keep/controls/control_1f.log`, `control_5.log`, `control_9.log`, `summary_p2.txt`):
  1 (the first tap's slope negated in the fused kernel) fails the fused gradient and matrix at 4 times on every seed
  and the tie's; 5 (the active list loses an entry) fails the fused recovery, noisy and independence gates; 9 (one
  bit of every second batch's first rotation) fails the fused repeatability and both independence checks.
- *The accumulation table of the fused form* (first entry, at 256 threads): `CARTFT_PARTIALS_FUSED` = 1; at the
  canonical 512 threads (P = 1 against one partial per SIMD group, P = 16) P = 1 stays within 1.5 times the best on
  every quantity (largest ratio 1.43, the correlation's objective; `p4_tg512_cartft_calc_n64.log`).
- *The sweep* (`p4/sweep_fused.log`, one process, 30 threads, one batch of 1,500 Euclidean particles, median of 5
  passes after one, load 2.12 / 2.02, *measured*): median s by threadgroup (rows) and entry quantum (32 / 64 / 128):
  128: 0.0960 / 0.0944 / 0.0951; 256: 0.0938 / 0.0943 / 0.0938; 512: **0.0914** / 0.0916 / 0.0919. Every
  configuration is within 5 % of the fastest. The plain-partial variant on the canonical driver (`p4/plain.log`,
  interleaved, two each, load 1.78 / 1.74): compensated median pass 1.584 / 1.596 s, plain 1.601 / 1.601 s, not
  5 % faster, so the compensated partials stay (decision 8).
- **The fused form's canonical configuration** (frozen before any verdict run): threadgroup 512
  (`CARTFT_FUSED_TG`), entry quantum 32 (`CARTFT_FUSED_QUANTUM`), compensated per-thread partials, P = 1; the graph
  form's canonical configuration stays tile 32, P = 32 (Phase 3). At it the canonical driver's pass is 1.58 to
  1.60 s at one process against the graph's 11.2 s (seven times; both *measured*, the verdict is Phase 5's), with
  4 kernel objects built for a batch of 1,500 (0.16 s of first evaluations, `p4/plain*/bench_cartft.tsv`).
- *Gates of every phase:* Debug and Release from scratch with `MLXF_WERROR`, zero warnings, the fast gate 13 of 13
  (`p4_build_debug.log` 20.83 s, `p4_build_release.log` 10.51 s, `unit_kernels` 10.03 s); `check_tree` passes;
  `check_toy_offstate.sh --exec` passes (`p4_offstate.log`); `unit_kernels` 4,861 checks (`cartft_calc` 269,
  `cartft_pose_opt` 459, `seam` 140); the new sub-suites cost 1.50 s in Release (bound 3.0 s).

**Decisions taken under delegation (this session).**

- The canonical threadgroup is the sweep's fastest median (512) although every configuration lies within 5 %:
  decision 10 freezes the sweep's best and names no tie rule.
- The bench's fused keys are `tg`, `quantum` and `plain` (1 for plain partials); its row gains five columns after
  the launcher's (threadgroup, quantum, compensation, kernel objects built, their first evaluations' seconds).

**What it means, in short.** The fused kernel passes every gate the graph form passes (its terms at the factor R4
allows), is repeatable, and refines the canonical batch seven times faster than the graph form at one process; the
launch is insensitive to its shape. Phase 5 times the verdict.

### Phase 5: done 2026-11-27, 18:10 to 18:30 (the M5 Ultra, in the session; base `3745b11`)

**Files changed:** this plan only (the verdict needs no code change: kept, the default stays `graph`).

**The verdict** (decision 20; `scripts/run_parts.sh` with `RUN_PARTS_BENCH=bench_cartft`, `RUN_PARTS_SUITE=time`,
`RUN_PARTS_UNIT=evals`, `RUN_PARTS_LOAD=4`, `passes=5`; one series `scratch/keep/p5/series/run_parts.tsv`, the
script `p5/verdict.sh`, the ratios by `p5/analyse.py` in `p5/verdict_ratios.txt`; each form at its canonical
configuration frozen in Phases 3 and 4 (graph: tile 32, P 32; fused: threadgroup 512, quantum 32, compensated,
P 1); Euclidean; load before every run 1.70 to 3.99, *measured*):

- *One process, 30 threads, five interleaved pairs (graph, then fused), two invocations:* the graph's median pass
  over the fused one's, per pair: invocation a 6.433, 6.527, 6.568, 6.711, 6.486; invocation b 6.553, 6.507, 6.527,
  6.549, 6.473; **the median of five 6.527 and 6.527** (graph 11.01 to 11.24 s, fused 1.66 to 1.75 s).
- *Three processes, 10 threads each, two invocations (go to last exit):* graph 55.635 / 56.235 s, fused 6.346 /
  6.217 s: **8.767 and 9.045**; total evaluations per second graph 12,356 / 12,345, fused 114,552 / 109,665.
- *Six processes, 5 threads each (reported):* go to last exit graph 58.835 / 56.537 s, fused 5.547 / 5.496 s:
  10.607 and 10.287; total evaluations per second graph 12,461 / 12,478, fused 135,723 / 129,500.
- *Footprints and peaks* (largest process): graph 6.94e9 / 7.32e9 / 7.12e9 B at 1 / 3 / 6 processes, MLX peak
  1.71e9 / 1.64e9 / 1.60e9 B; fused 5.12e9 / 4.55e9 / 4.46e9 B, MLX peak 1.39e9 / 1.31 to 1.36e9 / 1.29e9 B. The
  fused form's rate in SIMPLE's units at one process: about 18,800 transactions per second, 3.70 passes per solve,
  about 1.2 ns per pixel-evaluation (`p5/series/p1_fused_*/part_1/stdout.log`).
- *Repeatability under the launcher:* every run's digest equals its form's and split's (graph 1 x 30
  `9A2BF81A6F89024E`, 3 x 10 `4B42652FCEF5C727`, 6 x 5 `2BE6AE55DE30B9F9`; fused 1 x 30 `7BCC1DAE881E81F4`, 3 x 10
  `D3A529A3A8A223FE`, 6 x 5 `F89301793D4933B5`).
- **The rule:** the graph form's time is at least 1.30 times the fused form's in both invocations at one process
  (6.527, 6.527) and at three (8.767, 9.045), at equal work, with the fused form inside the accuracy, recovery and
  repeatability gates (Phase 4): **the fused form is kept**, selectable by `set_eval_form`, the graph form the
  default (decision 20; the default is the maintainer's to change, section 6).
- **Roadmap decision 12** for the fused form: the total rate at 3 and 6 processes is 1.59 to 1.66 and 1.88 to 1.96
  times one process's (not below 0.8); the summed footprint at 6 is at most 2.68e10 B (below 5.15e10 B): neither
  condition holds, as for the graph form.

**Gates of every phase:** the tree holds exactly the verdict (the fused module and its ledger lines kept;
`check_tree` passes: both ledgers equal the code); Debug and Release from scratch with `MLXF_WERROR`, zero warnings,
the fast gate 13 of 13 (`p5_build_debug.log` 21.13 s, `p5_build_release.log` 10.56 s).

**Decisions taken under delegation.** The one-process pairs ran through the launcher as well (one series table, the
same timer and quiet check as the splits); six processes ran twice like three, though only reported.

**What it means, in short.** The fused kernel refines a part's share of a pass 6.5 times faster than the graph form
at one process and 9 times at three, where the graph form's GPU evaluation saturates and the fused one's does not;
it is kept beside the graph form, which stays the default and the reference.

### Phase 6: done 2026-11-27 (the M5 Ultra, in the session; base `3745b11`)

**Files changed:** the families note (B2's sums 23 and 27, B2 as built, the flop count 520 per pixel confirmed, the
open decisions closed, K5's row), the roadmap (rank 2: K5 delivered), the notes' README (K5 delivered), the toy
policy (`cartft_calc` without a host route, `cartft_pose_opt` its driver), the test policy (the sub-suites
`oracle_pose`, `cartft_calc`, `cartft_pose_opt`, the named-only `cartft_calc_n64`, `bench_cartft`), the history
(2026-11-27: K5 delivered, rulings R1 to R4, the negative results), the report
`completed/mlxf_kernel_k5_report.md`; this plan moved to `completed/`. The `.inf` files and `AI_notes/specification/code_base_map.md`
already held what was kept (Phase 5 changed no Fortran file).

**Exit, every gate of section 5** (logs in `scratch/keep/p6/`):

- `scripts/check_embed.sh`: exit 0 (`check_embed.log`).
- `scripts/check_install.sh <release tree> --require-gpu`: exit 0, consumer on CPU and GPU (`check_install.log`).
- `scripts/check_toy_offstate.sh --exec`: exit 0, Debug and Release without the library, 135 table lines equal
  byte for byte (`check_toy_offstate.log`).
- `scripts/release_gate.sh --allow-dirty`: exit 0, "RELEASE GATE PASSED: 3745b11-dirty", Debug fast gate 13 of 13
  (23.49 s) and Release fast gate 13 of 13 (10.50 s), 98 s, no side effects (`release_gate.log`).
- `scripts/check_tree.sh` after the last document edit: passed.

**Decisions taken under delegation.** No entry in the binding contract's "Measured by the toys": the run measured
no wrapper fact (the custom kernel's math mode was inferred from equal digests, not asserted by a test). No Apple
question: the run met no MLX or mlx-c question. Section 5's "Release fast gate 10 of 10" read as 13 of 13, the
count at this base.
