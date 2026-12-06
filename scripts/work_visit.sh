#!/usr/bin/env bash
# scripts/work_visit.sh -- a visit at work in one command: the card's session on a Linux host with an NVIDIA card,
# the gates on a Mac (the plan mlxf_cuda_blackwell.md, section 11).
#
#   scripts/work_visit.sh [out=<dir>] [build=yes|no] [plan=no|yes]
#
# Linux (the card's host), in this order, every output under out= (default
# $HOME/mlxf_evidence/cuda_blackwell/<date>_<time>):
#   build  ./compile_clean.sh from scratch (build=no keeps build/ as it is);
#   check  the card check: scripts/cuda_session.sh on build/'s Release tree, its directory out=/check; a failed
#          build or gate stops the visit here;
#   rows   scripts/cuda_session.sh steps=fetched,rows on the same tree, its directory out=/rows: the library as a
#          parent project's build takes it, and the joint search's forms on the card.
# macOS (the M2: gates only, nothing timed), every output under out= (default
# $HOME/mlxf_evidence/m2_gates/<date>_<time>):
#   clean  ./compile_clean.sh; debug ./compile_debug.sh; release scripts/release_gate.sh; each runs whatever the
#          others gave.
# Every step runs from the checkout with MLXC_ROOT, CUDA_HOME and CUDA_PATH removed from its environment: the build
# finds mlx-c and the toolkit by itself, as a clone with nothing set does. Each step's output goes to the screen and
# to out=/<step>.log, its exit status and wall time to out=/SUMMARY.txt; at the end out=.tar.gz holds the logs, the
# summary and the sessions' own archives, the one file to carry home. plan=yes prints the steps (on Linux with
# cuda_session.sh's plan of each session when build/ has the tests) and runs nothing. Exit status: 0 when every step
# passed, 1 when one failed, 2 on a usage error. The script reads no environment variable of its own.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT=""
BUILD=yes
PLAN=no
usage() { sed -n '5p' "$0" >&2; exit 2; }
for kv in "$@"; do
    case "$kv" in
        out=?*) OUT=${kv#*=} ;;
        build=yes|build=no) BUILD=${kv#*=} ;;
        plan=yes|plan=no) PLAN=${kv#*=} ;;
        -h|--help) sed -n '/^# scripts/,/^set -uo pipefail/p' "$0" | sed '$d'; exit 0 ;;
        *) usage ;;
    esac
done
case "$(uname -s)" in
    Linux) SITE=card ;;
    Darwin) SITE=mac ;;
    *) echo "work_visit: Linux (a card's host) or macOS" >&2; exit 2 ;;
esac
STAMP=$(date +%F_%H%M)
if [[ -z "$OUT" ]]; then
    OUT="$HOME/mlxf_evidence/cuda_blackwell/$STAMP"
    [[ $SITE == mac ]] && OUT="$HOME/mlxf_evidence/m2_gates/$STAMP"
fi
if [[ $PLAN == no ]]; then
    [[ -e "$OUT" ]] && { echo "work_visit: $OUT exists" >&2; exit 2; }
    mkdir -p "$OUT" || exit 2
    OUT="$(cd "$OUT" && pwd)"
fi
# nothing names mlx-c or the toolkit to the steps
CLEAN=(env -u MLXC_ROOT -u CUDA_HOME -u CUDA_PATH)
EXE="$ROOT/build/test/mlxf_test_exec"
FAILED=0

# step NAME CMD...: CMD from the checkout, its output on the screen and in OUT/NAME.log, a line of SUMMARY.txt;
# returns CMD's status. Under plan=yes the command, and a session's own plan when the tree to run it exists
step() {
    local name=$1 t0 rc
    shift
    if [[ $PLAN == yes ]]; then
        echo "  $name: $*"
        if [[ $name == check || $name == rows ]] && [[ -x "$EXE" ]]; then
            (cd "$ROOT" && "$@" --plan) 2>&1 | sed 's/^/      /'
        fi
        return 0
    fi
    echo "== work_visit $name: $*"
    t0=$SECONDS
    (cd "$ROOT" && "$@") 2>&1 | tee "$OUT/$name.log"
    rc=${PIPESTATUS[0]}
    printf '%-8s exit %d, %d s\n' "$name" "$rc" $((SECONDS - t0)) >> "$OUT/SUMMARY.txt"
    [[ $rc -eq 0 ]] || FAILED=1
    return "$rc"
}

# finish: the summary, the one archive to carry home, the exit status
finish() {
    [[ $PLAN == yes ]] && exit 0
    local parent base files=()
    parent=$(dirname "$OUT")
    base=$(basename "$OUT")
    echo "== work_visit: $([[ $FAILED -eq 0 ]] && echo 'every step passed' || echo 'a step FAILED'), $OUT"
    cat "$OUT/SUMMARY.txt"
    while IFS= read -r -d '' f; do files+=("$base/${f#"$OUT"/}"); done < \
        <(find "$OUT" -maxdepth 1 -type f \( -name '*.log' -o -name 'SUMMARY.txt' -o -name '*.tar.gz' \) -print0)
    (cd "$parent" && tar -czf "$base.tar.gz" "${files[@]}") && echo "work_visit: carry home $OUT.tar.gz"
    exit $FAILED
}

[[ $PLAN == yes ]] && echo "work_visit plan=yes: on $SITE, out=$OUT"
if [[ $SITE == card ]]; then
    if [[ $BUILD == yes ]]; then
        step build "${CLEAN[@]}" ./compile_clean.sh || finish
    fi
    if [[ $PLAN == no && ! -x "$EXE" ]]; then
        echo "work_visit: no Release tree with the tests in build/ (build=yes makes it)" >&2
        FAILED=1
        finish
    fi
    step check "${CLEAN[@]}" scripts/cuda_session.sh --out "$OUT/check" release="$ROOT/build" || finish
    step rows "${CLEAN[@]}" scripts/cuda_session.sh --out "$OUT/rows" release="$ROOT/build" steps=fetched,rows
else
    step clean "${CLEAN[@]}" ./compile_clean.sh
    step debug "${CLEAN[@]}" ./compile_debug.sh
    step release "${CLEAN[@]}" scripts/release_gate.sh
fi
finish
