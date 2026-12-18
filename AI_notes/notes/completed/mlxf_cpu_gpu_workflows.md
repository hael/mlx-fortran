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
  route". `AI_notes/policies/toy_example_policy.md`, section 8, point 4, says both existing routes are "never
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
     `MLXF_HAVE_FFTW` and the libraries `fftw3f` and, when present, `fftw3f_threads` (else `fftw3f_omp`, else
     serial 3D transforms with one printed line) go on `mlxf_test_exec`, SIMPLE's order, which keeps one OpenMP
     runtime in the process (ruling R3 a; the plan first named `fftw3f_omp` first). Configuration prints which.
   - By ruling R3: a cube gets FFTW's own threads only when a dimension reaches 200 or the third 100 (SIMPLE's gate
     for its images), else a one-thread plan; a team shares one one-thread plan made on its first thread's buffers,
     which FFTW allocated (`fftwf_alloc_*`, `fftwf_free`, in `mlxf_test_fftw`), each thread executing it on its own;
     the row plan is aligned (no `FFTW_UNALIGNED`).
   - One module, `src/test/framework/mlxf_test_fftw.f90`, holds every `bind(c)` interface to FFTW and a stub
     branch without the definition (a status and the message "built without FFTW"). Plans are made serially,
     outside any parallel region; inside a region only the new-array execute calls run.
   - Without FFTW, `mode=cpu` of `match`, `reproject` and `pcg` is refused with one line that names the
     install (`brew install fftw`, or `FFTW_ROOT`); `insert` and `pose` run. `mode=gpu` never needs FFTW.
7. **One new member, `l_fft`,** in the toy's `parameters` record, default false. The polar host route keeps
   its direct sum as the default, so that the off-state table and every existing digest keep their bytes; the
   workflow sets `l_fft` true and the row transform is FFTW's. The new host routes of Part B have no direct
   sum: without FFTW their `new` is refused with the message of decision 6.
8. **The new host routes follow the toys' mirror rule** (`AI_notes/policies/toy_example_policy.md`, section 2):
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
12. **The timing protocol.** The user controls the machine's state; launchers start immediately and record load,
    without waiting for low load or refusing/discarding runs because other jobs exist (owner override, 2026-11-28); per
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
16. **Where the result is recorded.** A new page for people, `docs/algorithms/13_cpu_and_gpu.md`, with the
    measured table and what it does and does not mean (rule `humandocs`); a section "Compare the CPU and the
    GPU on your machine" in `README.md`; the benchmark paragraph of `AI_notes/policies/test_environment_policy.md`;
    and section 8, point 4, of `AI_notes/policies/toy_example_policy.md`, rewritten in the phase that changes each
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
- `src/core`, `src/defs`, `build/gen`, `.github/skills`, `CLAUDE.md`, `AI_notes/specification/architecture_principles.md`,
  `AI_notes/history`, the roadmap.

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
- The operator controls the machine's state; the launcher records load without enforcing idleness. Timed
  passes are never run in Debug.
- Unattended runs never commit; git is read-only.
- Each phase's Progress entry is written before the next phase starts.

**Stop and report** when: a file outside the table must change; a decision of section 3 contradicts the code;
a bound of decision 9 cannot be met; the identity set or the off-state check differs from Phase 0's; FFTW in
single precision is not found on the M5 in Phase 1; a GPU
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
page `docs/algorithms/13_cpu_and_gpu.md` with the two workflows; the README's section; the benchmark paragraph
of the test policy; the report `AI_notes/notes/completed/mlxf_cpu_gpu_workflows_a_report.md` in the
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
4, in its final form; the report `mlxf_cpu_gpu_workflows_b_report.md` with a commit message. It is Part B's one
report: the review report the run's instructions ask for is this file, not a second one.

Exit: the summary for five workflows, three settings and two sizes in the keep folder; `check_rules.py`
reports every rule holding; `scripts/release_gate.sh` passes; the report lists every flag, every file changed
and what is left open.

### File table

| File | What | Phases |
| --- | --- | --- |
| `AI_notes/notes/completed/mlxf_cpu_gpu_workflows.md` | Progress only | each |
| `AI_notes/notes/completed/mlxf_cpu_gpu_workflows_a_report.md`, `AI_notes/notes/completed/mlxf_cpu_gpu_workflows_b_report.md` | new: the reports | 4, 14 |
| `docs/algorithms/` (folder) | new page 13; its line in the folder's index; one pointing line in pages 06 to 09 | 4, 14 |
| `README.md` | the section on comparing the CPU and the GPU | 4, 14 |
| `AI_notes/policies/toy_example_policy.md` | section 8, point 4 | 3, 11, 12, 13, 14 |
| `AI_notes/policies/test_environment_policy.md` | the benchmark paragraph | 4, 14 |
| `AI_notes/specification/code_base_map.md` | regenerated | 1, 2, 3, 4, 11, 12, 13, 14 |
| `test/CMakeLists.txt` | FFTW's detection, `MLXF_HAVE_FFTW`, the sources' list if needed | 1, 3 |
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

### Phase 0, the base (2026-11-28, 12:46 to 13:41, local M5 Ultra; run `mlxf_workflows_a`)

- **Base:** `da6a932f1e0bc208ecf3aebcb3e91031b7966314` with the maintainer's uncommitted formatter pass as working-tree
  edits (ruling R1): 31 files, listed by `git status --short` in
  `scratch/keep/phase0/base_status.txt` (paths here are under `/Users/hael/agent_runs/mlxf_workflows_a`).
- **Machine** (*measured*): Apple M5 Ultra, 30 cores, 103,079,215,104 B; macOS 27.2.1; Homebrew GCC 16.2.0
  (`gfortran-16`), CMake 4.5.1; MLX 0.32.4, mlx-c 0.8.0 (Homebrew), FFTW 3.3.11 (`libfftw3f`, `_omp`, `_threads`
  in `/opt/homebrew/lib`, not yet linked).
- **Files changed:** this plan only: this entry, and decision 12's idle sentence rewritten by ruling R2 ("the
  one-minute load at most 2.0 before each go, recorded"). R2 (Hans, 2026-11-28) answered this phase's first stop:
  the idle M5 held a load of 1.39 to 1.88 with every process under 4 % CPU, so the 30-minute wait for "under 1.0"
  ran out (`scratch/keep/phase0/timing_stop1.log`, `idle_evidence.txt`).
- **Exit items:**
  - Both builds without warnings: Debug and Release from scratch in `scratch/build_{Debug,Release}` with
    `-DMLXF_WERROR=ON`, 0 warnings (`scratch/keep/phase0/logs/build_{Debug,Release}.log`).
  - The gates pass: `check_tree` passed; fast gate 13/13 in Debug (32.62 s) and Release (17.71 s); installs rc 0
    (`logs/fast_gate.log`, `logs/install_*.log`); `unit_core` sees 1 GPU device, 216/216 (`logs/unit_core_release.log`).
  - The identity set (Release, `scratch/keep/tools/identity.sh`, copied from K7 with its paths changed): 364 lines,
    SHA-256 `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*, the same as the
    last verified value at `6102d7f`), 14 invocations rc 0; `check_toy_offstate.sh --exec` rc 0
    (`scratch/keep/phase0/identity/`). **Frozen** as the identity of every later phase.
  - The four rates twice: `scratch/keep/phase0/timing.sh` through `scripts/run_parts.sh`, Release, `nthr=10`,
    interleaved (insertion at one part, at three parts, dense at one part; then again), 13:39:52 to 13:40:45, load
    before and after every step 1.71 to 2.53 (`timing.log`, each step's `<tag>.log` and directory, series in
    `bench_reconstructor.series.tsv` and `bench_polar_table.series.tsv`). All *measured*:

    | Step | Keys | go to last exit (s) | summed median rate | summed best-pass rate |
    | --- | --- | --- | --- | --- |
    | insertion, 1 part | `bench_reconstructor suite=driver form=pull` | 0.755, 0.765 | 13,043, 12,773 plane copies/s | 13,531, 13,887 |
    | insertion, 3 parts | as above | 1.500, 1.483 | 18,893, 19,099 | 23,956, 26,266 |
    | dense, 1 part | `bench_polar_table suite=time case=2500_1 tail=metal bt=64 rt=250 passes=9` | 2.037, 2.038 | 2.9780e7, 2.9709e7 pairs/s | 2.9850e7, 2.9801e7 |

  - **The frozen spread of decision 12: 2.3 %** (*derived*). The base's spread on the insertion at three parts is
    the larger of the two invocations' relative differences in go-to-last-exit seconds (1.15 %) and in summed
    median rate (1.09 %), so 1.15 %. Twice that is 2.29 %, rounded up to 2.3 %, which is above the 2 % minimum
    (`scratch/keep/phase0/spread.txt`).
  - **The base's rates, frozen** (*measured*, summed median rate): a later GPU rate reproduces a base rate when
    it lies within the two invocations' range widened by 2.3 % at each end. The ranges: insertion at one part
    12,480 to 13,340 plane copies/s; at three parts 18,460 to 19,540; dense score at one part 2.903e7 to
    3.046e7 pairs/s.
  - No edit outside this plan (the Progress entry and R2's sentence); `git status` otherwise equals the base's.
- **Decisions taken under delegation:**
  - All four rates come through `run_parts.sh` with `nthr=10`, the one-part steps included, so that every rate
    has the same row format.
  - The dense score's form is `tail=metal bt=64 rt=250 passes=9`: K1's kept fused tail (the GPU pass's form
    under decision 4), with the tile plan of the identity set's timing rows.
  - The case file `scratch/keep/phase0/polar_case.txt` (`[case 2500_1]`: `nspace` 2,500, one state, `nrefs` 2,500,
    `pftsz` 182, `kfrom` 2, `kto` 62) uses `nptcls` 2,000, one part's share of the workflow's 6,000 particles at
    `nparts=3` (the same values as the M5's earlier `2500_1` case).
  - The spread's measure was fixed in the journal before the timed runs: the larger relative difference of
    go-to-last-exit seconds and summed median rate, both decision 12's median measures. The best-pass rate's
    9.6 % at three parts is recorded but not used.
  - Reproduction is defined as above, as the range of the two invocations, not their mean.
- **What it means, in short:** the base builds cleanly and its gates and identity set match the last verified
  state. The machine's idle load is about 1.5, so timed steps start at 2.0 or below (R2). Two invocations of the
  three-part insertion agree to about 1 %, so modes and repeats are allowed 2.3 % between invocations. The
  insertion at one part (13,500 to 13,900 plane copies/s at the best pass) matches K6's 13,600 to 13,700, and
  the dense score (2.98e7 pairs/s) matches K1's 2.96e7 for the fused tail at `2500_1`. At three parts the
  best-pass sum (24,000 to 26,300) lies above K6's 21,600 to 22,600, and it scatters (9.6 %), so the median is
  the measure.

### Phase 1, the framework (2026-11-28, 13:42 to 14:15, local M5 Ultra; run `mlxf_workflows_a`)

- **Base:** as Phase 0 (`da6a932` with the formatter pass, ruling R1). Paths below are under
  `/Users/hael/agent_runs/mlxf_workflows_a/scratch/keep/phase1` unless they are the repository's.
- **Files changed:** `test/CMakeLists.txt` (FFTW's detection); `test/offstate/CMakeLists.txt` and
  `test/offstate/mlxf_offstate_exec.f90` (the stub branch compiled and its refusal checked);
  `src/test/framework/mlxf_test_defs.f90` (`FFTW_MISSING`, `FFTW_DIRECT_TOL`, `fftw_rows_spec`, `BENCH_HEADER`,
  `workflow_size`, `WORKFLOW_NULL_STEPS`, `WORKFLOW_SIZES`), `mlxf_test_registry.f90` (the bench row `workflow`, the
  sub-suites `test_fftw` in area fft and `test_bench_io` in area io), `framework.inf`; `src/test/bench/bench.inf`;
  `scripts/check_rules.py` (rule `fftw`); `AI_notes/specification/code_base_map.md` (regenerated); this plan. New:
  `src/test/framework/mlxf_test_fftw.f90`, `mlxf_test_fftw_tester.f90`, `mlxf_test_bench_io.f90`,
  `mlxf_test_bench_io_tester.f90`; `src/test/bench/mlxf_bench_workflow.f90`, `mlxf_bench_workflow_null.f90`;
  `scripts/run_workflow.sh`, `scripts/workflow_summary.py`. No file outside the table; none under `src/core`,
  `src/defs` or `build/gen`.
- **Exit items:**
  - `scripts/run_workflow.sh null nparts=3 nthr=10 size=small` (Release): six part files, each with two records
    (one per invocation), and the summary (`null_small/BENCH/`, log `null_small.log`). The two modes agree within
    the frozen spread: headline 0.2863 s on the CPU route, 0.2874 s with the GPU, ratio 0.996 (*measured*, 0.4 %
    from 1, under 2.3 %); each mode's own spread 1.07 % and 0.86 % (*measured*); MLX peak 0 in both modes (the
    null workflow makes no MLX array in either). Load before the invocations 1.85 to 1.91 (R2).
  - The planted violations of section 6 that concern Phase 1 each fail and are removed (`plants/`): an FFTW call in
    a toy's host file (`plant1_call.log`) and a `bind(c)` to FFTW there (`plant2_bind.log`), both rule `fftw`;
    `MLXF_HAVE_FFTW` in `src/core/runtime/mlxf_version.f90` (`plant3_core.log`); in addition FFTW named in
    `src/CMakeLists.txt` (`plant3b_cmake.log`); a `mode=cpu` pass that makes an MLX array (`plant4.py`,
    `plant4_run/run.log`: the part exits 1, its record's status is "refused: mode=cpu made MLX arrays", MLX peak
    16,388 B; `workflow_summary.py` refuses the record and exits 1). Each planted file was restored to its bytes.
  - The common gate (`logs/`): Debug and Release built from scratch by the run's recipe, 0 warnings
    (`p1f_build_*.log`); the fast gate 13/13 in both (Debug 32.52 s, Release 17.52 s against Phase 0's 17.71 s:
    no growth, *measured*; `p1f_gate.log`); `scripts/check_tree.sh` passed (rule `fftw` included); `unit_fft`
    223/223 and `unit_io` 932/932 in Release (`unit_fft_release.log`, `unit_io_release.log`; the new sub-suites:
    `test_fftw` 29 assertions, `test_bench_io` 15); `scripts/check_toy_offstate.sh --exec` rc 0; the formatters on
    every touched Fortran file (0 rewritten after the last edit).
  - The identity set equals Phase 0's byte for byte: 364 lines, SHA-256
    `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*; `identity_final/`).
  - No FFTW in the library: its link line (`src/CMakeFiles/mlxf.dir/link.txt`) names none, `libmlxf.a` holds no
    FFTW symbol, the installed `mlxf.pc` and CMake package files name none, and `scripts/check_install.sh` passes
    without naming it (`logs/p1_check_install.log`). `mlxf_test_exec` links `libfftw3f` and `libfftw3f_omp`.
  - The FFTW checks (`test_fftw`, Release): the rows (length 364, 6 rows, contiguous and interleaved) 1.36e-7 of
    the largest value against their direct sums in double; the 64³ forward transform 1.58e-7 and its inverse
    4.18e-7 against the separable direct sums (*measured*; the bound `FFTW_DIRECT_TOL` 1e-5 is the plan's,
    *guessed*); a team of 4 gives one thread's bytes for the rows and for the cubes.
- **Frozen in this phase** (*guessed* sizing rule of decision 3, for the null workflow): `size=small` 15,000 blocks,
  `size=bench` 60,000 blocks of 400,000 steps; at `nparts=3 nthr=10` a small pass takes 0.29 s (*measured*).
- **Decisions taken under delegation:**
  - FFTW is detected inline in `test/CMakeLists.txt` (FFTW_ROOT, pkg-config, Homebrew's prefixes), with no find
    module under `cmake/`, so that no CMake file of the library names it; its version (`MLXF_FFTW_VERSION`) is
    pkg-config's, and `MLXF_FFTW_THREADS` is 1 for `fftw3f_omp` and 2 for `fftw3f_threads`.
  - Homebrew's `libfftw3f_omp` links LLVM's `libomp` while `mlxf_test_exec` uses GCC's `libgomp`: two OpenMP
    runtimes in one process. Decision 6's order is kept (it links and every check passes); the threaded 3D
    transforms of Part B run on `libomp`'s threads beside the toys' `libgomp` teams, which Part B should watch.
  - Homebrew's FFTW 3.3.11 has no SIMD codelets on arm64 (`fftwf_alignment_of` is 0 at every offset, *measured*):
    the CPU route's transforms are scalar. Recorded for the flags of decision 11 and the page; the alignment check
    accepts either a refusal or the aligned copy's bytes.
  - Plans use `FFTW_ESTIMATE` (the same plan in every process); row plans add `FFTW_UNALIGNED` and
    `FFTW_PRESERVE_INPUT`, so that a team may run them on any buffers; 3D plans keep FFTW's alignment and check it
    at execution. Executions return an integer status (`fftw_status_text` names it outside the region), since a
    region builds no string.
  - The testers enter existing areas as sub-suites: `test_fftw` in `fft`, `test_bench_io` in `io` (no CTest
    entry; the budget stays 13).
  - The 3D direct sums are separable (the full sum along one axis at a time, in double); the inverse is judged on
    the direct spectrum rounded to single.
  - The record: labels padded to the header's width (16), stage lines `stage <name> : <s> s (<share> %)`, the
    context block (workflow, mode, size, the split, the share, the box, MLX's and FFTW's versions, the chip, the
    cores, the memory, the forms), the passes, the clocks of go and of the end of the timed passes, MLX's peak and
    cache, a status. The peak resident size and footprint, the invocation's number and the load are appended by
    `run_workflow.sh` from each part's timer, since test code binds no C library entry outside the library.
  - The headline of an invocation is (the last part's end of its timed passes less the first part's go) over the
    passes, on the clock every process shares; a mode's is the median of its invocations; a stage's is the slowest
    part's profile seconds; each part also records the median of its passes after the 3 slowest are dropped.
  - `run_workflow.sh` runs one untimed seed invocation at one part for a series without a measured row, because
    `run_parts.sh`'s guard predicts a split only from earlier rows; the seed is kept under `runs/` and is not in
    the table. The executable is `MLXF_TEST_EXEC`, else the checkout's `build/bin/mlxf_test_exec`.
  - A workflow is an abstract type of stages (prepare, stage k, settle, units, context, agree, kill); the driver
    times around the calls, and each workflow is one submodule whose type is declared in the parent (a submodule
    calls no private procedure of its parent). `mode=agree` reads `nthr` and `size` (default small).
  - `scripts/workflow_summary.py` holds the frozen spread as `WORKFLOW_SPREAD = 0.023` and decision 11's 6.0 as
    `WEAK_SCALING`; a reference cost reaches it as a record line `reference <stage>` from `mlxf_test_defs`.
- **What it means, in short:** the framework runs end to end. One command starts three parts per mode, gates them
  on one go file, writes a record per part in SIMPLE's layout and a summary table; FFTW is found, linked to the
  test executable only and agrees with direct sums to about 1e-7; the identity set and the off-state check are
  unchanged. With identical work in both modes (the null workflow) the two modes agree to 0.4 %, so the frozen
  2.3 % is enough to tell modes apart when the work differs.

### Phase 2, the workflow `insert` (2026-11-28, 14:15 to 15:05, local M5 Ultra; run `mlxf_workflows_a`)

- **Base:** as Phase 0 (`da6a932` with the formatter pass, R1). Paths below are under
  `/Users/hael/agent_runs/mlxf_workflows_a/scratch/keep/phase2`. Timed steps at a load of at most 2.0 (R2): the loads
  before each go were 1.28 to 1.99 (*measured*; the run_parts logs under `table/runs`, `small/runs`, `base/`).
- **Files changed:** new `src/test/bench/mlxf_bench_workflow_insert.f90` (the workflow); `src/test/bench/mlxf_bench_workflow.f90`
  (the suite `insert`, a refusal message on every workflow, each stage's seconds inside the timed passes, stages
  of one name summed); `src/test/framework/mlxf_test_defs.f90` (the two sizes, `WORKFLOW_INSERT_SEED`,
  `WORKFLOW_REF_INSERT` and its box); `scripts/run_workflow.sh` (`all` is `insert`); `scripts/workflow_summary.py` (the
  summed median rate per invocation, stages of one name); `AI_notes/specification/code_base_map.md`; this plan. No toy class changed.
- **Exit items:**
  - `mode=agree` passes bit for bit at both sizes on the final build (`agree_final/`): the stored halves and the
    corrected halves of the host route and of the pull are the same bits, 0 of 811,008 words at `size=small` and 0
    of 12,441,600 at `size=bench` (*exact*). The planted violation of section 6 for this workflow: one plane's weight
    one unit in the last place higher on the host route makes the agreement fail (479 words of the stored halves,
    455 of the corrected; `plants/plant_ulp.log`), then removed (the toy file is the base's bytes).
  - The GPU pass at three parts reproduces Phase 0's rate within the frozen spread: its summed median rate (each
    part's plane copies over its median pass, summed; the definition of Phase 0's figure) is 19,477 and 18,927
    plane copies per second (*measured*, `table/series/insert_bench.tsv`), inside Phase 0's 18,460 to 19,540. Phase
    0's own benchmark rerun on this build gives 12,678 and 13,303 at one part and 19,097 and 19,121 at three
    (`base/`, inside both frozen ranges).
  - The first row of the table (`table/BENCH/WORKFLOW_SUMMARY.md`, two invocations per mode, CPU, GPU, CPU, GPU;
    every number *measured*):

    | `insert`, `size=bench`, `nparts=3 nthr=10` | CPU route (s per pass) | GPU (s per pass) | CPU / GPU | Flags |
    | --- | --- | --- | --- | --- |
    | the planes' preparation | 0.00708 | 0.0138 | 0.51 | weak scaling (0.60) |
    | `insert_planes_batch` | 2.346 | 0.300 | 7.83 | weak scaling (0.93); slow baseline (1.30 of the reference) |
    | `compress_exp` | 0.0107 | 0.0159 | 0.67 | weak scaling (0.59) |
    | `sampl_dens_correct` | 0.00624 | 0.00627 | 1.00 | weak scaling (1.00) |
    | **headline** (2.389, 2.383 / 0.3326, 0.3355) | **2.386** | **0.334** | **7.14** | spreads 0.25 % and 0.85 % |

    Stage seconds are the slowest part's in the profile pass. MLX's peak summed over the GPU pass's parts 2.49e9 B,
    0 on the CPU route; the largest resident part 2.12e9 B (CPU) and 2.06e9 B (GPU).
  - Decision 11 at one part, `mode=cpu`, `size=bench` (all 6,000 planes): 2.719 s per pass with 1 thread and
    2.925 s with 10 (*measured*): the host route's team gives no speed-up, so every stage is flagged "weak
    scaling". The insertion's cost at three parts is 11.7 thread-milliseconds per plane copy (*derived*: 2.346 s x
    10 threads / 2,000 copies), 1.30 times the reference's 9 (three times the *derived* 5.7 Mflop at 1.9 GFLOP/s):
    "slow baseline". With one thread the same insertion costs 0.45 thread-milliseconds per copy (*derived*,
    2.682 s / 6,000): the baseline's slowness is its team, not its arithmetic. SIMPLE's own scaling is not measured
    here; the page will say what the flag means.
  - The common gate on the final source (`logs/`): Debug and Release built from scratch, 0 warnings
    (`p2f_build_*.log`); the fast gate 13/13 (Debug 32.31 s, Release 14.97 s; `p2f_gate.log`); `check_tree.sh`
    passed; `check_toy_offstate.sh --exec` rc 0; the identity set equals Phase 0's bytes (`identity_final/`,
    SHA-256 `e2d65e88...33dba5`, *exact*); the formatters on every touched Fortran file.
- **Frozen in this phase** (decision 3's *guessed* rule): `size=small` of `insert` is box 64 and 12,000 planes in
  batches of 500. At `nparts=3 nthr=10` its pass takes 4.96 s on the CPU route and 0.29 s with the GPU, and a
  part's peak footprint is at most 0.79e9 B (*measured*, `small/`); ratio 17.03 there (the host route at box 64
  scales worse still).
- **Decisions taken under delegation:**
  - The toy has no images, so "the planes' preparation" is the gathering of each batch's orientations and
    prepared planes from the part's, which `update_state_half_rec` does before it calls the class; the planes
    themselves (one seeded case of the insertion fixture per batch of the size, seed `WORKFLOW_INSERT_SEED` + batch,
    plane i in the even half when i is odd, state 1, the case's weights, the identity point group) are made once,
    untimed, as SIMPLE's images are read before the job.
  - Each half runs in `calc_3Drec`'s order (init, the batches, `write_state_half_partial`); `sampl_dens_correct`,
    which SIMPLE runs when it assembles the partials, runs on the half before `kill_state_half_rec`, with the copy of
    the corrected half. The GPU pass sets the pull explicitly (`REC_FORMS%pull`, tile 8 x 8 x 8).
  - The agreement asserts identity for the corrected halves too: they are the same quotient of the same bits, and
    measured identical at both sizes.
  - The reproduction of Phase 0's rate uses Phase 0's definition (the summed median rate of `run_parts.sh`). A
    narrower "rated" rate (the insertion and compression stages only) was tried first and read 20,067 to 20,671,
    above the range, because it leaves out the gathering and the release that Phase 0's pass holds; it was removed
    from the code before the final build (the timed records of `table/` and `small/` still carry its lines, which
    added only arithmetic on clock readings to the timed loop).
  - The GPU pass at one part (`mode=gpu nparts=1`, 6,000 planes per process, 14,804 and 14,839 copies per second) is
    not Phase 0's one-part figure (1,000 planes per process): fixed costs per half are spread over three times the
    copies. Reported only.
  - The reference cost is written into a record only at box 160, the box it was derived for.
- **What it means, in short:** at three parts of ten threads the GPU makes the insertion workflow about 7 times
  faster than the toy's CPU route (17 times at box 64), and the GPU side runs at the speed the reconstructor's own
  benchmark measured. The CPU route is a weak baseline: its team (SIMPLE's colours of h lines, one parallel region
  per plane copy) is no faster than one thread, which the flags report; the ratio is capacity added to that CPU
  allocation, not a statement about what a better CPU code would do.

### Phase 3, the workflow `match` (2026-11-28, 14:56 to 17:30, local M5 Ultra; run `mlxf_workflows_a`)

- **Base:** as Phase 0 (`da6a932` with the formatter pass, R1). Paths below are under
  `/Users/hael/agent_runs/mlxf_workflows_a/scratch/keep/phase3`. Rulings applied: R3 (FFTW beside OpenMP, first, before any
  transform was written or timed; recorded in decision 6), R5 (the reproduction accepted as shown, below), R6 (this
  phase added to `test/CMakeLists.txt`'s row of the file table for R3 a's link order). R4 concerns Phases 4 and 11.
  Timed steps at a load of at most 2.0 (R2): 1.78 to 2.00 before each go (*measured*, the run_parts logs).
- **Files changed:** `test/CMakeLists.txt` (R3 a: `fftw3f_threads` first); `src/test/framework/mlxf_test_fftw.f90`
  (R3 b, d: the threads gate `FFTW_THREADS_DIM` 200 and `FFTW_THREADS_DIM3` 100, FFTW's allocator and its buffers
  `fftw_alloc_cbuf`, `fftw_alloc_rbuf`, `fftw_free_cbuf`, `fftw_free_rbuf`, row plans made on given buffers, aligned,
  executions on rank-2 arrays with an alignment check), `mlxf_test_fftw_tester.f90` (rows on FFTW's per-thread
  buffers), `mlxf_test_defs.f90` (`parameters%l_fft`, `polarft_host_table%l_fft`, the polar sizes of
  `workflow_size`, `match`'s sizes, seed, pool, tile plan, GPU block and reference cost); `src/test/toys/polar/`: `mlxf_toy_polarft_calc.f90` (`l_fft`, the plans, the threads'
  FFTW buffers), `mlxf_toy_polarft_core.f90` (`new` takes `l_fft`, refuses when the plans cannot be made),
  `mlxf_toy_polarft_block.f90` (the block kernel's FFTW path, SIMPLE's tile of `PFTC_BLOCK_NR` rows per execution;
  `ring_inverse_fft`; the buffers and plans made and released), `mlxf_toy_polarft_corr.f90` (`gen_objfun_vals`'s
  transform through one pair's plan under `l_fft`), `mlxf_polarft_host_fixture.f90` (the table's `l_fft`),
  `mlxf_strategy3D_tables.f90` (`route_rows` with `l_fft`, `oracle_rows` with the oracle's distances),
  `mlxf_toy_polarft_objfun_tester.f90` (gate S under `l_fft`, `test_block_fft`); `test/offstate/mlxf_offstate_exec.f90`
  (the calculator refuses `l_fft` without FFTW); new `src/test/bench/mlxf_bench_workflow_match.f90`;
  `src/test/bench/mlxf_bench_workflow.f90` (the suite `match`, `l_agree`); `scripts/run_workflow.sh` (`all` is
  `insert match`); `AI_notes/policies/toy_example_policy.md` (section 8, point 4: both host routes, the polar one under
  `l_fft` and the gridding one, are timed; the gridding sentence was Phase 2's to change and is fixed here);
  `AI_notes/specification/code_base_map.md`; this plan. Nothing under `src/core`, `src/defs` or `build/gen`.
- **Exit items:**
  - With `l_fft` off the identity set and the off-state table are Phase 0's bytes, shown before anything was timed
    (`identity/`) and again on the final build (`identity_final/`, SHA-256 `e2d65e88...33dba5`, *exact*). A first
    version of the checks sat in the sub-suite `polarft_host`, whose assertion count is a line of the identity set
    (65 to 89, `identity_pre/`): the checks were moved to `polarft_objfun` and the host tester is the base's bytes.
  - With `l_fft` on (`unit_kernels suite=polarft_objfun`, in the fast gate): gate S for three seeds and both objectives
    within `POLAR_CC_TOL` (4.98e-7; measured 1.59e-7 to 1.66e-7) and `POLAR_SCORE_TOL` (4.77e-7; 2.30e-7 to 3.03e-7);
    the block kernel's rows against the oracle's distances within the host route's frozen `POLAR_ROW_FACTOR` e_cpu
    (4.79e-7; 1.93e-7 to 2.16e-7), no minimising rotation off in 1,760 pairs, every draw on its own rows, a team of
    four's bytes those of one thread (all *measured*). The planted violation of section 6 (one bin of every
    transformed pair times 1.001 in the FFTW path) fails 11 checks (`plants/plant_1e-3_objfun.log`), then removed.
  - FFTW against the direct sum at the bench size (CPU route, one part, 10 threads, two invocations each; the
    direct sum from a scratch copy of the source whose workflow sets `l_fft` false): `fill_tab` 17.82 and 17.98 s
    against 51.43 and 51.42 s, 2.86 to 2.89 times faster, the whole pass 2.60 times (*measured*; `table/`,
    `direct/`): above the house rule's 1.30.
  - `mode=agree` passes at `size=small` on the final build (`agree_final/`): the routes' rows within 6.13e-7 of each
    other, under the sum of their frozen bounds 9.59e-7 (2 x `POLAR_ROW_FACTOR` x e_cpu, *derived*), every entry valid
    or invalid on both, each route's draws on its own rows; the minimising rotation differs in 48 and the drawn one
    in 61 of 18,000,000 pairs (reported). A one-off at `size=bench` (`agree/`) agreed too (7.04e-7), at a peak
    footprint of 1.25e11 B (both routes' full rows): it is not part of any gate.
  - The GPU pass at one part and Phase 0's dense rate, accepted as shown (R5): the workflow's rate (pairs over the
    fill and the entries) is 2.781e7, 2.798e7 (blocks of 128 particles) and 2.780e7, 2.759e7 (a whole half, Phase
    0's block) pairs per second, 4.6 % under Phase 0's 2.903e7 to 3.046e7, because every pass memoizes its particles
    again, as SIMPLE does each iteration, and the next fill rebuilds the device's particle inputs. Phase 0's
    benchmark rerun on this build gives 2.985e7 and 2.994e7, and the workflow's fill without that second memoization
    3.058e7 and 3.060e7 (a scratch copy, `diag/`): the kernel runs at the base's speed (all *measured*).
  - R3 a: `mlxf_test_exec` links `libfftw3f_threads` and GCC's `libgomp`; no library it loads, recursively, is
    `libomp` (`r3a_otool.log`). R3 d's measurement (a scratch C probe, one batch of 32 rows of 364, FFTW's buffers):
    aligned 2.55e6 to 2.67e6, unaligned 2.56e6 to 2.67e6 transforms per second over five rounds (*measured*,
    `r3d/rows_align.log`): equal, as FFTW 3.3.11 from Homebrew has no SIMD codelets on arm64.
  - The common gate on the final source (`logs/p3f_*.log`): Debug and Release
    built from scratch, 0 warnings; the fast gate 13/13 (Debug 33.48 s, Release 14.44 s); `check_tree.sh` passed;
    `check_toy_offstate.sh --exec` rc 0; the formatters on every touched Fortran file.
- **Frozen in this phase** (decision 3's *guessed* rule): `size=small` of `match` is box 64, 18,000 particles,
  1,000 references per half, `pftsz` 72, shells 2 to 25 (*guessed*: the bench case's scaled with the box), GPU blocks
  of 128 particles. At `nparts=3 nthr=10` its pass takes 1.644 s on the CPU route and 0.361 s with the GPU (ratio
  4.55), and a part's peak footprint is at most 1.47e9 B (*measured*, `small/`).
- **Decision 11 at one part, `size=bench`** (*measured*, `table/`): 1 thread 195.8 s per pass, 10 threads 20.92 s; the
  fill scales 9.9 times (178.5 s against 17.99 s), the memoization 8.8 times: no "weak scaling" but the assignment's
  (4 ms). The fill's cost is 12.0 thread-microseconds per pair (*derived*: 17.99 s x 10 / 1.5e7), under the
  reference's 15: no "slow baseline". At one part the GPU pass is 3.51 s, ratio 5.96; the fill alone 33.4. The
  memoization (3.0 s in both modes, 85 % of the GPU pass) is the toy's direct transform (R4: the page says so).
- **Decisions taken under delegation:**
  - The toy has no assignment: the stage `assign` reads the batch's entries and takes each particle's best pair (its
    smallest drawn distance), plain Fortran, the same in both modes.
  - The data are synthetic as the polar table benchmark's, a particle seeded by its global index so that it is the
    same in every split; the references (both halves) are memoized once in the preparation (the reference
    preparation is Part B's `reproject`); every pass sets and memoizes the part's particles.
  - The GPU's forms are set explicitly: the fused tail, tiles of 64 x 250, one block in flight; the block is a whole
    half at `size=bench` (the benchmark's) and at most 128 particles at `size=small`, where a whole half's block
    peaked at 3.06e9 B of MLX memory and 4.1e9 B of footprint per part; probes at 64, 128, 256 particles and a whole
    half changed a part's pass by under 3 % (`sizing/`). The CPU route uses blocks of `PFTC_BLOCK_NB` under the team.
  - The agreement of the two routes is judged on their full rows (the sum of their frozen bounds), their validity
    and each route's draws; the count of minimising rotations that differ is reported, since the fixture's count
    bound was calibrated on 96 pairs.
  - The polar host route's plans live in an allocatable array of the calculator, beside its other allocatable
    members, and are made in `new` on the first thread's buffers; a refused plan refuses `new`.
- **What it means, in short:** with the GPU, the dense table of 6,000 particles against 2,500 references fills 33
  times faster than on the toy's CPU route at one part of ten threads, whose scoring scales well and costs less per
  pair than the reference; the whole pass gains less (6 times at one part, 4.6 at `size=small` and three parts)
  because the toy memoizes its particles with a direct transform on the host in both modes. FFTW makes the CPU
  route's inverse transforms 2.9 times faster than the direct sum, and the routes agree within their bounds.

### Phase 4, the first table and the record (2026-11-28, 17:26 to 18:20, local M5 Ultra; run `mlxf_workflows_a`)

- **Base:** as Phase 0 (`da6a932` with the formatter pass, R1); Phase 3's final Release build (no source of the
  executable changed in this phase). Paths below are under `/Users/hael/agent_runs/mlxf_workflows_a/scratch/keep/phase4`.
  Ruling applied: R4 (`match`'s memoization stage flagged as the toy's own, the ratio given with and without it).
- **Files changed:** `scripts/workflow_summary.py` (R4: `TOY_STAGES`, the flag and the second headline); new
  `docs/algorithms/13_cpu_and_gpu.md` and its section in `docs/algorithms/README.md`; `README.md` (the section "Compare
  the CPU and the GPU on your machine"); `AI_notes/policies/test_environment_policy.md` (the paragraph of
  `bench_workflow` and `run_workflow.sh`); new `AI_notes/notes/completed/mlxf_cpu_gpu_workflows_a_report.md`
  (the plan's report) and `doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_report.md` (the run's review
  report, removed after the run: it repeated the plan's report); this plan.
- **Exit items:**
  - Decision 12's protocol for `insert` and `match` at `nparts=3 nthr=10`, `size=bench` then `size=small`
    (`protocol.sh`, `protocol.log`): `BENCH/WORKFLOW_SUMMARY.md` and `.tsv` for both workflows and both sizes, with
    every invocation's part files and run_parts directories (`bench/`, `small/`). Loads before each go 1.65 to 1.99
    (*measured*, R2). Every mode's two invocations within the frozen 2.3 % but `match`'s GPU at `size=small` (2.43 %),
    for which the third invocation ran; all three are reported. The one-part records of Phases 2 and 3 (decision
    11's measurements) were appended to `bench/BENCH` for the flags (12 records; nothing else of those phases).
  - `scripts/check_tree.sh` passes, rule `humandocs` included: the new page's links resolve.
  - The report lists every file changed and every flag.
- **The table** (*measured*, seconds per pass, CPU route / GPU / ratio; spreads of the two invocations in brackets):

  | `nparts=3 nthr=10` | `size=bench` | `size=small` |
  | --- | --- | --- |
  | `insert`, the pass | 2.385 / 0.3218 / **7.41** (0.22 %, 1.54 %) | 4.955 / 0.2908 / **17.04** (0.18 %, 0.78 %) |
  | `insert_planes_batch` | 2.358 / 0.289 / 8.16; weak scaling (0.93), slow baseline (1.31) | 4.933 / 0.256 / 19.25 |
  | `match`, the pass | 7.973 / 1.415 / **5.63** (0.27 %, 1.49 %) | 1.643 / 0.3544 / **4.64** (0.68 %, 2.43 % over three) |
  | `match` without the toy stage (R4) | 6.933 / 0.3829 / **18.11** | 1.442 / 0.158 / **9.12** |
  | `fill_tab` | 6.898 / 0.2652 / 26.0; no flag | 1.436 / 0.1585 / 9.06 |
  | `memoize_ptcls` (the toy's stage) | 1.040 / 1.032 / 1.01 | 0.2014 / 0.1964 / 1.03 |

  The flags of decision 11 come from the one-part runs at `size=bench` (`size=small` has none): every `insert` stage
  "weak scaling" (prep 0.60, insertion 0.93, compression 0.59, correction 1.00) and the insertion "slow baseline"
  (*derived*: 2.358 s x 10 / 2,000 copies = 11.8 thread-ms per copy against 9); `match`'s
  `assign` "weak scaling" (0.99, a 2 ms stage), its fill none (9.9 times on 10 threads; 13.8 thread-us per pair at
  three parts, *derived*, against 15).
- **Decisions taken under delegation:**
  - R4's second headline is the mode's headline less the toy stage's profile seconds (the slowest part's), so that
    the table carries it from the stage times as R4 says; its GPU value at three parts (0.383 s) is above the fill's
    0.265 s because the three parts share the GPU.
  - The flags at `size=bench` use the one-part measurements of Phases 2 and 3 (the same code for both workflows'
    CPU routes), appended to the protocol's output rather than measured again.
  - The README's command for a small Mac is `nparts=2 nthr=4 size=small` (*guessed* for a 16 GB machine; the small
    sizes' footprint was measured at three parts only).
  - The page gives `match`'s ratio a SIMPLE user may expect as lying between the two headlines, nearer the second,
    since SIMPLE memoizes with FFTW (R4); no number for SIMPLE is claimed.
- **What it means, in short:** one command now compares the toy's CPU route and the GPU in the same processes and
  threads, on any Mac. On the M5 Ultra at three processes of ten threads the dense table fills 26 times faster with
  the GPU against a CPU route that scales and is cheaper per pair than the reference; the insertion gains 7.4 times
  against a CPU route that does not scale at all, which the flags say. Part B adds the three workflows whose toys
  have no CPU route yet.


### Owner override: start when invoked (2026-11-28)

Hans: "It should not be waiting for a quiet machine. It should just run when executed. It is the users
responsibility to ensure machine status." This supersedes R2's automatic load/quiet enforcement, including
refusal before launch, discarding measurements when unrelated build/test processes appear, and the workflow's
minute-long retries. Recorded load remains information for the user. Earlier measurements and their conditions
above remain historical facts.

Implementation base: `dff8010` with the separate FFTW/M2 repair diff already in the worktree; preserve that diff.
The observed first seed had waited silently for more than five minutes at load 4.64 against the threshold 2.0.

Decisions: remove quiet-machine gating rather than add another switch; retain load and memory measurements,
the memory-capacity guard, the parts' ready/go synchronization, and failure propagation. Print each workflow
invocation's start and log path before launching. No numerical code or tolerance changes.

File table for this repair: `scripts/run_parts.sh` (launch and recording), `scripts/run_workflow.sh` (one attempt,
progress), `README.md`, `docs/algorithms/13_cpu_and_gpu.md`, `AI_notes/policies/test_environment_policy.md` (user controls
measurement conditions), this plan and `AI_notes/history/2026-11.md` (override and validation).

Validation completed on the M2 Ultra:

- `bash -n` for both launchers, `scripts/check_tree.sh`, and `git diff --check` pass.
- Controlled load 99: the old launcher did not start before the probe's four-second watchdog; the new launcher
  starts and exits 0, recording load 99 before and after. With simulated unrelated jobs the old launcher exits 4
  without starting; the new launcher starts, records `ok`, and exits 0. It no longer inspects unrelated jobs.
- The real Release command `scripts/run_workflow.sh all nparts=2 nthr=12 size=small passes=1` exits 0 with
  `MLXF_TEST_EXEC` pointing to the freshly validated FFTW/M2 repair build. Both `insert` and `match` run on CPU
  and Metal GPU; all 12 invocation rows (including seeds and spread-triggered third GPU runs) record `ok`.
  Measured loads before launch range from 2.79 to 15.90. Each invocation prints its start and log path.
  The generated summary retains timing spreads as information; they do not fail the run.
- Probe setup corrections, not launcher regressions: the initial mock omitted optional keys and hit the
  existing empty-array `set -u` issue; it now supplies `passes=1`, as the workflow does. Native `/usr/bin/time -l`
  needs permission to query the macOS clock outside the sandbox. A four-second full-completion deadline was
  too short under the concurrent workflow load even after the mock benchmark exited 0; it was raised to
  30 seconds. The before-launch reproduction retains its four-second watchdog.

Evidence: `/tmp/mlxf_workflow_immediate_2026-11-28/` (`baseline-final-results.json`,
`fixed-verified-results.json`, `static.log`, `real.log`, and `real/BENCH/WORKFLOW_SUMMARY.md`). The real executable
is `/tmp/mlxf_repair_2026-11-28/release/test/mlxf_test_exec`. Timing values never determine the verdict.
Status: this override delivered; Part B of the parent plan remains open.

### Phase 10, the base of Part B (2026-11-28, 22:55 to 23:41, local M5 Ultra; run `mlxf_workflows_b`)

- **Base:** `dff80102a50f16b4c6083fe74c8e90faa741bcd8` (ruling R6: Part A `247239c`, the formatter pass `0cd773f`, the
  executable bit `bf12ef8`, the insertion's slabs `dff8010`), the tree clean (`base_status.txt` is empty). Paths below
  are under `/Users/hael/agent_runs/mlxf_workflows_b/scratch/keep/phase10` unless they are the repository's. Rulings
  applied: R2 (the idle load of at most 2.0, already in decision 12), R6 (the base and this phase's references).
- **Machine** (*measured*): Apple M5 Ultra, 30 cores, 103,079,215,104 B; macOS 27.2.1; Homebrew GCC 16.2.0, CMake
  4.5.1; MLX 0.32.4, mlx-c 0.8.0, FFTW 3.3.11 (Homebrew). `mlxf_test_exec` links `libfftw3f_threads`, `libfftw3f` and
  GCC's `libgomp`, no `libomp` (R3 a holds on this base).
- **Files changed:** this plan only (this entry).
- **Exit items:**
  - Both builds without warnings: Debug and Release from scratch in `scratch/build_{Debug,Release}` by the run's recipe
    with `-DMLXF_WERROR=ON`, 0 warnings (`build.sh`, `logs/build_{Debug,Release}.log`).
  - The gates pass: the fast gate 13/13 in Debug (36.42 s) and Release (19.84 s; the two gates ran at the same time, so
    these are not Phase 0's conditions), installs rc 0 (`logs/fast_gate_*.log`, `logs/install_*.log`);
    `scripts/check_tree.sh` passed (`logs/check_tree.log`); `unit_core` 216/216 with 1 GPU device
    (`logs/unit_core_release.log`).
  - The identity set (Release, `scratch/keep/tools/identity.sh`, K7's with its paths changed): 364 lines, SHA-256
    `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*, Phase 0's frozen value), 14
    invocations rc 0; `scripts/check_toy_offstate.sh --exec` rc 0 (`identity/`, `logs/offstate.log`).
  - The four rates twice (`timing.sh`, Phase 0's script with its paths changed; `timing.log`, each step's log and
    directory, the two series tables), Release, `nthr=10`, loads before each go 1.77 to 2.00. All *measured*:

    | Step | go to last exit (s) | summed median rate | Phase 0's frozen range | summed best-pass rate |
    | --- | --- | --- | --- | --- |
    | insertion (pull), 1 part | 0.728, 0.731 | 13,287, 13,251 plane copies/s | 12,480 to 13,340: in | 13,907, 13,702 |
    | insertion (pull), 3 parts | 1.486, 1.484 | 19,092, 18,712 | 18,460 to 19,540: in | 21,361, 23,195 |
    | dense score, 1 part | 1.999, 1.997 | 2.978e7, 2.985e7 pairs/s | 2.903e7 to 3.046e7: in | 3.002e7, 3.003e7 |

  - The spread: on this base the three-part insertion's two invocations differ by 0.13 % in seconds and 2.0 % in
    summed median rate (*measured*, `spread.txt`; Phase 0 had 1.15 % and 1.09 %). **The frozen spread stays 2.3 %**
    (R6), not refrozen.
  - The two ratios reproduced (`scripts/run_workflow.sh all nparts=3 nthr=10 size=bench`, its protocol of CPU, GPU,
    CPU, GPU; no third invocation was needed). The criterion was written in the journal before any timed run: the
    summary's headline ratio within 2.3 % of the reference's. Seconds per pass, every invocation, *measured*:

    | Workflow | Run | CPU route | GPU | CPU / GPU | Reference (R6) | Difference | Loads before each go |
    | --- | --- | --- | --- | --- | --- | --- | --- |
    | `insert` | `workflows_idle/` (judges) | 0.2296, 0.2278 (0.2287) | 0.3212, 0.3231 (0.3222) | **0.710** | 0.228 / 0.3252 = 0.701 | +1.2 % | 1.97, 1.95, 1.80, 1.97 |
    | `insert` | `workflows/` (first) | 0.2295, 0.2281 (0.2288) | 0.3313, 0.3260 (0.3286) | 0.696 | as above | -0.7 % | 1.97, 2.51, 2.01, 1.86 |
    | `match` | `workflows_idle/` (judges) | 7.943, 7.955 (7.949) | 1.416, 1.416 (1.416) | **5.61** | 7.973 / 1.415 = 5.63 | -0.4 % | 1.95, 2.00, 1.95, 1.97 |
    | `match` | `workflows/` (first) | 7.964, 7.956 (7.960) | 1.403, 1.433 (1.418) | 5.61 | as above | -0.4 % | 3.46, 10.09, 5.21, 9.34 |

    `match` without the toy's memoization (R4): 6.910 / 0.3816 = 18.1 (Part A: 18.1). The GPU's summed median rate of
    `insert` is 19,533 and 19,307 plane copies per second, inside Phase 0's range. MLX's peak is 0 on the CPU route of
    both workflows.
  - No edit outside this plan's Progress: `git status` shows this file only.
- **Deviation: the workflows were run twice, and why.** `timing.sh` kept Phase 0's `RUN_PARTS_LOAD_WAIT=60`, which
  `run_workflow.sh`'s invocations inherited: `run_parts.sh` waited one minute for the load and then started, so six
  of the first run's eight invocations began above 2.0 (the table's last column; the load was the residue of the
  run's own previous invocation, 30 threads for 80 s). That breaks R2. Before looking further, the journal fixed:
  the first run is kept and reported whole and judges nothing; the command is run once more with the wait at
  `run_parts.sh`'s default of 30 minutes (`timing2.sh`, `timing2.log`); that second run judges the exit whatever it
  shows, and there is no third. Both runs meet the criterion.
- **Decisions taken under delegation:**
  - "Run once" is one call of `scripts/run_workflow.sh all`, that is decision 12's two invocations per mode.
  - A ratio is reproduced when the headline ratio (each mode's median over its invocations, CPU over GPU) is within
    2.3 % of the ratio of the reference's headline seconds; the references are R6's, read from the insertion run's
    table (0.228 and 0.3252 s) and Part A's Phase 4 (7.973 and 1.415 s).
  - The base's rates are held to Phase 0's frozen ranges and the spread is not refrozen (R6 keeps 2.3 %); this base's
    own spread is recorded beside it.
  - The second run of the workflows, as described above.
- **What it means, in short:** Part B starts from a base that builds cleanly, passes its gates and has the identity
  set's frozen bytes. The GPU rates of Phase 0 and both workflows' ratios come out as recorded: `insert` 0.71 (the CPU
  route's slabs lead with three parts sharing the GPU, R6) and `match` 5.6. A timing script of a later phase must
  not set `RUN_PARTS_LOAD_WAIT`; with the default every go waits for the idle load.
### Phase 11, the projector's host route and the workflow `reproject` (2026-11-28, 23:42 to 2026-11-29, 00:45, local M5 Ultra; run `mlxf_workflows_b`)

- **Base:** `dff8010` with Phase 10's entry; machine and toolchain as Phase 10's. Paths below are under
  `/Users/hael/agent_runs/mlxf_workflows_b/scratch/keep/phase11` unless they are the repository's. Rulings applied:
  R2 (the idle load: 1.70 to 2.00 before each go, *measured*, the run_parts logs), R3 (FFTW's plans made serially,
  one plan shared by the team, per-thread FFTW buffers), R4 (the memoization through FFTW, below), R7 (Phase 10's
  ratio tolerance is 4.6 %; a mode's own invocation spread stays 2.3 %. Phase 10 passed inside 2.3 %, so R7 changes
  nothing there; here it is the 2.3 % that called the third GPU invocations).
- **Files changed:** `src/test/toys/projector/mlxf_toy_projector.f90` (the host state `cmat`, public `cmat_exp`,
  `plan_fwd`, `nthr`; host bodies of `new`, `get_cmat`, `pad_fft`, `expand_cmat`, `is_expanded`, `kill_expanded`,
  `kill`; the forms and tiles refused on the host), `mlxf_toy_projector_pft_batch.f90` (the private
  `fproject_polar_batch_opt_kernel`, its check and its window coefficients), `mlxf_toy_projector_tester.f90` (the
  host form of the fixtures, controls and repeatability, `test_host_teams`, `test_host_lifecycle`,
  `test_chain_rows_host`, `test_chain_rows_fft`); `src/test/toys/polar/mlxf_toy_polarft_calc.f90`, `_core.f90`,
  `_memo.f90` (R4: `l_fft` on both backends, the memoization's plans and buffers, `flush_refs_fft`, the FFTW branch
  of `flush_ptcls`); `src/test/framework/mlxf_test_fftw.f90` (forward rows: `new_fwd_c2c`, `new_fwd_r2c`, `fwd_c2c`,
  `fwd_r2c`), `mlxf_test_fftw_tester.f90` (`test_fwd_buffers`), `mlxf_test_defs.f90` (`l_fft`'s comment, the sizes,
  seed and reference cost of `reproject`); `src/test/toys/mlxf_toy_seam_tester.f90` (the projector's refusal became
  cycles on the host backend); `test/offstate/mlxf_offstate_exec.f90`; new
  `src/test/bench/mlxf_bench_workflow_reproject.f90`; `src/test/bench/mlxf_bench_workflow.f90` (the suite, the type,
  `splits_work`), `mlxf_bench_workflow_match.f90` (`l_fft` in both modes where FFTW is, the record's `memoization`
  line); `scripts/run_workflow.sh` (`all` is `insert match reproject`), `scripts/workflow_summary.py` (`TOY_STAGES`
  is empty), `scripts/toy_mirror.txt` (a comment on the host gather; no new public name); `AI_notes/policies/toy_example_policy.md`
  (section 8, point 4); `AI_notes/specification/code_base_map.md`; this plan. Nothing under `src/core`, `src/defs` or `build/gen`; no
  file outside the table's rows for Phase 11.
- **Exit items** (every judgment before any timing; the journal has the order):
  - Decision 9, the sections: `unit_kernels suite=projector`, the host form against the projection oracle, worst
    7.65e-07 (the edge and boundary queries) against the gate 3.006e-06 = `POLAR_ROW_FACTOR` × `PROJ_FIXTURE_ERR`
    (*measured*; `logs/judge1_projector.log`, final `logs/unit_kernels_Release.log`); the controls (constant,
    identity, wave, Hermitian pairs) within their gates; three projections the same bits; teams of 1, 2 and 4 the
    same bits; `get_cmat` 6.8e-08.
  - Decision 9, through the dense score: `suite=projector_chain`, projector and calculator on the host backend, rows
    against the oracle chain worst 2.51e-07 (direct sums) and 2.73e-07 (FFTW memoization) against the gate 7.501e-07
    = `POLAR_ROW_FACTOR` × `PROJ_CHAIN_ERR_HOST` (*measured*, three seeds); three runs the same bits.
  - Planted violation: the host gather's scale times 1.001 gives 9.92e-04 on the fixtures (9 checks fail), 1.17e-03
    on the chain (6 fail) and fails `mode=agree`; removed (`logs/planted_*.log`).
  - R4: FFTW's forward rows against their direct sums in double 1.36e-07 (complex) and 9.2e-08 (real), bound
    `FFTW_DIRECT_TOL` 1e-5, frozen before (*measured*, `suite=test_fftw`, 47/47); a team of four gives one thread's
    bytes. With `l_fft` the memoization is FFTW's and the existing bounds hold: gate S of `polarft_objfun` (table
    errors 1.96e-07 to 3.46e-07 against 4.77e-07 and 4.98e-07), `test_block_fft`, and the MLX backend's chain with
    FFTW memoization (host route 3.75e-07, device route 4.08e-07 on the GPU, within their gates). With `l_fft` false
    nothing changes: the identity set is the frozen bytes.
  - `mode=agree` passes for `reproject` at `size=small` (`agree_final/agree_reproject.log`, *measured*): against the
    stencil in double precision on the host's cube the CPU route's sections are within 8.10e-06 and the GPU's
    within 1.72e-05 (gate 2.903e-05), and the two differ by 1.38e-05 (bound 5.806e-05), over 6,907,962 judged
    samples; 4,038 near ties reported apart (3.98e-06). `match` (rows 6.01e-07, bound 9.59e-07) and `insert` (0
    words of 811,008) pass again.
  - The ledgers hold: `scripts/check_tree.sh` passed (rules `mirror` and `seam` among them); the seam's sub-suite
    cycles the projector on both backends, 190/190. The refusal "the toy has no host route" of the projector is
    gone from the tree (the reconstructor's and the Cartesian calculator's remain, Phases 12 and 13).
  - The off-state program makes a projector on the host backend, refused only for want of FFTW ("projector%new:
    refused: built without FFTW ..."); `scripts/check_toy_offstate.sh --exec` rc 0.
  - The common gate, on the final tree: Debug and Release from scratch with `-DMLXF_WERROR=ON`, 0 warnings; the fast
    gate 13/13, Debug 34.04 s, Release 14.58 s (the base's 19.84 s was taken beside another gate: no growth to
    hold against the 2.0 s); `unit_core` 216 (Debug 214) with 1 GPU device, `unit_fft` 241, `unit_kernels` 6,271, all
    passed in both; the formatters rewrite nothing; the identity set 364 lines,
    `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*) (`logs/`, `identity/`, `all.log`).
  - The table's row, by decision 12's protocol (`timing.sh`, `timing.log`, `workflows/`; Release, seconds per pass,
    every invocation, *measured*):

    | Workflow | Setting | CPU route | GPU | CPU / GPU | MLX peak, summed | Notes |
    | --- | --- | --- | --- | --- | --- | --- |
    | `reproject` | bench, 3 × 10 | 0.8344, 0.8361 (0.8352) | 0.1452, 0.1415, 0.1419 (0.1419) | **5.89** | 14.7e9 B | the GPU's first two differed by 2.61 %, a third was run |
    | `reproject` | small, 3 × 10 | 0.08385, 0.08458 (0.08421) | 0.01312, 0.01266, 0.01244 (0.01266) | 6.65 | 1.84e9 B | GPU spread 5.48 % over three: passes of 13 ms |
    | `match` (R4) | bench, 3 × 10 | 6.972, 6.977 (6.975) | 0.5081, 0.5131 (0.5106) | **13.66** | 31.3e9 B | Phase 10: 7.949 / 1.416 = 5.61 |

    Stages of `reproject` at bench, 3 × 10 (the slowest part's profile pass): `pad_fft` 0.0583 against 0.0583 s
    (1.00); `expand_cmat` 0.0112 against 0.0194 (0.58); `vol_pad2ref_pfts_opt` 0.739 against 0.0106 (69.8);
    `memoize_refs` 0.00026 against 0.0643. On the CPU route the calculator memoizes its staged references inside
    `set_ref_pft`, so the CPU's `vol_pad2ref_pfts_opt` holds the gather, the hand-over and almost all of the
    memoization, and its `memoize_refs` only the last staging; the two stages are to be read together (0.740
    against 0.0749 s, 9.9).
  - R4, `match`'s stage `memoize_ptcls` before and after (*measured*, 3 × 10): CPU route 1.039 s → 0.086 s, GPU
    1.034 s → 0.087 s. The headline moved from 5.61 to 13.66; `fill_tab` alone is 6.895 against 0.376 s (18.4;
    Phase 10: 6.897 against 0.344).
  - Decision 11 for `reproject` (bench, one part, CPU route; *measured*): 3.153, 3.171 s with 1 thread and 0.5703,
    0.5691 s with 10. Flags: `pad_fft` weak scaling (5.49), `vol_pad2ref_pfts_opt` weak scaling (5.53),
    `memoize_refs` (4.34, a stage of 0.2 ms); `vol_pad2ref_pfts_opt` slow baseline: 2.851 s for 5.551e7 samples is
    51 thread-ns per sample, 1.43 of the 36 (*derived* reference), and more with more threads. A diagnostic split
    of that stage (one instrumented scratch copy, the machine not idle, `diag/`; *measured*, not by the protocol):
    per half the gather 1.114 s with 1 thread (40 ns per sample, 1.1 of the reference) and 0.149 s with 10
    (7.5 times), the hand-over and staged memoization 0.293 s and 0.051 s (5.7 times).
- **Frozen in this phase:** `size=small` of `reproject`: box 64, 2,000 directions, `pftsz` 72, shells 2 to 25
  (`WORKFLOW_SIZES`); `WORKFLOW_REF_REPROJECT` 3.6e-8 thread-seconds per sample (decision 11's, *derived*);
  `mode=agree`'s bound for the sections (below). No existing floor, tolerance or assertion was changed.
- **Decisions taken under delegation:**
  - The host projector plans its transform at `new` from `parameters%nthr` (as SIMPLE's image plans) and is
    refused there without FFTW; `cmat_exp` is public, as SIMPLE's; the gather is a private module procedure with
    SIMPLE's name, one direction per iteration, the default team (as SIMPLE's and the polar memoization's), the
    device kernel's window arithmetic in single precision with its own copy of the window's coefficients (a host
    module may not import the device module); the workspace's refusals are repeated word for word for the host.
  - R4 was taken wider than its letter: `l_fft` governs the memoization of the particles **and of the host route's
    references**, on **both backends**, and the workflows' GPU mode sets `l_fft` where the build has FFTW. Reason:
    the memoization is host code in both modes and SIMPLE runs it through FFTW; leaving the direct sums in either
    mode would keep a toy's artifact in the table (1.03 s of the GPU's 1.42 s in `match`). `mode=gpu` still runs
    without FFTW (direct sums). `TOY_STAGES` of the summary is therefore empty, and the second headline "without
    the toy stage" is no longer printed. The default (`l_fft` false) is untouched.
  - **`mode=agree`'s bound.** The first bound written, the sum of the fixtures' gates (2 × `POLAR_ROW_FACTOR` ×
    `PROJ_FIXTURE_ERR` = 6.012e-06), failed: 508 of 3,454,002 judged samples, the worst 1.339e-05
    (`agree1/agree.log`). Each route was then measured against the stencil in double precision at this geometry
    (coordinates up to 50): CPU 7.4e-06, GPU 1.40e-05. That is the single-precision coordinates' error which K2
    froze `PROJ_BENCH_ERR` for (1.4516e-05 at box 160); the fixtures' bound is calibrated on coordinates under 8 and
    holds there for both routes. The agreement is therefore judged with `PROJ_BENCH_ERR`'s gate: each route within
    2.903e-05 of the double-precision stencil and the two within 5.806e-05 of each other. This is a new check, not
    a wider existing one, and the host route is the more accurate of the two; it is the maintainer's to overrule.
  - `size=small` does not meet decision 3's lower bound of 0.2 s a pass (*guessed*): the GPU's pass hardly grows
    with the directions (6.7 ms at 2,000, 9.9 ms at 4,000, one part) while its footprint does (1.35e9 B at 2,000,
    2.33e9 B at 4,000, beyond 2 GiB). The footprint was taken as the binding bound and 2,000 directions frozen
    (a part's peak footprint 1.38e9 B with the GPU, 0.20e9 B on the CPU route, *measured* at 3 × 10).
  - Every part of `reproject` does all the work (`splits_work`); its record's share is the whole.
  - `README.md` and `AI_notes/policies/test_environment_policy.md` name the suites `null`, `insert`, `match` and the
    toy-stage flag; both are Phase 14's files and were left.
- **Proposals (not applied; skills and `CLAUDE.md` are not this run's to edit):** the projector's tester labels the
  host form's errors with the current device's name ("on the gpu"), which is cosmetic; the test rules could say
  that a fresh executable of a hand-configured tree is `test/mlxf_test_exec` until the install copies it to `bin/`.
- **What it means, in short:** the projector now runs on the host as SIMPLE's does and is as accurate as the
  device (more so at large radii). Preparing one state's references at box 160 takes 0.84 s on 3 × 10 CPU threads
  and 0.14 s with the GPU, 5.9 times; nearly all the CPU time is the gather, which the fused kernel does 70 times
  faster, while the transform and the expansion gain nothing. The CPU gather is flagged: 51 thread-ns per sample
  against the 36 of the reference, and it scales 5.5 times on 10 threads, so the 5.9 is, if anything, generous to
  the GPU. With the particles memoized through FFTW in both modes, `match` is 13.7 times.

### Phase 12, the Cartesian calculator's host route and the workflow `pose` (2026-11-29, 00:43 to 01:33, local M5 Ultra; run `mlxf_workflows_b`)

- **Base:** `dff8010` with the entries of Phases 10 and 11 in the working tree; machine and toolchain as Phase 10's
  (Apple M5 Ultra, 30 cores, 96 GB; MLX 0.32.4, FFTW 3.3.11 with its threads library). Paths below are under
  `/Users/hael/agent_runs/mlxf_workflows_b/scratch/keep/phase12` unless they are the repository's. Rulings applied:
  R2 (the one-minute load 1.26 to 1.97 before each go, *measured*, the records' `load before` lines), R3 (the
  host calculator's plan is made serially at `new`). SIMPLE was read at `28c753993` for the names and the loop
  order of `pose_normal_terms` and for how `refine_pose` is called (one optimizer per particle on a thread).
- **Files changed:** `src/test/toys/cartft/mlxf_toy_cartft_calc.f90` (the host state `nthr`, `plan_fwd`,
  `cmat_exp`; host bodies beside the guarded device calls in `new`, `kill`, `set_ref`, `predict`,
  `pose_normal_terms`, `pose_normal_terms_batch`; the private `set_ref_host`, `predict_host`, `host_refusal`,
  `host_terms_batch`, `finalize_host_terms`, `shift_phase_tables`, `gather`, `host_sums`),
  `mlxf_toy_cartft_pose_opt.f90` (the host team's loop in `refine_pose_batch`, the private `solve_to_end`),
  `mlxf_toy_cartft_calc_tester.f90` (the host form of `test_terms`, `test_near_tie`, `test_shell_residual`,
  `test_middle`; `test_host_lifecycle`, `test_host_teams`, `new_calc`; the refusal's assertion is gone),
  `mlxf_toy_cartft_pose_opt_tester.f90` (the host form of recovery, noisy agreement, independence and shell
  residual); `src/test/toys/mlxf_toy_seam_tester.f90` (the Cartesian calculator's refusal became cycles on the host
  backend with a transaction of the optimizer); `test/offstate/mlxf_offstate_exec.f90`;
  `src/test/framework/mlxf_test_defs.f90` (the sizes of `pose`, `WORKFLOW_POSE_BATCHTHRSZ`,
  `WORKFLOW_POSE_NBATCH_SMALL`, `WORKFLOW_POSE_SEED`); new `src/test/bench/mlxf_bench_workflow_pose.f90`;
  `src/test/bench/mlxf_bench_workflow.f90` (the suite, the type `wf_pose`, `needs_fftw`, `splits_work`, the
  interface of `blob_volume`), `mlxf_bench_workflow_reproject.f90` (its volume maker became the shared module
  procedure `blob_volume`, the same bits); `scripts/run_workflow.sh` (`all` is `insert match reproject pose`),
  `scripts/workflow_summary.py` (the scaling flag by rate where the records give a stage's units; a reference
  line without a number is no reference), `scripts/toy_mirror.txt` (two additions' descriptions name the host
  route; no new public name); `AI_notes/policies/toy_example_policy.md` (section 8, point 4);
  `AI_notes/specification/code_base_map.md`; this plan. Nothing under `src/core`, `src/defs` or `build/gen`; no file outside the
  table's rows for Phase 12; `scripts/toy_seam.txt` and `scripts/check_rules.py` did not need a line.
- **Exit items** (every judgment before any timing; the journal has the order):
  - Decision 9, the three bounds, the host route against the pose oracle on the calibration seed (*measured*,
    Release, `logs/unit_kernels_Release.log`; first attempt, nothing tuned; Debug gave 1.565e-07, 5.08e-08,
    2.69e-07):

    | Quantity | Host, Euclidean | Host, correlation | Frozen bound (the device's, seed 1) |
    | --- | --- | --- | --- |
    | objective | 1.621e-07 | 4.41e-08 | `CARTFT_OBJ_ERR` 2.372e-07 |
    | gradient | 4.91e-08 | 3.20e-08 | `CARTFT_GRAD_ERR` 1.265e-07 |
    | matrix | 2.83e-07 | 2.64e-07 | `CARTFT_MAT_ERR` 1.004e-06 |

    The host is held to the bounds themselves on seed 1 (three new assertions per objective) and, as the device, to
    `POLAR_ROW_FACTOR` times them on seeds 2 and 3 (worst there, Debug: objective 1.31e-07, gradient 1.19e-07,
    matrix 8.14e-07). Also within their existing numbers: the prediction, the scale, the near tie, the residual by
    shell (8.9e-08), and the middle fixture at box 64 (`suite=cartft_calc_n64`, 4.51e-06 against
    `CARTFT_N64_ERR` 8.80e-06 on seed 1; 176/176, `logs/cartft_calc_n64_Release.log`).
  - Planted violation: the middle B-spline weight of the host gather times 1.001 gives objective 4.1e-03, gradient
    1.3e-03, matrix 4.2e-03 on seed 1 and fails the ceilings, the factors and the three new assertions
    (`logs/planted_violation.log`); removed, the file restored byte for byte, the suite green again (402/402).
  - The planted poses are recovered as the tester demands (`suite=cartft_pose_opt`, host form, *measured*): every
    noise-free transaction commits on the three seeds and both objectives; Euclidean recovery on seed 1 6.09e-08
    rad and 9.21e-08 pixels (the device's frozen `CARTFT_REC_ROT` 1.527e-07, `CARTFT_REC_SHIFT` 2.638e-07, judged
    at `CARTFT_POSE_FLOOR_FACTOR` times them); the correlation within its fixed ceiling 1e-3 (worst 8.3e-05, seed 1); the noisy
    transactions end where the oracle's solve ends (6.97e-08 rad, 6.87e-08 pixels on seed 1).
  - A particle's result does not depend on the team: `test_independence` on the host form, 4 threads against 1,
    poses, statuses and passes bit for bit, and a particle alone as in its batch, both objectives; the
    calculator's batch terms and shell residuals of 4 threads against 1 bit for bit (`test_host_teams`).
  - `mode=agree` passes for `pose` at `size=small` (`logs/agree_pose_Release.log`, 10 threads, *measured*):
    10,000 noise-free transactions, all committed on both routes; the planted poses recovered within 1.45e-08 rad
    and 8.70e-08 pixels on the CPU route and 6.58e-08 rad and 6.05e-07 pixels with the GPU (bounds 6.107e-07 and
    1.055e-06, `CARTFT_POSE_FLOOR_FACTOR` times the frozen recovery numbers); the two routes' poses differ by
    6.71e-08 rad and 5.95e-07 pixels (bounds 1.221e-06 and 2.110e-06, the sum of the two routes' bounds). **This
    is not the bound the phase's text names:** see the first decision below. `reproject` passes again.
  - The ledgers hold: `scripts/check_tree.sh` passed (rules `mirror`, `seam`, `arity` among them); the seam's
    sub-suite cycles the Cartesian calculator on both backends and runs a transaction on the host one, 190/190.
    The refusal "the toy has no host route" of `cartft_calc` is gone from the tree (the reconstructor's remains,
    Phase 13).
  - The off-state program makes a host calculator, refused only for want of FFTW ("cartft_calc%new: refused:
    built without FFTW ..."), and its optimizer evaluates nothing on it; `scripts/check_toy_offstate.sh --exec` rc 0
    (135, 402, 3,744 and 810 table lines byte for byte).
  - The common gate, on the final tree: Debug and Release from scratch with `-DMLXF_WERROR=ON`, 0 warnings; the fast
    gate 13/13, Debug 34.55 s, Release 14.65 s (Phase 11: 34.04 and 14.58 s; 0.07 s of the 2.0 s allowed);
    `unit_core` 216 with 1 GPU device, `unit_fft` 241, `unit_kernels` 6,534 (Phase 11: 6,271), all passed in both;
    the formatters rewrite nothing; the identity set 364 lines,
    `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*) (`logs/`, `identity/`, `all.log`).
    `MLXF_CTEST_BUDGET` is 13.
  - The table's row, by decision 12's protocol (`timing.sh`, `timing.log`, `workflows/`; Release, seconds per pass,
    every invocation, *measured*; no invocation was repeated or left out):

    | Workflow | Setting | CPU route | GPU | CPU / GPU | MLX peak, summed | Notes |
    | --- | --- | --- | --- | --- | --- | --- |
    | `pose` | bench, 3 × 10 | 5.837, 5.849 (5.843) | 1.107, 1.097 (1.102) | **5.30** | 9.74e9 B | 30,000 particles a pass |
    | `pose` | small, 3 × 10 | 0.9391, 0.9424 (0.9407) | 0.3927, 0.3832, 0.3851 (0.3851) | 2.44 | 0.65e9 B | the GPU's first two differed by 2.48 %, a third was run; all three are beyond 2.3 % |

    Stages at bench, 3 × 10 (the slowest part's profile pass): `set_ref` 0.0556 against 0.0371 s (1.50); `align`
    5.809 against 1.060 s (5.48). A pass of a part is 10,000 transactions, all committed, 46,554 evaluations on
    the CPU route and 46,607 with the GPU (*measured*, the records' `last pass` line).
  - Decision 11 for `pose`, scaling only (bench, one part, CPU route; *measured*): 3.458, 3.464 s with 1 thread
    for 1,000 particles and 4.080, 4.079 s with 10 threads for 10,000 (the work grows with the threads, as SIMPLE's
    batch does). `align`: 316 particles per second with 1 thread, 2,472 with 10, a gain of 7.83; `set_ref`
    0.302 s against 0.038 s, 7.92 (*derived* from the two settings). Neither is under 6.0: no flag. The record and
    the summary say that no reference cost per thread is in hand. At 3 × 10 the CPU route gives 5,164 particles
    per second, 16.4 times one thread on 30 threads (*derived*): 5.8 thread-milliseconds per particle against 3.2
    alone.
- **Frozen in this phase:** `size=small` of `pose`: box 64, shells 2 to 25, 20 batches a part of 50 particles per
  thread (`WORKFLOW_SIZES`, `WORKFLOW_POSE_NBATCH_SMALL`), chosen from one probe at one part with 10 threads
  (`probe/`: 0.625 s on the CPU route, 0.317 s with the GPU) and met at 3 × 10: passes of 0.94 s and 0.39 s
  (inside 0.2 to 30 s), a part's peak footprint 0.15e9 B on the CPU route and 0.62e9 B with the GPU (under 2 GiB)
  (*measured*). `size=bench`: box 160, shells 2 to 62, `CARTFT_BENCH_NBATCH` = 20 batches of 50 × `nthr`, the
  Cartesian benchmark's. `mode=agree`'s bounds for the poses (above). No existing floor, tolerance or assertion
  was changed.
- **Decisions taken under delegation:**
  - **`mode=agree` does not use `CARTFT_SOLVE_TOL`, which the phase's text names.** That constant is 1e-10: the
    tolerance between two double-precision solves fed the oracle's terms. Two single-precision routes cannot meet
    it: the GPU route alone ends 6.05e-07 pixels from the planted shift on noise-free particles (its own
    single-precision floor, inside the tester's bound), so the routes differ by 5.95e-07 pixels and 6.71e-08 rad,
    some 6,000 times the constant (*measured*). Asserted instead is decision 10's rule, the sum of the two routes'
    frozen bounds (2 × `CARTFT_POSE_FLOOR_FACTOR` × `CARTFT_REC_ROT` and `CARTFT_REC_SHIFT`), with every
    transaction committed and each route recovering the planted poses as the tester demands; the printed line
    gives the measured differences and the constant side by side. No existing bound was widened, but the exit
    item as the phase words it is **not met to the letter**; it is the maintainer's to rule.
  - **Without FFTW the CPU route of `pose` is refused** (decision 7), although decision 6 lists `pose` among the
    workflows that run without it. The reference's preparation is the transform of a padded 320³ cube; decision 7
    forbids a direct sum for the new host routes and the house rules a second path. `cartft_calc%new` on the
    host backend is refused with the line that names the install, `needs_fftw` names `pose`, and `mode=gpu`
    runs without FFTW. Decision 6's bullet is the one that does not hold.
  - The host evaluation: SIMPLE's loop (k outer, h from 0 or 1, the centre once after), the padded coordinates
    from the rotation's rows in double precision rounded once, the shift's phase tables in double precision
    rounded once (the device forms the phase's argument in single precision), the gather, the Jacobians and each
    pixel's products in single precision, the sums in double precision (23 or 27, in the device's order, so that
    the same finalisers read them), the residual by shell in the same pass.
  - On the host each slot is evaluated on its own band and objective; the refusal of a slot whose band differs
    from the batch's is the device's (its one pixel table) and is not repeated.
  - `cartft_pose_opt` has no switch and no new public name: a calculator without device state (`ws` not
    allocated) is the host's. The seeds go through `pose_normal_terms_batch` (one entry per iteration of the
    team's loop; the validation and the messages are the lockstep's), then one particle per iteration of a
    `parallel do` with `schedule(static)`, each solve carried to its end by `pose_normal_terms`, which on the host
    writes nothing of the calculator.
  - The workflow's work: a part refines its own 20 batches of 50 × `nthr` particles, taken from the pool of 1,500
    after the previous part's (decision 3's "per part"; `splits_work` is false and the record's share is the
    batches). The particles are made by the route's own prediction, as the Cartesian benchmark's, with its noise
    and starts; for `mode=agree` they are noise-free and made by the host route for both modes, so that the
    planted poses are the answer and the two routes see the same bytes. The stages are `set_ref` and `align`
    (the slots' staging and the transactions).
  - The summary's scaling flag compares rates: where both records give a stage's units (`units align`) the gain
    is the units per second with 10 threads over that with 1, else the seconds' ratio as before (Phase 11's
    summary is reproduced byte for byte). The record's line `reference cost : none in hand for this workflow` is
    read as no reference, so the summary prints its sentence.
  - `README.md` and `AI_notes/policies/test_environment_policy.md` are Phase 14's files and were left.
- **Proposals (not applied):** `set_eval_form`, `set_eval_tile` and `set_eval_kernel` on a host calculator answer
  "refused: no calculator (new)", the wording from before a host calculator could exist; "the forms are the MLX
  backend's" would be exact. Decision 6's last bullet and the phase's `CARTFT_SOLVE_TOL` want a ruling in the
  plan's text.
- **What it means, in short:** the Cartesian calculator now evaluates a particle on the host as SIMPLE's does, at
  least as close to the oracle as the device (objective 1.6e-07 against the frozen 2.4e-07), and the optimizer
  carries one particle per thread to the end of its solve. Refining 30,000 particles at box 160 takes 5.84 s on
  3 × 10 CPU threads and 1.10 s with the GPU: 5.3 times. The CPU route scales 7.8 times on 10 threads, so the
  baseline is not weak; three parts together lose more (16.4 times on 30 threads). At box 64 the GPU's gain is
  2.4 times; why it is smaller there was not diagnosed.
  The two routes end at the same poses to 6e-07 pixels, which is the GPU route's single-precision floor, not the
  1e-10 the plan's text asked for.

### Phase 13, the PCG reconstruction's host route and the workflow `pcg` (2026-11-29, 01:34 to 02:40, local M5 Ultra; run `mlxf_workflows_b`)

- **Base:** `dff8010` with the entries of Phases 10 to 12 in the working tree; machine and toolchain as Phase 10's
  (Apple M5 Ultra, 30 cores, 96 GB; MLX 0.32.4, FFTW 3.3.11 with its threads library). Paths below are under
  `/Users/hael/agent_runs/mlxf_workflows_b/scratch/keep/phase13` unless they are the repository's. Rulings applied:
  R2 (the one-minute load 1.24 to 2.00 before each go, *measured*, the records' `load before` lines), R3 (the two
  3D plans are made serially at `new`; FFTW's threads only where a dimension reaches the ruling's sizes). SIMPLE
  was read at `28c753993` for the names and the loop order of its host engine (`pcg_operator`, `pcg_solve`) and of
  the five operator procedures.
- **Files changed:** `src/test/toys/recon/mlxf_toy_pcg_solver.f90` (the host engine: the abstract `pcg_operator`
  with `size`, `apply`, `precond`, `dot` on host vectors, and `pcg_solve`, beside `pcg_solver_outcome`),
  `mlxf_toy_reconstructor_pcg.f90` (the host state `nthr`, the two plans, the work arrays, `Khat`, `precond`,
  `b_rhs`; host bodies in `new`, `kill`, `mask_mul`, `set_raw_accum`, `end_accum`, `finalize_density_accum`,
  `finalize_khat`, `calibrate_kernel`, `apply_normal`, `apply_normal_kernel`, `apply_precond`, `dot_real_volume`,
  `solve_accum`, `copy_spectra`, `copy_volumes`; the private adapter of the engine; the constant `NO_HOST_ROUTE`
  is deleted), `mlxf_toy_reconstructor_pcg_tester.f90` and `mlxf_toy_reconstructor_pcg_tester_solve.f90` (the
  fixture's `l_host`; the host form of the operator, solve, repeatability and history tests on three seeds and of
  the box-32 suite; `test_host_backend`, `test_host_refused`; the assertions of "no host route" are gone);
  `src/test/toys/mlxf_toy_seam_tester.f90` (the reconstructor's refusal became 1,000 cycles on the host backend);
  `test/offstate/mlxf_offstate_exec.f90`; `src/test/framework/mlxf_test_defs.f90` (the sizes of `pcg`,
  `WORKFLOW_PCG_NHALF_SMALL`, `WORKFLOW_PCG_SEED`, `WORKFLOW_PCG_MSKRAD_FRAC`); new
  `src/test/bench/mlxf_bench_workflow_pcg.f90`; `src/test/bench/mlxf_bench_workflow.f90` (the suite, the type
  `wf_pcg`, `needs_fftw`, `splits_work`); `scripts/run_workflow.sh` (`all` is `insert match reproject pose pcg`;
  `pcg` runs as one process), `scripts/workflow_summary.py` (the note of the one process), `scripts/toy_mirror.txt`
  (six lines for the host engine's names, SIMPLE's); `AI_notes/policies/toy_example_policy.md` (section 8, points 4
  and 5); `AI_notes/specification/code_base_map.md`; this plan. Nothing under `src/core`, `src/defs` or `build/gen`; no file outside
  the table's rows for Phase 13; `scripts/toy_seam.txt` and `scripts/check_rules.py` did not need a line.
- **Exit items** (every judgment before any timing; the journal has the order):
  - Decision 9, the tester's bounds on the host route, against the oracle (`RECON_PCG_TOLERANCES`, frozen for the
    device; *measured*, Release, seed 1, `logs/reconstructor_pcg_Release.log` and
    `logs/reconstructor_pcg_n32_Release.log`; first attempt, nothing tuned; Debug in `logs/judge_debug_small.log`
    and `logs/judge_debug_n32.log` agrees to the digits shown except the iterates, 2.50e-06 and 1.83e-06 at
    box 8):

    | Quantity | Host, box 8 | Host, box 32 | The device (GPU), box 8 / 32 | Frozen bound |
    | --- | --- | --- | --- | --- |
    | kernel | 5.73e-08 | 8.95e-08 | 4.14e-08 / 7.23e-08 | 4.768e-07 |
    | spectrum | 9.16e-08 | 8.90e-08 | the same bits' value | 4.768e-07 |
    | right-hand side | 9.10e-08 | 7.27e-08 | 1.22e-07 / 1.46e-07 | 4.768e-07 |
    | operator | 1.51e-07 | 2.06e-07 | 2.87e-07 / 4.04e-07 | 8.077e-07 |
    | preconditioner | 8.80e-08 | 2.13e-07 | 1.94e-07 / 4.94e-07 | 9.889e-07 |
    | symmetry | 4.26e-09 | 2.75e-10 | 3.67e-10 / 1.61e-10 | 4.768e-07 |
    | inner product | 0 | - | 1.38e-08 / - | 4.768e-07 |
    | residual history (E) | 3.90e-08 | 1.17e-08 | 5.39e-08 / 8.62e-08 | 4.768e-07 |
    | step (E) | 1.91e-07 | - | 3.71e-07 / - | 7.425e-07 |
    | iterate (E) | 2.58e-06 | 2.45e-06 | 4.04e-06 / 3.11e-06 | 1.673e-05 |
    | iterate (F, 5 iterations) | 1.81e-06 | 4.94e-06 | 1.67e-06 / 5.61e-06 | 1.673e-05 |

    The host's inner product is the oracle's to the bit (summed in double precision, as decision 9 asks). Seeds 2
    and 3 are within the same bounds (worst iterate 2.54e-06 at box 8; worst operator 2.15e-07 and preconditioner
    2.17e-07 at box 32, seed 3). `suite=reconstructor_pcg` 273/273, `suite=reconstructor_pcg_n32` 144/144, Debug
    and Release. The true residual after 200 iterations (5.75e-05 at box 8) is reported, not gated, as for the
    device.
  - Planted violation: the host `apply_normal_kernel`'s product times 1.001 fails 18 of the 273 assertions
    (`logs/planted_violation.log`); removed, the file restored byte for byte, the suite green again (273/273).
  - The maps repeat bit for bit at a fixed team: `test_repeatability` on the host form; the map of five iterations
    of a team of 1 against a team of 4 bit for bit (`test_host_backend`), which is more than the exit asks; and in
    `mode=agree` every map made again within the pass, 44 of 44 on the CPU route and 44 of 44 with the GPU, at 10
    and at 30 threads (`agree1/agree_small_repeat_nthr10.log`, `..._nthr30.log`, *measured*).
  - `mode=agree` passes for `pcg` at `size=small` (`logs/agree_pcg_Release.log`, 10 threads, *measured*): the two
    routes' shipped maps differ in the relative 2-norm by 7.151e-06 (first half, 2 iterations), 8.400e-06 (first
    half, 5), 6.457e-06 (second half, 2) and 8.153e-06 (second half, 5), against 3.346e-05, twice the frozen
    bound of the iterate (decision 10's sum of the two routes' bounds); both routes ran the iterations asked.
    `insert`, `match`, `reproject` and `pose` pass again.
  - The ledgers hold: `scripts/check_tree.sh` passed (rules `mirror`, `seam`, `arity`, `nanmax` among them); the
    seam's sub-suite cycles the reconstructor on both backends with its live counts asserted. The refusal "the toy
    has no host route" is gone from the tree: every toy class has its host route.
  - The off-state program makes a host reconstructor, refused only for want of FFTW ("reconstructor_pcg%new:
    refused: built without FFTW ..."), and its kernel product is refused on it; `scripts/check_toy_offstate.sh
    --exec` rc 0 (135, 402, 3,744 and 810 table lines byte for byte; `logs/offstate.log`).
  - The common gate, on the final tree (run twice, the first before the last additions to `mode=agree`:
    `logs_first/`, `all_first.log`): Debug and Release from scratch with `-DMLXF_WERROR=ON`, 0 warnings; the fast
    gate 13/13, Debug 37.76 s, Release 15.47 s (Phase 12: 34.55 and 14.65 s; 0.82 s of the 2.0 s allowed; the
    first run 37.31 and 15.54 s); `unit_core` 216 in Debug and 215 in Release with 1 GPU device (the count moves
    between runs, as recorded before), `unit_fft` 241, `unit_kernels` 6,615 (Phase 12: 6,534), all passed in
    both; the formatters rewrite nothing; the identity set 364 lines,
    `e2d65e8861d23ef7d731960e17269c6ecaed23fc46d735a1dc37f0bb4d33dba5` (*exact*) (`logs/`, `identity/`, `all.log`).
    `MLXF_CTEST_BUDGET` is 13.
  - The table's row, by decision 12's protocol (`timing.sh`, `timing.log`, `workflows/`; Release, seconds per pass,
    every invocation, *measured*; no invocation was repeated or left out). The setting `3 × 10` is run as one
    process with 30 threads (the first decision below), and the records and the summary say so:

    | Workflow | Setting | CPU route | GPU | CPU / GPU | MLX peak | Notes |
    | --- | --- | --- | --- | --- | --- | --- |
    | `pcg` | bench, 1 × 30 | 0.7700, 0.7702 (0.7701) | 0.2518, 0.2507 (0.2512) | **3.07** | 3.59e9 B | 2 half maps a pass, box 160, padded 320³; spreads 0.03 % and 0.45 % |
    | `pcg` | small, 1 × 30 | 1.101, 1.101 (1.101) | 0.2538, 0.2519 (0.2528) | 4.36 | 0.31e9 B | 24 half maps a pass, box 64; spreads 0.03 % and 0.78 % |

    Stages at bench, CPU route against GPU, per pass of two half maps: `set_raw_accum` 0.00662 against 0.00551 s
    (1.20); `end_accum` 0.1301 against 0.1072 s (1.21); `solve_2` 0.1901 against 0.0438 s (4.34); `solve_5`
    0.4537 against 0.0915 s (4.96). At small: 0.00523 / 0.00451 (1.16), 0.1494 / 0.0764 (1.95), 0.2775 / 0.0539
    (5.15), 0.6683 / 0.1169 (5.72). The largest resident size at bench is 2.05e9 B on the CPU route and 2.42e9 B
    with the GPU (the summary's column). The relative residual after five iterations at bench is 4.508e-03 (the
    record's `last pass` line): two and five iterations are a cost, not a converged map.
  - Decision 11 for `pcg`, scaling only (bench, one process, CPU route; *measured*): 7.99, 7.99 s with 1 thread
    and 1.221, 1.222 s with 10 threads for the same two half maps, a gain of 6.54 (*derived*). By stage:
    `solve_2` 2.034 to 0.3046 s (6.68) and `solve_5` 5.053 to 0.7341 s (6.88), no flag; `end_accum` 0.8812 to
    0.1766 s (4.99), **flagged as weak scaling** (under 6.0); `set_raw_accum` 0.00661 to 0.00662 s (1.00),
    flagged too, a serial copy of the accumulators and 0.9 % of the pass. With 30 threads the pass is 10.4 times
    one thread (*derived*). The record and the summary say that no reference cost per thread is in hand.
- **Frozen in this phase:** `size=small` of `pcg`: box 64 (padded 128³), 24 half maps a pass
  (`WORKFLOW_SIZES`, `WORKFLOW_PCG_NHALF_SMALL`), chosen from one probe of 2 half maps with 30 threads (`probe/`:
  0.0918 s on the CPU route, 0.0213 s with the GPU), the count raised so that the GPU's pass reaches 0.2 s, and met:
  passes of 1.10 s and 0.253 s (inside 0.2 to 30 s), the largest resident size 0.16e9 B on the CPU route and
  0.29e9 B with the GPU (under 2 GiB) (*measured*). `size=bench`: box 160 (padded 320³), 2 half maps. The support's
  radius 0.35 of the box (`WORKFLOW_PCG_MSKRAD_FRAC`), the seeds 5000 + the half (`WORKFLOW_PCG_SEED`).
  `mode=agree`'s bound for the maps, twice the frozen bound of the iterate. No existing floor, tolerance or
  assertion was changed.
- **Decisions taken under delegation:**
  - **`pcg` runs as one process with all the setting's threads** (`nparts=3 nthr=10` becomes 1 × 30, in
    `run_workflow.sh`, the records' directory names and the summary's note). A reconstruction is one volume: it
    is not split into parts as particles are, and three processes would time three reconstructions sharing the
    GPU, which no consumer runs. The row is therefore not a 3 × 10 row like the others'; if the table wants all
    rows alike, the alternative is three independent reconstructions, one per part.
  - **`end_accum` scales 4.99 on 10 threads and is flagged; it was not tuned.** Its transforms are threaded; what
    is serial is the toy's shared host code of the density statistics and the divisions' passes, which the
    device route runs on the host as well. It is 17 % of the CPU pass at 30 threads. Left as measured: times
    never pass or fail, and threading it is a change of the shared host code that the GPU route would gain from
    too.
  - `get_pcg_operator` stays refused on the host backend, reworded ("the host backend has no operator on device
    vectors; its operator is the five host procedures"): that operator's vectors are device arrays. The host
    engine is reached through `solve_accum`, as SIMPLE's.
  - The host engine keeps SIMPLE's names `pcg_operator` and `pcg_solve` in `mlxf_toy_pcg_solver` (the mirror's
    six lines); the reconstructor, which also imports the device engine's names, renames them on import.
  - The host procedures follow SIMPLE's: the centre embedding into the padded cube (the device embeds at the
    corner, the same operator), the kernel's product under the team, the inverse scaled once by the padded
    cube's size, the ridge added last; the inner products are sums in double precision and they and the vector
    updates are serial, as SIMPLE's.
  - The plans are made at `new`, not at the first product, so that a build without FFTW is refused at `new` with
    the line that names the install, as the other host routes.
  - On the host the raw accumulators are kept until `end_accum` has succeeded, so that a refused `end_accum`
    leaves the object as it was (the device's rule).
  - The workflow solves production's system (the absolute ridge `PCG_LAMBDA`, the support's mask) from a zero
    start, 2 and then 5 iterations per half map, on the oracle's accumulators; its stages are `set_raw_accum`,
    `end_accum`, `solve_2`, `solve_5`.
  - The device's tests of handle counts and of the lifecycle of device arrays have no host form and were not
    copied; the host's lifecycle is the seam's cycles and `test_host_backend`.
  - `README.md`, `AI_notes/policies/test_environment_policy.md` and `docs/algorithms/` are Phase 14's files and were
    left.
- **Proposals (not applied):** a reconstructor's `msg` survives `kill` and `new` (it is cleared only when the
  density is finalised), so a refusal's text can be read after a later successful `new`; `new` could clear it.
  The seam tester met this and orders its checks around it. `mode=agree` of `pcg` prints the runtime's note of
  `IEEE_UNDERFLOW_FLAG` at its end (its origin was not traced; denormals in the maps' tails, *guessed*); the
  assertions pass, and a line in the test
  environment's policy would say so.
- **What it means, in short:** the PCG reconstruction now runs on host arrays as SIMPLE's does, with FFTW's
  threaded transforms at twice the box, and is at least as close to the oracle as the device on the operator
  (1.5e-07 against a frozen 8.1e-07) and on the iterates. With that, every toy class has a host route and no
  refusal "no host route" remains. Two half maps at box 160, each solved for 2 and for 5 iterations, take 0.77 s
  on 30 CPU threads and 0.25 s with the GPU: 3.1 times for the pass, 4.3 to 5.0 times for the solves, and only
  1.2 times for the assembly, which is mostly host work on both routes. The CPU solves scale 6.7 to 6.9 times on
  10 threads, so the solve's baseline is not weak; the assembly's is (5.0), and it was left as it is. The two
  routes' maps agree to 8e-06, and each route repeats its maps bit for bit.

### Phase 14, the full table and the record (2026-11-29, 02:40 to 05:53, local M5 Ultra; run `mlxf_workflows_b`)

- **Base:** `dff8010` with the entries of Phases 10 to 13 in the working tree; machine and toolchain as Phase 10's.
  The Release executable is Phase 13's final build (`scratch/build_Release`): no source of the executable changed in
  this phase. Paths below are under `/Users/hael/agent_runs/mlxf_workflows_b/scratch/keep/phase14` unless they are
  the repository's. Rulings applied: R2 (the one-minute load 1.11 to 2.00 before each go, *measured*, the run_parts
  logs under `workflows/runs`), R5 (one report, `mlxf_cpu_gpu_workflows_b_report.md`; the path the engine's sentence
  names is not written), R6 (the insertion is stated as measured and no gain is promised for it).
- **Files changed:** `docs/algorithms/13_cpu_and_gpu.md` (rewritten for five workflows, three settings and two
  sizes), `docs/algorithms/README.md` (the index's section), `06_polar_matching.md`, `07_projection_and_insertion.md`,
  `08_pose_refinement.md`, `09_pcg_reconstruction.md` (one pointing line each; page 07 already pointed to the page
  for the insertion and gains the line for the projection); `README.md` (the section's five workflows, the note on
  `pcg` and on FFTW); `AI_notes/policies/test_environment_policy.md` (the paragraph of `bench_workflow`: the six suites,
  how the parts share the work, `pcg` as one process, the refusals without FFTW, the note on `mode=agree` of `pcg`);
  `AI_notes/policies/toy_example_policy.md` (section 8, point 4: a lead paragraph that says every class has both
  backends and what a host route is; the class paragraphs are Phases 3 and 11 to 13's); `scripts/workflow_summary.py`
  (one sentence: "No reference cost per thread is in hand for this workflow at this size"); new
  `AI_notes/notes/completed/mlxf_cpu_gpu_workflows_b_report.md`; this plan. No Fortran file, so
  `AI_notes/specification/code_base_map.md` is unchanged. Nothing under `src/core`, `src/defs` or `build/gen`.
- **Exit items:**
  - The summary for five workflows, three settings and two sizes: `workflows/BENCH/WORKFLOW_SUMMARY.md` and `.tsv`
    (28 settings: 3 × 10 at bench and small, 1 × 30 and 6 × 5 at bench, and decision 11's one-part runs with 10
    threads and 1), every part's record beside it (52 files) and every invocation's run_parts directory
    (`workflows/runs`, 104); `timing.sh`, `timing.log` (02:41:08 to 05:48:17, 16 steps, every one rc 0). Decision
    12's protocol throughout; no invocation was repeated or left out. Seconds per pass, every invocation (the
    headline in brackets), *measured*:

    | Workflow | Setting | CPU route | GPU | CPU / GPU | MLX peak, summed |
    | --- | --- | --- | --- | --- | --- |
    | `insert` | bench, 3 × 10 | 0.2274, 0.2292 (0.2283) | 0.3291, 0.3220 (0.3256) | **0.70** | 2.49e9 B |
    | `match` | bench, 3 × 10 | 6.990, 6.986 (6.988) | 0.5006, 0.4960 (0.4983) | **14.02** | 31.3e9 B |
    | `reproject` | bench, 3 × 10 | 0.8219, 0.8449, 0.8411 (0.8411) | 0.1473, 0.1414, 0.1446 (0.1446) | **5.82** | 14.7e9 B |
    | `pose` | bench, 3 × 10 | 5.835, 5.857 (5.846) | 1.118, 1.122 (1.120) | **5.22** | 9.74e9 B |
    | `pcg` | bench, 1 × 30 | 0.7695, 0.7693 (0.7694) | 0.2498, 0.2500 (0.2499) | **3.08** | 3.59e9 B |
    | `insert` | small, 3 × 10 | 0.1277, 0.1284 (0.1281) | 0.2859, 0.2926, 0.2859 (0.2859) | 0.45 | 0.38e9 B |
    | `match` | small, 3 × 10 | 1.494, 1.490 (1.492) | 0.2046, 0.2014 (0.2030) | 7.35 | 1.72e9 B |
    | `reproject` | small, 3 × 10 | 0.08416, 0.08388 (0.08402) | 0.01264, 0.01286 (0.01275) | 6.59 | 1.84e9 B |
    | `pose` | small, 3 × 10 | 0.9347, 0.9337 (0.9342) | 0.3874, 0.3877 (0.3875) | 2.41 | 0.65e9 B |
    | `pcg` | small, 1 × 30 | 1.099, 1.101 (1.100) | 0.2542, 0.2518 (0.2530) | 4.35 | 0.31e9 B |
    | `insert` | bench, 1 × 30 | 0.4969, 0.4975 (0.4972) | 0.4110, 0.4120 (0.4115) | 1.21 | 0.83e9 B |
    | `match` | bench, 1 × 30 | 7.102, 7.153 (7.128) | 0.6984, 0.7103 (0.7043) | 10.12 | 10.8e9 B |
    | `reproject` | bench, 1 × 30 | 0.3612, 0.3604 (0.3608) | 0.06685, 0.06781 (0.06733) | 5.36 | 4.90e9 B |
    | `pose` | bench, 1 × 30 | 5.641, 5.632 (5.636) | 1.826, 1.805 (1.816) | 3.10 | 3.32e9 B |
    | `insert` | bench, 6 × 5 | 0.2239, 0.2250 (0.2245) | 0.3380, 0.3353 (0.3366) | 0.67 | 4.67e9 B |
    | `match` | bench, 6 × 5 | 7.036, 6.998 (7.017) | 0.6989, 0.4915, 0.4892 (0.4915) | 14.28 | 61.9e9 B |
    | `reproject` | bench, 6 × 5 | 1.560, 1.549 (1.554) | 0.2788, 0.2756 (0.2772) | 5.61 | 29.4e9 B |
    | `pose` | bench, 6 × 5 | 6.009, 5.970 (5.989) | 1.009, 1.005 (1.007) | 5.95 | 19.4e9 B |

    A third invocation was called by the spread (2.3 %) four times: `reproject` at bench on both modes (2.79 % and
    4.22 % over three), `insert`'s GPU at small (2.37 %), `match`'s GPU at 6 × 5 (42.9 %: the first invocation took
    0.699 s, the next two 0.492 and 0.489 s; why the first was slow was not looked into, and it is kept). Every
    other mode's two invocations are within 2.21 %. MLX's peak is 0 on every CPU record.
  - The stages at bench, 3 × 10 (the slowest part's profile pass; CPU / GPU seconds, the ratio; *measured*):
    `insert`: `prep_planes` 0.00846 / 0.01244 (0.68), `insert_planes_batch` 0.2084 / 0.2897 (0.72), `compress_exp`
    0.01066 / 0.01976 (0.54), `sampl_dens_correct` 0.00624 / 0.01743 (0.36). `match`: `memoize_ptcls` 0.0875 /
    0.0834 (1.05), `fill_tab` 6.884 / 0.3508 (19.6), `assign` 0.0014 / 0.0018. `reproject`: `pad_fft` 0.0583 / 0.0565
    (1.03), `expand_cmat` 0.0106 / 0.0180 (0.59), `vol_pad2ref_pfts_opt` 0.7336 / 0.0100 (73.2), `memoize_refs`
    0.00025 / 0.0533 (the CPU route memoizes inside the stage before, Phase 11). `pose`: `set_ref` 0.0548 / 0.0333
    (1.65), `align` 5.794 / 1.067 (5.43). `pcg`: `set_raw_accum` 0.00657 / 0.00605, `end_accum` 0.1297 / 0.1111
    (1.17), `solve_2` 0.1886 / 0.0441 (4.28), `solve_5` 0.4444 / 0.0918 (4.84). The GPU pass's shares (*derived* from
    these): `insert` 85 % the insertion; `match` 80 % the fill, 19 % the memoization; `reproject` 41 % `pad_fft`,
    39 % `memoize_refs`, 13 % `expand_cmat`, 7 % the gather; `pose` 97 % `align`; `pcg` 44 % `end_accum`, 54 % the
    two solves.
  - Decision 11, all measured again on the final build (bench, one part, CPU route, 1 thread and 10; two
    invocations each; `match` with one thread at `passes=3`, its pass being 170 s; *measured*, gains *derived*):

    | Workflow | 1 thread (s per pass) | 10 threads | Stage gains on 10 threads | Flags |
    | --- | --- | --- | --- | --- |
    | `insert` | 2.714, 2.714 | 0.5345, 0.5336 | insertion 5.43; the three small stages 0.98, 1.06, 1.00 | weak scaling, all four; no slow baseline (0.82 thread-ms per plane copy against 9) |
    | `match` | 170.2, 170.1 | 18.13, 18.09 | `fill_tab` 9.48; `memoize_ptcls` 3.39; `assign` 1.02 | weak scaling on the two small stages; none on the fill (11.9 thread-µs per pair, 13.8 at 3 × 10, against 15) |
    | `reproject` | 3.184, 3.181 | 0.5663, 0.5660 | `pad_fft` 5.68; `vol_pad2ref_pfts_opt` 5.57; `memoize_refs` 5.10; `expand_cmat` 8.47 | weak scaling on three; slow baseline on the sections: 1.45 of the limit with 1 thread, 2.59 with 10, 3.67 at 3 × 10, 4.90 at 1 × 30, 3.58 at 6 × 5 |
    | `pose` | 3.455, 3.460 (1,000 particles) | 4.081, 4.081 (10,000) | `align` 7.77 by rate; `set_ref` 7.99 | none; no reference cost |
    | `pcg` | 7.998, 7.968 | 1.222, 1.220 | `solve_2` 6.69; `solve_5` 6.91; `end_accum` 5.00; `set_raw_accum` 1.00 | weak scaling on the assembly's two; no reference cost |

    These agree with the one-part runs of Phases 11 to 13 within 1 %.
  - Decision 10 on the final tree: `mode=agree` passes for the five workflows (`logs/agree_*.log`, Release, 10
    threads): `insert` 0 words of 811,008 differ (bit for bit);
    `match` rows within 6.006e-07 (bound 9.589e-07); `reproject` sections within 1.379e-05 (bound 5.806e-05) over
    6,907,962 samples; `pose` refined poses within 6.709e-08 rad and 5.948e-07 pixels (bounds 1.221e-06 and
    2.110e-06, Phase 12's ruling-pending bound); `pcg` maps within 8.400e-06 (bound 3.346e-05), and its maps made
    again in the pass 44 of 44 bit for bit on both routes (*measured*, the values of Phases 11 to 13).
  - `check_rules.py` reports every rule holding and `scripts/check_tree.sh` passes, rule `humandocs` included (the
    page's links resolve) (`logs/check_rules.log`, `logs/check_tree.log`).
  - `scripts/release_gate.sh --allow-dirty`: "RELEASE GATE PASSED: dff8010-dirty (mlx-fortran 0.1.0,
    mlx-c 0.8.0), Debug and Release, on Apple M5 Ultra, 132 s" (`logs/release_gate.log`, the gate's own log
    `logs/release_gate_dff8010-dirty.log`): the working tree exported and built from scratch in both
    configurations with warnings as errors, the fast gate 13/13 in each, no test reporting a skip, 1 GPU device
    opened, the consumer and embed checks, the off-state check, no side effect on the export. Its build folder in
    the checkout (ignored by git) was removed after the log was kept.
  - The report lists every flag, every file changed and what is left open:
    `AI_notes/notes/completed/mlxf_cpu_gpu_workflows_b_report.md`, with its commit message.
- **Frozen in this phase:** nothing. No floor, tolerance or assertion was changed.
- **Decisions taken under delegation:**
  - **The two side settings were run by one call of the command each,** that is two invocations per mode, where the
    phase's text says "one invocation each". `run_workflow.sh` has no key for the number of invocations and section
    7 allows none beyond the plan's; Phase 10 read "run once" the same way. It is more data by the same protocol.
  - **`pcg` was not run again in the side settings:** by decision 2 it is one process of `nparts` × `nthr` threads,
    which is 30 in all three, so its 1 × 30 row is the same run.
  - Decision 11's one-part runs were measured again for all five workflows rather than appended from earlier
    phases as Phase 4 did: `insert`'s CPU route changed with the slabs and `match`'s memoization with R4, and one
    build then stands behind every flag of the final summary.
  - The release gate ran with `--allow-dirty`: the run commits nothing, so the gate's release mode would refuse the
    tree; it exports the working tree and builds that.
  - The summary's sentence on the missing reference cost gained "at this size": it also prints for `insert`,
    `match` and `reproject` at `size=small`, which have a reference at box 160 only. The summary was regenerated
    from the same records; only those 13 lines differ (`logs/WORKFLOW_SUMMARY_before_wording.md`).
  - The page gives `reproject`'s sections and their memoization as one row (the CPU route memoizes inside the
    sections' stage), and names the likely cause of `pose`'s dependence on the number of processes as likely, not
    measured.
  - A correction of Phase 13's entry: that `pcg` runs as one process is decision 2's and a ruled default of the
    plan, not a decision that phase took; its entry lists it among its decisions.
  - The timing took 187 minutes, beyond the phase's box of 150: 104 invocations, each waiting for the one-minute
    load to fall to 2.0 after the 30 threads of the one before (R2). Nothing was cut to fit.
- **Proposals (not applied):** in the report's last section.
- **What it means, in short:** the table is complete. With the GPU added to three processes of ten threads at box
  160, the dense table is 14 times faster, the references' preparation 5.8, the pose refinement 5.2 and the PCG
  assembly and solve 3.1; the insertion is 1.4 times faster without the GPU, since the three processes share it
  and the CPU route's slabs keep their threads busy. What the GPU leaves is host work: the volume's transform and
  the references' memoization, the reconstruction's assembly, the particles' memoization. Cutting the same 30
  threads into more processes helps the GPU on `pose` and `match` and hurts it on `insert`. Two CPU stages are
  weak baselines by the flags, the sections' gather (per sample it costs more the more threads work) and the
  assembly; the fill, the pose refinement and the solves are sound.
