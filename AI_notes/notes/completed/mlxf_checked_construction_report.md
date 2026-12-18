# Construction errors as statuses for the first seam (C7): report of the run

Run `mlxf_checked_construction`, unattended on the M5 Ultra on 2026-12-07, base `f3e3795` on `main`. The plan is
[`mlxf_checked_construction.md`](mlxf_checked_construction.md); its Progress section holds the
detail of every phase. Nothing is committed: the change is the working tree against `f3e3795`. The run's
directory is `R` = `/Users/hael/agent_runs/mlxf_checked_construction`; the driver's diffs are
`R/review/phase_N.diff`, the records `R/scratch/keep/records` (`K/records` below).

The copy held one uncommitted change when the run started, the plan as edited at the launch (its status, base,
the ruling of decisions 3 to 9, decision 10, the file table's rows). The diff of the plan therefore shows those
edits beside the run's own, which are two rows of the file table and the Progress section.

## The result in five lines

- Of the 35 procedures the first seam calls, **one** stops the process while a graph is built for a reason a
  correct program cannot rule out: an upload the allocator refuses. Everything else that can go wrong for such a
  reason already arrived as a status.
- **One public name was added**, `mlx_from_checked(x, a, status)`; the names are 324. `mlx_from` is unchanged,
  to its bytes and its message, and still stops.
- A consumer can ask once, at its start, whether its process can use the GPU: `gpu_usable` of
  `test/consumer/mlxf_example_errors.f90`, of calls that existed plus the new one.
- The toy calculator's `new` returns a refused upload as a status with the message.
- Every gate passes, the release gate included. Three decisions taken under delegation touch rules the
  instructions called stops; they come first below.

## For the maintainer's eye first

1. **The identity set: two lines grew** (Phase 1). The set holds the assertion counts of every unit area, and the
   file table puts the new tests into `unit_core` and `unit_array`. Their lines went from 267 to 307 assertions
   (9 to 10 groups) and from 262 to 285. The instructions call a line that moves a stop. I read that as meant for
   what existed, as the repository's earlier runs did, and proved it instead of comparing: the final tree with
   only the two calls of the new tests removed gives the base's two lines exactly, twice
   (`K/records/phase1/identity_noadd/`, `noadd.diff`). The other 25 lines, among them `unit_kernels`, the nine
   `polar` sub-suites and the six digests, equal the base's through every phase.
2. **The identity set: one count masked** (Phase 0). `unit_core`'s total moves by up to two between runs of one
   executable (267 to 269): the registry suite asserts one thing more per device when MLX's allocator reuses a
   freed address. My first script compared the raw total and its two recordings differed in that line, which the
   phase notes call a stop. The earlier runs compare around this check; I corrected the script before it was
   frozen (the counts less the address-reuse checks that ran, the raw totals kept beside) and recorded twice
   again, equal. The first recordings are kept (`K/records/identity_first_draft_unmasked/`).
3. **A gate script gained a value** (Phase 1). The guard of this run is refused at once only by Metal's allocator.
   The guard table knew the needs `'cpu'` and `'gpu'`, and a `'gpu'` guard would run and fail on a CUDA card. The
   table, `member_runs` of the test executable and `scripts/check_test_registry.py` gain `'mtl'` (a GPU on Metal).
   The check is as strict as it was; the file was added to the plan's table before its edit.
4. **Acceptance item 4 has no test in the tree** (Phase 2). See "Deviations".
5. **One probe began to fill memory** (Phase 2). See "Deviations".

## What changed, phase by phase

| Phase | What | Diff |
| --- | --- | --- |
| 0 | Nothing but the plan's Progress: the base checked and built, the identity set defined and recorded, the table of what fails where measured in scratch | `R/review/phase_0.diff` |
| 1 | `mlx_from_checked`: the new submodule `src/core/array/mlxf_transfer_upload.f90` (where `mlx_from` moved, byte for byte), the interface in `mlxf_transfer.f90`, the re-export; the suite `checked_construction` (40 assertions), `test_from_checked` (23), the guard `guard_from_over_maximum`; the names' records; the contract's sections 4 and 6; the quickstart | `R/review/phase_1.diff` |
| 2 | The recipe in `test/consumer/mlxf_example_errors.f90` and `docs/guides/use_from_simple.md`; the three uploads of `mlxf_toy_polarft_workspace_lifecycle.f90`; the page `docs/algorithms/01_lifetime_and_errors.md` | `R/review/phase_2.diff` |
| 3 | The roadmap's row, the notes' index, the history's entry, this report; the release gate | `R/review/phase_3.diff` |

New files: `src/core/array/mlxf_transfer_upload.f90` and this report. No file was deleted.

## Decisions taken under delegation

Each is recorded in the plan's Progress under its phase.

| Decision | Where |
| --- | --- |
| The identity script compares counts less the registry's address-reuse checks | Phase 0, "The identity set" |
| "The fixture's size" read as the calculator and shift-map testers' fixtures | Phase 0, P0-b |
| The watchdog ends a child on its physical footprint as well as its resident size (Metal's buffers count in the first) | Phase 0, P0-c |
| Supplementary probe rows beside the list (a lazy array beyond the maximum, a kernel that compiles, the selection without a status, the memory limit on the CPU-only MLX) | Phase 0, P0-d |
| The two identity lines that grew by the new tests, proved instead of compared | Phase 1, "the two lines that move" |
| A new submodule for the uploads, because `mlxf_transfer_copy.f90` stood at 995 of the 1,000 lines the rule `size` allows and no exemption is added | Phase 1, P1-a |
| The guard need `'mtl'` | Phase 1, P1-b |
| `mlx_from_checked` still stops in a session where MLX cannot allocate at all (`mlx_device_count` rules it out beforehand) | Phase 1, P1-c |
| The form counts its array and does not stop on the build limit, like every checked procedure | Phase 1, P1-d |
| A read-only review by a subagent; the suite records another error before each refusal so that no assertion passes on a leftover | Phase 1, P1-e |
| Acceptance item 4 shown in scratch, not tested in the tree | Phase 2, P2-a |
| The recipe answers twice (the GPU; its kernels) and restores the default device | Phase 2, P2-b, P2-c |
| No question for the MLX team: Phase 0 found no failure the library cannot learn of | Phase 3 |

## Deviations from the plan

- **Acceptance item 4** asks that the calculator's `new` return a status under the condition that fails at an
  upload, and that the same process then score the block on the host backend with the base's bytes. That condition
  is an array beyond the maximum buffer, 58.3 GiB, and the calculator writes its own staging before it uploads.
  Decision 10 forbids writing that much. The tree therefore tests `new` without the condition only. The refusal
  was shown once in scratch copies whose staging is not written (`K/records/phase2/demo/`): `new` returns "the
  reference tiles could not be uploaded:" with the allocator's message, class memory, no live handle; the same
  process then scores a block on the host backend with digest `D0CD70AE9F697EBD`, which the same probe gives in a
  copy of the base's tree; and the base's tree stops with 86 at the same upload. A test in the tree would need a
  second entry of the workspace that takes packed tiles, or a switch that skips the staging, in a file SIMPLE
  transcribes. I added neither.
- **A probe that began to fill memory.** The first run of that demonstration sized its tile from the wrong
  fixture's constants: 21 GB, below the maximum. MLX accepted the upload and began to copy; the watchdog ended
  the process at 1.8 GiB after 0.15 s (`K/records/phase2/demo_attempt1_tiles_below_maximum/`). Nothing else in
  the run came near its bound.
- **Condition (a) took two attempts.** The first used a rank-1 array and met the library's own refusal of an
  extent above 2**31 - 1; the second, a rank-2 array, is the one recorded.
- **Files the table did not list:** `src/core/array/mlxf_transfer_upload.f90` and
  `scripts/check_test_registry.py`, each added to the table before its edit.
- **Files the table listed and the run did not need:** `scripts/mlxc_parity.txt`, `scripts/check_rules.py`,
  `src/core/runtime/mlxf_error.f90`, the calculator's tester, `scripts/toy_seam.txt`, `scripts/toy_mirror.txt`,
  `AI_notes/notes/planned/apple_questions.md`.

## The evidence against the base

| What | Base (`f3e3795`) | Final tree |
| --- | --- | --- |
| Debug and Release, warnings as errors | 0 warnings | 0 warnings |
| Static gate | passes | passes |
| Fast gate | 15 of 15; 64 s Debug, 46 s Release | 15 of 15; 64 s, 46 s |
| Guard group `object_contracts` | 46 of 46 stop with 86 | 47 of 47 |
| Public names | 323 | 324 |
| `unit_core`, `device=all`, less the address-reuse checks | 267 | 307 (the suite's 40) |
| `unit_array`, `device=all` | 262 | 285 (`test_from_checked`'s 23) |
| The other 25 identity lines (10 unit areas, 9 `polar` sub-suites, 6 digests) | recorded twice | equal, line for line, after Phases 1 and 2 |
| `scripts/check_install.sh --require-gpu` | not run at the base | passes on both builds |
| Off-state check with `--exec` | not run at the base | passes, byte for byte |
| CPU-only MLX: fast gate, install check | not run at the base | 15 of 15 (35 s); passes |
| Release gate, `--allow-dirty` | not run at the base | passes, Debug and Release, 198 s |

The guard's plant: with the twin made to return, `expect_abort guard_from_over_maximum` fails
(`K/records/phase1/plant.diff`, `plant_guard.out`). Decision 10, measured: the new suite holds 21 MiB resident,
the guard's child 27 MiB; the arrays beyond the maximum are reserved address space, never written. The cost of
a checked upload against `mlx_from` (reported, not gated): about 1.4 ns in 142 ns at 64 elements, nothing
measurable at a million (`K/records/phase1/cost/cost_run.txt`).

Found on the base and not this run's: `mlxf_test_exec test=unit_kernels device=cpu` fails one assertion of 4,180
in both builds (suite `hybrid_cycle`, "gpu: the chains are made: ... the fused form runs on the GPU only"). With
`device=gpu` and `device=all`, which the gate runs, it passes.

## Phase 0's table

Every call of the plan's section 1 against the four conditions, on the GPU and on MLX's CPU device (the Metal
build's). "stop": the process ends with status 86 while the graph is built. "n/r": not reachable.

| Calls | (a) an upload beyond the maximum buffer | (b) a memory limit below the need | (c) the GPU asked of a CPU-only MLX | (d) a kernel that does not compile |
| --- | --- | --- | --- | --- |
| `mlx_from` of an array | **stop**, both devices, `[metal::malloc] Attempting to allocate ... greater than the maximum allowed buffer size ...` | none | refused at the selection | n/r |
| `mlx_from` of a scalar | n/r | none | as above | n/r |
| `mlx_zeros` | builds; status at evaluation, `%memory` | none | as above | n/r |
| `mlx_eval`, `mlx_async_eval`, `mlx_to` | status, `%memory` (`mlx_to`: n/r) | none | as above | GPU: status, `%mlx`, with the compiler's message; CPU: n/r |
| `mlx_compile` | n/r | none | as above | GPU: status at evaluation; CPU: n/r |
| the 27 graph-building calls (`mlx_slice` to `mlx_isnan`) | n/r | none | as above | GPU: none while building, status at evaluation; CPU: n/r |
| `mlx_default_device`, `mlx_last_error` | n/r | none | none | n/r |

(c): `mlx_device_count(MLX_DEVICES%gpu)` is 0 and `mlx_set_default_device(MLX_DEVICES%gpu, status)` returns 1,
"[set_default_device] Cannot set gpu device without gpu backend."; all 35 then run on the CPU device. (d) on the
CPU device: the kernel's `apply` returns a status, so nothing is downstream of it. (b): the limit of 1,024 B is
accepted and nothing fails, on either device and with either MLX. The full table with every message is in the
plan's Progress; the cells are `K/records/probes/cells.tsv`.

## The API, for the maintainer's read

One name was added.

```fortran
call mlx_from_checked(x, a, status)
    ! x       real(real32|real64), complex(real32), integer(int8|int16|int32|int64) or logical(c_bool),
    !         target, contiguous, intent(in) :: x(..)        (the kinds and ranks of mlx_from)
    ! a       type(mlx_array), intent(inout)
    ! status  integer, intent(out)
```

Its contract in two lines: on success `status` is 0 and `a` holds what `a = mlx_from(x)` would, bit for bit, one
array built and nothing evaluated. When MLX refuses the allocation `status` is nonzero, `a` keeps what it held,
nothing is built or left alive, and `mlx_last_error()` with the class `%memory` describes it; a program error
still stops.

Documented in: the binding contract, section 4's table and section 6, "A checked form of graph construction";
`docs/reference/api_reference.md` (generated); `docs/reference/api_by_area.md`; the quickstart's limits; the README's limits; the
release notes; the API compatibility policy, which says what a name ending in `_checked` is.

## For SIMPLE

**What the seam calls at the calculator's `new`**, and what a failure there is now:

| Step | Call | A refusal |
| --- | --- | --- |
| the reference tiles' upload | `mlx_from_checked` | a status from `new`, "polarft_workspace%new: the reference tiles could not be uploaded: " and MLX's message; the workspace holds nothing |
| the fused tail's kernel object | `mlx_custom_kernel%new(spec, status)` | a line in the log; the compiled tail runs |
| the compiled tail | `mlx_compile` | lazy: nothing can fail here |
| the tiles' evaluation | `mlx_eval(..., status)` | a status from `new` with its message; the workspace holds nothing |

**What still stops, and why.** Inside a step that has started: the 37 uploads of a block's and a screen's tiles
(`mlx_from`), and the block's submissions, which call `mlx_async_eval` without a status
(`mlxf_toy_polarft_workspace_score.f90`). Measured: with a fused tail whose source does not compile, the first
block stops the process there with 86 and the compiler's message. This is SIMPLE's decision 22, that no step
mixes routes; the statuses exist in the library should that change. A program error stops everywhere, as before.

**The recipe**, asked once when a part starts (`gpu_usable` of `test/consumer/mlxf_example_errors.f90`; in
SIMPLE's terms in `docs/guides/use_from_simple.md`):

1. `mlx_device_count(MLX_DEVICES%gpu) > 0`, before anything is allocated;
2. `call mlx_set_default_device(MLX_DEVICES%gpu, status=st)`;
3. `call mlx_from_checked(h, m, st)`, `c = matmul(m, m)`, `call mlx_to(r, c, status=st)`;
4. a kernel of one statement: `call k%new(spec, status=st)`, `call k%apply([m], outs, status=st)`,
   `call mlx_to(r, outs(1), status=st)`. This step rules out, before a class is built, the kernel failure that
   would otherwise stop the first block.

Under `mlx=auto` its answer sets `l_mlx`; under `mlx=yes` its reason is the message the part stops with. To tell
"no GPU" from another failure read `mlx_device_count`, not the error class: the refused selection and the
kernel's refusals are of class `%mlx`, not `%unsupported`.

On a Mac a memory limit refuses nothing, so no call tells a part that it will not fit: size it from
`mlx_peak_memory()` and a budget.

**For a CUDA card** (nothing of this run ran on NVIDIA; the work site's list):

- the four conditions again, with (b) as a card whose memory another process holds: does `mlx_from` stop, does
  `mlx_from_checked` return a status with the class `%memory`, or does the runtime end the process;
- whether the CUDA allocator names a maximum for one buffer (`mlx_device_info_size` has no `max_buffer_length`
  there), and so whether condition (a) exists at all;
- where a kernel source that NVRTC rejects is reported (expected: the first evaluation), and its class;
- what `mlx_device_count` and the selection return on a node without NVIDIA's driver, where the library may not
  load at all;
- that the Metal-only checks print their skip lines by name: the suite's "SKIP: Metal-only check on a CUDA build:
  the checked upload beyond the maximum buffer of the Metal allocator" and the guard's "SKIP: Metal-only check on
  a CUDA build: guard_from_over_maximum" (*read* from the code, never run);
- the recipe's kernel step with its CUDA source.

A crossing for the controller's ledger: SIMPLE's plan can take `mlx_from_checked` at its workspace's `new` and
`gpu_usable` at a part's start from this change once it is committed; its decision 22's second case no longer
waits for the library.

## What is left open

- The three decisions listed first, for the maintainer's word.
- Whether the refused branch of the calculator's `new` should be testable in the tree, at the price of a second
  entry or a switch in the toy.
- The base's failing assertion under `unit_kernels device=cpu`.
- The CUDA list above.
- Proposals, not applied (the skills and `CLAUDE.md` are not edited by a run):
  - `mlxf-modern-fortran/references/testing.md`, under guard groups: a guard member's need is `'cpu'`, `'gpu'` or
    `'mtl'`, the last for a fixture only Metal's allocator provides.
  - `AI_notes/guides/how2write_agent_plans.md`: an identity set that holds assertion counts should say that the areas a
    phase adds tests to are compared without those tests, and that `unit_core` is counted less the registry's
    address-reuse checks; and an acceptance item that needs a failure should say how the failure is forced within
    the run's memory bound.

## The records

Every file under `K/records` is listed with its SHA-256 in `K/records/SHA256SUMS.txt`. The principal ones:

| File | SHA-256 |
| --- | --- |
| `K/exe/mlxf_test_exec_base_release` | `217b4cdd131c63183dd49b0ff524cc368abbfba2956d36c1058dd9aa44ba5982` |
| `K/exe/mlxf_test_exec_final_release` | `e022cfc2e10981d91f093085e963c49fa61c53999fc531e2420c45c19889f313` (Phase 2's, byte for byte) |
| `scripts/identity.sh` | `443035804fac8de497d73f89b23bb2cf287f7c3dffcfbff5d760bbff486d898a` |
| `identity_base/identity_r1.txt` (and `_r2`) | `d318d00fc719c565769e7e62eb791cee4eb532185464af0c8710a10d19208686` |
| `identity_phase1/identity_r1.txt`, `identity_phase2/identity_r1.txt` (and their `_r2`) | `c72470343bbc939468a09fa5376173ca4968e6fd7675402ade549ec4d19ca8b2` |
| `scripts/watchdog.py` | `21fed8fd62fbf584ab1a0692c410574627fa3e9ccebe09c2a54a22cdebd80ee5` |
| `watchdog/watchdog.log` (Phase 0) | `a9dd1f18543eb944f0a7a1af840bdf0f51601cf68002c0acbeb83b92987ab546` |
| `scripts/run_probes.sh` | `6c54feb234d3daf4ee22a8c6f9d6775787c7792402260d062895458060b1b8b6` |
| `probes/src/c7_probe.f90` | `b9e2ba6b31b39e8695098cb5f15a74124ba3349089c02785793443809d0e6519` |
| `probes/src/src_probe.diff` | `bc385597872e00d298b7cc81ca44b772f7e4ed15462552b57e7e61c8c84ce556` |
| `probes/cells.tsv` | `45002386dc5584056674cdb30691afc08a84860bfc23440ff6a2c29c4de7a9f3` |
| `probes/calculator_cells.txt` | `5ce20df50e7c3b1fbfae6c7c07cedf799287976083a00883913bd856e060b76c` |
| `base_counts/counts.txt` | `85ed58e01d02f962d4ae3be1ccc046ddd08153030cde83b4420f660c261d6a4b` |
| `phase1/counts_phase1.txt` | `8269edf42e7c4a90ecb0aa1759a5e9079fd87af4218ad2fca1d625cf80050a31` |
| `phase1/plant.diff` | `c46a1f387edff2577320f1b6f2049fd871150316f5bb2a88e0697da08f0e7141` |
| `phase1/plant_guard.out` | `ec12d248c1280c44afb8fd4321f7533ad06f1de40a8ee6688f7f9dc1de5a183e` |
| `phase1/noadd.diff` | `07b04f1f51ad6b03527b81066c041af210ddf4577c56778d07f835290d299fc5` |
| `phase1/watchdog_phase1.log` | `5cf7393dd734771b4e295019d8964593637ac6ea1cef24b94def3e4fe9579fd0` |
| `phase1/cost/cost_run.txt` | `0641dfd35d351cd8dd722be2be942b7633ee9de48e0748f3b13678ac3b98103c` |
| `phase2/demo/demo_patch.py` | `0badf622dff1cc29a28ca12d68370d5c18fbadfd0c0c77c82124d8356c2662cf` |
| `phase2/demo/demo_gpu_refused.out` | `7a90be42e3b2ac5cb30911ae952505325f9af432b1dea2012dda2ba0108f5118` |
| `phase2/demo/base_demo_gpu_refused.out` | `0cb77e7749f9b53c658db8ec527d1aaacaeb2d9c3a35dfd7a9e47c05e2b759ab` |
| `phase2/offstate.log` | `093bdc4d33edabe4dcae7d27e2be7d975660470191f59aa7445710e1fe36843c` |
| `phase3/release_gate.log` | `7f391e0df34bb221dbb84585012d7ac0fa9622ab2f928f601e5573ff2852948c` |

## The history's entry

Written in `AI_notes/history/2026-12.md` under 2026-12-07, first of the day: "Construction errors as statuses for the
first seam (C7, rank 2u): one checked name, `mlx_from_checked`, the start recipe, and the toy calculator's
construction", with what was measured first, what was added, the recipe, the toy calculator, the negative results
and limits, and what waits for the read.

## The commit message

```text
Construction errors as statuses for the first seam (C7): mlx_from_checked, the start recipe, the toy calculator's new (run mlxf_checked_construction, rank 2u)

Measured first, on the M5's GPU and on MLX's CPU device: each of the 35 procedures the first seam calls, under
four forced conditions (an upload beyond the allocator's maximum buffer, a memory limit below the need, the GPU
asked of a CPU-only MLX, a custom kernel that does not compile). Only the upload stops while a graph is built.
A computed buffer beyond the maximum, the kernel and the absent GPU were statuses already; a memory limit on a
Mac refuses nothing.

mlx_from_checked(x, a, status) is mlx_from with a status: when MLX refuses the allocation it returns nonzero with
the allocator's message and the class memory, leaves the result as it was and builds nothing. mlx_from is
unchanged and still stops (guard guard_from_over_maximum, shown to fail when the twin returns). 324 public names.
The uploads moved, mlx_from byte for byte, into the submodule mlxf_transfer_upload.f90, since
mlxf_transfer_copy.f90 stood at 995 of the 1,000 lines a file may have. The guard table gains the need 'mtl' (a
GPU on Metal), for a condition only Metal's allocator refuses at once; elsewhere the check prints its skip line.

The procedure gpu_usable of test/consumer/mlxf_example_errors.f90 answers once, with checked calls only, whether
a process can use the GPU and its custom kernels; docs/guides/use_from_simple.md has it in SIMPLE's terms. The
three uploads of the toy calculator's workspace take the checked form, and its new returns a refusal as a status
with the message; the uploads and submissions of a started block still stop.

The run was unattended on the M5 on base f3e3795. Debug and Release with warnings as errors, 0 warnings; the
static gate; the fast gate 15 of 15 in each; object_contracts 47 of 47; unit_core 307 and unit_array 285 (the
base's 267 and 262 and the new tests); the toys' sub-suites and the six digests of the maps equal to the base's;
the install check, the off-state check and the release gate pass; against a CPU-only MLX the gate and the install
check pass. The refused branch of the calculator's new has no test in the tree (its tiles beyond the maximum
would have to be written) and was shown in a scratch copy. Nothing ran on NVIDIA; the report lists what a CUDA
machine must run.

The records: the roadmap's row 2u, the notes' index, the history of 2026-12-07 and the report.

New files:
  AI_notes/notes/completed/mlxf_checked_construction_report.md
  src/core/array/mlxf_transfer_upload.f90
```
