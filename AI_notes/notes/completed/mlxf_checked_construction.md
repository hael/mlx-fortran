# Construction errors as statuses for the first seam (C7)

Status, 2026-12-07, later the same day: **delivered, read and committed; moved to `completed/`.** The run ended
with all four phases done, the controller rebuilt its diff from scratch, and the maintainer committed it as
"Construction errors as statuses for the first seam (C7): mlx_from_checked, the start recipe, the toy
calculator's new (run mlxf_checked_construction, rank 2u)". The report is
[`mlxf_checked_construction_report.md`](mlxf_checked_construction_report.md). The failure the run recorded as
the base's own (`unit_kernels device=cpu`, suite `hybrid_cycle`) was fixed in the same commit, and rule
`devrestore` now checks its cause. Still owed: the measurements on a CUDA card that the report lists.

Earlier status, 2026-12-07: **ruled and launched** as run `mlxf_checked_construction` on the M5 Ultra. Hans, asked
"Launch the C7 run (rank 2u) on the M5 once you have committed this?" after the housekeeping of that day:
"Launch C7". Decisions 3 to 9 stand as written; decision 9's form is the `arun` run. Roadmap rank 2u. Drafted on
2026-12-06 in the M5 session because rank 4's plan made it due (roadmap decision 25).
Base: `f3e3795` on `main` ("Housekeeping after the removal: seven delivered plans to completed/, index and
roadmap current, six unused names and one unread key deleted"), written here at the launch; it holds rank 2s
(`46d2279`). Section 1's counts were taken again at it and hold: 35 procedures, 40 uploads. Supersedes:
none; it takes up item C7 of [`mlxf_user_hardening.md`](../planned/mlxf_user_hardening.md) (designed, prototyped and
deferred on 2026-11-26).
Depends on: the prototype of design A (validated: yes on the M5's GPU, in scratch only, for one operation);
the first seam's list of calls (validated: yes as a list of imports at the base, section 1; no as the list SIMPLE
will call, which its plan `mlx_backend_polar_matching.md` fixes when it pins this repository); a CUDA card
(validated: no; the work site's list).
Integration owner: `mlxf_transfer` (data movement) and `mlxf_error`; the user module `mlxf` re-exports.
Queue: rank 2s (`mlxf_map_device_removal.md`) edited toy files and none of the library's; it ran first on the
M5 and is in the base, so this plan's toy edit (decision 8) is made on its result. Rank 4's measuring phases
do not wait for this plan. What waits for it, since Hans's ruling of the key on 2026-12-06 (roadmap decision
26): under `mlx=auto` a SIMPLE part whose GPU is there but whose device state cannot be built takes the CPU
route. A node with no GPU at all needs only decision 7's recipe.

## 1. Why

Any MLX error while a graph is built stops the process with status 86; only evaluation, copy-out, files, the
`apply` of closures and kernels, devices and memory limits return a status (binding contract, section 6). The
prototype of 2026-11-26 *measured* on the M5's GPU that a checked form of one operation returns status 1, leaves
no live handle and leaves the library usable. The modes note's decision 10 (ruled) asks for checked forms "for
the procedures the first seam calls" before the first class is integrated, so that a SIMPLE part that cannot get
its GPU or its memory can report it instead of dying. The first seam is now named: the five device files and four
glue files that SIMPLE's plan transcribes (`mlxf_toy_polarft_workspace.f90` with `_lifecycle`, `_score`, `_tail`
and `_shiftrows`; `mlxf_toy_polarft_core_mlx.f90`, `_memo_mlx`, `_block_mlx` and `_shiftmap_mlx`) import 35
procedures of `mlxf` and the operators of `mlx_array` (*counted* at the base: `mlx_from`, `mlx_to`, `mlx_eval`,
`mlx_async_eval`, `mlx_compile`, `mlx_zeros`, `mlx_slice`, `mlx_slice_update`, `mlx_concatenate`, `mlx_fft`,
`mlx_rfft`, `mlx_ifft`, `mlx_irfft`, `mlx_permute`, `reshape`, `conjg`, `real`, `aimag`, `cmplx`, `matmul`,
`merge`, `minval`, `minloc`, `maxloc`, `maxval`, `sum`, `max`, `exp`, `sqrt`, `mlx_cumsum`, `mlx_take`,
`mlx_take_along_dim`, `mlx_isnan`, `mlx_default_device`, `mlx_last_error`), with 40 uploads by `mlx_from`. A
checked twin of each would be a second public surface of thirty procedures, which the hardening run's ruling
excluded. What is not known, and decides the size of this plan: which of those calls can fail for a reason
that is not a programming error, and whether such a failure arrives when the graph is built (a stop) or when
it is evaluated (already a status). MLX builds lazily, so the expectation is that only the calls that allocate
at once can: the uploads. Phase 0 measures it.

## 2. Contract

- The operators and every existing procedure keep their behaviour, their fail-fast contract and their bytes: the
  toys' identity set is the base's, and no existing public name changes.
- No global error mode and no scope in which construction errors are collected (the hardening run's ruling).
- A checked form is a subroutine with an explicit result and a required `status`, at most five dummies. On
  failure the result keeps what it held (a fresh one stays empty), the inputs are untouched, no partial node
  exists, `status` is nonzero, and `mlx_last_error()` and `mlx_last_error_class()` describe the failure. An
  empty result passed on to an ordinary operator stops, as every empty array does.
- A programming error (a shape, a dtype, an index) keeps stopping. The checked forms are for what a correct
  program cannot rule out: memory, the device, a kernel the driver will not compile.
- A procedure C++ calls never stops; a checked form inside a callback returns its status to the callback.
- A new public name is recorded as the API compatibility policy and the parity rules ask.

## 3. Decisions and rulings

Ruled:

1. (2026-11-29, Hans, the modes note's decision 10, ruled as recommended) C7 is planned before the first class
   is integrated, for the procedures the first seam calls: checked forms with an explicit status, the existing
   operators unchanged.
2. (2026-11-26, ruling R0 of the hardening run, and its decision at the design: "no global error mode") The
   form is design A's checked procedure with the failure contract of section 2.

Ruled on 2026-12-07 (Hans: "Launch C7"), as recommended:

3. **The set is found by measurement.** A checked form is added only for a call of section 1's list that
   Phase 0 shows stopping while the graph is built under a condition of decision 4. The others stay as they are.
4. **The conditions forced in Phase 0,** on the M5's GPU and on MLX's CPU device: (a) an upload whose bytes
   exceed the device's `max_buffer_length`; (b) uploads and the seam's graphs under a memory limit set below
   their need (`mlx_set_memory_limit`), with the cache limit at zero; (c) the GPU selected in a process linked
   with the checkout's CPU-only MLX (`.deps/install-cpu`); (d) a custom kernel whose source has a planted
   error. For each call and condition: a stop while building, a status at evaluation or application, or no
   error at all (the contract warns that unified memory can page instead of failing). On CUDA the same four,
   with (b) as a card whose memory another process holds: the work site's list, not this run's.
5. **A bound on the set.** If Phase 0's set is more than 8 procedures the run stops for a ruling: the premise of
   a small set has failed and design A is no longer the obvious answer.
6. **Names.** `mlx_<name>_checked(..., r, status)`; for the uploads `mlx_from_checked(x, a, status)`, one generic
   over the transfer kinds `mlx_from` has.
7. **The start of a consumer is a recipe, not a procedure:** whether this process can use the GPU is composed
   of public checked calls (`mlx_device_count`, a checked evaluation of a small product on the GPU, a kernel's
   checked `apply`). It goes into `test/consumer/mlxf_example_errors.f90` and the how-to for SIMPLE. A library
   procedure is added only if Phase 0 shows a step that cannot be composed.
8. **The toy calculator's device state adopts the forms at its construction only:** the three uploads of
   `mlxf_toy_polarft_workspace_lifecycle.f90`, whose `new` already returns a status that today cannot report a
   failed upload. The 37 uploads of a block's and a screen's tiles keep stopping: a step that has started does
   not change route (SIMPLE's plan, decision 22). This edits an existing toy; it adds none.
9. **Machine and form of the work.** The M5, after rank 2s's result is committed; an `arun` run, or the session
   if Phase 0's set is at most 3 procedures. (At the launch: the `arun` run, whatever the size of the set.)
10. (2026-12-07, the controller at the launch, open to the review) **No probe fills the machine.** The
    maintainer works on the M5 while the run runs. Every probe of Phase 0 is a child process under a watchdog
    that ends it above 16 GiB of resident memory (*chosen*: a sixth of the machine's 96 GiB). The array of
    condition (a) is allocated and never written by the probe, and (a) is run only where the allocator has a
    `max_buffer_length` to refuse it at once; the limit of condition (b) is set low against small arrays,
    never met by filling memory. A condition that could only be forced by filling memory is recorded as not
    forced, with the reason. The same holds for every test and guard the run adds, on every backend: the
    hosted CI's Linux runners (the CPU-only MLX, 16 GB) and the cards run the same suites, so a check whose
    condition is refused at once only on Metal runs there and reports itself as not run elsewhere, by name,
    and none holds more than 1 GiB resident (*chosen*).

Defaults taken without a question: the file name of this note; the suite's name `checked_construction`; the
guards' names.

## 4. Not in this plan

- Design B's validators (broadcast, section, device): they predict programming errors, which stay stops.
- A fall-back in SIMPLE: its plan's decision 22 is reserved for the maintainer; this plan gives it what it
  needs from the library and nothing in SIMPLE is edited.
- Checked forms of the tiles' uploads or of any operator; a global mode; host printing; logical helpers.
- CUDA runs. Any new toy or oracle.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement, scratch only | the base builds; the table of decision 4 written before any edit |
| 1 | additive (new public names; existing paths untouched) | Debug and Release with warnings as errors; the static gate (rules `entry`, `parity`, `apicompat`, `docex`); `unit_array`, `unit_core` and the new suite on both devices; the guards; the toys' identity set byte for byte |
| 2 | identical for the toys' results (a failure path added) | the same; the toy calculator's areas; `scripts/check_install.sh` with the example |
| 3 | docs | the static gate |

## 6. Acceptance

- Phase 0's table is complete: every call of section 1's list against every condition of decision 4 on both
  devices, each cell one of the three outcomes with its message and error class.
- For each form added: under the condition that stopped its unchecked twin, `status` is nonzero, the result is
  as section 2 says, `mlx_live_count()` is what it was before the call, the next small evaluation on the same
  device succeeds, and the error class is `%memory`, `%unsupported` or `%mlx` as Phase 0 recorded (exact, from
  the measurement; frozen at Phase 0's exit). Without the condition its result equals the unchecked twin's bit
  for bit.
- A guard for each: the unchecked twin under the same condition still stops with status 86 (the plant: the
  guard fails if the twin is made to return).
- The toy calculator's `new` on the MLX backend under condition (a) or (b), whichever Phase 0 found to fail at
  an upload, returns a nonzero status with the message, holds no live handle, and the same process then scores
  the block on the host backend with the base's bytes.
- No evaluation is added by a checked form (`mlx_built_since_eval` unchanged against the twin).
- Reported, not gated: what on a Mac does not fail at all (paging), with the memory counters beside it; the
  cost of a checked upload against `mlx_from` (expected nil, *guessed*).

## 7. Common rules and stop conditions

No public name beyond the set and decision 6's spelling. No tolerance or guard relaxed. A file-table row before
an edit outside it. Formatters and the static gate on every touched file; zero warnings in both builds. Phase
0's probes run one at a time under decision 10's watchdog, with the limits restored after each. The run never
commits.

Stops: decision 5's bound; a condition of decision 4 that cannot be forced on the M5 after two attempts (it is
recorded as not forced and the run goes on, unless it is the only one that would have produced a set); a checked
form that needs a change to an existing procedure's interface; the identity set differing; a file outside the
table.
Not stops: an empty set. If nothing stops while building under the four conditions, Phase 1 adds no name, the
report says that the seam's failures all arrive as statuses already, and Phases 2 and 3 write the recipe and
the record.
Gates no ruling may waive: the identity set; the guards; both builds with warnings as errors.

## 8. Phases

- **Phase 0, what fails where.** In scratch, with the base's library: a driver per condition of decision 4
  that walks section 1's list (each call on arrays of the seam's shapes) and the toy calculator's `new`, a
  block and a screen at the fixture's size. Which calls take a `status` today, from the API reference.
  Exit: the table of section 6; the set frozen; decision 5 evaluated.
- **Phase 1, the forms** (if the set is not empty). In `mlxf_transfer` for the uploads, beside their twins;
  re-exported by `mlxf`; a suite `checked_construction` and the guards; the API names' list, the API reference,
  the contract's section 6, the quickstart's limits.
  Exit: section 6's second, third and fifth items; section 5's gates.
- **Phase 2, the recipe and the toy's construction.** The start probe in `mlxf_example_errors.f90` and
  `how2use_from_simple.md`; decision 8's edit and its test.
  Exit: section 6's fourth item; the install check runs the example on both builds.
- **Phase 3, the record.** The report with "For SIMPLE" (what its seam calls at the calculator's `new`, what
  still stops and why, the recipe, the CUDA list); a question for the MLX team only if Phase 0 found a failure
  the library cannot learn of; the roadmap, the history, the index.
  Exit: the report written.

### File table

| File | What | Phases |
| --- | --- | --- |
| `src/core/array/mlxf_transfer.f90`, `src/core/array/mlxf_transfer_copy.f90`, `src/core/array/mlxf_array_tester.f90` | the checked uploads and their tests beside the twins' | 1 |
| `src/core/array/mlxf_transfer_upload.f90` | new: the uploads' submodule, `mlx_from` moved unchanged from `mlxf_transfer_copy.f90` with its checked form beside it (the size rule's 1,000 lines a file; reason in Progress, Phase 1) | 1 |
| `src/core/ops/*.f90`, `src/core/fft/*.f90`, `src/core/linalg/*.f90` | a checked form of a call Phase 0 put in the set, if any | 1 |
| `src/core/runtime/mlxf_error.f90` | an error class or helper, if needed | 1 |
| `src/core/mlxf.f90` | the re-export | 1 |
| `src/core/runtime/mlxf_error_tester.f90`, `src/test/framework/mlxf_test_registry.f90` | the suite and the guards | 1, 2 |
| `test/CMakeLists.txt`, `test/mlxf_test_exec.f90` | a guard group's entry and its budget, if the guards need one | 1 |
| `scripts/check_test_registry.py` | the guard table's vocabulary of needs gains `'mtl'` (a GPU on Metal), for a guard whose condition only Metal's allocator refuses at once (reason in Progress, Phase 1); the check stays as strict | 1 |
| `test/consumer/mlxf_api_names.f90`, `scripts/mlxc_parity.txt` (if needed) | the names | 1 |
| `README.md`, `docs/reference/api_by_area.md`, `docs/release_notes/0.1.0.md`, `AI_notes/policies/api_compatibility_policy.md` | a new name where the public names are listed for people, if one is added | 1 |
| `scripts/check_rules.py` | a ledger of an existing rule that a new name must enter (rules `entry`, `docex`), if the static gate asks; no rule is relaxed | 1 |
| `test/consumer/mlxf_example_errors.f90` | the start probe | 2 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_lifecycle.f90`, `src/test/toys/polar/mlxf_toy_polarft_calc_tester.f90` (or the tester that owns `new`, added here before its edit) | decision 8 and its test | 2 |
| `scripts/toy_seam.txt`, `scripts/toy_mirror.txt` | a line the rules `seam` and `mirror` ask for after decision 8's edit, if any | 2 |
| `docs/reference/binding_contract.md`, `docs/reference/api_reference.md` (generated), `docs/guides/quickstart.md`, `docs/guides/use_from_simple.md` | the contract, the reference, the limits, the recipe | 1, 2 |
| `docs/algorithms/01_lifetime_and_errors.md` | the page for people: which errors are statuses, in plain language | 2, 3 |
| `AI_notes/notes/planned/apple_questions.md` | a question, if Phase 0 finds one | 3 |
| `AI_notes/notes/completed/mlxf_checked_construction.md` | Progress | each |
| `AI_notes/notes/completed/mlxf_checked_construction_report.md` | new: the report | 3 |
| `AI_notes/notes/planned/mlxf_roadmap.md`, `AI_notes/notes/README.md`, `AI_notes/history/2026-12.md` | the records | 3 |
| `AI_notes/specification/code_base_map.md` | written by its generator when a file is added or a description changes | 1, 2, 3 |

## Progress

(one entry per phase, written by the run)

### 2026-12-07, 10:32 to 11:15 EST: Phase 0, what fails where (run `mlxf_checked_construction`, Claude)

Machine: the M5 Ultra (macOS 27.2.1, 30 cores, 96 GiB), Homebrew gfortran 16.2.0, CMake 4.5.1, MLX 0.32.4,
mlx-c 0.8.0, FFTW 3.3.11; load averages 1.3 to 2.9 during the phase (*read*, `uptime`, beside each record).
Records: `K` below is `/Users/hael/agent_runs/mlxf_checked_construction/scratch/keep`; every file under
`K/records` is listed with its SHA-256 in `K/records/SHA256SUMS.txt`.

**The base.** The copy's HEAD is `f3e379547767911081a52d3828259361f19e0eb2` and `git status` lists one
modified file, this plan (*read*): the base is the rulings'. The repository changed in this phase only in this
file (its phase-start text: `K/phase_start/0/`). Rulings applied here for the first time: the base as above;
decision 10 (the watchdog and the bounds, below); "a cell a condition cannot reach" (the table's "not reachable");
the identity set as the phase notes define it.

**Builds and gates** (*measured*; `K/records/logs/build_base.log`, `gate_base.log`): Debug and Release in
hand-configured trees with `MLXF_WERROR=ON`, no warning; the static gate "check_tree: passed"; the fast gate 15 of
15 entries in both builds, 64 s in Debug (CTest's real time 52.17 s) and 46 s in Release (35.03 s). The guard
group `object_contracts`: 46 members stopped with status 86 in both builds. The base's Release executable:
`K/exe/mlxf_test_exec_base_release`, SHA-256 `217b4cdd131c63183dd49b0ff524cc368abbfba2956d36c1058dd9aa44ba5982`.

Assertions evaluated by unit area and device (*measured*, `K/records/base_counts/counts.txt`; all passed except
where said):

| area | Debug cpu | Debug gpu | Debug all | Release cpu | Release gpu | Release all |
| --- | --- | --- | --- | --- | --- | --- |
| core | 234 | 234 | 267 to 269 | 234 | 234 | 267 to 269 |
| array | 138 | 135 | 262 | 138 | 135 | 262 |
| ops | 2,001 | 1,519 | 3,518 | 2,001 | 1,519 | 3,518 |
| linalg | 444 | 284 | 724 | 444 | 284 | 724 |
| fft | 169 | 162 | 264 | 169 | 162 | 264 |
| compile | 34 | 34 | 67 | 34 | 34 | 67 |
| transforms | 243 | 148 | 389 | 243 | 148 | 389 |
| fast | 47 | 108 | 153 | 47 | 108 | 153 |
| random | 248 | 246 | 494 | 248 | 246 | 494 |
| io | 783 | 728 | 1,475 | 783 | 728 | 1,475 |
| distributed | 28 | 28 | 55 | 28 | 28 | 55 |
| kernels | 4,180 (1 failed) | 5,446 | 7,446 | 4,180 (1 failed) | 5,446 | 7,446 |

Two things the base shows that are not this run's:

- `core` with `device=all` gave 267, 268 and 269 on the same executable: the registry suite adds one assertion a
  device only when MLX's allocator reuses a freed address ("the freed address was reused by a new object: T"),
  as the release-hardening, safeguards and catch-up runs recorded before.
- `test=unit_kernels device=cpu` fails one assertion of 4,180 in both builds: suite `hybrid_cycle`, "gpu: the
  chains are made: ... cartft_calc%set_eval_form: refused: the fused form runs on the GPU only" (a GPU chain asked
  for while `device=cpu` restricts the session). `device=gpu` and `device=all` pass, and the gate runs
  `device=all`. Nothing of this run touches it; it goes to the report as left open.

**The identity set** (`K/records/scripts/identity.sh`, SHA-256
`443035804fac8de497d73f89b23bb2cf287f7c3dffcfbff5d760bbff486d898a`; the two recordings
`K/records/identity_base/identity_r1.txt` and `identity_r2.txt`, both SHA-256
`d318d00fc719c565769e7e62eb791cee4eb532185464af0c8710a10d19208686`): 27 lines, recorded twice on the base's Release
executable, equal line for line (`IDENTITY_TWICE_EQUAL`, `K/records/logs/identity_base.log`). It holds the result,
the groups and the assertion counts of the 12 unit areas with `device=all`; the same of the nine sub-suites of
`unit_kernels` whose names start with `polar` (`polarft_calc` 339, `polar_shiftmap` 773, `polar_shiftmap_accuracy`
126, `polarft_tail` 55, `polarft_host` 64, `polarft_objfun` 207, `polarft_cont_calc` 75, `polarft_cont_device`
146, `polarft_cont_fused` 63); and the six digests of `bench_polar_table suite=maps` (case 2500_1, part 1 of 8, one
pass, 10 threads; inputs copied to `K/records/inputs`): window `89588064E2CBFA6F` (host, fb), `283CF409C1A27E47`
(gpu, rows), `99FD1EA3069C8F34` (cpu, rows); screen `1924B181A63037D4`, `F3A0FB107B1AF1C8`, `0AB7C67F8CD261C4`. No
line was added beyond the phase notes' list.

*Decision taken under delegation, for the maintainer's eye.* The first draft of the script compared `unit_core`'s
raw total, and its two recordings differed in that one line (269 against 268; kept in
`K/records/identity_first_draft_unmasked`). The phase notes call two differing recordings a stop. The cause is
the address-reuse check above, which the repository's earlier runs already compare around ("`core`'s counts are
compared less the conditional address-reuse check, which is MLX's allocation and not the library's"). The script
was therefore corrected before it was frozen: each count is written less the address-reuse checks that ran
(`unit_core`: 267), the raw totals go to `identity_raw_r<r>.txt`, which is not compared, and the set was recorded
twice again with the final script; those two are equal. The other 26 lines were equal in the first draft too. If
the maintainer reads the phase notes' stop as covering this line, Phase 0's result below does not depend on it.

**The probes.** The per-call probe is a consumer program built against the base's installed library
(`K/records/probes/src/c7_probe.f90`, one call, one condition and one device a process). The calculator's probe is
a scratch copy of the source tree with a probe entry in its test executable (its difference from the base:
`K/records/probes/src/src_probe.diff`): the calculator tester's fixture fed, `memoize_refs` (the workspace's
`new`), a block scored, with the compiled and the fused tail; and the shift-map tester's fixture with the screen's
maps of rows. Shapes are the seam's at the testers' fixtures (pftsz 32, nk 10, rt 3, bt 4, 3 tiles). The driver is
`K/records/scripts/run_probes.sh`, the outputs `K/records/probes/<condition>/*.out`, their classification
`K/records/probes/cells.tsv` (by `scripts/table.py`) and `calculator_cells.txt`. A control without a condition ran
first: 92 processes, no error.

*The watchdog* (`K/records/scripts/watchdog.py`, log `K/records/watchdog/watchdog.log`): one child, its resident
size and physical footprint read about 20 times a second, ended above the bound or when swap in use grows by
more than 1 GiB. Shown once at 1 GiB against a child touching 2 GiB: ended at 1,026 MiB (*measured*, the log's
first line). Every probe then ran under it at 16 GiB, one at a time: none was ended, swap in use stayed at
921.75 MiB before and after every condition (*read*, `swap.txt` beside each condition), and the largest footprint
sampled was 223.2 MiB, the largest resident size 28.1 MiB (*measured*; the probes last 0.06 to 1.2 s).

*Which calls take a `status` today* (*read*, `docs/reference/api_reference.md`): of section 1's 35, three:
`mlx_to(y, a, [status])`, `mlx_eval(a|arrays, [status])` and `mlx_async_eval(a|arrays, [status])`. The other 32
are functions without one (`mlx_default_device` and `mlx_last_error` are inquiries). Beside the list, and used
by the seam: `mlx_function%apply` and `mlx_custom_kernel%new` and `%apply` take a status, and so does
`mlx_set_default_device`.

*How each condition was forced.*

- (a) `max_buffer_length` is 62,620,631,040 B on the M5 (*read*, `mlx_device_info_size`); the Metal allocator
  serves both devices. One host array of 1,048,576 by 14,930 float32 or int32 (by 7,465 complex), 62,620,958,720
  B, allocated and never written, uploaded once per array kind the seam uploads (real32, complex64, int32). The
  first attempt used a rank-1 array and met the library's own refusal of "a dimension above 2**31 - 1" instead
  (kept in `probes/a_attempt1_rank1`); the second is the one recorded. With the CPU-only MLX the allocator names
  no maximum (-1): not forced there, and not run.
- (b) `mlx_set_cache_limit(0)` and `mlx_set_memory_limit(1024)` before the first array; the operands are 3 to 95
  KB. Run also with the CPU-only MLX, as a supplement (`probes/b_cpuonly`).
- (c) the same programs linked with `/Users/hael/src/mlx-fortran/.deps/install-cpu`, the GPU asked for with
  `mlx_set_default_device(MLX_DEVICES%gpu, status)`.
- (d) every real and complex operand of the call is the output of a custom kernel whose source uses an
  undeclared identifier; in the calculator, the same statement planted in the fused tail's source.

**The table** (*measured*; every call of section 1 against every condition, on the GPU and on MLX's CPU device;
where the two devices agree the cell says so once). "stop": the process ends with status 86 while the graph is
built. "status at evaluation": the call builds, and the checked evaluation of its result returns 1. "none": no
error at all. "n/r": not reachable, with the reason.

| Calls | (a) beyond the maximum buffer | (b) limit below the need | (c) GPU asked of a CPU-only MLX | (d) kernel that does not compile |
| --- | --- | --- | --- | --- |
| `mlx_from` of an array (real32, complex64, int32) | **stop**, both devices: `mlxf: mlx_from: [metal::malloc] Attempting to allocate 62620958720 bytes which is greater than the maximum allowed buffer size of 62620631040 bytes.` | none | see (c) below | n/r: an upload has no operand; it uploads |
| `mlx_from` of a scalar (real32, int32) | n/r: a scalar cannot exceed the maximum | none | see (c) below | n/r, as above |
| `mlx_zeros` | builds; status 1 at evaluation, class `%memory` (3), the same `[metal::malloc]` message, both devices (supplement: a lazy array of that size) | none | see (c) below | n/r: no operand |
| `mlx_eval` | status 1, `%memory`, both devices (of the lazy array) | none | see (c) below | GPU: status 1, class `%mlx` (1): `[metal::Device] Unable to build metal library from source`, then the compiler's message; CPU: n/r (1) |
| `mlx_async_eval` | status 1, `%memory`, returned by the call itself, both devices | none | see (c) below | GPU: status 1, `%mlx`, returned by the call itself; CPU: n/r (1) |
| `mlx_to` | n/r: the array it would copy cannot be evaluated (the row above) | none | see (c) below | GPU: status 1, `%mlx`; CPU: n/r (1) |
| `mlx_compile` (and the compiled function's `apply`) | n/r: takes no host data | none | see (c) below | GPU: compiles and applies with status 0; status 1, `%mlx`, at evaluation; CPU: n/r (1) |
| `mlx_slice`, `mlx_slice_update`, `mlx_concatenate`, `mlx_fft`, `mlx_rfft`, `mlx_ifft`, `mlx_irfft`, `mlx_permute`, `reshape`, `conjg`, `real`, `aimag`, `cmplx`, `matmul`, `merge`, `minval`, `minloc`, `maxloc`, `maxval`, `sum`, `max`, `exp`, `sqrt`, `mlx_cumsum`, `mlx_take`, `mlx_take_along_dim`, `mlx_isnan` (27) | n/r: they take no host data | none | see (c) below | GPU: none while building; status 1, `%mlx`, at evaluation; CPU: n/r (1) |
| `mlx_default_device`, `mlx_last_error` | n/r: no array | none | none | n/r: no array |

(1) On the CPU device the kernel's `apply` is refused with status 1, class `%mlx`, "[metal_kernel] Only supports
the GPU.", so no operand exists downstream of it.

(c), for every call: with the CPU-only MLX `mlx_metal_is_available()` is false and
`mlx_device_count(MLX_DEVICES%gpu)` is 0. `mlx_set_default_device(MLX_DEVICES%gpu, status)` returns 1, class
`%mlx` (1), "[set_default_device] Cannot set gpu device without gpu backend.", and the default device stays the
CPU; without `status` the same call stops with 86 (it is a device call, whose checked form exists). No call of
the list is therefore reached with the GPU as its device (n/r), and all 35 run on the CPU device with no error.
A kernel there: `new` returns 0, `apply` returns 1, `%mlx`, "[metal_kernel] No Metal back-end.".

(b), for every call: the limit is accepted (status 0, `mlx_memory_limit()` then 1,024) and nothing fails, on
either device and with either MLX. The counters beside it (*measured*): after the `matmul` walk the active memory
is 116,068 B and the peak the same on the GPU (116,048 B active on the CPU device; 112,784 B with the CPU-only
MLX); the calculator's `new` and block end with 197,220 B active and a peak of 581,140 B, the screen with a peak
of 284,788 B, the results equal to the control's. The limit is a guideline on both allocators, as the contract's
section 8 says.

*The toy calculator* (`calculator_cells.txt`):

| Step | (a) | (b) | (c) | (d) |
| --- | --- | --- | --- | --- |
| `new` (`memoize_refs`) | not forced: its tiles would have to pass 58.3 GiB, and the calculator writes its staging, which fills memory (decision 10) | none, both devices and both tails | GPU refused at the selection; on the CPU device none; the fused tail asked for: refused by the toy with its message ("the fused tail (metal) runs on the GPU only") | none: the kernel is built, not compiled, at `new` |
| a block | not forced | none | none on the CPU device | compiled tail: none. Fused tail on the GPU: **the process stops with 86 in the toy's own `mlx_async_eval`**, called without `status` (`mlxf: mlx_async_eval: [metal::Device] Unable to build metal library from source`) |
| a screen (maps of rows) | not forced | none | none on the CPU device | none (no kernel in the rows' path) |

**The set.** One procedure: **`mlx_from`**, under condition (a), on both devices, for each array kind measured
(real32, complex64, int32); it is the only call of the list that stops while a graph is built under a condition
a correct program cannot rule out. Phase 1 adds `mlx_from_checked(x, a, status)`, one generic over the transfer
kinds `mlx_from` has (decision 6), and nothing else. Its error class is frozen here for Phase 1's tests:
**`%memory`** (3), the class the library gives the same `[metal::malloc]` message at evaluation (*measured* there;
the stop prints the message and no class, and the classification is by message).

**Decision 5.** The set has 1 procedure, against a bound of 8: no stop. The expectation of section 1 holds: MLX
builds lazily, and only the call that allocates at once can fail at construction.

**Where every other failure arrives** (already a status): a buffer beyond the maximum that is computed, not
uploaded, at `mlx_eval`, `mlx_async_eval` or `mlx_to` with class `%memory`; a kernel that does not compile, at the
first evaluation of anything downstream of it, class `%mlx`, with the compiler's message; a GPU that is not
there, at `mlx_set_default_device(..., status)`, or earlier at `mlx_device_count`; a memory limit, nowhere.

**Decisions taken under delegation.** (P0-a) the identity script's counts less the address-reuse checks, as
described above. (P0-b) "the fixture's size" is read as the calculator and shift-map testers' fixtures, which the
fast gate runs; the identity set's benchmark case was not probed under the conditions. (P0-c) the watchdog ends
a child on its physical footprint as well as its resident size, since Metal's buffers count in the first. (P0-d)
supplementary rows beside the list, each cheap and in a process of its own: a lazy array beyond the maximum,
a kernel that compiles, the selection without a status, and condition (b) on the CPU-only MLX.

**For the next phases, found here.**

- Phase 1: condition (a) is refused at once only where the allocator names a maximum (Metal). The probe holds
  nothing resident (the array is never written), so a test of the checked form and its guard stay far below 1
  GiB resident on Metal; they reserve 58.3 GiB of address space. On the CPU-only MLX and on a card the condition
  cannot be forced within decision 10: the form is tested there without it, and says so by name.
- Phase 2, acceptance item 4 (the calculator's `new` under (a) or (b) returns a status): (b) fails nothing and
  (a) cannot be forced on the calculator's own tiles without writing more than 58.3 GiB. As measured, the item
  cannot be met through the calculator's real uploads on this machine within decision 10. The phase has to say
  how it is met (a failure of the checked upload injected in the test, for instance) or record it as not forced;
  that is the maintainer's to rule if the phase cannot settle it inside its files.
- For the report's "For SIMPLE": under (d) a started block with the fused tail stops in the toy's unchecked
  `mlx_async_eval` (`mlxf_toy_polarft_workspace_score.f90`, the submissions at lines 142 to 158, 458 and 472, and
  `mlx_eval(arrays)` at 187). The status exists in the library; the toy does not take it, and decision 8 leaves a
  started step as it is.
- The classes: the refused GPU selection and both kernel refusals are `%mlx`, not `%unsupported`; a consumer
  that tells "no GPU" from other errors reads `mlx_device_count`, not the class.

**Exit.** The table of section 6: written above, complete (35 calls, four conditions, both devices; each cell a
stop, a status, none or not reachable). The set: frozen, `mlx_from`, class `%memory`. Decision 5: evaluated, 1
of at most 8. Section 5's gate for this phase: the base builds; the table was written before any edit (the
repository's only change is this entry).

**What it means, in short.** Of the 35 procedures the first seam calls, exactly one can stop the process while a
graph is built for a reason a correct program cannot rule out: an upload the allocator refuses. Everything else
(a computed buffer too large, a kernel the driver will not compile, a GPU that is absent) already arrives as a
status, and a memory limit on a Mac is not an error at all. The run adds one checked name.

### 2026-12-07, 11:15 to 11:58 EST: Phase 1, the form (run `mlxf_checked_construction`, Claude)

Machine and base as Phase 0 (the M5 Ultra; `f3e3795` with this plan's edits); load averages 1.1 to 3.3 (*read*).
Records: `K/records/phase1/` (`K` as above), every file in `K/records/SHA256SUMS.txt`; the phase-start text of
every file touched: `K/phase_start/1/`.

**What was added.** One public name, `mlx_from_checked(x, a, status)`: a generic subroutine over the eight kinds
`mlx_from` has (real32, real64, complex64, int32, int8, int16, int64, bool; any rank, a scalar, an empty array),
`a` `intent(inout)`, `status` required. The public names are now 324 (*exact*, `scripts/list_public_api.py`).

**Files changed.**

- `src/core/array/mlxf_transfer_upload.f90` (new): the uploads' submodule. `mlx_from`'s eight specifics moved here
  from `mlxf_transfer_copy.f90` byte for byte (*exact*, `diff` of the two texts), with the checked specifics
  beside them. The twin's helper `new_from_data` is now two steps, `data_handle` (the validation and the mlx-c
  call, the text and order of the base) and the adoption; the checked form calls the same `data_handle` and adopts
  with a status into a local array that it assigns to `a` only on success, so no failure path reaches `a`.
- `src/core/array/mlxf_transfer.f90` (the interface and the public name), `mlxf_transfer_copy.f90` (the uploads
  left; the rest of the file is the base's text), `src/core/mlxf.f90` (the re-export).
- Tests: `src/core/array/mlxf_array_tester.f90` (`test_from_checked`), `src/core/runtime/mlxf_error_tester.f90`
  (the suite `checked_construction`), `src/test/framework/mlxf_test_registry.f90` (the suite's row; the guard
  `guard_from_over_maximum`), `test/mlxf_test_exec.f90` and `scripts/check_test_registry.py` (the guard need
  `'mtl'`), `test/CMakeLists.txt` (the group's comment; no entry and no budget change).
- The names' records: `test/consumer/mlxf_api_names.f90` (written by `scripts/list_public_api.py --write`, 324),
  `docs/reference/api_reference.md` and `AI_notes/specification/code_base_map.md` (generated), `docs/reference/api_by_area.md`, `README.md`,
  `docs/release_notes/0.1.0.md`, `AI_notes/policies/api_compatibility_policy.md`.
- The contract and the limits: `docs/reference/binding_contract.md` (section 4's table; section 6, "A checked
  form of graph construction"), `docs/guides/quickstart.md`.
- This plan (two rows of the file table, this entry).

`scripts/mlxc_parity.txt`, `scripts/check_rules.py` and `src/core/runtime/mlxf_error.f90` did not change: the
static gate asked nothing of them (rules `entry`, `parity`, `apicompat`, `docex` hold as they are), and the
class `%memory` exists.

**Exit items.**

- *Section 6, second item* (suite `checked_construction` in `unit_core`, 40 assertions with `device=all`, 20 a
  device; `K/records/phase1/suite_{Debug,Release}.out`, `counts_phase1.txt`). Under condition (a), on the CPU
  device and on the GPU: `status` is nonzero for a float32, a complex and an int32 upload of 62,620,958,720 B
  (allocated, never written); the message is the allocator's ("[metal::malloc] Attempting to allocate ... greater
  than the maximum allowed buffer size ...") and the class `%memory`, as Phase 0 froze it, read after another
  error of class `%argument` was recorded on purpose so that neither is a leftover; a fresh result stays empty and
  one that held an array is still live and holds its values bit for bit; `mlx_live_count()` is what it was; no
  array was built; the next small evaluation and the next checked upload on the same device succeed. Without the
  condition (`test_from_checked` in `unit_array`, 23 assertions; `test_checked_upload` in the suite): for each
  of the eight kinds, a scalar and an empty array the result has `mlx_from`'s kind, shape and bytes (float64 on the
  CPU device only), and no error is recorded.
- *Third item, the guard.* `guard_from_over_maximum` (group `object_contracts`): `mlx_from` of the same array still
  stops with 86 and the base's message. The group: 47 of 47 members stop in both builds
  (`object_contracts_{Debug,Release}.out`). *The plant*, in a scratch copy (`plant.diff`: the twin's adoption given
  a status, so that it returns): `expect_abort guard_from_over_maximum` then fails ("FAIL guard_from_over_maximum:
  command status 0, exit status 1", `plant_guard.out`) and passes on the real tree (`real_guard.out`).
- *Fifth item, no evaluation added.* `mlx_built_since_eval()` rises by one for `mlx_from` and by one for
  `mlx_from_checked` and is not reset by either (`test_from_checked`, both devices).
- *Section 5's gates.* Debug and Release with warnings as errors: 0 warnings (`p1_build_{Debug,Release}.log`). The
  static gate passes (`static_gate_end.log`; it warns that the new file is not tracked yet, which is this run's
  rule: nothing is staged). The fast gate: 15 of 15 in both builds, 64 s in Debug and 46 s in Release, the base's
  seconds (*measured*, `p1_gates_final.log`). `unit_core` 309, `unit_array` 285 and the suite 40 with `device=all`
  in both builds; per device in `counts_phase1.txt`. `scripts/check_install.sh --require-gpu` passes on both builds
  (`check_install_{Debug,Release}.log`; the consumer exports the 324 names).
- *The identity set* (`K/records/identity_phase1/`, both recordings SHA-256
  `c72470343bbc939468a09fa5376173ca4968e6fd7675402ade549ec4d19ca8b2`, on the final Release executable
  `K/exe/mlxf_test_exec_phase1_release`, SHA-256
  `32e8ad6e07ddaefcc6625c4c51b076749be502a5453f4bdfea3f428a0bbbc26b`): recorded twice, equal. Against Phase 0's:
  25 of 27 lines equal, among them `unit_kernels`, the nine `polar` sub-suites and the six digests. Two lines
  differ (`identity_diff_base_phase1.txt`), and they are the next paragraph.

*Decision taken under delegation, for the maintainer's eye: the two lines that move.* The identity set holds the
assertion counts of every unit area, and the file table puts this phase's tests into two of them. So `unit_core`
goes from 9 groups and 267 assertions to 10 groups and 307 (the suite's 40), and `unit_array` from 262 to 285
(`test_from_checked`'s 23). The run's instructions call a line that moves a stop. I read the stop as meant for
what existed (the repository's earlier runs record it so: "counts move only where tests were added") and went on,
with this check in place of the comparison: a copy of the final tree with only the two calls of the new tests
removed (`noadd.diff`), built in Release and recorded twice by the same script, gives the base's two lines
exactly (`identity_noadd/`, `NOADD_r1_EQUALS_BASE`, `NOADD_r2_EQUALS_BASE` in `p1_final.log`). Every assertion of
the base is therefore still evaluated and passes, and the two lines grew by the new tests alone. From here on the
reference of the set is Phase 1's recording. If the maintainer reads the stop literally, this is the place.

**Decision 10, measured.** The suite alone: 21 MiB resident at most, 187 MiB of physical footprint; the guard's
child: 27 MiB and 9 MiB (*measured*, `/usr/bin/time -l`, `time_{suite,guard}_{Debug,Release}.txt`); both ran
under the watchdog at 1 GiB without being ended (`watchdog_phase1.log`). The arrays beyond the maximum reserve
address space (three of 58.3 GiB in the suite, one in the guard) and hold nothing. `unit_core` as a whole passes
1 GiB of footprint, as at the base: its recovery gate evaluates 1 GiB (the watchdog ended it at that bound in
this check; that test is not this run's).

**Where the condition cannot be forced.** It is refused at once only where the allocator names a maximum buffer,
which is Metal. The refused upload runs behind the repository's `metal_check_runs`, and the guard has the need
`'mtl'`. With the CPU-only MLX (`K/records/phase1/suite_cpu_only.out`, `guard_cpu_only.out`, `cpu_only_gate.log`):
the build and the fast gate pass (15 of 15, 35 s), the suite prints "SKIP: GPU-only check on a CPU-only MLX
build: the checked upload beyond the maximum buffer of the Metal allocator" and runs its 4 assertions without the
condition, the guard prints "SKIP: GPU-only check on a CPU-only MLX build: guard_from_over_maximum", and
`unit_array` passes with the twin's comparison. On a CUDA build the same two print "SKIP: Metal-only check on a
CUDA build: ..." (*read* from the code; nothing ran on NVIDIA): there the form is tested without the condition
only.

**Reported, not gated: the cost of a checked upload against `mlx_from`** (*measured*, Release, 21 repeats
alternating the two, medians; `K/records/phase1/cost/cost_run.txt`, with `uptime` 1.14 to 1.42 and the processes
above 5 % CPU beside it: macOS's media analysis and Spotlight workers, not waited out): 64 float32, 142.0 ns
against 143.4 ns on the GPU and 144.5 ns against 146.0 ns on the CPU device (about 1.4 ns, 1 %: the adoption into
a local and its assignment); 1,048,576 float32, 47.75 µs against 47.76 µs and 47.37 µs against 47.31 µs (nil).

**Other decisions taken under delegation.**

- (P1-a) *A new file.* `mlxf_transfer_copy.f90` had 995 lines and the rule `size` holds a file to 1,000 with an
  empty ledger; no exemption is added. The uploads therefore moved to a submodule of their own, the twin and its
  form side by side, rather than the form alone into another file. Row added to the file table before the edit.
- (P1-b) *The guard's need `'mtl'`.* The guard table knew `'cpu'` and `'gpu'`; a guard whose condition only
  Metal's allocator refuses at once would run, and fail, on a CUDA card. The table and its check
  (`scripts/check_test_registry.py`, row added) gain a third value; the check is as strict as it was, and the two
  existing needs behave as before (`member_runs`).
- (P1-c) *What the form does not turn into a status.* A session in which MLX cannot allocate at all (Metal or
  CUDA without a device) still stops in `mlx_from_checked`, as in every allocating procedure; Phase 0 did not
  measure that condition and `mlx_device_count` rules it out beforehand. The contract says so.
- (P1-d) *The build limit.* Like every checked procedure, the form counts its array and does not stop on
  `mlx_set_build_limit`; the contract's new paragraph says so.
- (P1-e) *A review.* A second reader (a subagent, reading only) found no fault in the library change and several
  assertions that a leftover error could satisfy; the suite now records another error before each refusal
  (`record_other_error`).
- (P1-f) *Where the guard cannot run on Metal.* If a Metal host could not reserve the address space, the suite
  prints a SKIP line and the guard fails (a guard's child cannot skip): left so, as the honest outcome.

**For the next phases.** Phase 0's note on acceptance item 4 stands: the toy calculator's `new` cannot be made to
fail at its real uploads within decision 10. The identity set's reference is now `K/records/identity_phase1/`.

**What it means, in short.** A program can now upload with `call mlx_from_checked(x, a, status)` and be told,
instead of being stopped, when the allocator refuses the array; `mlx_from` is unchanged, to its bytes and its
message, and still stops. Everything else that was public is as it was.

### 2026-12-07, 12:00 to 12:30 EST: Phase 2, the recipe and the toy's construction (same run, Claude)

Machine and base as before; load averages 1.6 to 3.3 (*read*). Records: `K/records/phase2/`; the phase-start
texts: `K/phase_start/2/`. No public name was added in this phase (decision 7: every step of the recipe is
composed of calls that exist), so the names stay 324.

**Files changed.**

- `src/test/toys/polar/mlxf_toy_polarft_workspace_lifecycle.f90` (decision 8): the three uploads of the
  workspace's `new` (the Euclidean tile; the correlation's two tiles) are `call mlx_from_checked(...)`. A refusal
  returns from `new` with status 1 and the message "polarft_workspace%new: the reference tiles could not be
  uploaded: " followed by `mlx_last_error()`, the host staging freed and the tiles dropped. Nothing else in the
  file moved; the 37 uploads of a block's and a screen's tiles keep `mlx_from`.
- `test/consumer/mlxf_example_errors.f90`: the start recipe as one internal procedure, `gpu_usable(usable,
  kernels, why)`, called once before any work; the block the quickstart quotes is unchanged.
- `docs/guides/use_from_simple.md` (a section "Whether a part can use the GPU": the four steps, what to print,
  `mlx=auto` and `mlx=yes`, what the calculator's `new` returns and what still stops, the Mac's memory limit, what
  remains to be measured on a CUDA card), `docs/guides/quickstart.md` (one sentence beside the example),
  `docs/algorithms/01_lifetime_and_errors.md` (which errors are statuses, as measured), `AI_notes/specification/code_base_map.md`
  (generated: the example's description), this plan.

`scripts/toy_seam.txt` and `scripts/toy_mirror.txt` did not change: the rules `seam` and `mirror` hold after the
edit (the file's class and its public names are what they were). The calculator's tester did not change either;
the next paragraphs say why.

**The recipe** (decision 7). Whether this process can use the GPU, asked once: (1) a positive
`mlx_device_count(MLX_DEVICES%gpu)`, before anything is allocated; (2) `mlx_set_default_device(MLX_DEVICES%gpu,
status)`; (3) `mlx_from_checked` of a 2 by 2 array, `matmul`, `mlx_to(..., status)`, the product compared; (4) a
kernel of one statement: `new(spec, status)`, `apply(..., status)`, `mlx_to(..., status)`, since a source is
compiled at the first evaluation. It returns two answers (the GPU; its kernels) and the reason, and restores the
default device. Run by the install check (*measured*): on the M5, both builds, "the GPU can be used, custom
kernels included" (`check_install_{Debug,Release}.log`, with `--require-gpu`); with the CPU-only MLX, "the GPU
cannot be used: no GPU device opens in this session", after which the example runs to its end on the CPU device
(`check_install_cpu_only.log`). No step needed a library procedure.

**Acceptance item 4, and why the repository has no test of it.** The item asks that the calculator's `new`, under
the condition Phase 0 found to fail at an upload, return a status with the message, hold no live handle, and that
the same process then score the block on the host backend with the base's bytes. That condition is (a), and the
calculator writes its own staging before it uploads: tiles beyond the maximum are more than 58.3 GiB written.
Decision 10 forbids that, and the rulings say what then: the measurement is recorded as not made in the
repository, and the form is covered there without the condition. So:

- *In the repository*, without the condition: `new` on both devices and both tails gives the results it gave (the
  identity set below; `polarft_calc` 339 assertions, `polarft_host` 64, the digests). The refused branch of `new`
  has no test in the tree. Its two calls are held by Phase 1's suite (`mlx_from_checked` under the same refusal)
  and by the existing tests of `new`'s other refusals, which take the same path out (`drop_tiles`, the message).
- *Shown once, in scratch copies* (`K/records/phase2/demo/`; the patch `demo_patch.py`): the tree with one change
  to the toy, its staging not written when the tile plan asks for a million references a tile or more, and a
  probe entry. The host fixture's calculator on the MLX backend with a tile plan of 19,185,243 references a tile:
  one tile of 62,620,633,152 B against a maximum of 62,620,631,040 B. `memoize_refs` (the workspace's `new`)
  returns with the message "polarft_workspace%new: the reference tiles could not be uploaded: [metal::malloc]
  Attempting to allocate 62620633152 bytes which is greater than the maximum allowed buffer size of 62620631040
  bytes.", class `%memory`, `mlx_live_count()` 0 as before it and no active memory; the same process then makes
  a calculator on the host backend and scores a block of three particles against the 40 references: digest of
  its distances and rotations `D0CD70AE9F697EBD`, on the GPU and on the CPU device (*measured*,
  `demo_{gpu,cpu}_refused.out`). The same probe in a copy of the base's tree (`base_demo_*`): the host block gives
  the same digest (the base's bytes), and the refused `new` stops the process with 86 at `mlx_from`. Each run was
  a child of the watchdog at 1 GiB; the refused runs last 0.05 s and were sampled under 1 MiB.
- *An attempt that began to fill, recorded.* The first run of the probe sized the tile from the wrong fixture's
  constants: 21 GB, below the maximum, so MLX accepted the upload and began to copy. The watchdog ended it at
  1.8 GiB of footprint after 0.15 s (`demo_attempt1_tiles_below_maximum/`). The probe now reads the maximum and
  sizes the tile from it.

If the maintainer wants the refused branch tested in the tree, it needs either a way for a test to hand `new`
tiles it did not write (a second entry of the workspace taking packed tiles: a public addition to a file SIMPLE
transcribes) or a switch in the toy that skips the staging (a test hook in transcribed code). I added neither:
both change the toy's surface for the test's sake, and neither is decision 8.

**Exit items.**

- *Section 6's fourth item*: as above; met in scratch, not testable in the tree within decision 10.
- *The install check runs the example on both builds*: `scripts/check_install.sh <tree> test/consumer
  --require-gpu` passes on Debug and Release; without a GPU on the CPU-only MLX's tree it passes too.
- *Section 5's gates* (`p2_gates.log`, `static_gate.log`): Debug and Release with warnings as errors, 0 warnings;
  the static gate passes (rules `seam`, `mirror`, `docex`, `humandocs` among them); the fast gate 15 of 15 in both
  builds, 64 s and 46 s (*measured*); the CPU-only MLX's gate 15 of 15, 35 s (`cpu_only_gate.log`).
- *The off-state check* (`offstate.log`, with `--exec` on the Release executable): passes; the host route's table
  equals the test executable's byte for byte (135 lines), as do the neighbourhood tables (402 lines) and the
  classic strategies' lines.
- *The identity set* (`K/records/identity_phase2/`, on `K/exe/mlxf_test_exec_phase2_release`): recorded twice,
  equal, and equal line for line to Phase 1's, all 27 lines (`IDENTITY_r1_EQUALS_PHASE1`,
  `IDENTITY_r2_EQUALS_PHASE1` in `p2_final.log`); against Phase 0's the same two lines differ as in Phase 1, and
  no other.

**Decisions taken under delegation.**

- (P2-a) Acceptance item 4 is shown in scratch and not tested in the tree, as described; the alternatives and why
  neither was taken are above.
- (P2-b) The recipe returns two answers, the GPU and its kernels, since a consumer whose kernels each have a graph
  form can run without the second. Under `require-gpu` the example asks for both.
- (P2-c) The recipe selects the GPU and restores the default device it found, so that lifting it changes nothing
  in the caller's session.
- (P2-d) The how-to's CUDA paragraph lists what is unmeasured there and makes no claim; nothing ran on NVIDIA.
- (P2-e) `mlx_from` is no longer imported by the lifecycle file (all three of its uploads moved to the checked
  form), so section 1's count of the seam's uploads by `mlx_from` is 37 after this phase, with 3 by
  `mlx_from_checked`.

**For the report's "For SIMPLE", found here.** At the calculator's `new` the seam now calls `mlx_from_checked`
(tiles), `mlx_custom_kernel%new(spec, status)` (the fused tail, refused into the compiled one), `mlx_compile`
and `mlx_eval(..., status)`; each failure a correct program can meet there is a status. What still stops is
inside a started step: the 37 uploads of a block's and a screen's tiles, and the submissions by `mlx_async_eval`
without a status, where a kernel that the driver rejects is met at the first block (Phase 0's table); step 4 of
the recipe rules that out beforehand.

**What it means, in short.** A consumer can now learn at its start, without risking a stop, whether its process
has a usable GPU and usable kernels, and the toy calculator's construction reports a refused upload instead of
dying; the toys' results are, line for line, what they were.

### 2026-12-07, 12:26 to 12:36 EST: Phase 3, the record (same run, Claude)

Machine and base as before; load averages 2.5 to 2.8 (*read*). Records: `K/records/phase3/`; the phase-start
texts: `K/phase_start/3/`.

**Files changed.** `AI_notes/notes/planned/mlxf_roadmap.md` (rank 2u's row; section 1's count of
public names, 324, and its "next" line), `AI_notes/notes/README.md` (this plan's row in the active
table), `AI_notes/history/2026-12.md` (the entry, first under 2026-12-07),
`AI_notes/notes/completed/mlxf_checked_construction_report.md` (new: the report), this plan. Not changed:
`AI_notes/specification/code_base_map.md` (its generator's check says it is current), `docs/algorithms/01_lifetime_and_errors.md`
(Phase 2 wrote what holds now: which errors are statuses, which stop, what a program asks at its start; no label
of this run is in it), `AI_notes/notes/planned/apple_questions.md`.

**No question for the MLX team.** Phase 0 found no failure the library cannot learn of: the refused upload, the
computed buffer, the kernel and the absent GPU each reach it as a message. That a memory limit refuses nothing is
MLX's documented contract (a guideline), which the binding contract already states.

**Exit items.**

- *The report*: written, with the engine's sections, Phase 0's table, the new name's interface and contract, "For
  SIMPLE", the history's entry and the commit message.
- *The release gate* (`scripts/release_gate.sh --allow-dirty`): RELEASE GATE PASSED, Debug and Release, on the
  final tree, 198 s (*measured*, `K/records/phase3/release_gate.log`, the gate's own log
  `release_gate_f3e3795-dirty.log` beside it). It was run twice: once at the phase's start, on the tree as Phase 2
  left it (201 s, `release_gate_first_run_before_the_records.log`), and once after the records and the report
  were written. After the second run only this entry's and the report's lines that hold the gate's own result
  changed, and the static gate passed again (`static_gate_end.log`).
- *The final Release executable*: `K/exe/mlxf_test_exec_final_release`, SHA-256
  `e022cfc2e10981d91f093085e963c49fa61c53999fc531e2420c45c19889f313`, built from the final tree; it is Phase 2's
  byte for byte, since this phase changed documents only. The identity set was therefore not recorded again:
  Phase 2's recording is the final tree's.
- *Section 5's gate for this phase*, the static gate: passes.

**Decisions taken under delegation.** (P3-a) No question for the MLX team, as above. (P3-b) The roadmap's section
1 counts 324 names and its "next" line no longer names rank 2u, beside the row itself: both stated what this run
changed. (P3-c) The release gate's build directory, `build_release_gate/` in the checkout (ignored by git), was
deleted after its logs were copied to the records, so that the copy holds nothing the run did not mean to leave.
(P3-d) The report proposes two additions to the skills and the plans' how-to and applies neither.

**What it means, in short.** The run is recorded where the repository keeps its records, and the tree that the
maintainer reads passes the gate a release needs.
