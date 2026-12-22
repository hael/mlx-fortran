# Writing a test in mlx-fortran: the rules in short

The rule set is `AI_notes/policies/test_environment_policy.md` (from SIMPLE's test policy and XEMA's test
admission rules; `AI_notes/specification/architecture_principles.md`, section 7).

## What a test is

- It can fail, and its failure reaches the exit status: assertions of `mlxf_test_utils`, one per
  guarantee, the message stating the guarantee ("a Fortran (3,5) array reaches MLX as shape [5,3]
  without a copy", not "shape test 2").
- The expected value comes from outside the code under test: a closed form, a brute force in plain
  Fortran in the test (double precision where it matters), an exact array operation, or numbers from
  an emulation (numpy, MLX in Python) pasted with a comment saying how they were made. Never the
  routine's own output.
- Tolerances are named and derived from the arithmetic, or measured on the CPU device and frozen before the
  run they judge. A tolerance widened until the test passed is a finding.
- Storage identity is compared with `bits_equal` (`mlxf_test_utils`, real32, real64, complex64), never `==`
  on reals.
- Conventions are asserted: memory order, index base, dimension numbering, sign of transforms,
  normalisation of FFTs.
- A negative control where cheap (a transposed input does not compare equal; a freed handle is not live).
- A planted violation must exercise the rule it targets: a gate whose expected value the code reaches by
  another path (a draw that lands on the first minimum by itself) passes a broken rule. Plant where only the
  rule decides the outcome, and show the plant fails.
- Every random draw from a fixed seed, and from the test library's own generator: `seeded_random` after
  `set_fixed_seed` (`mlxf_test_random`), never the intrinsic `random_number`, whose sequence belongs to the
  runtime library the program loads (rule `ownrandom`); MLX's own key for MLX draws.
- A fixture is the same in every build type: compute its single-precision values in double precision and
  round once (`real(a + b*x, real32)` with `a`, `b`, `x` real64). Single-precision `a + b*x` is contracted to
  a fused multiply-add at `-O3` and not at `-O0`, so the fixture, and any bound calibrated on it, would
  differ between Debug and Release.
- Keep application workflows in SIMPLE. Reduce a binding question to a fixture under the owning
  area. Use `test=bench_blas suite=crossover` or `test=bench_user_costs suite=costs` for manual
  measurements. The latter checks results outside the timed sections. Timings never determine
  success and neither benchmark is registered in CTest.

## Checks are free, processes are budgeted

- Default: add checks to the existing area suite; a new component's tester joins its area as a sub-suite
  (a `run_suite` row), not as a new CTest entry.
- A new CTest entry needs a reason in its registration comment (a new area the plan names, a guard group,
  resource needs that make sharing a process unsafe) and raises `MLXF_CTEST_BUDGET` in
  `test/CMakeLists.txt`, which configuration holds to the registered count.

## Failure paths: guard groups

- Where dying is the contract (a stale handle used, an operation on an empty array, a call from an
  OpenMP worker thread), the test is a member of a guard group run by `mlxf_test_exec expect_aborts <group>`: each
  member in its own child process (`mlxf_test_exec guard=<member>`), accepted only with
  `MLXF_HARD_ERROR_STATUS`. Never a raw `WILL_FAIL`. A member is a row of the `GUARDS` table and a `case` of
  `run_guard` in `src/test/framework/mlxf_test_registry.f90`.
- The intended stop is the last statement the child can reach, its fixture is proven by a passing sibling,
  and the verbose output is read once to confirm it dies at that guard.
- Everything a checked procedure reports through `status` is tested in-process, not by aborting.

## Devices

- A test of an operation runs on every device `test_devices(devs)` returns (`mlxf_test_utils`: the
  `device=` selection, the skip without a GPU). A GPU is present when `mlx_device_count(MLX_DEVICES%gpu) > 0`;
  without one a Metal or CUDA build of MLX cannot allocate on either device, so device tests report a skip.
  Under `MLXF_REQUIRE_GPU` (ON on a development Mac and for a CUDA build) `mlxf_test_exec` instead stops before
  any test (`require_gpu`), with one failure that says what the GPU needs and how to build a CPU-only suite.
  Anything that reaches the Metal allocator (the memory limits too) needs a device. Headless on a Mac:
  `sandbox-exec -p "(version 1)(allow default)(deny iokit-open)"` around a `-DMLXF_REQUIRE_GPU=OFF` build.
- A procedure that selects a device hands back the one it found: `original = mlx_default_device()` before its
  first `mlx_set_default_device`, and `call mlx_set_default_device(original)` before every `return` and at its
  end. A check that needs the GPU selects it, when the GPU is among the devices asked for, and never takes the
  default for granted: the suites of an area run in one process, so the device one leaves is the next one's
  default (rule `devrestore`; outside it are the benchmarks, each a process of its own, and the guard members,
  each a child that stops at its guard).
- GPU results are compared with tolerances, never bytes: float32 only, and atomic reductions
  (scatter-add) sum in an order that changes from run to run. float64 exists on the CPU device only.
- CTest runs with `MLX_ENABLE_TF32=0`: full float32 matrix products.
- An assertion that fails on a CUDA build for a defect of MLX is listed, never loosened or skipped: one line of
  `CUDA_EXPECTED` in `mlxf_test_defs.f90` (suite, message, the stable exception number in
  `AI_notes/policies/test_environment_policy.md`) and its entry in `XFAIL_LEDGER` of
  `scripts/check_rules.py` (rule `xfail`). On a CUDA build its failure is printed as `EXPECTED ON CUDA` and not
  counted, and its passing fails until the line is deleted; Metal and CPU-only sessions are unchanged. A line
  enters only with a versioned upstream defect record and the maintainer's word; a rounding miss of the library never does. The
  list only shrinks, and a message in it is not reworded without its line.

## Where it goes

- The area of the code it tests (`unit_<area>`), as a sub-suite (`run_suite` row) of that area.
- Fast tier only if: it can fail; it is hermetic (no network, no user file, no dependence on core count,
  load or clock); it runs in-process on one thread; it leaves no files behind. An entry above 0.5 s in
  Release says why in its registration comment; the whole fast label stays under 60 s (90 s in a Debug build).

## A tester

- `mlxf_<thing>_tester.f90` beside the module, one-line `!@descr:` naming what it tests; a `private`
  module exporting only `run_all_<thing>_tests`, which prints `**** running all <thing> tests ****`; each
  `test_<what>` prints its name first. A form of a gate whose cost grows with the machine is a named-only
  sub-suite (registry table `NAMED_ONLY`, run only by `suite=<name>`), and its tester also exports its entry.
- No `stop` or `error stop` in a tester outside a guard-group member.
- No function reference or operator result inside an array constructor of handles (rules `ctorcall`,
  `ctorexpr`), at most five dummy
  arguments (rule `arity`); no test pins a compiler defect (a compiler that fixes it must not fail the
  build): accept the conforming result too, and test a diagnosis through a bypass every compiler takes.
- Register it with a `run_suite` row in `src/test/framework/mlxf_test_registry.f90`; a new area also needs its
  entry in `AREAS`, a `case` branch, the CTest list in `test/CMakeLists.txt` and the budget.
- An import three or more tests share sits at module scope; one a single test needs stays inside that test.

## Before handing over

- In a hand-configured build tree the freshly built executable is `<tree>/test/mlxf_test_exec`;
  `<tree>/bin/mlxf_test_exec` is the installed copy and stays stale until `cmake --install <tree>`.
  Run the one under `test/`, or install first.
- After the final test edit, follow [the skill's formatting steps](../SKILL.md#layout)
  for every touched tester and registry file, including new/untracked files. Format first, then run
  `scripts/check_tree.sh`; its read-only tree check covers both formatters. Build and run the fast gate
  in Debug and Release.
- A test that comes with a fix is run on the previous tree and shown to fail there; one that passes on both
  proves nothing about the change.
- A test that finds a defect: the fix lands in the same change and the test pins it. Deleting a test needs a
  kept test that reaches the same branch with the same assertion.
