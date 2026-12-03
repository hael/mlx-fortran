#!/bin/bash
# build_exes.sh: the two Release executables Phase 3's measurements compare, built into $K: base, the pinned commit
# before the chain; final, the checkout's HEAD (the commit that holds the chain). Each tree is an export of its
# commit; the checkout is not touched.
set -u
source "$(dirname "$0")/common.sh" "$@"
BASE_COMMIT=871e045233d3471631d8d86693502e63d6247a48
FINAL_COMMIT=$(git -C "$R" rev-parse HEAD)
# the final executable is the checkout's HEAD: it must hold the chain (a later commit than the base) and the
# checkout must have nothing uncommitted, or the export would not be what is checked out
[ "$FINAL_COMMIT" != "$BASE_COMMIT" ] || { echo "build_exes: refused: HEAD is the base commit; commit the chain first" >&2; exit 2; }
[ -z "$(git -C "$R" status --porcelain --untracked-files=no)" ] || { echo "build_exes: refused: the checkout has uncommitted changes" >&2; exit 2; }
# an export has no .deps: the checkout's own mlx-c, when it has one, is named to CMake (the Metal prefix, or on a
# host with a card the CUDA one)
DEPS=()
if [ -d "$R/.deps/install" ]; then DEPS=("-DMLXC_ROOT=$R/.deps/install")
elif [ -d "$R/.deps/install-cuda" ]; then DEPS=("-DMLXC_ROOT=$R/.deps/install-cuda"); fi
# SHA-256 of a file: macOS has shasum, a Linux host may have sha256sum alone
if command -v sha256sum > /dev/null 2>&1; then SHA=(sha256sum); else SHA=(shasum -a 256); fi
source "$R/scripts/mlxf_build_jobs.sh" || exit $?
JOBS=$(mlxf_build_jobs "") || exit $?
mkdir -p "$K/logs" "$K/base" "$K/final"
build() { # build <name> <commit> <exe>
    local src="$K/src_$1" tree="$K/build_$1"
    rm -rf "$src" "$tree"; mkdir -p "$src"
    git -C "$R" archive "$2" | tar -x -C "$src" || return 1
    cmake -S "$src" -B "$tree" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON -DMLXF_WERROR=ON \
        -DCMAKE_INSTALL_PREFIX="$tree" ${DEPS[@]+"${DEPS[@]}"} > "$K/logs/build_$1.log" 2>&1 || return 2
    cmake --build "$tree" -j "$JOBS" >> "$K/logs/build_$1.log" 2>&1 || return 3
    cmake --install "$tree" >> "$K/logs/build_$1.log" 2>&1 || return 4
    cp "$tree/bin/mlxf_test_exec" "$3" || return 5
    echo "built $1 from $2: $3"
}
build base "$BASE_COMMIT" "$B" || { echo "base build failed, rc=$? ($K/logs/build_base.log)"; exit 1; }
build final "$FINAL_COMMIT" "$F" || { echo "final build failed, rc=$? ($K/logs/build_final.log)"; exit 1; }
# the final executable has the chain: its unit checks and the agreement modes before anything is timed
"$F" test=unit_kernels suite=hybrid_cycle > "$K/logs/check_hybrid_cycle.log" 2>&1 \
    || { echo "the final executable's hybrid_cycle checks failed ($K/logs/check_hybrid_cycle.log)"; exit 1; }
"$F" test=bench_workflow suite=hybrid mode=agree size=small nthr="$NT" > "$K/logs/check_agree_hybrid.log" 2>&1 \
    || { echo "the final executable's agreement of the chain failed ($K/logs/check_agree_hybrid.log)"; exit 1; }
( cd "$K" && { echo "base $BASE_COMMIT"; echo "final $FINAL_COMMIT"; "${SHA[@]}" base/mlxf_test_exec_release \
    final/mlxf_test_exec_release; } > SHA256SUMS.exes )
