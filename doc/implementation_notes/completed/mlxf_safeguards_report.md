# Report: safeguards taken from the comparison with JAX

Run `mlxf_safeguards`, the M5 Ultra (local), 2026-12-02, 14:50 to 16:33, unattended, Phases 0 to 5 of
[the plan](../planned/mlxf_safeguards.md), on the base `1cf873bdd77f1c7c9cb91b4bf6e0d398b53852c2`. No phase stopped.
Phase 5 ran in two parts around a power outage of the machine (about 16:02 to 16:07): 15:54 to the cut, and 16:14
to 16:33 on the maintainer's word to resume; every final gate is of the second part, on trees built again from
scratch (the controller's note "Power outage" in the run's rulings). The plan's Progress section holds the detail
of every phase; each phase's diff is
`/Users/hael/agent_runs/mlxf_safeguards/review/phase_N.diff` (`phase_0.diff` to `phase_5.diff`), and the evidence
is under `/Users/hael/agent_runs/mlxf_safeguards/scratch/keep/` (logs in `keep/base/logs/`, identity records in
`keep/{base,p1,p2,p3,p4,p5}/identity/`). Nothing is validated on NVIDIA (section 6).

## 1. What was learned

- **The gradient through `merge` is NaN at a masked zero** (decision 25, measured before anything was written):
  `sum(merge(log(x), 0., x > 0.))` at x = (0, 0.5, 2, -1) has the gradient (NaN, 2, 0.5, 0) on the CPU, the GPU and
  the CPU-only MLX; with the argument masked, (0, 2, 0.5, 0). The contract, the quickstart (S9) and a test now say
  so.
- **Function files are not reproducible byte for byte; array files are** (decision 12): the four `.npy`, the
  safetensors and the GGUF file are equal across two processes and both devices; the three `.mlxfn` files differ
  between any two processes, also on one device, in words that read as addresses. Phase 2 holds the first by bytes
  and the second by what they compute.
- **The generator's golden values follow from the algorithm.** The eleven values of decision 13 were derived
  independently, by a 40-line Threefry-2x32 in Python (`scratch/keep/p2/threefry_golden.py`), and equal MLX's on
  every device and on the CPU-only MLX.
- **An installed library and its consumer can pair with different MLX installations.** A consumer finds mlx-c
  through CMake's package search, which on this machine finds Homebrew's first; the package config accepts any
  mlx-c of the version it was built with. So `check_install.sh` on the CPU-only tree ran its examples on Homebrew's
  Metal MLX (in Phase 0 and in Phase 4's first run) until `MLXC_ROOT` pointed CMake at the CPU-only prefix. With a
  different MLX version the new stop at the first call ends such a program; with the same version it runs, on
  another MLX than the one built against. Not this plan's to change (section 6).
- **The release gate cannot judge a new directory that holds no source until it is in the repository.** The
  code map leaves out a directory the repository does not yet track unless it holds Fortran or an `.inf`; the
  gate's export carries no repository and lists it. The first release gate of Phase 5 failed on `test/golden/` for
  this reason (45 s, its static gate), and the tree as it will be recorded would have listed the directory too. The
  two golden directories now carry an `.inf` each, the writer adds one to a new pin's directory, and the map is the
  same in the working tree, the export and the recorded tree.
- **The base varies more than the run's notes said.** Besides the two reconstructor rows and the registry count,
  the values of every GPU error line of T5 and T6, a GPU count of differing voxels in Debug, the registry suite's
  address-reuse line (which decides its 35 to 37 checks) and the guard children's backtraces vary from run to run;
  the identity masker masks each by its form (`keep/base/identity_mask.py`), and the base's two runs are equal under
  it. The T6 row did not fail in any run of this run.

## 2. What changed, phase by phase

- **Phase 0, the base** (`phase_0.diff`: Progress only). Gates and release gates passed on the base; identity
  records of every fast-gate entry, twice per build, with the base's executables and SHA-256; the inventories
  (MLX's version for both prefixes, frozen samples, decision 12's table, decision 25's gradient).
- **Phase 1, the version check** (`phase_1.diff`). The configure reads MLX's version from `mlx/version.h`
  (`BUILD_INFO_MLX`); `mlxf_build_description()` ends `..., mlx-c 0.8.0, MLX 0.32.4)`; `mlxf_enter` compares it with
  `mlx_version` once a process and stops with 86 and `mlxf: <procedure>: built against MLX <b>, running on MLX <r>;
  rebuild mlx-fortran against the MLX in use`. Guard `guard_runtime_version`; the comparison tested on equal and
  unequal pairs; contract sections 6 and 7, page 3 of `doc/algorithms/`, the compatibility page.
- **Phase 2, the golden files** (`phase_2.diff`). Nine `.hex` files under `test/golden/mlx-0.32.4/` (3,722 bytes of
  data), written by `mlxf_test_exec golden=test/golden` from this run's Release build with the CPU as the default
  device; the sub-suites `golden` (143 checks) and `golden_functions` (66) of `unit_io`; decision 13's eleven values
  in `unit_random`; contract section 17 and the compatibility page.
- **Phase 3, `mlx_clamp_indices`** (`phase_3.diff`). The one public name (323); its tests for eight kinds, ranks 0
  to 3, sizes 1 and 3, on both devices, its laziness, its use inside a compiled function, five guards, the
  derivative through a clamped take, its example in the reference; contract section 10, rows D17 and S3.
- **Phase 4, two differences and the generator's sentence** (`phase_4.diff`). Row D22 (broadcasting) with its
  block in the differences program; guidance rows S8 (assert the shape) and S9 (mask the argument under `merge`)
  with blocks in the user-safety program; `test_merge_gradient`; contract sections 13 and 14.
- **Phase 5, additions for users and the report** (`phase_5.diff`). The timing page and its program read a
  compiled function's `trace_count()` before and after its timed loop; `.github/ISSUE_TEMPLATE/bug.md`; a line on
  the version check and on `mlx_clamp_indices` in the README, the quickstart and the release notes; the reference
  and the code map regenerated; the release gates; this report.

**The public block's diff** (`src/core/mlxf.f90`), the one addition of contract 2:

```diff
-                                mlx_slice_update_prod, mlx_check_indices
+                                mlx_slice_update_prod, mlx_check_indices, mlx_clamp_indices
 ...
-    &mlx_slice_update_add, mlx_slice_update_max, mlx_slice_update_min, mlx_slice_update_prod, mlx_check_indices
+    &mlx_slice_update_add, mlx_slice_update_max, mlx_slice_update_min, mlx_slice_update_prod, mlx_check_indices, &
+    &mlx_clamp_indices
```

## 3. Decisions taken under delegation

Each is recorded, with its reason, in the Progress entry of its phase.

- Phase 0: the identity masks of section 1, each by its form; the release gate run in a scratch copy of the tree
  (it builds inside its source); the CPU-only tree configured with `-DMLXF_REQUIRE_GPU=OFF`.
- Phase 1: the comparison and the stop live in `mlxf_device`, beside `mlxf_enter`, which includes the build facts
  too, and `mlx_runtime_version()` reads the version through the same procedure; the comparison is of the exact text,
  length included (a dev build of MLX made by Python's packaging, whose version carries a suffix its header lacks,
  would stop; every build this repository makes or tests reports the header's triple); the configure fails when
  `mlx/version.h` or a macro is missing; the masker gained the registry's address-reuse line, shown varying on the
  base's own executable.
- Phase 2: `test/CMakeLists.txt` joined the table (the test executable must know the golden root and the
  `mlx-<version>` directories, which Fortran cannot list); two sub-suites of `unit_io`; the suite fails while the
  running MLX has no directory, so a pin move must add its set; the writer refuses an existing directory; the
  function files are the export tester's 2 x + 1 and x x.
- Phase 3: the bounds are exact integer scalars of the indices' kind (not `mlx_clip`'s float32 weak scalars), the
  last start capped at a narrow kind's largest value; `in_range = all(clamped == indices)`; the five stops are guard
  members (the registry joined Phase 3's row); `scripts/check_rules.py` joined for one line, the name in
  `EXAMPLE_FLOOR` of rule `apiex`.
- Phase 4: "the guidance rows" are the quickstart's table of safe spellings, whose rows are blocks of
  `mlxf_example_user_safety.f90`, which joined the table; row D22 checks values as well as shapes; the CPU-only
  consumer check runs with `MLXC_ROOT` for CMake's search; `test_merge_gradient` runs on every device.
- Phase 5: the `.inf` descriptions of `test/golden/` and `test/golden/mlx-0.32.4/` (table rows added; the io
  tester's writer writes the second for a new pin), so that the code map is the same before and after the set is
  recorded; decision 33's trace count needs a compiled function, which the timing program did not have: it gains one,
  `exp(matmul(a, a))` compiled, applied once untimed and timed over ten applications, and prints both counts and a
  warning when they differ (it still judges nothing); the bug template asks for the two descriptions, the smallest
  program, `mlx_last_error()` with its class or the stop's message and status, and the machine.

## 4. Deviations from the plan

- **Counts of the plan's premises** (Phase 0): 40 guard members, not 35 (the plan's status already said so), so the
  version guard makes 41 and the five clamp guards 46; `.github/` also holds `workflows/upstream.yml` and
  `ISSUE_TEMPLATE/performance.md`. No decision rested on either.
- **Files added to the table**, each within its phase's scope and before its edit: `test/CMakeLists.txt` (Phase 2),
  `src/test/framework/mlxf_test_registry.f90` (also Phase 3) and `scripts/check_rules.py` (Phase 3),
  `test/consumer/mlxf_example_user_safety.f90` (Phase 4).
- **A claim of Phase 0 corrected in Phase 4**: the CPU-only `check_install.sh` of the base ran its examples on
  Homebrew's MLX (section 1). The CPU-only evidence of acceptance 4 and of the final gates is from runs with
  `MLXC_ROOT` set.
- **`test/golden/` holds two `.inf` files besides the nine `.hex`** (Phase 5, above), so "only `.hex` files under
  `test/golden`" of Phase 2 no longer holds; both are one line of text.
- **The power outage** (Phase 5): the final gates of the first part were discarded and run again on fresh trees
  after the restart; the first part's Release fast gate had also lost its log to a name the release gate reused
  (the second part's logs have names of their own).
- **Ruling F1** (the controller, 16:32): the fence stopped Phase 5 at its end on `doc/quickstart.md`, which the
  file table gave to Phases 3 and 4 only, though Phase 5's own text asks the quickstart for a line on the version
  check. The row now names Phases 3, 4 and 5; nothing else changed and no gate was run again.
- **No rule was added**, so no planted violation of a new rule; the four planted violations of section 6 of the plan
  were each shown to fail and removed.
- **The prose of `object_contracts` in `test/CMakeLists.txt`** does not name the six new guards (it did not name the
  user aids' three either).

## 5. Evidence against the baseline

Every phase ended with Debug and Release built from scratch with warnings as errors and no compiler warning, the
fast gate 13 of 13 in both, `scripts/check_tree.sh` passing and both formatters run; the identity records of both
builds were compared with the phase before (masker `keep/base/identity_mask.py`, under which the base's two runs
are equal). Logs under `scratch/keep/base/logs/`.

| | Phase 0 (base) | 1 | 2 | 3 | 4 | 5 (final) |
| --- | --- | --- | --- | --- | --- | --- |
| Debug fast gate, s (*measured*) | 61.5 | 55.0 | 58.1 | 53.8 | 54.5 alone | 68.6, 67.8 alone (restarted machine; all in `unit_kernels`) |
| Release fast gate, s | 30.4 | 30.5 | 27.5 | 23.4 | 27.5 | 23.9 |
| CPU-only fast gate, s | 11.7 | 11.7 | (golden suites) | | 11.7 | 11.9 |
| public names (*exact*) | 322 | 322 | 322 | 323 | 323 | 323 |
| guard members | 40 | 41 | 41 | 46 | 46 | 46 |
| statuses of the 13 entries, both builds | 0 | 0 | 0 | 0 | 0 | 0 |

- **What moved against the base** (Phase 5's records against Phase 0's, *exact*): the build description's
  "`, MLX 0.32.4`"; the new tests and their counts (`version` 7 to 13, `random` 488 to 494, `unit_io` gains
  `golden` 143 and `golden_functions` 66, `ops_index` 226 to 538, `transforms` 257 to 269); `object_contracts` 40
  to 46 members. Every digest, every other status, message and count is the base's. The description is printed
  once, by the `version` suite, and enters no digest.
- **Release gates on the final sources** (second part of Phase 5): `check_install.sh --require-gpu` and, on the
  CPU-only MLX, `check_install.sh` passed, `D22: ok` on both and the timing program's trace counts 1 and 1;
  `check_embed.sh` and `check_toy_offstate.sh --exec` passed; `release_gate.sh --allow-dirty` passed in 177 s.
- **Planted violations**, each shown to fail and removed: the comparison of versions returning no message (4 of 13
  `version` checks and the guard failed); one byte of a golden file (4 of 143) and one expected value (8 of 143,
  and 2 of 494 for a generator word); the clamp left out of the compiled take (2 of 538, the edge elements); the
  block of row D22 relabelled (rule `docex`, two findings).
- **Measured floors met**: the derivative through a clamped take, forward 8.0e-11 against 1e-7 and reverse
  1.2e-17 against 1e-12 (the CPU plan's floors); the golden function outputs bit for bit (decision 11's floor).
- **The T6 GPU row** failed in no run of this run.

## 6. Left open for the maintainer

- **Reserved by the plan:** the read of `mlx_clamp_indices` in the public block and in the reference
  (`doc/api_reference.md`, its entry and example); the two passages added to the compatibility page (the stop under
  "The MLX and mlx-c of a release", the golden set under "Files").
- **NVIDIA:** nothing here ran on CUDA. A CUDA machine must run the fast gate and the release gate of this tree and
  look at: the version check's message there (and that its MLX build reports the header's triple), the golden reads
  and rewrites (`unit_io suite=golden`, `suite=golden_functions`: whether a CUDA build of MLX writes the same bytes
  and reads the CPU-written function files), `mlx_clamp_indices` on a CUDA device (`unit_ops suite=ops_index`,
  the compiled take), row D22 and rows S8 and S9 of the consumer programs, and `test_merge_gradient`.
- **An installed library can meet another MLX installation of the same version** (section 1): the package config
  could record mlx-c's prefix and prefer it, or `check_install.sh` could point CMake at the build's own prefix. A
  question for a later plan; the stop of this run covers only a different version.
- **The T6 GPU row** (`T6 graph gpu dens adjoint`, about 3 failures in 1,000 on the base): no occurrence in this
  run; no tolerance changed.
- **Function files across MLX versions**: the golden set reads its `.mlxfn` files at every later pin, though the
  compatibility page promises nothing for them; a pin that no longer reads them is that release's decision.
- **Reported, not gated:** decision 12's table (Phase 0); the fast gate's seconds (section 5).
- **Proposals for the skills and `CLAUDE.md`** (not applied): the skill `mlxf-binding`, section 3: "a bound that is
  an integer scalar of an integer operand's kind is `mlxf_integer_scalar`, exact and refused when it does not fit;
  `mlxf_weak_scalar` makes float32 for an integer operand"; its section 7: "a test helper has at most five dummies
  too (rule `arity`)"; the skill `mlxf-modern-fortran`, `references/testing.md`: "a test that compares files with
  the tree reads `test/golden/` through the definitions `MLXF_GOLDEN_DIR` and `MLXF_GOLDEN_VERSIONS`, and a pin move
  adds its directory with `mlxf_test_exec golden=test/golden`"; `CLAUDE.md`, the library's rules: "the library stops
  at its first call on an MLX other than the one it was built against".

**Text for the roadmap, a new row 2q** (after 2p):

| 2q | **Safeguards taken from the comparison with JAX** (Hans, 2026-11-30: "Yes, draft it", "Rule as recommended", "Yes, split it"): the check of MLX's version at the library's first entry, golden files of every format at each pin, `mlx_clamp_indices` for indices computed in a graph, rows D22 (broadcasting) and S8, S9 (the gradient through `merge`, NaN at a masked zero), the generator's sentence and golden values, the trace count in the timing page and a bug template; one public name (delivered 2026-12-02 on the M5 by run `mlxf_safeguards`, unattended, 14:50 to 16:33, Phases 0 to 5, no stop; [report](../completed/mlxf_safeguards_report.md); 323 public names, every existing digest unchanged; in the working tree, awaits the maintainer's read and commit). Candidates of the comparison with no plan: a check for NaN at an evaluation; tables of accuracy in units in the last place by function and device; a test that fails when a suite leaves the default device, the compile mode or a limit changed | [`mlxf_safeguards.md`](mlxf_safeguards.md) | rank 2p committed; one project on the M5 | the plan's six acceptance items; no existing status, message, digest or count moved; 323 public names; the release gates |

**Text for the history, 2026-12-02:**

- **Safeguards from the comparison with JAX** (run `mlxf_safeguards`, the M5 Ultra, 14:50 to 16:33, unattended,
  Phases 0 to 5, no stop; roadmap rank 2q; [report](../implementation_notes/completed/mlxf_safeguards_report.md); in
  the working tree, awaiting the maintainer's read and commit).
  - **Built:** the build records MLX's version and the library stops at its first call on another MLX (guard
    `guard_runtime_version`); nine golden files as text under `test/golden/mlx-0.32.4`, read on both devices by
    every build, the six array files rewritten to their bytes, the generator's eleven values held exactly;
    `mlx_clamp_indices` (323 public names); rows D22, S8 and S9; contract sections 6, 7, 10, 13, 14 and 17; the
    trace count in the timing page; a bug template.
  - **Found:** the gradient through `merge` is NaN at a masked zero on every device; `.mlxfn` files differ between
    processes, array files do not; an installed library's consumer finds mlx-c through CMake's search and can run
    on another MLX installation of the same version; the base's GPU error lines vary more widely than recorded.

## 7. Commit message

```text
Safeguards from the comparison with JAX: MLX's version checked at the first call, golden files, mlx_clamp_indices, broadcasting and the gradient through merge documented, trace counts and a bug template (run mlxf_safeguards)

The configure reads MLX's version from mlx/version.h; mlxf_build_description() names it, and the library stops
at its first call in a process whose MLX is another, naming both versions (guard guard_runtime_version). Nine
files this library wrote at MLX 0.32.4 are kept as hexadecimal text under test/golden/mlx-0.32.4 and read back on
both devices by the sub-suites golden and golden_functions of unit_io; the six array files are written again to
their bytes, and the generator's values for the key of 42 are held exactly; mlxf_test_exec golden=<dir> writes a
new pin's set. mlx_clamp_indices limits indices to an extent inside a graph, a compiled function included,
without evaluating, and returns whether any was out (five guards). The quickstart gains row D22 (broadcasting) and
the safe spellings S8 (assert the shape) and S9 (the gradient through merge, NaN at a masked zero, and its masked
form); the contract gains the stop, the clamp, the gradient through merge, what a random sample depends on and the
golden set. The timing page reads a compiled function's trace count around its loop; a bug report template asks
for the build and runtime descriptions and the last error. 323 public names; every existing status, message,
digest and count unchanged but for the build description's added MLX version.

New files:
  test/golden/mlx-0.32.4/bool_rank1.npy.hex
  test/golden/mlx-0.32.4/c64_rank1.npy.hex
  test/golden/mlx-0.32.4/f32_rank3.npy.hex
  test/golden/mlx-0.32.4/fixed.mlxfn.hex
  test/golden/mlx-0.32.4/i64_rank2.npy.hex
  test/golden/mlx-0.32.4/shapeless.mlxfn.hex
  test/golden/mlx-0.32.4/traces.mlxfn.hex
  test/golden/mlx-0.32.4/two_arrays.gguf.hex
  test/golden/mlx-0.32.4/two_arrays.safetensors.hex
  test/golden/golden.inf
  test/golden/mlx-0.32.4/mlx-0.32.4.inf
  .github/ISSUE_TEMPLATE/bug.md
  doc/implementation_notes/completed/mlxf_safeguards_report.md
```
