# Report: the toys after SIMPLE's PCG-only reconstruction, Part A (run `mlxf_fill_a`, M5 Ultra)

The plan is [`mlxf_toy_fill_catchup.md`](mlxf_toy_fill_catchup.md) (in `planned/` until Parts B and C, run
`mlxf_fill_bc`, were delivered; here since 2026-12-07). Its Progress section holds every phase's detail, with the
numbers and their origins. This report is the summary to read in one sitting.

- Run: Phases 0 to 4 on 2026-12-04, on the maintainer's M5 Ultra (Homebrew's GCC 16.2, CMake 4.5.1, MLX 0.32.4,
  mlx-c 0.8.0, FFTW 3.3.11).
- Base: `f72822d`. Nothing is committed: the change is the working tree against that commit.
- SIMPLE was read at `ffe9b60a9` only, by commit.
- Diffs per phase: `/Users/hael/agent_runs/mlxf_fill_a/review/phase_N.diff`.
- Records: `/Users/hael/agent_runs/mlxf_fill_a/scratch/keep/records`, with SHA-256 files per phase. The full list is
  `records/SHA256SUMS_all.txt` (its own SHA-256: `9cfd06562c0bf844acc0a11b0077d6295873538937643e45dd9fbdb666b5f0b1`).

## What changed, phase by phase

**Phase 0, the base** (`review/phase_0.diff`; Progress only). Measurements and records, no code change.
- Debug and Release builds were clean and passed the gate on both devices.
- The base's assertion counts were taken at `device=all` and per device.
- The base Release executable is kept (`exe/mlxf_test_exec_base_release`, SHA-256 `7d5a892a…6948706`).
- The PCG toy's accumulator and solve digests were taken, with raw arrays, at n = 8, 16 and 32 for seeds 1 to 3, by
  a scratch probe. The chain's digests were taken too, and every digest repeated twice.
- The compiler and object-file probes listed the users of `builder` and of each gridding-oracle entry.
- Section 2's rows were checked at `ffe9b60a9`. The dummy lists are recorded side by side.
- Settled from the code before Phase 2: SIMPLE's `accumulate_fullrow` deposits what `oracle_recon_lattice`
  deposits (one plane at N = 8 by hand).

**Phase 1, the gridding family leaves** (`review/phase_1.diff`).
- The eleven files of decision 2 are deleted, with everything that existed only for them:
  - the `insert` suite of `bench_kernel_forms`, the `insert` workflow, and the two kernels' source records;
  - the registry's entries, the seam tester's section and the off-state block;
  - 24 test definitions, the ledger lines and the scripts' mentions.
- `probe_spec` and `window_coefficients` moved unchanged into `mlxf_bench_kernel_forms_src.f90`, for the `sizes`
  suite.
- The gridding oracle keeps what the PCG uses, and its self-check runs in the new
  `mlxf_oracle_gridding_tester.f90`.
- Page 7's insertion sections shrank to what was learned: the GPU did not win the insertion (0.83).

**Phase 2, the PCG toy accumulates as SIMPLE does** (`review/phase_2.diff`).
- The walk:
  - `accumulate_batch` has no `nranges`;
  - one sweep per particle and symmetry copy, with rim segments and no repeated k;
  - half accumulators over `hlims`, with `hrow` sending a tap to the mate or the sink row;
  - `get_raw_accum` zero outside the half, and `pv(3, k, h)` records one plane per task.
- The per-particle loop, the slab helpers and `walk_bufs` are gone.
- The tester judges a serial reference written after `accumulate_fullrow` against the oracle, then the walk's bytes
  against the reference at every team and range layout. Two planted violations fail.

**Phase 3, the sums, the small items and the rename** (`review/phase_3.diff`). The density's shell sums now follow
SIMPLE's order:
- each layer is summed in double by one thread, and the layers are added in ascending order;
- the toy's earlier declared difference (serial sums) is withdrawn.

Decision 9's items:
- SIMPLE's `rec_fft_measured` rule for the toy's plans;
- the joint solve keeps the seed's rotation in a collapsed angular domain, with a test that fails on the old code;
- `set_limits` already took `lims(:,:)`;
- the ledger's comments.

The host solve is held at teams 1, 4 and 10. The phase stopped once (below), and under the maintainer's ruling it
renamed the PCG toy to SIMPLE's names:
- `mlxf_toy_reconstructor*`, type `reconstructor`, suite `reconstructor`;
- the named-only `reconstructor_n32` and `reconstructor_teams`;
- the ledger's owners `simple_reconstructor`.

**Phase 4, the record and the pin** (`review/phase_4.diff`, written by the driver).
- The ledger's header names `ffe9b60a9` once.
- The living text takes the code as it is:
  - the README's workflow table;
  - `doc/how2s/how2run_workflows.md` and the toy policy;
  - pages 4, 5, 9, 10, 11, 12 and 13 and the pages' index (page 7 was done in Phase 1).
- The code map is regenerated, the end Release executable kept, and this report written.

## Decisions taken under delegation

Each is recorded in the plan's Progress under the phase named.

- **Phase 0.**
  - The PCG digests came from a scratch probe, and the chain's from `bench_workflow suite=hybrid`, because Phase 0
    changes no file but Progress.
  - The base counts were taken at `device=all` (the gate's form) and per device.
- **Phase 1.**
  - *Decision 4, read through the compiler.* `oracle_grid_volume` and `_transform` stay, made private, because the
    kept plane is built from them. `_correct`, `_map` and the lattice leave, together with the self-checks of them
    alone: the self-check goes from 13 checks to 5, its limits unchanged.
  - *Page 7 and the code map* joined Phase 1's rows: acceptance 1 and the static gate need them.
  - *Small choices.* The chain's key `insert=cpu` stays, the sizes suite keeps its form names, and the null
    workflow's orphaned comment moved to its type.
- **Phase 2.**
  - The serial reference uses the toy's own plane values (weight times prepared value).
  - SIMPLE's sixth forced layout was added. The rule-with-three-ranges case was removed, because acceptance 2
    forbids `nranges=` under `src/test`; the rule is still exercised at its default range count.
  - `walk_range`'s nine arguments are carried in records (rule `arity`).
  - The code map joined Phase 2's row.
- **Phase 3.**
  - "Invent nothing" was read as: names derived from the type follow it (the workspace type, the finaliser, the host
    adapter, the tester's entries, the named-only sub-suites); no other binding changed.
  - The ruling's move under version control was done with `mv`, because version control is read-only in this run.
- **Phase 4.**
  - Page 13's measurement tables of the `insert` workflow stay as its record, under a sentence saying the workflow
    left.
  - The README's table drops the `insert` row and says the insertion's 0.83 in its text.

## Deviations from the plan

- **The PCG toy was renamed.** Section 2 called the PCG's names "rename only" for the ledger. Rule `mirror` ties a
  mirrored line to the toy module's stem, so the ledger could not name SIMPLE's owner without renaming the toy.
  - Phase 3 stopped on it, and the maintainer ruled "Rename it" (`spec/rulings.md`, 2026-12-04). The ruling is
    recorded in section 2's row and the file table.
  - The rename changed no behaviour: counts, digests and every `RECON_PCG_TOLERANCES` error are the same.
- **Files outside the original table**, each added to its phase's row first (or, for page 7 in Phase 1, just
  after its edit), with the reason in Progress: page 7 and the code map (Phase 1), the code map (Phase 2), and the
  rename's files (Phase 3, by the ruling).
- **Decision 4's expectation** that `oracle_grid_volume` and `_transform` leave did not hold: the kept plane uses
  them.
- **One edit of Phase 3** duplicated a stretch of the PCG module through a wrong anchor. It was reversed exactly and
  checked against HEAD's diff before anything was built.

## Evidence against the baseline

- **Builds** (every phase): Debug and Release from scratch with `MLXF_WERROR=ON` gave zero warnings, and the fast
  gate passed 15 of 15 in both, with the GPU (the Apple M5 Ultra).
- **Static gates.** `check_tree` passes, with `check_rules.py` including `mirror` and `humandocs`. Both formatters
  ran on every Fortran file touched.
- **Off state.** `check_toy_offstate.sh --exec` passes, with the polar, neighbourhood and strategy tables
  byte-identical to the base's.
- **Counts** (`records/phase*/counts*`, against `records/counts_base_all_table.tsv`). Every suite that stayed keeps
  the base's count, except where a phase changed what it asserts, each change accounted for in Progress:
  - `seam` −24, `kernel_sources` −2, `oracle_gridding` 14 → 6;
  - the three deleted suites;
  - `reconstructor` (was `reconstructor_pcg`) 453 → 471;
  - `pftc_shsrch_grad` 137 → 139.
  - `unit_core`'s `registry` counts 35 or 37 by allocator reuse, in the base too.
- **Calibrations** (contract 3). No number moved. The PCG's accumulators stay inside the frozen 3.013e-6 against the
  oracle (at most 1.51e-6, *measured*). All 300 `RECON_PCG_TOLERANCES` error lines are unchanged through Phase 3 and
  the rename.
- **The PCG accumulation**, reported and not gated: the bytes changed once, in Phase 2, by the order of the sums.
  - The largest relative difference of a solved map is 1.906e-6 (N = 16, seed 1, 5 iterations; *measured*,
    `records/phase2/pcg_base_vs_phase2.txt`).
  - The packed accumulators differ by at most 3.2e-8 of their largest value.
- **The chain's digests.** The assignments equal the base's. The poses and maps moved in Phase 2 with the
  accumulation and are unchanged since (`records/phase2/chain`, `phase3/chain`, `phase3/chain_renamed`,
  `phase4/chain`).
- **Executables:** the base `exe/mlxf_test_exec_base_release` (SHA-256
  `7d5a892a43531d8a9853199f6ab2cb1bcf3d60b7bde9e933b969f89db1948706`) and the end
  `exe/mlxf_test_exec_end_release` (SHA-256 `afcf7735358bedb2b2d62880792686c1b1c5274705e1ca1849dcd7f74fb39de1`).

## What is left open

- **Planned notes that name the old PCG names**, not edited by the ruling (the notes' index is the controller's):
  - `doc/implementation_notes/README.md`: `reconstructor_pcg` (1).
  - `planned/mlxf_cuda_blackwell.md`: `mlxf_toy_reconstructor_pcg` (1), `reconstructor_pcg_n32` (1).
  - `planned/mlxf_hybrid_workflow_batch.md`: `mlxf_toy_reconstructor_pcg` (5), `_mlx` (1), `_tester` (3),
    `_tester_solve` (1), `_workspace` (1), `reconstructor_pcg` (7), `reconstructor_pcg_n32` (3),
    `reconstructor_pcg_teams` (2), `reconstructor_pcg_workspace` (1).
  - `planned/mlxf_modes_and_integration.md`: `simple_reconstructor_pcg` (1).
  - `planned/mlxf_publication.md`: `reconstructor_pcg` (1).
  - `planned/mlxf_safeguards_cpu.md`: `reconstructor_pcg` (1).
  - `planned/mlxf_scientific_examples.md`: `simple_reconstructor_pcg` (1).
  - `planned/mlxf_simple_crossings.md`: `simple_reconstructor_pcg` (1).
  - `planned/mlxf_toy_catchup.md`: `mlxf_toy_reconstructor_pcg` (4), `_accum` (4), `_mlx` (1), `_tester` (3),
    `_tester_solve` (2), `reconstructor_pcg` (3), `simple_reconstructor_pcg` (6).
  - `planned/mlxf_user_aids.md`: `mlxf_toy_reconstructor_pcg_workspace` (1).
- **Rank 5c's Blackwell checkout.** `scripts/cuda_session.sh` now runs `reconstructor_n32`, so a session there needs
  the tree that holds this result (the plan's queue already says so).
- **Two observations from the base, not acted on.**
  - Under `device=cpu`, `unit_kernels`' `hybrid_cycle` fails one check, because its GPU chain runs whatever
    `device=` says. The gate's `device=all` passes.
  - The `registry` count varies by allocator reuse.
- **A NaN sample.** A record of NaNs is skipped by the toy's walk where SIMPLE deposits it, because the house rule
  allows no `==` on reals. The ledger declares it.

## For the launch of Parts B and C

- **Names.**
  - The PCG toy is `mlxf_toy_reconstructor`, type `reconstructor`, test suite `reconstructor`, and named-only
    `reconstructor_n32` and `reconstructor_teams`.
  - The free names `mlxf_toy_reconstructor*` were the gridding toy's until Phase 1; nothing of that toy remains.
  - The file table's rows for Parts B and C name no PCG file, so nothing there needs a rename.
- **The search object** (`mlxf_toy_pftc_shsrch_grad`).
  - The joint solve's box now honours a collapsed angular domain.
  - `set_limits` takes `lims(:,:)`.
  - Its set-ups' dummy lists differ from SIMPLE's by the builder, `lims_init`, `coarse_init` and `solver`, declared
    in the ledger. Decision 10's `new_alternating` and `minimize_in_cell` will add to that block.
- **The ledger's pin** is `ffe9b60a9`, and the header says which items were taken there. Phase 10's premises are
  read against the same commit.
- **`bench_kernel_forms`** keeps the suites `probe`, `tail`, `reduce`, `sizes`, `select` and `waits`.
  `bench_workflow` has no `insert`, and `run_workflow.sh all` runs `match reproject pose pcg shift joint view
  hybrid`.
- **The base for Phase 10's bracket.** The end executable above is the tree Part B starts from; the base executable
  is Phase 0's.
- **What Part A changed in what Part B measures: nothing.** `match` and the polar fill are untouched since the base
  (their counts and the off-state tables are unchanged).

## Text for the controller

**The roadmap's row:**

> Toy fill catch-up, Part A (`mlxf_fill_a`, 2026-12-04, M5 Ultra): delivered. The gridding family left with SIMPLE's
> gridding reconstructor; the PCG toy accumulates as SIMPLE's `ffe9b60a9` (one sweep into half accumulators, bytes
> of a serial reference at every team), sums its density's shells in SIMPLE's order, takes SIMPLE's transform rule,
> and carries SIMPLE's names (`mlxf_toy_reconstructor`, `reconstructor`); the joint solve keeps the angle in a
> collapsed domain; the ledger is pinned at `ffe9b60a9`. Next: Parts B and C (`mlxf_fill_bc`), to be specified.

**The history's entry** (`doc/history/2026-12.md`, newest first):

> 2026-12-04. Run `mlxf_fill_a` (Part A of the toy fill catch-up) delivered on the M5 Ultra, base `f72822d`, SIMPLE
> read at `ffe9b60a9`. Deleted: the gridding reconstructor's miniature, its workflow `insert`, the pull and its
> pre-pass, the insertion probe and the gridding oracle's entries without a user (self-check 13 → 5 checks, now in
> `mlxf_oracle_gridding_tester`). The PCG toy took SIMPLE's accumulation (bytes moved once: the solved map by at most
> 1.9e-6 relative), SIMPLE's layered shell sums and transform rule; the joint solve keeps the angle in a collapsed
> angular domain. Stop and ruling: the ledger could not name SIMPLE's renamed owner without renaming the toy (rule
> `mirror`); the maintainer ruled "Rename it", and the PCG toy is `mlxf_toy_reconstructor`, type `reconstructor`,
> with no change of behaviour. No calibration moved; Debug and Release clean, fast gate 15/15, off-state tables equal.

**The crossings ledger** (`planned/mlxf_simple_crossings.md`, decision 24's kind C):

> C (closed by `mlxf_fill_a`, 2026-12-04): the toys caught up with SIMPLE `ffe9b60a9`: gridding reconstructor
> removed, PCG accumulation and shell sums in SIMPLE's form, `rec_fft_measured`, the collapsed joint domain, and
> SIMPLE's PCG names (`simple_reconstructor`, `reconstructor`). Nothing crossed to SIMPLE.

## Proposals (skills and CLAUDE.md, not edited)

- `mlxf-modern-fortran`'s testing reference could say that a scripted edit's anchor must be unique and found before
  the edit's position is used. A Python `str.index` on a prefix of a longer name duplicated a file stretch in
  Phase 3.
- `mlxf-agent-runs` could note that a plan's "rename only" of a ledger line implies renaming the toy whenever the
  owner's module stem changes (rule `mirror`).

## The commit message

```
Toys catch up with SIMPLE ffe9b60a9 (Part A): gridding family out, PCG toy in SIMPLE's form and names

SIMPLE reconstructs by PCG only since f2d47c6ac and accumulates in a new order since bf3de7ae8. The toys follow.

Gridding family removed (SIMPLE removed its gridding reconstructor): the toy reconstructor, its workspace, graph and
pull forms, its driver calc_3Drec, its host fixture and tester; the benchmarks of the reconstructor, the insertion
probe and the workflow insert; the pull and pre-pass kernels' source records; the kernel-forms suite insert (the
probe's spec and window coefficients moved into mlxf_bench_kernel_forms_src for the sizes suite); the gridding
oracle's entries without a user (correct, map, the lattice; volume and transform made private) and the insertion
fixture's but seeded_case; 24 test definitions; the ledgers' lines; run_workflow.sh's insert. The oracle's
self-check (5 checks) runs in the new mlxf_oracle_gridding_tester.

The PCG toy takes SIMPLE's accumulation at ffe9b60a9: accumulate_batch without nranges, one sweep per particle and
symmetry copy into half accumulators (hlims, hrow, mate and sink rows), pv records one plane per task; the tester's
serial reference after accumulate_fullrow is held to the oracle and the walk to its bytes at every team and layout.
The density's shell sums take SIMPLE's layer order; the host plans by SIMPLE's rec_fft_measured; the joint solve
keeps the seed's rotation in a collapsed angular domain. By the maintainer's ruling the PCG toy carries SIMPLE's
names: mlxf_toy_reconstructor, type reconstructor, suite reconstructor. The mirror ledger is pinned at ffe9b60a9.
Pages, policies, the README and the how-tos take the code as it is; the code map is regenerated.

Deleted:
  src/test/toys/recon/mlxf_reconstructor_host_fixture.f90
  src/test/toys/recon/mlxf_toy_matcher_3drec.f90
  src/test/toys/recon/mlxf_toy_reconstructor_workspace_graph.f90
  src/test/toys/recon/mlxf_toy_reconstructor_workspace_pull.f90
  src/test/toys/recon/mlxf_toy_reconstructor_pcg.f90          (renamed to mlxf_toy_reconstructor.f90)
  src/test/toys/recon/mlxf_toy_reconstructor_pcg_accum.f90    (renamed to mlxf_toy_reconstructor_accum.f90)
  src/test/toys/recon/mlxf_toy_reconstructor_pcg_mlx.f90      (renamed to mlxf_toy_reconstructor_mlx.f90)
  src/test/toys/recon/mlxf_toy_reconstructor_pcg_workspace.f90 (renamed to mlxf_toy_reconstructor_workspace.f90)
  src/test/toys/recon/mlxf_toy_reconstructor_pcg_tester.f90   (renamed to mlxf_toy_reconstructor_tester.f90)
  src/test/toys/recon/mlxf_toy_reconstructor_pcg_tester_solve.f90 (renamed to mlxf_toy_reconstructor_tester_solve.f90)
  src/test/bench/mlxf_bench_reconstructor.f90
  src/test/bench/mlxf_bench_insert_probe.f90
  src/test/bench/mlxf_bench_workflow_insert.f90
Replaced in place (the gridding toy's files, now the renamed PCG toy's):
  src/test/toys/recon/mlxf_toy_reconstructor.f90, mlxf_toy_reconstructor_mlx.f90,
  mlxf_toy_reconstructor_workspace.f90, mlxf_toy_reconstructor_tester.f90
New:
  src/test/oracles/mlxf_oracle_gridding_tester.f90
  src/test/toys/recon/mlxf_toy_reconstructor_accum.f90
  src/test/toys/recon/mlxf_toy_reconstructor_tester_solve.f90
  doc/implementation_notes/completed/mlxf_toy_fill_catchup_a_report.md
```
