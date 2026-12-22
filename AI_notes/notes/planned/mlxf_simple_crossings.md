# Two repositories: what is done in SIMPLE, what in mlx-fortran, and how work crosses

Status, 2026-12-22. **Reference for transfers to SIMPLE.** The toy phase ended with the
[last cross-check](../completed/mlxf_toys_vs_simple_check.md) at `c7f3058`. SIMPLE took the matching
and particle flows in `3a1a91f19` and `5a218c85d`. It closed its counterpart on 2026-12-21
(`0e5d81669`, `AI_notes/notes/completed/mlx_fortran_division_of_work.md`). New GPU work follows
SIMPLE's `AI_notes/guides/how2port_to_gpu.md`. Its device code and tests live there.
The [retirement record](../completed/mlxf_toy_retirement.md) lists current owners and binding tests.
Use [roadmap](mlxf_roadmap.md) decision 28 for dependency selection. Section 4 records the transfers
at their original bases. The other proposals below remain unapproved.

Earlier status, 2026-12-07: in use as the live ledger of crossings (section 4 holds 21); the ruling stands as below, and
decisions 1 to 5, 7 to 10 and 12 are still recommended, not ruled.

Earlier status: proposed, 2026-11-29, for Hans's ruling (Hans: "We need a careful plan about what should be done
within SIMPLE and what should be done within mlx-fortran and we need some thought put into how to transfer the
devs done in the respective packages to each other"). Ruled by Hans the same day: decision 6 (two runs in flight per
repository), decision 11 (the M5 is the master and writes the plans), and that SIMPLE keeps its half of the
division in a note of its own, in SIMPLE's repository. Decisions 1 to 5, 7 to 10 and 12 are recommended, not yet
ruled: Hans is reading them.
Written at mlx-fortran `1408fda`, with SIMPLE read at `0267ace9e` (its master, three commits ahead of its origin)
and the live mirrors of SIMPLE's runs `rec_slabs` and `f32_pcg` as they stood at 11:20 that day. SIMPLE was read,
never edited. This is not an implementation plan. Like the [roadmap](mlxf_roadmap.md), it says where work goes
and in what order; an item becomes work only through its own plan, written by the rules of the repository that
owns it.

## 1. Why

Four kinds of work now run at once, in two repositories, on five machines, from two sites:

- the library and its toys in mlx-fortran (the roadmap's ranks 0 to 3 and 5);
- CPU changes in SIMPLE that began as observations in the toys: two agent runs are in flight there, neither
  tested on a Mac, neither committed;
- SIMPLE's own development, which changes the classes the toys mirror;
- SIMPLE's integration (rank 4), held by Hans until his review and the first Blackwell experiments.

What crossed between the repositories in the last three days, and how each crossing fared:

- **The slab insertion carried, with other constants.** The toy's form (rank 2j) is in SIMPLE's run `rec_slabs`:
  on dell2 the batch entry gives the bytes of today's loop and takes 0.43 of its time at 16 threads, with 2 slabs
  per thread and a fallback the toy does not have (*measured* there).
- **The preconditioner observation did not carry, and its yardstick was wrong.** The toys' page 9 reports iterates
  further from an exact solution with SIMPLE's preconditioner. SIMPLE's run `f32_pcg` built the comparison, found
  its 200-iteration reference ill-posed, and kept the preconditioner (its rulings R9 and R10: the PCG overfits
  from about ten iterations, so no long solve is a reference).
- **One note for SIMPLE was wrong and is withdrawn.** The workflows' Part B said the reference gather costs more
  per sample the more threads work. The stage it timed held a serial copy of the toy's own, and the machine has
  two kinds of core (history, 2026-11-29).
- **One finding came back the other way and questions three CPU baselines.** `f32_pcg` found SIMPLE's PCG
  transforms 4.2 times slower when planned with `FFTW_ESTIMATE` than as production plans them. The toys' CPU
  routes plan every transform with the estimate.
- **The mirror is three days old.** The toys were read at SIMPLE `28c753993`. Five mirrored modules have changed
  since, and the two runs in flight will change three more.
- **Two sites wrote one plan file the same morning,** and the first merge conflict followed.

None of this was recorded in one place. A crossing lived in a chat, in a sentence of a report, or in a plan of
the other repository. This note is that place, and the rules that keep it true.

## 2. The division

| Kind of work | Repository | Who measures it, and on what |
| --- | --- | --- |
| The binding and the library: general operations, no SIMPLE name | mlx-fortran, `src/core` | the unit areas, on both devices |
| A GPU form of a SIMPLE class: workspace, kernel sources (Metal, CUDA), graph twin | mlx-fortran, a toy | the toy's oracle and identity tests; the workflows, as parts sharing one GPU |
| A toy's CPU route | mlx-fortran, the same toy | the same oracle; it is the comparator of the GPU form and nothing else |
| The double-precision oracles | mlx-fortran, `src/test/oracles` | by construction: they share no code with a toy |
| What the GPU adds to a job's processes and threads: the workflows, the connected hybrid benchmark | mlx-fortran | the M5 and the M2, in SIMPLE's `nparts` x `nthr` settings, on simulated data |
| Any change of SIMPLE's code, its CPU loops included | SIMPLE, by SIMPLE's plan rules | SIMPLE's own tests and benchmarks, on the dell and dell2, then a Mac read |
| Scientific validity on experimental data | SIMPLE | Hans reads it himself (`f32_pcg`, ruling R8) |
| What SIMPLE costs today | SIMPLE | Hans's benchmark records of the latest code |
| The seam in SIMPLE: the build option, the parameter's name, the glue submodules, the batch pipeline | SIMPLE, at rank 4 | SIMPLE's workflow gates, both backends |
| Distributed execution, part files, project I/O | SIMPLE | SIMPLE |

**The test for a new piece of work,** in this order:

1. Does it need an MLX name? Then it is mlx-fortran's: the library if it is general, a toy if it has SIMPLE's
   shape.
2. Does it change a line SIMPLE runs? Then it is SIMPLE's, under a SIMPLE plan, whatever suggested it.
3. Is it a CPU loop whose gain is unknown? It goes to the toy first only if the toy already holds that loop and
   the new form will also be the toy's comparator. Otherwise it is prototyped standalone and planned in SIMPLE
   directly (decision 8).
4. Is it a measurement? Each repository measures its own code. No benchmark of mlx-fortran depends on SIMPLE, and
   no time of SIMPLE is claimed from a toy.

**What neither does.** mlx-fortran holds no SIMPLE source file and SIMPLE holds no toy. No session edits the other
repository: a session in one reads the other (its files, its history, the mirrors of its runs) and writes only
its own. There is no shared package, no submodule and no vendored copy; what crosses is a document, then a plan,
then code written in the receiving repository by its rules.

## 3. Four kinds of crossing

| Kind | Direction | What crosses | The carrier | The receiver's duty | Closed when |
| --- | --- | --- | --- | --- | --- |
| **A, a lift** | mlx-fortran to SIMPLE | a loop form or a kernel layout proved in a toy | the toy run's report, with a section "For SIMPLE": the form in words, the SIMPLE routine it maps to and the SIMPLE commit that routine was read at, what was measured (in the toy only), what is not known | a SIMPLE plan that measures its premise in SIMPLE before launch and derives its own floors; then a Mac read before the commit | SIMPLE commits it or drops it, and the result is written back here |
| **B, a finding** | either way | a number or an observation about the other repository's code | one ledger line, stated as a claim | to check it against its own code before acting on it | the receiver has measured it (confirmed, or withdrawn with the reason) |
| **C, a catch-up** | SIMPLE to mlx-fortran | a change of a mirrored class: a layout, a signature, a constant, a call order | the SIMPLE commit; the mirror ledger's pin | a toy run that moves the pin and brings the toy to SIMPLE's form, with the toy's digests and baselines taken again | the pin has moved and rule `mirror` holds |
| **D, the integration** | mlx-fortran to SIMPLE | a toy class's glue submodule, device module, kernel sources and tests, transcribed under SIMPLE's names | rank 4's plan, written by SIMPLE's rules, one class at a time | SIMPLE's workflow gates on both backends; the seam's bytes per part recorded (roadmap, decision 20) | the class runs in SIMPLE on both backends and the ledger records the toy commit and the SIMPLE commit of the transfer |

Three things hold for every kind:

- **A claim is not a result.** A crossing is entered as claimed and stays so until the receiving repository has
  measured it. Of this week's claims about SIMPLE's CPU code, one carried, one did not and one was wrong.
- **Nothing crosses as code before rank 4.** A lift is rewritten in SIMPLE against SIMPLE's arithmetic
  (`rec_slabs` found that the prototype's fused multiply-adds are not SIMPLE's), and a catch-up is rewritten in
  the toy.
- **The result comes back.** A lift that fails in SIMPLE corrects the mlx-fortran page it came from; a lift that
  succeeds with other constants opens a catch-up.

## 4. The crossings today

Numbered in the order they were found, never renumbered. States: *claimed*, *planned*, *in flight*, *awaits its
Mac read*, *committed*, *dropped*, *withdrawn*, *open* (a catch-up or a check nobody has started).

| No. | Kind | What | State on 2026-11-29 | Next, and whose |
| --- | --- | --- | --- | --- |
| 1 | A | **The slab insertion.** Toy: `insert_planes_batch`, rank 2j (5.8 times at ten threads on the M5, the bytes of the plane by plane loop). SIMPLE: run `rec_slabs` on dell2, base `0267ace9e`, `reconstructor%insert_planes_batch` beside the untouched `insert_plane_oversamp` | in flight: Phases 0 to 2 done, Phase 3 (the production caller) running; zero differing words; 0.434 of the per-plane loop's time at 16 threads, box 160 | the run's Phases 3 and 4; then its Mac read on the M5 (its decision 12) before any commit: Hans, or a SIMPLE session on the M5 |
| 2 | C | **SIMPLE's batch entry differs from the toy's.** SIMPLE: slabs follow the team (2 per thread), the slab axis is chosen per batch, a batch the slabs cannot balance takes the old loop, the old loop under two threads. Toy: a fixed thickness of 8, the last index, the old loop under three threads; its ledger line is an `addition` | delivered in the working tree on 2026-12-02 by run `mlxf_catchup` on the M5 ([report](../completed/mlxf_toy_catchup_report.md)): the toy's entry has SIMPLE's dummy list, slab rule and constants, the bytes are the plane by plane loop's at every team, the ledger's line is `mirrored`; committed in `c4b6c88` | the hybrid batch's Part B, after the user aids and the safeguards on the M5 |
| 3 | A | **Float32 partial sums in SIMPLE's CPU hot loops** (pages 8, 9 and 11: float32 terms, partial sums added in double). SIMPLE: run `f32_pcg` on the dell, base `fa833e0e1` | in flight, stopped: Phases 0 to 3 done, then stopped by the driver's file fence (the status lists `simple_refine3D_strategy.f90` as changed, and the plan's table does not hold it); adopted so far: the exit iteration's preconditioner application skipped in refinement; restored: the threading and the line-partial inner product (15.8 % together, one frozen tolerance missed by a seed's spread) | Hans: rule the fence stop and the tolerance, then resume Phases 4 to 8 (the polar tail, the shift search, the continuous kernel) or end the run at Phase 3; then its Mac read (its decision 12) |
| 4 | B | **SIMPLE's preconditioner makes the iterates worse** (page 9, on the fully covered fixture at N = 32) | measured in SIMPLE, not confirmed: `f32_pcg` kept the preconditioner; its reference was a 200-iteration solve, which overfits (R9, R10) | mlx-fortran: page 9's paragraph says what SIMPLE found and that a distance from an exact solution is not a map's quality; with the hybrid batch's Phase 4 |
| 5 | B | **The PCG overfits from about ten iterations;** judge it at 2 and 5 (SIMPLE's policy; `f32_pcg`, R10) | applied here: the workflows and the hybrid plan solve 2 and 5 | none |
| 6 | B | **The reference gather costs more per sample the more threads work** (workflows Part B, for SIMPLE's CPU code) | withdrawn, 2026-11-29 | none |
| 7 | A | **The gather of a state's two halves in one pass** | dropped in the toy, 2026-11-29 (1.15 to 1.20 times on the pass, under the bar); never proposed to SIMPLE | none |
| 8 | C | **The memo layout `ft_ref_terms`** (SIMPLE `23eb95cc2`) | committed here: rank 2e, the pin at `28c753993` | none |
| 9 | C | **The pin has drifted.** Since `28c753993` SIMPLE changed `simple_strategy3D_srch` (34 lines), `simple_matcher_3Drec` (14), `simple_eul_prob_tab` and `_neigh` (3 each) and `simple_reconstructor_pcg` (2), in `d110e7c27` (circular shift bounds) and `d416d2898` (the state sweep) | delivered with crossing 2 (it was not small: 16 of the ledger's files had changed, seven in code the toys carry); the ledger names `5cab4f524` alone and declares the gather's `612a93509` as not taken; committed in `c4b6c88`. The fill's catch-up moved the pin to `ffe9b60a9` (2026-12-04); since then 9 of SIMPLE's commits touch the ledger's files, none with a form the toys must take ([cross-check](../completed/mlxf_toys_vs_simple_check.md), section 1). SIMPLE's master has moved on since (`39369941b` on 2026-12-02: the interior of the PCG's accumulation and of the lattice) | the maintainer's check of `612a93509`; a later pin is his to rule, once SIMPLE's work on the accumulation has landed |
| 10 | B | **How transforms are planned.** SIMPLE plans with `FFTW_MEASURE` in production and `FFTW_ESTIMATE` under a fixed seed; `f32_pcg` found the PCG's transforms 4.2 times slower under the estimate at box 128 on the dell. Every toy CPU route plans with the estimate | claimed for the toys' baselines; not measured on a Mac | the hybrid plan's decision 20: Phase 0 times both plans; the CPU routes of `pcg`, `reproject` and `pose` may be weaker than SIMPLE's code by a factor nobody knows |
| 11 | B | **SIMPLE's PCG iterates differ between 1 and 24 threads at box 128,** and its `solve3D` does not reproduce itself at a fixed seed since `0754e25cc` (the symmetry-axis search) (`f32_pcg`, defects found, not fixed) | SIMPLE's own; recorded here because the toy's PCG host route mirrors that code | SIMPLE: Hans. mlx-fortran: the hybrid plan's Phase 1 already compares teams; it must say whether the toy's host route has the same dependence |
| 12 | D | **SIMPLE's port note** (`planned/next_release/apple_silicon_gpu_port.md`, 2026-11-16) plans its own `iso_c_binding` module for mlx-c and the wrapping experiment | superseded in those two steps by mlx-fortran; its hot-spot analysis, gates and code map stand | SIMPLE: a status line in that note that names mlx-fortran as the binding and this note as the division: Hans |
| 13 | B | **The 2D probability tables score pair by pair.** SIMPLE at `211c6a24d`: `simple_eul_prob_tab2D` scores each (particle, class) pair with `gen_posterior_val`; the block kernel `score_block_posterior` has two callers, the dense 3D table and the `state` representatives, where SIMPLE's `prob_table_matrix_scoring_report.md` measured 0.38 to 0.40 and 0.53 of the per-pair cost. The dense 2D table, and the sparse one once it scores most classes, score every particle of a block against the same few references | claimed, 2026-11-29 ([the modes' note](mlxf_modes_and_integration.md), section 4); why SIMPLE's plan left the 2D tables on the per-pair routines was not read. **Toy's measurement, 2026-11-30** (run `mlxf_match2d`, [its report](../completed/mlxf_match2d_preset_report.md); a toy number, not SIMPLE's): on the toy's host route, at 2D rings and bands, 20,000 particles, three processes of ten threads, the block kernel on every class costs more than one particle's own list a block at every share measured up to 50 % (at 50 %: 0.734 against 0.575 s a pass at box 88, 200 classes; 1.551 against 1.350 at box 128; 1.681 against 1.391 at box 88, 500 classes); extended past the measured shares, the two meet at 59 to 66 %; SIMPLE's own crossing is not measured | SIMPLE: Hans or a SIMPLE session, on its `polar_matching_bench`; mlx-fortran: done (the toy's number above) |
| 14 | B | **Host arrays allocated and freed in every pass are cheap on a Mac and expensive on Linux.** The first Blackwell visit (Red Hat 8.10, glibc 2.28, two Xeon 8268): 78 % of the toy's insertion pass with the GPU is spent in the form that inserts nothing, twelve times the M5's seconds; a third of the pass is the kernel handing fresh pages to arrays freed the pass before (806,001 page faults a process, 16,777 with glibc told to keep its memory through `MALLOC_TRIM_THRESHOLD_`, `MALLOC_MMAP_THRESHOLD_` and `MALLOC_TOP_PAD_`, no code changed). In the `insert` workflow at 6 x 8 the CPU route gains more from it (0.726 to 0.577 s a pass) than the GPU route (0.624 to 0.603 s). SIMPLE's per-batch and per-iteration work arrays on Linux nodes most likely pay the same | claimed for SIMPLE, 2026-11-29 ([the visit's report](../completed/mlxf_cuda_blackwell_report.md), finding 2; the plan's Progress, lever 6); measured in the toy only; SIMPLE's code was not read for it | SIMPLE: Hans or a SIMPLE session: one production run on a Linux node with and without the three allocator settings, page faults and system time beside the stage seconds. mlx-fortran: the toys' buffers that could live as long as their object, no decision taken |
| 15 | B | **On a two-socket Xeon host OpenMP past 8 threads a process goes backwards, and the hyperthreads help some CPU routes and hurt others.** The toy's PCG host route takes 55.97 s a pass with 48 threads and 4.361 s with 8 on the same host. From 6 to 12 parts of 8 threads (48 cores, 96 logical): `match` 18.04 to 12.91 s a pass, `insert` 0.726 to 0.542 s, `pose` 14.49 to 21.71 s | Hans's rule for SIMPLE, stated at the visit: 8 threads a job, 10 at most, the remaining cores as more jobs, the hyperthreads counted. Claimed for SIMPLE's own loops: measured in the toys' host routes only, which mirror SIMPLE's code but are not it | SIMPLE: Hans (the rule is his; whether SIMPLE's refinement of a pose slows with the hyperthreads as the toy's does is unmeasured). mlx-fortran: the workflow driver's thread count for a one-process workflow (the Blackwell plan's decision 22) |
| 16 | A | **The screen of shift maps as rows of shifted particles.** Toy: rank 2r, run `mlxf_joint_search` ([its report](../completed/mlxf_joint_search_report.md), "For SIMPLE"): in place of a Fourier-Bessel map a pooled pair, one copy of the particle a shift of the map's grid and one row of every rotation a copy and reference. SIMPLE at `3a4dbfd95`: `gen_shiftmap` and `shiftmap_mode` (`src/main/pftc/simple_polarft_shiftmap.f90`) as `fill_tab_range`'s `finish_particle_map` calls them. On the M5's GPU the screen's stage went from 13.7 to 2.0 s on the window and from 19.6 to 4.4 s on the disk against the toy's host copy of SIMPLE's maps; admitted by what the refinement ends with (the plan's decision 5), not cell by cell | **committed in SIMPLE**, 2026-12-07 (`de5630b5b`; SIMPLE's `polar_shift_rows_and_patch_report.md`, section 7): the dense table's screen is rows for both maps on the CPU, with SIMPLE's own constants (copies at every distinct shift of the grid on `kscreen`, tiles of 16 copies by 32 references through `cgemm`, the 40-nat cuts, the origin weighted as the map's directions, the width budget in the pool's order); 1/2.36 and 1/1.82 of the maps' thread-time on the Dell at a pool of 80, gains 2.14 and 1.43 on the M5; on bgal a screened pair 94 to 102 µs before, 32.7 µs after. Before: claimed, 2026-12-06; *planned* the same day: SIMPLE's `polar_shift_rows_and_patch.md` (one new untracked file, written from this session on Hans's word; it measures first). **No CPU form exists:** the toy has no host route of the rows, and nothing was timed on a CPU. A row is a sum over the band's shells a bin and one inverse transform, about one pair of SIMPLE's block kernel (`score_block_posterior`) without its draw. From the toy's host costs of a map (*derived*; one process of ten threads on the M5, the grids of box 180: construction, mode and width 2.2e-4, 3.2e-5 and 1.7e-4 thread-seconds on the window, 9.6e-4, 2.0e-4 and 1.1e-3 on the disk), a CPU form passes 1.30 only if a row, with its share of the copies and the reductions, costs under 4.5e-6 to 7.6e-6 thread-seconds on the window (43 rows a pair) and under 2.5e-6 to 5.0e-6 on the disk (351 rows a pair), the range being how many maps take a width | none: the device's rows follow SIMPLE's definition in crossing 21's run, which lists where the toy's differ |
| 17 | A | **The search in a cell as a patch of shifted references.** Toy: the same run and report: 81 shifts a quarter of the map's step apart about the cell, every rotation at each, the best node and rotation, a guarded quadratic fit and one more row. SIMPLE at `3a4dbfd95`: `minimize_in_cell` (`src/main/pftc/simple_pftc_shsrch_grad.f90`), a block's searches at once. On the M5's GPU the window's searches went from 11.1 to 5.9 s; on the disk the pass gained 1.10 times and the form is off there. Against the oracle of the cell it finds another rotation than the oracle's in 0.19, 0.05 and 0.04 of the dense searches of three seeds, the toy's alternating search in 0.42, 0.08 and 0.09; its loss is above the oracle's beyond tolerance in 0.24 of the dense searches on every seed, the alternating search's in 0.38, 0.07 and 0.08 | **dropped on the CPU**, 2026-12-07 (`de5630b5b`'s run): a node needs the pair's terms at its own shift, a full-band scan of 51 to 56 µs on the Dell, so the patch cost 7 to 10 times the L-BFGS-B search (gains 0.14 window, 0.10 disk, against 1.30) and ended at another rotation in four cells of five. Its device form stays the held last phase of crossing 21. Before: claimed, 2026-12-06; *planned* the same day in the same SIMPLE plan, whose decision 8 gates the patch by arithmetic before any code. The comparison is with the toy's bounded Gauss-Newton, where SIMPLE runs L-BFGS-B; no CPU form exists and none was timed. A patch is at most 83 evaluations of every rotation on the full band a search | SIMPLE: the device patch, held behind the screen's read on real data (crossing 21). mlx-fortran: none |
| 18 | B | **The screen's width depends on where the map samples the posterior.** SIMPLE at `3a4dbfd95`, `shiftmap_draw`: the standard deviation of the shift in the particle's axes at the physical temperature, over cells that turn with the reference. The rows take the same quantity over shifts that stay in the particle's axes; the two samplings coincide at 14 rotations of 364 on the window. On the toy's synthetic particles the widths differ by 0.139 px in the mean of the absolute difference, against SIMPLE's mean width of 0.350, on the window, and by 0.083 against 0.487 on the disk | claimed, 2026-12-06; measured in the toy only. SIMPLE's `polar_shift_laplace_width.md` (planned, read at `3a4dbfd95`) says that on data the coarse width reads 0.00 for nearly every particle from the second iteration on and acts as a flag. Whether the two forms set that flag for the same particles was not measured | SIMPLE: at the integration, the particles whose `shift_needs_disk` differs between the two widths, on data. mlx-fortran: none |
| 19 | B | **The patch's fit holds the curvature SIMPLE's planned Laplace width asks for.** SIMPLE's `polar_shift_laplace_width.md` (read at `3a4dbfd95`) wants the width from the Hessian of the loss at the optimum on the full band, from a stencil of evaluations. The patch of crossing 17 evaluates the full band at nine nodes a quarter of the map's step apart about its best node and fits a quadratic there | claimed, 2026-12-06; nothing built or measured. The fit is at a rotation of the grid, not at the committed fractional angle (that note's first qualification), and it is the conditional width, not the marginal one (its second) | SIMPLE: Hans, with that note's four decisions. mlx-fortran: none |
| 20 | B | **A width's stage that allocates a call, and the allocator of a desktop app's shell.** SIMPLE at `3a4dbfd95`, `shiftmap_draw` (`src/main/pftc/simple_polarft_shiftmap.f90:699`): three arrays are allocated a call when a width or a draw is taken. The toy's host copy of the maps, the same executable, command and digest at ten threads on the M5: the width's stage costs 1.7e-4 thread-seconds a map, and 5.1e-4 to 6.5e-4 with `MallocNanoZone=0` in the environment (interleaved twice, *measured* 2026-12-06); construction and mode do not move. The Claude desktop app's shell sets that variable; `arun` starts its runs clean | claimed, 2026-12-06; measured in the toy only, and which allocation of the toy's stage is hit was not identified. In SIMPLE's `polar_shift_rows_and_patch.md` as decision 9 (the arrays into the per-thread work, an identical change, recommended) and as a rule for timings on a Mac | SIMPLE: with that plan's read. mlx-fortran: timings from the app's shell start with `env -u MallocNanoZone` |
| 21 | D | **The first class's integration: the polar calculator's dense fill and shift screen.** SIMPLE's plan `mlx_backend_polar_matching.md` (its planned notes, base `3a4dbfd95`; roadmap decision 25): the library behind `USE_MLX` in SIMPLE's build, a device state for `polarft_calc`, the dense rows and the screen as rows on the GPU behind a key that is off by default, transcribed from the toy's glue (`mlxf_toy_polarft_core_mlx`, `_memo_mlx`, `_block_mlx`, `_shiftmap_mlx`) and device modules (`mlxf_toy_polarft_workspace` with `_lifecycle`, `_score`, `_tail`, `_shiftrows`) at the commit the plan pins; the patch on the window (crossing 17's device form) is its held last phase | planned: committed in SIMPLE as `302f78766` with the CPU plan (its six reserved decisions were ruled on 2026-12-06, roadmap decision 26); updated on 2026-12-07 in SIMPLE's working tree for crossings 16 and 17 (the CPU rows its device screen's reference and definition), C7 and memory per part (its decision 29: SIMPLE's calculator owns a part's device budget, Hans 2026-12-07); not run ; committed on Hans's word as `39b91ae44` (after his rebase; base `5bc720ee1`, which replaced `df6812bd8`); the toys' last cross-check ([report](../completed/mlxf_toys_vs_simple_check.md)) found nothing of definition to close in the toys; the map path's guard for a particle without a valid distance (its section 3) added in SIMPLE with a test, the plan's base, citations and decision 18's list updated there (2026-12-07, `45d64a3a0`) | SIMPLE: Hans's read of the plan, then the plan's run in a SIMPLE session. Here: nothing waits. Ranks 2r, 2t and 2v are committed (`b449d00`, `9e01126`). C7 (rank 2u) was delivered on 2026-12-07 ([report](../completed/mlxf_checked_construction_report.md), "For SIMPLE"): `mlx_from_checked` for the upload at the workspace's `new` and the recipe `gpu_usable` for a part's start, so that under `mlx=auto` a part whose GPU is there but whose device state cannot be built can take the CPU route; committed the same day |

## 5. Machines and sites

| Machine | Where | What it can do | Its part here |
| --- | --- | --- | --- |
| M5 Ultra | here | the only Apple GPU here; builds and times everything; 10 fast and 20 slower cores | the master (decision 11): the plans of both repositories' shared work are written here. mlx-fortran's GPU work and timings; the Mac read of every SIMPLE lift. One run at a time, idle for timings; a second flight that needs a Mac GPU goes to the M2 |
| dell2 | here | Linux, 16 cores of three kinds, no GPU, agent runs only; builds mlx-fortran on MLX's CPU device; compiles CUDA sources | SIMPLE lifts (now `rec_slabs`); the toys' host-route work that needs no GPU (a catch-up); the static gate |
| dell | here | Linux, 24 cores, no GPU; Hans's production machine with SIMPLE's data | SIMPLE runs whose bars are its own (now `f32_pcg`); an outlier for mlx-fortran's float-sensitive tests |
| M2 Ultra | at work | a second Apple GPU; runs Claude and Codex | a collaborator: the second Mac GPU, so mlx-fortran's second GPU flight (decision 6); the second architecture of every mlx-fortran result and its half of the hybrid batch's phases; the hybrid plan was first written there and is written on the M5 from here on |
| three Linux machines with Blackwell GPUs | at work | CUDA on PCIe cards | rank 5, Part C; what the seam's bytes cost over PCIe; later, SIMPLE on NVIDIA |
| a fourth Linux machine | at work | testing | a collaborator as Hans assigns it; by its kind, a second CPU-only Linux for SIMPLE lifts, should the dell be busy |
| two laptops | with Hans | Claude and Codex | a reserve: plans, reviews and documents; no timing and no gate rests on them |

Two sites write the same repositories, through Hans's pushes and pulls. The first conflict came on the day this
note was written (two history entries of one morning). What follows from it is decision 11: the M5 is the
master, and the other machines are collaborators that Hans assigns as he sees fit.

## 6. Decisions

Decisions 6 and 11 are ruled (2026-11-29) and say so; the others are recommended. Never renumbered.

1. **The division of section 2 stands,** with its test for new work. Alternative: let the toys' CPU routes grow
   into the place where SIMPLE's CPU code is optimized. *Recommended: no.* A toy's arithmetic, compiler flags
   and data are not SIMPLE's, and of three claims made from toys this week one carried.
2. **A toy's number is never a floor in SIMPLE.** A lift's plan measures its premise in SIMPLE before launch, as
   `rec_slabs` did with its Mac pre-read (its decision 15), and tags every floor it takes from a prototype as
   *derived*, with a margin. Both plans in flight already do this; the decision makes it the rule.
3. **Every statement about SIMPLE's code in an mlx-fortran report is a crossing.** It names the SIMPLE routine and
   the SIMPLE commit it was read at, enters the ledger as *claimed*, and is called a finding only once SIMPLE has
   measured it. A statement that names no routine does not go into a report.
4. **The ledger becomes a file with a check.** Section 4 moves to `AI_notes/notes/planned/simple_crossings.md` (beside
   the Apple questions, which have the same shape: numbered, with a state), and rule `crossings` of
   `scripts/check_rules.py` holds its numbering unbroken and its states to the vocabulary, with a planted
   violation shown to fail. SIMPLE's own note of the division (ruled, section 10) points to it. Until the ruling,
   section 4 is the ledger.
5. **A catch-up is triggered, not remembered.** `scripts/toy_mirror_drift.sh` (new) lists the SIMPLE commits since
   the pin that touch a mirrored module, from a SIMPLE checkout when one is beside the repository; it is a tool
   for the start of a toy run and for this ledger, not a gate (CI has no SIMPLE). A catch-up runs with the next
   toy run that touches the class, and at the latest before rank 4 takes that class.
6. **At most two runs in flight per repository** (ruled by Hans, 2026-11-29: "Two flights per repo at once is
   manageable"; recommended had been two lifts in all). In SIMPLE a third lift waits for a commit: a lift is
   closed by Hans's commit after a Mac read, and that, not machine time, is the narrow place. Crossings 1 and 3
   fill SIMPLE's two places today. In mlx-fortran two runs may be out at once, on two machines, and they never
   write the same files. Two that both need a Mac GPU take the M5 and the M2 (Hans, the same day: "if we need
   two flights that use Mac GPUs we have the M5 master and the M2 at work"); the M2's run is started and
   fetched by Hans at work.
7. **The Mac read of a lift goes first in the M5's queue,** ahead of mlx-fortran's timing runs. It is short (a
   scratch copy, a Release build, one benchmark table), it releases a SIMPLE commit, and that commit is what the
   toys mirror next. It runs as its own one-phase run on the M5, from the command list the lift's report ends
   with.
8. **Toy first, or SIMPLE directly.** Toy first when the toy already holds the loop and the new form will be the
   toy's comparator too (the slabs: the device pull reproduces that loop's bits). SIMPLE directly, from a
   standalone prototype, when the form matters to SIMPLE's CPU code alone (the float32 partial sums). The
   one-pass gather was the first kind and was rightly tried in the toy; it is also why the toy is tried first:
   it failed cheaply.
9. **After a class is integrated, its kernels are still developed in the toy.** The toy keeps the oracle, the
   graph twin, the CUDA source and the multi-process timings; SIMPLE's copy of a device module changes only by a
   crossing of kind D from the toy. SIMPLE's host class stays SIMPLE's, and its changes come back as kind C. So
   after rank 4 each class has two ledger commits, the toy's and SIMPLE's, and a difference between them is
   either a listed crossing or a defect.
   *Superseded on 2026-12-05 by roadmap decision 22:* after a class is integrated its GPU code is developed in
   SIMPLE, where the CPU form of a new device form and its read on real data are written; the toy is not
   extended.
10. **What must be true before rank 4 takes a class,** once Hans lifts the hold: its kept GPU form and its host
    route are delivered and committed; the connected hybrid benchmark has run and ranks the class's stage; no
    catch-up of the class is open; no lift in flight edits the SIMPLE files of that class; the seam's bytes per
    part are measured on the Mac. The classes go in the order of their stages' seconds in the connected CPU pass.
11. **The M5 is the master, and a plan has one writing site** (ruled by Hans, 2026-11-29: "We are writing the
    hybrid plan from here on the M5. I will treat this machine as the master but will use the others as
    collaborators as I see fit"). Plans, the ledger and the roadmap are written in the M5 session. Another
    machine collaborates on what Hans assigns it: it reads the plan, does its part, and its points and results
    come back through Hans, as the M5 session's four points on the hybrid plan went the other way. Each site
    pulls before it starts and leaves its work committed or named. History entries of one day from two sites
    are both kept, the later first. Measurements carry their machine in the file name (`benchmarks/M2_...`,
    `benchmarks/M5_...`).
12. **The reserve is for words.** Which machine collaborates on what is Hans's call (decision 11). The laptops
    and any machine that is not in a plan's measurement matrix may draft, review diffs and write documents; they
    build nothing that is judged and time nothing.

## 7. The order of work across both repositories

Each step names its repository, its machine and what releases it. Steps on different machines run at once.

| Step | Repository | Machine | What | Released by | Done when |
| --- | --- | --- | --- | --- | --- |
| 1 | SIMPLE | dell2 | `rec_slabs` ends: the production caller, the documents, the report | running | its report exists and the dell2 tables are in it |
| 2 | SIMPLE | dell | `f32_pcg`: Hans rules the fence stop and the tolerance; the run resumes at Phase 4 or ends at Phase 3 | Hans | resumed, or its report written for Phases 0 to 3 |
| 3 | mlx-fortran | M2 | the hybrid batch, Part A, the M2's half: Phase 0 with decision 20's two plans | Hans's ruling of this note and of the hybrid plan's amendments | the M2's profiles and spreads in the plan's Progress |
| 4 | SIMPLE | M5 | the Mac read of `rec_slabs` (its decision 12), then Hans's commit | step 1 | SIMPLE holds `insert_planes_batch`, or the lift is dropped; crossing 1 closed |
| 5 | mlx-fortran | M5 | the hybrid batch, Part A, the M5's half; then the hold | step 4 (the M5 is free) | the hold's rulings: the insertion to PCG mapping, decisions 19 and 20, the two bars |
| 6 | mlx-fortran | dell2 (done on the M5, 2026-12-02, as dell2 went to another plan) | the catch-up of crossings 2 and 9: the toy reconstructor's batch entry in SIMPLE's form, the pin moved (run `mlxf_catchup`, `c4b6c88`) | step 4's commit; dell2 free after step 1 | rule `mirror` holds at the new pin; the host route's bytes are the plane by plane loop's; the M5 confirms the device pull's identity |
| 7 | SIMPLE | M5 | the Mac read of `f32_pcg`'s adopted areas, then Hans's commit | step 2's end; the M5 between two mlx-fortran runs | crossing 3 closed |
| 8 | mlx-fortran | M5 and M2 | the hybrid batch, Part B: the connected benchmark | steps 5 and 6 | the plan's Phase 3 exit, on both machines |
| 9 | mlx-fortran | M5 and M2 | the hybrid batch, Part C: the optimizations the connected profile ranks, under their bars; the report | step 8 | the plan's Phase 4 exit |
| 10 | mlx-fortran | a Blackwell machine | rank 5, Part C | Hans at work; nothing above | its plan's acceptance |
| 11 | SIMPLE | Hans | the review that lifts rank 4's hold | steps 9 and 10 | a SIMPLE plan for the first class, by decision 10's order |

What this order buys: the M5 does the short Mac read before the long hybrid runs, so SIMPLE's commit of the slab
entry exists before the connected benchmark builds its insertion on it; the M2 and dell2 are never idle while the
M5 is the narrow place; and no lift starts while two are open.

## 8. Not in this note

Any edit of SIMPLE. The design of the integration (rank 4's plan, in SIMPLE, by SIMPLE's rules). A change of the
toy policy's text before the ruling. A package, a submodule or a vendored copy shared by the two repositories. A
rule about how Hans commits or pushes. The decisions inside the two SIMPLE runs, which are their plans' and
their rulings'.

## 9. Files

This change, in mlx-fortran:

| File | What |
| --- | --- |
| `AI_notes/notes/planned/mlxf_simple_crossings.md` | this note (new) |
| `AI_notes/notes/completed/mlxf_hybrid_workflow_batch.md` | its decisions 15 to 20 and the evidence of the M5 session |
| `AI_notes/notes/planned/mlxf_roadmap.md` | rank 2k's row; a row for this note |
| `AI_notes/notes/README.md` | this note's row; the hybrid plan's row |
| `AI_notes/history/2026-11.md` | the entry |

On the ruling, in mlx-fortran, as one change: `AI_notes/notes/planned/simple_crossings.md` (new, section 4 moved),
rule `crossings` in `scripts/check_rules.py` with its planted violation, `scripts/toy_mirror_drift.sh` (new),
section 5 of the toy policy (a toy run starts with the drift listing; a report's "For SIMPLE" section), a line
in `CLAUDE.md` under "Where the decisions are", and the machines of section 5 in the skill `mlxf-agent-runs`.

In SIMPLE: SIMPLE's own note of the division, drafted on 2026-11-29 on Hans's instruction as one untracked file,
`AI_notes/notes/completed/mlx_fortran_division_of_work.md` (it states SIMPLE's half with nine decisions
of its own and points to the ledger here). Hans's or a SIMPLE session's: that note's index row; the status line
of crossing 12; the crossing's number in
each lift's report.

## 10. What only Hans can settle

Open:

- `f32_pcg`: resume it at Phase 4 or end it at Phase 3 (step 2). Four of its five areas have not run. Hans is
  looking into it (2026-11-29).

Settled by Hans on 2026-11-29:

- Where SIMPLE keeps its half of this division: "own note, written to the SIMPLE repo". Drafted there the same
  day, untracked, for his read (section 9).
- Who writes the hybrid plan: the M5 session, and the M5 is the master (decision 11). What the fourth Linux
  machine and the laptops take is assigned by Hans case by case.
- Decision 6's number: two runs in flight per repository.

## Progress

- 2026-11-29, M5 session, at `1408fda`: written after reading SIMPLE at `0267ace9e`, its two plans in flight
  (`batch_threaded_plane_insertion.md`, `float32_kernels_and_pcg_precond.md`), the mirrors of their runs, its port
  note of 2026-11-16, the roadmap, the toy policy and the hybrid plan. Twelve crossings found and listed; the
  drift of crossing 9 read from SIMPLE's history between the pin and its head. Nothing in SIMPLE was changed, no
  run was touched, nothing was built or timed for this note.
- 2026-11-29, M5 session, later the same day: Hans's rulings entered (decisions 6 and 11; SIMPLE's own note;
  section 10). He is reading the other decisions and looking into `f32_pcg` himself. SIMPLE's note is not
  written.
- 2026-11-29, M5 session, after Hans's "Yes, draft it in the SIMPLE checkout as an untracked file": SIMPLE's
  note drafted (`mlx_fortran_division_of_work.md` under SIMPLE's planned notes, one new file, nothing else in
  SIMPLE touched); the M2 entered as the second Mac GPU for a second mlx-fortran flight (decision 6).
- 2026-12-02, M5 session: crossings 2 and 9 delivered in the working tree by run `mlxf_catchup` on the M5 (the
  plan's decision 31 moved it from dell2; [report](../completed/mlxf_toy_catchup_report.md)), rebuilt at the read,
  committed in `c4b6c88`. The toy keeps the PCG's density statistics serial, so that `end_accum` does not
  depend on the team; the order-preserving assembly of the hybrid plan's decision 2 is offered to SIMPLE as a lift,
  for SIMPLE's plan to measure there. Two costs of SIMPLE's forms were measured on the toys' CPU route (three
  processes of ten threads, `size=bench`) and are noted for SIMPLE, whose own sizes may rank them otherwise: the
  slab rule against the toy's former fixed slabs of 8 layers along the last index (`insert` 1.13 times as long),
  and the posterior draw's exponential of every rotation against one taken inside the cut only (`match`'s table
  fill 1.09 times as long).
- 2026-12-06, M5 session: crossings 16 to 19 entered from run `mlxf_joint_search` (rank 2r), all as claimed:
  two lifts (the screen as rows of shifted particles, the search as a patch of shifted references) and two
  findings (the width's sampling, the patch's fit and SIMPLE's planned Laplace width). SIMPLE was read at
  `3a4dbfd95`; nothing in SIMPLE was changed. Neither lift has a CPU form: the thresholds in crossing 16 are
  derived from the toy's host costs and are not floors for SIMPLE.
- 2026-12-06, M5 session, after Hans's read of the run (roadmap decision 23): the lifts of crossings 16 and 17
  go into one SIMPLE plan that measures in SIMPLE first and builds only what clears 1.30 there ("Measure in
  SIMPLE, build what clears 1.30"), drafted from this session as one new untracked file in SIMPLE ("This
  session, as one new untracked file in SIMPLE"). Crossing 18: the device route uses the rows' widths, and the
  particles whose choice of disk or window differs are counted on real data at integration ("Use the rows'
  widths and count the flips"). Integration (kind D) takes the screen first and the patch after the screen's
  read; before its plan, how SIMPLE's build takes the library is decided.
- 2026-12-06, M5 session, later: SIMPLE's plan drafted (`polar_shift_rows_and_patch.md` under SIMPLE's planned
  notes at `3a4dbfd95`, one new untracked file, nothing else in SIMPLE touched): crossings 16 and 17 planned.
  Crossing 20 entered (a finding): the slower base timing at the read was the app shell's `MallocNanoZone=0`,
  and SIMPLE's `shiftmap_draw` allocates a call when a width is taken.
- 2026-12-06, M5 session, on Hans's "Yes, write it": the first integration is planned (crossing 21, kind D):
  `mlx_backend_polar_matching.md` under SIMPLE's planned notes at `3a4dbfd95`, one new untracked file, nothing
  else in SIMPLE touched. Decision 10's conditions as they stand for this class: the kept device forms and the
  host route are delivered but not committed (the working tree of rank 2r's result; the plan pins the commit
  that will hold it); the connected benchmark has ranked the stage (the workflow `match`); no catch-up of the
  calculator or the fill is known at `3a4dbfd95`; one lift in flight edits the class's SIMPLE files
  (`polar_shift_rows_and_patch.md`, crossings 16 and 17), so the plan's seam phases wait for it; the bytes per
  part are not measured yet, and the plan measures them itself in SIMPLE on the Mac, which is where decision 20
  of the roadmap wants them measured. Decision 9 is marked superseded (roadmap decision 22).
- 2026-12-06, M5 session, after Hans's walk-through of the plan's reserved decisions (roadmap decision 26):
  crossing 21's plan pins nothing of this repository (SIMPLE follows `main` or a named local checkout), links
  Homebrew's MLX on a Mac, and chooses the route by `mlx=no|yes|auto`. Decision 10's first condition therefore reads: the
  kept forms are on `main`, and the transfer's ledger names the commit the run built from.
- 2026-12-06, M5 session, after the commit of the batch (`b449d00`) and rank 2v: what crossing 21's Phase 1
  takes from here is proved by `scripts/check_fetched.sh` (a source directory built as it is, refreshed at
  every build, the commit named by the library). Its exit "the configure names the commit built" reads the
  package's `mlxf_SOURCE_COMMIT` and `mlxf_SOURCE_DIRTY`; a part's log and a BENCH record take
  `mlxf_build_description()`, which is the linked library's own and is right after a refresh too.
