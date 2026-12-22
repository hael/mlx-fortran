# After the kernels: small reference sets, 2D, cont_view, FLEX, and where the toys stop

Status, 2026-12-22. **Reference for the mode decisions.** Ranks 2l (2D sizes), 2m (K9)
and 2u (the checked upload) are delivered. [Roadmap](mlxf_roadmap.md) decisions 22 and 23
ended the integration hold on 2026-12-06. The [transfer record](mlxf_simple_crossings.md)
identifies SIMPLE's current guide. The choices below describe the original study at its named base.

Original brief, 2026-11-29. Hans ruled decisions 1 to 11 as recommended the same day ("Rule as recommended").
Hans asked five questions that need
both repositories read together: what to do about `solve2D` when the references are few, and likewise the subspace
modes of `prob_neigh`, the discrete part of a `cont_view` mode and the purely discrete searches ("Do we do an
exhaustive evaluation on the GPU and deal with the sampling afterwards?"); whether a toy for class averaging
comes before integration; what about FLEX; what about `cont_view`; and "At what point do we stop with the toys
and move on to integration and testing within SIMPLE? Are there non-toy developments to the mlx-fortran backend
left to be made?" He then asked for the answers as a note with numbered decisions ("Yes, write it").
Written at mlx-fortran `11449a4`, with SIMPLE read at `211c6a24d`. SIMPLE was read, never edited. Nothing was
built, run or timed for this note. Like the [roadmap](mlxf_roadmap.md) and
[the two repositories' note](mlxf_simple_crossings.md), this is not an implementation plan: an item becomes work
only through its own plan, written by the rules of the repository that owns it. Rank 4 (SIMPLE's integration)
stays held by Hans; section 7 says what this note recommends the lifting of that hold needs, and proposes no
integration plan.

## 1. The answers in short

1. **Few references: yes, score every pair on the GPU and select afterwards,** wherever a mode visits more than
   about 7 % of its bank. Where the candidate subset is fixed before scoring it is exact, not an approximation.
   It gains little by itself, because at small banks the fill is not where the search spends its time.
2. **Class averaging: no kernel toy yet.** The 2D search is the polar calculator at a small bank and needs a size
   preset, not a class. The class averager is a scatter, the one family that lost on a shared GPU, and no record
   of today's code says what it costs.
3. **FLEX: not now.** No record says which of its stages dominates, it inherits little from the four families,
   and its likeliest gain (the coupled PCG) is the PCG toy with one more axis.
4. **`cont_view`: the next toy.** It removes the memory a large bank costs each part, leaves almost no discrete
   work, and puts the cost in a solve of the pose toy's shape. Its three-variable subset is run on every drawn
   pose of 2D and 3D today.
5. **The toys stop adding kernels before integration,** with that one exception, which runs beside it. What is
   left before integration is already planned. The library needs one thing before SIMPLE embeds it: errors of
   graph construction as statuses.

## 2. What the numbers are

Every number below carries its origin:

- *toy*: measured on the M5 Ultra in mlx-fortran, on simulated data, in the pages of `docs/algorithms/`. A toy's
  number is never SIMPLE's.
- *SIMPLE's record*: a number SIMPLE's own documents hold, quoted with the document.
- *SIMPLE's code*: read at `211c6a24d`, with the routine named.
- *derived*: arithmetic on the above, shown.
- *guessed*: a judgment, to be replaced by a measurement.

The rates used throughout (*toy*, [page 6](../../../docs/algorithms/06_polar_matching.md), 182 angular bins, 61 shells,
the Euclidean objective): the dense fill scores 2.8e7 to 3.0e7 pairs a second on the one GPU, and one process
saturates it; the pair-list kernel scores about 2.1e6 listed pairs a second and the list route 5.7e5 at a
10-degree cone. The toy's CPU route costs 12 to 14 thread-microseconds a pair
([page 13](../../../docs/algorithms/13_cpu_and_gpu.md)).

## 3. Few references: score everything, then select

### The crossover

A particle that needs L of R references costs R / 3.0e7 seconds of the GPU when the whole bank is scored and
L / 2.1e6 when only its list is. The dense fill is the cheaper one above L / R = 2.1e6 / 3.0e7 = 7 % (*derived*
from the two toy rates; the list route's crossover is lower still). The rates are those of the largest benchmark
case; at 2D sizes (rings of 72 to about 150 bins, 10 to 30 shells) both change and the ratio must be measured
(decision 5).

### The modes, as SIMPLE runs them

*SIMPLE's code* throughout: `simple_eul_prob_tab2D`, `simple_eul_prob_tab`, `simple_eul_prob_tab_neigh`,
`simple_strategy2D_snhc_smpl`, `simple_strategy2D_snhc`, `simple_strategy3D_shc`.

| Mode | Bank | Pairs scored per particle today | How the subset is chosen | Recommended GPU form |
| --- | --- | --- | --- | --- |
| 2D `prob` (`solve2D` stage 2, the last stage, the seed pass) | `ncls` | every class | none | dense |
| 2D `prob_neigh` (stages from 3 to the last but one) | `ncls` | `max(2, ncls (1 - f))`, f from 0.5 falling to 0: half the classes early, 97 % late | a keyed permutation's prefix, the previous class last, fixed before any score; a particle on the disk scores every class | dense, then a mask |
| 2D `snhc_smpl` (stage 1) | `ncls` | the same bound | a permutation from the thread's random stream, fixed before any score; the rotation power-sampled among the best | dense, then a mask; needs a keyed order (decision 3) and its own tail |
| 2D `snhc` (what `snhc_smpl` becomes after the annealing) | `ncls` | up to the bound, stopping at the first improvement | depends on the scores | dense, then K7's rank reduction |
| 2D `greedy` (the first extremal iteration, the terminal pass) | `ncls` | every class | none | dense, then the best pair (K7) |
| 3D `prob` | `nstates` x `nspace` | every reference, by the block kernel | none | dense (K1; the toy's `eul_prob_tab`) |
| 3D `prob_neigh`, `state` | `nspace_sub` (500), then cells | every representative of every state by the block kernel, then about 120 members of the pooled cells pair by pair | the best `npeaks` (3) cells, pooled over states, plus the previous cell | dense on the representatives, lists on the members (K3's `state` fill, built) |
| 3D `prob_neigh`, `geom` | `nspace` (20,000) | about 150 per state in a 10-degree cone | geometry alone | lists (K3's cone fill and pair-list kernel, built) |
| 3D `prob_neigh`, `snhc` | `nstates` x `nspace` | `max(2, N (1 - f))`, f from 0.95 to 0.3: 5 % at the first iteration, 70 % at the last | a keyed prefix, fixed before any score | dense, then a mask; the first iteration's 5 % sits just under the crossover |
| 3D `prob_neigh`, `shc` | `nstates` x `nspace` | at least 5 and the incumbent, stopping at the first improvement; every reference at a particle's first search | depends on the scores | stays on the CPU (decision 4) |
| 3D `shc`, `greedy`, `neigh` (the classic strategies) | `nspace` | data-dependent, or all | the thread's random stream | dense, then K7's reductions (built for `shc` and `greedy`) |
| `cont_view` with `state` | 1,000 (`nspace_sub` = `nspace`) | the whole bank by the block kernel, then the pooled cells' few members again (a cell holds one direction) | none | dense |
| `cont_view` with `geom` | 1,000 | **none**: up to `topk` (3) nearest directions by geometry, each refined | geometry alone | no fill; the cost is the solves (section 5) |

### Why selecting afterwards is exact

In the two tables whose subset is a keyed prefix (2D `prob_neigh`, 3D `snhc`), three things hold in *SIMPLE's
code*: the order is `keyed_candidate_order`, a function of the run's scope and the particle; the loop's only exit
is the bound (`if( isample_loc > neval_bound_loc ) exit` in `fill_tab_prob_neigh_range`); and a pair's in-plane
rotation is drawn from a variate keyed on the particle and the reference (`gen_posterior_val`). A pair's entry
therefore depends on the pair alone. Scoring every class and keeping the prefix gives the rows SIMPLE fills today,
up to the float32 differences every GPU route already carries; the draw over the kept candidates then runs
unchanged. For a bank of a few hundred references the whole row can cross to the host at 8 bytes a pair (the
dense table's own output), and SIMPLE's selection code consumes it as it is: 200,000 particles against 200 classes
is 3.2e8 bytes an iteration (*derived*).

Where the subset depends on the scores (first improvement), the dense table still decides it, by K7's reduction:
each reference's rank in the particle's order, the least rank that improves. The result is SIMPLE's rule; the cost
is the whole bank, which is why it suits a bank of hundreds and not one of 20,000.

### What it buys, and what it does not

- **The fill becomes cheap.** 200,000 particles against 200 classes are 4e7 pairs: about 1.4 s of one GPU at the
  3D-size rate (*derived*), against 4e7 x 13e-6 = 520 thread-seconds on the toy's CPU route (*derived*).
- **The fill is not the bottleneck at small banks.** *SIMPLE's record* (`lm_optimizer.md` and
  `polar_continuous_view.md`, PorF, 37,502 particles, plain `prob_neigh`, iteration 8): "refinement took 950
  thread-s against 398 for scoring the bank: 10 shift searches per particle at 13-15 gradient evaluations each".
  With the scoring free, that search gains at most (950 + 398) / 950 = 1.42 times (*derived*).
- **What stays per pair on the CPU** in every table (*SIMPLE's code*): the seed shift search at the previous
  reference, the shift refinement of the best candidates (`npeaks_inpl`, 10 per state in 3D; `min(ceil(0.1 ncls),
  10)` in the dense 2D table and the annealed `smpl_ncls` in the sparse one; `projs_ns`, up to `nspace` / 18, in
  the dense 3D table), the joint continuous solve of the committed pose, and in 2D the row of the committed class
  for the in-plane quadrature. No toy models any of them: [page 6](../../../docs/algorithms/06_polar_matching.md) says
  "Only the unshifted scores are modelled", and the shift maps built on the device reached 0.68 and 0.97 of the
  cores' rate.
- **In 2D the rest of an iteration is not the search at all.** *SIMPLE's record*
  (`completed/prob_align_batch_pipeline.md`, trpv1, 35,645 particles, 100 classes, four parts of six threads, the
  two-phase pipeline that preceded today's batch pipeline): at box 256 the fill took 18 to 21 s, the preparation
  5.0 to 5.6 s in each phase, the class sums 7.7 to 8.6 s and the polish 1.1 to 1.3 s of a 45 s iteration; at crop
  120 the fill 7.6 to 9.7 s of 18 s. A free fill leaves about half of such an iteration.

### One thing this must not become

With every row scored, the dense posterior (`prob`) costs nothing more than a neighbourhood. Replacing the
stochastic stages by it is a change of method, not of backend: SIMPLE's notes hold the stochastic subset and the
first-improvement rule to be part of the continuation schedule (`docs/algorithms/solve2d.md`,
`refine2d_class_averaging.md`). It is also an experiment SIMPLE can run today on the CPU. The port reproduces each
mode's rule (decision 2).

## 4. 2D and the class averager

**The search needs no new kernel.** `solve2D` runs the polar calculator the toys mirror, at a bank of `ncls`
references (100 to 500; 200 is the placeholder of the UI) on a downscaled box (2.67 A a pixel, at least 88). What
is not known is how the kept forms behave there: one reference tile holds the whole bank, rows are short, and the
host's work per block and the tail weigh more than at 3D sizes. That is a measurement on existing code: a size
preset of the workflow `match`, with the mask and the reductions of section 3.

**The class averager is a scatter with one owner per sum** (*SIMPLE's code*, `cavger_update_sums` and
`stack_accumulate_fplane`): the batch is sorted into (class, half) buckets, one thread owns a bucket, and per
particle the image is padded and transformed once, its plane generated once, and the plane gridded with a 3 by 3
Kaiser-Bessel footprint once per in-plane entry, up to `INPL_POSTERIOR_BUDGET` = 64 times in a probabilistic
pass. Three things speak against a toy now:

- The insertion is the one family that lost when parts share the GPU: 0.70 of the CPU's slabs at three parts of
  ten (*toy*, [page 13](../../../docs/algorithms/13_cpu_and_gpu.md)). The class sums already have the property the slabs
  bought, a single owner and no collisions.
- How often a row spreads over many entries on real data is not recorded. On SIMPLE's small fixture "most rows
  collapse" and the class sums took 0.32 s with the quadrature against 0.27 s without (*SIMPLE's record*,
  `completed/inpl_quadrature_insertion_2D_report.md`, 73 particles).
- The shares above predate the batch pipeline and the quadrature at production size.

A `REFINE2D` benchmark report of today's code on real data settles it: SIMPLE's matcher already writes the class
averaging, the interpolation and the fill's profile there (decision 6).

**For SIMPLE's CPU code, a claim.** The 2D tables score pair by pair (`gen_posterior_val`); only the 3D dense
table and the `state` representatives call the block kernel `score_block_posterior`, which costs 0.38 to 0.40 of
the per-pair routine on the dense 3D fill and 0.53 on the representatives (*SIMPLE's record*,
`prob_table_matrix_scoring_report.md`, beta-galactosidase). The dense 2D table, and the sparse one once it scores
most classes, have the shape that kernel gains most on: every particle of a block against the same few
references. SIMPLE's plan left the 2D tables on the per-pair routines; why was not read. It is entered in the
ledger as crossing 13, *claimed*.

## 5. cont_view

*SIMPLE's code and record*: `polar_continuous_view.md` and its report, `simple_polarft_cont_calc`,
`simple_pftc_shsrch_grad`, `simple_strategy3D_srch`, `simple_strategy3D_prob`.

**What it is now.** `cont_view=no|lbfgsb|lm` on `refine3D_local refine=prob_neigh`, one state, the Euclidean
objective. The bank holds 1,000 directions (`nspace_sub` = `nspace`). In `state` mode the bank is scored in full,
the pose drawn, and the committed pose and up to `topk` - 1 extras each get a five-variable solve (two shifts, the
in-plane angle, two tilts about the drawn reference's in-plane axes); basins are merged, and an extra that beats
the committed pose in its basin replaces it. In `geom` mode nothing is scored against the bank: up to `topk`
nearest directions seed one solve each, the solutions merge into basins and one basin is drawn. A solve cuts a
section from the Cartesian calculator's references by a three-tap B-spline gather with its gradient, only when the
tilts change, and one evaluation is a handful of batched ring transforms.

**Why it is the best fit of all the modes.**

- **Memory per part.** The 20,000-direction bank takes 17.6 GiB a worker (*SIMPLE's record*); the toy's dense
  process holds 19e9 bytes at 10,000 references a half. A bank of 1,000 is a twentieth of it, and memory per part
  is what limits the number of parts that share a GPU.
- **Almost no discrete work.** 1,000 references a particle is 30,000 particles a second of dense fill (*derived*);
  in `geom` mode there is none.
- **The cost is a solve of the pose toy's shape.** The pose workflow, whose solves run in lockstep on the fused
  kernel, gains 5.0 times on its pass at three parts (*toy*). With `lm` a solve cut 15 sections in the first iteration and about
  10 afterwards, with `lbfgsb` 53 to 56 (*SIMPLE's record*, the 1jxy smoke runs; a section took 153 to 160
  microseconds on one thread).
- **Most parts exist.** The Cartesian toy has the B-spline gather with derivatives on the expanded cube and the
  resumable LM engine with its lockstep rounds ([page 8](../../../docs/algorithms/08_pose_refinement.md)); the polar toy
  has the particles' memos. New are the section cut on polar samples with its two tilt derivatives, and the
  evaluator on a supplied section at a fractional rotation (`gen_sect_euclid_grad_at_angle`) with its
  Gauss-Newton matrix.

**Its three-variable subset is not specific to `cont_view`.** Every drawn 3D pose already gets the joint shift and
in-plane solve (`refine_assignment_continuously`), and so does the committed class in 2D
(`refine_selected_continuously`). **Corrected on 2026-11-29, after the ruling:** this sentence said that SIMPLE's
joint mode defaults to `lm`; at `211c6a24d` it does not. `SHSRCH_SOLVER` and `SHSRCH_JOINT_SOLVER` are both
`'lbfgsb'` in `simple_pftc_shsrch_grad.f90`; commit `9c17b8ca8` (2026-11-20) put the joint mode back "as a
precaution while sporadic run failures are investigated", and the shift mode never left L-BFGS-B, because the
tables' fill searches cost 13 to 34 % more thread-seconds under `lm` (*SIMPLE's record*,
`lm_optimizer_report.md`). Only the view mode takes `lm`, by the key `cont_view=lm`. The `lm` forms of all three
modes exist in SIMPLE's code and are what the toy models; what they would replace in a SIMPLE run is L-BFGS-B
today, and the plan of rank 2m says what follows from that. The same toy with
the view frozen is that solve, and with the rotation frozen too it is the candidates' shift refinement, the 950
thread-seconds of section 3. Whether the shift refinements of a table's candidates may run LM in SIMPLE is
SIMPLE's measurement; the toy models the LM forms and not L-BFGS-B (the device's part, the evaluation of a batch
of trial points, is the same under either solver). Hans, 2026-11-29: the two solvers were made interchangeable;
`lm` has won only on the continuous Cartesian refinement, and works in the `cont_view` hybrid without having been
challenged there by L-BFGS-B. The solver of the polar modes is open, and the plan of rank 2m prices an
evaluation for both (its decision 19). SIMPLE's L-BFGS-B is the reference `setulb`, which returns to its caller
for every evaluation, so it can drive a batch's rounds as it is; no toy builds it.

**What is open.** The PorF verdict (arms A, C, H-lm, H-lbfgsb of the plan's Phase 3) is recorded nowhere.
SIMPLE's `completed/refine3D_state_sweep.md` records a ruling of 2026-11-27 that `refine3D_local
refine=prob_neigh` requires `cont_view` (unset becomes `lm`, `no` refused, "the 20,000/500 grid defaults go"),
and that it "waits for the PorF read" and lands with it. When it lands, local refinement no longer runs the cone
and cell lists over a bank of 20,000 (K3), and this solve is its whole cost; if the read goes the other way, the
three-variable solve still serves every mode.

## 6. FLEX

*SIMPLE's code*: `src/main/flex/fit`. Poses are fixed for the whole of `flex_pca`.

| Stage | What it computes | Nearest family | Fit |
| --- | --- | --- | --- |
| E-step, the bank | polar sections of the mean and the q basis volumes at 1,000 to 4,000 shared directions, rebuilt every iteration (`polar_project_recs` on `exp_samples`) | B, the gather, over q + 1 volumes | the form fits; the class is `exp_samples`, which no toy mirrors |
| E-step, per particle | a 2D resample of the particle's plane onto the rings, products against the bank, a q by q Cholesky solve, a mixture of 16 | none | batched small dense algebra; MLX runs factorisations on the CPU only |
| M-step, accumulation | one geometry pass per plane depositing q complex and q (q + 1) / 2 real channels per tap (`insert_planes_multi`), and under `rec_backend=pcg` two more scatters on the padded lattice | C, the scatter | the family that lost on a shared GPU, with 65 channels a tap at q = 10 |
| M-step, the coupled solve | per iteration 2q transforms on the padded lattice and 4q on the native one, a q by q multiply per voxel of the kernels (1.86e9 bytes at rank 10), a block preconditioner with a per-voxel Cholesky; 4 iterations a solve, both halves of every fit each EM iteration | D, the PCG, with a component axis | the operator is MLX operations as they are; the preconditioner's factorisation is not |
| Embedding | q + 1 Cartesian sections per particle, q by q solves | B | as the bank |

q is 10 by default and at most 48.

- **No record says which stage dominates.** The log lines exist (the E-step's wall seconds and thread-second
  buckets, the PCG M-step's seconds), but no document holds a run's numbers; SIMPLE's refactoring plan lists the
  split as "what only measurement settles".
- **It inherits little.** FLEX calls `simple_reconstructor` (`exp_samples`, `insert_planes_multi`,
  `project_fplane`), `simple_pcg_solver` and `simple_pcg_lattice`; it calls none of `simple_polarft_calc`,
  `simple_projector` or `simple_reconstructor_pcg`, the classes the toys mirror.
- **It had a GPU path that was removed.** Commit `6642aaefa` (2026-09-30, "removing flex gpu kernels and compile
  instructions") deleted 7,460 lines in 27 files; why is Hans's to say, and a second attempt should start from
  that answer.
- **It runs once per data set,** not once per refinement iteration.

If a run's logged seconds put the coupled solve first, it is the PCG toy with one more axis and no custom kernel,
which ports to CUDA as it is (decision 8).

## 7. Where the toys stop

**Before the hold on rank 4 can lift,** this note recommends nothing beyond what is already planned:

- the connected hybrid benchmark on the M5 and the M2 (rank 2k, Part B), which ranks the stages of one iteration
  and is the nearest a toy comes to a job;
- the first Blackwell session's workflow record (rank 5c), so that the seam is not designed blind to a bus;
- the catch-ups of crossings 2 and 9, for the class integration takes first;
- Hans's review of the delivered kernels (his own condition).

**Beside the first integration, not before it:** the polar continuous solve (section 5) and the 2D size preset
(section 4). Neither touches the first seam's files.

**Only when a record asks:** the class averager, FLEX, lockstep rounds for `prob_neigh` `shc`, more work on the
shift maps.

**Why stop here.** What the toys cannot measure is now the larger unknown. *SIMPLE's record* (the port note,
ribosome, five parts of 16 threads): the probabilistic pre-step is 46 % of the run "plus its process launches and
file reads and writes", and "How the pre-step splits between the table itself and its overhead was not measured".
Part processes start anew each iteration; the batch pipeline needs a second particle buffer to score one batch
while the threads refine another; a part's GPU memory sits beside SIMPLE's own volumes and memos. Another kernel
toy answers none of that.

**The first seam** (an expectation; the connected benchmark and decision 10 of the two repositories' note
decide): `score_block_posterior`. SIMPLE already scores a block of particles against a list of references through
that one call, in the dense table and for the `state` representatives; the toy's calculator has the same name and
dummy list; and the fill is the largest measured gain (19.6 times at three parts, *toy*). The insertion stays on
the CPU.

**What the library still needs.**

- **Errors of graph construction as statuses** (C7 of the [user hardening plan](mlxf_user_hardening.md), deferred;
  the plan rates it "P1 for embedding"). Today a failed construction stops the process with status 86. A SIMPLE
  part that cannot get its GPU memory must be able to take the CPU route instead. The plan asks for a design of
  checked forms for a small set of procedures first; the set is whatever the first seam calls.
- **A CUDA device that has run.** The CUDA build links and the six kernels' CUDA sources compile; nothing has run
  on a card (rank 5c). *Overtaken the same day:* the first session on a Blackwell card ran the suite, the six
  kernels and the workflows' record there (merged as `e52746a` after this note was written;
  [report](../completed/mlxf_cuda_blackwell_report.md)). Its first finding bears on section 5: on a card a part's
  memory does not shrink with its share of the work, and the card's memory bounds the number of parts.
- **The questions for the MLX team.** `AI_notes/notes/planned/apple_questions.md` holds them, all open and most not
  sent. Sending them is Hans's.

Not needed: more parity (the ledger has no pending line), and the wrapping experiment of SIMPLE's port note
(`mlx_alloc` hands page-aligned memory to MLX without a copy where Metal accepts it, and says whether it did).

## 8. Decisions

All ruled as recommended by Hans on 2026-11-29 ("Rule as recommended"). Never renumbered.

1. **Dense, then select, above the crossover.** A mode whose particles visit more than 7 % of their bank
   (*derived*, to be measured again at 2D sizes) is filled densely and its candidate rule applied to the rows
   afterwards; below it the lists of K3. Alternative: lists for every neighbourhood. *Recommended: the crossover.*
   *Measured at 2D sizes* (2026-11-30, run `mlxf_match2d`, [its report](../completed/mlxf_match2d_preset_report.md);
   *toy*, the GPU's pass of the pair-list kernel against the dense fill's, three processes of ten threads, 20,000
   particles): the crossover is **17.6 %** at box 88 with 200 classes, **11.9 %** at box 128 with 200 and
   **16.5 %** at box 88 with 500 (15.0, 11.3 and 14.0 % on the fill stage alone), against the *derived* 7 %. At 2D
   sizes the dense fill is the faster form above about 12 to 18 % of the bank.
2. **The port reproduces each mode's candidate rule.** No stochastic or neighbourhood mode is replaced by the
   dense posterior because its rows are available. Such a change is SIMPLE's, tried on the CPU first.
3. **An order drawn from a thread's random stream becomes keyed where a mode moves to the device** (2D
   `snhc_smpl`'s `srch_order` and its power sampling; the classic `shc`, as K7's decision 11 already declared).
   It changes SIMPLE's random stream at integration and is ruled per mode in SIMPLE's plan.
4. **3D `prob_neigh` `shc` stays on the CPU.** It scores a handful of 20,000 references and stops on what it
   saw. No toy of lockstep rounds for it unless a SIMPLE record shows the mode's scoring to be a bottleneck.
5. **The 2D search is measured by a size preset of the workflow `match`,** proposed rank 2l: `ncls` 100, 200 and
   500, a ring and band of a box-88 and a box-128 run, the dense fill with a prefix mask and with K7's
   reductions, at one, three and six parts, CPU route beside it. No new toy class. Its exit is the table and the
   crossover of decision 1 at those sizes.
6. **No class-averager toy until a `REFINE2D` record of today's code on real data.** The toy is proposed only if
   the class sums exceed a fifth of the iteration's thread-seconds that remain once the fill is taken out
   (*guessed*), and then as a pull with one owner per (class, half), judged against SIMPLE's bucket loop by the
   30 % rule at three parts. Hans holds the data; the record is his or a SIMPLE session's.
7. **The next toy is the polar continuous solve,** proposed rank 2m: a toy `polarft_cont_calc` and the `lm` forms
   of `pftc_shsrch_grad`'s shift, joint and view modes, in lockstep rounds on the pose toy's engine, with an
   independent double-precision oracle of the section, its tilt derivatives and the five-variable cost. It gets
   its own plan on this ruling and does not wait for the PorF verdict. Alternative: wait for the verdict.
   *Recommended: do not wait*; the three-variable solve is in every mode, and SIMPLE's ruling of 2026-11-27
   makes the view solve the default of local refinement once the read is in.
   **Outcome, 2026-11-30:** planned as rank 2m (`mlxf_kernel_k9.md`); its host route is built and judged (run
   `mlxf_kernel_k9a`, [report](../completed/mlxf_kernel_k9a_report.md)). The three solves match the double-precision
   oracle on the host, and the polar objective's minimum at a pose a quarter cell off the grid lies up to 3e-2 pixels
   and cells from that pose on the small fixture (the definition's bias, which the device phase's probe of the
   in-frame objective weighs). On the host at box 160 a view evaluation takes 0.45 ms (0.65 ms with its matrix) and
   cuts a new section at almost every evaluation (0.48 ms). **The device route and the workflows are built and measured**
   (run `mlxf_kernel_k9b`, [report](../completed/mlxf_kernel_k9b_report.md)): the solves of a batch advance in lockstep
   rounds of tiles of 16 and agree with the host route. At three processes of ten threads the host's route is faster
   than the GPU shared by those processes at every workflow and size, by 1.7 times (joint and view at box 160) to 33
   times (shift at the small size); the one kernel kept is the shift evaluation's (1.69 times the graph form's pass at
   three processes, 1.57 at one), the cut's was deleted (1.17 at one process). So for the three solves the toy's
   verdict on decision 7's reach is that the GPU does not pay where the CPU cores are at hand; the in-frame
   objective's minimiser, the shifted row's cost (half a shift evaluation on the device) and the matrix's costs
   (1.09, 1.96 and 1.24 times an evaluation; the host's 1.38, 1.13 and 1.44) are what carries to the choice of solver.
   **Outcome of the rerun with a tile for each solve and form** (run `mlxf_kernel_k9c`,
   [report](../completed/mlxf_kernel_k9c_report.md)): the tiles are 64 and 256 (the shift's graph and fused forms), 32
   (joint) and 16 and 64 (the view's), and a tile changes no bit. Both kernels were judged again at their own tile and
   both are kept: the shift evaluation 4.2 and 3.0 times the graph form's pass (three processes, one), the cut 3.3 and 2.7
   (it had been deleted at 1.17). At three processes the host's route is still faster than the GPU's graph form in every
   row (by 1.1 to 14 times), faster than the fused shift evaluation at the bench size (1.2 times), and slower than
   the GPU with the cut's kernel for the view solve at box 160 (2.0 times). So decision 7's verdict becomes: the GPU pays
   for the view solve with the cut's kernel at the bench size, and not for the shift and joint solves where the CPU cores
   are at hand. The matrix's costs on the device are 1.12, 1.85 and 1.24 times an evaluation (graph form) and the shifted
   row is 0.31 of a graph shift evaluation.
8. **No FLEX toy until a run's logged stage seconds exist.** If the coupled solve leads, it is taken first, as
   MLX operations with a component axis on the PCG toy, no custom kernel. If the scatters lead, the family's
   verdict on a shared GPU is measured again at 65 channels a tap before anything is built.
9. **No further toy kernel is a condition of integration.** The conditions are those of the two repositories'
   note, decision 10, and Hans's hold. Decisions 5 and 7 run beside the first class's integration, on files it
   does not touch.
10. **C7 is planned before the first class is integrated,** for the procedures the first seam calls: checked
    forms with an explicit status, the existing operators unchanged. Its plan is written when Hans lifts the hold
    or earlier at his word. Delivered on 2026-12-07 (roadmap rank 2u,
    [`mlxf_checked_construction.md`](../completed/mlxf_checked_construction.md)).
11. **Which Apple questions are sent, and when,** is Hans's. Recommended before integration: the sections a
    seam's design rests on, E (memory and threads), R (the repeatability of scatter-add) and S (the accuracy of
    the inverse real FFT on the GPU).

## 9. Crossings entered

In [the ledger](mlxf_simple_crossings.md), section 4:

- **13, kind B, claimed:** the 2D probability tables score pair by pair where the block kernel may apply
  (section 4).

Not crossings, because they quote SIMPLE's own records and claim nothing new about its code: the PorF split of
refinement and scoring, the trpv1 shares, the bank's memory.

## 10. Not in this note

A plan for any item (each gets its own on ruling). The design of the integration or of its seam. Any edit of
SIMPLE. A judgment of `cont_view`'s science, which is the PorF read. A reason for FLEX's removed CUDA path. Any
measurement.

## 11. Files

This change, in mlx-fortran:

| File | What |
| --- | --- |
| `AI_notes/notes/planned/mlxf_modes_and_integration.md` | this note (new) |
| `AI_notes/notes/planned/mlxf_simple_crossings.md` | crossing 13 in section 4 |
| `AI_notes/notes/planned/mlxf_roadmap.md` | a row for this note, rank 4b |
| `AI_notes/notes/README.md` | this note's row |
| `AI_notes/history/2026-11.md` | the entry |

On the ruling (2026-11-29): the plans of ranks 2l and 2m by `AI_notes/guides/how2write_agent_plans.md`,
[`mlxf_match2d_preset.md`](../completed/mlxf_match2d_preset.md) and [`mlxf_kernel_k9.md`](../completed/mlxf_kernel_k9.md), with their rows in
the roadmap. Decision 10's section of the user hardening plan is written when Hans lifts the hold on rank 4 or
earlier at his word, as the decision says.

## Progress

- 2026-11-29, M5 session, at `11449a4`: written after reading, in mlx-fortran, the roadmap, the two repositories'
  note, the kernel families' note, the hybrid plan and pages 6, 8 and 13; in SIMPLE at `211c6a24d`, the algorithm
  notes of `solve2D`, `refine2D`, `refine3D` and the sampling, the `cont_view` plan and report, the LM plan, the
  port note, the block-kernel report, FLEX's README, and the code of the 2D and neighbourhood tables, the 2D
  strategies, the class averager, the view solve and FLEX's fit (three read-only passes, their load-bearing
  claims checked again at the lines cited). Nothing in SIMPLE was changed; nothing was built, run or timed.
- 2026-11-29, M5 session, later the same day: Hans ruled decisions 1 to 11 as recommended. The plans of ranks 2l
  and 2m are drafted in the same session (section 11); decision 10's plan waits as it says.
- 2026-11-29, M5 session, the same evening: the two plans written
  ([rank 2l](../completed/mlxf_match2d_preset.md), [rank 2m](../completed/mlxf_kernel_k9.md)), their decisions ruled as recommended by Hans
  later the same evening. Checking their
  premises corrected two things here after the ruling, each marked where it stands: section 5's sentence on the
  joint solve's solver (SIMPLE's shift and joint solves run L-BFGS-B at `211c6a24d`; only `cont_view=lm` runs
  `lm`), and section 7's line on CUDA (overtaken by the Blackwell session, merged as `e52746a`). A third is in
  the plan of rank 2m and bears on decision 7's reach: the tables' candidates are refined by the alternating
  shift mode, which is the shift solve at a fixed rotation plus a shifted row over all rotations between solves;
  that plan measures the row and leaves building it to a ruling (its decision 5).
