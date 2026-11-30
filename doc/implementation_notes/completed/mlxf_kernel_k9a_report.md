# K9, Part A: the polar continuous solve's oracle and host route (run `mlxf_kernel_k9a`)

Report of the run that carried out Part A of [the plan](../planned/mlxf_kernel_k9.md), Phases 0 to 5, on the M5
Ultra, 2026-11-30, from base `332c642`. The plan's Progress section holds the detail of every phase; this report is
what the hold reads. Nothing is committed: each phase's change is in
`~/agent_runs/mlxf_kernel_k9a/review/phase_N.diff`, and the logs are under
`~/agent_runs/mlxf_kernel_k9a/scratch/keep/`.

## What changed, phase by phase

- **Phase 0, the base** (`phase_0.diff`; Progress only).
  - Debug and Release built clean, with the fast gate 13 of 13, the counts of every area and sub-suite, and the
    identity set twice (equal, 370 lines).
  - Section 2's findings were re-read at SIMPLE `211c6a24d`. Findings 6 and 8 were corrected: L-BFGS-B's
    thread-second saving is 11 to 25 %, and the joint mode under `lm` always loosens `factr` to
    max(factr0, 1e-5 / eps).
  - The pin stays: after it, SIMPLE changed no mirrored procedure.
- **Phase 1, the oracle and the bounded problem** (`phase_1.diff`).
  - `mlxf_oracle_polar_cont` builds the frame and its Jacobian by series and cuts sections from the pose oracle's
    gather. The grid objectives are direct sums held to `pair_dist`, and the fractional rotation is the direct
    Fourier interpolation. It carries SIMPLE's three matrices by direct sums, the in-frame objective of decision 8,
    and a bounded solve following `lm_solve` and `spec_problem`. Its 20 self-checks pass.
  - The bounded problem (`bounded_problem`, `bounded_lm_options`) drives the resumable engine. Fed the oracle's
    terms, it ends at the oracle's solve bit for bit (ceiling 1e-10).
- **Phase 2, the cut on the host** (`phase_2.diff`).
  - `cartft_calc%gather_ref` and `get_box`.
  - `polarft_cont_calc` (SIMPLE's `new`, `kill`, `set_view_ref`, `get_counts`, `view_frame`; one section cache a
    thread, cut again only when a tilt changes).
  - Sections and tilt derivatives are within 6e-7 of the oracle (ceiling 1e-5). Three planted violations were caught.
- **Phase 3, the evaluators on the host** (`phase_3.diff`).
  - SIMPLE's six evaluators in the submodule `mlxf_toy_polarft_grad`, on FFTW in single precision, with the resident
    rings an opt-in (`new_grad_work`), and `polarft_cont_calc%eval`.
  - The three evaluations are within 3.2e-7 of the oracle (ceiling 1e-5); a team of four gives one thread's bits.
    Four planted violations were caught.
- **Phase 4, the optimizer on the host** (`phase_4.diff`; two stops, rulings R1 and R2).
  - `pftc_shsrch_grad` (`new_fixed`, `new_joint`, `new_joint_view`, the prior, the transaction, `minimize`,
    `minimize_joint`, the host batch entries).
  - The transaction's branches are exact, and every solve is repeatable alone, in a batch of 64, on teams of one and
    four, and over invocations.
  - The seam and off-state checks pass. The middle fixture is a named-only sub-suite, and six planted violations
    were caught.
- **Phase 5, the host's times and the hold** (`phase_5.diff`).
  - `bench_polar_solve` (suites `time` and `stages`) and the bench fixture.
  - The timings (below); the families note, the modes note's decision 7 and the two policies.
  - Every gate of section 5, the four scripts included.

## Rulings applied

- **R1** (on Phase 4's first stop). Recovery is judged against the oracle's reference solve of the same objective
  from the planted pose (factr 10, pgtol 0), not against the planted pose. The reason is that SIMPLE's objective,
  interpolated over the rotation, has no minimum at a pose planted a quarter cell off the grid.
- **R2** (on the second stop). Recovery is judged on every seed against the ceilings alone, and the objective at a
  solution must be within 1e-6 of the oracle's minimum. The four-times judgement against seed 1 is dropped for
  recovery: seed 1's sharp minima understated the spread a single-precision objective leaves on flat ones.
- Both are recorded in decision 12 and acceptance 5.

## Decisions taken under delegation

Each is recorded in the Progress entry of its phase.

- **Phase 0:**
  - The identity set gained two invocations of the Cartesian toy (`bench_cartft suite=time`, graph and fused), since
    the inherited set printed none of its numbers.
  - Debug's run of the named-only `reconstructor_pcg_n32` was left out.
- **Phase 1:**
  - The oracle imports `mlxf_test_defs` (its records, as rule `defs` requires and as three oracles do) and
    `mlxf_test_reduce`.
  - One vocabulary of solves, `POLAR_CONT_SOLVES`.
  - The bounded problem is an addition, `bounded_problem`: rule `mirror` allows `spec_problem` only beside
    `simple_opt_lm`.
  - The mirror ledger's header gained the second commit line.
  - The engine test lives in the optimizer's tester.
  - The fixture's volume is the pose fixture's.
  - The file table gained Phase 1 in two rows.
- **Phase 2:**
  - The middle fixture's section measure moved to the named-only sub-suite.
  - Frozen values are the larger of the two builds.
  - A query's refusal is kept per thread, with NaN outputs.
  - `cut_section` is an addition, the tester's query.
- **Phase 3:**
  - The resident rings are an opt-in (`new_grad_work`), so every existing use is byte for byte unchanged.
  - The evaluators' work is sized by the calculator's team, and the section caches by `omp_get_max_threads` at
    `new`, as SIMPLE's are: a driver sets the team first.
  - The tests run FFTW's memoization (`l_fft`).
  - The file table gained Phase 3 in `polarft_cont_calc`'s row.
- **Phase 4:**
  - The measures and host calculators moved into the fixture module (the moved tests' bits unchanged).
  - The batch entries copy the search object once per thread.
  - The middle fixture's recovery waited for the ruling.
- **Phase 5:**
  - The bench's solve counts.
  - The transforms' share is timed on FFTW plans in the bench, not by timers in the toy.
  - The release gate's ignored build tree was deleted.
  - The file table gained Phase 5 in the fixture's row.

## Deviations from the plan

- **Recovery's reference and judgement:** rulings R1 and R2, after two stops.
- **The middle fixture's sections** are judged in `pftc_shsrch_grad_n64`, not in a sub-suite of their own.
- **The resident rings** are an addition SIMPLE does not need: its `pfts_refs`, `pfts_ptcls` and `ctfmats` are
  resident, while the toy's are staging.
- **`bench_polar_solve`** has the suites `time` and `stages` of the host. `sweep` and the device's stages are Part B's.
- **Doc ownership:** the roadmap, the index and the history were not edited (the controller's); their text is below.
  These three, and `planned/mlxf_match2d_preset.md`, were already modified in the checkout before Phase 0. They
  appear in the `full_after_N.diff` files but in no `phase_N.diff`.

## Evidence against the baseline

- **Builds and gates:** Debug and Release from scratch with warnings as errors, 0 warnings, the fast gate 13 of 13 in
  both (39.7 s and 16.9 s; the three new sub-suites 0.26 s in Release). `check_tree`, `check_embed`,
  `check_toy_offstate --exec`, `check_install --require-gpu` and `release_gate --allow-dirty` pass (`p5/gates.log`).
- **Counts:** every area and sub-suite has the base's count, plus `oracle_polar_cont` (21), `polarft_cont_calc` (75)
  and `pftc_shsrch_grad` (148), and `seam` grows from 190 to 206. The pose sub-suites are unchanged in count and
  bits. Debug's `registry` count varies from 35 to 37 run to run on the base code.
- **Identity:** the identity set equals the base's byte for byte at every phase's exit (`keep/records/identity_p*`).
- **Planted violations:** each of Part A's, and R2's early stop, failed its named check in a scratch copy
  (`keep/plants/`, `logs/p2`, `p3`, `p4`).

## What is left open for the maintainer

- The hold's questions (section 6's reserved list, below).
- Part B (Phases 10 to 15), after this result is committed and the hold's rulings are written in section 3.

## For the hold

### The public interfaces of the new types

- **`polarft_cont_calc`** (`mlxf_toy_polarft_cont_calc`, host):
  - `new(pftc, cftc)`, `kill()`
  - `set_view_ref(state, iseven, rref)`
  - `eval(iptcl, x(5), f, grad(5), curv)`
  - `get_counts(nsolves, nsections, nevals)`
  - `view_frame(rref, omega)` (nopass)
  - additions: `cut_section(iptcl, omega, sect, dsect)` and `message()`.
- **`polarft_calc`'s continuous evaluators** (`mlxf_toy_polarft_grad`, host):
  - `gen_sect_euclid_grad_at_angle(iptcl, sect, dsect, shvec, rotind_frac, f, grad, curv)`
  - `gen_raw_euclid_grad_at_angle(iref, iptcl, shvec, rotind_frac, f, grad)`
  - `load_ref_joint_curv_8(iref, iptcl)`
  - `gen_joint_curv_at_angle(iref, iptcl, shvec, rotind_frac, curv)`
  - `load_ref_aln_8(iref, iptcl)`
  - `gen_shift_curv_for_rot_8_aln(iref, iptcl, shvec, irot, f, grad, curv)`
  - the addition `new_grad_work()`.
- **`cartft_calc`:** `gather_ref(state, iseven, q, val, grad)` and `get_box()`.
- **`pftc_shsrch_grad`** (`mlxf_toy_pftc_shsrch_grad`, host):
  - `new_fixed(pftc, lims, maxits)`, `new_joint(pftc, lims, maxits)`, `new_joint_view(pftc, cont, lims, maxits)`
  - `set_indices(ref, ptcl)`, `set_limits(lims)`, `set_shift_prior(sigma2, temp)`, `set_prior_centre(xy_start, irot)`
  - `minimize(irot, sh_rot, xy_in, prior_origin)`
  - `minimize_joint(irot, xy_in, sh_rot, rotind_frac, evaluation_valid, improved, initial_cost_out, irot_in, xsol,
    rotind_seed, disk_radius)`
  - `kill()`
  - additions: `minimize_batch(batch, nthr)`, `minimize_joint_batch(batch, nthr)`, `get_solve_counts(...)` and
    `message()`.
- **`bounded_problem`:** `start`, `free`, `limit_step`, `propose`, `accept`, with `bounded_lm_options(n, maxits,
  factr, pgtol)`.
- **The oracle `oracle_polar_cont`** (test only): `new`, `set_view`, `set_ring`, `set_particle`, `section`, `model`,
  `row`, the three evaluations and matrices, `inframe_eval`, and `solve(spec, x, outcome)`.

### Each miniature's differences from SIMPLE

- **`polarft_cont_calc`:**
  - It holds the toy calculators instead of SIMPLE's builder pointers.
  - A refusal returns NaN and keeps its reason per thread, where SIMPLE stops.
  - SIMPLE's private `cut` (nine dummies) is a private procedure of four.
  - `sigma_contrib` is not built.
  - `cut_section` is the tester's query.
- **The evaluators:**
  - The resident rings come only after `new_grad_work`.
  - `term_sums`' BLAS `cdotc` is a plain single-precision loop.
  - `gen_euclid_residual_grad` is a private function of five dummies.
  - The correlation branches are not built.
  - A refusal returns NaN instead of stopping.
- **`gather_ref`:** on the host backend's expanded references only; NaN without them or outside the table.
- **`pftc_shsrch_grad`:**
  - The constructors take the calculators and drop `lims_init`, `coarse_init` and `solver` (always `lm`).
  - `minimize` is the fixed-angle mode only. The seed's score comes from the shift evaluator's loss, the same sum as
    `gen_corr_for_rot_8_aln`.
  - The toy holds no posterior temperature, so the joint mode's stops take the untempered branch.
  - Not built: the alternating mode, the coarse grid, L-BFGS-B and the correlation route.
  - The batch entries and `get_solve_counts` are additions.
- **`bounded_problem`:** SIMPLE's `spec_problem` of `opt_lm` as an addition of the searches' module (no `opt_lm` in
  the toy); no callback in `accept`.

### The host's times (bench fixture: box 160, 182 samples a half ring, shells 2 to 62, 1,000 references)

*Measured*, Release, one invocation each, every step started at a one-minute load of at most 4 (`p5/timed/`).

| Solve | Solves a second, 1 / 10 / 30 threads | Evaluations a solve | Sections a solve |
| --- | --- | --- | --- |
| Shift | 9,903 / 88,594 / 192,118 | 4.0 | none |
| Joint | 533 / 4,668 / 11,046 | 6.8 (largest 18) | none |
| View | 71 / 541 / 1,159 | 11.6 (largest 61) | 11.6 |

**The shares of a view evaluation (H1).**
- Without the matrix it takes 454 us: the transforms 0.77, the products and sums 0.23.
- The cut is 483 us: 0.52 of an evaluation that cuts.
- The matrix is 0.30 of an evaluation with it.
- H1 holds for the transforms. The cut is not confined to the first evaluation: the tilts change at every trial, so
  a view solve cuts 11.6 sections for 11.6 evaluations, and the cut is half of nearly every evaluation.

**Each evaluation with and without its matrix, and the break-even (decision 19, H6).**

| Evaluation | Without | With | Break-even | With the per-solve costs |
| --- | --- | --- | --- | --- |
| Shift | 18.1 us | 25.0 us | 1.38 | about 1.1: the matrix is formed once per rotation, about 10 % at 4 evaluations |
| Joint | 218 us | 247 us | 1.13 | 1.29 at 4 evaluations, with the 133 us of matrix terms once a solve |
| View | 454 us | 653 us | 1.44 | 1.21, with the 483 us cut both solvers pay at every evaluation |

- L-BFGS-B costs more than `lm` when its evaluations a solve exceed the break-even times `lm`'s.
- By SIMPLE's recorded counts (*SIMPLE's record*): the view solve takes 53 to 56 evaluations against 10 to 15 (a
  ratio of 3.5 to 5.6), and the joint solve 19 against 4 (4.75). `lm` is the cheaper solver of both on the host.
- The shift solve takes 5.5 to 7.2 against 5.3 to 11.5 (0.48 to 1.36) and is decided by the evaluations a solve.
- H6 as stated does not hold: the matrix adds 44 % to a view evaluation (*derived* at most 30 %) and 38 % to a
  shift evaluation that forms it (*derived* under 10 %). Its conclusion holds.

**H2: evaluations a solve under `lm`.** Shift 4 on every fixture. Joint 4 (small fixture), 5.8 (middle) and 6.8
(bench). View mean 7.6, 9.6 and 11.6, with largest 16, 35 and 61. The shift's bound of 7 holds; the view's bound of
10 holds for the mean on the small and middle fixtures only.

**The definition's bias** (R1, for decision 8 and H5). The oracle's minimiser of SIMPLE's objective lies this far
from a pose planted a quarter cell off the grid by the in-frame model:
- small fixture: up to 3.65e-3 px and 4.51e-3 cells on seed 1, 2.6e-2 px and 3.4e-2 cells on seed 3, where the
  objective at the minimum is 7.3e-4;
- middle fixture: at most 3.5e-4 px and 5.2e-4 cells.

The shift solve's minimiser is the planted pose to 8e-9 px.

### The questions reserved for the maintainer (section 6)

- Whether the miniatures read like SIMPLE (the interfaces and differences above).
- Decision 5, the alternating shift mode, after Part B's measurement.
- Which solver each polar mode runs in SIMPLE, on either route: this report adds the host's break-even ratios.
- What decision 8's numbers mean for `cont_view`: the bias above is the host's share; Part B measures the in-frame
  objective's minimiser.
- The reason for SIMPLE's commit `9c17b8ca8`, if it bears on `lm_solve`'s rules.

### Proposals for the skills and CLAUDE.md (not applied)

- **`mlxf-modern-fortran`:** gfortran does not carry a pointer component's `contiguous` through an `associate`
  name, so a buffer passed to a contiguous dummy (an FFTW execution that checks alignment) must be named in full.
- **The testing reference:** a test of a team made with `num_threads` must set the team before a class that sizes its
  per-thread state by `omp_get_max_threads` at `new`. CTest runs with `OMP_NUM_THREADS=1`.
- **The testing reference:** a planted violation's scratch copy made by `rsync -a` keeps the restored file's old time
  stamp; touch the planted file, or an incremental build reuses the previous plant's object.

### For the roadmap, the index and the history (the text to paste)

- **Roadmap, rank 2m:** "K9's Part A delivered 2026-11-30 (run `mlxf_kernel_k9a`, report
  `completed/mlxf_kernel_k9a_report.md`, rulings R1 and R2): the oracle and the host route of the shift, joint and
  view solves under `lm`. The three evaluations are within 3.2e-7 of the double oracle, recovery is within the
  oracle's minimiser's ceilings, and the solves are repeatable over batches, teams and invocations. At box 160 on 30
  threads: 1.9e5 shift, 1.1e4 joint and 1.2e3 view solves a second. The break-even of an evaluation with its matrix
  against one without is 1.38, 1.13 and 1.44. The hold, then Part B (the device and the workflows)."
- **Notes' index:** "`planned/mlxf_kernel_k9.md`: Part A delivered (`completed/mlxf_kernel_k9a_report.md`); Part B
  after the hold."
- **History, 2026-11-30:** "K9 Part A (run `mlxf_kernel_k9a`, Phases 0 to 5 on the M5 Ultra): the polar continuous
  solve's oracle and host route.
  - The oracle, with 20 self-checks.
  - The Cartesian calculator's `gather_ref`.
  - `polarft_cont_calc`, SIMPLE's six continuous evaluators, `pftc_shsrch_grad` with its transaction and host
    batch, and `bench_polar_solve`.
  - Two stops on the recovery of planted poses, ruled R1 (judge against the oracle's minimiser: SIMPLE's
    interpolated objective has no minimum at a quarter-cell planted pose) and R2 (ceilings and an objective bound
    on every seed).
  - Negative result: the view solve cuts a new section at almost every evaluation, so the cut is half of nearly
    every view evaluation on the host, not of the first alone."

## The commit message

```
K9 Part A: the polar continuous solve's oracle and host route

The oracle of the polar continuous solve and the host route of SIMPLE's shift, joint and view
searches under lm, judged against it and timed (rank 2m, Part A; rulings R1 and R2).

- mlxf_oracle_polar_cont: sections with tilt derivatives from the pose oracle's gather, the three
  objectives by direct sums and Fourier interpolation, SIMPLE's Gauss-Newton matrices, the in-frame
  objective, a bounded reference solve, 20 self-checks.
- cartft_calc%gather_ref and get_box; polarft_cont_calc with its per-thread section cache;
  polarft_calc's six continuous evaluators on FFTW (submodule mlxf_toy_polarft_grad) behind the
  opt-in new_grad_work; pftc_shsrch_grad with the bounded problem of opt_lm, the prior, the
  transaction and the host batch entries.
- Sub-suites oracle_polar_cont, polarft_cont_calc, pftc_shsrch_grad and the named-only
  pftc_shsrch_grad_n64; the seam's and the off-state program's checks of the new classes;
  bench_polar_solve (suites time and stages).
- The fixtures, the frozen measures and the records in mlxf_test_defs.f90; the mirror and seam
  ledgers; the families note, the modes note, the toy and test policies; the plan's Progress.

New files:
  src/test/oracles/mlxf_oracle_polar_cont.f90
  src/test/oracles/mlxf_oracle_polar_cont_tester.f90
  src/test/toys/polar/mlxf_polar_cont_fixture.f90
  src/test/toys/polar/mlxf_toy_polarft_cont_calc.f90
  src/test/toys/polar/mlxf_toy_polarft_cont_calc_tester.f90
  src/test/toys/polar/mlxf_toy_polarft_grad.f90
  src/test/toys/polar/mlxf_toy_pftc_shsrch_grad.f90
  src/test/toys/polar/mlxf_toy_pftc_shsrch_grad_tester.f90
  src/test/bench/mlxf_bench_polar_solve.f90
  doc/implementation_notes/completed/mlxf_kernel_k9a_report.md
```
