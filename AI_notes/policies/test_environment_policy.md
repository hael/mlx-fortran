# Test environment policy

This policy defines what the fast gate runs, how to write a check, and what a pass means on
each device. For the mechanics of adding a tester, see the
[testing reference](../../.github/skills/mlxf-modern-fortran/references/testing.md).

## 1. The environment

`mlxf_test_exec` is the project's test executable. It includes `src/test/` and the
`*_tester.f90` files next to library modules. The installed library contains no test code.
The compile scripts build the executable unless you pass `--exclude-tests` (`BUILD_TESTS=OFF`
in CMake).

```bash
build/test/mlxf_test_exec test=list
build/test/mlxf_test_exec test=unit_ops
build/test/mlxf_test_exec test=unit_fft suite=fft_nd device=all
scripts/run_fast_gate.sh build
```

| Directory under `src/test/` | Contents |
| --- | --- |
| `framework/` | Assertions, the suite registry, test definitions, random fixtures, and the probe of the generated C binding. |
| `bench/` | Manual measurements of BLAS crossover and user costs. |

Put test-only C and Fortran files in these directories. Give each source directory its
`.inf` file, and choose module names independently of the folder name. Keep a library
module's tester next to the module under `src/core/`.

### The fast gate

The compile scripts run `scripts/run_fast_gate.sh` after building and before installing.
It runs `scripts/check_tree.sh` first, then runs the CTest `fast` label with half the
machine's logical CPUs, rounded up. A failing check prevents installation.
`ctest_budget.py` reports a warning when elapsed test time exceeds 60 seconds, or 90
seconds in a Debug build, whose runtime checks slow the device suites. Each
CTest entry has a 600-second timeout.

CTest sets `OMP_NUM_THREADS=1`, `OMP_WAIT_POLICY=PASSIVE`, `OMP_THREAD_LIMIT=4`, and
`MLX_ENABLE_TF32=0`. On Linux it uses `<checkout>/.deps/tmp` for `TMPDIR`, so MLX can
load its compiled CPU kernels even when `/tmp` is mounted `noexec`. It also names
`<checkout>/.deps/tmp/kernel_cache` in `MLX_PTX_CACHE_DIR`, so that a CUDA build compiles
each custom kernel once and not in every test process. Remove that directory to time a
cold gate. Each CTest entry has its own working directory.

The budget is **13 CTest entries**. There are 11 `unit_<area>` suites, one
`object_contracts` guard group and `kernel_cache`, which runs `scripts/check_kernel_cache.py` on the
[kernel cache](../../docs/reference/binding_contract.md#the-compiled-kernel-cache-on-cuda). Add assertions to
an existing area when possible. A recorded Metal build runs both cache API checks. Disk entries and
races apply only to CUDA. A missing record, absent CUDA patch or unavailable CUDA GPU still reports
a skip. The release gate rejects every reported skip.
CMake checks the process count against `MLXF_CTEST_BUDGET`. Any increase needs a
maintainer decision or a plan that names the new entry, recorded in project history.
The [CTest registrations](../../test/CMakeLists.txt) explain what each process isolates.
The [suite registry](../../src/test/framework/mlxf_test_registry.f90) lists the actual sub-suites.

### Manual benchmarks

Use `test=bench_blas suite=crossover` for the [BLAS comparison](../../docs/guides/replace_blas.md)
and `test=bench_user_costs suite=costs` for evaluation, transfers and compiled callbacks.
Run them in a scratch directory. The BLAS benchmark appends to `bench_blas.tsv`.
Record the revision, build, device and precision settings. Timings never decide a test result.

Application workflows and their correctness checks live in [SIMPLE](../../docs/guides/simple_gpu.md).
Reduce a binding failure to a deterministic fixture here. Reuse an existing tester and
reference calculation when possible. The FFT tests combine direct sums with Parseval's identity
on odd and even packed spectra. Neither the tests nor the library link FFTW.

## 2. What a test is

A failed check must reach the process exit status. Use the assertions in
`mlxf_test_utils`. State the guarantee in the assertion message.

- Get expected values from a closed form, an independent Fortran calculation, an
  exact array operation, or a documented external reference. Use double precision
  in the reference where it matters.
- Name each tolerance. Derive it from the arithmetic or calibrate it on the CPU device
  and freeze it before running the checks it will judge. Investigate a miss before
  proposing a change to the bound.
- Judge a search whose result is not exact (a local optimiser) against an oracle of
  its whole domain, by rates over many searches and seeds. Take the bars from the
  reference method's own spread over seeds, freeze them before an alternative is
  built, and show that a planted wrong form fails them.
- Keep storage identity, numerical correctness, robustness across seeds, and timing
  distinct. Use `bits_equal` for storage identity. Check conventions explicitly,
  including order, index base, dimensions, FFT sign, and normalization.
- Reduce errors with `nan_maxval` or `nan_max` in `mlxf_test_reduce` so a NaN fails the
  check instead of disappearing in a maximum. Check that histories are finite before
  comparing them.
- Call `mlx_synchronize()` before taking each active-memory sample used in a
  comparison. Buffers may still be in use by queued work.
- Show that a regression check fails before the fix. Keep the input small enough to
  run regularly while still reaching the bug.

### Reproducible fixtures

Call `set_fixed_seed` and `seeded_random` from `mlxf_test_random` for host draws.
The test library owns its xoshiro256** sequence, fills arrays in element order, and
starts from a fixed seed even before explicit seeding. This keeps fixtures stable
when builds load different versions of `libgfortran`. The `ownrandom` rule forbids
`random_number`, `random_seed`, and `random_init` in `src/` and `test/`.
`unit_core suite=test_random` checks the sequence bit for bit. Use MLX keys for
`mlx_random_*` calls.

## 3. Failure paths

Test errors returned through `status` in the calling process. For a deliberate
library stop, add a guard to `GUARDS` and a matching `run_guard` branch in the
suite registry. Each guard names the device needed by its fixture.

| Command | Purpose |
| --- | --- |
| `mlxf_test_exec guard=<member>` | Run the child directly to inspect where it stops. |
| `mlxf_test_exec expect_abort <member>` | Run one child and check its exit status. |
| `mlxf_test_exec expect_aborts object_contracts` | Run every member of the guard group in its own process. |

The parent requires `MLXF_HARD_ERROR_STATUS`. Raw CTest `WILL_FAIL` would accept
unrelated failures as well. Make the intended stop the last statement the child
can reach, and prove the fixture with a passing sibling.

Allow a compiler to produce a conforming result after it fixes a defect. For example,
test allocatable-component assignment with either a counted copy or the diagnosed
bitwise copy. Use an unconditional bypass such as `allocate(source=)` to test the
diagnosis itself.

## 4. Devices

Use `test_devices(devs)` from `mlxf_test_utils` in operation testers. Tests run on
every available device by default. `device=cpu|gpu|all` restricts that selection.
Use the framework's device and skip helpers so the test executable and installed
consumer checks classify sessions consistently.

| MLX build and session | What the test executable can run |
| --- | --- |
| Metal with a GPU | CPU and Metal tests. |
| CUDA with a visible GPU | CPU and CUDA tests. Metal-only checks report a named skip. |
| Metal or CUDA with zero visible GPUs | Tests requiring allocation skip, since these builds need a GPU even for CPU arrays. |
| CPU-only MLX | CPU tests use the heap. GPU-only tests and guard members skip with a message. |

A backend query reports what was compiled in. A GPU count greater than zero means
a GPU is visible to the process. On CUDA the count respects `CUDA_VISIBLE_DEVICES`.
Without `libcuda.so.1`, a CUDA build needs the toolkit stub to link on a build host
and cannot run there. Test code uses `mlxf_test_utils` for GPU queries. The device
tester tests the raw count and is the exception recorded by the `devquery` rule.

The suites of an area run in one process, so the default device one suite leaves is
the next one's. A test procedure that selects a device saves the one it found and
sets it back before it returns. A check that needs the GPU selects it when the GPU
is among the devices asked for, and does not rely on the default. The `devrestore`
rule checks the first half and records its two exceptions; benchmarks and guard
members each run in a process of their own and are outside it.

`MLXF_REQUIRE_GPU` turns a missing GPU into a test failure. It defaults to ON on
Apple silicon and on builds against CUDA MLX. CPU-only CI sets it OFF. With it, a
session that opens no GPU stops `mlxf_test_exec` at preflight (`require_gpu` of
`mlxf_test_utils`): one failure that says what the backend needs and how to build a
suite that tests the CPU, and the fast gate names it once after the run. Preflight runs
before dispatch except in the two named first-call fixtures `kernel_cache_call` and
`kernel_cache_env`. They call the same preflight immediately after cache setup because
the device query initialises MLX and would invalidate the first-call check. On a CUDA
build the configure warns when the driver's CUDA release (nvidia-smi) is of an older
major version than the one MLX was built with, since such a driver opens no GPU. A headless
Metal session can be reproduced with `sandbox-exec -p "(version 1)(allow default)(deny iokit-open)"`
on a build with this option OFF.

Use tolerances for floating-point results on a GPU. Atomic reductions may add in
a different order each run. Test float64 arithmetic on the CPU device. Reserve
byte checks for storage or for an explicitly tested identity guarantee.

Use `metal_check_runs` for checks of the Metal allocator, buffer and wired limits,
capture, and Metal launch behavior. Check CUDA's own device information on CUDA.
Use `unit_fast` for custom kernels. Check execution on the target device and exercise
refusals separately. Source export and NVRTC compilation alone do not establish execution.

### Expected CUDA failures

`CUDA_EXPECTED` lists individual assertions that fail because of a documented
upstream MLX defect. An entry names the suite, assertion message, and exception
number. The test library prints an expected failure separately. If the assertion
starts passing, the gate fails until its entry is removed. The list applies only
to CUDA MLX.

Only a documented upstream defect belongs in the list. Keep tolerances fixed when
recording an exception. Record the affected version, upstream fix status, and local
validation separately. Source inspection can establish that a patch exists.
Closing a device exception requires a successful run on the affected backend.
`check_rules.py` ties the list to the shrinking `XFAIL_LEDGER` and the versioned
entry in this policy.

### CUDA exception 40

Affected MLX: 0.32.4.
Upstream fix: 0.32.5, [PR 4568](https://github.com/ml-explore/mlx/pull/4568).
Local status: closed for MLX 0.32.5 on RTX PRO 5000 Blackwell with CUDA 13.0.

The control failed `a negative integer parameter compiles` as listed. The candidate produced
the unexpected-pass diagnostic and reached both value checks. The pinned pair has no expected
CUDA failures. The historical 0.32.4 control kept its original exception.

## 5. Where a test goes

Register a sub-suite in its area with `run_suite` in the suite registry. A new
area needs an entry in `AREAS`, a dispatch branch, and an entry in
`MLXF_TEST_AREAS` in `test/CMakeLists.txt`. Both a new area and a new guard
group need a justified budget increase. `scripts/check_test_registry.py`
checks the registration.

Fast checks are self-contained. They need no network, user files, or particular
machine load or core count. By default they run in one thread in the area's
process. They remove any temporary files they create. Explain any entry over
0.5 seconds in Release in its registration comment. If a check is too slow,
reduce its fixture or iterations while preserving the guarantee.

Register expensive or special-purpose checks in `NAMED_ONLY` and run them by
naming `suite=`. If a large check is a fuller version of a fast check, keep the
same guarantee in a fixed-cost fast fixture. The owning plan names when to run
the full version.

| Named suite | Why it runs separately |
| --- | --- |
| `unit_core suite=recovery_half` | Evaluates a batch whose memory use scales with the GPU's buffer limit. |
| `unit_distributed suite=distributed_ring` | Requires two processes on MLX's ring backend. |
| `unit_fast suite=kernel_sources` | Checks backend source coverage and refusals. With `records=<dir>` it prepares input for `scripts/check_cuda_sources.sh`, which compiles CUDA sources with NVRTC for Blackwell without a GPU. |

Match the arithmetic when porting a kernel. Where Metal turns contraction off,
use `__fmul_rn(a, b)` for CUDA multiplications that feed an add or subtract.
`check_rules.py` checks this with the `kcontract` rule. A source that compiles
still needs a run on its device.

Verify test changes in Debug and Release.

## 6. Testers

Put `mlxf_<thing>_tester.f90` next to the module it tests. Keep the tester private
and export `run_all_<thing>_tests` plus any named-only suite it owns. Print
`**** running all <thing> tests ****` at suite entry and each `test_<what>` name
before running it. Use `stop` only in guard members.

Use a submodule when a tester needs private entities. Keep the interfaces shared
with the parent in the parent and put their bodies in a submodule. Calling a
private procedure whose body is in the parent can fail to link with GNU Fortran.
`scripts/house/check.py submodule_linkage` checks this. Keep equivalent branch and
assertion coverage when replacing a test.

The `unit_core suite=abi` test checks C and Fortran argument passing, return values,
struct layouts, and enumerators against the headers being bound. Its echo
functions need no MLX allocation. Update the probe tables when mlx-c adds a
struct or enumerator.

## 7. Python

Build and gate scripts must run with Python 3.7 and use only the standard library.
CMake selects the interpreter for the build and passes it to the gate.
