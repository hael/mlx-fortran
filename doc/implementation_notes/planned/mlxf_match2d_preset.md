# The workflow `match` at 2D sizes: the dense fill, the keyed prefix and the classic reductions on a bank of classes (run `mlxf_match2d`, on the M5 Ultra)

Status, 2026-11-29: planned; ruled as recommended by Hans, 2026-11-29 ("Rule as recommended"), every decision of section 3. Drafted the same
day on the ruling of decision 5 of [the modes note](mlxf_modes_and_integration.md); committed in `afae8d1` and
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
| `doc/implementation_notes/planned/mlxf_match2d_preset.md` | this note: Progress | 0, 1, 2, 3, 4 |
| `doc/implementation_notes/completed/mlxf_match2d_preset_report.md` (new) | the report | 4 |

Not in the table and not to be touched: everything under `src/core/`, `src/defs/`, `src/test/toys/` and
`src/test/oracles/`; `scripts/run_parts.sh`; `test/CMakeLists.txt`; the ledgers `scripts/toy_mirror.txt` and
`scripts/toy_seam.txt`; SIMPLE.

## 9. The queue

One run holds the M5 at a time, and this run's tables need it quiet. It competes with Part B of the
[hybrid batch](mlxf_hybrid_workflow_batch.md) (rank 2k, at its hold) and with rank 2m
([the polar continuous solve](mlxf_kernel_k9.md)). It shares no file with rank 2m but `mlxf_test_defs.f90`, the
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

(one entry per phase, written by the run: date, machine, base, `uptime` before each timed step, files changed,
each exit item and how it was met, log paths, the frozen numbers, the planted violations and the check each
failed)
