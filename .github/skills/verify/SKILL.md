---
name: verify
description: Use to confirm that a change to mlx-fortran does what it should by building it and running it, before the work is handed over or committed. Covers the static gate, the incremental build and its fast gate, the tests of the touched area, a changed wrapper on both devices with the call its guard has to stop, the consumer check, and what a pass on this machine does not show.
---

# Verifying a change in mlx-fortran

A change is verified when the behaviour it was made for has been seen in a run of this build; tests that do not
reach the changed code show nothing about it. A change to documents, skills or checks only needs step 1. Writing a
test is in `mlxf-modern-fortran`'s `references/testing.md`, rebuilding a run's result in `mlxf-agent-runs`, section 3.

## 1. The static gate

```bash
scripts/check_tree.sh     # no compiler, seconds; it rewrites nothing: format the touched Fortran files first
```

## 2. Build what changed

```bash
./recompile.sh            # make, the fast gate (static gate, then ctest -L fast), make install; --no-gate: no gate
```

It keeps the build type and the options of `build/` (`CMAKE_BUILD_TYPE` in `build/CMakeCache.txt`) and reruns CMake
when a source under `src/` was added or removed. A failed gate installs nothing: `build/bin/mlxf_test_exec` is then
the previous build and `build/test/mlxf_test_exec` the fresh one. A compiler warning is a defect of the change.
The gate's budget of real time (60 s, 90 s in Debug) only warns; a failed entry fails it.

## 3. The tests of the touched area

```bash
build/bin/mlxf_test_exec test=list                           # areas, guard members, benchmarks, named-only suites
ctest --test-dir build -R '^unit_ops$' --output-on-failure   # one entry of the gate, in CTest's environment
MLX_ENABLE_TF32=0 build/bin/mlxf_test_exec test=unit_ops suite=ops_reduce device=cpu
```

The 13 fast entries cover 11 areas (`core`, `array`, `ops`, `linalg`, `fft`, `compile`, `transforms`,
`fast`, `random`, `io` and `distributed`), the object guards and the kernel cache. Use `unit_fast` for
custom kernels. Its named `suite=kernel_sources` exports records for `scripts/check_cuda_sources.sh`
when given `records=<existing directory>`. See `src/test/framework/mlxf_test_registry.f90` for
`run_suite` rows. Select `device=cpu|gpu|all` (default `all`). CTest gives each entry
its own directory and `MLX_ENABLE_TF32=0`, which the tolerances assume: by hand, set it, and start `io` and
`transforms` in an empty scratch directory, since they write files where they run. A run ends in `RESULT: PASS` or
`RESULT: FAIL`. A test that comes with a fix has to fail with the fix taken out by hand.

## 4. Exercise a changed wrapper

Run its sub-suite with `device=all` and read the output: the test has to reach both devices and assert the convention
the wrapper translates. A stop that is its contract is a member of the guard group; run the call that has to fail:

```bash
MLX_ENABLE_TF32=0 build/bin/mlxf_test_exec guard=guard_stale_handle         # the stop itself: exit status 86
MLX_ENABLE_TF32=0 build/bin/mlxf_test_exec expect_abort guard_stale_handle  # one member, judged by its status
MLX_ENABLE_TF32=0 build/bin/mlxf_test_exec expect_aborts object_contracts   # the group, as the gate runs it
```

Read the first once: the message has to be the guard's own, not an earlier stop of the fixture. For a public name
added or removed, `python3 scripts/list_public_api.py --write` and `python3 scripts/generate_api_reference.py`
renew the two generated files that are held to `src/core/mlxf.f90`.

## 5. The consumer

When the change touches the public names, the CMake or package files, `scripts/check_consumer.py` or an example of
the documents, run `scripts/check_install.sh` (it needs `pkg-config`): it installs `build/` into a scratch prefix
and builds and runs `test/consumer/` against it. `scripts/check_embed.sh` and `scripts/check_fetched.sh` are the
parent project that adds or fetches the library, as SIMPLE does (`docs/guides/use_from_simple.md`).

## 6. What a pass here does not show

- No Metal device: in a session that cannot open the GPU a Metal build of MLX allocates on neither device, and the
  device tests skip or, with `MLXF_REQUIRE_GPU` (on by default on Apple silicon), fail.
  `test=unit_core suite=device` prints the GPU count and the GPU's name: quote them with a GPU result.
- No NVIDIA device: a pass on Metal shows nothing of the kernels' CUDA sources or of the card, whose check is
  `scripts/cuda_session.sh --gate` on its host. Until that output is seen the CUDA result is reported as pending.
- One build type: a handover needs Debug and Release. `./compile_debug.sh` and `./compile_clean.sh` build the
  other, removing `build/` first; `./recompile.sh --build-dir <tree>` rebuilds a second, configured tree.
- The CI's Linux and CPU-only MLX (`scripts/ci_linux_job.sh`, `scripts/ci_cpu_job.sh`), and the Python floor, 3.7.

## 7. Report

Say which tree and build type were used, the GPU the session opened, the entries run with the result line of each,
and what was not run and why (the other build type, the card, the consumer). A failure outside the change is named.
