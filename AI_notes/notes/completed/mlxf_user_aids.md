# User aids taken from the comparison with ArrayFire

Delivered on the M5 Ultra on 2026-12-02 and committed in `811ab10`. The plan moved to `completed/` on 2026-12-04.
The remaining CUDA checks are in decision 27 of the [Blackwell plan](../planned/mlxf_cuda_blackwell.md#10-the-second-visit).

Original plan, 2026-11-30: drafted on the maintainer's word ("Happy to plan 1-6 [...] Yes, draft the plan") and **ruled as
recommended by him the same day ("Rule as recommended"); not launched.** One run, `mlxf_user_aids`, on the M5 Ultra. It is prepared and launched only after K9 Part C
([`mlxf_kernel_k9c.md`](mlxf_kernel_k9c.md)) is read and committed: one project per machine. Until then this file is
the whole of it: no run folder, no row in the roadmap, no entry in the history (section 4).
Prepared on 2026-12-01: K9 Part C is committed (`f9843fb`), the run folder is written and the roadmap has its row
(rank 2p). The base also holds the result of `mlxf_safeguards_cpu`, which changed `scripts/check_rules.py`,
`scripts/list_public_api.py` (rule `apicompat`: a new public name needs nothing, a removed one is listed) and the
test registry after this plan's premises were checked: Phase 0 reads them again.
Moved the same day (Hans: "M5, first", for the toys' catch-up): this run launches after
[the catch-up](mlxf_toy_catchup.md) is read and committed, so its base also holds that run's changes under
`src/test/toys`, and Phase 0's inventory of the calls of `mlx_slice` is made on that base.
**Run on the M5 on 2026-12-02** (run `mlxf_user_aids`, 06:49 to 09:27, unattended, base `c4b6c88`, every phase
done: Progress below and the [report](mlxf_user_aids_report.md)). Phase 3 stopped twice on decision
15 and went on under the maintainer's rulings R1 and R2, recorded under that decision. Rebuilt by the controller
at the read on `2b9175f`; committed in `811ab10`.

Base: the commit that holds K9 Part C's result and this plan; Phase 0 records its hash. The premises below were
checked at `523d43b`. ArrayFire was read at `b11d70079` (v3.10.1, `~/src/arrayfire`) for ideas only: no line of it
is copied, and nothing here depends on it. Supersedes: nothing. Depends on: nothing unvalidated.

## 1. Why

A comparison of mlx-fortran with ArrayFire (2026-11-30, this session) found six things ArrayFire does for its users
and its own developers that mlx-fortran does not, each checked against the code at `523d43b`:

| # | Gap here (*read* in the code) | ArrayFire's form |
| --- | --- | --- |
| 1 | `flat_error` of `mlxf_test_utils` returns `huge` for five causes (rank, shape, kind, a failed transfer, a non-finite reference) without saying which; a value failure prints the largest error and not where it is | a failed comparison prints "type mismatch", "size mismatch" or the first mismatch's coordinates with a window of values (`test/arrayfire_test.cpp`) |
| 2 | a status is 0 or 1 (`mlxf_report` sets 1; `mlxf_check` passes mlx-c's); the kind of failure is only in the text of `mlx_last_error()` | status codes in classes: memory, argument, unsupported, missing hardware feature (`include/af/defines.h`) |
| 3 | a loop that never evaluates stops inside Metal ("Resource limit (499000) exceeded", contract section 8); nothing says how much has been built | every node carries its height and the library forces an evaluation at 100 levels or under memory pressure (`src/backend/cuda/Array.cpp`) |
| 4 | the 317 entries of `docs/reference/api_reference.md` are a signature and one comment line; only the blocks of `README.md`, `docs/guides/quickstart.md` and `CONTRIBUTING.md` are run (rule `docex`) | per-function examples are marked regions of passing tests, lifted into the reference (`test/tile.cpp`) |
| 5 | no way to print an array's values; six dtypes cannot be copied out without `mlx_astype` | `af_print(x)` for any array |
| 6 | `mlx_slice` takes both bounds of every dimension; 79 calls under `src/test`, of the kind `mlx_slice(wst, [1, 2, 1, 1], [3, 2, np, tn])` for one index along one dimension | sections with "the whole dimension" |

The maintainer also asked for timing guidance ("Timing guidance would be very important for potential users"): the
benchmarks here report medians and ranges, and no page tells a user how to time a lazy, asynchronous computation.

## 2. Contract

1. **Nothing that exists changes meaning.** No public name, dummy list, status value, message, tolerance, digest or
   count of today's changes. A status is still 0 on success and nonzero otherwise, with today's values.
2. **Five public names are added, and two specifics:** `MLX_ERROR_CLASSES`, `mlx_last_error_class`,
   `mlx_built_since_eval`, `mlx_set_build_limit`, `mlx_print`; a one-dimension specific of `mlx_slice` and of
   `mlx_slice_update`. The public block goes from 317 names to 322 (*exact*, `scripts/list_public_api.py`).
3. **Off state.** With no build limit set (the default) the library evaluates nothing by itself and stops nowhere it
   does not stop today; the counter costs one integer addition and one comparison an array. A program that calls
   none of the new names behaves as before, bit for bit.
4. **Operators never evaluate on their own** (contract section 8). This plan does not change that.
5. **The library's rules hold:** at most five dummies, checked procedures with `status`, a procedure C++ calls never
   stops, the Fortran view (dimensions and positions from 1), no environment variable read.

### What the check found (2026-11-30, at `523d43b`)

- `flat_error` (`src/test/framework/mlxf_test_utils.f90`) is the owner of `shaped_error0` to `shaped_error5`: 136
  calls in 6 testers, most of them accumulated with `nan_max` before one judgment; `judge_error` has 25 calls in 8
  files. Four testers hold a comparison of their own (`rel_error` in `mlxf_ops_reduce_tester` and
  `mlxf_ops_math_tester`, `compare` in `mlxf_fft_nd_tester` and `mlxf_linalg_mm_tester`).
- Rule `state` allows `mlxf_test_utils.f90` five module-level variables (its ledger line); decision 6 needs a sixth.
- `mlxf_report` has 90 calls in 11 library files, `mlxf_check` 494 in 33, `mlxf_fail` 185 in 25. No test compares a
  status with 1 through `assert_int`; one line of `src` or `test` reads `== 1` on a status.
- mlx-c's error handler receives a message only (`mlx_error_handler_func(const char* msg, void* data)`), so MLX's
  own failures arrive without a class.
- Every array enters the registry through `mlxf_adopt` (`mlxf_array_lifetime.f90`), the only caller of
  `registry_add` for arrays; the callbacks' trampolines take its `status` path. Evaluation is submitted in
  `mlxf_array_evaluation.f90` (`mlxc_array_eval`, `mlxc_eval`, `mlxc_async_eval`), `mlxf_transfer_copy.f90` and
  `mlxf_transfer_borrow.f90`.
- A chain `a = a*0.999 + 0.001` leaves one live handle: the registry cannot count what is pending, only what was
  built. mlx-c has `_mlx_array_is_available`, which says whether one array is evaluated; it is not needed here.
- Rule `prints` forbids printing in `src/core` outside the error module, and its ledger is empty; `mlx_print_graph`
  (`src/core/io/mlxf_io.f90`) writes through mlx-c.
- `mlx_slice` is the generic of `slice_static` and `slice_dynamic` (`mlxf_ops_shape.f90`, 865 lines; rule `size`
  allows 1,000); `mlx_slice_update` of `slice_update_static` and `slice_update_dynamic` (`mlxf_ops_index.f90`, 738
  lines). A specific with scalar `dim`, `lower` and `upper` differs from both by rank.
- `scripts/generate_api_reference.py` writes each entry from the declaration and the comment above it, and
  `scripts/check_tree.sh` runs its `--check` and `--self-test`.
- The guard groups hold 34 members (`GUARDS(34)` of `mlxf_test_registry.f90`); the fast gate has 13 entries
  (`MLXF_CTEST_BUDGET`).
- The benchmarks time with medians and ranges (`mlxf_bench_user_costs` and eight others); `doc/how2s/` has no page
  on timing; `.github/` has no issue template.

## 3. Decisions and rulings

Numbered, never renumbered. Decisions 1, 25 and 26 are the maintainer's of 2026-11-30. The others were proposed, each
with its recommendation, and **ruled as recommended by him on 2026-11-30 ("Rule as recommended")**, after 6, 8 and 18
were put to him by name, since they change a rule's ledger or choose between two public forms: the test library's
sixth variable of state, the class read through `mlx_last_error_class()` with every status unchanged, and the line
of rule `prints` for `mlxf_print.f90`. Where a decision names an alternative, the recommended form stands.

**Scope**

1. (Hans, 2026-11-30: "Happy to plan 1-6"; "Timing guidance would be very important for potential users") The six
   items of section 1 and the timing guidance are one plan and one run.
2. **Order:** the test library first (tests-only), then one phase for each addition to the public module, then the
   examples of the reference, which cover the new names, then the timing page and the documents.
3. **The public additions are those of contract 2 and no others.** A sixth name is a stop.

**Item 1: a failed comparison says why and where**

4. **A refused comparison names its cause at once.** `flat_error` prints one line when it returns `huge`: the ranks,
   the two shapes, the dtype it cannot compare, the transfer's status and message, or the first non-finite reference
   or bound with its subscripts.
5. **The worst element is kept until the next assertion.** `flat_error` records the comparison with the largest
   error since the last assertion: the Fortran subscripts of its worst element, the value, the reference, the bound
   and the shape. `record_assertion` prints the record under a failing assertion and clears it after every
   assertion. The printed window is the worst element and 2 neighbours each way along dimension 1 (*chosen*;
   ArrayFire prints 5).
6. **One more variable of state in the test library** (rule `state`: `mlxf_test_utils.f90` from 5 to 6, with the
   register's list in `AI_notes/specification/architecture_principles.md`, section 2, naming it). A ledger otherwise only shrinks, so
   this needs the maintainer's ruling. Recommended: yes; it serves the 136 calls as they stand, accumulated maxima
   included. Alternative without state: a comparison returns a record, and the 136 calls are rewritten to carry it
   to their judgment.
7. **The four local comparisons** go through the owner where they compute its measure; Phase 0 lists each as "the
   same measure" or "another measure, kept". None is deleted on a search alone.

**Item 2: the class of an error**

8. **The class is read beside the message:** `mlx_last_error_class()` returns a member of `MLX_ERROR_CLASSES` for the
   error `mlx_last_error()` describes. Statuses keep their values. Recommended over the alternative, a status that
   carries the class, which would change the value of every nonzero status (contract section 10 writes "1
   otherwise") for no gain a second call does not give.
9. **The vocabulary,** in `mlxf_defs`: `%none` 0, `%mlx` 1 (MLX reported it and the library does not know more),
   `%argument` 2 (an operand, a shape, a kind, an index, an empty or stale handle the library refused), `%memory` 3
   (an allocation that failed or exceeds a device limit), `%unsupported` 4 (the device or this build of MLX cannot
   do it: float64 on the GPU, a kernel on the CPU device, a backend that is absent), `%file` 5 (a file that cannot
   be read, written or replaced), `%callback` 6 (a user's callback returned a failure).
10. **Who sets it.** `mlxf_report` takes the class as a required third argument, before `status`; its 90 calls each
    name one (rule `errclass`, with a planted call that names none). An error of MLX's is `%mlx`, except where its
    message contains one of the fragments of one table in `mlxf_error`, which make it `%memory`. Phase 0 freezes that
    table from the messages this machine produces (the recovery tests of `unit_core` and `unit_io`, the loop of
    decision 16) and, where MLX's source at the pinned tag is on the machine, from its allocators' strings. CUDA's
    messages are not observed here: the report lists them as not covered.
11. **A hard stop has no class;** the process ends. The class of the last error is replaced by the next error, as
    the message is.

**Item 3: how much has been built**

12. **The counter.** `mlx_built_since_eval()` (int64) is the number of arrays the library has adopted since the last
    call that submitted an evaluation and returned success: `mlx_eval`, `mlx_async_eval`, and the transfers and
    saves that evaluate. It is counted in `mlxf_adopt` and kept in the registry's table (no new variable of state).
    It counts what was built, not what is pending: an evaluation of one array resets it though another graph
    waits. The contract says so, with the reason (the registry sees handles, not nodes).
13. **The limit.** `call mlx_set_build_limit(n[, previous])`; 0, the default, is no limit. Above the limit the next
    adoption **without** `status` stops with `mlxf: <procedure>: <n> arrays built since the last evaluation (limit
    <m>); evaluate at a batch boundary with mlx_eval`. An adoption with `status` (the trampolines, the checked
    procedures) never stops on it. One guard, `guard_build_limit` (the groups go from 34 to 35 members).
14. **No automatic evaluation.** ArrayFire's forcing is not taken: it would put a wait where the program has none,
    break the tracing of a compiled function and change what every timing in the record measured.
15. **The off state's cost is bounded by measurement:** `bench_user_costs suite=costs` on both devices, twice on the
    base and twice after Phase 3; no line's median may leave the base's two-run range by more than that range's
    width (*measured* in Phase 0, frozen there).
    *Ruling R1 (Hans, 2026-12-02, after the stop of Phase 3: "Paired vs base"):* the band frozen in Phase 0 is no
    longer the bound (the base's own executable leaves it; it and the runs that showed this stay in Progress). The
    rule, fixed before the runs it judges: `bench_user_costs suite=costs` on each device, the base's Release
    executable (Phase 0's, by its SHA-256) and the phase's Release executable alternately, at least 7 runs of each,
    on the quiet machine (`uptime` with every run). A line passes when the median of the phase's runs lies inside
    the range of the base's runs of the same set and the ratio of the two medians is at most 1.05 (the cap is the
    controller's addition, so that one slow base run cannot hide a cost); every line of both devices must pass.
    The interleaved runs that prompted the ruling are kept as such; a fresh set is judged, and a set that fails a
    line is a stop, not a reason for a third set.
    *Ruling R2 (Hans, 2026-12-02, after the second stop of Phase 3: "Yes, ratio only"):* R1's range half is
    withdrawn. A line passes when the ratio of the two medians (the phase's over the base's, over the interleaved
    runs of the set) is at most 1.05; every line of both devices must pass; nothing else of R1 changes. The
    controller's controls (12 sets of 7 alternating GPU runs of the same two executables) showed the range half
    judging how tight a line is rather than a cost. The set judged is R1's, already measured; no later phase
    re-judges decision 15.
16. **One measurement for the guidance, gating nothing:** in a child process, the counter's value when the loop of
    contract section 8 (`a = a*0.999 + 0.001`, never evaluated) stops, on the GPU and on the CPU device, twice each.
    The numbers go into contract section 8 and page 2 of `docs/algorithms/` as "what this machine reached", not as a
    default.

**Item 5: printing an array**

17. **`call mlx_print(a[, name, unit, limit, status])`** evaluates `a` and writes a header (`name`, the dtype, the
    Fortran shape) and the values: rank 0 and 1 on lines, rank 2 as rows and columns (row i is `a(i, :)`), a higher
    rank as its matrices `(:, :, k, ...)` in array element order. At most `limit` rows, columns and matrices are
    written, from the first (8 by default, *chosen*), with a line saying what was left out. Every dtype prints: the
    six device-only ones are converted in the graph and print exactly (uint64 above 2^63 - 1 included), complex as
    `(re, im)`, booleans as `T` and `F`. It is a checked procedure (it evaluates). A module of its own,
    `src/core/io/mlxf_print.f90`.
18. **It writes to `unit`, the standard output by default,** which rule `prints` forbids in `src/core`: the rule's
    ledger gains one line for `mlxf_print.f90`. Recommended. Alternative: `unit` required, and no ledger line.

**Item 6: one dimension of a section**

19. **`mlx_slice(a, dim, lower, upper[, stride])` and `mlx_slice_update(a, update, dim, lower, upper)`,** all
    scalars: the section `lower:upper[:stride]` of dimension `dim`, every other dimension whole. Each builds the
    spec of the full form and calls it, so the result is the full form's, bit for bit, with its bounds check. The
    update form has no stride (five dummies) and the combining updates (`_add`, `_max`, `_min`, `_prod`) get no
    such form. No "from the end" and no section type: Fortran has `size`, and a negative position contradicts
    positions from 1.
20. **The calls under `src/test` that restrict exactly one dimension are rewritten** to the new form (Phase 0
    counts them); every digest, count and identity byte stays the base's.

**Item 4: examples in the reference**

21. **A marked region of a tester is an example:** from a line `!@example <public name>` to `!@endexample`. The
    generator lifts the region, unindented, into that name's entry of `docs/reference/api_reference.md`; a name may have
    several. The region is followed by the assertions that hold it, and says what it gives in its own comments.
    Rule `apiex`: markers pair, name a public name, hold no assertion and no test-library name, and sit in a
    registered tester (three planted violations).
22. **The first set, a floor:** the 24 names where the Fortran view differs most from MLX's (`mlx_slice`,
    `mlx_slice_update`, `mlx_take`, `mlx_take_along_dim`, `mlx_gather`, `mlx_scatter_add`, `reshape`, `transpose`,
    `mlx_permute`, `matmul`, `mlx_einsum`, `mlx_tensordot`, `mlx_concatenate`, `mlx_stack`, `mlx_split`,
    `mlx_meshgrid`, `mlx_tril`, `mlx_diag`, `maxloc`, `mlx_argsort`, `mlx_rfftn`, `mlx_fftshift`, `mlx_conv1d`,
    `mlx_random_categorical`) and the five names this plan adds: 29 entries with at least one example. The other
    293 are not owed by this plan.

**Timing guidance**

23. **A page, `docs/guides/time.md`, and the program it shows, `test/consumer/mlxf_example_timing.f90`,** under
    rule `docex` (the page joins the rule's files, so its Fortran is the program's, run against the installed
    package). The page says, each with the lines of the program that do it: an operator computes nothing, so a
    clock around it times the building of a graph; `mlx_eval` then `mlx_synchronize` before the clock stops; one
    untimed pass first, since a first call compiles (60 ms for a new kernel source and 140 ms for a compiled
    function's first application, *measured* here, contract section 12 and page 2); repeats sized so that a sample
    lasts at least 50 ms, 10 samples, the median and the range reported (*literature*: ArrayFire's `timeit`); the
    transfers timed apart from the computation; `MLX_ENABLE_TF32` stated; a quiet machine, and what processes
    sharing one GPU change; the peak memory beside the time; what a report of a timing should contain. No public
    timing procedure is added. Alternative: a public `mlx_timeit`; not recommended while a copied loop of the
    program serves.
24. **A template for reports of performance,** `.github/ISSUE_TEMPLATE/performance.md`, asks for what the page lists.

**Recorded, not planned**

25. (Hans, 2026-11-30: "It would be very nice to be able to have one SIMPLE installation for different types of
    nodes (GPU/CPU) down the line") **One installation for GPU and CPU nodes** is a goal for later, with a note of
    its own when the integration or the CUDA work reaches deployment. ArrayFire's form is a loader that tries each
    backend's library in order and skips one without a device. This plan adds no reference to a backend's symbols
    outside the generated layer, so it closes nothing.
26. (Hans, 2026-11-30: "Kernels are small, caching them on disk is probably not worth it") **No cache of compiled
    kernels on disk.** *Amendment for CUDA, proposed 2026-12-01 at work, not ruled:* on CUDA a kernel's size does
    not set its cost. MLX compiles a custom kernel with NVRTC at its first evaluation in each process, and every
    source opens with MLX's `device/utils.cuh` and `<cooperative_groups.h>`: on the RTX PRO 5000, 45 compiles of a
    body that fails at its first line took 60 s, about 1.3 s each for the headers alone. `unit_kernels` compiles
    about 24 kernels, some 30 s of its 94 s in the fast gate, and every part of a workflow that shares the card
    compiles the same kernels again. MLX reads its disk cache for custom kernels but never writes it
    (`use_disk_cache=false` in `CustomKernel::eval_gpu`, 0.32.4 and main of 2026-11-29), and the cache it writes
    for its own kernels writes in place, keys without the GPU's architecture and throws on a bad entry. Proposed:
    ask MLX for an opt-in write with ArrayFire's safeguards ([Apple question 48](../planned/apple_questions.md));
    no cache of our own and no patch of MLX. Metal as ruled: the evidence is CUDA's.

**Defaults taken without a question:** the names of contract 2, of the guard, of the rules and of the markers; the
file names; the window of decision 5 and the limit of decision 17; the order of the classes.

## 4. Not in this plan

- Any change of an existing status value, message, name or default; errors of graph construction as statuses (C7 of
  [`mlxf_user_hardening.md`](../planned/mlxf_user_hardening.md), which the classes serve when it is taken up).
- Automatic evaluation; a count of what is pending; any use of `_mlx_array_is_available`.
- A section type, positions from the end, one-dimension forms of the combining updates; a string form of
  `mlx_print`; a public timing procedure.
- Examples for the 293 other names; a ledger of names without one.
- The toys' arithmetic, the kernels, the benchmarks' numbers, `build/gen/`, the generator of the C layer, SIMPLE.
- Decisions 25 and 26.
- The roadmap, the notes' index and the history: their text goes into the report, and enters with the commit.

## 5. Change types and gates

| Phase | Kind | Gate |
| --- | --- | --- |
| 0 | measurement; no tree change but Progress | the base's counts, digests and identity bytes; the inventories; decision 15's range frozen |
| 1 | tests-only | every suite's count and result the base's; a planted failure of each of the five causes and of a value prints its line |
| 2 | new public names; 90 calls gain an argument | every status and message the base's; each class asserted on a real failure; rule `errclass` |
| 3 | new public names; one counter | the off state (contract 3) and decision 15's bound; the guard; the leak gates |
| 4 | new public name | the printed text of every dtype and rank, exactly, on both devices |
| 5 | new specifics; identical rewrite of test calls | bit identity with the full form; every digest the base's |
| 6 | documents from tests; a rule | 29 entries; rule `apiex` with its plants; the reference current |
| 7 | documents; the last gates | rule `docex` on the page; the release gates; the report |

Every phase that changes code ends with Debug and Release built from scratch with warnings as errors and no warning,
the fast gate 13 of 13 in both, `scripts/check_tree.sh` passing, and `scripts/restyle_fortran.py` and
`scripts/format_use_blocks.py` run on every Fortran file touched. Every phase's exit compares the toys' digests and
the identity set with Phase 0's. Phase 7 adds `scripts/check_embed.sh`, `scripts/check_toy_offstate.sh --exec`,
`scripts/check_install.sh --require-gpu` and `scripts/release_gate.sh --allow-dirty`.

## 6. Acceptance

1. **Item 1.** In the tester of `mlxf_test_utils`, a comparison refused for each of the five causes prints a line
   that names the cause and its values, and a comparison failed in one element of a rank-3 array prints that
   element's three subscripts, its value, its reference and its bound. The record is gone after the next assertion.
   No suite's count of checks changes.
2. **Item 2.** For each of the six classes other than `%none`, at least one failure an existing test already
   provokes through `status` is also held to its class (for `%memory`: the buffer beyond `max_buffer_length` of
   `unit_core`, on a GPU). After a success following a failure the class is still the failure's, as the message is.
   Every one of the 90 calls names a class.
3. **Item 3.** The counter is 0 after `mlx_eval`, `mlx_async_eval`, `mlx_to`, `mlx_to_alloc`, `mlx_view`,
   `mlx_item` and `mlx_save`, and grows by a known number over a fixed sequence of operators, on both devices. With
   a limit of 100 the 101st operator stops with status 86 and decision 13's message (the guard); with a limit set, a
   compiled function's trace and a failing callback still return their statuses. With no limit, decision 15's bound
   holds. The leak gates of `unit_array` and `unit_transforms` pass unchanged.
4. **Item 5.** `mlx_print` writes, to a scratch file, text equal character for character to the tester's own
   formatting of the host values, for the fourteen dtypes (float64 on the CPU device) at ranks 0 to 4, an empty array, a strided view, and an
   array beyond the limit in each dimension; uint64 2^63 and 2^64 - 1 print exactly. An empty and a stale array, and
   a unit that is not open, return a status.
5. **Item 6.** For ranks 1 to 4, every dimension, strides 1, 2 and -1, and the bounds at both ends, the
   one-dimension forms equal the full forms bit for bit on both devices; a bound outside the extent and a `dim`
   outside the rank stop as the full form does. The rewritten test calls leave every digest unchanged.
6. **Item 4.** The 29 entries of decision 22 each show at least one example in `docs/reference/api_reference.md`;
   `generate_api_reference.py --check` passes and its self-test gains a plant (an example edited in a tester
   changes the reference).
7. **Timing.** `mlxf_example_timing` builds and runs against the installed package in `check_install.sh`, on a GPU
   and on a CPU-only MLX; every Fortran block of the page is the program's. Its times are printed, never judged.

**Planted violations,** each shown to fail its named check and removed: a call of `mlxf_report` without a class
(`errclass`); the reset left out of one evaluating procedure (acceptance 3); the adoption with `status` made to stop
on the limit (acceptance 3, the trampoline's test); an example marker without its end, one naming a name that is not
public, and one enclosing an assertion (`apiex`); a block of the page edited away from the program (`docex`).

**Reported, not gated:** decision 16's numbers; every time; the fast gate's seconds before and after. **Reserved
for the maintainer:** the read of the five names and two specifics in the public block (the report shows the block's
diff and each new entry of the reference); whether the build limit gets a default later.

## 7. Common rules and stop conditions

- No file outside the table. No tolerance, bound, seed, fixture or count changed to pass; a failing gate is a
  diagnosis task. Git is read-only: nothing is committed or pushed.
- A new rule comes with its check in `scripts/check_rules.py` and its planted violation, in the same phase.
- A decision with a recommendation is taken and recorded in Progress, never asked, unless it is a stop.

**Stops** (a report of what was found, its smallest case, the options and a recommendation):

- an existing test's status, message, digest, count or identity byte moves;
- a sixth public name, or a change to an existing dummy list, would be needed;
- the counter cannot be reset in one place for every evaluating procedure, or its cost leaves decision 15's bound;
- a class cannot be given to a call of `mlxf_report` from the seven of decision 9;
- a device-only dtype cannot be printed exactly through operations the library already has;
- the base is not the commit that holds K9 Part C's result, or the M5 holds another open run.

No ruling may waive: zero warnings in both builds, the unchanged statuses and messages, the identity set, the leak
gates, the off-state check of the toys.

## 8. Phases

### Phase 0: the base

Build Debug and Release from scratch, run the common gate and the release gates of Phase 7, record the hash, `git
status --short`, the counts (public names, guards, checks a suite) and the digests. Write into Progress: the four
local comparisons with their measure (decision 7); the 90 calls of `mlxf_report` with the class each will take, and
the memory messages with the table of decision 10; the calls of `mlx_slice` and `mlx_slice_update` under `src/test`
that restrict exactly one dimension; `bench_user_costs suite=costs` twice on each device with decision 15's range.

Exit: the gates pass on the base; the four inventories and the frozen range are in Progress; no call of
`mlxf_report` is left without a class of decision 9.

### Phase 1: a failed comparison says why and where

Decisions 4 to 7 in `mlxf_test_utils.f90` and its tester; the ledger line of rule `state` and the register's list.

Exit: acceptance 1; every suite's count and result are Phase 0's in both builds.

### Phase 2: the class of an error

Decisions 8 to 11: the vocabulary in `mlxf_defs`, the class in `mlxf_error`, the 90 calls, rule `errclass`, the
re-export, the tests; contract section 6 and page 1 of `docs/algorithms/`.

Exit: acceptance 2; the plant of `errclass` fails; no status or message of Phase 0 moved.

### Phase 3: the counter and the limit

Decisions 12 to 16: the counter in the registry, the reset in the evaluating procedures, the two public names, the
guard, the tests, the cost and the loop's measurement; contract section 8 and page 2.

Exit: acceptance 3 with its two plants; decision 15's bound; decision 16's four numbers in Progress.

### Phase 4: `mlx_print`

Decisions 17 and 18: the module, its tester in `unit_io`, the ledger line of rule `prints`; contract section 17.

Exit: acceptance 4 on both devices.

### Phase 5: one dimension of a section

Decisions 19 and 20: the two specifics, their tests in `unit_ops`, the rewritten calls; contract section 10.

Exit: acceptance 5; the toys' digests and the identity set are Phase 0's.

### Phase 6: examples in the reference

Decisions 21 and 22: the generator, rule `apiex`, the marked regions, the reference.

Exit: acceptance 6 with its three plants.

### Phase 7: timing guidance, documents and the report

Decisions 23 and 24. The quickstart and the README name the new aids in a line each; the release notes, the code
map and the reference are current. Run the release gates. Write
`AI_notes/notes/completed/mlxf_user_aids_report.md` in the how-to's order, with the public block's diff,
the text for the roadmap's row and the history's entry, and a commit message.

Exit: acceptance 7; every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_user_aids.md` | Progress | 0, 1, 2, 3, 4, 5, 6, 7 |
| `src/test/framework/mlxf_test_utils.f90`, `mlxf_test_utils_tester.f90` | the cause and the worst element | 1 |
| `src/core/ops/mlxf_ops_reduce_tester.f90`, `mlxf_ops_math_tester.f90`, `src/core/fft/mlxf_fft_nd_tester.f90`, `src/core/linalg/mlxf_linalg_mm_tester.f90` | the local comparisons, if needed | 1 |
| `AI_notes/specification/architecture_principles.md` | the list of allowed state | 1 |
| `scripts/check_rules.py` | the ledgers of `state` and `prints`; rules `errclass` and `apiex`; the files of `docex` | 1, 2, 4, 6, 7 |
| `src/defs/mlxf_defs.f90` | `MLX_ERROR_CLASSES` | 2 |
| `src/core/runtime/mlxf_error.f90`, `mlxf_error_tester.f90` | the class, `mlx_last_error_class` | 2 |
| `src/core/` (the files that call `mlxf_report`) | the class argument | 2 |
| `src/core/fast/mlxf_fast_tester.f90`, `src/core/compile/mlxf_compile_tester.f90`, `src/core/io/mlxf_io_tester.f90` | the class held on failures these testers already provoke (acceptance 2) | 2 |
| `src/core/mlxf.f90`, `test/consumer/mlxf_api_names.f90` | the public block and its list | 2, 3, 4 |
| `src/core/runtime/mlxf_registry.f90`, `mlxf_registry_tester.f90` | the counter and the limit | 3 |
| `src/core/array/mlxf_array.f90`, `mlxf_array_lifetime.f90`, `mlxf_array_evaluation.f90`, `mlxf_transfer_copy.f90`, `mlxf_transfer_borrow.f90`, `mlxf_array_tester.f90` | the count and the reset | 3 |
| `src/core/io/mlxf_io.f90`, `mlxf_io_tester.f90` | the reset in the saves; the tests of `mlx_print` | 3, 4 |
| `src/test/framework/mlxf_test_registry.f90` and the guard groups' tester | `guard_build_limit`; a row for a new tester; the guards of the one-dimension sections (Phase 5: acceptance 5's stops) | 3, 4, 5 |
| `src/test/bench/mlxf_bench_user_costs.f90` | the loop of decision 16, if needed | 3 |
| `src/core/io/mlxf_print.f90`, `src/core/io/io.inf` | `mlx_print` (new) | 4 |
| `src/core/ops/mlxf_ops_shape.f90`, `mlxf_ops_index.f90` and their testers | the one-dimension specifics | 5 |
| `src/test/` (the files that call `mlx_slice` or `mlx_slice_update`) | the rewritten calls | 5 |
| `scripts/generate_api_reference.py` | the examples; the section of the new module `mlxf_print` (Phase 4) | 4, 6 |
| `src/core/` (testers, `*_tester.f90`) | the marked regions | 6 |
| `docs/reference/api_reference.md`, `AI_notes/specification/code_base_map.md` | regenerated (the map also in 1, for the tester's description) | 1, 2, 3, 4, 5, 6, 7 |
| `docs/reference/binding_contract.md` | sections 6, 8, 10 and 17 | 2, 3, 4, 5 |
| `docs/algorithms/01_lifetime_and_errors.md`, `02_evaluation_and_memory.md` | the classes; the counter | 2, 3 |
| `docs/guides/time.md`, `test/consumer/mlxf_example_timing.f90` | the timing page and its program (new) | 7 |
| `test/consumer/CMakeLists.txt`, `scripts/check_install.sh` | the program built and run | 7 |
| `.github/ISSUE_TEMPLATE/performance.md` | the template (new) | 7 |
| `README.md`, `docs/guides/quickstart.md`, `docs/release_notes/0.1.0.md` | a line for each aid | 7 |
| `AI_notes/notes/completed/mlxf_user_aids_report.md` | the report (new) | 7 |

## Progress

(one entry per phase, written by the run)

### Phase 0: the base (2026-12-02, 06:49 to 07:20, M5 Ultra, local)

**Base.** HEAD `c4b6c885de727662819dbfb94e1fd41c24177c8b` (the toys' catch-up on top of K9 Part C `f9843fb` and this
plan); `git status --short` empty at the start: the working tree is the base. No other run on the M5. Machine: macOS,
Apple M5 Ultra, 30 cores, 96 GB; Homebrew GCC 16.2.0 (`gfortran-16`), CMake 4.5.1, MLX 0.32.4, mlx-c 0.8.0,
FFTW 3.3.11. Trees configured by hand (`-DBUILD_TESTS=ON -DFORTLS=OFF -DMLXF_WERROR=ON`, prefix the tree) under the
run's `scratch/build_{debug,release}`.

**Files changed:** this plan (Progress) only.

**Exit items.**

| Item | Result | Evidence (under `KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep/base`) |
| --- | --- | --- |
| Debug and Release from scratch, warnings as errors | both built, 0 warnings (*measured*) | `KEEP/build_{debug,release}.log` |
| fast gate | 13 of 13 in both; Debug ctest 58.39 s, script 69.21 s, load 1.82; Release 28.35 s, script 39.26 s, load 3.15 (*measured*); no budget warning this time | `KEEP/gate_debug.log`, `KEEP/gate_release.log` |
| static gate (`check_tree.sh`) | passed (first step of each fast gate and of the release gate) | same logs |
| release gates of Phase 7 | `release_gate.sh --allow-dirty --jobs 24` passed in 161 s: Debug and Release of the export, their fast gates (0 skips, 1 GPU opened), `check_install.sh --require-gpu` on each, `check_embed.sh`, `check_toy_offstate.sh --exec` (135, 402, 3744 and 810 lines equal) | `KEEP/release_gate_base.log`, `KEEP/release_gate_c4b6c88.log` |
| identity records | each config run twice entry by entry: 67 suites; 197 digest lines, equal between the two runs of each config (Debug's and Release's differ from each other, as host code compiled differently does) | `KEEP/{debug,release}/id{1,2}/` (`raw/`, `identity.txt`, `suite_checks.txt`, `digests.txt`), `KEEP/SHA256SUMS` |
| base executable | Release `mlxf_test_exec` (links `libmlxf.a` statically), SHA-256 `6c68983e01b3a41c38ddeb59dba7e51a52f5e86bdb65e85cd4cad78a3439f447` | `KEEP/exe/` |
| the four inventories and the frozen range | below | `KEEP/report_classes.tsv`, `KEEP/slice_classified.tsv`, `KEEP/bench/` |

**How a later phase compares.** `KEEP/identity.sh TREE OUT` runs the 13 entries of the fast gate one by one and writes
the normalized record (times and addresses masked); `KEEP/compare_identity.py KEEP/<cfg>/id1/identity.txt
KEEP/<cfg>/id2/identity.txt OUT/identity.txt` fails when a line stable on the base is missing or changed and lists
the lines a phase adds. The lines that vary between the base's two runs are ignored by their form: the GPU adjoint
errors of the T-series (atomic sums), one ns timing, the count of GPU pull bits, and in Debug whether a freed address
was reused. Because of that last, **the suite `registry` has 35, 36 or 37 checks on the base** (*measured*: Debug 35
and 36, Release 37 and 37): its count is compared as that range; every other suite's count is exact
(`KEEP/release/id1/suite_checks.txt`, 14,463 checks in Release). Digests are compared exactly, per configuration.

**Counts on this base against the plan's (at `523d43b`).**

| Count | Plan | Base | Note |
| --- | --- | --- | --- |
| public names (`scripts/list_public_api.py`) | 317 | 317 (*exact*) | `KEEP/public_names.txt`; no `scripts/public_api_released.txt` yet |
| calls of `mlxf_report` | 90 in 11 files | 90 in 11 (*exact*) | |
| calls of `mlxf_check` | 494 in 33 | 494 in 33 (*exact*) | |
| calls of `mlxf_fail` | 185 in 25 | 188 in 25 (*exact*) | grown with K9 Part C; no decision rests on it |
| calls of `shaped_error` | 136 in 6 | 136 in 6 (*exact*) | |
| calls of `judge_error` | 25 in 8 | 25 in 8 (*exact*) | |
| a status compared with 1 | one line | none (*exact*) | the one hit, `count(self%best == 1)` of `mlxf_bench_workflow_match`, is not a status |
| guard members (`GUARDS(n)`) | 34 | 37 (*exact*) | the safeguards added three; decision 13's guard makes it 38, not 35 |
| fast gate entries (`MLXF_CTEST_BUDGET`) | 13 | 13 (*exact*) | |
| rule `state`, `mlxf_test_utils.f90` | 5 | 5 (*exact*) | |
| rule `prints` ledger | empty | empty (*exact*) | |
| `mlxf_ops_shape.f90`, `mlxf_ops_index.f90` | 865, 738 lines | 865, 738 (*exact*) | |
| calls of `mlx_slice`/`mlx_slice_update` under `src/test` | 79 | 88 (86 and 2) (*exact*) | the catch-up added calls; 79 restrict exactly one dimension (below) |

**Decision 7: the four local comparisons** (*read*).

| Comparison | Its measure | Verdict |
| --- | --- | --- |
| `rel_error`, `mlxf_ops_math_tester.f90` | max of \|y - ref\| / max(1, \|ref\|) over a float32 or float64 result read as rank 1; huge on a NaN in the result | **the same measure** as the owner's with `bound = abs(ref)` (the owner also checks the shape and refuses a non-finite reference, which the oracles here never give) |
| `rel_error`, `mlxf_ops_reduce_tester.f90` | the same quotient over the positions where the reference is not NaN, the result first converted from any dtype (`values_of`: integers, positions); huge on a size mismatch or a NaN where a value is expected | **another measure, kept**: its oracle returns NaN for an undefined reduction (line 187) and it reads integer results, both of which the owner refuses |
| `compare`, `mlxf_linalg_mm_tester.f90` | \|got - ref\| / max(1, bound) of a float32 result after a shape check, accumulated with `nan_max`; plus `zeroed`, that a result is exactly 0 where the bound is 0, and the shape failure kept apart (`res%shaped`) | **the same measure** for the error; the `zeroed` and `shaped` records are another check, kept |
| `compare`, `mlxf_fft_nd_tester.f90` | max \|got - ref\| over complex values, divided by max(1, max \|ref\|) (one scale for the whole array), a float32 result read as complex | **another measure, kept**: complex, and a norm-wise scale, not element-wise |

**Decision 10: the class each call of `mlxf_report` takes** (90 of 90, all within decision 9; *read*, the
procedure and message of each in `KEEP/report_classes.tsv`): 54 `%argument`, 15 `%memory`, 12 `%file`,
5 `%callback`, 2 `%unsupported`, 2 `%mlx`.

| File | Lines (at the base) | Class |
| --- | --- | --- |
| `mlxf_array_closure.f90` | 50 | `%callback` |
| `mlxf_transfer_borrow.f90` | 45, 49, 58, 118, 169, 220, 271, 322, 373, 424, 475, 587, 594, 679, 697, 715, 733, 751, 769, 787, 805 | `%argument` |
| `mlxf_transfer_borrow.f90` | 63 (MLX returned no storage) | `%mlx` |
| `mlxf_transfer_borrow.f90` | 598, 603 (`posix_memalign` failed) | `%memory` |
| `mlxf_transfer_copy.f90` | 152, 156, 167, 339, 341, 438, 443, 489, 556, 623, 690, 757, 824, 891, 958 | `%argument` |
| `mlxf_transfer_copy.f90` | 493, 560, 627, 694, 761, 828, 895, 962 (the destination could not be allocated) | `%memory` |
| `mlxf_compile.f90` | 249 (callback did not allocate outputs) | `%callback` |
| `mlxf_compile.f90` | 263 (payload deallocation failed) | `%memory` |
| `mlxf_export.f90` | 140 (an earlier application failed: a refused object) | `%argument` |
| `mlxf_fast.f90` | 306, 485, 489 (an empty input; a spec without the source its backend needs) | `%argument` |
| `mlxf_io.f90` | 114, 417, 429, 438 | `%argument` |
| `mlxf_io.f90` | 120 (safetensors has no float64 in MLX), 201 (GGUF dtypes) | `%unsupported` |
| `mlxf_io.f90` | 289, 307, 328, 339, 341, 343, 346, 362, 368, 377, 390, 394 | `%file` |
| `mlxf_ops_index.f90` | 364, 376, 380, 394, 401, 417, 421, 428 | `%argument` |
| `mlxf_device.f90` | 240 | `%argument` |
| `mlxf_registry.f90` | 51, 57 (the handle table could not be allocated or grow) | `%memory` |
| `mlxf_registry.f90` | 62 (an object registered twice: a handle the library refuses) | `%argument` |
| `mlxf_transforms.f90` | 147 (MLX returned another number of gradients) | `%mlx` |
| `mlxf_transforms.f90` | 408, 410, 444 (a callback's products) | `%callback` |
| `mlxf_transforms.f90` | 458, 467 (payload deallocation failed) | `%memory` |

No call is left without a class of decision 9.

**Decision 10: the memory messages and the table** (*read* in MLX's source at the tag `v0.32.4`, `git show` of
`~/src/mlx`, whose checkout is 141 commits past it; *measured* here). The messages this machine produced: the
recovery gate of `unit_core` on both devices, `[metal::malloc] Attempting to allocate 62620958720 bytes which is
greater than the maximum allowed buffer size of 62620631040 bytes. at mlx/c/array.cpp:352` (the save of `unit_io`
fails in the same allocator, its message not printed); the loop of contract section 8, `[metal::malloc] Resource
limit (499000) exceeded. at mlx/c/array.cpp:117`. MLX 0.32.4's allocators throw three memory messages:
`mlx/backend/metal/allocator.cpp` the two above and `[malloc] Unable to allocate <n> bytes.`, which
`mlx/backend/cuda/allocator.cpp` also throws. **Frozen table, two fragments:** `[metal::malloc]` and `[malloc]
Unable to allocate`. Not covered: CUDA's other failures (an out-of-memory error of the CUDA runtime) and a CPU-only
MLX's heap, which throw no message of their own in MLX's source; they stay `%mlx`.

**The loop of contract section 8 on the base** (context for decision 16, which measures the counter in Phase 3):
`a = a*0.999 + 0.001` never evaluated, a program built against the Release tree (`KEEP/../loop/`), stops between
step 240,000 and 250,000 with the resource-limit message and status 86, on the GPU and on the CPU device, twice each
(*measured*, load 2.4 to 2.6, maximum resident set 1.41 GB). The contract's "300000 steps stop, 100000 evaluate"
holds.

**Decision 20: the calls under `src/test` that restrict exactly one dimension** (*read*, each sliced array's shape
traced to where it is made; `KEEP/slice_classified.tsv` gives the shape, the evidence and the rewrite of each): 79
calls, every other dimension provably whole. Lines at the base; d is the restricted dimension; 859 and 860 of the
cartft workspace are the two calls of one statement.

| File (under `src/test`) | Calls | Lines (dimension) |
| --- | --- | --- |
| `bench/mlxf_bench_kernel_forms.f90` | 4 | 1511 (d1), 1519 (d1), 1521 (d1), 1831 (d1) |
| `bench/mlxf_bench_user_costs.f90` | 1 | 110 (d1) |
| `toys/cartft/mlxf_toy_cartft_workspace.f90` | 22 | 651 to 656 (d2), 660, 662, 664, 715, 716, 717, 718, 723, 724, 736, 745, 803, 855, 856, 859, 860 (d1) |
| `toys/polar/mlxf_toy_polarft_workspace_grad.f90` | 14 | 54, 57, 117, 118, 233 (d1), 237, 238, 239 (d2), 300, 304, 365, 371 (d1), 533 (d2), 552 (d1) |
| `toys/polar/mlxf_toy_polarft_workspace_lifecycle.f90` | 4 | 186, 189 (`mlx_slice_update`, d2), 228 (d1), 321 (d2) |
| `toys/polar/mlxf_toy_polarft_workspace_lists.f90` | 2 | 225, 226 (d1) |
| `toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90` | 6 | 290, 291, 292, 293, 300, 303 (d1) |
| `toys/polar/mlxf_toy_polarft_workspace_score.f90` | 14 | 117, 119, 120 (d3), 123 (d4), 214, 215 (d2), 430, 431 (d3), 433, 434, 440 (d2), 442, 443, 448 (d4) |
| `toys/polar/mlxf_toy_polarft_workspace_shiftmap.f90` | 2 | 513, 515 (d2) |
| `toys/projector/mlxf_toy_projector_workspace.f90` | 10 | 417, 418, 419, 420 (d1), 437, 438, 439 (d2), 442, 444, 446 (d1) |

Not rewritten, nine calls that restrict all three dimensions of a padded volume or two of a tile:
`bench/mlxf_bench_recon_pcg.f90` 249, 260, 750; `toys/recon/mlxf_toy_pcg_solver_tester.f90` 379, 392;
`toys/recon/mlxf_toy_reconstructor_pcg_workspace.f90` 153, 256, 269; `toys/polar/mlxf_toy_polarft_workspace_score.f90`
124.

**Decision 15: the frozen band** (*measured* on the base, frozen here). `mlxf_test_exec test=bench_user_costs
suite=costs device=<d>` of the Release tree, interleaved cpu, gpu, cpu, gpu, nothing else of the run's running, load
2.2 to 2.3. For each line with a median, the two medians m1 and m2 give lo = min, hi = max, w = hi - lo; after Phase 3
a median passes inside [lo - w, hi + w]. `KEEP/bench/range.py KEEP/bench/costs_<d>_1.log KEEP/bench/costs_<d>_2.log
NEW...` judges new logs; Phase 3 runs the same protocol (two runs each device, interleaved).

| Line (µs) | cpu m1, m2 | cpu band | gpu m1, m2 | gpu band |
| --- | --- | --- | --- | --- |
| evaluation at every step | 11.73, 11.05 | 10.37 to 12.41 | 209.61, 149.90 | 90.19 to 269.32 |
| steps evaluated once at the end | 4.60, 4.33 | 4.06 to 4.87 | 6.82, 6.49 | 6.16 to 7.15 |
| one element by `mlx_item(mlx_slice)` | 11.17, 12.25 | 10.09 to 13.33 | 19.92, 20.25 | 19.59 to 20.58 |
| the whole 4096-element array by `mlx_to` | 0.15, 0.16 | 0.14 to 0.17 | 0.14, 0.15 | 0.13 to 0.16 |
| 2a of 64 MiB: `mlx_from`, `mlx_to` | 2827.88, 2869.13 | 2786.63 to 2910.38 | 3509.76, 3340.01 | 3170.26 to 3679.51 |
| 2a of 64 MiB: `mlx_alloc`, `mlx_view` | 4744.77, 4740.72 | 4736.67 to 4748.82 | 4614.11, 4585.03 | 4555.95 to 4643.19 |
| `exp(x)*2+1` called directly | 16.70, 14.17 | 11.64 to 19.23 | 154.27, 153.95 | 153.63 to 154.59 |
| the same through `mlx_function` | 15.80, 14.58 | 13.36 to 17.02 | 154.86, 206.40 | 103.32 to 257.94 |
| the same compiled, warm | 11.80, 11.97 | 11.63 to 12.14 | 141.30, 140.70 | 140.10 to 141.90 |

Some bands are narrow (the GPU's direct call, 0.96 µs wide, and the copy of 4096 elements, printed to 0.01 µs): they
are frozen as decision 15 defines them, not widened.

**Decisions taken under delegation.**

- *The calls of decision 20 are those whose other dimensions are provably whole*, including ten whose restricted
  dimension is a proper subrange only for some runtime counts (lifecycle 321 when `sec_nrefs > 1`; score 117, 119,
  120, 430, 431 when there is more than one particle tile, 123, 440, 442, 443, 448 when more than one reference tile)
  and shiftmap 513 (`1:min(nalpha, nord)`, whole when `nalpha >= nord`). Reason: each is written as a section of one
  dimension, and the one-dimension form builds the full form's spec (decision 19), so the result is the same, bit
  for bit, whether the range covers the dimension or not; the digests of Phase 5 check it. The count is 79.
- *Classes at the edges of decision 9:* a spec without the source its backend needs (`mlxf_fast.f90` 485) is
  `%argument`, not `%unsupported`, since the build can run it when the source is given; an object registered twice
  (`mlxf_registry.f90` 62) and a refused exporter after a failure (`mlxf_export.f90` 140) are `%argument`, a handle or
  object the library refuses; a failed deallocation of a payload is `%memory`.
- *The identity set* is the record above (statuses of the 13 entries, every stable line of their output, the
  digests, the counts), compared by the two scripts; the registry suite's count is compared as its base range 35 to
  37.

**What it means, in short.** The base builds without a warning, passes every gate including the release gates,
and its digests and test output are reproducible run to run except for a handful of known lines. The plan's
inventories hold on this base with three counts moved and none that a decision rests on: the guards are 37 (the
new guard makes 38), the calls of `mlxf_fail` 188, and the calls of `mlx_slice` 88, of which 79 restrict one
dimension. Every call of `mlxf_report` has a class, the memory table is two fragments, and the bench band that judges
Phase 3 is frozen. Nothing is validated on NVIDIA.

### Phase 1: a failed comparison says why and where (2026-12-02, 07:05 to 07:25, M5 Ultra, local)

**Base** `c4b6c88` with Phase 0's Progress. **Files changed:** `src/test/framework/mlxf_test_utils.f90`,
`src/test/framework/mlxf_test_utils_tester.f90`, `src/core/ops/mlxf_ops_math_tester.f90`,
`src/core/linalg/mlxf_linalg_mm_tester.f90`, `scripts/check_rules.py` (the ledger line of rule `state`, 5 to 6),
`AI_notes/specification/architecture_principles.md` (the register's list of allowed state), `AI_notes/specification/code_base_map.md` (regenerated: the
tester's description changed; added to the file table's row with Phase 1, the phase's own scope), this plan.

**What was built.** `flat_error` now asks `checked_error(r, want, ref, bound, cause)` (public in the test library, a
function so that it keeps five dummies) and prints `    comparison refused: <cause>` when the cause is not empty:
the two ranks and shapes, the two shapes, the dtype by name, the transfer's status with `mlx_last_error()`, or the
first non-finite reference or bound with its value and Fortran subscripts. Every compared result whose error is
larger than the record's since the last assertion becomes the record (the sixth variable of the test library,
`worst`): its shape, the subscripts of its worst element (the first NaN, else the first maximum), and the value,
reference and bound of that element and of up to 2 neighbours each way along dimension 1 (*chosen*, decision 5).
`record_assertion` prints the record under a `FAIL:` line and clears it after every assertion, passed or failed.
`comparison_report()` returns the record's text for the tester. Decision 7: the math tester's `rel_error` is now
`shaped_error(r, ref, abs(ref))` and the error of the mm tester's `compare` is `checked_error` (its shape record,
its read and its `zeroed` check kept); the reduce tester's `rel_error` and the FFT tester's `compare` are another
measure and are kept, as Phase 0 found. Arithmetic is unchanged: every printed error of both testers equals the base's.

**Exit items.**

| Item | Result | Evidence (`KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep`) |
| --- | --- | --- |
| acceptance 1, the five causes | `test_refused_comparisons` (rank, shape, dtype int32, a NaN reference at (2, 3), an infinite bound at (1, 2)) and `test_failed_read` (a custom kernel whose source does not compile, on the GPU: status 1 and MLX's compiler message) each assert huge and the cause's text, and `shaped_error` prints each line in the test's output | `KEEP/phase1/release/raw/unit_core.log`, `KEEP/phase1/debug/raw/unit_core.log` |
| acceptance 1, the worst element | `test_worst_element`: one element of a (4, 5, 3) result off by 0.5 is recorded as `(3, 4, 2)` with its value, reference and bound and the window (1 to 4, 4, 2); a smaller error keeps the record, a larger replaces it, a NaN result is +infinity recorded at its first NaN, and the record is empty after the next assertion | same |
| a planted failure of a value prints its line | an assertion `err <= 0.1` planted after the comparison above printed the record under its `FAIL:` line; the plant was removed (the tester compared equal to its copy) | `KEEP/phase1/plant_value.log` |
| every suite's count and result the base's | Release and Debug, each entry run one by one (`identity.sh`) and compared with Phase 0's two runs: every status 0, all 197 digest lines equal per configuration, every other suite's count equal; `test_utils` 7 to 29 (this phase's tests), `registry` 36 (Release) and 37 (Debug) inside its base range 35 to 37; the only added lines are the tester's own and the cause line printed twice by a negative control of `unit_ops` (`test_error_reductions`, a NaN reference it refuses on purpose) | `KEEP/phase1/{release,debug}/compare.txt` |
| builds and gates | Debug and Release from scratch with warnings as errors, no warning; fast gate 13 of 13 in both: Debug ctest 53.76 s (script 64.48 s, load 4.25), Release 23.33 s (34.03 s, load 3.46) (*measured*; the base's 58.39 s and 28.35 s: no time added); `check_tree.sh` passed; both formatters run on the four Fortran files | `KEEP/phase1/gate_{debug,release}.log`, `KEEP/phase1/p1_build_{debug,release}.log` |

**An intermittent failure of the base, found here (not caused by this phase; nothing changed for it).** The first
Debug identity run failed one assertion of `unit_kernels`, `T6 graph gpu dens adjoint float32 within its frozen
tolerance on the gpu` (4.45e-8 against the gate 2 x 2.0056e-8 = 4.01e-8; its ceiling is 1e-5). The GPU's
scatter-add sums in an order that changes from run to run. `unit_kernels suite=reconstructor device=gpu`, run
1,000 times with the **base's** Release executable, failed this assertion 3 times (largest 4.47e-8); 1,000 times
with this phase's Debug build, 2 times (largest 4.70e-8); 200 runs each of the base's and this phase's Release, none
(*measured*, load 1.6 to 3.0; `KEEP/phase1/t6/`). The repeated Debug identity run passed and is the one compared
above; the failed one is kept (`KEEP/phase1/debug_run1_t6fail/`). The tolerance is not this run's to change: the
report gives it to the maintainer (the frozen T6 GPU row sits at the edge of the run-to-run spread, about 3 in 1,000).

**Decisions taken under delegation.**

- *`checked_error` is a function with the cause as its fifth dummy* (rule `arity` refused the subroutine form with
  six). It is public in the test library so that the tester can read a cause without parsing standard output and the
  mm tester can use the owner's measure.
- *The window is 5 elements at most and stops at the extent*; a rank-0 result shows its one element.
- *The cause is printed at once and is not kept in the record*: decision 4 prints it when the comparison is
  refused, and a refused comparison has no worst element.
- *The failed read is provoked by a custom kernel whose source does not compile* (the cheapest evaluation that
  fails with a status on the GPU); without a GPU it skips as other GPU checks do.

**What it means, in short.** A refused comparison now says why in one line, and a failing judgment shows the worst
element and its neighbours, for all 136 calls as they stand. Nothing else in the output changed. The base has a GPU
row that fails about 3 times in 1,000 runs, which the maintainer should know about.

### Phase 2: the class of an error (2026-12-02, 07:23 to 07:40, M5 Ultra, local)

**Base** `c4b6c88` with Phases 0 and 1. **Files changed:** `src/defs/mlxf_defs.f90` (`MLX_ERROR_CLASSES`),
`src/core/runtime/mlxf_error.f90` (the class, `mlx_last_error_class`, the table of fragments, `mlxf_report`'s third
argument), the eleven files that call `mlxf_report` (`mlxf_transfer_borrow`, `mlxf_transfer_copy`,
`mlxf_array_closure`, `mlxf_compile`, `mlxf_export`, `mlxf_fast`, `mlxf_io`, `mlxf_ops_index`, `mlxf_device`,
`mlxf_registry`, `mlxf_transforms`: the 90 calls and an import of `MLX_ERROR_CLASSES` from `mlxf_defs`),
`src/core/mlxf.f90` (the re-export), `test/consumer/mlxf_api_names.f90` (`list_public_api.py --write`, 319 names),
`scripts/check_rules.py` (rule `errclass` with its self-test), the testers `mlxf_error_tester`, `mlxf_fast_tester`,
`mlxf_compile_tester`, `mlxf_io_tester` (the last three added to the file table with Phase 2: acceptance 2 asks
for the class on failures they already provoke), `docs/reference/binding_contract.md` (section 6),
`docs/algorithms/01_lifetime_and_errors.md`, `docs/reference/api_reference.md` and `AI_notes/specification/code_base_map.md` (regenerated), this
plan.

**What was built.** `MLX_ERROR_CLASSES` in `mlxf_defs` with decision 9's seven members and values. The last error is
one record (message and class), so rule `state` keeps its one entry for `mlxf_error`. `mlx_last_error_class()`
returns the record's class; a success changes neither field. `mlxf_report(proc, msg, err_class, status)` takes the
class as a required third argument; each of the 90 calls names the class Phase 0 gave it. MLX's handler sets
`%mlx`, unless the message holds a fragment of the table: `[metal::malloc]` and `[malloc] Unable to allocate`
(Phase 0's frozen pair) are `%memory`, and `returned a non-zero value` is `%callback` (below). No status value and
no message changed. Rule `errclass`: every call of `mlxf_report` in `src/core` and `src/defs` (testers aside)
names `MLX_ERROR_CLASSES%<a class other than none>` as its third argument; a self-test plants a call without one
on every run.

**Exit items.**

| Item | Result | Evidence (`KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep`) |
| --- | --- | --- |
| acceptance 2, each class on a real failure | `%argument`: 6 elements copied into 5 (`mlxf_error_tester`); `%memory`: the buffer beyond `max_buffer_length`, on both devices (the recovery gate, GPU present); `%mlx`: a custom kernel whose source does not compile, on the GPU (`mlxf_fast_tester`); `%unsupported`: an int64 GGUF save (`mlxf_io_tester`, both devices); `%file`: a symbolic link as the destination (`mlxf_io_tester`); `%callback`: a failing callback and a callback that allocates no output (`mlxf_compile_tester`) | `KEEP/phase2/{release,debug}/raw/unit_{core,fast,io,compile}.log` |
| acceptance 2, a success after a failure | after the refused copy, a copy of 6 into 6 succeeds and the message and the class are still the failure's | same, `unit_core` |
| every one of the 90 calls names a class | rule `errclass` passes on the tree; `check_rules.py` 215 files, every rule holds | `KEEP/phase2/gate_*.log` (static gate) |
| the plant of `errclass` fails | the class of `mlxf_device.f90`'s one call removed: `errclass: a call of mlxf_report names no class ...` at line 241, exit 1; restored (compared equal to its copy), the rule passes again | `KEEP/phase2/plant_errclass.log` |
| no status or message of Phase 0 moved | Release and Debug, each entry run one by one and compared with Phase 0's two runs: every status 0, the 197 digest lines equal per configuration, every stable line present; the counts move only where this phase added assertions (`compile` 63 to 67, `error` 14 to 19, `fast` 94 to 95, `io` 917 to 921) and in Phase 1's `test_utils` | `KEEP/phase2/{release,debug}/compare.txt` |
| builds and gates | Debug and Release from scratch with warnings as errors: Release first stopped on `-Wfunction-elimination` (an impure `mlx_last_error_class()` as a later operand of `.and.` in the error tester), fixed by its own statement; then no warning in either. Fast gate 13 of 13: Debug ctest 54.69 s (script 65.43 s, load 4.35), Release 27.58 s (38.30 s, load 3.01) (*measured*; base 58.39 s and 28.35 s); `check_tree.sh` passed; both formatters run on every Fortran file touched | `KEEP/phase2/gate_{debug,release}.log`, `KEEP/phase2/p2_build_*.log` |
| public names | 319 (*exact*, `scripts/list_public_api.py`): 317 and `MLX_ERROR_CLASSES`, `mlx_last_error_class` | `test/consumer/mlxf_api_names.f90` |

**Decisions taken under delegation.**

- *mlx-c's closure message is `%callback`.* After a Fortran callback returns a failure, mlx-c 0.8.0 raises its own
  error, `mlx_closure returned a non-zero value` (and the `_kwargs`, `_value_and_grad`, `_custom` and `_custom_jvp`
  forms), which replaces the library's report as the last error, as it already replaced the message. Read
  literally, decision 10 makes it `%mlx`, and then no failing callback could ever show `%callback`, which decision 9
  defines and acceptance 2 requires. The table of decision 10 therefore holds a third fragment, `returned a non-zero
  value`, giving `%callback`: `git grep` finds the phrase in mlx-c 0.8.0's `closure.cpp` only and nowhere in MLX
  0.32.4. Nothing else changed: the message stays mlx-c's. The alternative, keeping the class a trampoline reported
  across MLX's following message, needs more state for no gain while the fragment is unique.
- *The record holds message and class together* (`last`, one variable), so the ledger of rule `state` does not grow.
- *The dummy is named `err_class`* (not `class`, a keyword of the language); the component too.
- *Where a long call line was wrapped:* the calls that the class pushed past 120 columns were wrapped in the house
  form, except sixteen calls of `mlxf_transfer_copy.f90` left on one line (up to 133 columns), since wrapping them
  took the file to 1,002 lines against rule `size`'s 1,000; it has 994.
- *`MLX_ERROR_CLASSES` links to contract section 5 in the reference,* as every constant of `mlxf_defs` does (the
  generator maps a module to a section); its contract text is in section 6.

**What it means, in short.** A program can now ask what kind of failure the last error was, beside its message,
with every status and message exactly as before. Every failure the library finds itself names its class at the
place it is found, and the rule keeps it so. MLX's own errors are classed from their message: memory, callback or
MLX. CUDA's other memory messages are not recognized (not observed here) and stay `%mlx`.

### Phase 3: the counter and the limit (2026-12-02, 07:34 to 07:50, M5 Ultra, local) — STOPPED on decision 15

**Base** `c4b6c88` with Phases 0 to 2. **Files changed:** `src/core/runtime/mlxf_registry.f90` (the count and the
limit as components of the registry's table, so no new variable of state; `mlx_built_since_eval`,
`mlx_set_build_limit`, `registry_count_built`, `registry_evaluated`), `src/core/array/mlxf_array_lifetime.f90`
(the count in `mlxf_adopt`), `mlxf_array_evaluation.f90`, `mlxf_transfer_copy.f90`, `mlxf_transfer_borrow.f90`,
`src/core/io/mlxf_io.f90` (the reset), `src/core/mlxf.f90` and `test/consumer/mlxf_api_names.f90` (321 names),
`src/core/array/mlxf_array_tester.f90`, `src/core/io/mlxf_io_tester.f90`, `src/test/framework/mlxf_test_registry.f90`
(`guard_build_limit`, 38 members), `docs/reference/binding_contract.md` (section 8),
`docs/algorithms/02_evaluation_and_memory.md`, `docs/reference/api_reference.md` and `AI_notes/specification/code_base_map.md` (regenerated), this
plan. `mlxf_array.f90` and `mlxf_bench_user_costs.f90` needed no change (the loop runs as a program of its own).

**What was built.** `mlxf_adopt` counts each adopted array after it is registered (`registry_count_built`: one
addition, and with no limit one comparison). Every call that submits an evaluation hands its mlx-c status to
`registry_evaluated`, which sets the count to 0 on success and then checks as `mlxf_check` did: `mlx_eval` (one and
list), `mlx_async_eval`, `mlx_buffer_size`, the copy of `mlx_to`/`mlx_to_alloc`, `mlx_view`, the eight `mlx_item`
forms and the three saves; the reset is in one place. Above a limit an adoption without `status` stops with
decision 13's message; one with `status` counts and never stops.

**Exit items.**

| Item | Result | Evidence (`KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep`) |
| --- | --- | --- |
| acceptance 3, the counter | on both devices: 0 after `mlx_eval`, 3 after three operators of two arrays (*derived*: one result each), 0 after `mlx_eval`, `mlx_async_eval`, `mlx_to`, `mlx_to_alloc`, `mlx_view`, `mlx_item` (`test_built_count`) and `mlx_save` (`test_strided_view`); a refused copy leaves the count as it was | `KEEP/phase3/{release,debug}/raw/unit_{array,io}.log` |
| acceptance 3, the limit | `guard_build_limit`: under a limit of 100 the 101st operator stops, status 86, `mlxf: operator(+): 101 arrays built since the last evaluation (limit 100); evaluate at a batch boundary with mlx_eval`; its sibling `test_build_limit` builds 100 without a stop; with the count beyond a limit of 1, a compiled function's trace returns 0 and a failing callback its failure; the previous limit is returned and restored | `KEEP/phase3/*/raw/object_contracts.log`, `unit_array.log` |
| the two plants | the reset left out of the copy (`mlx_to`, `mlx_to_alloc`): 4 checks fail; the adoption with `status` made to stop: the trampoline's import stops the process, status 86 (`closure vector import: 101 arrays ...`); both removed (files compared equal to their copies) | `KEEP/phase3/plant_reset.log`, `KEEP/phase3/plant_status_stop.log` |
| the leak gates | `unit_array` and `unit_transforms` pass unchanged | identity records below |
| decision 16 | the loop `a = a*0.999 + 0.001`, never evaluated, in a child program built against the Release tree: on the GPU and on the CPU device, twice each, the last completed step is 249,499 with `mlx_built_since_eval()` = 997,996 (*measured*, 4 arrays a step: two scalar operands, two results), and step 249,500 stops with `[metal::malloc] Resource limit (499000) exceeded.`, status 86; load 2.3 to 2.4. Into contract section 8 and page 2 as "what this machine reached" | `KEEP/phase3/loop/` |
| identity and counts | Release and Debug, entry by entry against Phase 0: every status 0, 197 digest lines equal; counts move only where tests were added (`array` 232 to 258, `io` to 923, the guards 37 to 38) and as in Phases 1 and 2; `registry` 35, inside its base range | `KEEP/phase3/{release,debug}/compare.txt` |
| builds and gates | Debug and Release from scratch, warnings as errors: Release stopped twice on `-Wfunction-elimination` (the impure `mlx_built_since_eval()` as a later operand of `.and.` in the testers), fixed by reading it into a variable; then no warning. Fast gate 13 of 13: Debug ctest 58.05 s (script 68.82 s, load 1.99), Release 23.25 s (34.05 s, load 2.05) (*measured*); `check_tree.sh` passed; both formatters run on every Fortran file touched | `KEEP/phase3/gate_*.log`, `KEEP/phase3/p3_build_*.log` |
| **decision 15's bound** | **not met: the stop of section 7** (below) | `KEEP/phase3/bench/` |

**Decision 15: what was measured.** The protocol of Phase 0 (`bench_user_costs suite=costs`, cpu, gpu, cpu, gpu,
the Release tree, nothing else of the run's running), judged by `KEEP/base/bench/range.py` against the frozen band:

- First pair (load 5.05 at the start, right after the builds: not the quiet machine of the protocol): 5 of 9 CPU
  lines in, 5 of 9 GPU lines in (`judged.txt`).
- Second pair on the quiet machine (load 2.1 to 2.2), interleaved with **the base's own Release executable** as an
  A-A control: this phase's build leaves the band on 3 CPU and 4 GPU lines; **the base executable, run at the same
  time, leaves it on 2 CPU and 3 GPU lines** (`quiet_*.log`).
- Five more interleaved pairs per device (base, this phase, alternately; load 1.9): over 7 runs each, the median of
  this phase over the median of the base is 0.948 to 1.023 on every line, and every one of this phase's medians lies
  inside the base executable's own range of the same runs (`pairs/`, `paired.txt`, `paired.py`). The largest
  departures go both ways: the compiled call on the CPU is 5 % *faster*, the element read 2 % slower.

So the counter has no cost that these runs can see, but the frozen band, from two base runs, is narrower than the
base's own run-to-run spread (the GPU's direct call: band 0.96 µs wide, the base executable later at 155.49 and
157.58 µs against a band ending at 154.59 µs). Passing would need the band changed, which neither the plan nor a
ruling allows, and the standing delegation covers float32 floors only: the phase stops here.

**Options for the maintainer.** (a) Judge decision 15 by interleaved pairs against the base executable, as above:
the phase passes when every line's median over n >= 5 pairs stays inside the base's range of the same runs
(recommended: it measures the change and nothing else, and it passes now). (b) Re-freeze the band from more base
runs (for example 10) and judge two runs against it. (c) Keep the band and drop the counter's off state, which
the contract requires. Everything else in the phase is done and passes; nothing was relaxed.

**Decisions taken under delegation.**

- *The limit is a default integer* (`n`, `previous`), the counter `int64` (decision 12); 0 or below is no limit,
  so a negative limit needs no stop of its own.
- *The reset is one procedure, `registry_evaluated`*, called in place of `mlxf_check` where each evaluation's
  status is checked; `mlx_buffer_size`, which evaluates, resets too. A copy refused before it evaluates leaves the
  count.
- *A callback's own operators are not exempt from the limit*: they stop as any program error inside a callback
  does; only the adoptions with `status` (the trampolines' imports, the checked procedures) never stop. Exempting
  them would need state the plan does not give; the contract says to leave room for a trace.
- *Decision 16's loop is a program of its own* (`KEEP/phase3/loop/mlxf_loop_counter.f90`), as Phase 0's was: it
  writes the count after every step, so the last line is the count at the stop; the benchmark is unchanged.

**What it means, in short.** The counter and the limit work as decided, on both devices, with every status,
message and digest unchanged. The loop of the contract stops at 997,996 arrays on this machine. The cost check of
decision 15 cannot pass as frozen, because two base runs give a band narrower than the base's own noise; the
paired measurement shows no cost. The maintainer decides how decision 15 is judged.

#### Phase 3, resumed under ruling R1 (2026-12-02, 07:49 to 07:55) — STOPPED again on decision 15

Ruling R1 recorded under decision 15 in section 3. The judging script was written and its SHA-256 recorded before
the runs (`KEEP/phase3/bench/r1/judge_r1.py`, `d5ed85ae…`). The base executable is Phase 0's (SHA-256
`6c68983e…`, equal to `KEEP/base/SHA256SUMS`); the phase's is the Release tree's, current with the source
(`cmake --build` rebuilt nothing; SHA-256 `ef1ef550…`). The fresh set: 7 runs of each executable on each device,
base and phase alternately (cpu base, cpu phase, gpu base, gpu phase, seven times), load 1.57 to 1.68 at every run
(*measured*), nothing else of the run's running; all 28 runs exit 0 (`KEEP/phase3/bench/r1/runs.log`).

**Result** (`KEEP/phase3/bench/r1/judged.txt`): 17 of 18 lines pass. All nine CPU lines pass (ratios 0.993 to
1.035). Eight GPU lines pass (ratios 0.995 to 1.002). **One fails:** GPU `2a of 64 MiB: mlx_from, mlx_to`, the
phase's median 3328.08 µs against the base's 3218.89 µs, range 3024.82 to 3281.83 µs: ratio 1.034, under the cap,
but outside the base's range.

The line's medians, run by run (µs, *measured*):

| Set | Base executable | This phase's executable |
| --- | --- | --- |
| R1's fresh set (judged) | 3222.94, 3163.81, 3024.82, 3135.92, 3264.90, 3281.83, 3218.89 | 3309.01, 3328.08, 3319.03, 3425.84, 3278.26, 3508.09, 3502.13 |
| the set that prompted R1, five pairs | 3605.84, 3535.03, 3291.13, 3391.03, 3557.92 | 3451.82, 3515.96, 3398.90, 3541.95, 3376.96 |
| its quiet pair | 3317.83, 3564.12 | 3309.01, 3503.08 |
| Phase 0 (two runs) | 3509.76, 3340.01 | |

The line times one `mlx_from` and one `mlx_to` of 64 MiB on the GPU (about 3.3 ms, 41 GB/s). Of what this phase
added, that path runs one counted adoption (an integer addition and a comparison) and one reset; nothing else of
it changed. The base's runs in this set are the lowest of any set (3025 to 3282 µs, against 3291 to 3606 µs
before), and in the earlier set this phase's median was below the base's (ratio 0.976). Under R1 the fresh set's
result stands: this is a stop, and no third set was run.

**What the maintainer decides.** (a) Accept the line as noise of a 64 MiB copy: the other 17 lines pass, the
earlier set gave this line a ratio of 0.976, and the change cannot cost 0.1 ms on a path where it adds one integer
addition (recommended, with the line and both sets in the report). (b) Exclude the two 64 MiB lines of each
device, whose spread is several percent, from decision 15's judgement and judge the rest. (c) Another measurement,
fixed by him before it runs. Everything else of Phase 3 stands as recorded above.

#### Phase 3, resumed under ruling R2 (2026-12-02, 08:41) — decision 15 passes; Phase 3 DONE

Ruling R2 recorded under decision 15 in section 3, beneath R1. The set judged is R1's fresh set, already measured
(7 alternating runs of each executable per device, load 1.57 to 1.68); no new measurement. Script
`KEEP/phase3/bench/r1/judge_r2.py`, SHA-256 `ab2269599445ff095749373300cee5db1bbac47fc04c795f8db1dfce93b3e51c`,
output `KEEP/phase3/bench/r1/judged_r2.txt`; R1's judgement of the same set stays beside it (`judged.txt`).

**Result: all 18 lines pass** (*measured*, ratio of the medians, the phase's over the base's): CPU 0.993 to 1.035,
GPU 0.995 to 1.034; the largest are the CPU's `steps evaluated once at the end` (1.035) and the GPU's `2a of 64
MiB: mlx_from, mlx_to` (1.034), the line R1's range half failed. No line exceeds 1.05.

**The controls behind R2** (the controller's, 07:53 to 07:56, the GPU, 12 sets of 7 alternating runs of the same
two executables; kept on the controlling machine with the run's folder, `controls_r1/`, *read* from the ruling): on
the 64 MiB round trip the phase over the base is 0.94 to 1.04 over 8 sets with a median of 1.00, and the base over
itself 1.00 to 1.03 over 4; the range half failed 3 of the 8 sets on other lines at ratios of 1.003, 1.011 and
1.019; no ratio of any set exceeded 1.05 (largest 1.040).

**Decision 15 in order:** the band frozen in Phase 0 (failed by the base's own executable: the first stop), R1's
range and ratio on a fresh set (17 of 18; the second stop), R2's ratio alone on the same set (18 of 18). Every
set is kept under `KEEP/phase3/bench/`.

**Exit, all items:** acceptance 3 with its two plants, the leak gates, decision 16's four numbers, the identity
and the gates (all as recorded in the first Phase 3 entry above), and decision 15's bound under R2. Phase 3 is
done.

### Phase 4: `mlx_print` (2026-12-02, 08:42 to 09:00, M5 Ultra, local)

**Base** `c4b6c88` with Phases 0 to 3. **Files changed:** `src/core/io/mlxf_print.f90` (new), its tester
`src/core/io/mlxf_print_tester.f90` (new: the sub-suite `print` of `unit_io`), `src/core/io/io.inf`,
`src/core/mlxf.f90` and `test/consumer/mlxf_api_names.f90` (322 names), `src/test/framework/mlxf_test_registry.f90`
(the row of the sub-suite), `scripts/check_rules.py` (rule `prints`: its pattern and its ledger line),
`scripts/generate_api_reference.py` (the contract section of the new module; added to the file table's row with
Phase 4, since the reference must be current in this phase), `docs/reference/binding_contract.md`
(section 17), `docs/reference/api_reference.md` and `AI_notes/specification/code_base_map.md` (regenerated), this plan.

**What was built.** `mlx_print(a[, name, unit, limit, status])` as decisions 17 and 18 describe it: the header
`[name: ]<dtype> (<Fortran shape>)`, then rank 0 and 1 one value a line, rank 2 row by row (row i is `a(i, :)`), a
higher rank as its matrices under a label `(:, :, k, ...)`, values right-aligned to the widest one shown and one
blank apart, at most `limit` (8, *chosen*) rows, columns and matrices with `... the first m of n rows|elements`,
`... the first m of n columns` and `... the first m of n matrices`. The values are copied out flat in array element
order; uint8 and uint16 go through int32, uint32 through int64, uint64 through int64's bits (printed unsigned on the
host without overflow), float16 and bfloat16 through float32, all in the graph; float32 is written `ES16.8E2`
(9 significant digits), float64 `ES26.16E3` (17), complex64 `(re, im)`, booleans `T`/`F`. Refusals with status:
an empty or stale array and a limit below 1 (`%argument`), a unit that is not open or a failed write (`%file`).

**Exit items.**

| Item | Result | Evidence (`KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep`) |
| --- | --- | --- |
| acceptance 4 | the sub-suite `print`, 308 checks on both devices: the fourteen dtypes (float64 on the CPU device only) at ranks 0 to 4, written to a scratch unit and compared line by line, character for character, with the tester's own formatting of the host values; one layout held to literal text (a (3, 2, 2) int32 array under a limit of 2, and a rank-1 float32); uint64 2^63 and 2^64 - 1 print `9223372036854775808` and `18446744073709551615`; an array of no element writes its header alone; a transposed view prints the transpose's rows; a (10, 9, 10) array beyond the limit in each dimension under the default limit and a limit of 3; an empty array, a stale copy and a closed unit return a status of class argument, argument and file, a limit of 0 a status | `KEEP/phase4/{release,debug}/raw/unit_io.log` |
| rule `prints` | its pattern now also counts a variable given `output_unit` or `error_unit` in library code (writes through it reach the standard output, which the pattern did not see); the ledger gains `mlxf_print.f90` with 1 (decision 18); the tree passes. Plant: the ledger line removed, `prints: 1 new violation(s)`, exit 1; restored | `KEEP/phase4/plant_prints.log` |
| identity and counts | Release and Debug against Phase 0: every status 0, 197 digest lines equal; the only new counts are the sub-suite `print` (308) and `unit_io`'s three test groups; `registry` 36 and 37, inside its base range. One more line varies on the base, found here: `T1 graph gpu num exact ties` of the reconstructor prints 2.572768542e-7 or 2.794094239e-7 from run to run (GPU atomics); over 100 runs each, the base's executable gave the first 20 times, this phase's 22 (*measured*); it is treated as variable from here | `KEEP/phase4/{release,debug}/compare.txt`, `KEEP/phase4/ties/` |
| builds and gates | Debug and Release from scratch with warnings as errors, no warning; fast gate 13 of 13: Debug ctest 54.50 s (script 65.37 s, load 3.95), Release 27.58 s (38.46 s, load 2.56) (*measured*); `check_tree.sh` passed; both formatters on every Fortran file touched; `generate_api_reference.py --self-test` passed | `KEEP/phase4/gate_*.log`, `KEEP/phase4/p4_build_*.log` |

**Decisions taken under delegation.**

- *Rule `prints` sees a variable given a standard unit.* As written it matched only `write(*|6|0|output_unit|
  error_unit, ...)`, so `mlx_print`'s writes through `unit` were invisible and decision 18's ledger line would have
  been refused as "clean now". The one added alternative finds only `mlxf_print.f90` in the library.
- *The layout:* rank 1 is one value a line (a column, as Fortran writes a vector); each matrix of a higher rank is
  labelled and its rows indented by two more blanks; values right-aligned to the widest shown; what was left out is
  said after each matrix, and the matrices left out once at the end.
- *A limit below 1 is refused* (`%argument`) rather than taken as "everything".
- *The tester is its own sub-suite* (`print` of `unit_io`, a `run_suite` row), as the test policy asks of a new
  component's tester.

**What it means, in short.** Any array of any dtype can now be printed as Fortran sees it, exactly, with rows and
columns the right way round, a bounded amount of text and a status instead of a stop. Nothing else changed.

### Phase 5: one dimension of a section (2026-12-02, 08:51 to 09:05, M5 Ultra, local)

**Base** `c4b6c88` with Phases 0 to 4. **Files changed:** `src/core/ops/mlxf_ops_shape.f90` (`slice_dim`, a
specific of `mlx_slice`) and `src/core/ops/mlxf_ops_index.f90` (`slice_update_dim`, a specific of
`mlx_slice_update`), their testers `mlxf_ops_shape_tester.f90` and `mlxf_ops_index_tester.f90`,
`src/test/framework/mlxf_test_registry.f90` (two guards; added to the file table's row with Phase 5: acceptance 5's
stops are guards), `docs/reference/binding_contract.md` (section 10), `docs/reference/api_reference.md` and
`AI_notes/specification/code_base_map.md` (regenerated), this plan, and the rewritten calls in these files under `src/test`:
`src/test/bench/mlxf_bench_kernel_forms.f90`,
`src/test/bench/mlxf_bench_user_costs.f90`,
`src/test/toys/cartft/mlxf_toy_cartft_workspace.f90`,
`src/test/toys/polar/mlxf_toy_polarft_workspace_grad.f90`,
`src/test/toys/polar/mlxf_toy_polarft_workspace_lifecycle.f90`,
`src/test/toys/polar/mlxf_toy_polarft_workspace_lists.f90`,
`src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90`,
`src/test/toys/polar/mlxf_toy_polarft_workspace_score.f90`,
`src/test/toys/polar/mlxf_toy_polarft_workspace_shiftmap.f90`,
`src/test/toys/projector/mlxf_toy_projector_workspace.f90`.

**What was built.** `mlx_slice(a, dim, lower, upper[, stride])` and `mlx_slice_update(a, update, dim, lower,
upper)`, all scalars (decision 19): each checks `dim` with the library's `axis_of`, builds the full form's bounds
(1 and the extent of every other dimension, stride 1 there) and calls the full form, so its spec, result and
bounds check are the full form's. The public names stay 322: two specifics, no new name.

**Exit items.**

| Item | Result | Evidence (`KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep`) |
| --- | --- | --- |
| acceptance 5, identity | `test_slice_one_dim`: ranks 1 to 4 of (5, 4, 3, 2), every dimension, the sections (1:e), (1:1), (e:e), (1:e:2), (2:e:2), (e:1:-1), (e:2:-1); `test_slice_update_one_dim`: the same ranks and dimensions, (1:e), (1:1), (e:e), (2:e), an update of the section's shape; each the full form's shape and bits (float32 compared through its bit patterns), on the CPU and on the GPU. The smallest case, rank 1 of extent 5, holds first: `mlx_slice(a, 1, l, u, stride=s)` equals `mlx_slice(a, [l], [u], stride=[s])` bit for bit for all seven sections, before any call under `src/test` was rewritten | `KEEP/phase5/{release,debug}/raw/unit_ops.log` |
| acceptance 5, the stops | `guard_slice_dim_bound` (rows 1 to 3 of a (2, 3) array): `mlxf: mlx_slice: slice bounds outside array`, status 86, the full form's message; `guard_slice_dim_rank` (dimension 3 of a rank-2 array): `mlxf: mlx_slice: dimension outside array rank`, status 86, every dimension argument's message; the guards are 40 | `KEEP/phase5/*/raw/object_contracts.log` |
| decision 20, the rewrite | the 79 calls of Phase 0's inventory rewritten from their own text by one script, which checked that every bound of the other dimensions is 1 (the upper bounds being the extents, as Phase 0 traced); nothing else in a file was touched: 79 lines in, 80 out (one call of `shiftmap` and one of `lifecycle` had a continuation; the shiftmap call now fits one line). The nine calls that restrict more than one dimension are as they were | `KEEP/phase5/rewrites.txt` (each call before and after) |
| the toys' digests and the identity set | Release and Debug, entry by entry against Phase 0: every status 0, **the 197 digest lines equal in both configurations**; counts move only by this phase's tests (`ops_shape` 226 to 246, `ops_index` 200 to 220, guards 38 to 40) and the earlier phases' | `KEEP/phase5/{release,debug}/compare.txt` |
| builds and gates | Debug and Release from scratch with warnings as errors, no warning; fast gate 13 of 13: Debug ctest 54.09 s (script 64.94 s, load 3.83), Release 23.45 s (34.28 s, load 2.64) (*measured*); `check_tree.sh` passed; both formatters on every Fortran file touched (no change to any file of `src/test` beyond the calls) | `KEEP/phase5/gate_*.log`, `KEEP/phase5/p5_build_*.log` |

**Decisions taken under delegation.**

- *The one-dimension form checks `dim` with `axis_of`* before it reads the shape, so a dimension outside the rank
  stops with the message every dimension argument gives; the full form, which takes one bound per dimension, has
  no such argument to compare with.
- *The update form builds no stride list* (it calls the full form without one), which is the full form's default.
- *The two guards* go with `object_contracts`, as every stop of the library does.

**What it means, in short.** A section of one dimension is now written as the dimension and its bounds, with the
full form's result bit for bit; 79 calls of the test code read that way now, and every digest is unchanged.

### Phase 6: examples in the reference (2026-12-02, 09:01 to 09:20, M5 Ultra, local)

**Base** `c4b6c88` with Phases 0 to 5. **Files changed:** `scripts/generate_api_reference.py` (the examples and a
fourth self-test plant), `scripts/check_rules.py` (rule `apiex`, `EXAMPLE_FLOOR`, its self-test),
`docs/reference/api_reference.md` (regenerated), this plan, and twelve testers, each with one procedure `test_examples`
called first in its device loop and the imports it needs: `src/core/ops/mlxf_ops_shape_tester.f90` (11 examples),
`mlxf_ops_index_tester.f90` (3), `mlxf_ops_create_tester.f90`, `mlxf_ops_reduce_tester.f90`,
`mlxf_ops_sort_tester.f90`, `src/core/linalg/mlxf_linalg_products_tester.f90` (3),
`src/core/linalg/mlxf_conv_tester.f90`, `src/core/fft/mlxf_fft_nd_tester.f90` (2),
`src/core/random/mlxf_random_tester.f90`, `src/core/runtime/mlxf_error_tester.f90` (2),
`src/core/array/mlxf_array_tester.f90` (2), `src/core/io/mlxf_print_tester.f90` (one each where no count is given).

**What was built.** Decision 21: a region `!@example <name>` ... `!@endexample` of a tester is lifted, unindented,
under the name's entry as `*Example* (from <tester>, where assertions hold it):` and a fenced Fortran block. Each
region says in its comments what it gives, uses only `mlxf`'s names and Fortran, and is followed by an assertion
that holds its result (bit identity for reals, through `bits_equal`; the FFT impulse to 4 float32 epsilons). Rule
`apiex`: the markers pair, the name is public, no assertion and no name the file imports from the test library
inside, the file a tester the registry runs, and every name of `EXAMPLE_FLOOR` (decision 22's 29) keeps an example.

**Exit items.**

| Item | Result | Evidence (`KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep`) |
| --- | --- | --- |
| acceptance 6, the 29 entries | `docs/reference/api_reference.md` shows 29 examples, exactly decision 22's names (*exact*, counted from the reference); each passes its assertion on the CPU and the GPU; `generate_api_reference.py --check` passes | `KEEP/phase6/{release,debug}/raw/unit_*.log` |
| the generator's self-test | a fourth plant, an edited example (`mlx_slice(a, 1, 2, 3)` made `(a, 1, 1, 3)` in the shape tester), must change the reference; the self-test passes with all four | `KEEP/phase6/gate_*.log` (static gate) |
| rule `apiex` and its plants | in `mlxf_ops_sort_tester.f90`, each refused with exit 1 and restored: an example left open (`has no !@endexample`), one naming `mlx_argsorted` (`not a public name of mlxf`, and the floor then misses `mlx_argsort`), one holding `call assert_true(...)` (`an assertion inside`, `uses the test library`); the rule's own self-test plants the three on every run | `KEEP/phase6/plant_apiex.log` |
| identity and counts | Release and Debug against Phase 0: every status 0, 197 digest lines equal; the counts grow by the examples' assertions only, 29 a device (`ops_shape` +22, `ops_index` +6, `linalg_products` +6, `fft_nd` +4, `array` +4, two each for the other seven); one more line of the reconstructor varies on the base: `T5 graph gpu corr oracle planes` (over 100 runs the base's executable gave two other values twice, this phase's once; GPU atomics) | `KEEP/phase6/{release,debug}/compare.txt`, `KEEP/phase6/t5/` |
| builds and gates | Debug and Release from scratch with warnings as errors, no warning; fast gate 13 of 13: Debug ctest 53.79 s (script 65.10 s, load 3.54), Release 23.35 s (34.47 s, load 2.09) (*measured*); `check_tree.sh` passed; both formatters on every Fortran file touched | `KEEP/phase6/gate_*.log`, `KEEP/phase6/p6_build_*.log` |

**Decisions taken under delegation.**

- *Examples are written for the reference, not marked around existing tests:* the existing tests use the test
  library inside (seeded arrays, `bits_equal`), which the rule refuses in a region; one small procedure a tester
  keeps them together, after the tester's area.
- *The floor is a rule:* `EXAMPLE_FLOOR` holds decision 22's 29 names, so an example deleted fails the static gate.
- *Declarations stay outside the regions* (Fortran puts them first); a region's comments give the shapes and
  kinds a reader needs.
- *A region may stand anywhere in a registered tester;* `test_examples` of the error tester is called after
  `test_checked_status`, as that tester has no device loop.

**What it means, in short.** The 29 entries where the Fortran view differs most from MLX's now show a short
program that runs in the tests, with what it gives, so the reference cannot drift from the code.

### Phase 7: timing guidance, documents and the report (2026-12-02, 09:12 to 09:35, M5 Ultra, local)

**Base** `c4b6c88` with Phases 0 to 6. **Files changed:** `docs/guides/time.md` (new),
`test/consumer/mlxf_example_timing.f90` (new), `test/consumer/CMakeLists.txt` and `scripts/check_install.sh` (the
program built and run), `scripts/check_rules.py` (the page joins rule `docex`'s files),
`.github/ISSUE_TEMPLATE/performance.md` (new), `README.md`, `docs/guides/quickstart.md` and `docs/release_notes/0.1.0.md` (a
line for the aids), `AI_notes/specification/code_base_map.md` (regenerated: the new program), this plan, and the report
`AI_notes/notes/completed/mlxf_user_aids_report.md` (new).

**Exit items.**

| Item | Result | Evidence (`KEEP` = `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep`) |
| --- | --- | --- |
| decision 23, the page and its program | `how2time.md` says each point of decision 23 with the program's lines: an operator builds a graph (its clock), `mlx_eval` then `mlx_synchronize` inside the clock, one untimed pass (42 to 60 ms for a new kernel source, 140 ms for a compiled function's first application, *read* from pages 2 and 4 of the algorithms), samples of at least 50 ms (*chosen*, decision 23), ten samples, median and range, the copy timed apart, the peak memory, `MLX_ENABLE_TF32`, a quiet machine and shared GPUs, runs alternated to compare versions, what a report contains. Its six Fortran blocks are verbatim runs of the program (rule `docex`, which now lists the page). The program prints its times and judges none; on this machine: one evaluation of `exp(matmul(a, a))` at (512, 512) 1.73e-4 s median over 10 samples of 256 (*measured*, load 1.5) | `KEEP/phase7/release_gate.log` (its runs) |
| the plant of `docex` | the page's line `reps = 2 * reps` made `4 * reps`: `docex: the block is not a verbatim run of the lines of test/consumer/mlxf_example_timing.f90`, exit 1; restored | `KEEP/phase7/plant_docex.log` |
| decision 24 | `.github/ISSUE_TEMPLATE/performance.md` asks for what the page lists | the file |
| documents | the README (the names table: `mlx_slice`'s one-dimension form, a row "inspecting" for `mlx_print`, `mlx_built_since_eval`, `mlx_set_build_limit`, the class in "runtime"; the documentation table: the examples and the timing page), the quickstart (one paragraph of the aids), the release notes (a bullet "Aids" and the remedy under "Long loops"); the code map and the reference current (`--check`) | `check_tree.sh` in the gates |
| acceptance 7 | `mlxf_example_timing` builds against the installed package and runs, with `require-gpu`, in `check_install.sh` of both builds of the release gate. A CPU-only MLX is not on this machine (Homebrew's MLX is Metal's): the program's CPU-only branch was not run here | `KEEP/phase7/release_gate.log` |
| the release gates | `release_gate.sh --allow-dirty --jobs 24` passed on the final sources in 171.26 s: Debug and Release of the export, their fast gates (0 skips, 1 GPU), `check_install.sh --require-gpu` on each, `check_embed.sh`, `check_toy_offstate.sh --exec` (135, 402, 3744 and 810 lines equal) | `KEEP/phase7/release_gate.log`, `KEEP/phase7/release_gate_c4b6c88-dirty.log` |
| every gate of section 5 | Debug and Release from scratch with warnings as errors, no warning; fast gate 13 of 13: Debug ctest 54.06 s (script 65.20 s, load 5.04 at the start, after the builds), Release 23.56 s (34.67 s, load 2.64) (*measured*); `check_tree.sh` passed; identity: every status 0, the 197 digest lines equal to Phase 0's in both builds, the counts as Phase 6 left them | `KEEP/phase7/gate_*.log`, `KEEP/phase7/{release,debug}/compare.txt` |
| the report | `AI_notes/notes/completed/mlxf_user_aids_report.md` | the file |

**Decisions taken under delegation.**

- *The program sizes its samples by doubling* until one lasts 50 ms (at most 65,536 evaluations), and times the copy
  on an evaluated array so that only the copy is in the clock.
- *The page cites ArrayFire's `timeit` by name only,* as decision 23 says it follows it; nothing of it is copied.
- *The page adds "run versions alternately"* (what decision 15's rulings taught this run): one run's range is not
  the spread between runs.

**What it means, in short.** A user now has a page that shows, line by line in a program the installation runs,
how to time a computation that MLX runs later than it is written, and a template for reporting one. Every gate of
the plan passes on the final sources.
