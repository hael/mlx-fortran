# The CPU and GPU workflows: each toy run as SIMPLE runs, on the CPU alone and with the GPU (runs `mlxf_workflows_a` and `mlxf_workflows_b`, on the M5 Ultra)

Status, 2026-11-28: planned; ruled as recommended by Hans, 2026-11-28 ("Rule as recommended"), every decision
of section 3, after his approval of the idea the same day ("I am happy with this. [...] Make a plan"). Two runs on the M5 Ultra (30
cores, 103.1 GB, the only GPU and the only machine that builds the library), one at a time, each in a copy of
the checkout: Part A (`mlxf_workflows_a`, Phases 0 to 4) and Part B (`mlxf_workflows_b`, Phases 10 to 14),
which launches when Part A is committed. Base: the commit that holds this plan (each run pins its hash in its
first phase and records it). Written at `97c91ff` with the maintainer's uncommitted formatter pass over 31
Fortran files in the tree; Part A was launched on Hans's go of 2026-11-28 with that pass still uncommitted, so
it is part of Part A's base as working-tree edits (section 9). SIMPLE is pinned at
`28c753993`, the mirror ledger's pin, read with `git -C ~/src/SIMPLE show 28c753993:<path>` only and never
edited, linked or required. Supersedes: none. Depends on: the toys of K1 to K8 (validated: yes, each by its
report), `scripts/run_parts.sh` (validated: yes, in use since K1), FFTW 3.3 in single precision with its
OpenMP library (validated: no; Homebrew's 3.3.11 is on the M5 with `libfftw3f_omp`, never yet linked here).

## 1. Why

Since milestone 1 every speed in the record is a fused GPU kernel against the same computation as MLX
operations on the GPU. Only dense polar scoring was timed against a threaded CPU code (1.76e7 pairs per second
on the GPU against 3.75e6 for SIMPLE's `block_prod` on 30 cores, *measured* in milestone 1, since outdated by a
change of that kernel). For the other stages the CPU's cost is an estimate: about 12 ns per projected sample
and about 1.9 GFLOP/s per thread for insertion (*derived* from a recorded run), and nothing at all for pose
refinement and the PCG solve. MLX's own CPU device is no stand-in: it keeps one core busy (insertion 6.54 s per
batch of 500 planes on it, *measured*, against an estimated 0.05 s on 30 threads).

Hans, 2026-11-28: "run the toy in CPU only mode using the given nparts/nthr, thus mirroring a SIMPLE CPU-only
execution route. Next, [run] the toy workflow in the same setting but with the GPU acceleration on"; "I do not
want a dependency on SIMPLE because it doesn't fit with the generality of the library. It doesn't have to
match exactly, it could just give a ballpark idea as to what speedups we can expect when using the GPU as a
co-accelerator for jobs that would normally run with nparts=3 nthr=10 on the CPU side of the M5"; and it should
be something "my developers" and "other potential users of the library" can run on their machines.

So this plan delivers one command that runs a toy's workflow twice in the same `nparts` × `nthr` setting, on
the toy's own OpenMP host route and then with the GPU, and prints the two side by side, stage by stage.

## 2. Contract

1. **What a number means.** The CPU pass is the toy's host route: plain Fortran in single precision under
   OpenMP, in the mirror's shape. It is named "the toy's CPU route" everywhere. No output, page or message
   calls it SIMPLE's time, and no speed-up over SIMPLE is claimed from it.
2. **The same setting on both sides.** Both passes use the same `nparts` processes with `nthr` threads each,
   the same sizes, seeds and work. The GPU pass adds the one GPU, shared by the parts. The ratio is capacity
   added to that CPU allocation (roadmap decision 3), never the GPU alone against all cores.
3. **No dependency on SIMPLE.** Nothing of SIMPLE is linked, included, read at build or run time, or needed to
   reproduce a number. The library's rule stands: no SIMPLE type, constant or naming enters `src/core` or
   `src/defs`.
4. **The library does not change.** No file under `src/core` or `src/defs` is edited. FFTW is linked to
   `mlxf_test_exec` only, when found; the library, its package files and its install never name it.
5. **The off-state invariant.** With no workflow run, nothing that exists today changes: every existing test,
   benchmark row format and digest is as at the base. The identity set (364 lines) is byte for byte the
   base's at one thread, and `scripts/check_toy_offstate.sh --exec` passes unchanged. A host route's new
   transform is chosen by a member that defaults to today's path (decision 7).
6. **The seam's shape stays.** Host files import no MLX name and compile in `test/offstate` without the
   library and without FFTW; the host's knowledge of the device stays one guarded call per procedure.
7. **No gate on speed.** A workflow in which the GPU pass is slower is reported as it is. No kernel is kept,
   removed or made a default on this plan's evidence.

### What the check found (2026-11-28, at `97c91ff` and SIMPLE `28c753993`)

- **Host routes today.** Two of five classes run with `l_mlx` false: the polar calculator (blocks under
  `!$omp parallel do`, its inverse transform a direct sum over a table `idft_e`,
  `mlxf_toy_polarft_block.f90`) and the gridding reconstructor (`insert_plane_oversamp`, the colours of h
  lines under the team). `projector`, `reconstructor_pcg` and `cartft_calc` refuse with "the toy has no host
  route". `doc/policies/toy_example_policy.md`, section 8, point 4, says both existing routes are "never
  timed"; this plan changes that sentence by Hans's decision.
- **The parts machinery exists.** Six benchmarks read `nparts=`, `part=`, `nthr=` and `go=`;
  `wait_for_go_file` is in `mlxf_test_utils`; `scripts/run_parts.sh` starts the parts, gates them on the go
  file, guards the summed footprint and records each part's rate, footprint and MLX peak.
- **The insertion's host route is not reachable by a timing key.** `bench_reconstructor` times `form=graph`,
  `pull` and `null`; the host route runs only inside its identity checks (`insert_all` with `form=-1`).
- **An optional host library has a precedent.** `test/CMakeLists.txt` links Accelerate to `mlxf_test_exec`
  only and sets `MLXF_HAVE_BLAS`; `mlxf_bench_blas.f90` declares its two `bind(c)` interfaces under that
  definition. Rule `cbind` forbids `bind(c, name='mlx_...')` outside the generated layer and rule `libc` the C
  library's names; neither covers FFTW.
- **The polar cases are not in the repository.** `bench_polar_table` reads a key = value file of cases
  (`cases=`), which lives in a run's keep folder. A command for other people's machines needs its sizes built
  in.
- **SIMPLE's report layout** (`src/fileio/simple_bench_io.f90`): `BENCH/<FAMILY>_BENCH_PART<p>.txt`, one
  record appended per report, opened by the lines `*** BENCHMARK RECORD ***`, `record family    : ` and
  `record partition : `, then a context block and the stage times as `label : value` lines.
- **The projector map's finding** (`build/review_map_projector.md`, 2026-11-28): because the projector has
  no host route, its toy never shows the guard beside a real host body. Part B closes that for three classes.

## 3. Decisions and rulings

Ruled as recommended (Hans, 2026-11-28: "Rule as recommended"), decisions 1 to 17 and the defaults below.
Quantities are in the text; numbers are never reused.

1. **The command.** `scripts/run_workflow.sh <workflow|all> [nparts=3] [nthr=10] [size=bench|small]
   [passes=9] [mode=both|cpu|gpu] [out=<dir>]`. It runs the CPU pass, then the GPU pass, through
   `scripts/run_parts.sh`, and prints the summary table. Behind it: `mlxf_test_exec test=bench_workflow
   suite=<workflow> mode=cpu|gpu nparts= part= nthr= go= size= passes=`, a row of the registry's `BENCHES`
   table. A key a suite does not read stops it, as in `bench_projector`.
2. **Five workflows,** each the canonical call order of its toy, as its tester's chain and its benchmark
   already drive it:

   | Workflow | Toy classes | Stages timed (SIMPLE's BENCH name where one exists) | Work, and how the parts share it |
   | --- | --- | --- | --- |
   | `reproject` | `projector`, `polarft_calc` | `pad_fft`, `expand_cmat`, `vol_pad2ref_pfts_opt`, `memoize_refs` (`prep_refs`, `memoize_refs`) | one state, both halves; **every part does all of it**, as every part of SIMPLE prepares its own references |
   | `match` | `polarft_calc`, `eul_prob_tab` | `memoize_ptcls`, `fill_tab`, the draw and assignment (`fill_tab`, `assign`) | the particles are split among the parts |
   | `pose` | `cartft_calc`, `cartft_pose_opt` | the reference's preparation, the batches' solves (`align`) | the particles are split among the parts |
   | `insert` | `reconstructor`, `calc_3Drec` | the planes' preparation, `insert_planes_batch`, `compress_exp`, `sampl_dens_correct` (`rec`) | the planes are split among the parts |
   | `pcg` | `reconstructor_pcg`, `pcg_solver` | `set_raw_accum`, `end_accum`, the solve at 2 and at 5 iterations | both halves in **one process with `nparts` × `nthr` threads** (the assembly is one step of a job, not a part's) |

3. **Sizes are built in,** as named constants of `src/test/framework/mlxf_test_defs.f90` (a record per
   workflow and size), not read from a file.
   - `size=bench` (the M5's sizes, those of the existing benchmarks): box 160 everywhere; `reproject` 2,500
     directions, `pftsz` 182, shells 2 to 62; `match` 2,500 references per half, one state, 6,000 particles
     in all; `pose` 20 batches of 50 × `nthr` particles per part; `insert` 6,000 planes in batches of 500;
     `pcg` the padded 320³ grid.
   - `size=small` (for a 16 GB Mac): box 64 everywhere, the counts chosen by the run in the phase that adds
     the workflow under this rule, then frozen: at `nparts=3 nthr=10` on the M5 a timed pass of either mode
     takes between 0.2 s and 30 s, and a part's peak footprint stays under 2 GiB (*guessed* bounds).
4. **Modes.** `mode=cpu`: every toy object is made with `l_mlx=.false.`; the timed section makes no MLX call
   (the report prints MLX's peak memory, which must be 0). `mode=gpu`: `l_mlx=.true.` with the forms the K
   runs kept, set explicitly through the classes' setters (K1's fused tail, K2's fused gather with the device
   route into the calculator, K5's fused pose kernel, K6's pull; the PCG solve and the classic reductions as
   graphs). No default of a class changes.
5. **Work is fixed, wall time is the measure.** A workflow's work is the same in both modes. The headline of a
   mode is the seconds from the go file to the last part's exit over its timed passes, divided by the passes.
   The ratio is CPU seconds over GPU seconds. Stage times come from one separate profile pass per mode, in
   which each stage ends evaluated; the profile pass is never the headline (an evaluation barrier per stage
   slows the GPU pass).
6. **The host transform is FFTW,** single precision, optional, for `mlxf_test_exec` only.
   - Found through `FFTW_ROOT`, pkg-config (`fftw3f`) or Homebrew's prefix; when found, the definition
     `MLXF_HAVE_FFTW` and the libraries `fftw3f` and, when present, `fftw3f_omp` (else `fftw3f_threads`, else
     serial 3D transforms with one printed line) go on `mlxf_test_exec`. Configuration prints which.
   - One module, `src/test/framework/mlxf_test_fftw.f90`, holds every `bind(c)` interface to FFTW and a stub
     branch without the definition (a status and the message "built without FFTW"). Plans are made serially,
     outside any parallel region; inside a region only the new-array execute calls run.
   - Without FFTW, `mode=cpu` of `match`, `reproject` and `pcg` is refused with one line that names the
     install (`brew install fftw`, or `FFTW_ROOT`); `insert` and `pose` run. `mode=gpu` never needs FFTW.
7. **One new member, `l_fft`,** in the toy's `parameters` record, default false. The polar host route keeps
   its direct sum as the default, so that the off-state table and every existing digest keep their bytes; the
   workflow sets `l_fft` true and the row transform is FFTW's. The new host routes of Part B have no direct
   sum: without FFTW their `new` is refused with the message of decision 6.
8. **The new host routes follow the toys' mirror rule** (`doc/policies/toy_example_policy.md`, section 2):
   SIMPLE's procedure names and loop order where the toy mirrors a SIMPLE procedure, read at the pin, in
   single precision, with the team as SIMPLE's (one direction, particle or plane per iteration of a
   `parallel do` with an explicit schedule). Each replaces the refusal "the toy has no host route". This is
   how the two existing host routes were written; nothing of SIMPLE is linked or included.
9. **A host route is judged before it is timed,** against the double-precision oracle of its toy, within the
   bound already frozen for that quantity, the host route's where one exists and the device route's otherwise
   (*measured*, in the K run that froze it):
   - polar scores: `POLAR_SCORE_TOL` and `POLAR_CC_TOL`;
   - projected sections: `PROJ_FIXTURE_ERR`, and through the dense score `PROJ_CHAIN_ERR_HOST`;
   - the pose objective and its derivatives: `CARTFT_OBJ_ERR`, `CARTFT_GRAD_ERR`, `CARTFT_MAT_ERR`;
   - the PCG iterates: the bounds `mlxf_toy_reconstructor_pcg_tester` holds the device to;
   - the insertion: its existing bit identity with the pull.
   A host route that cannot meet its bound is a stop, never a wider bound.
10. **The two modes agree.** At `size=small` each workflow's output (the references, the table's entries, the
    refined poses, the expanded grids, the map) is compared between `mode=cpu` and `mode=gpu` at one part:
    within the sum of the two routes' frozen bounds, and bit for bit where the K run proved identity (the
    insertion). Asserted by `bench_workflow suite=<workflow> mode=agree`.
11. **The baseline is shown not to be a strawman.** Reported with a flag, never gated (the numbers are
    *guessed* or *derived*):
    - thread scaling: each host stage's rate at one part with 10 threads over its rate with 1 thread; below
      6.0 the stage is flagged "weak scaling";
    - a reference cost per thread where one is in hand; above three times it the stage is flagged "slow
      baseline" and the ratio printed: `match` 15 thread-microseconds per pair (three times the 5.0 of
      SIMPLE's commit message, on an M2 Ultra), `reproject` 36 thread-nanoseconds per sample (three times
      the *derived* 12), `insert` 9 thread-milliseconds per plane copy at box 160 (three times 5.7 Mflop at
      the *derived* 1.9 GFLOP/s). `pose` and `pcg` have no reference and say so.
12. **The timing protocol.** The machine idle (the one-minute load under 1.0 before each go, recorded); per
    mode a warm pass, then `passes=9` timed passes, the median of the 6 that remain after the 3 slowest are
    dropped (the house convention); two invocations per mode, interleaved CPU, GPU, CPU, GPU. A workflow whose
    pass exceeds 60 s runs 3 passes and reports all three. The spread allowed between a mode's two invocations
    is frozen in Phase 0 as twice the base's own spread on `bench_reconstructor` at three parts, and not under
    2 %; beyond it a third invocation is run and all three are reported.
13. **The report follows SIMPLE's layout,** written by this repository's own
    `src/test/framework/mlxf_test_bench_io.f90`: `BENCH/WORKFLOW_<NAME>_<MODE>_BENCH_PART<p>.txt`, one record
    per invocation, the record header's three lines as SIMPLE's, a context block (workflow, mode, size,
    `nparts`, part, `nthr`, the sizes, the forms, MLX's and FFTW's versions, the chip, the cores, the memory),
    then one `label : seconds` line per stage with its share, the pass times, the peak resident size and MLX's
    peak. `scripts/workflow_summary.py` (standard library, Python 3.7) merges the parts into
    `BENCH/WORKFLOW_SUMMARY.md` and `.tsv`: per workflow the stages' CPU seconds, GPU seconds and ratio, the
    headline ratio with its spread, and the flags of decision 11.
14. **Timers stay out of the classes.** The workflow's driver, in `src/test/bench`, calls the toy's procedures
    in SIMPLE's order and times around the calls. No toy class gains a timer, a getter or a setter for this
    plan, except `l_fft` (decision 7) and the host routes themselves.
15. **Two runs, with a hold between.** Part A delivers the framework and the two workflows whose host routes
    exist (`insert`, `match`), and ends with the first table. Hans reads the command, the report's layout and
    the table before Part B is launched. Part B adds the three host routes and their workflows (`reproject`,
    `pose`, `pcg`) and the full table.
16. **Where the result is recorded.** A new page for people, `doc/algorithms/13_cpu_and_gpu.md`, with the
    measured table and what it does and does not mean (rule `humandocs`); a section "Compare the CPU and the
    GPU on your machine" in `README.md`; the benchmark paragraph of `doc/policies/test_environment_policy.md`;
    and section 8, point 4, of `doc/policies/toy_example_policy.md`, rewritten in the phase that changes each
    class.
17. **The tests enter existing sub-suites.** `MLXF_CTEST_BUDGET` stays 13. The fast gate may grow by at most
    2.0 s in Release (*guessed*, K7's allowance); beyond it the heavier check moves to the named-only
    `bench_workflow suite=<workflow> mode=agree`.

Defaults taken without a question (open to veto; ruled with the decisions): the workflows' names; the summary's file names; `l_fft` as
the member's name; `pcg` as one process with all threads; 6,000 particles and 6,000 planes as the split
workflows' work at `size=bench`; `nparts` × `nthr` above the machine's cores prints a warning and runs.

## 4. Not in this plan

- Any edit of SIMPLE, any link to it, and SIMPLE's integration, which is held (roadmap rank 4).
- A timing of SIMPLE's CPU code, and any statement that compares with it beyond the flags of decision 11.
- A chained iteration (reprojection, matching, insertion and solve as one job): its stage weights would be the
  toys', not a job's.
- A new kernel, a new form of an existing one, or a change of any default.
- The neighbourhood lists (K3), the shift maps (K4, nothing kept) and the classic strategies' reductions (K7)
  as workflows of their own; `match` is the dense table with its draw.
- CUDA: the workflows are built and run on the M5 only. Nothing in them is Metal-specific beyond the kernels'
  existing sources, so Part C of the CUDA plan may run them later.
- `src/core`, `src/defs`, `build/gen`, `.github/skills`, `CLAUDE.md`, `doc/architecture_principles.md`,
  `doc/history`, the roadmap.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0, 10 | none (measurement) | builds, static gate, fast gate, the identity set and the off-state check recorded on the base |
| 1 | tests-only (framework, FFTW, the command) | the common gate; the identity set and the off-state check equal Phase 0's; the planted violations of section 6 fail |
| 2 | tests-only (a benchmark's key) | the common gate; identity as above; the insertion's host route still equals the pull bit for bit |
| 3 | result-changing behind `l_fft`, identical with it off | the common gate; identity as above with `l_fft` off; decision 9's bounds with it on |
| 4, 14 | measurement and record | decisions 10 to 12; `check_rules.py`; the links of the new page resolve |
| 11, 12, 13 | additive (a refusal becomes a route) | the common gate; identity as above; decisions 9 and 10; the seam's ledgers and the off-state program |

The common gate, after every phase: Debug and Release built from scratch with `-DMLXF_WERROR=ON` (in the run's
own trees, by the recipe of its prompt), zero warnings; the fast gate; `scripts/check_tree.sh`; the touched areas'
`build/bin/mlxf_test_exec test=unit_<area>` with `MLX_ENABLE_TF32=0`; `scripts/check_toy_offstate.sh --exec`;
`scripts/restyle_fortran.py` and `scripts/format_use_blocks.py` on every touched Fortran file.

## 6. Acceptance

- **Frozen in this plan** (*measured* in earlier runs unless tagged): the bounds of decision 9, by their
  constants' names; the identity set's digest as Phase 0 records it on the base (the last verified value,
  for comparison only: SHA-256 `e2d65e88...33dba5` at `6102d7f`).
- **Frozen in Phase 0** (*measured* there): the spread of decision 12; the base's rates for the insertion at
  one and three parts and for the dense score at one part, which the GPU pass of Part A must reproduce within
  that spread before any ratio is reported.
- **Frozen in the phase that adds a workflow** (*guessed* rule, decision 3): the counts of `size=small`.
- **Reported, not gated:** every ratio; the flags of decision 11; the stage shares; the footprints.
- **Planted violations, each shown to fail and then removed:** an FFTW call inside a host file of a toy
  outside `mlxf_test_fftw` (a new rule `fftw` of `scripts/check_rules.py`: `fftwf_` names only in that
  module); a `bind(c)` to FFTW outside it; `MLXF_HAVE_FFTW` named in a file under `src/core`; a workflow's
  `mode=cpu` that makes an MLX array in its timed section (MLX's peak not 0, the run refuses the row); a host
  route perturbed by one unit in the last place of one weight (the agreement of decision 10 fails where
  identity is promised, and the oracle's bound where it is not, for a perturbation of 1e-3).
- **A real-data read is not part of this plan,** and no default is set. The table is for the M5 at the built-in
  sizes; the page says so.

## 7. Common rules and stop conditions

- No member of `parameters`, no key, no file and no public name beyond those this plan names. A procedure
  with more than five dummies takes a spec type; a mirrored procedure and its `_mlx` twin keep SIMPLE's list.
- No bound, tolerance or assertion is relaxed. A failing bound is a diagnosis.
- Fix as you go, with a row in the file table first, recorded in Progress.
- Nothing else builds or runs on the M5 while a pass is timed. Timed passes are never run in Debug.
- Unattended runs never commit; git is read-only.
- Each phase's Progress entry is written before the next phase starts.

**Stop and report** when: a file outside the table must change; a decision of section 3 contradicts the code;
a bound of decision 9 cannot be met; the identity set or the off-state check differs from Phase 0's; FFTW in
single precision is not found on the M5 in Phase 1; the machine cannot be made idle within 30 minutes; a GPU
rate of Phase 0 cannot be reproduced within the frozen spread; the fast gate would grow by more than decision
17 allows and the check cannot move; `MLXF_CTEST_BUDGET` would have to change.

**No ruling may waive:** zero warnings in Debug and Release; the off-state check; the identity set; the
contract's points 3 and 4 (no dependency on SIMPLE, no change of the library); decision 9's order (judged
before timed).

## 8. Phases

### Part A, run `mlxf_workflows_a`

#### Phase 0, the base (box: 60 min)

Pin the base's hash. Build Debug and Release, run the static and the fast gate, record the machine (chip,
cores, memory, compiler, MLX, mlx-c, FFTW). Record the identity set and the off-state check. Run, twice each:
`bench_reconstructor` at one part and through `run_parts.sh` at three parts with 10 threads (`form=pull`), and
the dense score of `bench_polar_table` at one part on the 2,500-reference case (the case's values are those
of decision 3; write them to a case file in the run's keep folder). Freeze the spread of decision 12.

Exit: both builds without warnings; the gates pass; the four rates recorded twice with their spread; the
frozen spread written in Progress; no edit outside the plan's Progress.

#### Phase 1, the framework (box: 180 min)

FFTW's detection in `test/CMakeLists.txt` (decision 6); `mlxf_test_fftw` with its stub branch, and its checks
(a batched inverse real transform of rows and a 3D real transform and its inverse against direct sums in
double, to 1e-5 of the largest value, *guessed*, at lengths 364 and 64³; plans made once, executed from a
team of 4 against 1 thread, bit for bit); `mlxf_test_bench_io` with a check that writes and reads back a
record; `mlxf_bench_workflow` with its keys, the two modes, the go file, the passes, the profile pass and a
`suite=null` workflow that does a fixed amount of host arithmetic; `scripts/run_workflow.sh` and
`scripts/workflow_summary.py`; the rule `fftw`; the off-state project compiles the stub branch.

Exit: `scripts/run_workflow.sh null nparts=3 nthr=10 size=small` writes six part files and a summary whose
two modes agree within the frozen spread; the planted violations of section 6 that concern Phase 1 fail and
are removed; the common gate; the library's link line and `scripts/check_install.sh` show no FFTW.

#### Phase 2, the workflow `insert` (box: 90 min)

The workflow's driver (the planes' preparation, `insert_planes_batch`, `compress_exp`, `sampl_dens_correct`)
in both modes at both sizes; `mode=agree`; the sizes of `size=small` frozen; the scaling and the reference
cost of decision 11 measured at one part.

Exit: `mode=agree` passes (bit for bit); the GPU pass at three parts reproduces Phase 0's rate within the
frozen spread; a first row of the table in Progress, with its flags; the common gate.

#### Phase 3, the workflow `match` (box: 210 min)

`l_fft` (decision 7) and the polar host route's row transform through `mlxf_test_fftw`, plans per team made
before the region; the checks of decision 9 with `l_fft` on, for three seeds and both objectives the host
route has; the workflow's driver in both modes at both sizes; `mode=agree`; `size=small` frozen; decision 11's
measurements; the policy's sentence on the polar host route.

Exit: with `l_fft` off the identity set and the off-state table are Phase 0's bytes; with it on the scores
meet `POLAR_SCORE_TOL` and `POLAR_CC_TOL`; the transform by FFTW is at least 1.30 times faster than the direct
sum at the bench size (the house rule for a second path; recorded with its number); `mode=agree` passes; the
GPU pass at one part reproduces Phase 0's dense rate within the frozen spread; the common gate.

#### Phase 4, the first table and the record (box: 120 min)

Decision 12's protocol for `insert` and `match` at `nparts=3 nthr=10 size=bench`, and at `size=small`. The
page `doc/algorithms/13_cpu_and_gpu.md` with the two workflows; the README's section; the benchmark paragraph
of the test policy; the report `doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_a_report.md` in the
how-to's order, with a commit message.

Exit: `BENCH/WORKFLOW_SUMMARY.md` for both workflows and both sizes in the run's keep folder, with every
invocation's files; `scripts/check_tree.sh` passes; the report lists every file changed and every flag.

**Hold (Hans):** the command's surface, the report's layout, the page's wording, the first table.

### Part B, run `mlxf_workflows_b` (after Part A is committed)

#### Phase 10, the base (box: 45 min)

As Phase 0, on Part A's commit; in addition Part A's two workflows are run once at `nparts=3 nthr=10
size=bench` and must reproduce Part A's ratios within the frozen spread.

Exit: as Phase 0's, and the two ratios reproduced.

#### Phase 11, the projector's host route and the workflow `reproject` (box: 240 min)

`pad_fft` (the padded real cube, FFTW's 3D transform, the division by M³), `expand_cmat` (the cyclic maps and
the Friedel mate, into a host cube) and the gather of `fproject_polar_batch_opt` (three taps per axis of the
window's polynomial, each axis divided by its sum, one direction per iteration under the team), as host
bodies beside the guarded calls; `get_cmat`, `is_expanded`, `kill_expanded` and `kill` on the host state;
`vol_pad2ref_pfts_opt` on the host route into the calculator. The refusal "the toy has no host route" and its
checks in the seam's sub-suite become cycles. The workflow, `mode=agree`, `size=small`, decision 11.

Exit: decision 9's bounds for the sections and through the dense score; `mode=agree` passes; the mirror and
seam ledgers hold; the off-state program makes a projector, which refuses only for want of FFTW; the common
gate; a row of the table in Progress.

#### Phase 12, the Cartesian calculator's host route and the workflow `pose` (box: 270 min)

The evaluation of one particle at one pose on the host (the 27-voxel gather with its derivatives over the
band's pixels, the 23 sums in double as the device's host side keeps them), called by `cartft_pose_opt` with
one particle per iteration of the team's loop, each carrying its solve to the end, as SIMPLE's thread does.
The refusal becomes a route; the workflow, `mode=agree` (the refined poses within the solver's tolerance
`CARTFT_SOLVE_TOL` of the device's, and the planted poses recovered as the tester demands), `size=small`,
decision 11 (scaling only).

Exit: decision 9's three bounds; `mode=agree` passes; a particle's result does not depend on the team (4
threads against 1, bit for bit); the ledgers and the off-state program; the common gate; a row of the table.

#### Phase 13, the PCG reconstruction's host route and the workflow `pcg` (box: 270 min)

The five operator procedures on host arrays with FFTW's threaded 3D transforms at twice the box (`mask_mul`,
`apply_normal`, `apply_normal_kernel`, `apply_precond`, `dot_real_volume`), the host `pcg_solve` in
`mlxf_toy_pcg_solver` with the inner products summed in double, the assembly (`set_raw_accum`, `end_accum`).
The refusal becomes a route; the workflow at 2 and at 5 iterations, `mode=agree`, `size=small`, decision 11
(scaling only).

Exit: the tester's bounds for the iterates and the maps on the host route; `mode=agree` passes; the maps
repeat bit for bit at a fixed team; the ledgers and the off-state program; the common gate; a row of the
table.

#### Phase 14, the full table and the record (box: 150 min)

Decision 12's protocol for the five workflows at `nparts=3 nthr=10`, both sizes; in addition `nparts=1
nthr=30` and `nparts=6 nthr=5` at `size=bench`, one invocation each, reported beside the main table. The page
`13_cpu_and_gpu.md` completed, with the stage shares and what the next bottleneck is in each workflow; the
pages 06 to 09 gain one line each that points to it; the README's section; the toy policy's section 8, point
4, in its final form; the report `mlxf_cpu_gpu_workflows_b_report.md` with a commit message.

Exit: the summary for five workflows, three settings and two sizes in the keep folder; `check_rules.py`
reports every rule holding; `scripts/release_gate.sh` passes; the report lists every flag, every file changed
and what is left open.

### File table

| File | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_cpu_gpu_workflows.md` | Progress only | each |
| `doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_a_report.md`, `doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_b_report.md` | new: the reports | 4, 14 |
| `doc/algorithms/` (folder) | new page 13; its line in the folder's index; one pointing line in pages 06 to 09 | 4, 14 |
| `README.md` | the section on comparing the CPU and the GPU | 4, 14 |
| `doc/policies/toy_example_policy.md` | section 8, point 4 | 3, 11, 12, 13, 14 |
| `doc/policies/test_environment_policy.md` | the benchmark paragraph | 4, 14 |
| `doc/code_base_map.md` | regenerated | 1, 2, 3, 4, 11, 12, 13, 14 |
| `test/CMakeLists.txt` | FFTW's detection, `MLXF_HAVE_FFTW`, the sources' list if needed | 1 |
| `cmake/` (folder) | a find module for FFTW, if needed | 1 |
| `test/offstate/` (folder) | the stub branch compiled; the classes asked for their host routes | 1, 3, 11, 12, 13 |
| `src/test/framework/` (folder) | new `mlxf_test_fftw`, `mlxf_test_bench_io` and their testers; `mlxf_test_defs` (sizes, flags' figures, `l_fft`); the registry's rows; `mlxf_test_utils` if needed | 1, 2, 3, 4, 11, 12, 13, 14 |
| `src/test/bench/` (folder) | new `mlxf_bench_workflow` and one submodule per workflow; `mlxf_bench_reconstructor` if a shared helper moves | 1, 2, 3, 4, 11, 12, 13, 14 |
| `src/test/toys/recon/` (folder) | `insert`: no class change expected (if needed); `pcg`: the host operator, `pcg_solve`, testers, fixture | 2, 13 |
| `src/test/toys/polar/` (folder) | `l_fft` and the row transform; `vol_pad2ref_pfts_opt` on the host route; testers, fixture | 3, 11 |
| `src/test/toys/projector/` (folder) | the host route; testers | 11 |
| `src/test/toys/cartft/` (folder) | the host evaluation; testers, fixture | 12 |
| `src/test/toys/mlxf_toy_seam_tester.f90` | `l_fft` cycled if the seam's sub-suite needs it; refusals become cycles | 3, 11, 12, 13 |
| `src/test/oracles/` (folder) | if a host route needs a quantity an oracle does not yet return (if needed) | 3, 11, 12, 13 |
| `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | new | 1, 2, 3, 4, 11, 12, 13, 14 |
| `scripts/run_parts.sh` | if the workflow's row needs a column it does not read (if needed) | 1 |
| `scripts/check_rules.py` | rule `fftw` with its planted violation; the ledgers' checks and the new page's entry if needed | 1, 3, 4, 11, 12, 13, 14 |
| `scripts/toy_mirror.txt`, `scripts/toy_seam.txt` | the new host procedures' and files' lines | 3, 11, 12, 13 |
| `scripts/check_toy_offstate.sh`, `scripts/check_test_registry.py`, `scripts/check_tree.sh` | if needed | 1, 3, 11, 12, 13 |

## 9. The queue

- The maintainer's formatter pass (31 uncommitted Fortran files and `scripts/restyle_fortran.py` at `97c91ff`,
  written 2026-11-28 11:44, among them benchmarks, oracles and workspaces this plan touches) is part of Part
  A's base: the run's copy holds those edits, Phase 0 lists them with the base's hash, and they are the base's,
  not the run's. The controller separates them from the run's result when it is applied.
- No other run is in flight. SIMPLE's integration (rank 4) is held; CUDA's Part C waits for a machine. If
  either starts while a part of this plan runs, the two do not share files: this plan edits test code only.
- Part B's base is Part A's commit. A ruling at the hold that changes the command or the report is applied
  to this plan before Part B launches.

## Progress

(one entry per phase, written by the runs)
