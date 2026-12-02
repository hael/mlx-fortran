# User aids taken from the comparison with ArrayFire

Status, 2026-11-30: drafted on the maintainer's word ("Happy to plan 1-6 [...] Yes, draft the plan") and **ruled as
recommended by him the same day ("Rule as recommended"); not launched.** One run, `mlxf_user_aids`, on the M5 Ultra. It is prepared and launched only after K9 Part C
([`mlxf_kernel_k9c.md`](../completed/mlxf_kernel_k9c.md)) is read and committed: one project per machine. Until then this file is
the whole of it: no run folder, no row in the roadmap, no entry in the history (section 4).
Prepared on 2026-12-01: K9 Part C is committed (`f9843fb`), the run folder is written and the roadmap has its row
(rank 2p). The base also holds the result of `mlxf_safeguards_cpu`, which changed `scripts/check_rules.py`,
`scripts/list_public_api.py` (rule `apicompat`: a new public name needs nothing, a removed one is listed) and the
test registry after this plan's premises were checked: Phase 0 reads them again.
Moved the same day (Hans: "M5, first", for the toys' catch-up): this run launches after
[the catch-up](mlxf_toy_catchup.md) is read and committed, so its base also holds that run's changes under
`src/test/toys`, and Phase 0's inventory of the calls of `mlx_slice` is made on that base.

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
| 4 | the 317 entries of `doc/api_reference.md` are a signature and one comment line; only the blocks of `README.md`, `doc/quickstart.md` and `CONTRIBUTING.md` are run (rule `docex`) | per-function examples are marked regions of passing tests, lifted into the reference (`test/tile.cpp`) |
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
   register's list in `doc/architecture_principles.md`, section 2, naming it). A ledger otherwise only shrinks, so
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
16. **One measurement for the guidance, gating nothing:** in a child process, the counter's value when the loop of
    contract section 8 (`a = a*0.999 + 0.001`, never evaluated) stops, on the GPU and on the CPU device, twice each.
    The numbers go into contract section 8 and page 2 of `doc/algorithms/` as "what this machine reached", not as a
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
    generator lifts the region, unindented, into that name's entry of `doc/api_reference.md`; a name may have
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

23. **A page, `doc/how2s/how2time.md`, and the program it shows, `test/consumer/mlxf_example_timing.f90`,** under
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
    kernels on disk.**

**Defaults taken without a question:** the names of contract 2, of the guard, of the rules and of the markers; the
file names; the window of decision 5 and the limit of decision 17; the order of the classes.

## 4. Not in this plan

- Any change of an existing status value, message, name or default; errors of graph construction as statuses (C7 of
  [`mlxf_user_hardening.md`](mlxf_user_hardening.md), which the classes serve when it is taken up).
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
6. **Item 4.** The 29 entries of decision 22 each show at least one example in `doc/api_reference.md`;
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
re-export, the tests; contract section 6 and page 1 of `doc/algorithms/`.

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
`doc/implementation_notes/completed/mlxf_user_aids_report.md` in the how-to's order, with the public block's diff,
the text for the roadmap's row and the history's entry, and a commit message.

Exit: acceptance 7; every gate of section 5; the report.

### File table

| Path | What | Phases |
| --- | --- | --- |
| `doc/implementation_notes/planned/mlxf_user_aids.md` | Progress | 0, 1, 2, 3, 4, 5, 6, 7 |
| `src/test/framework/mlxf_test_utils.f90`, `mlxf_test_utils_tester.f90` | the cause and the worst element | 1 |
| `src/core/ops/mlxf_ops_reduce_tester.f90`, `mlxf_ops_math_tester.f90`, `src/core/fft/mlxf_fft_nd_tester.f90`, `src/core/linalg/mlxf_linalg_mm_tester.f90` | the local comparisons, if needed | 1 |
| `doc/architecture_principles.md` | the list of allowed state | 1 |
| `scripts/check_rules.py` | the ledgers of `state` and `prints`; rules `errclass` and `apiex`; the files of `docex` | 1, 2, 4, 6, 7 |
| `src/defs/mlxf_defs.f90` | `MLX_ERROR_CLASSES` | 2 |
| `src/core/runtime/mlxf_error.f90`, `mlxf_error_tester.f90` | the class, `mlx_last_error_class` | 2 |
| `src/core/` (the files that call `mlxf_report`) | the class argument | 2 |
| `src/core/mlxf.f90`, `test/consumer/mlxf_api_names.f90` | the public block and its list | 2, 3, 4 |
| `src/core/runtime/mlxf_registry.f90`, `mlxf_registry_tester.f90` | the counter and the limit | 3 |
| `src/core/array/mlxf_array.f90`, `mlxf_array_lifetime.f90`, `mlxf_array_evaluation.f90`, `mlxf_transfer_copy.f90`, `mlxf_transfer_borrow.f90`, `mlxf_array_tester.f90` | the count and the reset | 3 |
| `src/core/io/mlxf_io.f90`, `mlxf_io_tester.f90` | the reset in the saves; the tests of `mlx_print` | 3, 4 |
| `src/test/framework/mlxf_test_registry.f90` and the guard groups' tester | `guard_build_limit`; a row for a new tester | 3, 4 |
| `src/test/bench/mlxf_bench_user_costs.f90` | the loop of decision 16, if needed | 3 |
| `src/core/io/mlxf_print.f90`, `src/core/io/io.inf` | `mlx_print` (new) | 4 |
| `src/core/ops/mlxf_ops_shape.f90`, `mlxf_ops_index.f90` and their testers | the one-dimension specifics | 5 |
| `src/test/` (the files that call `mlx_slice` or `mlx_slice_update`) | the rewritten calls | 5 |
| `scripts/generate_api_reference.py` | the examples | 6 |
| `src/core/` (testers, `*_tester.f90`) | the marked regions | 6 |
| `doc/api_reference.md`, `doc/code_base_map.md` | regenerated | 2, 3, 4, 5, 6, 7 |
| `doc/policies/binding_contract_policy.md` | sections 6, 8, 10 and 17 | 2, 3, 4, 5 |
| `doc/algorithms/01_lifetime_and_errors.md`, `02_evaluation_and_memory.md` | the classes; the counter | 2, 3 |
| `doc/how2s/how2time.md`, `test/consumer/mlxf_example_timing.f90` | the timing page and its program (new) | 7 |
| `test/consumer/CMakeLists.txt`, `scripts/check_install.sh` | the program built and run | 7 |
| `.github/ISSUE_TEMPLATE/performance.md` | the template (new) | 7 |
| `README.md`, `doc/quickstart.md`, `doc/release_notes/0.1.0.md` | a line for each aid | 7 |
| `doc/implementation_notes/completed/mlxf_user_aids_report.md` | the report (new) | 7 |

## Progress

(one entry per phase, written by the run)
