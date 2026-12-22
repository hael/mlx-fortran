#!/bin/bash
# scripts/run_fast_gate.sh -- the build-time test gate on a build with tests (BUILD_TESTS=ON).
#
#   scripts/run_fast_gate.sh [BUILD_DIR]        (default: build)
#
# First the static gate, scripts/check_tree.sh (file headers and unit boundaries, the rules reading can
# check, test registry, guide imports, submodule linkage, use-block form; a warning for untracked sources);
# a failure stops the gate before any test runs. Then `ctest -L fast` in BUILD_DIR with half
# the cores rounded up, teed to BUILD_DIR/test_runs/ctest_fast.log and handed to scripts/ctest_budget.py,
# which is silent when the gate passes within its budget of real time (60 s; 90 s in a Debug build, whose
# runtime checks slow the device suites), warns on an overrun and fails on a failed
# entry. The per-entry timings are kept beside the log (ctest_fast.log.timing.txt). On a CUDA build the assertions
# the test library expects to fail there (CUDA_EXPECTED of mlxf_test_defs: defects of MLX, each with its versioned exception)
# do not fail an entry; the gate names them after the run.
#
# Called by every compile_*.sh between `make` and `make install` unless --exclude-tests is given (a failed
# gate installs nothing), and by `make check`. The gate fails when ctest fails or when the transcript is not a
# complete run (the budget checker); the checker only reports times otherwise. Lifted from SIMPLE.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${1:-$ROOT/build}"
case "$BUILD" in /*) ;; *) BUILD="$ROOT/$BUILD" ;; esac
[ -f "$BUILD/CTestTestfile.cmake" ] || { echo "run_fast_gate: no CTest configuration in $BUILD (built with --exclude-tests? rebuild without it)" >&2; exit 2; }
if command -v nproc >/dev/null 2>&1; then ncpu=$(nproc); else ncpu=$(sysctl -n hw.ncpu); fi
jobs=$(( (ncpu + 1) / 2 )); [ "$jobs" -lt 1 ] && jobs=1
# The build's interpreter (MLXF_PYTHON3, cmake/Dependencies.cmake), not the python3 on PATH.
PY=$(sed -n 's/^MLXF_PYTHON3:INTERNAL=//p' "$BUILD/CMakeCache.txt")
[ -x "$PY" ] || { echo "run_fast_gate: no MLXF_PYTHON3 in $BUILD/CMakeCache.txt (reconfigure); using python3" >&2; PY=python3; }
# the static gate first (it also warns about untracked sources)
package=$(sed -n 's/^MLXC_DIR:PATH=//p' "$BUILD/CMakeCache.txt")
MLXC_ROOT="${package%/share/cmake/MLXC}" "$ROOT/scripts/check_tree.sh" "$PY" || exit 1
mkdir -p "$BUILD/test_runs"
LOG="$BUILD/test_runs/ctest_fast.log"
( cd "$BUILD" && ctest -L fast --output-on-failure --parallel "$jobs" --timeout 600 2>&1 ) | tee "$LOG"
ctest_status=${PIPESTATUS[0]}
# what a CUDA session expects to fail (the test library's list CUDA_EXPECTED) does not fail the gate: named here
LAST="$BUILD/Testing/Temporary/LastTest.log"
if grep -q '^EXPECTED ON CUDA: ' "$LAST" 2>/dev/null; then
    echo "run_fast_gate: expected on CUDA and not counted as failed (defects of MLX, each with its versioned exception):"
    grep '^EXPECTED ON CUDA: ' "$LAST" | sort -u | sed 's/^EXPECTED ON CUDA: /    /'
fi
# the budget of real time: the build type decides it (a Debug build runs the same entries with runtime checks)
BUDGET=60
[ "$(sed -n 's/^CMAKE_BUILD_TYPE:[A-Z]*=//p' "$BUILD/CMakeCache.txt")" = Debug ] && BUDGET=90
"$PY" "$ROOT/scripts/ctest_budget.py" "$LOG" --budget "$BUDGET" --quiet
budget_status=$?
if [ "$ctest_status" -ne 0 ]; then
    # built with MLXF_REQUIRE_GPU in a session that opens no GPU: mlxf_test_exec stopped before every test
    if grep -q '^FAIL: no GPU device opens in this session' "$LAST" 2>/dev/null; then
        echo "run_fast_gate: no GPU opens in this session and this build requires one (MLXF_REQUIRE_GPU=ON):" \
            "no test ran; the entries' output says what the GPU needs and how to build a suite that tests the CPU" >&2
    fi
    echo "run_fast_gate: ctest exited with status $ctest_status" >&2
    exit 1
fi
exit "$budget_status"
