# The workflow `match` at 2D sizes: the dense fill, the keyed prefix and the classic reductions on a bank of classes (run `mlxf_match2d`, on the M5 Ultra)

Status, 2026-11-30: delivered by run `mlxf_match2d` ([report](mlxf_match2d_preset_report.md)), rebuilt and
merged into the checkout by the M5 session and committed in `332c642`; Progress holds every phase. Before that, 2026-11-29: planned; ruled as recommended by Hans, 2026-11-29 ("Rule as recommended"), every decision of section 3. Drafted the same
day on the ruling of decision 5 of [the modes note](../planned/mlxf_modes_and_integration.md); committed in `afae8d1` and
launched the same evening on Hans's go. Run `mlxf_match2d` on the M5 Ultra (30 cores, 103.1 GB,
the only GPU and the only machine that builds the library), one run at a time, on a quiet machine. Base: the
commit that holds this plan (the run pins its hash in Phase 0); the draft was checked against `11449a4`, and after
the merge `e52746a` of the same evening (the Blackwell session's branch, which changed `scripts/run_workflow.sh`
and `scripts/run_parts.sh` among the files named here) the launcher's lines cited below were read again. The
launch's base is `afae8d1`, which holds this plan and also the Blackwell follow-up's changes to the launcher (a
series file and a seed per mode, the key `one_nthr=`) and to `scripts/workflow_summary.py` (no `--within-spread`);
the two places below that depend on them were corrected at the launch: the launcher's line number in section 2
and the series file's name in decision 10. SIMPLE is
read at `211c6a24d` with `git -C ~/src/SIMPLE show 211c6a24d:<path>` only and never edited; this plan mirrors no
SIMPLE name, so the mirror ledger's pin (`28c753993`) does not move. Supersedes: none. Roadmap rank 2l. Depends on:
- the workflow framework and the workflow `match` (validated: yes, runs `mlxf_workflows_a` and `mlxf_workflows_b`,
  `completed/mlxf_cpu_gpu_workflows_a_report.md`; `mode=agree` passes at `size=small`);
- the polar calculator's reference lists and pair-list kernel, `set_block_refs` and `set_block_pairs` (validated:
  yes at 3D sizes, `completed/mlxf_kernel_k3_report.md`; **not validated** at a ring of 256 or 384 bins against a
  bank of 100 to 500, which Phase 0 checks before anything is built);
- the classic reductions and their batch owner `strategy3D_batch` (validated: yes at the fixture's and the
  benchmark's 3D sizes, `completed/mlxf_kernel_k7_report.md`; not at 2D sizes, Phase 0);
- `bench_polar_table` with its case file, suites `accuracy` and `time` (validated: yes; the case file is the run's
  own scratch file, not in the tree).

## 1. Why

`solve2D` searches with the polar calculator the toys mirror, against a bank of `ncls` class averages (100 to
500) on a downscaled box. Every number the toys hold was measured at 3D sizes: 2,500 to 10,000 references a half,
182 angular bins, 61 shells. At 2D sizes the bank fits one reference tile, a row is short, and the host's work per
block and the tail weigh more; nothing says how the kept forms behave there. The modes note derives from 3D
rates that scoring the whole bank and selecting afterwards beats the pair-list kernel when a particle needs more
than 7 % of the bank (its decision 1), and says the ratio must be measured at 2D sizes (its decision 5). This run
measures it, on code that exists: no new toy class, no kernel, no change of a toy's arithmetic.

What comes out: a table of the workflow `match` at twelve 2D sizes, CPU route beside GPU; the same for five ways
of filling a row (section 3, decision 4); the crossover of decision 1 at those sizes; and, on the toy's host
route alone, how the block kernel on every class compares with scoring each particle's own list, which is the
question of crossing 13.

## 2. Contract

- **Where the code lives:** `src/test/bench/`, `src/test/framework/mlxf_test_defs.f90` and `scripts/` only. No
  file under `src/core/`, `src/defs/` or `src/test/toys/` changes: every form is driven through public
  procedures the toys have (`eul_prob_tab`, `polarft_calc%score_block_posterior`, `set_block_pairs`,
  `submit_block`, `collect_block`, `strategy3D_batch`). A toy that refuses a call the forms need is a stop.
- **What it follows in SIMPLE** (read, not mirrored): the ring size `magic_pftsz` (`simple_magic_boxes.f90`), the
  mask's default (`simple_parameters_phases.f90`), the 2D band `[max(2, index(hp)), index(lp)]`
  (`simple_refine2D_strategy.f90`), the resolution schedule `mskdiam2lplimits_refine2D`
  (`simple_solve2D_controller.f90`), the bound of the sparse 2D fill `nrefs_bound = max(2, min(ncls,
  nint(ncls (1 - neigh_frac))))` and its keyed order with the previous class last
  (`fill_tab_prob_neigh_range` in `simple_eul_prob_tab2D.f90`).
- **The integration owner in SIMPLE,** for the SIMPLE plan that may follow: the fills of `simple_eul_prob_tab2D`
  and the particle loop of `simple_strategy2D_matcher`. Nothing here touches them.
- **What is judged:** that the two routes agree at the new sizes (`mode=agree`), that each form's rows are the
  dense table's rows at the pairs it keeps, that the kept sets and the reductions' choices are exactly the
  rule's; the calculator against its oracle at the four new geometries. Times never pass or fail a gate.
- **Off-state invariant:** with `size=bench` or `size=small` and no key `form`, `bench_workflow` reads the keys
  it read, runs what it ran and writes the records it wrote: Phase 0 records `match` at `size=small` in both
  modes and under `mode=agree`, and every later phase reproduces the agreement's numbers bit for bit and the
  ratios within the frozen spread. `scripts/run_workflow.sh` without `form=` writes the same series files.
- **Not part of it:** the shift searches, the in-plane quadrature, the class averager, any 2D strategy class,
  any measurement of SIMPLE.

### What the check found (2026-11-29, at `11449a4` and SIMPLE `211c6a24d`)

1. **The sizes are a table.** `WORKFLOW_SIZES(12)` in `mlxf_test_defs.f90` holds one row per (workflow, size):
   box, work count, batch, references a half, `pftsz`, `kfrom`, `kto`. `match` has `small` (box 64, 18,000
   particles, 1,000 references, 72 bins, shells 2 to 25) and `bench` (box 160, 6,000 particles, 2,500 references,
   182 bins, shells 2 to 62). A size is found by name (`size_index`); `run_workflow.sh` accepts the literal
   `bench|small` (its line 56 at `afae8d1`) and `workflow_summary.py` groups by (workflow, size, parts, threads) with the size
   as free text.
2. **The GPU's tile plan is two constants,** `WORKFLOW_MATCH_BT` = 64 and `WORKFLOW_MATCH_RT` = 250; a GPU block is
   a whole half of the part at `size=bench` and at most 128 particles at `size=small`. The CPU route scores blocks
   of `PFTC_BLOCK_NB` = 16.
3. **The workflow reaches the posterior fill only.** `match` drives `eul_prob_tab`; the reductions are reached by
   `bench_polar_table suite=classic` and the list fills by `suite=neigh`, on the MLX backend at 3D case
   geometries.
4. **No mask over the dense table exists, and none is needed in a toy:** `batch_entries` hands the whole table to
   the caller (`dists(nrefs, n)`, `irots(nrefs, n)`), and a keyed prefix is a selection the caller makes.
   `eul_prob_tab%set_candidates` is a list for the shift maps and does not restrict a fill.
5. **A particle's own list has two forms in the calculator:** `score_block_posterior` with a reference list (both
   backends, one list per block) and `set_block_pairs` (the pair-list kernel, GPU only). The toy has no per-pair
   host routine; `eul_prob_tab_neigh` covers lists by blocks whose list is the union of its particles' lists.
   **differs** from what a keyed prefix needs: cone lists of neighbouring particles overlap, keyed prefixes do
   not (the union of 16 prefixes of 5 % is 56 % of the bank, *derived*: 1 - 0.95^16), so the host's form here is
   a block of one particle with its own list.
6. **2D geometry, *derived* from SIMPLE's code** (the run re-derives it in Phase 0 and records the arithmetic):

   | Box (2.67 A a pixel) | Mask radius | `pftsz`, rotations | Mask diameter | Band at `lpstart` | Band at `lpstop` |
   | --- | --- | --- | --- | --- | --- |
   | 88 (`MINBOXSZ`) | 40 | 128, 256 | 219 A | 18.25 A: shells 2 to 13 | 8 A: shells 2 to 29 |
   | 128 | 60 | 192, 384 | 326 A | 20 A: shells 2 to 17 | 8 A: shells 2 to 43 |

   The mask radius is `round2even((box - 6) / 2)`; `pftsz` is the magic size nearest pi times it; `lpstart` =
   min(max(mskdiam / 12, 15), 20), `lpstop` = min(max(mskdiam / 22, 6), 8); a shell index is
   `nint(box x 2.67 / lp)`. A narrower user mask gives a smaller ring; these are the default mask's.
7. **Correctness at a new geometry has a judge already:** `bench_polar_table suite=accuracy` holds 64 particles
   against 1,000 references of the case file's geometry to the oracle's rows (`polar_memo_rows`).
8. **No reference cost per thread exists for SIMPLE's 2D fill.** `match` prints its `reference fill_tab` line at
   box 160 only, and the summary then says none is in hand. That stays true here.

## 3. Decisions and rulings

Numbered, never renumbered. Ruled as recommended by Hans on 2026-11-29 ("Rule as recommended"), all twelve; each
keeps its recommendation's wording, and "*Recommended*" below now reads "ruled".

1. **Twelve sizes, as rows of the table.** `<box><l|h><ncls>` for box 88 and 128, the band at `lpstart` (`l`) and
   at `lpstop` (`h`), and 100, 200 and 500 classes: `88l100`, `88l200`, `88l500`, `88h100`, ..., `128h500`, with
   finding 6's rings and bands. A row, not a key, because the summary and the series files then need no change
   for the size. *Recommended.* Alternative: four sizes and a key `ncls=`; it saves eight rows and costs a new
   field in every script that groups records.
2. **The particle count is fixed by a rule, before a timing is read.** One count for all twelve sizes, the largest
   of 20,000, 60,000 and 200,000 at which, on `128h500` at three parts of ten, a part's peak footprint is at most
   8e9 bytes and a CPU pass takes at most 60 s (*guessed* rule; 200,000 is SIMPLE's `NSAMPLE_DEFAULT_2D`).
   Estimated before the run: a particle's memo is 2 nk (`pftsz` + 1) complex numbers, 130,000 bytes at box 128's
   upper band (*derived*), so 60,000 particles are 7.8e9 bytes over all parts. *Recommended:* the rule as
   written; the count is frozen in Phase 0.
3. **The GPU's tile plan at 2D sizes is frozen from a sweep at one process.** The reference tile is the bank (`rt` =
   `ncls`); the particle tile is the best of 64, 256 and 1,024 on `88h200` and `128h200` by `bench_polar_table
   suite=time`, and the block the larger of the half and a cap chosen with it. Two constants beside the existing
   two; the 3D sizes keep theirs. Frozen in Phase 0, before the table. *Recommended.*
4. **Five forms of a row, behind one key `form=` of the bench** (alternatives live in the benchmark; `dense` is the
   default and today's code path):

   | `form=` | What is scored | What follows | SIMPLE mode it stands for |
   | --- | --- | --- | --- |
   | `dense` | every class, by the block fill | the table as it is | 2D `prob` |
   | `prefix` | every class, by the block fill | on the host, per particle: the keyed order, the previous class last, the first `bound` kept, the rest invalid | 2D `prob_neigh`, 3D `snhc` |
   | `pairs` | the same kept pairs only: on the GPU the pair-list kernel (`set_block_pairs`), on the host a block of one particle with its list | nothing | the same modes as they run today |
   | `greedy` | every class, by `strategy3D_batch` | the best pair | 2D `greedy` |
   | `shc` | every class, by `strategy3D_batch` | the least rank that improves on the previous class | 2D `snhc` after the annealing, 3D `shc` |

   `bound` = max(2, nint(`ncls` x `keep` / 100)) with the key `keep=` (percent; required by `prefix` and
   `pairs`, refused by the others). The keyed order is the order of the variates `polar_keyed_u(seed, particle,
   class)`; the previous class is `1 + mod(7 i + seed, ncls)`, as `suite=classic` has it. *Recommended.*
5. **On the host, `prefix` is not timed as a form of its own.** A CPU that needs half the classes scores half; the
   CPU side of both `prefix` and `pairs` is the host's `pairs`. The host's `dense` at the same size is in the
   table beside it, which gives the toy's answer to crossing 13: at which `keep` the block kernel on every class
   is cheaper than a particle's own list (*guessed* before the run: between 40 and 55 %, from SIMPLE's recorded
   0.38 to 0.53). It is a toy number and is entered in the ledger as such. *Recommended.*
6. **What is run** (each line one `run_workflow.sh` setting: both modes, two invocations, the launcher's own
   third when the spread asks):
   - T1, the sizes: `dense` at all twelve sizes, three parts of ten;
   - T2, the forms, three parts of ten: `prefix` at `keep=50`, `greedy` and `shc` at the four sizes with 200
     classes; `pairs` at `keep=` 5, 10, 25 and 50 at `88h200`, `128h200` and `88h500`;
   - T3, the split: `dense` and `pairs` at `keep=10` on `88h200` and `128h200`, at one part of thirty and six
     of five, one invocation each;
   - the scaling rows the summary's flag needs (one part, 1 and 10 threads, CPU) at `88h200` and `128h200`.
   48 settings; a pass is seconds. *Recommended.* The table is not widened during the run; a row that fails
   keeps its status.
7. **The crossover is read from T2 by a rule fixed here.** At a size, it is the `keep` at which the GPU's `pairs`
   pass takes as long as its `dense` pass, by linear interpolation between the two measured `keep` values that
   bracket it; "below 5 %" or "above 50 %" when none do. It is written into the modes note's decision 1 beside
   the *derived* 7 %. *Recommended.*
8. **Agreement, per form, under `mode=agree`** (which gains the keys `form` and `keep`):
   - `dense`: today's check, at the new sizes;
   - `prefix`: both routes keep the same set, which is the set an independent sort of the oracle's variates
     gives (*exact*); the kept rows are the dense rows (the same bits on one route);
   - `pairs`: each listed pair's entry against the dense table's entry of the same route within the row bound,
     and the routes against each other as `dense`;
   - `greedy` and `shc`: the two routes' choices equal under K7's rule for near-ties (`POLAR_PEAK_NEAR`,
     `POLAR_SHC_NEAR`, at most 1 % of the decisions).
   The row bound is the frozen `2 x POLAR_ROW_FACTOR x POLAR_FIXTURE_ERR_CPU` (4.8e-7, *measured* at 3D sizes).
   If `dense` on unchanged code exceeds it at a 2D size in Phase 0, the bound for the 2D sizes is twice Phase 0's
   largest error (*measured*), frozen there, before any form exists. *Recommended.*
9. **The oracle at the four geometries, on unchanged code.** Phase 0 runs `bench_polar_table suite=accuracy` with
   a case of each geometry of finding 6 and holds it to the suite's own frozen ceiling. A geometry that fails is
   a stop: the forms are not measured on a calculator that is wrong there. *Recommended.*
10. **The launcher and the summary carry the form.** `scripts/run_workflow.sh` accepts the twelve size names and
    the keys `form=` and `keep=` for `match` (arguments, never environment variables), passes them through, and
    names the series file `<workflow>_<size>_<form>[<keep>]_<mode>.tsv` (corrected at the launch: the base's
    launcher keeps a table per mode, `<workflow>_<size>_<mode>.tsv`, which stays the name without `form=`); the
    record carries a line `form`, and
    `workflow_summary.py` adds it to a setting when it is present, so that records without it group as before.
    *Recommended.*
11. **Every form stays in the bench.** They are a measurement's keys, not second code paths of a toy, so the 30 %
    rule does not judge them; what the rule would judge (a masked fill in a toy, a 2D strategy class) is not built.
    *Recommended.*
12. **No CTest entry, no new sub-suite.** The budget stays 13. The checks of decision 8 run under `mode=agree` by
    hand and in the run's phases, as the workflows' do. *Recommended.*

**Defaults taken without a question:** the seed, the pool of 64 rings, the weights and the noise of `match` as
they are; one block in flight; `passes=9`; the launcher's spread rule (`WORKFLOW_SPREAD` 0.023); Release for every
timing, `MLX_ENABLE_TF32=0`; a file the table does not name may be added under `src/test/bench/` when a file
passes the size rule (a submodule of the bench, named in Progress).

## 4. Not in this plan

- A 2D toy class (`strategy2D_*`, `eul_prob_tab2D`), a mask or a prefix inside `eul_prob_tab`, a kernel, a fused
  form, a change of a toy's arithmetic or of a tile's layout.
- The shift searches, the seed search, the in-plane quadrature, the class sums (the modes note's decisions 6 and
  7).
- The correlation objective at 2D sizes; shifts; states.
- Any measurement of SIMPLE, any SIMPLE source change, any wrapper, any file under `src/core/`, `src/defs/` or
  `src/test/toys/`, a CTest entry, production data.
- The other workflows' sizes.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts; `match` at `size=small` in both modes and under `agree`, twice; decision 9 at four geometries; the pair-list kernel and the reductions at 2D geometry (finding 5, the header's "not validated"); decisions 2 and 3 frozen |
| 1 | new rows and script acceptance; behaviour-preserving for the old sizes | the off-state invariant; `mode=agree` with `dense` at `88h200` and `128h500`; T1 |
| 2 | new benchmark code: the forms | decision 8 per form at `88l100` and `128h500`; six planted violations fail; the off-state invariant |
| 3 | measurement | T2, T3, the scaling rows; decision 7's crossover per size |
| 4 | documents; the last gates | the report; the gates below; `git status` shows file-table paths only |

Every phase that changes code ends with Debug and Release built from scratch (`./compile_debug.sh`,
`./compile_clean.sh`) with no warning, the fast gate 13 of 13 in both, `scripts/check_tree.sh` passing, and
`scripts/restyle_fortran.py` and `scripts/format_use_blocks.py` run on every Fortran file touched. The unit
areas keep the counts Phase 0 finds. Nothing else is built while a step is timed; a timed step starts on a
one-minute load of at most 4, with `uptime` in Progress.

## 6. Acceptance

**Exact gates:** the kept set of `prefix` and the list of `pairs` (decision 8); the previous class last; `bound`
for every `ncls` and `keep` of decision 6 and for the corner `keep=1` at 100 classes (bound 2); the kind of every
invalid entry; a refused key or combination stops with its message (`form=greedy keep=5`, `form=pairs` without
`keep`, a `form` at a 3D size other than `dense`); the off-state invariant; the counts of section 5.

**Inexact gates:** the row bound of decision 8; K7's near-tie shares.

**Planted violations,** each shown to fail its named gate in a scratch copy and then removed, the failing check
named in Progress: `bound` computed with `int` for `nint` (the bound gate); the previous class left in its keyed
place (the order gate); the prefix taken from the order of another particle (the kept-set gate); a `pairs` list
shifted by one particle (the entry gate); the mask writing 0 for the invalid kind (the kind gate); `keep` read
and unused in `pairs` (the list gate, at `keep=5` against `keep=50`).

**Hypotheses, reported with their numbers:**
- H1: the GPU's dense fill scores more pairs a second at 2D sizes than the 3.0e7 of the 3D benchmark, by less
  than the ratio of a row's work (*derived* ceiling: 61 x 364 over 28 x 256 = 3.1 at `88h`; *guessed* that the
  host's share and the tail keep it under 2).
- H2: the crossover lies between 5 and 15 % at every size measured (*derived* 7 % at 3D rates).
- H3: `prefix` costs under 5 % more than `dense` on the GPU route (*guessed*).
- H4: three parts gain nothing on one for the GPU's `dense` (one process saturates the GPU at 3D sizes,
  *measured*); at 2D sizes the host's share may let parts gain (*guessed*: under 1.5).
- H5: decision 5's host crossover lies between 40 and 55 % (*guessed* from SIMPLE's record).

**Reported, not gated:** every time, rate and ratio; a part's footprint and MLX peak; the stages' shares
(`memoize_ptcls`, `fill_tab`, `assign`); the near-tie shares; the spread of each setting.
**Reserved for the maintainer:** whether a keyed order may replace the thread's random stream in SIMPLE's 2D
`snhc_smpl` (the modes note's decision 3); what SIMPLE does with decision 5's host number.

## 7. Common rules and stop conditions

- No file outside the table apart from the default of section 3. No tolerance, bound, count or tile plan changed
  after it is frozen. A failing gate is a diagnosis task.
- No key beyond `form` and `keep`; no size beyond the twelve.
- Timed runs are Release, through `scripts/run_workflow.sh`; an executable run directly on the GPU runs with
  `MLX_ENABLE_TF32=0`. SIMPLE is not measured, built or edited.
- Git is read-only: nothing is committed or pushed.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.

**Stops** (a report of what was measured, the options and a recommendation; phases that do not depend on the stop
go on):
- decision 9 fails at a geometry, or `dense` under `mode=agree` fails at a 2D size on unchanged code beyond what
  decision 8 allows;
- the pair-list kernel or a reduction refuses a 2D geometry, a bank of 100 or a list of 2;
- a form needs a change under `src/test/toys/`, `src/core/` or `src/defs/`;
- the off-state invariant breaks;
- decision 2's rule admits none of the three counts;
- a setting's two modes cannot both be run within decision 2's footprint at six parts (the row keeps its
  `run_parts` status and the run goes on; a stop only if T1 loses more than two rows);
- the static gate fails on something the run did not touch.

**Gates no ruling may waive:** no warning in Debug or Release; the static gate; the library and the toys
untouched; counts, tile plan and bounds frozen before the tables they shape; the exact gates of section 6; the
off-state invariant.

## 8. Phases

### Phase 0, the base and the 2D geometry on unchanged code (box: 120 min)

1. Pin the base's hash. Build Debug and Release from scratch; record every area's count and the fast gate's time.
2. `scripts/run_workflow.sh match nparts=3 nthr=10 size=small`, twice, and `mode=agree` at `size=small`: the
   ratios, the spread and the agreement's numbers this run must reproduce.
3. Re-derive finding 6's table from SIMPLE at `211c6a24d` and record the arithmetic.
4. A case file in the run's scratch with the four geometries at 200 and 500 classes. Decision 9 on each.
   `suite=neigh lists=pairs` and `suite=classic reduce=greedy|shc` once each at `88h200` and `128h200`, for a
   refusal only.
5. Decision 3's sweep; decision 2's rule on `128h500` with `suite=time` at one process and the footprint read.

**Exit:** the counts, ratios and agreement numbers are in Progress; finding 6 is confirmed or corrected (a
corrected geometry replaces the row and is reported); the four geometries pass decision 9; no refusal; the count
and the tile plan are frozen in Progress; the tree is unchanged but for this note.

### Phase 1, the sizes (box: 150 min)

1. The twelve rows; the two tile constants and the count; `run_workflow.sh` accepts the names.
2. `mode=agree` with `dense` at `88h200` and `128h500`.
3. T1.

**Exit:** the off-state invariant holds (Phase 0's numbers reproduced); the two agreements pass at decision 8's
bound; T1 is complete or each missing row has its status; H1 and H4's first numbers are in Progress.

### Phase 2, the forms (box: 210 min)

1. The keys `form` and `keep` with their refusals; the record's line; the launcher and the summary (decision 10).
2. `prefix`, `pairs` on both routes, `greedy` and `shc` through `strategy3D_batch`.
3. Decision 8's checks under `mode=agree`, at `88l100` and `128h500`, every form, `keep=` 5 and 50.
4. The six planted violations.

**Exit:** every form passes decision 8 at both sizes in Debug and Release; the violations fail their gates; the
off-state invariant holds; `scripts/workflow_summary.py` groups a record without a form as before (shown on
Phase 0's records).

### Phase 3, the tables (box: 180 min)

1. T2, T3 and the scaling rows, in the order of decision 6.
2. Decision 7's crossover at `88h200`, `128h200` and `88h500`; decision 5's host crossover at the same sizes.
3. H1 to H5 with their numbers.

**Exit:** every setting of decision 6 has its rows or its status; each crossover is a number or one of the two
phrases of decision 7; nothing was added to the table.

### Phase 4, the record and the last gates (box: 75 min)

1. `doc/algorithms/06_polar_matching.md` and `13_cpu_and_gpu.md`: the 2D sizes, in plain language. The modes
   note: decision 1's measured crossover. The crossings ledger: row 13's toy measurement. The test environment
   policy and `README.md` where they name the workflow's sizes and keys. The roadmap, the index, the history.
2. Debug and Release from scratch, the static gate, the fast gate; `scripts/release_gate.sh --allow-dirty`.
3. The report `completed/mlxf_match2d_preset_report.md` in the how-to's order, with a commit message without an
   attribution line that names every new file.

**Exit:** the report exists; every gate of section 5 passes; `git status` shows file-table paths only.

### File table

| File | What | Phases |
| --- | --- | --- |
| `src/test/framework/mlxf_test_defs.f90` | twelve rows of `WORKFLOW_SIZES`; the 2D tile plan and count; the forms' names | 1, 2 |
| `src/test/bench/mlxf_bench_workflow.f90` | the keys `form` and `keep`, their refusals, the record's line, `mode=agree`'s keys | 1, 2 |
| `src/test/bench/mlxf_bench_workflow_match.f90` | the 2D tile plan; the five forms; their agreement checks | 1, 2 |
| `src/test/bench/mlxf_bench_workflow_*.f90` (new, section 3's default) | a submodule past the size rule | 2 |
| `src/test/bench/bench.inf` | the folder's description, if a file is added | 2 |
| `doc/code_base_map.md` | regenerated when a Fortran file is added or a `!@descr:` line changes | 2 |
| `scripts/run_workflow.sh` | the size names; `form=`, `keep=`; the series file's name | 1, 2 |
| `scripts/workflow_summary.py` | the form in a setting | 2 |
| `README.md` | the workflow's sizes and keys | 4 |
| `doc/policies/test_environment_policy.md` | the sizes and keys | 4 |
| `doc/algorithms/06_polar_matching.md`, `doc/algorithms/13_cpu_and_gpu.md` | the 2D sizes' numbers | 4 |
| `doc/implementation_notes/planned/mlxf_modes_and_integration.md` | decision 1's measured crossover | 4 |
| `doc/implementation_notes/planned/mlxf_simple_crossings.md` | row 13 | 4 |
| `doc/implementation_notes/planned/mlxf_roadmap.md` | rank 2l's row | 4 |
| `doc/implementation_notes/README.md` | the index | 4 |
| `doc/history/2026-11.md`, or `doc/history/2026-12.md` if the run ends in December | the entry | 4 |
| `doc/implementation_notes/completed/mlxf_match2d_preset.md` | this note: Progress | 0, 1, 2, 3, 4 |
| `doc/implementation_notes/completed/mlxf_match2d_preset_report.md` (new) | the report | 4 |

Not in the table and not to be touched: everything under `src/core/`, `src/defs/`, `src/test/toys/` and
`src/test/oracles/`; `scripts/run_parts.sh`; `test/CMakeLists.txt`; the ledgers `scripts/toy_mirror.txt` and
`scripts/toy_seam.txt`; SIMPLE.

## 9. The queue

One run holds the M5 at a time, and this run's tables need it quiet. It competes with Part B of the
[hybrid batch](../planned/mlxf_hybrid_workflow_batch.md) (rank 2k, at its hold) and with rank 2m
([the polar continuous solve](../planned/mlxf_kernel_k9.md)). It shares no file with rank 2m but `mlxf_test_defs.f90`, the
index, the roadmap and the history; whichever runs second starts from the commit that holds the first's result.
The order among the three is the maintainer's; recommended: this run first (the shortest, about a day), since its
crossover is a number the modes note's decision 1 waits for.

## Progress

- **The launch** (2026-11-29, M5 session, on Hans's "Go"). Run `mlxf_match2d` on the M5, Phases 0 to 4, from
  `afae8d1`, the commit that holds this plan. The plan was read against that commit first: its launcher keeps a
  series file and a seed per mode and `workflow_summary.py` lost `--within-spread`, so the line number in section 2
  and the file name in decision 10 were corrected (the header says where). The fence was read phase by phase and
  allows what the file table says. Three notes of the controller's, open to the review: the builds are
  hand-configured trees in the run's scratch, as in every earlier run; a timed step that finds the machine above
  the load of section 5 for 30 minutes is run, marked "loaded" and repeated once, since another session works on
  the M5 (a SIMPLE test held two cores at the launch); the roadmap, the index and the history stay the
  controller's, and the run writes their text into its report, because other sessions edit them meanwhile.

- **Phase 0, the base and the 2D geometry on unchanged code** (2026-11-29, 20:01 to 20:22, the M5 Ultra, 30 cores,
  103.1 GB; base `afae8d1692c54bb6e147110f3731e28cc0ff91f7`; Homebrew gfortran 16.2.0, CMake 4.5.1, MLX 0.32.4,
  FFTW 3.3.11). Files changed: this note's Progress only. Every path below is under
  `~/agent_runs/mlxf_match2d/scratch/keep/`; `records/` holds every log, table, state file and script of the phase.
  - *Rulings applied.* The standing rulings of 2026-11-28 and 29 bear on this run as follows: the CPU baseline is the
    toy's own host route at the same nparts x nthr, nothing of SIMPLE is measured; a setting is a key=value
    argument; a part's memory is reported, never a reason to drop a faster form (applied to decision 3's cap below:
    the cap was chosen where it costs no measurable speed); no rescaling on the Euclidean route.
  - *Builds* (the run's recipe: hand-configured trees `-DBUILD_TESTS=ON -DFORTLS=OFF -DMLXF_WERROR=ON`, then the fast
    gate, then install; `records/build_base.log`). Debug: build 8 s, 0 warnings, fast gate 13 of 13 in 53 s (ctest
    43.1 s). Release: build 22 s, 0 warnings, fast gate 13 of 13 in 27 s (ctest 16.7 s). The Release and Debug
    executables are kept with their SHA-256 in `base/` (Release `ac3f6c69...adbac50`). GPU devices: 1.
  - *The counts* (assertions per CTest entry, *exact*, `records/LastTest_{debug,release}.log`): unit_core 222 in
    Debug and 223 in Release (8 groups), unit_array 232, unit_ops 3132, unit_linalg 714, unit_fft 241, unit_compile
    63, unit_transforms 308, unit_fast 152, unit_random 486, unit_io 932, unit_distributed 55, unit_kernels 6639
    (23 groups), object_contracts 34 guarded stops; every later build reproduces these.
  - *`match` at `size=small`, three parts of ten* (`wf_phase0/`, the launcher twice into one out, 4 invocations a
    mode; one-minute load before each launch 3.40 and 3.72, `records/p0_small_launch{1,2}.state`). CPU route per
    pass 1.562, 1.503, 1.520, 1.522 s (headline 1.521 s, spread 3.89 %); GPU 0.2081, 0.1964, 0.2011, 0.1987 s
    (0.1999 s, spread 5.94 %), both beyond the launcher's 2.3 % and kept as they are. Headline ratio **7.61**,
    `fill_tab` ratio **10.68** (1.456 s over 0.1363 s), *measured*. A part's peak footprint: CPU 6.48e8 B, GPU
    1.47e9 B. **Frozen spread** (*derived* from the invocations): a later phase's headline ratio lies within
    [7.22, 7.95] (the smallest CPU pass over the largest GPU pass, the largest over the smallest) and its `fill_tab`
    ratio within [10.26, 11.36] (the same on the slowest part's profile stage).
  - *`mode=agree` at `size=small`, nthr=10, twice* (`records/p0_agree{1,2}.log`): both runs print the same numbers,
    *measured*: rows differ by 6.006e-7 (bound 9.589e-7), the minimising rotation in 16 and the drawn rotation in
    58 of 18,000,000 pairs, draws off their own rows 0 and 0; PASS, 4 assertions. Every later phase reproduces
    these bit for bit.
  - *Finding 6 re-derived* from SIMPLE at `211c6a24d` (`git show` only; `records/finding6_rederivation.md` cites
    each routine and line). Every cell is **confirmed**: box 88, radius round2even(41.0) = 40, pi x 40 = 125.66 ->
    the magic size 128 (256 rotations), mask diameter (88 - 6) x 2.67 = 218.94 A, `lpstart` 18.245 A -> shell
    nint(234.96 / 18.245) = 13, `lpstop` min(9.952, 8) = 8 A -> shell 29.37 -> 29; box 128, radius 60, pi x 60 =
    188.50 -> 192 (384 rotations), diameter 325.74 A, `lpstart` min(27.145, 20) = 20 A -> shell 17.088 -> 17,
    `lpstop` 8 A -> 42.72 -> 43; `kfrom` = max(2, nint(box x 2.67 / (0.5 (box - 1) 2.67))) = 2 for both. The
    diameter is (box - 6) x smpd, not twice the rounded radius; with the latter the bands are the same.
  - *Decision 9 on the four geometries* (`polar_case_2d.txt`; `records/acc_*.log`): `suite=accuracy` on both devices
    (graph tail) for `88l`, `88h`, `128l`, `128h` at 200 and 500 classes, and the fused tail on the GPU at 200.
    All twelve PASS (155 and 98 assertions). The suite holds its block at 1,000 references whatever the case's
    bank, so the 200- and 500-class runs are the same block (identical numbers). Row errors against the oracle,
    *measured*, against the frozen ceiling 2 x 7.25e-7 = 1.45e-6: `88l` CPU 3.26e-7, GPU 3.38e-7, fused 3.32e-7;
    `88h` 4.84e-7, 4.73e-7, 4.53e-7; `128l` 4.81e-7, 6.28e-7, 6.28e-7; `128h` 5.37e-7, 5.18e-7, 5.10e-7; the
    minimising rotation differs from the oracle's in 0 of 64,000 pairs everywhere.
  - *No refusal* (`records/neigh_pairs_*.log`, `classic_*.log`, `p0_refuse_bench_polar_table.tsv`): `suite=neigh
    lists=pairs` and `suite=classic reduce=greedy` and `reduce=shc` run and pass at `88h200` and `128h200`, and also
    at `88h100` and `88l100` (a bank of 100); the pair-list kernel's lists there are one to two classes a particle
    (3,054 listed pairs for 2,000 particles at 200 classes, 1,531 at 100), so a list of 2 is covered.
  - *Decision 2, the count* (`records/p0_d2_*.log`, `p0_fp_*.log`): `suite=time` at one process on `128h500` with a
    part's share (a third) of each count, the fused tail, `rt` = 500, nthr=10, peak footprint from `time -l`,
    *measured*: 20,000 -> 5.45e9 B at `bt=64`, 7.21e9 at 256, 13.90e9 at 1,024; 60,000 -> 10.80e9 at 64, 18.98e9
    at 1,024; 200,000 -> 29.37e9 at 64, 37.73e9 at 1,024. A CPU pass at three parts of ten, *derived* from
    `size=small`'s CPU rate (30 threads over 1.18e7 pairs a second = 2.53 thread-microseconds a pair at 144 x 24,
    scaled by rotations x shells to 384 x 42: 11.8) is 3.9 s at 20,000, 11.8 s at 60,000 and 39 s at 200,000, all
    under 60 s. The rule admits 20,000 only: **the count is 20,000, frozen.** The plan's estimate (7.8e9 B over all
    parts at 60,000, memos only) was low: a part's footprint is the memos plus MLX's tile temporaries.
  - *Decision 3, the tile plan* (`records/p0_d3_*.log`, `p0_cap_*.log`, `p0_d3_p0_bench_polar_table.tsv`,
    `p0_cap_p0_bench_polar_table.tsv`): `suite=time` at one process, a part's share of 20,000 (one call a half,
    3,334 particles), `rt` = the bank, the fused tail, nine passes, median wall, *measured*: `88h200` 0.0446 s at
    `bt=64`, 0.0471 at 256, 0.0598 at 1,024; `128h200` 0.0793, 0.0853, 0.1053. **The particle tile is 64** at both.
    The footprint at the frozen count repeats to the kilobyte (three reads each) but is not monotone in the size:
    `128h200` 10.46e9 B and `88h500` 12.65e9 B against `128h500`'s 5.45e9, because MLX's peak is a multiple (1 to
    7) of the in-flight block's rows (half x bank x rotations x 4 B). The cap was measured by cases whose half is
    the cap (2 x cap particles, one call a half), at all eight geometry-bank pairs: at 1,024 the rate is within 3.5
    % of the whole half's, either sign (`88h200` 3.10e7 against 2.99e7 pairs a second, `128h200` 1.65e7 against
    1.68e7, `128h500` 2.30e7 against 2.34e7, `88h500` 4.21e7 against 4.22e7), below the GPU's 5.9 % spread at
    `size=small`, and MLX's peak is at most 3.53e9 B; at 256 the rate falls by up to 22 % (`88h200` 2.34e7).
    **Frozen: `bt` = 64, `rt` = the bank (`ncls`), the GPU's block the larger half of the part capped at 1,024
    particles** (the existing `gpu_block` rule with `batch` = 1,024). A part's footprint at 20,000 with the cap,
    *derived* (whole-half footprint minus its MLX peak plus the cap's peak): `88h500` 5.3e9, `128h200` 5.7e9,
    `128h500` 5.1e9 B, within decision 2's 8e9; Phase 1's T1 measures it.
  - *The row bound of decision 8, frozen:* 9.589e-7 = 2 x `POLAR_ROW_FACTOR` x `POLAR_FIXTURE_ERR_CPU` = 2 x 2 x
    2.397e-7 (*derived* from frozen constants), which is the bound today's check prints. The plan's parenthesis
    "4.8e-7" is one route's bound (`POLAR_ROW_FACTOR` x e_cpu), a slip: `size=small` already differs by 6.0e-7
    under it on unchanged code.
  - *The machine's state:* every timed step waited for a one-minute load of at most 4 (`records/timed.sh`); the
    loads before the 37 timed steps were 2.12 to 3.99, none was marked "loaded" (`records/*.state`, `uptime` and
    the processes above 5 % CPU before and after each; another session's SIMPLE test held one core throughout).
  - *Decisions taken under delegation.* (a) Decision 2 before decision 3's sweep, and the sweep at the frozen count:
    the CPU-pass half of the rule does not depend on the tile, and the sweep then measures the size the table
    runs. (b) The count's CPU pass is *derived* from `size=small`'s measured CPU rate: no 2D row of the workflow
    exists before Phase 1, and `suite=time device=cpu` is MLX's CPU, not the toy's host route. (c) Decision 3's
    "the block the larger of the half and a cap" is read as the existing rule (the larger half of the part, at
    most the cap), and the cap is measured through cases whose half is the cap, since `suite=time` has no block
    key and no file of the bench may change in Phase 0; 1,024 was chosen because it costs no measurable speed
    against the whole half and keeps decision 2's footprint at every size (under the ruling, memory decided only
    among equally fast choices). (d) The row bound is the formula of decision 8, 9.589e-7, not its parenthesis.
    (e) Decision 8's fallback ("twice Phase 0's largest error" if `dense` exceeds the bound at a 2D size) cannot be
    measured in Phase 0, which has no 2D row of the workflow; it applies to Phase 1's first `dense` agreements,
    which are still unchanged code and precede every form. (f) `88h100` and `88l100` were added to the refusal
    checks for the stop's "bank of 100". (g) The accuracy ran at 200 and 500 classes as step 4 says, though the
    suite's block ignores the bank.
  - *Exit.* The counts, ratios, spread and agreement numbers are above; finding 6 is confirmed; the four geometries
    pass decision 9; no refusal; the count (20,000) and the tile plan (64, the bank, the cap 1,024) are frozen;
    the tree is unchanged but for this note. **What it means, in short:** the calculator is right at the 2D rings
    and bands, every kept kernel accepts a 2D bank, and the 2D table can be run at 20,000 particles with 64-particle
    tiles against the whole bank, the GPU's block capped at 1,024 particles to keep each part's memory bounded.

- **Phase 1, the sizes** (2026-11-29, 20:23 to 21:09, the M5 Ultra; base `afae8d1`, Phase 0's tree). Files
  changed: `src/test/framework/mlxf_test_defs.f90` (the type `workflow_size` gains `rtile`, the GPU's reference
  tile where a size sets its own; `WORKFLOW_MATCH2D_NWORK` = 20,000, `WORKFLOW_MATCH2D_BT` = 64,
  `WORKFLOW_MATCH2D_OUTER` = 1,024; twelve rows `88l100` ... `128h500` with finding 6's rings and bands,
  `nrefs` = `rtile` = the bank; `WORKFLOW_SIZES(24)`), `src/test/bench/mlxf_bench_workflow_match.f90` (the GPU's
  tile plan through `gpu_tile`: the size's when `rtile` > 0, else the existing two constants; the record's `forms`
  line prints the plan used; `match_agree` compares 256 particles at a time), `src/test/bench/mlxf_bench_workflow.f90`
  (the header and the unknown-size message name the 2D sizes), `scripts/run_workflow.sh` (accepts the twelve names
  for `match` only, refuses them for another workflow; the usage shows them). Every path below is under
  `~/agent_runs/mlxf_match2d/scratch/keep/`; this phase's logs, states and tables are in `records/p1/`.
  - *Builds:* Debug and Release from scratch twice (after the rows, and after the agreement's chunking;
    `records/p1/build_p1.log`, `logs/build_p1b.log` in scratch), 0 warnings, the fast gate 13 of 13 each (Debug 49
    s, Release 26 s); restyle and use-block formatters clean; `check_tree` passed. Counts as Phase 0's except
    `unit_core`, which is 221 to 223 on the base executable itself: the registry tester asserts two more checks
    when the allocator happens to reuse a freed address (`records/p1/unit_core_base_debug_223.log` against
    `unit_core_p1_debug_221.log`, the line "the freed address was reused by a new object: T" or "F"), *measured*:
    the base Debug executable gave 222 under CTest and 223 alone, this phase's 223 five times and 221 once. The
    count is not this run's; it is reported as found.
  - *The off-state invariant* (`wf_phase1/` and `wf_phase1_final/`, `size=small`, three parts of ten, the launcher
    twice into one out as in Phase 0). With the first executable of the phase (the rows, before the chunking, whose
    timed path is the final one's): headline ratio 7.49, `fill_tab` 10.46, *measured*, both within the frozen
    ranges. With the final executable: one launch gave 7.29 and 9.61 (its two GPU profile passes 0.1498 and
    0.1492 s; the same timed code gave 0.131 to 0.1475 s over the eight earlier invocations), and the step
    completed with the second launch gave **7.31 and 10.33**, within [7.22, 7.95] and [10.26, 11.36]; every
    invocation is kept (`records/p1/p1_small_launch{1,2,3,4}.state`, loads before 2.18 to 4.00). The record's
    lines other than numbers, loads and peaks are identical to Phase 0's for both modes; the series files keep
    their names. `mode=agree` at `size=small` with the final executable (nthr=30): rows differ by 6.006e-7, the
    minimising rotation in 16, the drawn rotation in 58 of 18,000,000 pairs, draws off 0 and 0, Phase 0's numbers
    bit for bit (`records/p1/p1_agree_small.log`; also twice with the first executable, nthr=10).
  - *The two agreements, dense* (`records/p1/p1_agree_88h200.log`, `p1_agree_128h500.log`), *measured*, against
    the frozen bound 9.589e-7: `88h200` rows differ by 3.736e-7, minimising rotation in 15, drawn rotation in 9 of
    4,000,000 pairs; `128h500` 8.302e-7, 46 and 102 of 10,000,000; draws off their own rows 0 and 0, every entry
    of one validity on both routes; PASS. Decision 8's fallback does not arise: the bound stays 9.589e-7. A run
    holds both routes' rows of all 20,000 particles: peak footprint 17.8e9 B at `88h200`, 53.2e9 B at `128h500`.
  - *T1, the dense fill at the twelve sizes, three parts of ten* (`wf_phase1/BENCH/`, `wf_phase1/series/`,
    `records/p1/T1.tsv`; two invocations a mode after each mode's seed; one-minute load before each setting at
    most 4, waits of 0 to 120 s, none loaded). Per pass, CPU route over GPU (headline ratio), the `fill_tab`
    ratio, the GPU's fill in pairs a second summed over the parts (20,000 x bank over the slowest part's fill),
    a part's largest footprint with the GPU, all *measured* except the rate (*derived*):

    | Size | CPU (s) | GPU (s) | Ratio | Fill ratio | GPU fill (pairs/s) | GPU footprint (B) |
    | --- | --- | --- | --- | --- | --- | --- |
    | 88l100 | 0.255 | 0.0932 | 2.74 | 5.75 | 5.55e7 | 1.47e9 |
    | 88l200 | 0.453 | 0.105 | 4.30 | 8.23 | 8.17e7 | 2.14e9 |
    | 88l500 | 1.032 | 0.198 | 5.21 | 7.14 | 7.33e7 | 4.15e9 |
    | 88h100 | 0.417 | 0.150 | 2.77 | 5.50 | 3.37e7 | 2.27e9 |
    | 88h200 | 0.734 | 0.171 | 4.31 | 8.93 | 5.59e7 | 2.94e9 |
    | 88h500 | 1.681 | 0.255 | 6.60 | 12.82 | 8.08e7 | 5.06e9 |
    | 128l100 | 0.449 | 0.151 | 2.98 | 6.81 | 3.79e7 | 2.37e9 |
    | 128l200 | 0.790 | 0.179 | 4.42 | 9.84 | 5.63e7 | 3.35e9 |
    | 128l500 | 1.812 | 0.329 | 5.51 | 7.44 | 4.31e7 | 4.93e9 |
    | 128h100 | 0.876 | 0.300 | 2.93 | 7.12 | 2.07e7 | 4.31e9 |
    | 128h200 | 1.551 | 0.328 | 4.73 | 10.42 | 3.07e7 | 5.33e9 |
    | 128h500 | 3.561 | 0.496 | 7.18 | 13.35 | 3.96e7 | 5.44e9 |

    The GPU's spread exceeds the launcher's 2.3 % at 88l100 (11.0 %), 88h100 (6.3 %), 128h100 (7.7 %), 88l500,
    88h500, 128h500 and 88l200 (2.3 to 3.6 %); the CPU's at none. Every part stays under decision 2's 8e9 B (the
    largest 5.44e9 B at `128h500`, Phase 0's *derived* 5.1e9). The particles' memoization, host code in both
    modes, is 0.05 to 0.21 s of every GPU pass, as long as the GPU's fill or longer at 100 classes.
  - *H1's first numbers:* the GPU's dense fill reaches 2.1e7 to 8.2e7 pairs a second over three parts (*derived*,
    above), against the 3.0e7 of the 3D benchmark at one process: 1.1 to 2.7 times at box 88's upper band (the
    *derived* ceiling 3.1; the guess "under 2" holds at 100 and 200 classes, not at 500, 2.69), 0.7 to 1.3 times at
    box 128's upper band (ceiling 61 x 364 over 42 x 384 = 1.38). *H4's first number:* at `88h200` and `128h200`
    three parts fill at 5.59e7 and 3.07e7 pairs a second where one process scoring a part's share with whole-half
    blocks filled at 2.99e7 and 1.68e7 in Phase 0 (`suite=time`): parts gain 1.87 and 1.83 on the fill
    (*derived* across two benchmarks; T3 measures one part against three and six in the workflow itself).
  - *Decisions taken under delegation.* (a) The 2D tile plan is a field of the size (`rtile`, the reference tile)
    plus one constant for the particle tile, rather than a test on the size's name: a 3D row keeps `rtile` = 0 and
    the existing constants, so the off-state path is the old one. (b) `match_agree` compares 256 particles at a
    time: the whole-table copy in double precision would have held about 77 GB at `128h500` on a 103 GB machine;
    the largest error is a maximum and the counts are sums, so the numbers are unchanged (`size=small` bit for bit).
    (c) The off-state step was repeated in full on the final executable because the chunking changed the file
    after the first check; the single launch whose `fill_tab` ratio fell outside the frozen range is kept and
    reported, and the frozen range is not changed. The `fill_tab` ratio rests on one profile pass of the slowest
    part per invocation; its frozen range, taken from four invocations, is narrower than that pass's
    run-to-run variation (0.131 to 0.150 s on the GPU over ten invocations of the same code), which the
    maintainer may want to know when judging later phases' invariant.
  - *Exit.* The off-state invariant holds (the agreement bit for bit; both ratios within the frozen spread on the
    final executable's full step); the two agreements pass at decision 8's bound; T1 is complete, twelve of twelve
    rows; H1's and H4's first numbers are above. **What it means, in short:** the twelve 2D sizes run in both
    modes within the memory rule; the GPU is 2.7 to 7.2 times the toy's CPU route per pass over three parts of ten,
    more with a larger bank, and at 100 classes the host's memoization takes as long as the GPU's whole fill.

- **Phase 2, the forms** (2026-11-29, 21:10 to 21:55, the M5 Ultra; base `afae8d1`, Phase 1's tree). Nothing was
  timed. Files changed: `src/test/framework/mlxf_test_defs.f90` (`WORKFLOW_MATCH_FORMS`, the five names),
  `src/test/bench/mlxf_bench_workflow.f90` (the setting's `form`, `keep` and `l_form`; `read_form` with its
  refusals; `arg_given`; `wf_match` gains the form, the prefix's length and `keep`, the kept lists, the pair
  entries, a `strategy3D_batch` with its solutions `oris`, and the agreement's copies of the dense entries and of
  the device's reduction table), `src/test/bench/mlxf_bench_workflow_match.f90` (the five forms and their gates),
  `scripts/run_workflow.sh` (`form=`, `keep=`, their refusals, the series and run names
  `<workflow>_<size>_<form>[<keep>]_...`), `scripts/workflow_summary.py` (a record's `form` line joins the size of
  its setting). No file was added: the forms fit the match submodule, so `bench.inf` and the code map stay as
  they are. Every path below is under `~/agent_runs/mlxf_match2d/scratch/keep/records/p2/` unless named.
  - *The forms, as built.* `prefix`: the dense fill, then on the host per particle the classes ordered by the
    oracle's variates `polar_keyed_u(2000, particle, class)` (a stable merge, the previous class `1 + mod(7 g +
    2000, ncls)` last), the first `bound` kept and every other entry set to the invalid kind (the invalid distance,
    rotation 1), in the timed `assign` stage with the team. `pairs`: the same lists, scored alone in `fill_tab`: on
    the GPU by `set_block_pairs`, `set_block_variates` (each pair's keyed variate), `submit_block` and
    `collect_block` on blocks of one half of at most 1,024 particles, one in flight; on the host by
    `score_block_posterior` on a block of one particle and its list, a particle a thread under the team; the units
    are the listed pairs. `greedy` and `shc`: `strategy3D_batch` over the part's particles (the host's team, or the
    MLX branch's reductions on blocks of at most 1,024 particles, under the fused tail, which it accepts), each
    particle's previous class reset before every pass. `bound` = max(2, nint(`ncls` x `keep` / 100)).
  - *Refusals* (by hand, `bench_workflow` and the launcher, each stops with its message and status 2):
    `form=greedy keep=5`, `form=dense keep=5` ("keeps every class and does not read keep="); `form=pairs` without
    `keep` ("needs keep="); `form=prefix` at `size=small` and `form=pairs` at `size=bench` ("runs at a 2D size
    only"); `form=foo`; `keep=0` and `keep=101`; `form=` for the workflow insert. `form=dense` at `size=small` is
    accepted and gives Phase 0's agreement.
  - *Decision 8 under `mode=agree`, every form, `keep=` 5 and 50, at `88l100` and `128h500`, Release and Debug,
    nthr=30, on the final executables* (`agree_table.txt`; logs `scratch/logs/p2_agree_{relF,dbgF}_<size>_<form>.log`),
    *measured* unless *exact*:
    - `dense`: rows differ by 3.09e-7 (Release; 3.14e-7 Debug) at `88l100` and 8.30e-7 at `128h500`, against
      9.589e-7; draws off their rows 0.
    - `prefix`: the kept sets of both routes are the independent count's (each class's rank counted among the
      oracle's variates, no sort), the previous class never kept below the whole bank, every masked entry the
      invalid kind, every kept entry the dense entry's bits, the two routes' sets equal: 0 exceptions of 20,000
      particles in every case (*exact*); the dense rows as above.
    - `pairs`: the lists are the prefix's sets of the length `keep=` gives, 0 off (*exact*); each listed entry
      against its own route's dense row at the pair's drawn rotation, relative to the row's largest valid |d|: the
      host 0 (its one-particle blocks reproduce the dense bits), the GPU 3.05e-7 (`88l100`), 5.01e-7 (`128h500`,
      keep 5) and 7.62e-7 (`128h500`, keep 50); the routes' listed entries against each other 3.12e-7, 5.06e-7 and
      8.26e-7; no pair of other validity; the GPU's pair-list kernel draws another rotation than the GPU's dense
      fill in 0 to 22 pairs and than the host in 0 to 26 (reported), all within 9.589e-7.
    - `greedy` and `shc`: 20,000 of 20,000 decisions the same on both routes at both sizes (the hill climb's
      classes evaluated too), the in-plane rotation the same in all; no near-tie admitted, none unexplained.
    - The bound gate: `bound` equals the integer rounding (2 n k + 100) / 200 (at least 2) for every bank of 1 to
      500 classes and every keep of 1 to 100, 0 of 50,000 off (*exact*); at the table's settings 100 classes
      keep 1/5/10/25/50: 2, 5, 10, 25, 50; 200: 2, 10, 20, 50, 100; 500: 5, 25, 50, 125, 250; the corner keep=1 at
      100 classes is 2.
  - *The six planted violations* (`planted_88l100.txt`; the scratch copy `scratch/plant_src`, tree
    `scratch/build_plant`, script `p2_plant.py`; each applied, built, run under `mode=agree` at `88l100`, the copy
    restored and rebuilt, and shown equal to the tree afterwards): `bound` with `int` for `nint` fails the **bound
    gate**; the previous class left in its keyed place fails the **order gate** (and the kept-set gate); the
    prefix taken from the next particle's order fails the **kept-set gate**; the GPU's pair entries placed one
    particle on fails the **entry gate** (and the routes' entries); the mask writing 0 fails the **kind gate**;
    `keep` read and unused in `pairs` (the length of keep=50 whatever the key) fails the **list gate** at
    `keep=5` and passes at `keep=50`.
  - *The off-state invariant.* `mode=agree` at `size=small` with `form=dense` and without `form`: 6.006e-7, 16 and
    58 of 18,000,000, Phase 0's numbers bit for bit. One untimed pass of each mode at `size=small` writes the
    record's lines of Phase 0 (numbers, passes and peaks aside) and no `form` line (`offstate_records.txt`).
    `workflow_summary.py` writes byte-identical summaries (Markdown and TSV) from Phase 0's and Phase 1's records
    as the base's script does (`summary_offstate.txt`). The launcher without `form=` keeps its series and run
    names; with it, an untimed smoke run (two parts of four at `88l100`, `pairs` at keep 10, times not used) wrote
    `series/match_88l100_pairs10_{cpu,gpu}.tsv`, runs `match_88l100_pairs10_*`, the record lines `form : pairs
    keep=10` and `kept : 10 of 100 classes a particle, ...`, and a summary setting `size=88l100 form=pairs
    keep=10` (`smoke_untimed/`). The ratios are not measured here (nothing is timed); Phase 3 runs the step.
  - *Builds:* Debug and Release from scratch (`build_p2.log`): 0 warnings, the fast gate 13 of 13 (Debug 51 s,
    Release 25 s), the counts Phase 0's (`unit_core` 223 in both this time); `check_tree` passed after the three
    `max(x, abs(...))` accumulations of the gates were written with `nan_max` (rule `nanmax`).
  - *Decisions taken under delegation.* (a) The pair-list kernel keeps no rows, so decision 8's "each listed
    pair's entry against the dense table's entry of the same route within the row bound" compares each entry with
    the same route's dense row at the pair's own drawn rotation (the drawn rotation may differ where two rows are
    within the bound of each other; those pairs are counted and reported). (b) The near-tie rule of K7 judges
    against the oracle's scores; at 20,000 particles there is no oracle table, so the device's own reduction
    table (`batch_table`) is the scores' table, with the device's tolerance `POLAR_SCORE_TOL_DEV` and K7's
    share of 1 %; none was needed. (c) The gates take the prefix's length from `keep=` itself, not from the form's
    own `bound`, so that a form that ignores the key fails (found while planting the sixth violation, before any
    form was judged). (d) The keyed order uses the data's seed 2000 (`WORKFLOW_MATCH_SEED`), which also keys the
    draws and the classic batch's visiting order; the hill climb's visiting order is then the prefix's order,
    which the near-threshold rule reuses. (e) `greedy` and `shc` keep the fused tail on the GPU: the MLX branch
    accepts it. (f) The forms stay in the match submodule (about 1,000 lines; the size rule binds library files
    only), so no file was added.
  - *Exit.* Every form passes decision 8 at both sizes in Debug and Release; the six violations fail their gates;
    the off-state invariant holds as far as it is judged without a timing (the agreement bit for bit, the records,
    the series names, the summary); the summary groups records without a form as before, shown on Phase 0's
    records. **What it means, in short:** the five ways of filling a row of the 2D table give the same answer on
    the toy's CPU route and on the GPU, and each keeps exactly the classes its rule names; the tables of Phase 3
    can be run on them.
- **Phase 3, the tables** (2026-11-29 21:55 to 2026-11-30 00:45, the M5 Ultra; base `afae8d1`, Phase 2's tree and
  its Release executable, built from the final sources at 21:28). No file changed but this note. Every path below
  is under `~/agent_runs/mlxf_match2d/scratch/keep/`: the out `wf_phase3/` (records, series, summary), the
  tables and scripts in `records/p3/` (`tables.txt`, `crossover_fill.txt`, `p3_tables.sh`, `p3_analyse.py`), one
  state file per setting (`records/p3/p3_*.state`, `uptime` and the processes above 5 % before and after).
  - *The run:* 38 settings in decision 6's order (the off-state step, T2, T3, the scaling rows), each one
    `run_workflow.sh` call after a one-minute load of at most 4: every setting returned 0, none was loaded (the
    loads before were at most 4.00; waits of 0 to 361 s, our own previous setting being the load). Another
    session's SIMPLE test held one core during the tables and about fourteen during the diagnosis below.
  - *T2, three parts of ten* (per pass, CPU route, GPU, CPU over GPU, *measured*; the dense rows are T1's):

    | Size | dense | prefix 50 % | greedy | shc | pairs 5 % | pairs 10 % | pairs 25 % | pairs 50 % |
    | --- | --- | --- | --- | --- | --- | --- | --- | --- |
    | 88l200 | 0.453, 0.105, 4.30 | 0.453, 0.108, 4.19 | 0.470, 0.112, 4.21 | 0.120, 0.129, 0.93 | | | | |
    | 88h200 | 0.734, 0.171, 4.31 | 0.741, 0.171, 4.33 | 0.799, 0.175, 4.58 | 0.214, 0.184, 1.16 | 0.134, 0.135, 0.99 | 0.179, 0.156, 1.15 | 0.326, 0.185, 1.76 | 0.575, 0.259, 2.22 |
    | 128l200 | 0.790, 0.179, 4.42 | 0.795, 0.187, 4.26 | 0.823, 0.188, 4.37 | 0.216, 0.206, 1.04 | | | | |
    | 128h200 | 1.551, 0.328, 4.73 | 1.550, 0.333, 4.66 | 1.611, 0.328, 4.92 | 0.443, 0.349, 1.27 | 0.281, 0.283, 0.99 | 0.370, 0.319, 1.16 | 0.761, 0.386, 1.97 | 1.350, 0.563, 2.40 |
    | 88h500 | 1.681, 0.255, 6.60 | | | | 0.229, 0.172, 1.33 | 0.344, 0.191, 1.80 | 0.743, 0.337, 2.20 | 1.391, 0.553, 2.52 |

    Spreads beyond the launcher's 2.3 % (all on the GPU but one): 88l200 shc 10.5 % (CPU 3.9 %), 88h200 pairs 10 %
    9.1 %, 128h200 pairs 5 % 6.7 %, 88h200 greedy 6.2 %, 128h200 pairs 25 % 4.9 %, 128l200 shc 4.5 %, 88h200 and
    128h200 pairs 50 % 3.6 and 3.7 %, 88l200 greedy 3.3 %, 88h200 pairs 5 % and 88h500 pairs 5 % 2.7 and 2.8 %.
    The host's memoization of the particles, the same in every form, is 0.045 to 0.20 s of every pass.
  - *Decision 7's crossover, on the GPU* (`p3_analyse.py`: the keep at which the GPU's `pairs` pass takes as long as
    its `dense` pass, linear between the bracketing measured keeps; *derived* from *measured* passes): **88h200
    17.6 %, 128h200 11.9 %, 88h500 16.5 %** (between 10 and 25 % at each). On the `fill_tab` stage alone, the same
    rule gives 15.0, 11.3 and 14.0 % (`crossover_fill.txt`, reported beside it).
  - *Decision 5's crossover, the toy's host route* (the same rule on the CPU route's passes): **above 50 %** at all
    three sizes: the host's own lists stay cheaper than the block kernel on every class up to 50 % (at 50 %, 0.575
    against 0.734 s, 1.350 against 1.551, 1.391 against 1.681). Extended linearly beyond 50 % from the 25 and 50 %
    points (*derived*, outside the measured range): 66, 59 and 61 %; on the `fill_tab` stage 67, 60 and 61 %.
  - *T3, the split* (per pass, CPU, GPU, ratio, *measured*; three parts are T1 and T2; the launcher runs two
    invocations a mode, so each row has two where decision 6 says one):

    | Size, form | 1 part of 30 | 3 parts of 10 | 6 parts of 5 |
    | --- | --- | --- | --- |
    | 88h200 dense | 0.888, 0.382, 2.32 | 0.734, 0.171, 4.31 | 1.357, 0.228, 5.95 (unsettled, below) |
    | 88h200 pairs 10 % | 0.326, 0.345, 0.95 | 0.179, 0.156, 1.15 | 0.153, 0.096, 1.59 |
    | 128h200 dense | 1.823, 0.733, 2.49 | 1.551, 0.328, 4.73 | 1.539, 0.233, 6.61 |
    | 128h200 pairs 10 % | 0.644, 0.663, 0.97 | 0.370, 0.319, 1.16 | 0.316, 0.202, 1.56 |

    `88h200` dense at six parts is unsettled: its two invocations are 1.815 and 0.900 s on the CPU and 0.120 and
    0.336 s on the GPU (spreads 102 and 179 %), one slow invocation in each mode with the machine at one-minute load
    3.71 before the first; the medians are in the table, every invocation is kept, and the setting was not run again.
  - *The scaling rows* (one part, the CPU route, *measured*): 88h200 15.55 s a pass at 1 thread, 1.837 s at 10
    (8.5 times; `fill_tab` 15.11 and 1.602 s, 9.4 times); 128h200 35.57 and 4.073 s (8.7 times; `fill_tab` 32.65 and
    3.550 s, 9.2 times). No stage of these rows is flagged; the summary's flag for weak scaling now applies to the
    other splits of these sizes (the memoization and the assignment at six parts of five).
  - *H1 to H5, the numbers:* H1 (more pairs a second than the 3D benchmark's 3.0e7, under 2 times): the dense fill
    over three parts reaches 2.1e7 to 8.2e7 pairs a second (T1, *derived*); over 3.0e7 at every size but 128h100
    (2.1e7); under 2 times at 9 of 12 sizes, 2.7 times at 88l200 and 88h500 and 2.4 at 88l500. H2 (the crossover
    between 5 and 15 %): 11.9 % at 128h200 holds; 17.6 % at 88h200 and 16.5 % at 88h500 do not (above 15 %). H3
    (`prefix` under 5 % above `dense` on the GPU): +2.7 % (88l200), +0.4 % (88h200), +4.5 % (128l200), +1.5 %
    (128h200), against T1's dense rows measured two phases earlier with the same code path: holds. H4 (three parts
    gain nothing on one for the GPU's dense, at most 1.5): three parts take 0.171 against 0.382 s at 88h200 (2.24
    times) and 0.328 against 0.733 s at 128h200 (2.24 times), six parts 0.233 s at 128h200 (3.15 times): does not
    hold; at 2D sizes one process does not keep the GPU busy, the host's share is the larger part of its pass. H5
    (the host's crossover between 40 and 55 %): above 50 % by the rule at all three sizes, 59 to 66 % extended: does
    not hold in the toy (a toy number; SIMPLE's record is 0.38 to 0.53).
  - *The off-state step* (`wf_phase3/`, size=small, the launcher twice, *measured*): headline ratio **7.26**, within
    [7.22, 7.95]; `fill_tab` ratio **9.55**, below [10.26, 11.36] (the GPU's slowest-part profile fill 0.1436, 0.1447,
    0.1539, 0.1571 s). The agreement bit for bit was shown in Phase 2 on this executable. *Diagnosis* (`p3_ab.sh`,
    outs `wf_phase3_ab_base/` and `wf_phase3_ab_final/`, `p3_fill.py`): the base's own Release executable
    (`base/`, SHA-256 in `base/SHA256SUMS`) and this run's, interleaved base, final, base, final, at size=small:
    the headline ratio is **7.31 for both** executables, the `fill_tab` ratio 10.71 for the base and 10.24 for
    this run's; the GPU's slowest-part profile fill is 0.1461, 0.1273, 0.1401, 0.1484 s for the base and 0.1394,
    0.1454, 0.1621, 0.1516 s for this run's, ranges that overlap; the base's own first invocation has a `fill_tab`
    ratio of 9.92 (1.4487 over 0.1461 s), outside the frozen range. The second pair ran loaded (one-minute load
    16.02 and 14.67 before, another session's SIMPLE test on about fourteen cores; `records/p3/p3_ab_*.state`) and is
    kept as such; the first pair was not loaded (3.81 and 3.29). The dense path's code is the base's, and the base
    reproduces the variation: the `fill_tab` ratio's range, frozen from four single profile passes in Phase 0, is
    narrower than that statistic's variation on the base itself, and the off-state invariant is judged to hold on
    the agreement (bit for bit) and the headline ratio (within its range in every phase); the `fill_tab` ratio's
    excursions are reported, the range unchanged.
  - *Decisions taken under delegation.* (a) The crossovers' dense passes are T1's rows (Phase 1, the same dense
    code path as this executable's), since decision 6 runs no dense setting at three parts in T2. (b) T3 has two
    invocations a mode where decision 6 says one: the launcher runs two, and a key that changes it is not this
    run's to add. (c) Decision 6's "the launcher's own third when the spread asks" is not run: the launcher at this
    base has no third invocation, and running one by hand would be repeating a timing; the spreads are reported.
    (d) The host's crossover is "above 50 %" by decision 7's rule; its extension past the measured keeps is reported
    as *derived* and outside the rule. (e) The `fill_tab` ratio below its frozen range was diagnosed, not repeated
    until it fell inside, and the range was not changed.
  - *Exit.* Every setting of decision 6 has its rows (38 of 38 returned 0, one marked unsettled); each crossover is
    a number (GPU) or one of the two phrases (host, "above 50 %"); nothing was added to the table. **What it means,
    in short:** on the GPU, scoring every class and selecting afterwards is the faster form once a particle needs
    more than about 12 to 18 % of a 2D bank, a little above the 7 % the 3D rates predicted; the toy's host route,
    which scores each particle's own list, stays cheaper than its block kernel on every class up to half the bank;
    and at 2D sizes several parts gain on one because the host's work, not the GPU, sets a single process's pass.

- **Phase 4, the record and the last gates** (2026-11-30, 00:38 to 00:46, the M5 Ultra; base `afae8d1`). Nothing
  timed. Files changed: `README.md` (the 2D sizes and the keys `form`, `keep`, with an example),
  `doc/policies/test_environment_policy.md` (the sizes, the keys and their refusals, the series name with a form,
  the forms' agreement checks), `doc/algorithms/06_polar_matching.md` (a section on the 2D sizes: geometry,
  correctness, the five forms, the crossover), `doc/algorithms/13_cpu_and_gpu.md` (the 2D tables and what they
  mean), `doc/implementation_notes/planned/mlxf_modes_and_integration.md` (decision 1's measured crossover),
  `doc/implementation_notes/planned/mlxf_simple_crossings.md` (row 13's toy measurement), and the report
  `doc/implementation_notes/completed/mlxf_match2d_preset_report.md` (new). The roadmap, the index and the history
  are not edited: their entries are the report's section 7, as text to paste; the four controller's files are
  byte-identical to their state at the launch.
  - *Gates* (logs under `~/agent_runs/mlxf_match2d/scratch/keep/records/p4/`): Debug and Release from scratch on
    the final sources (`build_p4.log`): 0 warnings, the fast gate 13 of 13 (Debug 55 s, Release 31 s), the counts
    of Phase 0 in every unit area (`unit_core` 223 in both); `check_tree` passed after the documents;
    `scripts/release_gate.sh --allow-dirty` (`release_gate.log`, `release_gate_afae8d1-dirty.log`): "RELEASE GATE
    PASSED: afae8d1-dirty (mlx-fortran 0.1.0, mlx-c 0.8.0), Debug and Release, on Apple M5 Ultra, 156 s", no skip,
    no side effect; its ignored tree `build_release_gate/` was removed after its log was copied.
  - *`git status`* shows the file table's paths and the controller's four files of the launch, nothing else.
  - *Decisions taken under delegation:* the documents' numbers are the measured ones of Phases 1 and 3 as recorded
    above; the crossings ledger's "mlx-fortran: none" becomes "done (the toy's number above)"; a skill proposal
    goes to the report, not to the skill.
  - *Exit.* The report exists; every gate of section 5 passes; `git status` shows file-table paths only (and the
    launch's controller files). **What it means, in short:** the 2D preset, its five forms and their measured
    crossovers are in the tree, documented for people, and every gate passes on the final sources.

(one entry per phase, written by the run: date, machine, base, `uptime` before each timed step, files changed,
each exit item and how it was met, log paths, the frozen numbers, the planted violations and the check each
failed)
