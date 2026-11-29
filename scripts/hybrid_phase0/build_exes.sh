#!/bin/bash
# build_exes.sh: the Release executables Phase 0's measurements compare, built into $K from pinned commits, and the
# FFTW probe. base: the sources before the profile rows; instr: with them; measure: base with the padded cube's two
# plans made with FFTW_MEASURE (fftw_measure.patch). Each tree is an export of its commit; the checkout is not touched.
set -u
source "$(dirname "$0")/common.sh" "$@"
BASE_COMMIT=2edf95faac05d8ae46f6ea20ad94aedb0061513d
INSTR_COMMIT=719123c22458a0d8e448c901f595c94e9a83bcdb
# an export has no .deps: the checkout's own mlx-c, when it has one, is named to CMake
DEPS=()
if [ -d "$R/.deps/install" ]; then DEPS=("-DMLXC_ROOT=$R/.deps/install"); fi
source "$R/scripts/mlxf_build_jobs.sh" || exit $?
JOBS=$(mlxf_build_jobs "") || exit $?
mkdir -p "$K/logs" "$K/base" "$K/instr" "$K/fftw_plan"
build() { # build <name> <commit> <exe> [patch]
    local src="$K/src_$1" tree="$K/build_$1"
    rm -rf "$src" "$tree"; mkdir -p "$src"
    git -C "$R" archive "$2" | tar -x -C "$src" || return 1
    if [ -n "${4:-}" ]; then ( cd "$src" && patch -p1 < "$4" ) || return 1; fi
    cmake -S "$src" -B "$tree" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON -DMLXF_WERROR=ON \
        -DCMAKE_INSTALL_PREFIX="$tree" ${DEPS[@]+"${DEPS[@]}"} > "$K/logs/build_$1.log" 2>&1 || return 2
    cmake --build "$tree" -j "$JOBS" >> "$K/logs/build_$1.log" 2>&1 || return 3
    cmake --install "$tree" >> "$K/logs/build_$1.log" 2>&1 || return 4
    cp "$tree/bin/mlxf_test_exec" "$3" || return 5
    echo "built $1 from $2: $3"
}
build base "$BASE_COMMIT" "$B" || { echo "base build failed, rc=$? ($K/logs/build_base.log)"; exit 1; }
build instr "$INSTR_COMMIT" "$I" || { echo "instr build failed, rc=$? ($K/logs/build_instr.log)"; exit 1; }
build measure "$BASE_COMMIT" "$M" "$HERE/fftw_measure.patch" \
    || { echo "measure build failed, rc=$? ($K/logs/build_measure.log)"; exit 1; }
# the probe links the FFTW libraries the base build found: its configuration names them
FFTW_LIBS=$(sed -n 's/^-- FFTW ([^)]*): \([^,]*\), version [^,]*, threads \(.*\)$/\2 \1/p' "$K/logs/build_base.log")
[ -n "$FFTW_LIBS" ] || { echo "the base build names no FFTW with threads ($K/logs/build_base.log)"; exit 1; }
# two library paths, split into words on purpose
# shellcheck disable=SC2086
gfortran -O3 "$HERE/fftw_plan_bench.f90" $FFTW_LIBS -o "$FB" \
    > "$K/logs/build_fftw_plan_bench.log" 2>&1 || { echo "probe build failed ($K/logs/build_fftw_plan_bench.log)"; exit 1; }
echo "built the FFTW probe: $FB"
( cd "$K" && shasum -a 256 base/mlxf_test_exec_release instr/mlxf_test_exec_release \
    fftw_plan/mlxf_test_exec_measure_release fftw_plan/fftw_plan_bench > SHA256SUMS.exes )
