# Report: user aids taken from the comparison with ArrayFire

Run `mlxf_user_aids`, the M5 Ultra (local), 2026-12-02, 06:49 to 09:35, unattended, Phases 0 to 7 of
[the plan](../planned/mlxf_user_aids.md), on the base `c4b6c885de727662819dbfb94e1fd41c24177c8b`. Phase 3 stopped
twice on decision 15 and was resumed under the maintainer's rulings R1 and R2. The plan's Progress section holds
the detail of every phase; each phase's diff is `/Users/hael/agent_runs/mlxf_user_aids/review/phase_N.diff`
(`phase_0.diff` to `phase_7.diff`), and the evidence is under `/Users/hael/agent_runs/mlxf_user_aids/scratch/keep/`.
Nothing is validated on NVIDIA (below).

## 1. What was learned

- **Decision 15's band was narrower than the base's own noise.** The band frozen in Phase 0 from two runs of
  `bench_user_costs suite=costs` was left by the base's own executable on 2 CPU and 3 GPU lines of 9 when run again
  beside this phase's build. Three judgements followed, in this order:
  1. *The frozen band* (Phase 0): this phase's build left it on 3 CPU and 4 GPU lines on the quiet machine, the
     base's executable on 2 and 3. First stop.
  2. *Ruling R1* (fresh set, 7 alternating runs of each executable per device, median inside the base's range and
     ratio at most 1.05): 17 of 18 lines passed; the GPU's 64 MiB `mlx_from`/`mlx_to` line had ratio 1.034 but its
     median, 3328.08 µs, lay above the base's range, 3024.82 to 3281.83 µs (the base's lowest runs of any set; in
     the set before, the same line's ratio was 0.976). Second stop.
  3. *Ruling R2* (the ratio alone, on R1's set): 18 of 18 pass, ratios 0.993 to 1.035. The controller's controls
     behind R2 (12 sets of 7 alternating GPU runs): the 64 MiB round trip 0.94 to 1.04 over 8 sets, the base over
     itself 1.00 to 1.03, the range half failing 3 of 8 sets at ratios of 1.003 to 1.019.
  The counter costs nothing these runs can see. A range from a few runs of a stable line judges how tight the line
  is, not a cost; alternating runs and a ratio do.
- **The base has an intermittent GPU failure.** `T6 graph gpu dens adjoint float32 within its frozen tolerance on
  the gpu` (the reconstructor, `unit_kernels`) failed once in this run, in Phase 1's first Debug identity run
  (4.45e-8 against the gate 2 x 2.0056e-8). Over 1,000 runs of `suite=reconstructor device=gpu` the base's own
  executable failed it 3 times, Phase 1's Debug build twice. It is the only occurrence in a gate or identity run of
  the whole run; the repeated run passed. Two more of the reconstructor's printed GPU errors vary on the base
  (`T1 ... exact ties`: 20 runs in 100; `T5 ... corr oracle planes`: 2 in 100), as does the `registry` suite's
  count (35 to 37 checks: a freed address reused or not).
- **mlx-c replaces a failed callback's error with its own.** After a Fortran callback returns a failure, mlx-c
  0.8.0 raises "mlx_closure returned a non-zero value" (or its `_kwargs`, `_value_and_grad`, `_custom`,
  `_custom_jvp` forms), so the library's own report never survives as the last error. The class of a callback's
  failure is therefore read from that message.
- **The never-evaluated loop stops at 997,996 arrays.** `a = a*0.999 + 0.001` builds 4 arrays a step (two scalar
  operands, two results) and stops in step 249,500, on the GPU and on the CPU device alike, twice each, at
  `[metal::malloc] Resource limit (499000) exceeded`.
- **Rule `prints` did not see a write through a unit variable,** only writes to the standard units by name.

## 2. What changed, phase by phase

| Phase | Diff | What |
| --- | --- | --- |
| 0 | `phase_0.diff` | Progress only: the base's builds and gates, the identity records (197 digest lines, suite counts, statuses), the inventories (the 90 calls of `mlxf_report` with their classes, the memory fragments, the 79 calls of `mlx_slice` under `src/test` that restrict one dimension, the four local comparisons), decision 15's band |
| 1 | `phase_1.diff` | the test library: a refused comparison prints its cause; the worst element since the last assertion is recorded and printed under a failing one (the sixth variable of state, ledger 5 to 6); the math and mm testers use the owner's measure. 8 files |
| 2 | `phase_2.diff` | `MLX_ERROR_CLASSES`, `mlx_last_error_class`; `mlxf_report` takes a class (90 calls in 11 files); rule `errclass`; class assertions in four testers; contract section 6, algorithms page 1. 24 files |
| 3 | `phase_3.diff` | `mlx_built_since_eval`, `mlx_set_build_limit`: the count in the registry's table, the reset in one procedure every evaluating call uses; `guard_build_limit`; contract section 8, algorithms page 2; decision 15 under R1 and R2. 15 files |
| 4 | `phase_4.diff` | `mlx_print` (new module `mlxf_print` and its tester, sub-suite `print` of `unit_io`); rule `prints` sees a variable given a standard unit, and its ledger lists `mlxf_print.f90`; contract section 17. 12 files |
| 5 | `phase_5.diff` | the one-dimension specifics of `mlx_slice` and `mlx_slice_update`, two guards, the 79 calls rewritten; contract section 10. 18 files |
| 6 | `phase_6.diff` | 29 examples in 12 testers, lifted into `doc/api_reference.md` by the generator; rule `apiex` with `EXAMPLE_FLOOR`. 16 files |
| 7 | `phase_7.diff` | `doc/how2s/how2time.md` and `test/consumer/mlxf_example_timing.f90` (rule `docex`, `check_install.sh`), the issue template, a line for the aids in the README, the quickstart and the release notes, this report |

The public block, `src/core/mlxf.f90` (317 names to 322):

```diff
-use mlxf_defs,            only: ..., mlx_conv_spec, MLX_COMPILE_MODES, mlx_rope_spec, mlx_attention_spec
+use mlxf_defs,            only: ..., mlx_conv_spec, MLX_COMPILE_MODES, mlx_rope_spec, mlx_attention_spec, MLX_ERROR_CLASSES
-use mlxf_error,           only: mlx_last_error
-use mlxf_registry,        only: mlx_live_count
+use mlxf_error,           only: mlx_last_error, mlx_last_error_class
+use mlxf_registry,        only: mlx_live_count, mlx_built_since_eval, mlx_set_build_limit
+use mlxf_print,           only: mlx_print
 public :: MLXF_HARD_ERROR_STATUS, MLX_DEVICES, MLX_DTYPES, mlx_last_error, mlx_live_count
+public :: MLX_ERROR_CLASSES, mlx_last_error_class, mlx_built_since_eval, mlx_set_build_limit, mlx_print
```

and two specifics on existing generics: `mlx_slice(a, dim, lower, upper[, stride])` (`slice_dim`,
`mlxf_ops_shape`) and `mlx_slice_update(a, update, dim, lower, upper)` (`slice_update_dim`, `mlxf_ops_index`).
No existing dummy list changed. The new entries of the reference: `MLX_ERROR_CLASSES`, `mlx_last_error_class`,
`mlx_built_since_eval`, `mlx_set_build_limit`, `mlx_print`, the two specifics under `mlx_slice` and
`mlx_slice_update`, and the 29 examples.

**The files of `src/test` changed by the rewrite of Phase 5** (the 79 calls of Phase 0's inventory, each before
and after in `scratch/keep/phase5/rewrites.txt`; nothing else in these files changed):

- `src/test/bench/mlxf_bench_kernel_forms.f90`
- `src/test/bench/mlxf_bench_user_costs.f90`
- `src/test/toys/cartft/mlxf_toy_cartft_workspace.f90`
- `src/test/toys/polar/mlxf_toy_polarft_workspace_grad.f90`
- `src/test/toys/polar/mlxf_toy_polarft_workspace_lifecycle.f90`
- `src/test/toys/polar/mlxf_toy_polarft_workspace_lists.f90`
- `src/test/toys/polar/mlxf_toy_polarft_workspace_mapreduce.f90`
- `src/test/toys/polar/mlxf_toy_polarft_workspace_score.f90`
- `src/test/toys/polar/mlxf_toy_polarft_workspace_shiftmap.f90`
- `src/test/toys/projector/mlxf_toy_projector_workspace.f90`

The other files of `src/test` this run changed are the test library (`mlxf_test_utils.f90` and its tester, Phase 1)
and the test registry (`mlxf_test_registry.f90`: three guards and the row of the sub-suite `print`).

## 3. Decisions taken under delegation

Each is recorded with its reason in the named phase's Progress entry.

- **Phase 0:** the calls of decision 20 are those whose other dimensions are provably whole, ten of them proper
  subranges only for some runtime counts (the result is the full form's either way); `mlxf_fast.f90`'s spec without
  its backend's source and the registry's object registered twice are `%argument`, a failed deallocation
  `%memory`; the identity set is the per-entry records with the variable lines masked, the `registry` count
  compared as its range.
- **Phase 1:** `checked_error` is a function with the cause as its fifth dummy (rule `arity`); the window stops at
  the extent; the cause is printed at once, not kept; a failed read is provoked by a kernel source that does not
  compile.
- **Phase 2:** mlx-c's closure message is `%callback` (a third fragment in decision 10's table: without it no
  callback failure could show `%callback`, which decision 9 defines and acceptance 2 requires; the phrase occurs
  nowhere else in mlx-c 0.8.0 or MLX 0.32.4); the last error is one record (message and class), so rule `state`
  keeps one entry for `mlxf_error`; the dummy is `err_class`; sixteen call lines of `mlxf_transfer_copy.f90` stay
  unwrapped (wrapping took the file past rule `size`'s 1,000 lines); `MLX_ERROR_CLASSES` links to contract
  section 5 in the reference, as every constant of `mlxf_defs` does.
- **Phase 3:** the limit is a default integer, 0 or below no limit; the reset is one procedure,
  `registry_evaluated`, which `mlx_buffer_size` uses too; a callback's own operators are not exempt from the limit
  (only adoptions with a status are); decision 16's loop is a program of its own.
- **Phase 4:** rule `prints` counts a variable given `output_unit` or `error_unit`; rank 1 prints one value a line,
  each matrix of a higher rank under a label; a limit below 1 is refused; the tester is a sub-suite.
- **Phase 5:** `dim` is checked with `axis_of` (the message every dimension argument gives); the update form
  passes no stride; the two guards go with `object_contracts`.
- **Phase 6:** the examples are new small procedures, not marks around existing tests (those use the test
  library); `EXAMPLE_FLOOR` holds the 29 names in the rule; declarations stay outside the regions.
- **Phase 7:** samples sized by doubling to 50 ms; the copy timed on an evaluated array; ArrayFire's `timeit`
  named, nothing copied; the page advises running versions alternately.

## 4. Deviations from the plan

- **Decision 15** is judged by ruling R2 (the ratio of the medians alone, on R1's fresh set), not by the band
  frozen in Phase 0; both rulings are recorded under decision 15 in the plan's section 3, and the band and every
  set are kept.
- **Decision 10's table** holds a third fragment, for `%callback` (above). Statuses and messages are unchanged.
- **Rule `prints`' pattern** was extended so that decision 18's ledger line describes something the rule sees.
- **Guards:** 37 on the base (the plan counted 34), 38 with `guard_build_limit`, and 40 with two guards of the
  one-dimension sections (acceptance 5's stops), which the plan did not name.
- **Counts that differed from the plan's at `523d43b`:** calls of `mlxf_fail` 188 (plan 185), calls of `mlx_slice`
  under `src/test` 88 (plan 79, of which 79 restrict one dimension), no status compared with 1 (plan: one line).
- **Files added to the file table during the run, each within its phase's own scope:** `doc/code_base_map.md` in
  Phase 1 (a tester's description changed); `mlxf_fast_tester.f90`, `mlxf_compile_tester.f90`,
  `mlxf_io_tester.f90` in Phase 2 (acceptance 2's classes on failures they provoke); `scripts/generate_api_reference.py`
  in Phase 4 (the new module's contract section); the test registry in Phase 5 (the two guards).
- **Not needed:** `src/core/array/mlxf_array.f90` and `src/test/bench/mlxf_bench_user_costs.f90` for the counter
  (Phase 3), and the reduce and FFT testers' comparisons, which compute another measure and were kept (Phase 1).
- **Not run here:** the timing program on a CPU-only MLX (acceptance 7): Homebrew's MLX on this machine is Metal's.

## 5. Evidence against the baseline

- **Identity, every phase, Debug and Release:** each of the 13 entries of the fast gate run alone and compared with
  Phase 0's two runs (`scratch/keep/base/identity.sh`, `compare_identity.py`): every status 0, the 197 digest
  lines equal in both builds after every phase (Phase 5's rewrite included), every stable line present; counts
  move only where tests were added: `test_utils` 7 to 29, `error` 14 to 21, `compile` 63 to 67, `fast` 94 to 95,
  `io` 917 to 923, `array` 232 to 262, `ops_shape` 226 to 268, `ops_index` 200 to 226, the sub-suite `print` 310,
  two each for seven testers' examples, guards 37 to 40.
- **Fast gate** (ctest's real time, *measured*; the script's own includes the static gate):

  | | base | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
  | --- | --- | --- | --- | --- | --- | --- | --- | --- |
  | Debug, s | 58.39 | 53.76 | 54.69 | 58.05 | 54.50 | 54.09 | 53.79 | 54.06 |
  | Release, s | 28.35 | 23.33 | 27.58 | 23.25 | 27.58 | 23.45 | 23.35 | 23.56 |

  No phase added more than 2 s to the Debug gate; all are under its 60 s budget.
- **Builds:** Debug and Release from scratch with warnings as errors after every phase, no warning; three Release
  builds first stopped on `-Wfunction-elimination` in testers (an impure function as a later operand of `.and.`)
  and were fixed by a statement of its own.
- **The release gates,** on the base and on the final sources: `release_gate.sh --allow-dirty` passed both times
  (161 s and 171 s), with `check_install.sh --require-gpu`, `check_embed.sh` and `check_toy_offstate.sh --exec`.
- **Plants,** each shown to fail and removed: a value failure prints the record (1); a call of `mlxf_report` without
  a class (`errclass`, 2); the reset left out of the copy, and an adoption with a status made to stop (3); the
  ledger line of `prints` removed (4); an example left open, one naming no public name, one holding an assertion
  (`apiex`, 6); a block of the timing page edited away from the program (`docex`, 7). The generator's self-test
  gained an edited example.

## 6. Left open for the maintainer

- **Reserved by the plan:** the read of the five names and the two specifics (the public block above and the
  reference's new entries); whether the build limit gets a default later.
- **The T6 GPU row** (`T6 graph gpu dens adjoint`), which fails about 3 times in 1,000 runs on the base: its frozen
  gate (2 x 2.0056e-8) sits at the edge of the GPU's run-to-run spread. This run changed no tolerance.
- **NVIDIA:** nothing here ran on CUDA. A CUDA machine must run the fast gate and the release gate of this tree,
  and look at: the class of CUDA's out-of-memory errors (only "[malloc] Unable to allocate" is recognized; the
  runtime's own messages stay `%mlx`), the broken-kernel tests (`test_failed_read` of the test library, the class
  `%mlx` of the fast tester), whose message on CUDA is NVRTC's and must still name `no_such_buffer`, the sub-suite
  `print` (uint64 through int64 on CUDA), the counter tests, the examples, and the loop of decision 16 (its limit
  is Metal's; CUDA's will differ).
- **A CPU-only MLX:** the timing program's CPU-only branch and the examples on a CPU-only build.
- **Reported, not gated:** decision 16's numbers (997,996 arrays, step 249,500); every time; the gates' seconds.
- **Proposals for the skills and `CLAUDE.md`** (not applied): the skill `mlxf-modern-fortran`, section "Errors and
  numbers": "`mlxf_report(proc, msg, MLX_ERROR_CLASSES%<class>, status)` names the class of every failure the
  library finds (rule `errclass`)"; its `references/testing.md`: "an example of the reference is a region
  `!@example <name>` ... `!@endexample` of a tester, followed by the assertions that hold it (rule `apiex`)", and "a
  refused comparison prints its cause; a failing assertion prints the worst element of the comparisons since the
  last assertion"; the skill `mlxf-binding`: "a procedure that submits an evaluation checks its mlx-c status with
  `registry_evaluated`, which starts the count of built arrays again".

**Text for the roadmap's row 2p** (its last column unchanged): "... five public names (ruled; delivered 2026-12-02
on the M5 by run `mlxf_user_aids`, unattended, 06:49 to 09:35, Phases 0 to 7; Phase 3 stopped twice on decision
15's cost band and was judged under rulings R1 and R2, the ratio of interleaved medians 0.993 to 1.035;
[report](../completed/mlxf_user_aids_report.md); 322 public names, every digest unchanged; in the working tree,
awaits the maintainer's read and commit). The rest of the safeguards ([`mlxf_safeguards.md`](mlxf_safeguards.md),
ruled) follows it on the M5".

**Text for the history, 2026-12-02:**

- **User aids from the comparison with ArrayFire** (run `mlxf_user_aids`, the M5 Ultra, 06:49 to 09:35,
  unattended, Phases 0 to 7; roadmap rank 2p; [report](../implementation_notes/completed/mlxf_user_aids_report.md);
  in the working tree, awaiting the maintainer's read and commit).
  - **Built:** a refused comparison says why and a failing assertion shows the worst element; `MLX_ERROR_CLASSES`
    and `mlx_last_error_class` (every `mlxf_report` names a class, rule `errclass`); `mlx_built_since_eval` and
    `mlx_set_build_limit`; `mlx_print` for every dtype; one-dimension forms of `mlx_slice` and `mlx_slice_update`
    (79 test calls rewritten, every digest unchanged); 29 tested examples in the reference (rule `apiex`); the page
    `doc/how2s/how2time.md` with its program, and an issue template for performance. 322 public names.
  - **Rulings:** R1 and R2 (Hans, the same day): decision 15 is judged by the ratio of the medians of interleaved
    runs against the base's executable, at most 1.05; the band frozen from two base runs was narrower than the
    base's own spread.
  - **Found:** the base's `T6 graph gpu dens adjoint` fails about 3 times in 1,000 GPU runs; the loop of the
    contract stops at 997,996 arrays built; mlx-c replaces a failed callback's error with its own.

## 7. Commit message

```text
User aids from the comparison with ArrayFire: error classes, a build counter and limit, mlx_print, one-dimension sections, examples in the reference, timing guidance (run mlxf_user_aids)

A refused comparison of the test library names its cause, and a failing assertion prints the worst element
compared since the last one. MLX_ERROR_CLASSES and mlx_last_error_class give the kind of the last failure beside
its message; every mlxf_report names a class (rule errclass). mlx_built_since_eval counts the arrays built since
the last evaluation and mlx_set_build_limit stops a loop that never evaluates with a message (guard
guard_build_limit). mlx_print writes an array's dtype, Fortran shape and values, exactly, for every dtype.
mlx_slice and mlx_slice_update take a section of one dimension; 79 calls under src/test use it, every digest
unchanged. 29 names of the reference show a tested example (rule apiex). doc/how2s/how2time.md shows how to time
a lazy computation, with a program check_install.sh runs. 322 public names; every existing status, message,
digest and count unchanged. Decision 15 judged under the maintainer's rulings R1 and R2.

New files:
  src/core/io/mlxf_print.f90
  src/core/io/mlxf_print_tester.f90
  test/consumer/mlxf_example_timing.f90
  doc/how2s/how2time.md
  .github/ISSUE_TEMPLATE/performance.md
  doc/implementation_notes/completed/mlxf_user_aids_report.md
```
