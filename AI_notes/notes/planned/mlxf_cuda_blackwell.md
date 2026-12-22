# The first session on a Blackwell card: bring-up, correctness, and what a PCIe card costs (run `mlxf_cuda_blackwell`)

Status, 2026-12-22. **Three visits complete.** Start with the [third report](../completed/mlxf_cuda_blackwell_report_3.md)
and the rulings at the end of this note. The visit instructions and results below describe MLX 0.32.4.
For the current CUDA checks, see [the upgrade](mlxf_mlx_0325_upgrade.md) and the
[test policy](../../policies/test_environment_policy.md). Exception 40 closed on MLX 0.32.5.
The earlier reprojection comparison missed its strict bound on one sample.
Application measurements and visit steps for the prototypes ended at `443c8c0`.
Use `scripts/cuda_session.sh --gate` for library qualification. The old step lists below are historical.

Original brief, 2026-11-29: planned, written in the M5 session for a Claude Code session on one of the Blackwell machines at
work, with Hans there (Hans, 2026-11-29: "write an independent doc for Claude running on the machines with the
Blackwells and I can head over there and do whatever experiments you like"). Ruled the same day: code is modified at
work where the work needs it and Hans commits it there ("I am happy to modify code over there ... it will be
necessary to do the work. Impractical otherwise"), which is decision 15 and rewrote decisions 6 to 8; the other
decisions stand as recommended, open to his read. The goal he set (decision 16): `scripts/run_workflow.sh` running
on the Blackwell machines, and a benchmark record from it beside the Macs'. Base: the commit that holds this
document, a descendant of `9badaae`; every premise below was checked at `9badaae`. Supersedes: Part C of
[`mlxf_cuda.md`](../completed/mlxf_cuda.md) (its Phases 20 to 26, the order of its decision 11 and the place of its decision 13's
deletion); that plan's other decisions stand and the ones this session needs are restated here, so this document can
be carried out without reading it. Depends on: the CUDA plan's Parts A and B (validated: built and linked on dell2,
**never run on a GPU**, [report](../completed/mlxf_cuda_report.md)); the workflow benchmark and its driver
(validated: yes, on the M5 and the M2, [`benchmarks/M5_Nov29_26.md`](../../../benchmarks/M5_Nov29_26.md),
[`benchmarks/M2_Nov29_26.md`](../../../benchmarks/M2_Nov29_26.md)); MLX 0.32.4's CUDA backend running on a Blackwell
card (validated: **no**, it is this session's first question).

First visit, 2026-11-29: Phases 0 and 1, Phase 2's item 2, Phase 4's items 1 and 2 and one row of Phase 7, on an RTX
PRO 5000 Blackwell with CUDA 13.0 ([report](../completed/mlxf_cuda_blackwell_report.md); the record is
[`benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md`](../../../benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md));
merged on the M5 as `e52746a` and checked on the Mac. MLX's CUDA backend on a Blackwell card is now validated: the
library, its suite and the six kernels run there, with three assertions failing. What is open, and the order of the
next visit, is section 10.

Second visit, 2026-12-03 and 04 ([report](../completed/mlxf_cuda_blackwell_report_2.md)), committed on `main`. Third
visit prepared 2026-12-06 (section 11) and run 2026-12-07 at `2f474dc`, with the M2's gates beside it
([report](../completed/mlxf_cuda_blackwell_report_3.md)): the rows bit for bit on CUDA, 2 parts of `joint_rows` and 3
of `map_rows` on the 48 GB card, the fetched build on Linux; one sub-suite skipped on CUDA by a Metal-only gate,
changed and run on the card after the visit. On NVIDIA, memory per part decides the throughput (Hans).

## 0. Read this first

You are a Claude Code session on a Linux machine with an NVIDIA Blackwell card, at Hans's workplace. The session
that wrote this runs on his Mac at home (the M5 Ultra, the project's master site) and cannot reach your machine, and
you cannot reach it. Everything you learn goes home in two things: a report in this repository and an evidence
directory Hans carries. Write both for a reader who was not there.

- **Start:** Hans opens Claude Code in the clone and says "carry out
  `AI_notes/notes/planned/mlxf_cuda_blackwell.md`". Read `CLAUDE.md`, this file,
  `docs/guides/set_up_dev.md` section 8 (Linux with CUDA), the header of `scripts/cuda_session.sh`, and Part B of
  `AI_notes/notes/completed/mlxf_cuda_report.md` (the table "Per kernel"). Nothing else is required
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
   the way the test policy calibrates (`AI_notes/policies/test_environment_policy.md`): on seed 1 on the CUDA device with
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
     for the MLX team in the report (the M5 enters it into `AI_notes/notes/planned/apple_questions.md`); the test stays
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

- The connected CPU/hybrid chain of [the hybrid batch](../completed/mlxf_hybrid_workflow_batch.md): it is not built yet. Its run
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
`~/src/mlx-c` exist as clones or the tags' archives are in hand (the build script's `mlx=` and
`mlxc=`); whether the machine reaches GitHub. Choose the toolkit by decision 3 and write the choice and its
reason. Write the two files of the appendix into `$EV/cases/`. Record `git rev-parse HEAD` and `git status --short`.

Exit: the facts and the choice in Progress; each stop of section 7 checked and absent, or put to Hans.

### Phase 1, bring-up (box: 240 min)

1. `CUDA_HOME=... scripts/build_mlx_deps.sh --cuda cudnn=...` (the card's own architecture; about ten minutes
   on 16 cores, *measured* on dell2; `CUDA_HOME` is NVIDIA's variable, `cudnn=` the script's argument). `export MLXC_ROOT=$PWD/.deps/install-cuda`.
2. `scripts/cuda_session.sh --gate --out $EV/gate1 mlx=<MLX's source or its tag's archive>`: the facts, Release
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
   out=$EV/workflows_small exec=<the Release executable>`. Read one part's record and the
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
2. `AI_notes/notes/completed/mlxf_cuda_blackwell_report.md`, in this order: **findings for the M5**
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
| `scripts/cuda_session_tables.py`, `scripts/cuda_session_estimates.tsv` | added 2026-12-05: the session's tables at its end and its steps' estimates (decision 29) | 9 |
| `CMakeLists.txt`, `cmake/`, `test/CMakeLists.txt` | the CUDA build's branch, if needed | 1 |
| `src/core/fast/mlxf_fast.f90`, `src/core/runtime/mlxf_device.f90` | a defect the card shows (decision 7 (c)) | 1 |
| `src/core/fast/mlxf_fast_tester.f90` and the other `*_tester.f90` files | a CUDA source string; a Metal-only check gated with a named skip (decision 7 (e)); decision 6's function at an assertion | 1, 2 |
| `src/test/toys/`, `src/test/bench/` | a defect the card shows in a kept kernel's CUDA source or in the code around it (decision 7 (c)); a twin deleted on Hans's yes (decision 8); the files in flight by decision 15 only | 1, 2, 7 |
| `src/test/framework/mlxf_test_utils.f90` | decision 6's function; the session's classification, if needed | 1, 2 |
| `src/test/framework/mlxf_test_defs.f90` | CUDA tolerances as constants of their own beside the Metal ones (decision 6) | 2 |
| any other file under `src/`, `test/`, `scripts/` or `cmake/` | what a phase cannot finish without (decision 15): a row here first, with the reason | 1 to 8 |
| `src/test/toys/projector/mlxf_toy_projector_tester.f90` | added 2026-11-29: the Release build stops under `MLXF_WERROR` on a `-Wuninitialized` false positive of GNU Fortran 15.2 in `test_chain_rows` (a reallocating assignment to an unallocated component); the component is allocated explicitly with the same values | 1 |
| `src/core/runtime/mlxf_error.f90` | added 2026-11-29: the hard stop made by one thread (a named OpenMP critical section in `mlxf_fail`), decision 7 (c), ruled by Hans; library code a Mac build compiles | 1 |
| `src/core/runtime/mlxf_error.f90`, `src/core/runtime/mlxf_error_tester.f90` | added 2026-12-03: the CUDA runtime's out-of-memory message ("<call> failed: out of memory") given the class memory, and a test of it that runs only on a CUDA build with a card (decision 27 (d), class (c)); library code a Mac build compiles | 2 |
| `README.md` | added 2026-11-29: its sentence on the workflow driver's third invocation, which Hans's ruling removed from `scripts/run_workflow.sh` | 4 |
| `benchmarks/<label>_<MonDD_YY>.md` | new: the workflows' record on the card (decision 16) | 4 |
| `AI_notes/specification/code_base_map.md` | regenerated if a `!@descr:` line changed | 1, 2 |
| `AI_notes/notes/planned/mlxf_cuda_blackwell.md` | this document: Progress; a file-table row (section 7) | 0 to 9 |
| `AI_notes/notes/completed/mlxf_cuda_blackwell_report.md` | new: the report | 9 |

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

## 10. The second visit

Written 2026-11-29 in the M5 session, after the first visit's branch was merged (`e52746a`) and checked on the Mac
(Debug and Release from scratch with `MLXF_WERROR`, the static gate, the fast gate's 13 entries, and the report's
list "To check on a Mac": all pass). The first visit reached Phases 0 and 1, Phase 2's item 2, Phase 4's items 1 and
2 and one row of Phase 7 ([report](../completed/mlxf_cuda_blackwell_report.md)); its Progress entries stand. Base of
the second visit: the commit that holds this section, a descendant of `e52746a`. Start phrase: "carry out the second
visit of `AI_notes/notes/planned/mlxf_cuda_blackwell.md`". Everything above holds except where a decision
below amends it. Decisions 17 and 20 restate what Hans ruled at the first visit, and decisions 22 and 23 what he
ruled on 2026-11-29 (decision 15 reserves a change of the driver's interface and of a gate); the others stand as
recommended, open to his read.

17. **The CPU setting on a host with hyperthreads** (decision 5 as ruled at the first visit): 8 threads a part, the
    logical cores counted. On `fwl-c143206` the reference settings are `nparts=6 nthr=8` and `nparts=12 nthr=8`, and
    `pcg` runs as one process of 8 threads. Phase 5's series is 1, 2, 3, 4, 6 and 12 parts at 8 threads a part.
    `scripts/cuda_session.sh` takes its thread count from `nproc`: it gets an option for the threads a part before
    its timed steps are used.

18. **The evidence directory is outside the clone** (decision 12 amended):
    `$HOME/mlxf_evidence/cuda_blackwell/<date>/`, named to the script with `--out`. `compile_debug.sh` and
    `compile_clean.sh` start with `rm -rf build`, which held the first visit's evidence.

19. **Which commands become steps of the script** (decision 9 as practised): a command that a later visit or the M5
    will repeat (the workflows' agreement, the workflows, the insertion's split, a phase's series) becomes a step of
    `scripts/cuda_session.sh`; a command run once to diagnose is in `commands.txt` and that is enough.

20. **No automatic third invocation** (ruled at the first visit, merged). A mode whose two invocations differ beyond
    2.3 % is marked by the summary; the session repeats a setting into the same directory when a marked spread would
    change a conclusion, and says so.

21. **The order.** First the two open items of the first visit, then the phases not reached, in the plan's order:

   - (a) *The fused pose evaluation under the correlation objective* (the report's section 10, item 1;
     `unit_kernels`, `cartft_pose_opt`, the noisy fixture, seed 1: rotation 14.8 times and shift 4.4 times Metal's
     frozen values, one particle at 8 passes where the graph form takes 6). **The likely cause, and a fix prepared
     on the M5 and never run on a GPU.** This kernel's Metal source opens with `#pragma clang fp contract(off)`, so
     that it rounds a multiply and an add separately as the graph does
     (`src/test/toys/cartft/mlxf_toy_cartft_workspace_fused.f90`, `HEAD`); it is the only kernel source in the tree
     that has it. The M2 repair of 2026-11-28 ([`mlxf_ci_m2_repairs.md`](../completed/mlxf_ci_m2_repairs.md)) met
     this same case on Metal, the noisy correlation fixture at seed 1, isolated contraction as its cause and added
     the pragma; it left the CUDA body unchanged and claimed nothing for CUDA. NVRTC contracts by default
     (`--fmad=true`, NVIDIA's NVRTC guide) and MLX 0.32.4 passes no option against it
     (`mlx/backend/cuda/jit_module.cpp`). The CUDA source of the base now writes every multiply that feeds an add or
     a subtract as `__fmul_rn`, which NVIDIA documents as never merged into a multiply-add. Checked on dell2 without
     a GPU (NVRTC of CUDA 12.9 with MLX's options, `sm_100a` and `sm_120a`): `scripts/check_cuda_sources.sh`
     compiles all 18 records as expected, and in the PTX of the kernel's two records the fused multiply-adds fall
     from 498 (Euclidean) and 540 (correlation) to 26, all 26 inside CUDA's own `cosf` and `sinf` (0 with the two
     calls taken out). On the Mac the change is a string a Metal run never compiles. **At the visit:** the fast gate
     first; if `cartft_pose_opt`'s two assertions pass, the item closes with Phase 2's item 3 for this kernel (on
     the three seeds and both objectives, the fused form against its graph form on the card and each against the
     host solve, as fractions of the Metal tolerance, with the passes per particle), and the kernel's cost is Phase
     7's row. If they still fail, the same table decides: the graph form on the card as far from the host as the
     fused one is the backend's rounding (class (b)) and goes to Hans, the value being past decision 6's factor of
     ten; the fused form alone off is a stop put to Hans.

   - (b) *`reproject`'s one sample* (2.975e-05 against the gate 2.903e-05 at `size=small`; ruled "diagnose after"):
     a temporary diagnostic that prints the direction, the ring and the sample of the largest error on each route,
     and the same case with the graph gather in place of the fused one. A defect of the fused gather's CUDA source
     is class (c) and is fixed; the two gathers agreeing with each other is rounding at a size the projector's
     fixture does not cover, and the CUDA value for that size is measured by decision 6; the diagnostic is removed
     either way.

   - (c) Phase 2's items 1, 3 (the other five kernels), 5 and 6; Phase 3; Phase 4's items 3 and 4; Phases 5 to 8 as
     written, with decision 17's series in Phase 5 and the best part count taken from it for Phase 7.

22. **The driver's three defects of the first visit** (the report's section 8). Ruled by Hans 2026-11-29 ("Yes,
    both", for this decision and the next), written on the M5 the same day and run there on the small size; no part
    of it has run on a CUDA host. (i) Each mode has its own series table, `series/<workflow>_<size>_<mode>.tsv`, and
    before its first split its own seed at one part. The guard of `scripts/run_parts.sh` is unchanged: it predicts
    from the table it is given, so a CPU pass is predicted from CPU rows (a share of 0 on the card, never refused
    for it) and a GPU split from a GPU pass, the first one included. `mode=both` therefore opens with two seeds
    where it had one, on the Macs too. (ii) `scripts/run_workflow.sh` takes `one_nthr=`, the thread count of a
    workflow that one process runs; without it the process has all the threads of the setting, which is what the
    Macs' records were taken with. The first visit's `pcg` at 1 x 8 is `one_nthr=8`. (iii) A record's line is
    `logical cores`, what OpenMP counts. `scripts/hybrid_phase0/step4_parts.sh` follows the series per mode. To check
    at the second visit: no CPU pass is refused for the card; a GPU split the card cannot hold (`match` or `pose`
    at 12 parts) is refused before it starts, with the card's message, and one it can hold runs.

23. **The gate on CUDA** (ruled with decision 22, written and run on the M5 the same way). The test library holds
    the failures a CUDA session expects: `CUDA_EXPECTED` of `src/test/framework/mlxf_test_defs.f90`, one line an
    assertion with its suite, its message and the question for the MLX team that owns the defect. On a CUDA build
    (`mlx_cuda_is_available()`) a listed assertion that fails is printed (`EXPECTED ON CUDA: ...`), listed apart in
    the summary and not counted as failed; a listed assertion that passes there is a failure, so its line is
    deleted when MLX is fixed. On Metal and on a CPU-only MLX nothing changes. `scripts/run_fast_gate.sh` names the
    expected failures after its run. Rule `xfail` of `scripts/check_rules.py` holds the list to shrinking: every
    line is in the rule's own ledger, names an open numbered question of `AI_notes/notes/planned/apple_questions.md`
    and a message a tester has. One line today: "a negative integer parameter compiles" of `unit_fast`, Apple
    question 40. Only a defect of MLX with its question enters, never a rounding miss of ours: the two assertions
    of `cartft_pose_opt` are not listed, so the gate on the card is green, and the compile scripts install, only
    when decision 21 (a)'s fix holds. Tested on the Mac: which assertion a list owns (`unit_core suite=test_utils`),
    and the recorder's two CUDA paths by planting a CUDA session in a scratch copy. To check at the second visit:
    `unit_fast` passes with the one expected failure printed, and a compile script installs once `unit_kernels`
    passes.

24. **The branch and the record.** The work is committed by Hans on a new branch from the base, `cuda-blackwell-2`
    by default. The benchmark record is taken again, at `passes=9` and under a new date, only if a fix of this visit
    changes a route the record timed. The visit's report is a file of its own,
    `completed/mlxf_cuda_blackwell_report_2.md`, with the same sections as the first.

25. **Nobody names mlx-c or sets a variable: clone, compile, run workflows** (Hans, 2026-11-29, at the card's
    host: "We shouldn't have to worry about mlx-c. It should be dealt with by the cmake environment", "clone,
    compile, run workflows. That's the idea", with SIMPLE's and XEMA's own OpenBLAS as the template). What
    happened: `./compile_clean.sh` found no mlx-c beside `.deps/install-cuda`; with `MLXC_ROOT` it built, and seven
    entries of the gate failed for the shell's settings, none for the code. The first visit's `env.sh` had set
    them and went with `build/`:
    - "Can not find locations of CUDA headers" (`unit_ops`, `unit_fast`, `unit_linalg`, `unit_random`, on the
      card): MLX's NVRTC reads the toolkit's headers from `CUDA_HOME`, unset. The three failed shape assertions of
      `mlx_gather_mm` are this too (a checked evaluation that failed).
    - "failed to map segment from shared object" under `/tmp/mlx/0.32.4/cpu` (`unit_compile`, `unit_array`,
      `unit_kernels`, on the CPU device): MLX loads the CPU kernels of compiled graphs from its cache under
      `TMPDIR`, and that host's `/tmp` does not map shared objects. The first visit's gates ran through
      `cuda_session.sh`, which sets `TMPDIR`, and its workflows load no CPU kernel.
    - not reached, and next in line: NVRTC opens `libnvrtc-builtins` by name, which `libmlx.so`'s run path does
      not serve; the first visit had the toolkit's `lib64` on `LD_LIBRARY_PATH`.

    Done in the M5 session, for a checkout that holds its MLX (this host's):
    (a) `cmake/Dependencies.cmake` searches `MLXC_ROOT`, `.deps/install`, `.deps/install-cuda` where the loader
    finds NVIDIA's driver, the default prefixes, and `.deps/install-cpu` last;
    (b) on a CUDA MLX it reads the toolkit from `libmlx.so`'s run path, links `libnvrtc-builtins` into every
    executable that links `mlxf` as a needed library (also in `mlxf.pc`), and links the toolkit's `include/` at
    `<prefix>/../nvidia/cu13/include` (`cuda_runtime` for CUDA 12), where MLX 0.32.4 looks before `CUDA_HOME`
    (`mlx/backend/cuda/jit_module.cpp`, `include_path_args`);
    (c) off macOS CTest runs every entry with `TMPDIR=<checkout>/.deps/tmp`;
    (d) `scripts/run_workflow.sh` and `scripts/cuda_session.sh` take a Python of 3.7 or newer by themselves
    (`scripts/mlxf_python.sh`), and `cuda_session.sh` takes `.deps/install-cuda` when `MLXC_ROOT` is not set;
    (e) `scripts/build_mlx_deps.sh` adds `/usr/include/openblas` to `CMAKE_INCLUDE_PATH` where OpenBLAS's
    `lapacke.h` is there and not in `/usr/include`.
    Run on dell2 (no GPU): the search with and without a driver, the configure and a build against a CUDA MLX
    of 12.9 through the stub (toolkit, header link, the builtins needed by `mlxf_test_exec`), Debug and Release
    with the gate against the CPU-only prefix, and NVRTC 12.9 opening its builtins when the program needs them
    and not otherwise. **Nothing of it has run on a card.**
    To check at the second visit, in a shell with none of `MLXC_ROOT`, `CUDA_HOME`, `CUDA_PATH`, `LD_LIBRARY_PATH`
    (for the toolkit) and `TMPDIR` set: `./compile_clean.sh` configures against `.deps/install-cuda`, names the
    toolkit and the link it made, and its gate shows none of the three messages; then
    `scripts/run_workflow.sh all nparts=6 nthr=8 one_nthr=8 size=bench out=...` runs its GPU passes.
    (f), a clone that holds no MLX, is decision 26.

26. **A clone that holds no MLX builds it: the configure fetches the pinned pair and builds it into `.deps`**
    (Hans, 2026-11-29: "Yes, build it"; SIMPLE's and XEMA's OpenBLAS is the template: a pinned version with its
    SHA-256, fetched at the configure into `.deps/downloads`, built at the first build outside `build/`, quiet with
    a log, one option to turn it off). The parts stand as recommended, open to the review:
    - **When.** Only after the whole search of decision 25 (a) found nothing, and only when `MLXC_ROOT` is not
      set (a named place that holds nothing is an error of the name, answered as before). `-DMLXF_BUILD_MLX=OFF`
      gives the earlier message and builds nothing.
    - **At the configure, not in the build.** mlx-c's CMake package and its headers are read while configuring
      (the generated layer follows the headers found), where OpenBLAS is only linked. The configure runs
      `scripts/build_mlx_deps.sh`, the one recipe; no second one in CMake.
    - **Sources.** GitHub's archives of the two tags, MLX v0.32.4 and mlx-c v0.8.0
      (`https://github.com/ml-explore/<repo>/archive/refs/tags/<tag>.tar.gz`), into `<checkout>/.deps/downloads`,
      kept for a rebuild. Their SHA-256 are pinned in `CMakeLists.txt` beside the versions; taken on 2026-11-29,
      and checked three ways: the trees equal `git archive` of the tags in the clones on the M5, the commits in
      the archives' headers are the pinned ones (`36969c09`, `a26f2d58`), and Homebrew's formulae of the same
      versions carry the same two sums. An archive that does not match is refused, never built; one placed by
      hand under the same name is taken when it matches (a host that cannot download). MLX's own configure
      fetches its dependencies, so the build needs the network either way.
    - **The backend is the machine's.** macOS: Metal into `.deps/install`, only where Xcode's Metal compiler is
      present, checked before anything is fetched; without it the configure stops and names `brew install mlx-c`
      and the toolchain's download. It never runs Homebrew and never builds a CPU-only MLX on a Mac by itself.
      Linux where the loader finds NVIDIA's driver: `--cuda` into `.deps/install-cuda`, the toolkit from
      `CUDA_HOME`, `CUDA_PATH`, the `nvcc` on `PATH` or `/usr/local/cuda`, cuDNN from the
      `LD_LIBRARY_PATH` entry that holds `libcudnn.so.9`, or the system (so a site's modules are enough); and
      last, for both, the site's own tree (added 2026-11-30, after a fresh clone at the card's host stopped with
      no toolkit: its shell has the site's GCC on `PATH` and no CUDA module): where a tool of the shell sits at
      `<root>/<tool>/<version>/(bin|lib|lib64)`, the newest `<root>/cuda/<version>` of 12.8, 12.9 or 13.0 and
      the newest cuDNN 9 of `<root>/cudnn/<version>`, one named for that CUDA before one without a name, each
      printed when taken; and before the tree, the site's modules `cuda/<version>` and `cudnn/<version>` under
      `MODULEPATH`, read and asked but never left loaded (added the same day, after the host's shell turned out
      to take its compiler from Red Hat's `gcc-toolset-15`, so that nothing on `PATH` led into the site's tree).
      No toolkit stops the configure with what was looked at, never a silent CPU-only MLX on a host
      with a card
      (`-DMLXF_BUILD_MLX=CPU` asks for one). Linux without a driver: CPU-only into `.deps/install-cpu`, said in
      a status line.
    - **Quiet, with a log.** One status line (what is built, where, the log), the log under `.deps/`, its last
      lines in the error when the build fails. A second configure finds the prefix through the search and builds
      nothing.
    - **The script** takes the archives on macOS too, and by hand it takes `.deps/downloads` when there is no
      clone at `~/src/mlx`.
    The script's settings were environment variables then, older than the rule that settings are arguments; they
    are arguments since (`mlx=`, `mlxc=`, `mlx_ref=`, `mlxc_ref=`, `prefix=`, `work=`, `cudnn=`, `host_cxx=`; the
    history of 2026-11-30), the configure passes the archives, the tags and the prefix that way, and the script
    reads only the variables of others (`CUDA_HOME`, `CUDA_PATH`, `LD_LIBRARY_PATH`, CMake's).
    Run on dell2 (no GPU): a copy of the tree without `.deps` builds the CPU-only pair by itself in a bare
    `./compile_clean.sh` (the CI's three options), passes the gate 13 of 13 and installs; `./compile_debug.sh`
    after it finds the prefix and builds nothing, 13 of 13; the refusals each stop with their message (the option
    off, `MLXC_ROOT` naming an empty place, no network, a wrong sum, a driver without a toolkit, a toolkit without
    cuDNN); with a driver planted, the `nvcc` on `PATH` and cuDNN's directory on `LD_LIBRARY_PATH`, the CUDA build
    reaches the choice of architectures, where a host without a card stops. On the Mac only the refusal without
    the Metal compiler and the unchanged Homebrew route. **The automatic CUDA build has not run on a card, nor any
    automatic build on a Mac.**
    To check at a visit, in a fresh clone with the site's CUDA and cuDNN modules loaded and nothing else set:
    `./compile_clean.sh` names the CUDA build and its log, builds into `.deps/install-cuda` (about ten minutes),
    and goes on to the gate; if it stops at cuDNN, the module does not put its library directory on
    `LD_LIBRARY_PATH`, and `scripts/build_mlx_deps.sh --cuda cudnn=<its root>` builds the pair once by hand (from
    the archives the configure fetched), after which `./compile_clean.sh` finds `.deps/install-cuda`.

27. **What four later batches left for a card** (added 2026-12-02 in the M5 session, on Hans's "Yes, add them").
    The items are the reports' own lists; their order here is the controller's and open to his read. They hold for
    a base that is `871e045` or its descendant. **None of them has run on a card.** They come after decision 21's
    (a) and (b) and before its (c): correctness before any timing, as everywhere in this plan.

   - (a) *The version check, before anything else.* Since `871e045` the library stops at its first call in a
     process whose MLX is not the one it was built against (status 86, "built against MLX ..., running on MLX
     ...; rebuild mlx-fortran against the MLX in use"), and the two version texts are compared exactly. An MLX
     built by `scripts/build_mlx_deps.sh` from the pinned archive reports the header's triple on the Mac (the
     CPU-only build); whether a CUDA build does is not known. If every entry of the gate stops with that message,
     the two texts are the finding and it is put to Hans before anything else runs: the comparison is not
     loosened at the visit.

   - (b) *The fused pose kernel's CUDA source, as the toys' catch-up left it* (amends decision 21 (a)). The
     catch-up changed this source again with the Metal one (the ninth entry row, the model's first pass, the
     residual correlation, `__fmul_rn` wherever a product feeds an addition), read it line by line against the
     Metal source, and **did not compile it**: no free machine had the toolkit. So before the gate on the card,
     `scripts/check_cuda_sources.sh <build> mlx=<MLX tree>` compiles every CUDA source of the tree as MLX does; a
     source that does not compile is class (c) and is fixed. Then decision 21 (a) as written, whose factors
     against Metal (14.8 and 4.4) are of the kernel before the catch-up, and the catch-up report's list
     ([report](../completed/mlxf_toy_catchup_report.md), "The state of the CUDA source"):
     `mlxf_test_exec test=unit_kernels suite=cartft_calc device=gpu`, with `suite=cartft_pose_opt` and
     `suite=cartft_calc_n64`; the `CARTFT_*` errors measured on the card as the constants' comment asks and by
     decision 6; `bench_cartft suite=time form=fused` against `form=graph`, which is Phase 7's row.

   - (c) *The two kernels of the polar continuous solve* (the shift evaluation and the view's cut, kept on Metal
     at 3.0 to 4.2 and 2.7 to 3.3 times their graph forms' pass). Their CUDA sources are written and held by rule
     `kcontract`; they have never run. One command takes their evidence after `./compile_clean.sh`:
     `scripts/polar_kernel_session.sh` (its head says everything; on Linux it defaults to 6 parts of 8 threads,
     writes under `$HOME/mlxf_evidence/` and packs the result to carry home). `stages=facts,gate` first: the
     fast gate's transcript and the sub-suites `polarft_cont_device`, `polarft_cont_fused`,
     `pftc_shsrch_grad_device` and `pftc_shsrch_grad_fused`, a failure classed as decision 21 classes one. Then
     the other stages: the bench, the verdict of the 30 % rule for both kernels, the workflows' table (`shift`,
     `joint`, `view`) and the tiles' sweep. The session is estimated at about 3.5 hours on the M5; on a card it
     has no estimate. The tile constants are frozen from the M5's sweep: what the sweep finds on the card goes to the
     report, and no constant changes at the visit without Hans's word.

   - (d) *The user aids on CUDA* ([report](../completed/mlxf_user_aids_report.md), "NVIDIA"): the class of CUDA's
     out-of-memory errors (only "[malloc] Unable to allocate" is recognized, the runtime's own messages stay in
     the class `%mlx`); the broken-kernel tests (`test_failed_read` of the test library and the fast tester's
     class `%mlx`), whose message on CUDA is NVRTC's and must still name `no_such_buffer`; the sub-suite `print`
     (uint64 through int64 on CUDA); the build counter's tests; the examples of the consumer programs; and the
     loop of that plan's decision 16, whose limit is Metal's and will differ on a card.

   - (e) *The safeguards on CUDA* ([report](../completed/mlxf_safeguards_report.md), "NVIDIA"): the golden files
     (`unit_io suite=golden` and `suite=golden_functions`: whether a CUDA MLX writes the six array files to the
     same bytes and reads the function files a CPU build wrote); `mlx_clamp_indices` on the card
     (`unit_ops suite=ops_index`, the compiled take); rows D22, S8 and S9 of the consumer programs; and
     `test_merge_gradient`. A byte that differs is recorded with its file and offset and put to Hans: no golden
     file is written again at the visit.

   - (f) *Both gates at this base:* the fast gate (decision 23's count of expected failures unchanged, one line)
     and `scripts/release_gate.sh`, which both reports ask of a CUDA machine.

   - (g) *What of the timing waits for the hybrid batch's Part B* (run `mlxf_hybrid_b`, done on the M5 on
     2026-12-03; a visit whose base holds its commit has nothing of this item left). Part B makes the timed CPU passes of `pcg`, `reproject` and `pose` in
     `scripts/run_workflow.sh` plan their cube transforms by measurement and writes the plan into every record.
     On a base without Part B those CPU passes run under estimated plans: the record's GPU seconds stand, and its
     CPU seconds and CPU-over-GPU ratios of these three workflows are taken again once on a base that holds Part
     B. Nothing else waits: `match`, `insert`, the polar continuous workflows, the cost of a byte across the bus,
     the parts sharing one card and every comparison of two GPU forms do not meet the planner. The connected
     hybrid chain is decision 28.

28. **The connected chain on the card, and the two ceilings read there** (added 2026-12-03 in the M5 session;
    Hans: "I am not sure we should be optimizing based on the old M2. What about the Blackwell? That is more
    important than the M2", then "Yes, amend"; [the hybrid plan](../completed/mlxf_hybrid_workflow_batch.md)'s decision 38
    puts this host in the M2's place for its bars). Section 4 called the chain's run on the card "the next
    visit's first item"; Part B built the chain and it is on `main`. **It has never run on a card.**
    - *When.* After decision 27's items (a) to (f), which are its correctness (the version check, the fused pose
      kernel's CUDA source, both gates), and before decision 21's (c): it is the first of the visit's timings,
      because the M5 session waits for its tables to say what the hybrid batch's Part C builds. The order is the
      controller's and open to Hans's read.
    - *The command,* in a checkout whose `HEAD` holds this decision and has no uncommitted change to a tracked
      file (the kit builds its final executable from an export of `HEAD` and refuses otherwise: run it before the
      visit's first edit, or after Hans has committed on `cuda-blackwell-2`):
      `scripts/hybrid_phase3/run_half.sh out=$HOME/mlxf_evidence/cuda_blackwell/<date>/hybrid_phase3 nthr=8
      nparts=6`. That is decision 17's setting: the parts' phase as six parts of eight threads, the chain as one
      process of 48 and of 8 (`one=8`, the allocation the M5's table shares). The standalone `pcg` bracket runs at
      one process of 48 here, not decision 17's 8: it is read as a bracket (base against final, estimate against
      measure), not as a reference setting.
    - *What it does first.* It builds two Release executables from exports, the base `871e045` and `HEAD`, against
      the checkout's `.deps/install-cuda`, then runs `unit_kernels suite=hybrid_cycle` and `bench_workflow
      suite=hybrid mode=agree size=small` before anything is timed. These are the chain's first checks on CUDA: a
      failure is classified as this plan classifies one (a float32 floor, a kernel form, a defect), goes into the
      report's findings for the M5, and ends the item; no tolerance moves at the visit.
    - *The forms.* The chain takes the forms the standalone workflows take: the fused gather and the fused pose
      evaluation where their sources build, the graph forms otherwise, the matching's dense table with its tail
      kernel. Every record names them in its `route` lines; the report quotes those lines, since a pass in a graph
      form and one in a fused form are not the same measurement.
    - *The card's memory.* On the M5 a part of the hybrid parts' phase at `bench` held 25 GB, of it MLX's cache
      17.5 GB. `scripts/run_parts.sh` refuses a split the card cannot hold and records it `not_run` with its
      reason. Where six parts are refused, the parts' phase is run again at the largest of 4, 3, 2 and 1 parts
      the guard lets through (`scripts/hybrid_phase3/step_parts.sh` with that `nparts=`), and the report says
      which; no size is made smaller.
    - *What comes back.* `PHASE3_TABLES.txt` from `out`, whole, beside the visit's report. The report gives from
      it: the connected pass on the CPU route and with the card at one process of 48 and of 8, at 2 and 5 PCG
      iterations; the hybrid pass's stages ranked; the two ceilings `tables.sh` prints (the PCG's assembly and
      the reference preparation); the parts' phase; the three standalone workflows under estimated and measured
      plans. Nothing is ruled at the visit: the hybrid plan's decision 38 reads the ceilings in the M5 session.
    - *Time box.* The M5 took 87 minutes for the matrix and six more for the profile; four hours here (*guessed*).
      At the box the step in flight ends, `tables.sh` is run on what there is, and the report names the steps not
      run.
    - *Not tested.* The kit's Linux lines (the machine and the card's state, `sha256sum`, the CUDA prefix) were
      written on the M5 and their commands tried on a Linux host without a card; `nvidia-smi`'s lines have not
      run anywhere. A line of the kit that fails on the host is repaired there in the kit, and the repair is in
      the report's list "To check on a Mac".

29. **Two tiers: a card check in minutes, characterization only for an open question** (added 2026-12-05 after the
    second visit; Hans: "this run was far too long. We cannot have a dev cycle that depends on tests that take so
    long to run", then "yes, go ahead"). The second visit's long run took 12 h 6 min and the polar kernels' session
    12 h 16 min. Of the long run, 7.3 h went to the polar table and its maps on MLX's CPU device (a number nobody
    acts on: the card 124 to 178 times faster), 2.7 h to two workflow records where one setting answers (the hybrid
    chain's CPU route at 1 x 8 alone 16 min a pass, four times), 47 min to a dry run the record repeats. Of the
    polar session, about 6 h to the verdict at four invocations and two settings and about 5 h to a sweep of eight
    tiles on a loaded host. So, in `scripts/cuda_session.sh`:
    - **The gate** (about a minute): every change, as before.
    - **The card check** (`tier=check`, the default; 12.5 min on this card, measured 2026-12-05): the fast gate of
      the Release tree, every workflow's agreement at small, the accuracy suites once, E7's fused-against-graph
      lines, and the kernel twins with the polar tail at one cell (B=250 R=250: it watches the kernel and is not
      acceptance 4's verdict, which reads the grid); a second invocation only of a pair whose ratio lies within
      15 % of 1.30. Run after a change that touches a CUDA path, and first at a visit. `reproject`'s agreement
      fails here by its one sample, recorded apart (the third visit's Progress, Hans's rulings).
    - **Characterization** (`tier=full`; about 2.6 hours planned on this card with `record=6`): only when a
      question it answers is open, named in the visit's plan with its estimate; unattended, on a quiet host. What
      bought little is off by default: the CPU device (`cpu_device=yes`), the dry run (`dry=yes`); `cpu=no` times
      the record's GPU passes alone for a change that leaves the CPU routes as they were, and `record=` names one
      setting. `scripts/polar_kernel_session.sh` takes its cuts as arguments: `tiles=` three tiles around the frozen
      one, `passes=3` for the verdict; its one-process verdict cannot be left out yet (a proposal for that script).
    - **Every session prints its plan first**: each step with its estimate (`scripts/cuda_session_estimates.tsv`,
      this host's wall seconds from the second visit; `estimates=` names another, any `steps.tsv` serves) and the
      total; `--plan` prints it alone; `budget=<minutes>` skips a step that would end past the budget (never a
      build or a gate). At the end `TABLES.md` holds the tables a report needs (`scripts/cuda_session_tables.py`: the
      bus's costs, the series, the kernel twins with their verdicts, the record's stages against the newest M5 and
      M2 records).
    A step of more than two hours in a visit's plan needs Hans's word before the visit.

Exit of the second visit: the two open items each classified and ruled; acceptance 2 for the items reached; Phase
5's series and Phase 7's verdicts at the best part count, or the report says which were not reached; each item of
decision 27 run with its result, or named as not reached; decision 28's tables brought back, or the step it
stopped at; the report, opening with its findings for the M5 and holding its list "To check on a Mac".

File table, added for the second visit: `scripts/cuda_session.sh` (the threads a part, decision 19's steps);
`scripts/run_parts.sh` and `scripts/run_workflow.sh` (what decision 22's checks on the card ask for);
`src/test/framework/mlxf_test_defs.f90` and `scripts/check_rules.py` (a line of `CUDA_EXPECTED` deleted with its
ledger entry when MLX is fixed; a line added only with a new numbered question and Hans's word);
`src/test/toys/cartft/` and
`src/test/toys/projector/` (the CUDA sources and diagnostics of decision 21 (a) and (b), as the existing row for
`src/test/toys/` allows); `scripts/hybrid_phase3/` and `scripts/hybrid_phase0/timed.sh` (a line of the kit that
fails on the host, decision 28); `benchmarks/<label>_<MonDD_YY>.md` (decision 24);
`AI_notes/notes/completed/mlxf_cuda_blackwell_report_2.md` (new).

## 11. The third visit

Written 2026-12-06 in the M5 session (Hans, asked whether now is the time to run the M2 and Blackwell experiments
again before SIMPLE's integration goes deep: "Yes, prepare it"). Base: the commit that holds this section, a
descendant of `9e01126`. Start phrase: "carry out the third visit of
`AI_notes/notes/planned/mlxf_cuda_blackwell.md`". Everything above holds except where a decision below
amends it; the decisions stand as recommended, open to Hans's read. The second visit's report
([`report_2`](../completed/mlxf_cuda_blackwell_report_2.md)) is required reading beside section 0's list: its
section 1 (findings) and section 10 (left open).

**Why now.** The second visit measured `20c2cf1` and checked `db9466a`. Since then `main` gained, none of it run on a
card: the toy fill as SIMPLE runs it and its shift searches (`0d10396`, `d6bfb81`), toy F0 in SIMPLE's form
(`59b5f0b`), the joint search's two device forms (`b449d00`: the screen as rows of shifted particles,
`refine=map_rows`; the window's searches as patches of shifted references, `refine=joint_rows`), and the library
fetched and built by a parent's build (`b449d00`, `9e01126`). The first class SIMPLE integrates is the polar
calculator's dense fill and shift screen (rank 4), which is what the rows changed, and its part count per card is a
design input the Mac cannot give: on the M5 a `match` process under the rows peaks at 12.4 GB of MLX memory and
23 GB of footprint, and this card holds 48 GB. The SIMPLE plan's Phase 1 is designed and measured on the Mac and does
not wait for this visit; its choice of parts per card does.

30. **One command a machine, and the order** (correctness before timing, as everywhere in this plan). On the card's
    host `scripts/work_visit.sh` runs (a) to (d) in this order, each logged, the environment cleared of
    `MLXC_ROOT`, `CUDA_HOME` and `CUDA_PATH`, and stops after a failed build or gate; on the M2 the same command
    runs (e). It writes under `$HOME/mlxf_evidence/<cuda_blackwell|m2_gates>/<date>_<time>/` and packs one archive
    to carry home; `plan=yes` prints the steps and runs nothing. The geometry files are the tree's (the appendix),
    so no step names a file. Each item's estimate; about two hours in all (*guessed* where no step of this card has
    run):
    - (a) the build, in a shell with nothing set (decision 25's check again: rank 2t made the dependency
      directory a setting, `MLXF_DEPS_ROOT`, which the build must not need): `./compile_clean.sh` finds
      `.deps/install-cuda` and goes on to its gate; about 15 minutes (*guessed*);
    - (b) the card check at the new base (decision 31), 12.5 minutes (*measured*, 2026-12-05);
    - (c) the fetched build on Linux (decision 32), about 15 minutes (*guessed*);
    - (d) the joint search's forms (decision 33), about an hour (*guessed*: the M5 took about 17 minutes for the
      sweep and two to five a bracket);
    - (e) the M2's gates, on the M2 at work, beside the card (decision 34).
    No step reaches decision 29's two hours; the characterization (`tier=full`) is not run (section "Not in the
    third visit").

31. **The card check first** (decision 29's tier): `scripts/cuda_session.sh --out <evidence>/check` on the Release
    tree of (a). New in it since the second visit: `unit_kernels`'s part `table` now holds the rows' tests
    (`polar_shiftmap`, `eul_prob_tab`, `pftc_shsrch_grad_device`, which replay the device forms against the host's
    maps and scans). Expected: the gate 15 of 15 with the one expected failure (Apple question 40); `reproject`'s
    agreement failing by its one sample, recorded apart (status `apart`; Hans, 2026-12-07). Any other failure is
    classed by decision 7. A bit-identity assertion that fails where the M5 holds bits (the second visit met two,
    MLX's CUDA reduction choosing by the output's size) is class (e) proposed, goes to the findings and does not
    stop the visit; an accuracy assertion off by more than decision 6's factor of ten is a stop put to Hans.

32. **The fetched build on Linux with a CUDA MLX** (ranks 2t and 2v; "not run: anything on Linux"; the second
    visit's item 7, the installed package not finding the checkout's mlx-c without `MLXC_ROOT`, which rank 2t's
    package changes answer). The step `fetched` of `scripts/cuda_session.sh` runs `scripts/check_fetched.sh --keep`
    with `deps=` left to its default (the checkout's `.deps`, which holds `install-cuda`). Expected: both ways (a
    pinned release, a source that moves) pass without a warning. The check's program runs on the CPU device by its
    design; what this host adds is a CUDA MLX in the package and RHEL's toolchain. Record `ldd` of the parent's
    program in the kept scratch directory: which `libgfortran` and `libgomp` it loads (on this host a
    `gcc-toolset` build runs on the system's GCC 8.5 runtime unless the site's GCC brings its own). A failure in the
    CMake files is class (c), fixed there and put on the list "To check on a Mac".

33. **The joint search's forms on the card: the step `rows`** of `scripts/cuda_session.sh` (new; the joint search
    report's section "What a visit to the card would time", in its order). It reads the cases file and the grid on
    the case `2500_1` that the M5's sweep used (the appendix; the default grid is on `2500_4`, and the benchmark
    refuses a grid that is not on its case).
    - *Correctness:* `unit_kernels` with `suite=polar_shiftmap`, `eul_prob_tab`, `pftc_shsrch_grad_device` and the
      named-only `eul_prob_tab_screen_judged` (25 s on the M5), each its own log. They show whether CUDA's
      transforms pair columns as Metal's real transform does and whether the driver's replay holds bit for bit;
      decision 31's classes apply.
    - *The screen's sweep:* `bench_polar_table suite=maps form=rows device=gpu case=2500_1`, `maps=window` (3 timed
      passes) and `maps=screen` (2), pools 238, 1,466 and 2,500, one part of `nthr=` threads (default 8). The M5's
      table is the joint search plan's decision 18 (one part: 7.89 to 12.04 s a pass on the window, 59.3 to 105.3 s
      on the disk; peak MLX bytes 7.0e9 to 9.2e9).
    - *The workflow in brackets:* `scripts/run_workflow.sh match size=bench mode=gpu passes=3`, on the window
      `refine=joint_rows`, then `map`, `map_rows`, `map`; on the disk (`screen=disk`) `refine=map_rows`, then
      `map`, `map`. The part count is found once a grid with its first form, the one that holds the most: the first
      of `rows_parts=` (default 6, 3, 2, 1, at `nthr=` threads) whose invocation succeeds; the guard of
      `scripts/run_parts.sh` refuses a split the card cannot hold before it starts. The other forms of that grid
      run at the count found, so a bracket compares like with like. The M5's brackets at three parts of ten
      threads: window 24.7, 13.9, 9.2 s a pass (`map`, `map_rows`, `joint_rows`), disk 22.7 and 8.4.
    - *What comes back:* the sub-suites' counts, the sweep's rows and unit costs, the brackets' passes with their
      stage lines (the cache's release is a line of `match`'s record; 0.5 s a pass on the M5), the part count
      found and the guard's prediction beside MLX's peak a part (the second visit's item 4 reads them). The tile
      constants (1 GiB of rows; 64 searches a patch tile) are not swept and do not change at the visit.
    - *Not timed:* `refine=map_device` (rank 2s removes it), `joint_rows` on the disk (switched off there: 1.10 on
      the M5, under 1.30).

34. **The M2 Ultra runs the gates only** (the hybrid plan's decision 38: the M2 judges nothing). At the same base:
    `scripts/work_visit.sh`, which on macOS runs `./compile_clean.sh`, `./compile_debug.sh` and
    `scripts/release_gate.sh` (which runs `scripts/check_fetched.sh` there), each whatever the others gave. The M2 has twice found what the M5 did not (the Cartesian host
    calibration under another FFTW, the order of a golden file's entries); a failure there is classed and reported
    as a card's is, and nothing on the M2 is timed. Its results are a section of this visit's report.

35. **The record and the branch.** The report is `completed/mlxf_cuda_blackwell_report_3.md`, with the second
    report's sections and one more, "For rank 4": the part count per card under each form, the pass against the
    M5's, MLX's peak and the card's share a part. The evidence directory is
    `$HOME/mlxf_evidence/cuda_blackwell/<date>/` as before. The work is committed by Hans on `main` as at the
    second visit (2026-12-04: no branch) unless he names one, with the list "To check on a Mac". The benchmark
    record is not taken again (no route of the record changed for the card); the record's stage tables stay the
    second visit's.

**Not in the third visit:** the characterization (`tier=full`) and `scripts/polar_kernel_session.sh`, which answered
their questions at the second visit; K1 and K3 judged again at six parts, clearing MLX's cache between a part's
stages, FFTW's plans on the Xeon, and the second visit's ten open items (Hans's, not ruled at the visit); a tile
sweep of the rows; TF32; the CPU device; SIMPLE.

Exit of the third visit: the card check's result with every failure classed; the fetched check's result on Linux
with the program's runtime; the rows' correctness on the card, the sweep's table and the brackets at the count
found, or the step each stopped at; the M2's three results; the report, opening with its findings for the M5 and
holding "For rank 4" and "To check on a Mac".

File table, added for the third visit: `scripts/work_visit.sh` (new: the visit's one command a machine);
`scripts/cuda_session_cases.txt`, `scripts/cuda_session_grid.txt`, `scripts/cuda_session_grid_2500_1.txt` (new: the
geometry files, moved from the appendix and taken by default); `scripts/cuda_session.sh` (the steps `fetched` and
`rows`, the key `rows_parts=`, the geometry files' defaults); `scripts/cuda_session_tables.py` (the rows' series beside
E3's and E8's); `scripts/check_fetched.sh`, `CMakeLists.txt`, `cmake/` (a defect of decision 32, class (c));
`src/test/toys/polar/` (a defect of the rows' device forms the card shows, class (c));
`AI_notes/notes/completed/mlxf_cuda_blackwell_report_3.md` (new).

## Appendix: the geometry files

They hold sizes, not data: the cases and the shift-map grids of the polar benchmarks, as measured on the M5. Since
the third visit they are files of the tree, which `scripts/cuda_session.sh` takes when `--cases` and `--grid` name
nothing; the first two visits wrote them from this appendix into `$EV/cases/`, byte for byte the same:

- `scripts/cuda_session_cases.txt` (the visits' `polar_case.txt`): the cases `1000_1`, `1000_4`, `2500_1` and
  `2500_4`, from SIMPLE `0a8b0903e`'s `block_prod` rows;
- `scripts/cuda_session_grid.txt` (the visits' `shiftmap_grid.txt`): the maps `window` and `screen` on the case
  `2500_4` (10,000 references), the benchmark's default case;
- `scripts/cuda_session_grid_2500_1.txt` (added for the third visit): the same two grids on the case `2500_1`
  (2,500 references), the file the joint search's sweep used on the M5 (SHA-256 `0bb28a83840c703e...`). The
  benchmark refuses a grid that is not on its case, so the step `rows` names this one.

## Progress

(one entry per phase, written by the session at work)

### Phase 0, the machine (2026-11-29, `fwl-c143206`, base `2edf95f`, branch `cuda-blackwell`)

Files changed: this document. Evidence: `build/cuda_blackwell/2026-11-29/phase0/` (`host.txt`, `gpu.csv`,
`nvidia-smi*.txt`, `compute_apps.csv`, `toolkits.txt`, `tools.txt`, `libs.txt`, `sources.txt`), `cases/` (the
appendix's two files, extracted from this document unchanged), `env.sh` (the session's environment, sourced by every
command).

The facts (*measured*, all of them):

| | |
| --- | --- |
| Host | `fwl-c143206`, Red Hat Enterprise Linux 8.10, kernel 4.18.0-553, glibc 2.28, 251 GB, load 1.2 to 1.5 |
| CPU | two Intel Xeon Platinum 8268 at 2.9 GHz, 24 cores each, two threads per core: **P = 48**, 96 logical (`nproc`) |
| Card | one, NVIDIA RTX PRO 5000 Blackwell, 48,935 MiB, driver 580.105.08, `__nvcc_device_query` 120 (`sm_120a`) |
| The card's link | PCIe 16x; the card can run generation 5, **the host's slot generation 3 at most** (generation 2 at idle) |
| The card's other work | it drives the desktop: Xorg, gnome-shell and two graphics clients hold 1.4 to 1.6 GB and 11 to 14 % of it; no compute process |
| Toolkits (modules) | CUDA 10.0, 10.2, 11.8, 12.0, 12.1, **12.8**, **13.0**; cuDNN 9.14.0 for CUDA 12 and for CUDA 13; none under `/usr/local/cuda` |
| Compilers | GCC 15.2.0 (`gfortran`, `gcc`, `g++`; module `gcc/15.2.0`, with 14.3.0 and 16.x beside it); no `g++-14` by name |
| Tools | CMake 3.26.5 (the floor is 3.25), GNU Make 4.2.1, no Ninja, GNU `time` at `/usr/bin/time` |
| Python | `python3` is **3.6.8**, under the repository's floor of 3.7; `/usr/bin/python3.11` and `3.12` exist |
| BLAS, LAPACK | OpenBLAS 0.3.15 (`openblas-devel`), which holds LAPACK and LAPACKE; no `lapack` package; `lapacke.h` and `cblas.h` are in `/usr/include/openblas` |
| FFTW | 3.3.5 in single precision with `fftw3f_threads` and `fftw3f_omp`, found by `pkg-config fftw3f` |
| MLX's sources | `~/src/mlx` cloned by the session (`v0.32.4`, `36969c0`); `~/src/mlx-c` is Hans's clone (`v0.8.0`, `a26f2d5`); GitHub is reachable |
| The tree | `2edf95f`, clean, on the new branch `cuda-blackwell` (Hans, 2026-11-29: "we should create a separate branch cuda-blackwell that we do the work in") |

Decisions taken:

- **The toolkit: CUDA 13.0 (13.0.88, `/mnt/nasapps/production/cuda/13.0`) with cuDNN 9.14.0 for CUDA 13**
  (`/mnt/nasapps/production/cudnn/9.14.0-cuda13`), by decision 3 (a). Both installed toolkits MLX accepts (12.8 and
  13.0) pass rule (a) with this driver; 13.0 is taken because rule (b) names it for a driver of 580, and because
  nvcc 13.0 accepts the GCC 15 that is loaded here, so that one compiler builds MLX, mlx-c and mlx-fortran (12.8
  would need the module `gcc/14.3.0` as nvcc's host compiler beside it). It is the first build with 13.0: dell2
  built 12.9 only.
- **The card: device 0,** the only one (`CUDA_VISIBLE_DEVICES=0`). It is also the display's card; decision 4 asks
  for no other *compute* process and there is none, so the timed phases run, and the desktop's share is recorded
  beside every timing (the driver's "card processes before" lists compute processes only: the graphics clients are
  in `phase0/nvidia-smi.txt`).
- **The reference setting: `nparts=3 nthr=16`** (decision 5 at P = 48).
- **Python:** the session puts `build/cuda_blackwell/2026-11-29/bin/python3`, a link to `/usr/bin/python3.11`,
  first on `PATH`, since the scripts call `python3` and the host's is under the floor. No script is changed for it.
- **LAPACKE's header:** MLX's configure looks for `lapacke.h` and `cblas.h` in `/usr/include` and
  `/usr/local/include` only. `CMAKE_INCLUDE_PATH=/usr/include/openblas` in the environment of
  `build_mlx_deps.sh --cuda` makes it find Red Hat's (configure's lines "Lapack include" and "Blas include" both
  name `/usr/include/openblas`). No script is changed for it; it is a proposal for the setup guide's section 8.

Stops of section 7 checked: the driver is 580 (not below 575); an acceptable toolkit is installed; MLX's configure
reaches the network. None applies.

What it means, in short: the machine has everything the session needs without an installation, on Red Hat 8 rather
than the Ubuntu the scripts were prepared on, which shows in three places (the old `python3`, OpenBLAS's header
directory, `nproc` counting hyperthreads where decision 5 counts cores). The card sits in a generation 3 slot, so
Phase 3's bytes-per-second will be this host's, well under what the card could do in a newer machine.

### Phase 1, bring-up, as far as the benchmark needs (2026-11-29, `fwl-c143206`, base `2edf95f`)

Files changed: `src/test/toys/projector/mlxf_toy_projector_tester.f90` (a row added to the file table for it).
Evidence: `phase1/build_mlx_deps.log`; `gate1/` and `gate2/` (the script's directories, each with `steps.tsv`,
`E1/counts.tsv` and the transcripts); `phase1/smoke/`, `phase1/guards/` (the guard members by thread count, and
`probe/`), `phase1/cuda_sources/check.log`, `phase1/check_tree_base.log`.

1. **MLX and mlx-c built** (`CMAKE_INCLUDE_PATH=/usr/include/openblas scripts/build_mlx_deps.sh --cuda`): MLX
   0.32.4 and mlx-c 0.8.0 with CUDA 13.0, cuDNN 9.14.0 and GCC 15.2.0 for `sm_120a`, the first build against 13.0;
   `mlxf_deps.txt` holds the facts. On Red Hat 8 the libraries carry `RPATH`, not `RUNPATH` (the linker's default
   there); both reach the toolkit and cuDNN.
2. **The first gate (`gate1`) stopped at the Release build:** GNU Fortran 15.2 raises `-Wuninitialized` on a
   reallocating assignment to an unallocated component in `test_chain_rows` (four diagnostics, one statement), which
   the Mac's 16.2 does not; Debug built. Class (c) of decision 7 in the sense of the build: the component is now
   allocated explicitly from the same section (`allocate(..., source=...)`), the remedy the repository uses for
   this false positive. A Mac runs the same values: the assignment and the sourced allocation give the same bounds
   and contents. Both builds have zero warnings since.
3. **The second gate (`gate2`), both builds from scratch, on the card** (*measured*; the Debug counts are the
   Release's, entry for entry):

   | Entry | Groups | Assertions | Failed | Skips | |
   | --- | --- | --- | --- | --- | --- |
   | `unit_core` | 7 | 188 | 0 | 4 | |
   | `unit_array` | 1 | 232 | 0 | 0 | |
   | `unit_ops` | 8 | 3,132 | 0 | 0 | |
   | `unit_linalg` | 5 | 714 | 0 | 0 | |
   | `unit_fft` | 3 | 241 | 0 | 0 | |
   | `unit_compile` | 1 | 63 | 0 | 0 | |
   | `unit_transforms` | 2 | 308 | 0 | 0 | |
   | `unit_random` | 1 | 486 | 0 | 0 | |
   | `unit_io` | 2 | 930 | 0 | 1 | |
   | `unit_distributed` | 1 | 55 | 0 | 0 | |
   | `unit_kernels` | 23 | 6,573 | 2 | 0 | `cartft_pose_opt` |
   | `unit_fast` | stopped | | 1, then a stop | 1 | classes (a) and (e) |
   | `object_contracts` | 34 members | | 5 members | 0 | class (c) |
   | named: `recovery_half`, `polar_shiftmap_accuracy`, `reconstructor_pcg_n32`, `kernel_sources` | | 0, 144, 20, 48 | 0 | 1 | all pass |

   The six skip lines are all "Metal-only check on a CUDA build" (the allocator's limits and keys, a Metal capture,
   a threadgroup above the device's limit, the recovery gate). The fast gate took 183 s in Release against its
   budget of 60 s (reported, never gated here).
4. **The failures by class (decision 7):**
   - (a) *expected,* `unit_fast`: "a negative integer parameter compiles" (Apple question 40), as predicted.
   - (e) *a Metal assumption,* `unit_fast`, `fast_layers`, `test_fused_attention`: MLX's CUDA backend refuses
     `force_fused` attention for the test's shapes ("neither the cuDNN attention nor the vector attention kernel
     supports this configuration"), and the refusal is a hard stop, so `unit_fast` ends there. **Not acted on yet:**
     no workflow uses it (decision 16).
   - (b) *rounding, past decision 6's factor,* `unit_kernels`, `cartft_pose_opt`: the fused pose evaluation under
     the correlation objective on the noisy fixture, seed 1: rotation 1.630e-06 against Metal's frozen 1.102e-07
     (**14.8 times**), shift 1.169e-06 against 2.673e-07 (4.4 times); the gate is four times the frozen value. One
     particle takes 8 passes where the graph form takes 6. Seeds 2 and 3 and every other fused case pass. By
     decision 6 a value past ten times Metal's is not frozen: **a finding for Hans, open.** The `pose` workflow's
     routes agree (below).
   - (c) *ours,* `object_contracts`: `guard_openmp_region`, `guard_region_empty_eval`, `guard_region_live_count`,
     `guard_region_last_error`, `guard_region_private` end with SIGSEGV or SIGABRT (exit 139 or 134) instead of the
     hard-error status, at every thread count from 2 to 96, every time. The message is printed first. The cause is
     not MLX's: `phase1/guards/probe/` holds two seven-line programs, and the one in which every thread of a region
     executes `error stop` at once crashes the same way as soon as the CUDA MLX's libraries are merely linked (5 of
     5; exit 77, as asked, without them, and with them when one thread stops). glibc 2.28's `exit` is not safe for
     concurrent callers and the libraries' exit handlers meet. The fix is in `mlxf_fail`
     (`src/core/runtime/mlxf_error.f90`): a named OpenMP critical section around the stop. **Ruled** (Hans,
     2026-11-29: "Fix here, after the benchmark").
   - *The session's own:* the CUDA source check of `gate2` refused because `~/src/mlx`, cloned by the session, stood
     at MLX's main (0.33.0) and the check reads the working tree. With the clone at `v0.32.4`:
     `check_cuda_sources: 18 records x 2 architectures, compiled with NVRTC, not run: every one as expected`.
5. **Every kept kernel runs on the card** (item 4 of the phase): the only refusal lines of the transcripts are the
   six of the tests that force one (`test_fused_refusals`, `test_pairs_refusal`, `test_fused_refusal` and the
   specs without a CUDA source). The fused tail's rows, distances and drawn rotations are those of the compiled
   tail bit for bit on the three seeds.

Not done yet in this phase: the fixes of classes (c) and (e), the gate after them, item 5 (the header comment of
`build_mlx_deps.sh`). They follow the benchmark (decision 16).

What it means, in short: MLX's CUDA backend runs the library, its suite and all six CUDA kernel sources on a
Blackwell card at the first attempt. Of 13,137 assertions evaluated three fail, one of them known beforehand; one
test stops its suite on a refusal Metal does not make, and five guard members crash where they should stop.

### Phase 1, the rest (2026-11-29, `fwl-c143206`, after the benchmark)

Files changed: `src/core/runtime/mlxf_error.f90`, `src/core/fast/mlxf_fast_layers_tester.f90`,
`scripts/build_mlx_deps.sh`. Evidence: `gate3/`, `phase1/gate3.log`, `patches/before_gate3.diff`,
`phase1/check_tree_final.log` and `check_tree_report.log` (the static gate passes on the changed tree).

- **Class (c), the hard stop:** `mlxf_fail` writes and stops inside `!$omp critical (mlxf_hard_stop)`. In `gate3`
  `object_contracts` passes in both builds: "34 guard members stopped with the hard-error status". For a Mac: one
  thread executes the same three statements; several at once give one message, not one each, and the same status.
- **Class (e), the fused attention:** MLX's CUDA backend has a vector kernel (head dimensions 64, 96, 128, under 4
  query positions, no array mask) and a cuDNN kernel (float16 and bfloat16 only), read in MLX's
  `mlx/backend/cuda/scaled_dot_product_attention.{cpp,cu}` at `v0.32.4`. The test's unmasked and causal cases
  therefore run fused on the card and pass; only its array-mask case is refused, and that case alone is now under
  `metal_check_runs('fused attention with an array mask')` (three skip lines, one a seed). `unit_fast` runs to its
  end: 149 assertions, one failed, the expected one of class (a).
- **Item 5:** the header of `build_mlx_deps.sh` says that NVRTC opens `libnvrtc-builtins` by name. *Not verified
  here:* every run of the session had the toolkit's `lib64` on `LD_LIBRARY_PATH`; the sentence is the setup
  guide's.
- **`gate3`, the fast gate in both builds:** 11 of 13 entries pass; `unit_fast` (class (a)) and `unit_kernels`
  (`cartft_pose_opt`, two assertions, open for Hans) do not. Acceptance 1 is met but for the open item.

### Phase 9, the record of the first visit (2026-11-29)

The report: [`completed/mlxf_cuda_blackwell_report.md`](../completed/mlxf_cuda_blackwell_report.md), opening with
its findings for the M5. `commands.txt` holds every command; `patches/before_gate3.diff` every change but the
report and these last entries. The evidence is packed as `build/cuda_blackwell/2026-11-29.tar.gz` (no build trees,
no MLX caches). Every file changed since the base is in the file table. Not reached: the report's section 9.

### Phase 2, item 2: the workflows' agreement (2026-11-29, `fwl-c143206`)

Files changed: none. Evidence: `phase2/agree/<workflow>/agree.log` (`reproject_2`, `reproject_3`, `insert_2`: the
repeats), `phase2/repro/complex_divide.c` and its log, `phase2/accuracy/projector_*/run.log`. Command:
`mlxf_test_exec test=bench_workflow suite=<workflow> mode=agree size=small nthr=48`, Release.

| Workflow | Result | The numbers (*measured*) |
| --- | --- | --- |
| `match` | agree | rows differ by 3.802e-07 (bound 9.589e-07); minimising rotation differs in 64, drawn rotation in 59 of 18,000,000 pairs |
| `pose` | agree | refined poses differ by 8.340e-08 rad and 7.469e-07 pixels (bounds 1.221e-06 and 2.110e-06); no transaction refused of 48,000 |
| `pcg` | agree | the maps differ by 5.9e-06 to 9.0e-06 in the relative 2-norm (bound 3.346e-05) |
| `insert` | **disagree** | stored halves: 0 words differ (the pull is the host route's sums bit for bit, as on Metal); corrected halves: 102,426 of 811,008 words differ |
| `reproject` | **disagree** | against the stencil in double: CPU 8.092e-06, GPU 2.975e-05, gate 2.903e-05; 1 of 6,907,962 judged samples is beyond the gate; the routes differ by 2.835e-05 (bound 5.806e-05) |

Both disagreements repeat to the digit (three runs of `reproject`, two of `insert`).

- **`insert`: MLX's CUDA backend divides a complex64 array by a real one differently.** The correction is
  `cmat / rho` in the graph and `(re/rho, im/rho)` on the host. `phase2/repro/complex_divide.c` (mlx-c alone, a
  million seeded quotients): on the GPU stream 702,576 of 2,000,000 words differ from the float quotient, by 2 ulp
  at most; on the CPU stream of the same build none does. Class (d): the test stays as it is and is counted apart;
  a question for the MLX team goes into the report. **Ruled** (Hans, 2026-11-29: "Time it, record apart").
- **`reproject`: one sample, 2.5 % past a gate that was calibrated elsewhere.** The gate is `POLAR_ROW_FACTOR`
  times `PROJ_BENCH_ERR`, frozen on the projector benchmark's accuracy fixture (box 160, 16 directions). On the
  card that fixture gives 1.449e-05 with the graph gather and 1.416e-05 with the fused one, against Metal's frozen
  1.4516e-05, so decision 6's re-measurement yields no larger CUDA value. At the workflow's small size (box 64,
  2,000 directions in one tile, the fused gather) the M5 measured 1.40e-05 on its GPU and the card gives 2.975e-05.
  **Ruled** (Hans, 2026-11-29: "Time it, diagnose after"): the sample is to be located with a temporary
  diagnostic after the benchmark.

### Phase 4, items 1 and 2: the driver on Linux and the benchmark (2026-11-29, `fwl-c143206`)

Files changed: `scripts/run_parts.sh` (a file in flight on the M5, decision 15: the change is the card's guard
alone, four lines of awk and two comments). Evidence: `phase4/dry_run.log` with `phase4/dry_run_1_refused/` (the
first dry run), `phase4/dry_run_2.log` with `workflows_small/` (the second), `phase4/before_benchmark.txt`,
`phase4/benchmark.log` with `workflows/` (the benchmark).

- **The first dry run refused every split.** `run_workflow.sh` seeds a series with one part on the first mode's
  route, the CPU's, which holds nothing on the card; the card's guard of `run_parts.sh` took a share of 0 for no
  measurement ("no measured split on the card ... not run", exit 3), for the CPU splits too. Class (c): the guard
  now reads a recorded share of 0 as a measurement that predicts none (and a prediction below 0 as 0). A Mac never
  reaches the branch (`CUDA_GPU` is empty on macOS).
- **What the fix leaves:** in `mode=both` the series is seeded on the CPU route, so the card's guard predicts 0 for
  the first GPU split and cannot refuse it; a split the card cannot hold fails in MLX instead. A proposal for the
  M5 (a seed per mode), not changed here.
- **The second dry run** (`all nparts=2 nthr=24 size=small`; 24 threads and not the plan's 2, with which `match`
  runs for about an hour): 29 invocations, every one measured. Every stage of every record has a time; the 22 CPU
  records' MLX peak is 0; the 46 records' resident size is above 0 (on Linux the footprint column repeats it); the
  card's columns are filled. Five of the ten settings needed a third invocation at this size.
- **Decision 5 amended for this host** (Hans, 2026-11-29, while the benchmark ran at `nparts=3 nthr=16`: "it is
  rarely useful to run more than 10 threads ... it doesn't scale very well above 6-8 OpenMP threads. The idea with
  this development is to stay as close as possible to SIMPLE's distributed parallelization model and let multiple
  distributed jobs hit the same GPU"). Decision 5's `nthr = P / nparts` gives 16 threads a part at P = 48, past
  what OpenMP uses well. And the hyperthreads count (Hans, the same hour: "htop shows 96 cores and you actually get
  speedups from hyperthreading with SIMPLE"), where decision 5 counted cores. **The record here is taken at 8
  threads a part in two settings, `nparts=6` (the 48 cores) and `nparts=12` (the 96 logical cores, as SIMPLE would
  fill this node),** both into one output directory, so that one summary holds both and shows what the
  hyperthreads give; the run at 3 x 16 is kept as evidence and is not the record. For Phase 5 the series of parts
  keeps 8 threads a part at every count (1, 2, 3, 4, 6 and 12 parts) instead of `P / nparts`, so that it measures
  the parts' sharing of the card and not OpenMP's scaling (*chosen* by the session from the two rulings).
- **The automatic third invocation is removed** (Hans, 2026-11-29: "we need to remove the stringent restart
  procedure based on runtime variations. It will be up to the person doing benchmarking to run repeats. When we
  are in developer mode, as we are now, this is just an inconvenience"). It ran for 5 of the 10 settings of the dry
  run and 5 of the 10 at 3 x 16. `scripts/run_workflow.sh` no longer asks `workflow_summary.py --within-spread`
  and runs each mode twice; the summary still gives each mode's spread and marks one beyond 2.3 %; a second run
  into the same directory adds its invocations. `README.md`'s sentence on it is corrected (a row added to the file
  table). Left for the M5: the same sentence in `AI_notes/policies/test_environment_policy.md` (section 4, the
  workflow driver), and `--within-spread` of `scripts/workflow_summary.py`, which nothing calls now.
- **The run at 3 x 16** (`workflows/`, 29 invocations, all measured, 46 minutes; kept as evidence, *measured*):

  | Workflow | CPU (s per pass) | GPU (s per pass) | CPU / GPU | The parts' share of the card |
  | --- | --- | --- | --- | --- |
  | `insert` | 0.7505 | 0.5948 | 1.26 | 4.3 GB |
  | `match` | 18.14 | 1.193 | 15.20 | 14.6 GB |
  | `reproject` | 1.629 | 0.4454 | 3.66 | 30.2 GB |
  | `pose` | 14.71 | 4.128 | 3.56 | 12.3 GB |
  | `pcg` (one process, 48 threads) | 55.97 | 0.7886 | 70.98 | |

- **`pcg`'s CPU route does not use 48 threads:** 56 s a pass here against 0.79 s on the M5 with 30 threads (its
  record), the process at about 770 % of a CPU. At the small size a pass takes 4.0 s with 4 threads
  (`phase4/pcg_cpu_denormals/plain`) and 5.3 s with 48 (the dry run): more threads make it slower. Denormal
  arithmetic is not the cause (3.7 s with flush-to-zero preloaded, the same directory's `daz`). The ratio of 71 is
  therefore this host's thread count, not the card. For the record `pcg` is run as one process of 8 threads
  (`run_workflow.sh pcg nparts=1 nthr=8`), the count the ruling above names as OpenMP's useful range; the driver's
  rule (all the threads of the setting in one process) is not changed.
- **The record's runs:** `passes=3`, not 9 (the driver's key; a `pcg` CPU invocation at nine passes is ten
  minutes). A first start with `all` at 6 x 8 was stopped by the session after `insert`
  (`phase4/record_aborted_1/`), to take `pcg` out of the two settings.
- **The record: `benchmarks/NVIDIARTXPRO5000Blackwell_Nov29_26.md`** (acceptance 0; the default label, the model
  `nvidia-smi` prints without its spaces), the driver's `workflows_ref/BENCH/WORKFLOW_SUMMARY.md` copied unchanged
  (`cmp` agrees). Bench size, 8 threads a part, `passes=3`, two invocations a mode, no compute process on the card
  before (`phase4/before_record.txt`), the tree as built for `gate2` with the two scripts' edits, uncommitted.
  `insert` and `reproject` are in it by Hans's rulings of Phase 2, their agreement's misses stated there. Seconds a
  pass, *measured*:

  | Workflow | Parts | CPU | GPU | CPU / GPU | The M5 at 3 x 10 | |
  | --- | --- | --- | --- | --- | --- | --- |
  | `insert` | 6 | 0.7262 | 0.6237 | 1.16 | 0.83 | |
  | `insert` | 12 | 0.5415 | 0.6786 | 0.80 | | the CPU's slabs gain from the hyperthreads, the card does not |
  | `match` | 6 | 18.04 | 0.9287 | 19.42 | 13.38 | 12 parts refused by the guard |
  | `reproject` | 4 | 2.615 | 0.5544 | 4.72 | 5.86 | the largest count the card holds (38.6 to 39.1 GB) |
  | `reproject` | 6, 12 | 3.113, 4.261 | failed | | | the card's memory |
  | `pose` | 6 | 14.49 | 3.319 | 4.37 | 4.95 | 12 parts refused by the guard |
  | `pcg` | 1 x 8 | 4.361 | 0.7907 | 5.52 | 3.13 (1 x 30) | |

  The M5's column is `benchmarks/M5_Nov29_26.md`: another machine, another commit, nine passes. Not in the record
  file: the CPU route at 12 parts for the two workflows the guard refused (`workflows_cpu12/`, `mode=cpu`):
  `match` 12.91 s (18.04 s at 6 parts: the hyperthreads give 1.40), `pose` 21.71 s (14.49 s at 6 parts: with them a pass is half as
  long again). `reproject`'s CPU route slows with the parts (2.615, 3.113, 4.261 s at 4, 6 and 12; *guessed*: each
  part transforms the whole volume, so more parts do more work in all).
- **The card's memory bounds the number of jobs** (the record's runs, *measured*; the parts' share of the card
  from the series tables, the desktop's 1.5 to 1.8 GB beside it, 47 to 48 GB free):

  | Workflow | 3 parts | 6 parts | Per part | 12 parts |
  | --- | --- | --- | --- | --- |
  | `insert` | 4.3 GB | measured, see the record | about 1.4 GB | ran |
  | `match` | 14.6 GB | 28.4 GB | 4.7 to 4.9 GB | refused by the guard (62 GB predicted); about 57 GB by the per-part figure |
  | `pose` | 12.3 GB | 24.3 GB | 4.1 GB | refused by the guard (53 GB predicted); about 49 GB by the per-part figure |
  | `reproject` | 30.2 GB | failed | 10.1 GB | failed |

  A part's memory on the card does not shrink with its share of the work: twice the parts hold twice the memory.
  `reproject` with the GPU fails at 6 parts with a message and no crash (three parts: "polarft_workspace%new: the
  reference tiles could not be evaluated", exit 2; the others were ready and were stopped by the driver); the guard
  could not refuse it, having only the CPU seed to predict from. At 12 parts the guard refused `match` and `pose`
  from the 6-part GPU rows, **and their CPU invocations with them:** it does not tell the modes apart. A finding
  for the M5, the first of the report: on a 48 GB card SIMPLE's model of many jobs on one GPU holds 4 `reproject`
  jobs, 9 `match` jobs or 11 `pose` jobs at box 160, whatever the cores.
- **For the report, no decision taken (Hans, 2026-11-29: "We should document these levers somewhere. No decision
  needs to be done right now"): what could make the insertion faster on a GPU.**
  - *What it is now.* The CPU route inserts a batch by slabs of 8 voxels with one owner each. The GPU's form is
    the pull, a voxel-driven gather with a stencil pre-pass, the deterministic pattern of GPU cryo-EM
    reconstruction (a survey Hans brought names Strelák et al. and Xmipp for it; not checked here). It is the host
    route's sums bit for bit on Metal and on this card.
  - *What NUFFT libraries do instead.* cuFINUFFT (points sorted on the device by the bin of their centre, padded
    subgrids in shared memory, dense bins split) and gpuNUFFT (sectors, the lookup made once on the CPU) spread with
    atomic additions inside a block and again into the grid (the same survey). Neither keeps an order, so neither
    keeps the bit identity; on Metal the atomic kernel measured slower than the pull (the pull at 0.69 to 0.70 of
    its seconds, page 7). The survey's figures for NVIDIA (a gather 1.5 to 2.5 times slower than an atomic scatter)
    carry no source and are not measured here.
  - *Lever 1, culling.* A compact list of the plane copies that reach each tile. Made on the host it was 7 to 8 %
    faster than the walk on Metal (page 7's 0.93 and 0.92) and lost to the 30 % rule; built on the GPU in
    threadgroup memory it removes the same work, so its ceiling is about that.
  - *Lever 2, the upload.* The kernels take the packed planes and two rotation rows per copy and compute the
    coordinates on the device, so only the planes cross: about 52 MB a batch of 500 at box 160. On the M5 the
    upload alone was 0.012 of a batch's 0.037 s. On a PCIe card it crosses the bus (generation 3 here); its share
    on this card is the split of the next entry.
  - *Lever 3, the planes made on the GPU.* If an integration computes the CTF-multiplied plane transforms on the
    device, nothing is uploaded.
  - *Lever 4, the share of the card.* With several jobs the GPU saturates for this stage (the M5: 13,600 plane
    copies a second at one process, 23,000 to 27,600 summed at six) while the CPU's slabs scale with the cores; the
    record's two settings show it on this card.
  - *Lever 5, giving up the order.* Atomic scatter, or colouring with a deterministic reduction inside a block,
    costs the bit identity the hybrid design leans on. Whether NVIDIA's atomics make it faster than the pull is
    open: the atomic kernel is a measurement instrument and may have no CUDA source.
  - *Lever 6, the host's memory traffic: the largest on this host, and the first to try* (Hans, 2026-11-29:
    "document the host memory finding with the levers"; the numbers are the split's, the next entry). On this
    Linux host 78 % of an insertion pass with the GPU is spent in the form that inserts nothing, and the pull's
    kernels take 22 % (0.038 s a batch of 500, against the M5's 0.025 s). What the 78 % holds, *measured*: the
    kernel giving fresh pages to host arrays that every pass allocates and frees (a third of the whole pass: glibc
    returns large blocks to the system when they are freed, so the next pass faults them in again, 806,001 page
    faults a process against 16,777 when it keeps them); the host's packing of the planes (0.047 s a half); the
    upload (0.029 s a half, about 3.6 GB a second); the kernel objects made again for every half (0.021 s); and
    about 0.16 s a half outside the driver's stages, *not attributed yet* (the candidates, *guessed*: the copies of
    the planes' derived-type arrays in the toy's batch entry, the accumulator's allocation and release, the copy of
    the stored half into the part's arrays). The same passes cost the M5 a twelfth, so this is the platform, not
    the algorithm: a Mac design that allocates per batch or per pass is cheap there and expensive on Linux.
    What would address it, none decided: buffers that live as long as the object (the packed planes, the stored
    half's host copy, the kernel objects) instead of per batch or per half; pinned host memory for what is
    uploaded; the allocator's settings where the code cannot change (`MALLOC_TRIM_THRESHOLD_`,
    `MALLOC_MMAP_THRESHOLD_`, `MALLOC_TOP_PAD_`: no code changed, 0.278 s to 0.186 s a half). It is not specific
    to the insertion or to the GPU: every stage that allocates large host arrays per pass pays it on Linux, on
    both routes, and so most likely does SIMPLE there. Whether the other workflows and the CPU route gain as much
    is measured for `insert` at 6 x 8 and open for the rest: with the allocator keeping its memory
    (`phase7/insert_split/workflow_malloc_keep`, the record's setting otherwise) the CPU route's pass goes from
    0.726 s to 0.577 s (21 % less) and the GPU route's from 0.624 s to 0.603 s (3 % less), so in the workflow of six
    jobs it is the CPU route that gains, and the ratio falls from 1.16 to 0.96.
- **The insertion's time on the card, split** (Hans, 2026-11-29: "yes, split the 0.36 s after the record run";
  `phase7/insert_split/`, `mlxf_test_exec test=bench_reconstructor suite=driver device=gpu form=<null|pull|graph>`,
  one process, a pass is one half of 1,000 plane copies in two batches, the median of 6 passes, two invocations;
  *measured*; the M5's column is page 7's, another machine and commit):

  | Form | Seconds per half | Per batch of 500 | The M5, per batch |
  | --- | --- | --- | --- |
  | `null`, the batch packed and uploaded, nothing inserted | 0.2789, 0.2817 | 0.139 | 0.0117, 0.0115 |
  | `pull` | 0.3554, 0.3606 | 0.178 | 0.0367, 0.0369 |
  | `graph` | 0.9425, 0.9445 (from the rates 1,061 and 1,059 copies a second) | 0.47 | |

  The pull's kernels, pull less null, are 0.077 s a half (0.038 s a batch, 22 % of the pass; the M5's 0.025 s a
  batch). The other 78 % is in the form that inserts nothing, twelve times the M5's, and it is the host, not the
  card: the driver's stages give 0.047 s to the host's packing, 0.029 s to the submission (the upload of about 104
  MB, so about 3.6 GB a second), 0.021 s to making the kernel objects, 0.007 s and 0.011 s to compression and the
  copy out, and leave about 0.16 s outside them. A third of the whole is the kernel giving fresh pages to host
  arrays that are allocated and freed in every pass: with glibc told to keep its memory (`MALLOC_TRIM_THRESHOLD_`,
  `MALLOC_MMAP_THRESHOLD_`, `MALLOC_TOP_PAD_` in the environment, no code changed) the `null` half takes 0.186 s
  instead of 0.278 s, the process's system time falls from 2.31 s to 0.75 s and its page faults from 806,001 to
  16,777. The pull is 2.65 times the graph form's rate at one process (Phase 7's row for K6, early).
- **Seen in the dry run, for the report:** the records' `cores` is 96, the logical count; a CPU pass's "parts'
  share" of the card is not always 0 (up to 0.7 GB): the card drives the desktop and its graphics clients' memory
  moves under the measurement.

### The second visit (2026-12-03 and 04, `fwl-c143206`, base `20c2cf1` on `main`)

Written at the end of the visit; the report is
[`completed/mlxf_cuda_blackwell_report_2.md`](../completed/mlxf_cuda_blackwell_report_2.md) and holds the numbers,
the findings and the open items. Evidence: `$HOME/mlxf_evidence/cuda_blackwell/2026-12-03/` (decision 18), its
`NOTES.md` the running record, `commands.txt` every command; packed as `2026-12-03.tar.gz` beside it. The session's
environment (`env.sh`): `CUDA_VISIBLE_DEVICES=0`, `MLX_ENABLE_TF32=0`, `TMPDIR` outside `/tmp`, Python 3.12 first on
`PATH`, GCC 15.2's runtime on `LD_LIBRARY_PATH`; no `CUDA_HOME` and no `MLXC_ROOT` (the build found
`.deps/install-cuda` by itself, decision 25). The tree under test was `build/`, the Release build of the first visit
brought to `20c2cf1` and built incrementally. Upstream moved during the visit (`20c2cf1` to `db9466a`: the gridding
family removed, the PCG toy rewritten, `run_workflow.sh`'s `insert` removed); nothing was pulled, and the report marks
every result that measured removed or rewritten code as measured at `20c2cf1` (Hans, 2026-12-04: "go with your
plan").

Files changed: `scripts/cuda_session.sh` (decisions 17 and 19: `nthr=`, `parts=`, `steps=`, `release=`, `record=`,
`best=`; the steps E5 to E9; the accuracy runs' repeat check), `src/core/runtime/mlxf_error.f90` and its tester (a row
added to the file table), this document. A temporary diagnostic of 21 (b) was applied and removed
(`patches/d21b_diagnostic.diff`).

- **Decision 27 (a) to (f)** (2026-12-03): the version check passes (no status 86); `check_cuda_sources.sh` 18
  records x 2 architectures as expected, with a gap (the polar continuous kernels have no record); the fused pose
  kernel's CUDA source compiles and 21 (a) closes; the two polar continuous kernels run on a card for the first time,
  every sub-suite passing; the user aids: NVRTC's message names `no_such_buffer`, `print` and the counter tests pass,
  CUDA's out-of-memory message was class `mlx` (fixed, class (c)), decision 16's loop never stops here (host memory
  is the limit); the safeguards: the golden files read and written to their bytes, `ops_index` and
  `test_merge_gradient` pass on the card, rows D22, S8, S9 pass; the gates: `release_gate.sh` refuses Linux, its steps
  run by hand (`d27f/release_gate_linux.sh`): both builds 0 warnings, both fast gates 15 of 15 with the one expected
  failure, `check_install.sh` fails only on RHEL 8's pkgconf with spaces in the prefix, `check_embed.sh` and
  `check_toy_offstate.sh` pass.
- **Decision 21 (a)** closed: `cartft_calc` 414/414, `cartft_pose_opt` 606/606 on both devices; the noisy
  correlation case of seed 1 at 0.41 and 0.68 of Metal's frozen values (14.8 and 4.4 times at the first visit),
  passes `5 5 4 3` on every route. `cartft_calc_n64` (named-only) 180/182: the two bit-identity assertions at P=1,
  class (e) proposed (MLX CUDA picks its column reduction from the output's size).
- **Decision 21 (b)**: the sample is half 2, direction 962, ring 22, sample 37; the graph gather gives the same
  sample (2.972e-05 against 2.975e-05), so it is rounding upstream of the gather, 2.05 times the M5's value; decision 6
  cannot be followed (one seed): left to Hans.
- **Decision 28, the connected chain** (measured at `20c2cf1`; the PCG toy and the table fill change upstream):
  `PHASE3_TABLES.txt` beside the report. The first checks on CUDA pass (`hybrid_cycle` 76/76, `mode=agree` 256 of
  256). The hybrid pass at 1 x 48 13.96 s against 49.38 on the CPU route (3.54), at 1 x 8 19.42 against 236.6 (12.2);
  ceilings 1.050 (PCG assembly) and 1.047 (reference preparation); the parts' phase refused at 6 parts (93.7 GB
  predicted) and run at 2.
- **Decision 27 (c)'s timed stages**: both polar continuous kernels keep by the 30 % rule at both settings (F2 3.25
  and 2.81, F1 2.55 and 2.24, every row loaded by the user's jobs); the sweep's tiles reported, the constants
  unchanged; four failures, all reproduced and explained (the card's memory at tiles 256 and 512 with six parts; the
  CUDA reduction's bits at tile 4).
- **Phase 2** (items 1, 3 to 6): every accuracy suite twice, passing, the stable lines repeating but the gridding
  graph form's own count (MLX's scatter-add is atomic on CUDA); the pull bit identical to the host route on T3 and T4
  of seeds 1 to 3 (measured at `20c2cf1`); the fused forms' deviations at 0 to 1.57 of the Metal values, inside the 2x
  gate; a launch above the grid cap returns a status, unreachable at SIMPLE's sizes on this card; no tolerance needed
  a CUDA value.
- **Phase 3**: the bus costs 0.35 ns a byte for a copy in and out on the card against 0.27 on the CPU device (2.8
  against 3.8 GB/s); the host pointer of a GPU array is usable (managed memory), `mlx_alloc` shares no buffer.
- **Phase 4, items 3 and 4**: the stage tables at 6 x 8 and 12 x 8 against the M5 and the M2 (`session/E8/
  compare_stages_{6,12}.md`); the stages slower on the card than on this host's CPU are bus-bound where they upload
  or download a whole accumulator (`pcg`'s `set_raw_accum`, predicted 0.139 s, measured 0.167) and transform-bound
  elsewhere (`pose`'s `set_ref`). The card's memory per part tabulated; MLX's cache is most of what the guard sees.
  The record was not retaken (decision 24: no fix changed a route).
- **Phase 5**: the polar table runs at 1 part only (one process holds 46.9 GB), so **the best part count is 1**; maps
  best at 2; `match` scales to 3.7 times at 6 parts and `pose` to 3.4 times (flat from 4); 12 parts never fit. MPS
  started and costs 1 to 4 %. Decision 22's checks hold.
- **Phase 6**: the card against the host's CPU device: polar table 124 to 178 times, maps 103 times, the PCG
  reconstructor 12 to 22 times.
- **Phase 7**, at one process (the best part count): K2 2.04, K5 1.85, K6 2.52 (measured at `20c2cf1`) **kept**; K1
  1.22 and K3 1.14 **below 1.30**; nothing deleted.
- **Phase 8**: TF32 makes `match` disagree (1.598e-04 against the bound 9.589e-07) and its `fill_tab` 1.59 times
  faster; `pcg` unchanged. One card model here. A custom kernel's first call costs 1.2 to 1.8 s in every process
  (Apple question 48).
- **Phase 9**: this entry, the report, `commands.txt`, `patches/`, the tarball. A check at the end of the visit on the
  working tree: `check_tree.sh` passed, `unit_core` 242/242, the fast gate 15 of 15 with the one expected failure
  (57.7 s; `final/`).

What it means, in short: on this card the library is correct wherever the Mac's tests look, but a discrete card's
memory and bus change the design inputs a Mac never measured. One card holds one polar-table process, six `match`
or `pose` parts and never twelve; what fills it is MLX's cache more than the arrays. A whole accumulator crossing the
bus each pass costs thirty times what it costs on the M5. Two of the five kept kernels do not reach 1.30 on this
card. The record stands as the first visit's. The visit is committed on `main`, rebased onto `db9466a` (Hans,
2026-12-04: no branch), and a short addendum was run at the new `HEAD` (the report's section 12).

### The third visit (2026-12-07, `fwl-c143206`, base `2f474dc` on `main`; the M2 at work beside it)

Written at the end of the visit; the report is
[`completed/mlxf_cuda_blackwell_report_3.md`](../completed/mlxf_cuda_blackwell_report_3.md) and holds the numbers,
the findings and the open items. Evidence: `$HOME/mlxf_evidence/cuda_blackwell/2026-12-07_visit3/` (`SUMMARY.txt`,
each step's log, `check/` and `rows/` the sessions' directories, `after/` what ran after the command,
`commands.txt` every command), packed as `2026-12-07_visit3.tar.gz` beside it. The visit was one command,
`scripts/work_visit.sh` (decision 30), from 00:20 to 02:24; the judged screen ran after it.

Files changed: `src/test/toys/polar/mlxf_toy_eul_prob_tab_tester.f90` (the judged screen's gate, class (c));
this entry; the report. `2f474dc` (Hans's commit before the visit) held the map path's layout 2 on x86-64's CPU
device to the maps' cap.

- **Decision 30 (a)**: `./compile_clean.sh` in a bare shell, 207 s, 0 warnings, its gate 15 of 15. Decision 25's
  check is met.
- **Decision 31**: 28 steps ok, `reproject`'s agreement failed by one section as expected (2.975e-05 against
  2.903e-05, the second visit's value), E6's split skipped (no
  E3 in the tier). The gate 139.0 s against the 60 s budget (`eul_prob_tab` 64.6 s of it). E6: K1 1.302, K2 2.007,
  K3 1.098, K5 1.899.
- **Decision 32**: the fetched build passed both ways without a warning; mlx-c found through the package with no
  `MLXC_ROOT` (the second visit's item 7 answered); the parent's program loads the site's GCC 15.2 runtime.
- **Decision 33**: `polar_shiftmap`, `eul_prob_tab`, `pftc_shsrch_grad_device` pass on the card;
  `eul_prob_tab_screen_judged` skipped (it asked for Metal), changed to ask for a GPU and run after the visit: both
  grids admitted with the M5's counts. The sweep's six cells ran; the brackets found 2 parts on the window and 3 on
  the disk (the guard refused more: a part's share of the card 17.4 GB under `joint_rows`, 16.2 under `map_rows`).
- **Decision 34** (on the M2, the same night at the same commit, `scripts/work_visit.sh`; read on the M5 from its
  archive): `./compile_clean.sh`, `./compile_debug.sh` and `scripts/release_gate.sh` passed, nothing failed.
- **Decision 35**: the report; nothing committed by the session.

What it means, in short: the rows' forms are correct on the card and the fastest measured there (`joint_rows` 9.71 s
a pass on the window, `map_rows` 10.1 s on the disk), but each part holds 11 to 17 GB of the card, so the card takes
two or three parts and the host's searches run on 16 or 24 of its 96 cores. On NVIDIA, memory per part decides the
throughput (Hans, 2026-12-07: memory management must be dealt with correctly, or performance is lost on the NVIDIA
chips): rank 4 should size its tiles and cap MLX's cache from a part's budget of the card.

At the read on the M5 (the two archives; Hans: "Fix it now"): the visit's gate change is the one in the tree, and
rule `devquery` now counts `mlx_metal_is_available` in test code outside `mlxf_test_utils` against a ledger of two
(the device tester, which tests the query; the guard table's Metal-only members in `test/mlxf_test_exec.f90`), with
a planted call as its self-test; the old gate planted back into the tester fails it. Built on a copy of the M5's
working tree beside the checked-construction batch: `./compile_debug.sh` and `./compile_clean.sh -DMLXF_WERROR=ON`,
no compiler warning, the static gate and the fast gate 15 of 15 in each; `eul_prob_tab_screen_judged` 10 of 10 in
each (both grids admitted, as before on Metal), `eul_prob_tab` 477 of 477. The report is the visit's, written on
the card, with what the read added (the M2's gates, the rule, the evidence's further numbers).

Hans's rulings after the read (2026-12-07): **the guard stays as it is** (it predicts from a part's share of the
card, and was within 4 % at every count it admitted; the second visit's item 4 is closed), and **`eul_prob_tab`'s
replay of the map path is trimmed in the gate**: the gate replays every layout on every device on the family's
first seed, and the named-only sub-suite `eul_prob_tab_map_path_seeds` replays them on the other two (the card's
`rows` step runs it). On the M5 in Release the gate's part went from 20.4 to 6.7 s, the named-only part 13.2 s,
207 and 270 checks, the 477 of before. On the card the replay was nearly all of the suite's 64.6 s, so the gate
should drop by about 43 s, to about 96 s, still above its 60 s budget (*inferred*; `polarft_objfun`, 33.4 s there,
is the next largest).

Hans's third ruling (2026-12-07): **`reproject`'s one sample is recorded apart** ("Record it apart"; the second
visit's item 3). At `size=small` one GPU sample of 6,907,962 lies 2.5 % past the gate frozen on Metal (2.975e-05
against 2.903e-05), the same to three digits at both visits; the graph gather gives it too (2.972e-05), so it is
rounding upstream of the gather, and the projector's own fixture passes on the card under Metal's value. The
workflow has one seed, so decision 6 cannot freeze a CUDA value, and no toy is added for one (roadmap decision
22). The test stays as it is and keeps failing on CUDA; the test library's `CUDA_EXPECTED` stays closed to it
(defects of MLX only). `scripts/cuda_session.sh` writes the `agree` step's status as `apart` when reproject's
agreement fails by that one GPU sample alone at an error no larger than 2.975e-05; two samples, a larger error,
another failed assertion or the routes' mutual bound still fail the step (shown on the card's log and four
altered copies).
