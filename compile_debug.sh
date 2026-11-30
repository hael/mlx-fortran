#!/bin/bash
# Clean debug build (runtime checks including bounds) and install into build/.
#
#   ./compile_debug.sh                  library and tests; the fast test gate runs before installation
#   ./compile_debug.sh --exclude-tests  library only, no gate
#   ./compile_debug.sh --traps          add floating-point traps and signalling-NaN initialisation
#   ./compile_debug.sh -D<option>=<value> ...   CMake options for the configuration, in CMake's own form, e.g.
#                                       -DMLXF_REQUIRE_GPU=OFF -DMLXF_WERROR=ON -DFORTLS=OFF (the CI's setting)
# The script reads no environment variable of its own.
BUILD_TESTS=ON
DEBUG_TRAPS=OFF
CMAKE_OPTIONS=()
ROOT="$(cd "$(dirname "$0")" && pwd)"
source "$ROOT/scripts/mlxf_build_jobs.sh" || exit $?
. "$ROOT/scripts/mlxf_former_settings.sh" || exit $?
mlxf_former_settings compile_debug.sh MLXF_CMAKE_ARGS \
    "give CMake's options as arguments, in CMake's form: ./compile_debug.sh -DMLXF_WERROR=ON" || exit 1
for arg in "$@"; do
    case "$arg" in
        --exclude-tests) BUILD_TESTS=OFF ;;
        --traps) DEBUG_TRAPS=ON ;;
        -D?*=*) CMAKE_OPTIONS+=("$arg") ;;
        -h|--help)
            echo "usage: $(basename "$0") [--exclude-tests] [--traps] [-D<option>=<value> ...]"
            echo "Default jobs: available CPUs, or CMAKE_BUILD_PARALLEL_LEVEL when set."
            exit 0
            ;;
        *) echo "$(basename "$0"): unknown option: $arg (see --help)" >&2; exit 1 ;;
    esac
done
JOBS=$(mlxf_build_jobs) || exit $?
cd "$ROOT" || exit 1
rm -rf build
mkdir build
cd build
# the options given come last: one that repeats a setting of this line replaces it
cmake .. -DCMAKE_BUILD_TYPE=Debug -DBUILD_TESTS=${BUILD_TESTS} -DMLXF_DEBUG_TRAPS=${DEBUG_TRAPS} \
    ${CMAKE_OPTIONS[@]+"${CMAKE_OPTIONS[@]}"} || exit $?
make -j"$JOBS" || exit $?
# A failed gate is a failed build and installs nothing; its status is the script's status.
if [ "$BUILD_TESTS" = ON ]; then "$ROOT/scripts/run_fast_gate.sh" "$PWD" || GATE_RC=$?; fi
[ "${GATE_RC:-0}" = 0 ] && { make -j"$JOBS" install || exit $?; }
exit ${GATE_RC:-0}
