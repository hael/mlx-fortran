# Construction errors as statuses for the first seam (C7)

Status, 2026-12-06: planned, awaiting the maintainer's read. Roadmap rank 2u. Decisions 1 and 2 are ruled; the
others are recommended and open to that read. Drafted in the M5 session because rank 4's plan made it due
(roadmap decision 25).
Base: the commit that will hold ranks 2r and 2t (`6db1f8a` with the working tree of 2026-12-06). Supersedes:
none; it takes up item C7 of [`mlxf_user_hardening.md`](mlxf_user_hardening.md) (designed, prototyped and
deferred on 2026-11-26).
Depends on: the prototype of design A (validated: yes on the M5's GPU, in scratch only, for one operation);
the first seam's list of calls (validated: yes as a list of imports at the base, section 1; no as the list SIMPLE
will call, which its plan `mlx_backend_polar_matching.md` fixes when it pins this repository); a CUDA card
(validated: no; the work site's list).
Integration owner: `mlxf_transfer` (data movement) and `mlxf_error`; the user module `mlxf` re-exports.
Queue: rank 2s (`mlxf_map_device_removal.md`) edits toy files and none of the library's; it runs first on the
M5, and this plan's toy edit (decision 8) is made on its result. Rank 4's measuring phases do not wait for this
plan. What waits for it, since Hans's ruling of the key on 2026-12-06 (roadmap decision 26): under `mlx=auto` a
SIMPLE part whose GPU is there but whose device state cannot be built takes the CPU route. A node with no GPU
at all needs only decision 7's recipe.

## 1. Why

Any MLX error while a graph is built stops the process with status 86; only evaluation, copy-out, files, the
`apply` of closures and kernels, devices and memory limits return a status (binding contract, section 6). The
prototype of 2026-11-26 *measured* on the M5's GPU that a checked form of one operation returns status 1, leaves
no live handle and leaves the library usable. The modes note's decision 10 (ruled) asks for checked forms "for
the procedures the first seam calls" before the first class is integrated, so that a SIMPLE part that cannot get
its GPU or its memory can report it instead of dying. The first seam is now named: the five device files and four
glue files that SIMPLE's plan transcribes import 35 procedures of `mlxf` and the operators of `mlx_array`
(*counted* at the base: `mlx_from`, `mlx_to`, `mlx_eval`, `mlx_async_eval`, `mlx_compile`, `mlx_zeros`,
`mlx_slice`, `mlx_slice_update`, `mlx_concatenate`, `mlx_fft`, `mlx_rfft`, `mlx_ifft`, `mlx_irfft`, `mlx_permute`,
`reshape`, `conjg`, `real`, `aimag`, `cmplx`, `matmul`, `merge`, `minval`, `minloc`, `maxloc`, `maxval`, `sum`,
`max`, `exp`, `sqrt`, `mlx_cumsum`, `mlx_take`, `mlx_take_along_dim`, `mlx_isnan`, `mlx_default_device`,
`mlx_last_error`), with 40 uploads by `mlx_from`. A checked twin of each would be a second public surface of
thirty procedures, which the hardening run's ruling excluded. What is not known, and decides the size of this
plan: which of those calls can fail for a reason that is not a programming error, and whether such a failure
arrives when the graph is built (a stop) or when it is evaluated (already a status). MLX builds lazily, so the
expectation is that only the calls that allocate at once can: the uploads. Phase 0 measures it.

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

Recommended, open to the read:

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
   if Phase 0's set is at most 3 procedures.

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
0's probes that exhaust memory run alone on the machine, one at a time, with the limit restored after each. The
run never commits.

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
| `src/core/array/mlxf_transfer.f90`, `mlxf_transfer_copy.f90` | the checked uploads | 1 |
| `src/core/ops/*.f90`, `src/core/fft/*.f90`, `src/core/linalg/*.f90` | a checked form of a call Phase 0 put in the set, if any | 1 |
| `src/core/runtime/mlxf_error.f90` | an error class or helper, if needed | 1 |
| `src/core/mlxf.f90` | the re-export | 1 |
| `src/core/runtime/mlxf_error_tester.f90`, `src/test/framework/mlxf_test_registry.f90` | the suite and the guards | 1 |
| `test/consumer/mlxf_api_names.f90`, `scripts/mlxc_parity.txt` (if needed) | the names | 1 |
| `test/consumer/mlxf_example_errors.f90` | the start probe | 2 |
| `src/test/toys/polar/mlxf_toy_polarft_workspace_lifecycle.f90`, `mlxf_toy_polarft_calc_tester.f90` (or the tester that owns `new`) | decision 8 and its test | 2 |
| `doc/policies/binding_contract_policy.md`, `doc/api_reference.md` (generated), `doc/quickstart.md`, `doc/how2s/how2use_from_simple.md` | the contract, the reference, the limits, the recipe | 1, 2 |
| `doc/collaboration/apple_questions.md` | a question, if Phase 0 finds one | 3 |
| `doc/implementation_notes/planned/mlxf_checked_construction.md` | Progress | each |
| `doc/implementation_notes/completed/mlxf_checked_construction_report.md` | new: the report | 3 |
| `doc/implementation_notes/planned/mlxf_roadmap.md`, `doc/implementation_notes/README.md`, `doc/history/2026-12.md`, `doc/code_base_map.md` | the records | 3 |

## Progress

(one entry per phase, written by the run)
