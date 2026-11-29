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
4, in its final form; the report `mlxf_cpu_gpu_workflows_b_report.md` with a commit message. It is Part B's one
report: the review report the run's instructions ask for is this file, not a second one.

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
  `scripts/check_rules.py` (rule `fftw`); `doc/code_base_map.md` (regenerated); this plan. New:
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
  summed median rate per invocation, stages of one name); `doc/code_base_map.md`; this plan. No toy class changed.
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
  `insert match`); `doc/policies/toy_example_policy.md` (section 8, point 4: both host routes, the polar one under
  `l_fft` and the gridding one, are timed; the gridding sentence was Phase 2's to change and is fixed here);
  `doc/code_base_map.md`; this plan. Nothing under `src/core`, `src/defs` or `build/gen`.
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
  `doc/algorithms/13_cpu_and_gpu.md` and its section in `doc/algorithms/README.md`; `README.md` (the section "Compare
  the CPU and the GPU on your machine"); `doc/policies/test_environment_policy.md` (the paragraph of
  `bench_workflow` and `run_workflow.sh`); new `doc/implementation_notes/completed/mlxf_cpu_gpu_workflows_a_report.md`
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
progress), `README.md`, `doc/algorithms/13_cpu_and_gpu.md`, `doc/policies/test_environment_policy.md` (user controls
measurement conditions), this plan and `doc/history/2026-11.md` (override and validation).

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
