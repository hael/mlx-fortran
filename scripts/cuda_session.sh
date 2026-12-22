#!/usr/bin/env bash
# scripts/cuda_session.sh -- qualify the binding on a Linux CUDA host.
#
#   scripts/cuda_session.sh [--plan] [--out DIR] [mlx=SOURCE] [release=TREE]
#       [--gate | steps=build,E1,gate,fetched] [tier=check|full]
#
# Default: run the fast gate on release=TREE or build/. --gate builds Debug and
# Release, runs both gates, then recovery and kernel source checks (E1). Pass
# mlx= with MLX's source or archive for offline NVRTC checks. tier=full adds
# the parent build check to the two-build gate or to a supplied Release gate.
# Use steps= alone for an explicit selection. It overrides the tier defaults.
# MLXC_ROOT selects the prefix (default .deps/install-cuda), CUDA_HOME the toolkit.
# --plan prints the selected steps. Each session saves facts, transcripts, a
# steps.tsv summary and an archive. A failed build or check exits nonzero.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARGS=("$@")
GATE=0
PLAN=0
OUT=""
MLX_SOURCE=""
ALL_STEPS="build,E1,gate,fetched"
SEL=""
RELEASE_TREE=""
TIER=check
usage() { sed -n '4,5p' "$0" >&2; exit 2; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        --gate) GATE=1 ;;
        --plan) PLAN=1 ;;
        --out) [[ $# -ge 2 ]] || usage; shift; OUT="$1" ;;
        mlx=?*) MLX_SOURCE="${1#*=}" ;;
        steps=?*) SEL="${1#*=}" ;;
        release=?*) RELEASE_TREE="${1#*=}" ;;
        tier=check|tier=full) TIER="${1#*=}" ;;
        -h|--help) sed -n '/^# scripts/,/^set -uo pipefail/p' "$0" | sed '$d'; exit 0 ;;
        *) usage ;;
    esac
    shift
done
[[ "$(uname -s)" == Linux ]] || { echo "cuda_session: Linux only" >&2; exit 2; }
# the card check runs on the checkout's Release tree when it has the tests and no tree is named
if [[ -z "$SEL" && -z "$RELEASE_TREE" && $TIER == check && $GATE -eq 0 && -x "$ROOT/build/test/mlxf_test_exec" ]]; then
    RELEASE_TREE="$ROOT/build"
fi
if [[ $GATE -eq 1 && -n "$SEL" ]]; then
    echo "cuda_session: --gate and steps= cannot be combined" >&2
    exit 2
fi
if [[ -z "$SEL" ]]; then
    if [[ $GATE -eq 1 || ( $TIER == full && -z "$RELEASE_TREE" ) ]]; then
        SEL=build,E1
    else
        SEL=gate
    fi
    [[ $TIER == full ]] && SEL+=,fetched
fi
for st in ${SEL//,/ }; do
    [[ ",$ALL_STEPS," == *",$st,"* ]] || { echo "cuda_session: steps= takes $ALL_STEPS: $st" >&2; exit 2; }
done
# want STEP: the step is selected
want() { [[ ",$SEL," == *",$1,"* ]]; }
if want build; then
    [[ -z "$RELEASE_TREE" ]] || { echo "cuda_session: release= replaces build: not both" >&2; exit 2; }
else
    want E1 && { echo "cuda_session: E1 runs the builds' gates: steps= with E1 needs build" >&2; exit 2; }
    [[ -n "$RELEASE_TREE" && -x "$RELEASE_TREE/test/mlxf_test_exec" ]] || \
        { echo "cuda_session: the steps without build need release=<a Release tree built with the tests>" >&2; exit 2; }
    RELEASE_TREE="$(cd "$RELEASE_TREE" && pwd)"
fi
MLXC_ROOT="${MLXC_ROOT:-$ROOT/.deps/install-cuda}"
[[ -d "$MLXC_ROOT" ]] || { echo "cuda_session: no mlx-c prefix $MLXC_ROOT (scripts/build_mlx_deps.sh --cuda makes it; MLXC_ROOT names another)" >&2; exit 2; }
MLXC_ROOT="$(cd "$MLXC_ROOT" && pwd)"
# the steps run in their own directories: a relative name is taken from here
case "$MLX_SOURCE" in ""|/*) ;; *) MLX_SOURCE="$PWD/$MLX_SOURCE" ;; esac
if [[ $PLAN -eq 1 ]]; then
    # Keep the preview in a temporary directory.
    OUT=$(mktemp -d) || exit 2
    trap 'rm -rf "$OUT"' EXIT
else
    [[ -n "$OUT" ]] || OUT="$ROOT/build/cuda_session/$(date +%Y-%m-%d_%H%M%S)"
    [[ -e "$OUT" ]] && { echo "cuda_session: $OUT exists" >&2; exit 2; }
fi
mkdir -p "$OUT/tmp" || exit 2
OUT="$(cd "$OUT" && pwd)"
CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}"
NCORES=$(nproc)
source "$ROOT/scripts/mlxf_python.sh"
PY=$(mlxf_python) || exit 2
export MLX_ENABLE_TF32=0 TMPDIR="$OUT/tmp"
# Use the same device ordering as nvidia-smi.
export CUDA_DEVICE_ORDER=PCI_BUS_ID
RELEASE="${RELEASE_TREE:-$OUT/build/release}"
DEBUG="$OUT/build/debug"
EXE="$RELEASE/test/mlxf_test_exec"

load1() { awk '{print $1}' /proc/loadavg; }
now() { date +%s.%N; }
# a GPU session: nvidia-smi lists a GPU and the MLX under MLXC_ROOT is a CUDA build
GPU=0
if command -v nvidia-smi > /dev/null 2>&1 && nvidia-smi -L 2>/dev/null | grep -q '^GPU '; then
    readelf -d "$MLXC_ROOT/lib/libmlx.so" 2>/dev/null | grep -q 'libcuda\.so\.1' && GPU=1
fi
gpu_apps() { nvidia-smi --query-compute-apps=pid,process_name,used_memory --format=csv,noheader 2>/dev/null | tr '\n' ';'; }

STEPS="$OUT/steps.tsv"
printf 'step\twhat\tstatus\twall_s\tload_before\tlog\n' > "$STEPS"
FAILED=0
# skip STEP WHAT REASON: the step's SKIP line and its row
skip() {
    if [[ $PLAN -eq 1 ]]; then
        printf '  %-6s %8s  %s: SKIP, %s\n' "$1" - "$2" "$3"
        return 0
    fi
    echo "SKIP $1 ($2): $3" | tee -a "$OUT/skips.txt"
    printf '%s\t%s\tskipped\t0\t%s\t%s\n' "$1" "$2" "$(load1)" "$3" >> "$STEPS"
}
# Run a step in its own directory and record its exit status and wall time.
run_step() {
    local step=$1 what=$2 log=$3 d lb t0 t1 rc st
    shift 3
    if [[ $PLAN -eq 1 ]]; then
        printf '  %-8s %s\n' "$step" "$what"
        return 0
    fi
    d="$OUT/$step"
    mkdir -p "$d/run"
    lb=$(load1)
    {
        echo "== $what"
        echo "start $(date '+%F %T') load: $(uptime)"
        [[ $GPU -eq 1 ]] && echo "card processes before: $(gpu_apps)"
        echo "command: $*"
    } > "$d/$log"
    t0=$(now)
    (cd "$d/run" && "$@") >> "$d/$log" 2>&1
    rc=$?
    t1=$(now)
    echo "exit $rc, end $(date '+%F %T') load: $(uptime)" >> "$d/$log"
    st=ok
    [[ $rc -eq 0 ]] || st=failed
    printf '%s\t%s\t%s\t%.1f\t%s\t%s\n' "$step" "$what" "$st" "$(awk -v a="$t0" -v b="$t1" 'BEGIN{print b - a}')" \
        "$lb" "$step/$log" >> "$STEPS"
    echo "$step: $what: $st"
    return $rc
}


# ---- facts ----
[[ $PLAN -eq 1 ]] || {
    echo "date: $(date '+%F %T %Z')"
    echo "host: $(hostname)"
    echo "session: $([[ $GPU -eq 1 ]] && echo GPU || echo 'CPU only (no CUDA GPU, or MLX is not a CUDA build): GPU checks skip')"
    echo "commit: $(git --no-optional-locks -C "$ROOT" log -1 --format=%H 2>/dev/null || echo unknown)"
    echo "uncommitted files: $(git --no-optional-locks -C "$ROOT" status --short 2>/dev/null | wc -l)"
    echo "os: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}") $(uname -r) $(uname -m)"
    echo "cpu: $(lscpu 2>/dev/null | sed -n 's/^Model name: *//p' | head -n 1), $NCORES cores"
    echo "memory: $(free -b | awk '/^Mem:/{print $2}') B"
    echo "load: $(uptime)"
    echo "glibc: $(getconf GNU_LIBC_VERSION 2>/dev/null)"
    echo "gfortran: $(gfortran --version 2>/dev/null | head -n 1)"
    echo "gcc: $(gcc --version 2>/dev/null | head -n 1)"
    echo "cmake: $(cmake --version 2>/dev/null | head -n 1)"
    echo "toolkit: $("$CUDA_HOME/bin/nvcc" --version 2>/dev/null | grep release || echo "no nvcc in $CUDA_HOME/bin")"
    echo "driver: $(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null | head -n 1 || true)"
    echo "gpus: $(nvidia-smi -L 2>/dev/null | tr '\n' ';' || true)"
    echo "card processes: $(gpu_apps)"
    echo "CUDA_VISIBLE_DEVICES: ${CUDA_VISIBLE_DEVICES-unset}"
    echo "MLX_ENABLE_TF32: $MLX_ENABLE_TF32"
    echo "MLXC_ROOT: $MLXC_ROOT"
    echo "steps: $SEL, release tree: $RELEASE"
    echo "---- mlxf_deps.txt"
    cat "$MLXC_ROOT/mlxf_deps.txt" 2>/dev/null || echo "none"
} > "$OUT/facts.txt"
if [[ $PLAN -eq 0 ]]; then
    nvidia-smi -q > "$OUT/facts_nvidia_smi_q.txt" 2>&1 || echo "no nvidia-smi" > "$OUT/facts_nvidia_smi_q.txt"
    cat "$OUT/facts.txt"
    # Record the selected steps before running them.
    "$0" --plan "${ARGS[@]}" | tee "$OUT/plan.txt" || exit 2
fi

# ---- build ----
REQ=OFF
[[ $GPU -eq 1 ]] && REQ=ON
build_tree() {  # build_tree TYPE TREE
    cmake -S "$ROOT" -B "$2" -DCMAKE_BUILD_TYPE="$1" -DBUILD_TESTS=ON -DFORTLS=OFF -DMLXF_WERROR=ON \
        -DMLXF_REQUIRE_GPU=$REQ -DMLXC_ROOT="$MLXC_ROOT" -DCMAKE_INSTALL_PREFIX="$2" && cmake --build "$2" -j "$NCORES"
}
if want build; then
    run_step build "Release from scratch" release.log build_tree Release "$RELEASE" || FAILED=1
    run_step build "Debug from scratch" debug.log build_tree Debug "$DEBUG" || FAILED=1
fi

# ---- E1: bring-up ----
if ! want E1; then
    :
elif [[ $FAILED -eq 0 ]]; then
    run_step E1 "fast gate, Release" gate_release.log "$ROOT/scripts/run_fast_gate.sh" "$RELEASE" || FAILED=1
    run_step E1 "fast gate, Debug" gate_debug.log "$ROOT/scripts/run_fast_gate.sh" "$DEBUG" || FAILED=1
    for pair in unit_core:recovery_half unit_fast:kernel_sources; do
        run_step E1 "${pair%%:*} suite=${pair#*:}, Release" "named_${pair#*:}.log" env OMP_NUM_THREADS=1 \
            "$EXE" "test=${pair%%:*}" "suite=${pair#*:}" || FAILED=1
    done
    if [[ -n "$MLX_SOURCE" ]] && ls "$CUDA_HOME"/lib64/libnvrtc.so.[0-9]* > /dev/null 2>&1; then
        run_step E1 "CUDA sources compiled with NVRTC, Release's records" cuda_sources.log env CUDA_HOME="$CUDA_HOME" \
            "$ROOT/scripts/check_cuda_sources.sh" "$RELEASE" mlx="$MLX_SOURCE" || FAILED=1
    else
        skip E1 "CUDA sources compiled with NVRTC" "needs mlx= and the toolkit's libnvrtc"
    fi
    # the fast gate's transcripts, and their counts per entry
    [[ $PLAN -eq 0 ]] && cp "$RELEASE/Testing/Temporary/LastTest.log" "$OUT/E1/LastTest_release.log"
    [[ $PLAN -eq 0 ]] && cp "$DEBUG/Testing/Temporary/LastTest.log" "$OUT/E1/LastTest_debug.log"
    [[ $PLAN -eq 0 ]] && "$PY" -I - "$OUT/E1/LastTest_release.log" "$OUT/E1/LastTest_debug.log" > "$OUT/E1/counts.tsv" <<'PYEOF'
import re
import sys
print('build\tentry\tgroups_run\tgroups_failed\tassertions\tassertions_failed\tguard_members_ok\tskips\texpected')
for path, build in zip(sys.argv[1:], ('release', 'debug')):
    rows, name = {}, None
    for line in open(path, errors='replace'):
        m = re.match(r'\d+/\d+ Testing: (\S+)', line)
        if m:
            name = m.group(1)
            rows[name] = ['', '', '', '', 0, 0, 0]
            continue
        if name is None:
            continue
        m = re.match(r'Test groups: (\d+) run; \d+ passed; (\d+) failed', line)
        if m:
            rows[name][0:2] = m.groups()
        m = re.match(r'Assertions: (\d+) evaluated; \d+ passed; (\d+) failed', line)
        if m:
            rows[name][2:4] = m.groups()
        if re.match(r'\s+ok\s+guard_', line):
            rows[name][4] += 1
        if 'SKIP' in line:
            rows[name][5] += 1
        # a failure the test library's CUDA_EXPECTED lists: printed, not counted as failed
        if line.startswith('EXPECTED ON CUDA: '):
            rows[name][6] += 1
    for name in sorted(rows):
        print('\t'.join([build, name] + [str(v) for v in rows[name]]))
PYEOF
else
    skip E1 "bring-up" "the build failed"
fi
pack() {
    local parent base
    parent=$(dirname "$OUT")
    base=$(basename "$OUT")
    (cd "$parent" && find "$base" -type f -size -50M ! -path "$base/build/*" ! -path "$base/tmp/*" -print0 \
        | tar --null -czf "$base.tar.gz" -T -)
    echo "cuda_session: packed $OUT.tar.gz"
}
# ---- gate: the fast gate of the Release tree ----
if want gate; then
    run_step gate "fast gate, Release" gate_release.log "$ROOT/scripts/run_fast_gate.sh" "$RELEASE" || FAILED=1
fi

if want fetched; then
    run_step fetched "check_fetched.sh, deps= the checkout's .deps" check_fetched.log \
        "$ROOT/scripts/check_fetched.sh" --keep deps="$ROOT/.deps" || FAILED=1
    if [[ $PLAN -eq 0 ]]; then
        # the kept scratch directory, as the check names it; the parent's programs there and what each loads
        kept=$(sed -n 's/^check_fetched: retained //p' "$OUT/fetched/check_fetched.log" | tail -n 1)
        if [[ -n "$kept" && -d "$kept" ]]; then
            find "$kept" -type f -name parent_program -print0 2> /dev/null | \
                while IFS= read -r -d '' prog; do echo "== $prog"; ldd "$prog"; done > "$OUT/fetched/ldd.txt" 2>&1
        else
            echo "the kept scratch directory was not found in check_fetched.log" > "$OUT/fetched/ldd.txt"
        fi
    fi
fi
[[ $PLAN -eq 1 ]] && exit 0
pack
[[ $FAILED -eq 0 ]] && echo "cuda_session: passed" || echo "cuda_session: FAILED (steps.tsv)"
exit $FAILED
