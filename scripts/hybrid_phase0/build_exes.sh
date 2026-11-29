#!/bin/bash
# build_exes.sh: the Release executables Phase 0's measurements compare, built into $K from pinned commits, and the
# FFTW probe. base: the sources before the profile rows; instr: with them; measure: base with the padded cube's two
# plans made with FFTW_MEASURE (fftw_measure.patch). Each tree is an export of its commit; the checkout is not touched.
set -u
source "$(dirname "$0")/common.sh"
BASE_COMMIT=2edf95faac05d8ae46f6ea20ad94aedb0061513d
INSTR_COMMIT=719123c22458a0d8e448c901f595c94e9a83bcdb
if [ -z "${MLXC_ROOT:-}" ] && [ -d "$R/.deps/install" ]; then export MLXC_ROOT="$R/.deps/install"; fi
JOBS=${JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || nproc)}
mkdir -p "$K/logs" "$K/base" "$K/instr" "$K/fftw_plan"
build() { # build <name> <commit> <exe> [patch]
    local src="$K/src_$1" tree="$K/build_$1"
    rm -rf "$src" "$tree"; mkdir -p "$src"
    git -C "$R" archive "$2" | tar -x -C "$src" || return 1
    if [ -n "${4:-}" ]; then ( cd "$src" && patch -p1 < "$4" ) || return 1; fi
    cmake -S "$src" -B "$tree" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON -DMLXF_WERROR=ON \
        -DCMAKE_INSTALL_PREFIX="$tree" > "$K/logs/build_$1.log" 2>&1 || return 2
    cmake --build "$tree" -j "$JOBS" >> "$K/logs/build_$1.log" 2>&1 || return 3
    cmake --install "$tree" >> "$K/logs/build_$1.log" 2>&1 || return 4
    cp "$tree/bin/mlxf_test_exec" "$3" || return 5
    echo "built $1 from $2: $3"
}
build base "$BASE_COMMIT" "$B" || { echo "base build failed, rc=$? ($K/logs/build_base.log)"; exit 1; }
build instr "$INSTR_COMMIT" "$I" || { echo "instr build failed, rc=$? ($K/logs/build_instr.log)"; exit 1; }
build measure "$BASE_COMMIT" "$M" "$HERE/fftw_measure.patch" \
    || { echo "measure build failed, rc=$? ($K/logs/build_measure.log)"; exit 1; }
# the probe links FFTW's single-precision library and its threads library (set FFTW_LIBDIR where brew has none)
FFTW_LIBDIR=${FFTW_LIBDIR:-$(brew --prefix fftw)/lib}
FFTW_THREADS=${FFTW_THREADS:-fftw3f_threads}
gfortran -O3 "$HERE/fftw_plan_bench.f90" -L"$FFTW_LIBDIR" -l"$FFTW_THREADS" -lfftw3f -o "$FB" \
    > "$K/logs/build_fftw_plan_bench.log" 2>&1 || { echo "probe build failed ($K/logs/build_fftw_plan_bench.log)"; exit 1; }
echo "built the FFTW probe: $FB"
( cd "$K" && shasum -a 256 base/mlxf_test_exec_release instr/mlxf_test_exec_release \
    fftw_plan/mlxf_test_exec_measure_release fftw_plan/fftw_plan_bench > SHA256SUMS.exes )
