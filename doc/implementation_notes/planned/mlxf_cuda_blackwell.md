# The first session on a Blackwell card: bring-up, correctness, and what a PCIe card costs (run `mlxf_cuda_blackwell`)

Status, 2026-11-29: planned, written in the M5 session for a Claude Code session on one of the Blackwell machines at
work, with Hans there (Hans, 2026-11-29: "write an independent doc for Claude running on the machines with the
Blackwells and I can head over there and do whatever experiments you like"). Ruled the same day: code is modified at
work where the work needs it and Hans commits it there ("I am happy to modify code over there ... it will be
necessary to do the work. Impractical otherwise"), which is decision 15 and rewrote decisions 6 to 8; the other
decisions stand as recommended, open to his read. The goal he set (decision 16): `scripts/run_workflow.sh` running
on the Blackwell machines, and a benchmark record from it beside the Macs'. Base: the commit that holds this
document, a descendant of `9badaae`; every premise below was checked at `9badaae`. Supersedes: Part C of
[`mlxf_cuda.md`](mlxf_cuda.md) (its Phases 20 to 26, the order of its decision 11 and the place of its decision 13's
deletion); that plan's other decisions stand and the ones this session needs are restated here, so this document can
be carried out without reading it. Depends on: the CUDA plan's Parts A and B (validated: built and linked on dell2,
**never run on a GPU**, [report](../completed/mlxf_cuda_report.md)); the workflow benchmark and its driver
(validated: yes, on the M5 and the M2, [`benchmarks/M5_Nov29_26.md`](../../../benchmarks/M5_Nov29_26.md),
[`benchmarks/M2_Nov29_26.md`](../../../benchmarks/M2_Nov29_26.md)); MLX 0.32.4's CUDA backend running on a Blackwell
card (validated: **no**, it is this session's first question).

## 0. Read this first

You are a Claude Code session on a Linux machine with an NVIDIA Blackwell card, at Hans's workplace. The session
that wrote this runs on his Mac at home (the M5 Ultra, the project's master site) and cannot reach your machine, and
you cannot reach it. Everything you learn goes home in two things: a report in this repository and an evidence
directory Hans carries. Write both for a reader who was not there.

- **Start:** Hans opens Claude Code in the clone and says "carry out
  `doc/implementation_notes/planned/mlxf_cuda_blackwell.md`". Read `CLAUDE.md`, this file,
  `doc/how2s/how2set_up_dev.md` section 8 (Linux with CUDA), the header of `scripts/cuda_session.sh`, and Part B of
  `doc/implementation_notes/completed/mlxf_cuda_report.md` (the table "Per kernel"). Nothing else is required
  reading; the skills load when you open a file under `src/`.
- **The goal** (Hans, 2026-11-29): "get to a stage where we can run `scripts/run_workflow.sh` on the Blackwell
  machines so we get a benchmark for that as well". The Macs' records are `benchmarks/M5_Nov29_26.md` and
  `benchmarks/M2_Nov29_26.md`; this machine's goes beside them. Decision 16 is the shortest path to it; everything
  else in this document comes after.
- **The work is measurement.** Nothing has run on a CUDA device yet. The valuable results are, in this order: it
  runs; it is right; what crossing the bus costs; what parts sharing one card cost; whether each fused kernel earns
  its place. Code is changed where that work needs it (decision 15), not to improve what already measures.
- **Three rules differ from an ordinary session.**
  1. You cannot build or test on a Mac, and the Macs come first. Every edit to code a Mac build reads is made so
     that a Mac runs what it ran before, and is listed for the M5 to check (decision 15).
  2. The shared record is not yours: the roadmap, the history, the index, `CLAUDE.md`, the skills, the policies and
     every other plan are written on the M5. What you would change there goes into your report as a proposal. Git
     is as `CLAUDE.md` says: you commit only when Hans asks, on the branch he names, and you never push.
  3. A CUDA result never decides a Mac design. Measure and report; do not redesign a toy, a graph form or the
     library because the card prefers another shape.
- **Hans is there.** Ask him what only he can do (section 9). Do not ask what this document decides.

## 1. Why

Every cost mlx-fortran knows was measured on unified memory, where a copy between the CPU and the GPU is nearly
free and the GPU's memory is the machine's. The six kept fused kernels have CUDA sources that compile for `sm_100a`
and `sm_120a` and have never run. The CPU/GPU workflows, the design SIMPLE's integration will follow, hand arrays
between CPU stages and GPU stages many times per pass, and their gains on the M5 (CPU over GPU at three parts of ten
threads, *measured*: match 13.38, reproject 5.86, pose 4.95, pcg 3.13, insert 0.83) were all measured where a handoff
costs nothing. On a PCIe card a handoff crosses the bus, a host read of a GPU array migrates it, and every part
process competes for the card's own memory: the match workflow's three parts hold 31.3 GB of MLX memory between them
on the M5 (*measured*), which is the whole of a 32 GB card. SIMPLE's integration is held until these experiments
have been run (Hans, 2026-11-28). The risk they are meant to find early is a design that works on a Mac and cannot
be carried to NVIDIA, while it is still cheap to change.

The questions, in the order of their value:

| | Question | Phase |
| --- | --- | --- |
| Q1 | Does the library, its suite and each CUDA kernel run on the card? | 1 |
| Q2 | Is it right: the same oracles, the same tolerances, the same answers twice? | 2 |
| Q3 | What does a byte across the bus cost, and which workflow stages pay it? | 3, 4 |
| Q4 | What do part processes sharing one card give and hold, without and with MPS? | 5 |
| Q5 | How fast are the graph forms at SIMPLE's sizes on the card? | 6 |
| Q6 | Does each fused kernel beat its graph form by 30 % on the card? | 7 |
| Q7 | What else differs on this platform that a Mac design should know now? | 8 |

## 2. Contract

- **MLX-centric.** MLX's own CUDA backend and nothing beside it. No toy or library code branches on the platform
  outside a kernel's sources and the tests' device checks. A kernel MLX refuses runs its graph form.
- **macOS unchanged in behaviour.** Code a Mac build reads may be edited where the work needs it (decision 15),
  and every such edit keeps what a Mac executes: the same values, the same calls in the same order on Metal and on
  a CPU-only MLX. You cannot check that here, so the report lists each one with the test areas that cover it, and
  it counts as accepted only when the M5 has run them.
- **No test loosened.** A tolerance calibrated on an Apple GPU that fails on CUDA is re-measured by decision 6 and
  entered as a CUDA value beside the Metal one, which keeps its digits. Never one looser value for both.
- **Full precision.** `MLX_ENABLE_TF32=0` in every test and every timed run (Phase 8's one labelled comparison
  aside).
- **Synthetic data only.** The toys' seeded fixtures and the two geometry files of the appendix. No SIMPLE code, no
  SIMPLE data, no production data.
- **The machine is not yours.** Nothing with `sudo`; the driver is never touched; the toolkit is never edited by
  you; everything is built under the clone or a directory Hans names.
- **Times never pass or fail,** the 30 % rule of Phase 7 aside, and its verdicts are recorded, not carried out
  (decision 8).
- **Say what ran.** Every number in the report names its command, its log and its repeats. A step that did not run
  is listed as not run, with the reason.

## 3. Decisions

1. (2026-11-29) **One document for the session, with its own phases 0 to 9.** They replace the CUDA plan's Phases 20
   to 26. The workflows are added (they were delivered after that plan), the correctness questions come before
   every timing, and the kernel verdicts come last.
2. **The order is the priority,** after decision 16's path to the benchmark. Phases 0 to 4 are the first visit's
   must. Phases 5 to 8 follow on the same visit when time allows, else on the next, in order. Phase 9 closes every
   visit, whatever was reached. Phases 0 to 2 need Hans within reach; from Phase 3 on the session can run
   unattended.
3. **The toolkit is chosen in Phase 0 by this rule,** fixed now (the CUDA plan's decision 2, ruled 2026-11-27):
   (a) a toolkit already installed that MLX 0.32.4 accepts (CUDA 12.8, 12.9 or 13.0; it refuses 13.1) and that the
   driver supports is used, with the cuDNN 9 of its major version; (b) else CUDA 13.0 when the driver is 580 or
   newer, installed in user space; (c) else CUDA 12.9 when the driver is 575 to 579; (d) a driver below 575 is a
   stop. CUDA 12.x needs `g++-14` or older as nvcc's host compiler and, with glibc 2.41 or newer, a one-line edit of
   its `crt/math_functions.h` that only the toolkit's owner makes (`build_mlx_deps.sh --cuda` prints it and stops).
4. **One card, pinned.** `CUDA_VISIBLE_DEVICES` names it for the whole session and `CUDA_DEVICE_ORDER=PCI_BUS_ID`
   is set (the scripts set it). Bring-up may run on a card others use. Timed phases (3 to 8) need the card free of
   other compute processes: `nvidia-smi --query-compute-apps` is recorded before each step, and a card in use is a
   stop for the timing, not for the session.
5. **The CPU setting.** P is the machine's physical cores (`lscpu`, cores times sockets, not hyperthreads). The
   workflows' reference setting is `nparts=3 nthr=P/3` (rounded down), the setting of the Macs' records at their own
   P. Series of parts use 1, 2, 3, 4 and 6 parts with `nthr = P / nparts`.
6. **Tolerances on CUDA** (the CUDA plan's decision 12). A tolerance that fails on the CUDA device is re-measured
   the way the test policy calibrates (`doc/policies/test_environment_policy.md`): on seed 1 on the CUDA device with
   the margin rule the tolerance's own comment states, frozen, then seeds 2 and 3 judged against the frozen value.
   It is entered in `src/test/framework/mlxf_test_defs.f90` as a constant of its own beside the Metal one
   (`<NAME>_CUDA`, with the comment the Metal one has: seed 1's value, the rule, the evidence), and the Metal
   constant is not touched. The tests have no way yet to read one value on Metal and another on CUDA: add one
   function to `mlxf_test_utils` that returns the CUDA value on a CUDA session and the Metal value everywhere else,
   and use it at each assertion that needs it, so that the choice is written once. A CUDA value more than 10 times
   the Metal one is not frozen: it is a finding (the two backends disagree by more than rounding) and goes to Hans
   with the numbers (*chosen*: the factor of the standing float32-floor delegation).
7. **A failure is classified before anything is changed.** Every failure of Phases 1 and 2 gets one class, in
   Progress, with its log:
   - (a) *expected:* the one `unit_fast` assertion of Apple question 40 (MLX names a CUDA kernel with a negative
     integer template argument with a `-`); left failing, counted apart.
   - (b) *rounding:* an Apple-calibrated tolerance; decision 6.
   - (c) *ours:* a defect in a CUDA source string, in a CUDA branch of a script or of CMake, or in code both
     backends run that only the card shows; the minimal fix, with the Metal text beside a CUDA source unchanged, and
     for code both backends run the reason a Mac is unaffected written in Progress.
   - (d) *MLX's:* a reproducer in C against mlx-c alone, saved in the evidence directory, and a drafted question
     for the MLX team in the report (the M5 enters it into `doc/collaboration/apple_questions.md`); the test stays
     as it is and is counted apart.
   - (e) *a Metal assumption in a test:* gated on Metal with a named skip line, as the fourth test session does
     elsewhere (`metal_check_runs` in `mlxf_test_utils`).
   - (f) *none of these:* a stop (section 7).
8. **Twins are judged here; a deletion is Hans's word.** The CUDA plan's decision 13 stands as the rule (a CUDA
   source that does not reach 1.30 against its graph form on the card at the best part count is deleted; a Metal
   kernel's keep is never reopened by a CUDA loss). The session records each verdict with its numbers and puts the
   losers to Hans; on his yes it deletes the CUDA source there (the Metal source and the graph form untouched, the
   fallback test still passing), else the deletion waits for the M5.
9. **Every command a phase runs is a step of `scripts/cuda_session.sh`.** The script already runs the machine's
   facts, both builds, the bring-up and the CUDA plan's E1 to E6. What Phases 2, 4, 5, 7 and 8 need beyond it is
   added to it as steps in its own form (`run_step`, a SKIP line where a step cannot run, a row of `steps.tsv`), so
   that the next visit and the next machine repeat this session from one command. The card is the only place its
   GPU branches can be tested; test each added step there before relying on it.
10. **Comparisons with the Macs.** The workflows are compared with the two records under `benchmarks/` (another
    commit, another machine: say so beside every ratio). Everything else is recorded with its exact command in
    `commands.txt` of the evidence directory, and the M5 session repeats those commands at this commit afterwards.
    Do not compare with numbers quoted from plans or reports.
11. **MPS in user space only.** `nvidia-cuda-mps-control -d` with the pipe and log directories under the evidence
    directory, as the script does; stopped when its series ends. If it does not start, a SKIP line; Hans is not
    asked for a system service.
12. **One evidence directory per visit:** `build/cuda_blackwell/<date>/` (`build/` is not tracked), a subdirectory
    per phase, `commands.txt`, and `patches/phase_<n>.diff` (`git diff` after every phase that edited a file, so the
    M5 can apply a change even when Hans carries no commit). The script's own output goes inside it
    (`--out build/cuda_blackwell/<date>/session`). Packed at the end without the build trees.
13. **Stops are ruled by Hans on the spot.** He is there. A stop is put to him with the evidence and a
    recommendation, his answer is written into Progress with its date, and the session goes on.
14. **Time boxes** are per phase (section 8). A phase past twice its box is reported to Hans with what is left and
    a recommendation (go on, skip to the next phase, or close the visit); it is not a stop.

15. (2026-11-29, Hans: "I am happy to modify code over there") **Code is modified at work where the work needs
    it, and Hans commits it there.** That covers the tolerances (decision 6), fixes of class (c) and (e), the session
    script, and what else a phase cannot finish without. It does not cover a change of design: a graph form, a toy's
    algorithm, a public name and a timing gate change only on Hans's word, given there for that change. Three things
    keep the two sites together, since neither can test the other's backend:
    - **A branch of its own.** The work is committed on a branch Hans names (the default `cuda-blackwell`), never on
      `main`, and merged on the M5.
    - **The list for the Mac.** Every edit to a file a Mac build compiles is in the report's section "To check on a
      Mac": the file, what changed, why a Mac runs what it ran, and the `unit_<area>` that covers it. The CPU device
      of the CUDA build runs the whole suite here, which checks the logic that is not the backend's.
    - **The files in flight.** A run on the M5 is editing `src/test/toys/recon/mlxf_toy_reconstructor_pcg*.f90`,
      `src/test/bench/mlxf_bench_workflow*.f90`, `scripts/run_workflow.sh` and `scripts/workflow_summary.py`. Edit
      those only when a phase cannot go on otherwise, as small as it can be, and name each in the report: they will
      be merged by hand.

16. (2026-11-29, Hans: "get to a stage where we can run `scripts/run_workflow.sh` on the Blackwell machines so we
    get a benchmark for that as well") **The workflow benchmark is the session's first deliverable,** and the path to
    it is: Phase 0; Phase 1 as far as the five workflows need (a failure in an area no workflow uses is classified and
    left for after the benchmark); Phase 2's item 2, the agreement of each workflow's CPU and GPU routes at
    `size=small`, which is the benchmark's precondition (a GPU route that disagrees is not timed); Phase 4's items
    1 and 2. The record is the driver's `BENCH/WORKFLOW_SUMMARY.md` of the reference setting (decision 5), copied
    unchanged to `benchmarks/<label>_<MonDD_YY>.md`, the form of the Macs' records, where the label names the card
    (Hans chooses it; the default is the model `nvidia-smi` prints, without spaces). The machine's facts go into
    Progress beside it. Then the remaining items of Phases 1, 2 and 4 and the later phases, in order. The driver has
    never run on Linux: its Linux branches (`nproc`, GNU `time -v` at `/usr/bin/time`, the card's memory in
    `run_parts.sh`) are first exercised here, and a defect in them is fixed here (decision 15; both scripts are
    among the files in flight, so the fix is small and named).

Defaults taken without a question: the run's name; the evidence directory; the report's name
(`completed/mlxf_cuda_blackwell_report.md`); the parts' counts 1, 2, 3, 4, 6; two invocations of every timing, a
third when the two differ by more than the workflow driver's allowed spread.

## 4. Not in this session

- The connected CPU/hybrid chain of [the hybrid batch](mlxf_hybrid_workflow_batch.md): it is not built yet. Its run
  on the card is the next visit's first item.
- NVIDIA hosts with Grace CPUs, multi-GPU work, NCCL, CUDA 13.1, other GPU generations.
- Any change to a graph form, a toy's algorithm, a public name or a timing gate, unless Hans rules it there
  (decision 15).
- SIMPLE: its code, its data, its integration. No plan for the integration is drafted.
- Tuning MLX; patching MLX or mlx-c.
- The shared record (section 0, rule 2).

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement | the machine's facts recorded; decision 3's choice made; no stop of section 7 |
| 1 | bring-up, fixes | `cuda_session.sh --gate` passes, or every failure classified by decision 7 |
| 2 | measurement, tolerances | every accuracy suite and every workflow's agreement run on the card; decision 6 |
| 3 | measurement | the transfer table |
| 4 | measurement | the workflows' record on the card |
| 5 | measurement | the series tables; the best part count |
| 6 | measurement | the rate table |
| 7 | measurement, verdicts | a verdict per kept kernel by the 30 % rule |
| 8 | measurement | reported only |
| 9 | record | the report, the evidence directory packed, every changed file in the table |

After every phase that edited a file: `scripts/check_tree.sh` passes, both builds have zero warnings
(`MLXF_WERROR=ON`, which the session script sets), and `scripts/restyle_fortran.py` and
`scripts/format_use_blocks.py` have been run on every Fortran file touched.

## 6. Acceptance

0. **The goal:** `scripts/run_workflow.sh all` runs to its end on the card in the reference setting, every
   workflow's routes having agreed first, and its summary is in `benchmarks/` under the machine's label. A workflow
   that could not be timed (a route that disagrees, a split the card cannot hold at any part count) is named in the
   record's place in Progress with its reason; the others are still recorded.
1. **Phase 1:** the fast gate passes on the CUDA session in Debug and Release, the four named-only sub-suites and
   the CUDA source check pass, the failures of classes (a) and (d) aside, each named with its log. Every skip
   line is listed. Nothing was loosened.
2. **Phase 2:** each accuracy suite and each workflow's `mode=agree` passes on the card, or its failure is
   classified; each re-measured tolerance is recorded with seed 1's value, the margin rule, the frozen value and
   seeds 2 and 3 (*measured*, frozen before the seeds that judge it).
3. **Phases 3 to 6:** tabulated with both invocations and their spread. *Reported, not gated.*
4. **Phase 7:** a kernel is **kept** when its fused form's rate is at least 1.30 times its graph form's at the best
   part count of Phase 5 (*rule*, the roadmap's decision 15; the ratio at one process is reported beside it), else
   **to delete**; a kernel whose two invocations of either form differ by more than the ratio's distance from 1.30
   is **undecided** and gets a third invocation of each before the verdict.
5. **The report** opens with "Findings for the M5": what on this platform contradicts an assumption a Mac design
   makes today, each with its number. If there is none, it says so.

## 7. Rules and stops

- No file outside the table; a row is added to the table (in this document, with the reason) before an edit the
  table does not cover.
- Fix as you go what stops a phase; everything else found is recorded and left.
- Never rerun until it passes: a failing step is diagnosed. Never reseed to pass.
- Run commands likely to exceed two minutes in the background and read their logs.
- **Stops** (decision 13): a driver below 575; no acceptable toolkit and none installable in user space; MLX's
  configure cannot reach the network; the CUDA MLX does not build after one diagnosis; a failure of class (f); a fix
  that needs a change of design (decision 15) or that cannot keep what a Mac executes; a tolerance that would have
  to move on Metal, or a CUDA value past decision 6's factor; the card in use by others when a timed phase starts; a
  result that differs between two runs of the same seeded accuracy suite by more than its tolerance.
- **Gates no ruling may waive:** zero warnings on every build; the static gate; no test loosened; no Metal
  tolerance moved; no push by the session.

## 8. Phases

Set once, for every phase: `export CUDA_VISIBLE_DEVICES=<the card>`, `export MLX_ENABLE_TF32=0`,
`export CUDA_HOME=<the toolkit>` (MLX reads it at run time to compile kernels), the toolkit's `lib64` on
`LD_LIBRARY_PATH` unless it is in a default loader path, and `EV=build/cuda_blackwell/<date>`.

### Phase 0, the machine (box: 60 min)

Record into `$EV/phase0/`: `nvidia-smi -q` and `-L`, the driver, the card's model, memory and compute processes; the
installed toolkits and cuDNN; glibc; `gfortran`, `gcc`, `g++-14` if present, CMake; the CPU, P of decision 5, the
host's memory and load; BLAS, LAPACK and LAPACKE's headers (MLX needs them on Linux); FFTW in single precision with
its threads library (`pkg-config fftw3f`, or `FFTW_ROOT`; without it the workflows' CPU passes and `mode=agree` are
refused); GNU `time` at `/usr/bin/time` (the parts' driver times each process with it); whether `~/src/mlx` and
`~/src/mlx-c` exist as clones or the tags' archives are in hand (`MLX_SRC`,
`MLXC_SRC`); whether the machine reaches GitHub. Choose the toolkit by decision 3 and write the choice and its
reason. Write the two files of the appendix into `$EV/cases/`. Record `git rev-parse HEAD` and `git status --short`.

Exit: the facts and the choice in Progress; each stop of section 7 checked and absent, or put to Hans.

### Phase 1, bring-up (box: 240 min)

1. `CUDA_HOME=... CUDNN_ROOT=... scripts/build_mlx_deps.sh --cuda` (the card's own architecture; about ten minutes
   on 16 cores, *measured* on dell2). `export MLXC_ROOT=$PWD/.deps/install-cuda`.
2. `MLX_SRC=<MLX's source or its tag's archive> scripts/cuda_session.sh --gate --out $EV/gate1`: the facts, Release
   and Debug from scratch with warnings as errors, the fast gate in both on the CUDA session, the named-only
   sub-suites, the CUDA sources compiled with NVRTC.
3. Classify every failure by decision 7 and act on its class. After a fix, the gate again into `$EV/gate<n>`.
4. Read the gate's transcripts for each kept kernel's line: on a CUDA session with a card every fused form must run
   its kernel, not its fallback. A refusal line ("... kernel is refused") outside the five tests that force one is
   a failure of class (c) or (d).
5. Fix the header comment of `scripts/build_mlx_deps.sh`: at run time a CUDA program needs NVRTC's builtins from the
   toolkit's `lib64` beside the driver (found by Part A, left for this phase).

Exit: acceptance 1, with a table in Progress: build, entry, groups, assertions, failed, skips (the script's
`E1/counts.tsv`), and the list of failures by class.

### Phase 2, correctness and precision (box: 150 min)

Nothing is timed here. Item 2 is the benchmark's precondition and runs first; the other items may follow Phase 4's
benchmark (decision 16).

1. The accuracy suites on the card, each **twice**, their digest lines compared between the two runs:
   `test=bench_polar_table suite=accuracy cases=$EV/cases/polar_case.txt device=gpu`;
   `test=bench_projector suite=accuracy device=gpu`; `test=bench_cartft suite=accuracy`;
   `test=bench_reconstructor suite=accuracy seed=1|2|3 device=gpu` and `suite=repeat device=gpu`;
   `test=bench_recon_pcg suite=accuracy n=160 device=gpu`. Check each command against its file's header under
   `src/test/bench/` first: a key a suite does not read stops the program.
2. Each workflow's agreement of its CPU route and its GPU route:
   `test=bench_workflow suite=<insert|match|reproject|pose|pcg> mode=agree size=small nthr=<P>`.
3. Per kept kernel, the largest deviation of the fused form from its graph form on the card, as a fraction of the
   Metal tolerance that judges it (`POLARFT_TAIL_ROW_TOL`, `POLAR_NEIGH_PAIR_ROW_TOL`, `PROJ_FIXTURE_ERR`, the
   cartft tolerances, `REC_INS_TOLERANCES`, all in `mlxf_test_defs.f90`). NVRTC contracts `a*b + c` into a fused
   multiply-add by default and MLX passes no option against it; this table is where that shows.
4. The reconstructor's pull against the host route: bit identical or not, and the count of differing voxels. On
   Metal it is bit identical and the hybrid design leans on that. A difference here is a finding for the M5, not a
   stop and not something to fix.
5. The launch limits: CUDA caps a grid's y and z at 65,535, which bounds the gather's directions per tile and the
   pre-pass's plane copies per batch. Show with one seeded case each that a launch above the cap returns a status
   and its toy falls back or refuses with a message, and never stops the program.
6. Tolerances by decision 6.

Exit: acceptance 2; the tables of items 3 and 4; item 5's two lines.

### Phase 3, the cost of crossing the bus (box: 60 min)

`test=bench_user_costs suite=costs device=all`, twice, and `device=cpu`, twice (the script's E2). From its cases
derive and tabulate, for the card and for the host's CPU device: the seconds per call of a small array's copy in and
copy out (the fixed cost), the seconds per byte of the 64 MiB array's copy in and copy out (the slope), the cost of a
host view of an array the GPU wrote, an element read, and evaluation per step against batched. State for each
whether the host pointer of a GPU array is usable at all on CUDA and what its first touch costs.

Exit: the table, with both invocations; one sentence per row on what it means for a handoff.

### Phase 4, the workflows on the card (box: 150 min)

1. A dry run first, since the driver is new to Linux: `scripts/run_workflow.sh all nparts=2 nthr=2 size=small
   out=$EV/workflows_small` with `MLXF_TEST_EXEC` naming the Release executable. Read one part's record and the
   summary: every stage has a time, the CPU pass's MLX peak is 0, the resident size and the card's memory are not
   0 or missing. Then the benchmark: `scripts/run_workflow.sh all nparts=3 nthr=<P/3> size=bench
   out=$EV/workflows`. It interleaves CPU and GPU invocations and writes `BENCH/WORKFLOW_SUMMARY.md`; `pcg` runs as
   one process with all the threads. Copy the summary to `benchmarks/<label>_<MonDD_YY>.md` (decision 16).
2. If the memory guard refuses a split (the match workflow's three parts held 31.3 GB of MLX memory on the M5,
   *measured*), run that workflow at the largest part count the card holds and say so; the refusal and the card's
   size are the result.
3. One table per workflow, a row per stage: this machine's CPU seconds, its GPU seconds, the M5's and the M2's GPU
   seconds from `benchmarks/`, and a flag where the card's stage is slower than this machine's own CPU stage or
   slower than the M5's GPU stage. Those flagged stages are the candidates for the bus's cost; for each, name the
   arrays the stage moves between host and card and their bytes (read the workflow's code under
   `src/test/bench/mlxf_bench_workflow_<name>.f90`), and, once Phase 3 has run, multiply by its slope. Report
   prediction and measurement side by side. Do not move a stage or change a route.
4. The card's memory: its peak during each workflow, the parts' share, against the card's total.

Exit: acceptance 0 (the record in `benchmarks/`); the tables; for every flagged stage a predicted and a measured
cost.

### Phase 5, parts sharing the card (box: 150 min)

The script's E3 (the polar table and the shift maps at 1, 2, 3, 4 and 6 parts, without and with MPS, with
`--cases` and `--grid` naming the appendix's files), and the same series for the `match` and `pose` workflows in
`mode=gpu` through `run_workflow.sh` (added to the script by decision 9). Per series: the summed rate against the
part count, the card's memory per part, the split the guard refused first, and MPS's gain or loss at each count.

Exit: the series tables; **the best part count** (the largest summed median rate of the polar table without MPS,
as the script computes it), which Phase 7 uses; whether MPS started.

### Phase 6, the graph forms at SIMPLE's sizes (box: 120 min)

The script's E4: the polar table and its maps on the card and on the host's CPU device, the projector, the PCG
reconstructor at n = 160 and 256 on both. Two invocations each.

Exit: the rate table, card against this host's CPU device.

### Phase 7, the fused kernels (box: 150 min)

For each kept kernel, its fused form against its graph form on the card, two invocations each, at one process and
at Phase 5's best part count (through `scripts/run_parts.sh` where the benchmark has a part mode). The script's E6
has the first two rows; add the other three (decision 9):

| Kernel | Fused form | Graph form |
| --- | --- | --- |
| K1 tail (`draw_posterior_rvec`, `_rows`) | `bench_polar_table suite=time tail=metal` | `tail=graph` |
| K2 gather (`fproject_polar_batch_opt_kernel`) | `bench_projector suite=time form=fused` | `form=graph` |
| K3 pair list (`polar_pair_products`) | `bench_polar_table suite=neigh lists=pairs` | `lists=route` |
| K5 pose evaluation (`cartft_pose_normal_terms_kernel`) | `bench_cartft suite=time form=fused` | `form=graph` |
| K6 pull and pre-pass (`rec_insert_pull`, `rec_stencil_prepass`) | `bench_reconstructor suite=driver form=pull` | `form=graph` |

The value `metal` of `tail=` names the fused tail on every backend. A benchmark refuses rather than time a fallback
under the fused form's name; a refusal here is Phase 1's item 4 again.

Exit: a row per kernel: the two rates, the ratio at one process and at the best part count, the verdict of
acceptance 4. Nothing deleted.

### Phase 8, what else differs (box: 90 min; reported only)

In this order, each only if the time is there:

1. **TF32.** The `match` and `pcg` workflows in `mode=gpu` with `MLX_ENABLE_TF32=1` beside `=0`: the seconds, and
   the largest change of the workflow's output. Labelled as an experiment in every table; never a default.
2. **The other card.** If the three machines hold different Blackwell models (`sm_100a` and `sm_120a`), Phase 0's
   facts and `cuda_session.sh --gate` on one of each.
3. **The first call.** The seconds of each kept kernel's first launch (NVRTC compiles it) against a warm one, and
   whether MLX caches the compiled kernel between processes: with six part processes this is paid six times.
4. Anything you met that a Mac design should know. Say what you saw and stop there.

Exit: what ran, tabulated; what did not, listed.

### Phase 9, the record (box: 90 min; closes every visit)

1. Progress in this document: an entry per phase reached (date, machine, base, files changed, each exit item and
   how it was met, log paths, decisions taken, "what it means, in short").
2. `doc/implementation_notes/completed/mlxf_cuda_blackwell_report.md`, in this order: **findings for the M5**
   (acceptance 5); what was learned, with evidence; what changed, phase by phase; decisions taken and Hans's
   rulings; **to check on a Mac** (decision 15's list); deviations from this document and every file changed
   outside the table; the numbers with their spreads; proposals for the shared record (the roadmap's rows, the setup
   guide's section 8, the binding policy's sections on transfers, questions for the MLX team); what was not reached;
   left open for Hans; a commit message without an attribution line that names every new file.
3. `$EV/commands.txt` complete; `$EV/patches/` complete; the directory packed as `$EV.tar.gz` without build trees.
4. Every file changed since the base (`git diff --stat <base>` and `git status --short`) is in the file table.

Exit: the report exists and opens with its findings; the tarball's path is in Progress.

### File table

| File | What | Phases |
| --- | --- | --- |
| `scripts/cuda_session.sh` | the steps of decision 9 | 1, 2, 4, 5, 7, 8 |
| `scripts/build_mlx_deps.sh` | the `--cuda` branch; the header comment (Phase 1, item 5) | 1 |
| `scripts/check_cuda_sources.sh` | if needed | 1 |
| `scripts/run_parts.sh`, `scripts/run_workflow.sh`, `scripts/workflow_summary.py` | the branch a CUDA host takes, if a defect shows there | 4, 5 |
| `CMakeLists.txt`, `cmake/`, `test/CMakeLists.txt` | the CUDA build's branch, if needed | 1 |
| `src/core/fast/mlxf_fast.f90`, `src/core/runtime/mlxf_device.f90` | a defect the card shows (decision 7 (c)) | 1 |
| `src/core/fast/mlxf_fast_tester.f90` and the other `*_tester.f90` files | a CUDA source string; a Metal-only check gated with a named skip (decision 7 (e)); decision 6's function at an assertion | 1, 2 |
| `src/test/toys/`, `src/test/bench/` | a defect the card shows in a kept kernel's CUDA source or in the code around it (decision 7 (c)); a twin deleted on Hans's yes (decision 8); the files in flight by decision 15 only | 1, 2, 7 |
| `src/test/framework/mlxf_test_utils.f90` | decision 6's function; the session's classification, if needed | 1, 2 |
| `src/test/framework/mlxf_test_defs.f90` | CUDA tolerances as constants of their own beside the Metal ones (decision 6) | 2 |
| any other file under `src/`, `test/`, `scripts/` or `cmake/` | what a phase cannot finish without (decision 15): a row here first, with the reason | 1 to 8 |
| `benchmarks/<label>_<MonDD_YY>.md` | new: the workflows' record on the card (decision 16) | 4 |
| `doc/code_base_map.md` | regenerated if a `!@descr:` line changed | 1, 2 |
| `doc/implementation_notes/planned/mlxf_cuda_blackwell.md` | this document: Progress; a file-table row (section 7) | 0 to 9 |
| `doc/implementation_notes/completed/mlxf_cuda_blackwell_report.md` | new: the report | 9 |

## 9. For Hans

Before leaving:

- Commit this document and push, so that the clone at work holds it.

At the machine, before the session starts:

- Claude Code installed, signed in, and allowed there by the workplace.
- A clone of `mlx-fortran` at the commit that holds this document; clones of `ml-explore/mlx` and
  `ml-explore/mlx-c` under `~/src`, or the archives of the tags `v0.32.4` and `v0.8.0`.
- A driver of 575 or newer; a toolkit by decision 3 and its cuDNN 9, or room to install both in user space; with
  CUDA 12.x and glibc 2.41 or newer, the one-line edit of the toolkit's header, which is yours to make.
- `gfortran`, CMake, BLAS, LAPACK and LAPACKE's headers, FFTW in single precision with its threads library, and
  GNU `time` at `/usr/bin/time`.
- A card nobody else computes on while Phases 3 to 8 run.

Bringing it home: the evidence tarball, and the commits on the branch of decision 15, pushed by you. The M5 session
merges the branch, runs the report's "To check on a Mac", and repeats the commands of `commands.txt` on the Mac.

## Appendix: the two geometry files

They hold sizes, not data: the cases and the shift-map grids of the polar benchmarks, as measured on the M5. Write
each into `$EV/cases/` exactly as below.

`polar_case.txt`:

```
# The M5 Ultra's polar cases, from SIMPLE 0a8b0903eee151700305399e8e3ff53c2c21caae's block_prod rows
# (run mlxf_m1_m5 Phase 1, scratch/keep/phase1_runs/bp_<case>_t30_r1_a*/polar_matching_bench.tsv)

[case 1000_1]
nspace = 1000
nstates = 1
nrefs = 1000
nptcls = 2000
pftsz = 182
kfrom = 2
kto = 62

[case 1000_4]
nspace = 1000
nstates = 4
nrefs = 4000
nptcls = 2000
pftsz = 182
kfrom = 2
kto = 62

[case 2500_1]
nspace = 2500
nstates = 1
nrefs = 2500
nptcls = 2000
pftsz = 182
kfrom = 2
kto = 62

[case 2500_4]
nspace = 2500
nstates = 4
nrefs = 10000
nptcls = 2000
pftsz = 182
kfrom = 2
kto = 62
```

`shiftmap_grid.txt`:

```
# The M5 Ultra's shift-map grids, from SIMPLE 0a8b0903eee151700305399e8e3ff53c2c21caae's suite=shiftmap rows at nthr=30
# (run mlxf_m1_m5 Phase 1, scratch/keep/phase1_runs/sm_t30_r{1,2}_a*/polar_shiftmap_bench.tsv);
# maps_per_s_t24 is the parser's historical key: it holds the two 30-thread rates (runs 1, 2)

[map window]
pftsz = 182
nrots = 364
kfrom = 2
kscreen = 31
nrho = 4
nalpha = 14
norder = 16
nrefs = 10000
nptcls = 2000
ncand = 16
rho_max_px =     4.3548
prior_w =  0.00000E+00
simple_commit = 0a8b0903eee151700305399e8e3ff53c2c21caae
fftw_plans = measure
maps_per_s_t24 =  1.08994E+05,  1.08259E+05

[map screen]
pftsz = 182
nrots = 364
kfrom = 2
kscreen = 31
nrho = 11
nalpha = 35
norder = 32
nrefs = 10000
nptcls = 2000
ncand = 16
rho_max_px =    14.5161
prior_w =  2.11151E-02
simple_commit = 0a8b0903eee151700305399e8e3ff53c2c21caae
fftw_plans = measure
maps_per_s_t24 =  2.05392E+04,  2.05274E+04
```

## Progress

(one entry per phase, written by the session at work)
