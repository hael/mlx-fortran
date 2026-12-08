#!/usr/bin/env bash
# scripts/cuda_session.sh -- the CUDA plan's measurements on one CUDA machine from one command, packed to carry home.
#
#   scripts/cuda_session.sh [--gate] [--plan] [--out DIR] [--cases FILE] [--grid FILE] [tier=check|full]
#                           [steps=<list>] [release=<tree>] [repeat=1|2] [budget=<minutes>] [estimates=<tsv>]
#                           [mlx=<tree|archive>] [nthr=<n>] [parts=<list>] [record=<list>] [best=<n>]
#                           [rows_parts=<list>] [cpu=yes|no] [cpu_device=no|yes] [dry=no|yes]
#
# Two tiers (the plan mlxf_cuda_blackwell.md, decision 29). tier=check (the default) is the card check, about half an
# hour on a Release tree with the tests (release=, or the build step): the fast gate, every workflow's agreement of
# its CPU and GPU routes at size small, the accuracy suites once, the fused forms against their graph forms, and the
# kernel twins at one cell of the polar table; run it after a change that touches a CUDA path. tier=full is the
# characterization, hours: every step below; run it when a question it answers is open, unattended, on a quiet host.
# steps= replaces the tier's list. Before it starts the script prints its plan, each step with its estimate (the
# wall seconds of an earlier session on this card, estimates=, default scripts/cuda_session_estimates.tsv) and the
# total; --plan prints the plan alone and runs nothing. With budget= a step whose estimate would end it past the
# budget is skipped (named in skips.txt); the builds and the gates are never skipped. At the end TABLES.md holds the
# tables of what ran (scripts/cuda_session_tables.py). The steps, each with fixed parameters, every log and table
# under one directory (default build/cuda_session/<date>):
#   facts  the machine: nvidia-smi -q and -L, the driver, the toolkit, cuDNN, glibc, the compilers, the CPU, memory,
#          the load, the commit and its uncommitted files, the mlx-c prefix's mlxf_deps.txt
#   build  Debug and Release trees from scratch against MLXC_ROOT (warnings as errors, the tests; MLXF_REQUIRE_GPU on
#          a GPU session)
#   E1     bring-up: the fast gate in both builds, the named-only sub-suites in Release (distributed_ring aside), and
#          the CUDA sources compiled as MLX compiles them (scripts/check_cuda_sources.sh, when mlx= is given)
#   gate   the fast gate of the Release tree (release= or the build's); the card check's first step
#   agree  every workflow's agreement of its CPU and GPU routes: bench_workflow mode=agree size=small; reproject's
#          one GPU sample beyond its gate, recorded apart on CUDA (rounding upstream of the gather), is status apart
#   E2     transfer costs: bench_user_costs suite=costs on both devices
#   E3     parts sharing one card: scripts/run_parts.sh at parts= parts (default 1, 2, 3, 4 and 6; nthr= threads a
#          part, default cores / parts) on the polar table (suite time), without and
#          with MPS when nvidia-cuda-mps-control starts
#   E4     the toys' graph forms at SIMPLE's sizes on the GPU: the polar table, the projector, the PCG
#          reconstructor at n = 160 and 256; with cpu_device=yes the same on the host's CPU device (the polar table
#          there takes hours: the card was 124 to 178 times faster on 2026-12-04)
#   E5     precision: the accuracy suites on the GPU; with repeat=2 their two invocations' lines compared
#          (E5/repeat.txt)
#   E6     the kernel twins: each kept kernel's form against its graph form at one process (the polar tail, the
#          projector's gather, the pair list, the pose evaluation), and at the best part count each benchmark that
#          splits into parts; with repeat=1 a second invocation of the pairs whose ratio lies within 15 % of
#          acceptance 4's 1.30. The card check times the polar tail at one cell (B=250 R=250)
#   E7     the fused forms against their graph forms: the unit sub-suites that print them, on the GPU, their lines
#          gathered in E7/forms.txt
#   E8     the workflows: the record (all, bench, passes=3, at each record= part count of nthr= threads, a
#          one-process workflow at nthr=; cpu=no times the GPU passes alone, for a change that leaves the CPU routes
#          as they were), and the match and pose workflows on the GPU at each parts= count (the series of parts
#          sharing the card); dry=yes runs a dry run first (all, 2 x 2, small)
#   E9     TF32 (an experiment, never a default): the match and pcg workflows' agreement at small and their GPU
#          pass at bench, with MLX_ENABLE_TF32=1 beside 0
#   fetched  the library fetched and built by a parent project's build (scripts/check_fetched.sh --keep, deps= the
#          checkout's .deps), and ldd of the parent's program: the runtime it loads on this host
#   rows   the joint search's device forms: the unit sub-suites that replay them against the host's maps and scans
#          (eul_prob_tab_map_path_seeds and eul_prob_tab_screen_judged among them), the screen's sweep
#          (bench_polar_table suite=maps form=rows, case 2500_1 on scripts/cuda_session_grid_2500_1.txt, the M5's
#          sweep's grid, the window and the screen at pools 238, 1466 and 2500, one part of nthr= threads, default 8),
#          and match at bench on the GPU in brackets: the window joint_rows, map, map_rows, map; the disk map_rows,
#          map, map. A grid's part count is the first of rows_parts= at which its first form runs (the guard of
#          scripts/run_parts.sh refuses what the card cannot hold); its other forms run at that count
# A GPU session needs nvidia-smi to list a GPU and MLXC_ROOT's MLX to be a CUDA build (its libmlx.so links
# libcuda.so.1). Elsewhere a step that needs the GPU prints a SKIP line and the CPU parts run. The polar table's
# steps read SIMPLE's measured sizes from --cases, by default scripts/cuda_session_cases.txt. E3 and E4 still ask
# for --grid (by default scripts/cuda_session_grid.txt, the grid on case 2500_4), which no step reads now; the step
# rows reads its own grid, scripts/cuda_session_grid_2500_1.txt. Every step records its wall time, the load and the
# card's processes before it (steps.tsv). The directory is packed as <dir>.tar.gz without the build trees and MLX's
# caches. --gate runs facts, build and E1 alone and exits 1 on any failure: the CUDA release check. Exit status: 1
# when the build, E1 or gate failed, 2 on a usage error, else 0 (the other steps are reported, not gated).
# MLX_ENABLE_TF32=0.
#   tier=                 check (default) or full: the steps when steps= is not given (above)
#   repeat=               the invocations of a repeated step: 1 (the card check's default) or 2 (the full tier's)
#   budget=               minutes: a step whose estimate would end past them is skipped (default: no budget)
#   estimates=            a steps.tsv-like table (what, wall seconds) of an earlier session on this card
#   cpu=                  no: E8's record times the GPU passes alone (default yes)
#   cpu_device=           yes: E4 also on the host's CPU device (default no)
#   dry=                  yes: E8 begins with a dry run (default no)
#   mlx=                  MLX's source tree or its tag's archive, for the source check (without it, skipped)
#   nthr=                 the threads a part of E3's series and E6's split (default: the cores over the parts)
#   parts=                E3's part counts, comma separated (default 1,2,3,4,6)
#   steps=                the steps after facts, comma separated, from build, E1, gate, agree, E2, ..., E9, fetched,
#                         rows (default the tier's); E1 needs build
#   release=              a Release tree built with the tests, used in place of build's (steps= without build)
#   record=               E8's part counts of the workflows' record, comma separated (default 3)
#   best=                 the best part count E6 splits at when E3 does not run (default E3's, else 1)
#   rows_parts=           the part counts the step rows tries for a grid, in order (default 6,3,2,1)
# The variables read are others': no setting of the script's own is one.
#   MLXC_ROOT             CMake's package root of mlx-c: the prefix (default .deps/install-cuda, which
#                         scripts/build_mlx_deps.sh --cuda makes; without a GPU, one whose MLX runs here)
#   CUDA_HOME             NVIDIA's: the toolkit (default /usr/local/cuda): nvcc's version, NVRTC for the source check
#   CUDA_VISIBLE_DEVICES  NVIDIA's: pins the card
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARGS=("$@")
GATE=0
PLAN=0
OUT=""
CASES=""
GRID=""
MLX_SOURCE=""
NTHR=""
PARTS="1,2,3,4,6"
ALL_STEPS="build,E1,gate,agree,E2,E3,E4,E5,E6,E7,E8,E9,fetched,rows"
RECORD="3"
ROWS_PARTS="6,3,2,1"
BEST_GIVEN=""
SEL=""
RELEASE_TREE=""
TIER=check
REPEAT=""
BUDGET=""
ESTIMATES="$ROOT/scripts/cuda_session_estimates.tsv"
CPU_PASSES=yes
CPU_DEVICE=no
DRY=no
usage() { sed -n '4,7p' "$0" >&2; exit 2; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        --gate) GATE=1 ;;
        --plan) PLAN=1 ;;
        --out) [[ $# -ge 2 ]] || usage; shift; OUT="$1" ;;
        --cases) [[ $# -ge 2 ]] || usage; shift; CASES="$1" ;;
        --grid) [[ $# -ge 2 ]] || usage; shift; GRID="$1" ;;
        mlx=?*) MLX_SOURCE="${1#*=}" ;;
        nthr=?*) NTHR="${1#*=}" ;;
        parts=?*) PARTS="${1#*=}" ;;
        steps=?*) SEL="${1#*=}" ;;
        release=?*) RELEASE_TREE="${1#*=}" ;;
        record=?*) RECORD="${1#*=}" ;;
        best=?*) BEST_GIVEN="${1#*=}" ;;
        rows_parts=?*) ROWS_PARTS="${1#*=}" ;;
        tier=check|tier=full) TIER="${1#*=}" ;;
        repeat=1|repeat=2) REPEAT="${1#*=}" ;;
        budget=?*) BUDGET="${1#*=}" ;;
        estimates=?*) ESTIMATES="${1#*=}" ;;
        cpu=yes|cpu=no) CPU_PASSES="${1#*=}" ;;
        cpu_device=yes|cpu_device=no) CPU_DEVICE="${1#*=}" ;;
        dry=yes|dry=no) DRY="${1#*=}" ;;
        -h|--help) sed -n '/^# scripts/,/^set -uo pipefail/p' "$0" | sed '$d'; exit 0 ;;
        *) usage ;;
    esac
    shift
done
[[ "$(uname -s)" == Linux ]] || { echo "cuda_session: Linux only" >&2; exit 2; }
[[ -z "$NTHR" || "$NTHR" =~ ^[1-9][0-9]*$ ]] || { echo "cuda_session: nthr= is a positive integer" >&2; exit 2; }
[[ "$PARTS" =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || \
    { echo "cuda_session: parts= is a list of positive integers" >&2; exit 2; }
[[ "$RECORD" =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || \
    { echo "cuda_session: record= is a list of positive integers" >&2; exit 2; }
[[ "$ROWS_PARTS" =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || \
    { echo "cuda_session: rows_parts= is a list of positive integers" >&2; exit 2; }
[[ -z "$BEST_GIVEN" || "$BEST_GIVEN" =~ ^[1-9][0-9]*$ ]] || \
    { echo "cuda_session: best= is a positive integer" >&2; exit 2; }
[[ -z "$BUDGET" || "$BUDGET" =~ ^[1-9][0-9]*$ ]] || { echo "cuda_session: budget= is minutes, an integer" >&2; exit 2; }
[[ -f "$ESTIMATES" ]] || ESTIMATES=""
# the card check runs on the checkout's Release tree when it has the tests and no tree is named
if [[ -z "$SEL" && -z "$RELEASE_TREE" && $TIER == check && -x "$ROOT/build/test/mlxf_test_exec" ]]; then
    RELEASE_TREE="$ROOT/build"
fi
if [[ -z "$SEL" ]]; then
    case "$TIER" in
        check) SEL="gate,agree,E5,E7,E6" ;;
        full) SEL="agree,E2,E3,E4,E5,E6,E7,E8,E9"; [[ -n "$RELEASE_TREE" ]] && SEL="gate,$SEL" || SEL="build,E1,$SEL" ;;
    esac
fi
[[ -n "$REPEAT" ]] || { [[ $TIER == full ]] && REPEAT=2 || REPEAT=1; }
for st in ${SEL//,/ }; do
    [[ ",$ALL_STEPS," == *",$st,"* ]] || { echo "cuda_session: steps= takes $ALL_STEPS: $st" >&2; exit 2; }
done
[[ $GATE -eq 1 ]] && SEL="build,E1"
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
# the polar benchmarks' geometry: the tree's files when none is named
[[ -n "$CASES" ]] || CASES="$ROOT/scripts/cuda_session_cases.txt"
[[ -n "$GRID" ]] || GRID="$ROOT/scripts/cuda_session_grid.txt"
ROWS_GRID="$ROOT/scripts/cuda_session_grid_2500_1.txt"
for f in "$CASES" "$GRID" "$ROWS_GRID"; do
    [[ -z "$f" || -f "$f" ]] || { echo "cuda_session: no file $f" >&2; exit 2; }
done
[[ -z "$MLX_SOURCE" || -e "$MLX_SOURCE" ]] || { echo "cuda_session: no $MLX_SOURCE (mlx=)" >&2; exit 2; }
# the steps run in their own directories: a relative name is taken from here
case "$MLX_SOURCE" in ""|/*) ;; *) MLX_SOURCE="$PWD/$MLX_SOURCE" ;; esac
[[ -n "$CASES" ]] && CASES="$(cd "$(dirname "$CASES")" && pwd)/$(basename "$CASES")"
[[ -n "$GRID" ]] && GRID="$(cd "$(dirname "$GRID")" && pwd)/$(basename "$GRID")"
if [[ $PLAN -eq 1 ]]; then
    # the plan writes nothing to keep: its rows go to a scratch directory removed at the end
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
# CUDA numbers the cards by PCI bus, as nvidia-smi does, so that an index in CUDA_VISIBLE_DEVICES names the card the
# facts and the memory guard read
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
FAILED_E1=0
START=$(now)
PLANNED=0
UNKNOWN=0
# estimate WHAT: WHAT's wall seconds in estimates= (a steps.tsv: its largest row that ran), empty when it has none
estimate() {
    [[ -n "$ESTIMATES" ]] || return 0
    awk -F'\t' -v w="$1" '$2 == w && $3 != "skipped" && $4 + 0 > m {m = $4 + 0} END {if (m > 0) printf "%.0f", m}' \
        "$ESTIMATES"
}
# skip STEP WHAT REASON: the step's SKIP line and its row
skip() {
    if [[ $PLAN -eq 1 ]]; then
        printf '  %-6s %8s  %s: SKIP, %s\n' "$1" - "$2" "$3"
        return 0
    fi
    echo "SKIP $1 ($2): $3" | tee -a "$OUT/skips.txt"
    printf '%s\t%s\tskipped\t0\t%s\t%s\n' "$1" "$2" "$(load1)" "$3" >> "$STEPS"
}
# recorded_apart STEP WHAT LOG: whether a failed step is the miss Hans ruled recorded apart on CUDA (2026-12-07):
# reproject's agreement at small with one GPU sample beyond its Metal-calibrated gate and nothing else failed, the
# GPU's error no larger than the card's 2.975e-05. The test stays as it is; a larger or another miss still fails
REPROJECT_APART_GPU=2.975e-05
recorded_apart() {
    [[ $1 == agree && $2 == "reproject agreement at small" ]] || return 1
    grep -q '^Assertions: [0-9]* evaluated; [0-9]* passed; 1 failed\.$' "$3" || return 1
    grep -qx 'FAIL: bench_workflow reproject: the two modes agree:  gpu sections beyond the gate: 1' "$3" || return 1
    awk -v cap="$REPROJECT_APART_GPU" '/sections against the stencil in double:/ {
            for (i = 1; i < NF; i++) if ($i == "gpu") { g = $(i + 1); sub(/,$/, "", g); n++ } }
        END { exit !(n == 1 && g + 0 > 0 && g + 0 <= cap + 0) }' "$3"
}
# run_step STEP WHAT LOG CMD...: CMD in $OUT/STEP/run, its output in $OUT/STEP/LOG with the load and the card's
# processes before it and the load after it; a row of steps.tsv; returns CMD's status. Under --plan the step's line
# and estimate instead; with budget= a step past the budget is skipped (never a build or a gate)
run_step() {
    local step=$1 what=$2 log=$3 d lb t0 t1 rc st est
    shift 3
    est=$(estimate "$what")
    if [[ $PLAN -eq 1 ]]; then
        printf '  %-6s %8s  %s\n' "$step" "${est:-?}" "$what"
        if [[ -n "$est" ]]; then PLANNED=$((PLANNED + est)); else UNKNOWN=$((UNKNOWN + 1)); fi
        return 0
    fi
    if [[ -n "$BUDGET" && -n "$est" && $step != build && $step != E1 && $step != gate ]] && \
            awk -v a="$START" -v b="$(now)" -v e="$est" -v m="$BUDGET" 'BEGIN {exit !(b - a + e > 60 * m)}'; then
        skip "$step" "$what" "beyond the budget of $BUDGET minutes (estimate $est s)"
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
    [[ $st == failed ]] && recorded_apart "$step" "$what" "$d/$log" && st=apart
    printf '%s\t%s\t%s\t%.1f\t%s\t%s\n' "$step" "$what" "$st" "$(awk -v a="$t0" -v b="$t1" 'BEGIN{print b - a}')" \
        "$lb" "$step/$log" >> "$STEPS"
    echo "$step: $what: $st"
    return $rc
}

# plan_end: the plan's total, then the end of a --plan run
plan_end() {
    echo "cuda_session: planned about $(( (PLANNED + 59) / 60 )) minutes$([[ $UNKNOWN -gt 0 ]] && \
        echo ", and $UNKNOWN steps without an estimate")$([[ -n "$BUDGET" ]] && echo "; budget $BUDGET minutes")"
    exit 0
}
if [[ $PLAN -eq 1 ]]; then
    echo "cuda_session --plan: tier $TIER, steps $SEL, repeat=$REPEAT; estimates ${ESTIMATES:-none} (seconds)"
fi

# ---- facts ----
[[ $PLAN -eq 1 ]] || {
    echo "date: $(date '+%F %T %Z')"
    echo "host: $(hostname)"
    echo "session: $([[ $GPU -eq 1 ]] && echo GPU || echo 'CPU only (no CUDA GPU, or MLX is not a CUDA build): the GPU parts skip')"
    echo "commit: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "uncommitted files: $(git -C "$ROOT" status --short 2>/dev/null | wc -l)"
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
    echo "cases: ${CASES:-none}; grid: ${GRID:-none}"
    echo "steps: $SEL; release tree: $RELEASE; threads a part: ${NTHR:-the cores over the parts}; parts: $PARTS"
    echo "---- mlxf_deps.txt"
    cat "$MLXC_ROOT/mlxf_deps.txt" 2>/dev/null || echo "none"
} > "$OUT/facts.txt"
if [[ $PLAN -eq 0 ]]; then
    nvidia-smi -q > "$OUT/facts_nvidia_smi_q.txt" 2>&1 || echo "no nvidia-smi" > "$OUT/facts_nvidia_smi_q.txt"
    cat "$OUT/facts.txt"
    # the plan, each step with its estimate, before anything runs
    "$0" --plan "${ARGS[@]}" | tee "$OUT/plan.txt"
fi

# ---- build ----
REQ=OFF
[[ $GPU -eq 1 ]] && REQ=ON
build_tree() {  # build_tree TYPE TREE
    cmake -S "$ROOT" -B "$2" -DCMAKE_BUILD_TYPE="$1" -DBUILD_TESTS=ON -DFORTLS=OFF -DMLXF_WERROR=ON \
        -DMLXF_REQUIRE_GPU=$REQ -DMLXC_ROOT="$MLXC_ROOT" -DCMAKE_INSTALL_PREFIX="$2" && cmake --build "$2" -j "$NCORES"
}
if want build; then
    run_step build "Release from scratch" release.log build_tree Release "$RELEASE" || FAILED_E1=1
    run_step build "Debug from scratch" debug.log build_tree Debug "$DEBUG" || FAILED_E1=1
fi

# ---- E1: bring-up ----
if ! want E1; then
    :
elif [[ $FAILED_E1 -eq 0 ]]; then
    run_step E1 "fast gate, Release" gate_release.log "$ROOT/scripts/run_fast_gate.sh" "$RELEASE" || FAILED_E1=1
    run_step E1 "fast gate, Debug" gate_debug.log "$ROOT/scripts/run_fast_gate.sh" "$DEBUG" || FAILED_E1=1
    for pair in unit_core:recovery_half unit_kernels:polar_shiftmap_accuracy unit_kernels:reconstructor_n32 \
            unit_fast:kernel_sources; do
        run_step E1 "${pair%%:*} suite=${pair#*:}, Release" "named_${pair#*:}.log" env OMP_NUM_THREADS=1 \
            "$EXE" "test=${pair%%:*}" "suite=${pair#*:}" || FAILED_E1=1
    done
    if [[ -n "$MLX_SOURCE" ]] && ls "$CUDA_HOME"/lib64/libnvrtc.so.[0-9]* > /dev/null 2>&1; then
        run_step E1 "CUDA sources compiled with NVRTC, Release's records" cuda_sources.log env CUDA_HOME="$CUDA_HOME" \
            "$ROOT/scripts/check_cuda_sources.sh" "$RELEASE" mlx="$MLX_SOURCE" || FAILED_E1=1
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
[[ $GATE -eq 1 && $PLAN -eq 1 ]] && plan_end
if [[ $GATE -eq 1 ]]; then
    pack
    [[ $FAILED_E1 -eq 0 ]] && echo "cuda_session --gate: passed" || echo "cuda_session --gate: FAILED (steps.tsv)"
    exit $FAILED_E1
fi

if [[ $PLAN -eq 0 && ! -x "$EXE" ]]; then
    skip E2-E9 "the measurements" "no Release build"
    pack
    exit 1
fi

# ---- gate: the fast gate of the Release tree ----
if want gate; then
    run_step gate "fast gate, Release" gate_release.log "$ROOT/scripts/run_fast_gate.sh" "$RELEASE" || FAILED_E1=1
fi

# ---- agree: every workflow's CPU and GPU routes against each other ----
if want agree; then
    if [[ $GPU -eq 1 ]]; then
        anthr=${NTHR:-8}
        for wf in match reproject pose pcg shift joint view hybrid; do
            run_step agree "$wf agreement at small" "agree_$wf.log" "$EXE" test=bench_workflow suite=$wf mode=agree \
                size=small nthr=$anthr
        done
    else
        skip agree "the workflows' agreement" "no CUDA GPU in this session"
    fi
fi

# the best part count E6 splits at: E3's, else best=, else 1
BEST_N=${BEST_GIVEN:-1}
twice() {  # twice STEP WHAT LOG CMD...: repeat= invocations into one run directory
    local step=$1 what=$2 log=$3 k
    shift 3
    for k in $(seq 1 "$REPEAT"); do run_step "$step" "$what, invocation $k" "${log}_$k.log" "$@"; done
}
# ---- E2: transfer costs ----
if want E2; then
    if [[ $GPU -eq 1 ]]; then
        twice E2 "bench_user_costs suite=costs device=all" user_costs "$EXE" test=bench_user_costs suite=costs \
            device=all
    else
        twice E2 "bench_user_costs suite=costs device=cpu" user_costs_cpu "$EXE" test=bench_user_costs suite=costs \
            device=cpu
        skip E2 "bench_user_costs on the GPU" "no CUDA GPU in this session"
    fi
fi

# ---- E3: parts sharing one card ----
if want E3; then
    series() {  # series SUITE UNIT MPS: one table of parts= parts
        local suite=$1 unit=$2 mps=$3 n nthr keys
        keys=(cases="$CASES" passes=3)
        for n in ${PARTS//,/ }; do
            nthr=${NTHR:-$(( NCORES / n ))}
            [[ $nthr -ge 1 ]] || nthr=1
            run_step E3 "$suite at $n parts, MPS $mps" "${suite}_mps_${mps}_n$n.log" \
                "$ROOT/scripts/run_parts.sh" "$EXE" "$n" "$nthr" "$OUT/E3/${suite}_mps_$mps/n$n" \
                test=bench_polar_table suite="$suite" unit="$unit" tsv="$OUT/E3/${suite}_mps_$mps.tsv" "${keys[@]}"
        done
    }
    if [[ $GPU -eq 0 ]]; then
        skip E3 "parts sharing one card" "no CUDA GPU in this session"
    elif [[ -z "$CASES" || -z "$GRID" ]]; then
        skip E3 "parts sharing one card" "needs --cases and --grid"
    else
        series time pairs off
        export CUDA_MPS_PIPE_DIRECTORY="$OUT/tmp/mps_pipe" CUDA_MPS_LOG_DIRECTORY="$OUT/E3/mps_log"
        mkdir -p "$CUDA_MPS_PIPE_DIRECTORY" "$CUDA_MPS_LOG_DIRECTORY"
        if [[ $PLAN -eq 1 ]]; then
            series time pairs on
        elif command -v nvidia-cuda-mps-control > /dev/null 2>&1 && \
                nvidia-cuda-mps-control -d > "$OUT/E3/mps_start.log" 2>&1; then
            series time pairs on
            echo quit | nvidia-cuda-mps-control > "$OUT/E3/mps_stop.log" 2>&1
        else
            skip E3 "parts sharing one card with MPS" "nvidia-cuda-mps-control did not start (E3/mps_start.log)"
        fi
        unset CUDA_MPS_PIPE_DIRECTORY CUDA_MPS_LOG_DIRECTORY
        # the best part count: the largest summed median rate of the polar table without MPS
        BEST_N=$(awk -F'\t' 'NR > 1 && $5 == "ok" && $24 + 0 > best {best = $24 + 0; n = $3}
            END {print (n + 0 > 0 ? n : 1)}' \
            "$OUT/E3/time_mps_off.tsv" 2>/dev/null || echo 1)
    fi
fi

# ---- E4: the toys' graph forms at SIMPLE's sizes ----
if want E4; then
    if [[ $GPU -eq 1 && -n "$CASES" && -n "$GRID" ]]; then
        twice E4 "polar table suite=time device=gpu" polar_time_gpu "$EXE" test=bench_polar_table suite=time \
            cases="$CASES" device=gpu passes=3
        if [[ $CPU_DEVICE == yes ]]; then
            twice E4 "polar table suite=time device=cpu" polar_time_cpu "$EXE" test=bench_polar_table suite=time \
                cases="$CASES" device=cpu nthr="$NCORES" passes=3
        else
            skip E4 "the polar table on the CPU device" "cpu_device=yes runs it (hours)"
        fi
    elif [[ $GPU -eq 1 ]]; then
        skip E4 "the polar table" "needs --cases and --grid"
    else
        skip E4 "the polar table, both devices" \
            "its memory budget is the GPU's: no CUDA GPU in this session"
    fi
    if [[ $GPU -eq 1 ]]; then
        twice E4 "projector suite=time" projector_time "$EXE" test=bench_projector suite=time passes=3
        for n in 160 256; do
            twice E4 "reconstructor n=$n device=gpu" "recon_${n}_gpu" "$EXE" test=bench_recon_pcg suite=time n=$n \
                device=gpu
        done
    else
        skip E4 "projector suite=time" "no CUDA GPU in this session"
        for n in 160 256; do skip E4 "reconstructor n=$n device=gpu" "no CUDA GPU in this session"; done
    fi
    skip E4 "projector on the CPU device" "its suite=time selects the GPU"
    for n in 160 256; do
        if [[ $CPU_DEVICE == yes ]]; then
            twice E4 "reconstructor n=$n device=cpu" "recon_${n}_cpu" env OMP_NUM_THREADS="$NCORES" "$EXE" \
                test=bench_recon_pcg suite=time n=$n device=cpu
        else
            skip E4 "reconstructor n=$n device=cpu" "cpu_device=yes runs it"
        fi
    done
fi

# ---- E5: precision ----
# the lines of an accuracy run that two invocations must repeat: every line but those that hold a time
stable_lines() { grep -v -E '[0-9] s\b|[0-9] s\)|seconds|^(==|start|exit|command|card processes)' "$1"; }
if want E5; then
    if [[ $GPU -eq 1 ]]; then
        if [[ -n "$CASES" ]]; then
            twice E5 "polar table suite=accuracy device=gpu" polar_accuracy "$EXE" test=bench_polar_table \
                suite=accuracy cases="$CASES" device=gpu
        else
            skip E5 "polar table suite=accuracy" "needs --cases"
        fi
        twice E5 "projector suite=accuracy device=gpu" projector_accuracy "$EXE" test=bench_projector \
            suite=accuracy device=gpu
        twice E5 "cartft suite=accuracy device=gpu" cartft_accuracy "$EXE" test=bench_cartft suite=accuracy device=gpu
        twice E5 "PCG reconstructor suite=accuracy n=160 device=gpu" recon_accuracy "$EXE" test=bench_recon_pcg \
            suite=accuracy n=160 device=gpu
        # the two invocations' lines compared (Phase 2 item 1): the count of lines that differ, and the lines
        [[ $PLAN -eq 0 && $REPEAT -eq 2 ]] && for first in "$OUT"/E5/*_1.log; do
            second=${first%_1.log}_2.log
            [[ -f "$second" ]] || continue
            n=$(diff <(stable_lines "$first") <(stable_lines "$second") | grep -c '^[<>]')
            echo "$(basename "${first%_1.log}"): $n lines differ"
            diff <(stable_lines "$first") <(stable_lines "$second") | sed 's/^/    /'
        done > "$OUT/E5/repeat.txt"
    else
        skip E5 "the accuracy suites on the GPU" "no CUDA GPU in this session"
    fi
fi

# ---- E7: the fused forms against their graph forms ----
if want E7; then
    if [[ $GPU -eq 1 ]]; then
        for suite in polarft_calc projector eul_prob_tab_neigh cartft_calc polarft_cont_device polarft_cont_fused; do
            run_step E7 "unit_kernels suite=$suite device=gpu" "$suite.log" "$EXE" test=unit_kernels suite=$suite \
                device=gpu
        done
        # the lines that state a fused form's difference from its graph form, or its error against the oracle
        # beside the graph form's (Phase 2 item 3)
        [[ $PLAN -eq 0 ]] && grep -h -E 'fused against compiled|forms (phantom|seeded)|reused fused against graph|pairs .*dense table|'\
'cartft (euclid|cc) (fused )?(objective|gradient|matrix|scale)|polarft_cont_calc (fused|device)' \
            "$OUT"/E7/*.log 2> /dev/null > "$OUT/E7/forms.txt"
    else
        skip E7 "the fused forms against their graph forms" "no CUDA GPU in this session"
    fi
fi

# ---- E6: the kernel twins ----
if want E6; then
    if [[ $GPU -eq 1 && -n "$CASES" ]]; then
        # the polar tail on the whole grid of cells, or in the card check at one cell
        cell=()
        what_cell=""
        [[ $TIER == check ]] && { cell=(bt=250 rt=250); what_cell=" at B=250 R=250"; }
        # twin KERNEL K: invocation K of both forms of a kernel pair
        twin() {
            local f
            case "$1" in
                'K1 tail') for f in graph metal; do
                    run_step E6 "polar table suite=time tail=$f$what_cell, invocation $2" "polar_tail_${f}_$2.log" \
                        "$EXE" test=bench_polar_table suite=time cases="$CASES" device=gpu tail=$f passes=3 \
                        "${cell[@]}"; done ;;
                'K2 gather') for f in graph fused; do
                    run_step E6 "projector suite=time form=$f, invocation $2" "projector_${f}_$2.log" "$EXE" \
                        test=bench_projector suite=time form=$f passes=3; done ;;
                'K3 pair list') for f in route pairs; do
                    run_step E6 "polar table suite=neigh lists=$f, invocation $2" "neigh_${f}_$2.log" "$EXE" \
                        test=bench_polar_table suite=neigh cases="$CASES" device=gpu lists=$f passes=3; done ;;
                'K5 pose evaluation') for f in graph fused; do
                    run_step E6 "cartft suite=time form=$f, invocation $2" "cartft_${f}_$2.log" "$EXE" \
                        test=bench_cartft suite=time form=$f passes=3; done ;;
            esac
        }
        KERNELS=('K1 tail' 'K2 gather' 'K3 pair list' 'K5 pose evaluation')
        for kern in "${KERNELS[@]}"; do
            for k in $(seq 1 "$REPEAT"); do twin "$kern" "$k"; done
        done
        # with one invocation, a second of each pair whose ratio lies near acceptance 4's 1.30 (or has none)
        if [[ $REPEAT -eq 1 && $PLAN -eq 0 ]]; then
            mapfile -t near < <("$PY" -I "$ROOT/scripts/cuda_session_tables.py" near "$OUT/E6")
            for kern in "${near[@]}"; do
                [[ -n "$kern" ]] && twin "$kern" 2
            done
        elif [[ $REPEAT -eq 1 ]]; then
            echo "  E6: a second invocation of each pair whose ratio lies within 15 % of 1.30"
        fi
        if [[ $BEST_N -gt 1 ]]; then
            # each pair at one part (the guard's measured row) and at the best count, a table a form
            pnthr=${NTHR:-$(( NCORES / BEST_N > 0 ? NCORES / BEST_N : 1 ))}
            split_pair() {  # split_pair NAME UNIT KEYS...: one part, then BEST_N parts
                local name=$1 unit=$2 n
                shift 2
                for n in 1 "$BEST_N"; do
                    run_step E6 "$name at $n parts" "${name}_n$n.log" "$ROOT/scripts/run_parts.sh" "$EXE" "$n" \
                        "$pnthr" "$OUT/E6/${name}_n$n" unit="$unit" tsv="$OUT/E6/$name.tsv" "$@"
                done
            }
            for form in graph fused; do
                split_pair "projector_$form" samples test=bench_projector suite=time form=$form passes=3
                split_pair "cartft_$form" evaluations test=bench_cartft suite=time form=$form passes=3
            done
            for lists in route pairs; do
                split_pair "neigh_$lists" pairs test=bench_polar_table suite=neigh cases="$CASES" lists=$lists passes=3
            done
        fi
        if [[ $BEST_N -gt 1 && -f "$OUT/E3/time_mps_off.tsv" ]]; then
            cp "$OUT/E3/time_mps_off.tsv" "$OUT/E6/tail_parts.tsv"
            for tail in graph metal; do
                run_step E6 "polar table tail=$tail at $BEST_N parts" "tail_${tail}_parts.log" \
                    "$ROOT/scripts/run_parts.sh" "$EXE" "$BEST_N" \
                    "${NTHR:-$(( NCORES / BEST_N > 0 ? NCORES / BEST_N : 1 ))}" \
                    "$OUT/E6/tail_${tail}_n$BEST_N" test=bench_polar_table suite=time tsv="$OUT/E6/tail_parts.tsv" \
                    cases="$CASES" passes=3 tail=$tail
            done
        else
            skip E6 "the polar tail at E3's best part count" "E3 did not run here, or found no count above one"
        fi
    elif [[ $GPU -eq 1 ]]; then
        skip E6 "the kernel twins" "needs --cases"
    else
        skip E6 "the kernel twins" "no CUDA GPU in this session"
    fi
fi

# ---- E8: the workflows ----
if want E8; then
    WF="$ROOT/scripts/run_workflow.sh"
    if [[ $DRY == yes ]]; then
        run_step E8 "workflows: dry run, all at 2 x 2, small" dry_run.log "$WF" all nparts=2 nthr=2 size=small \
            out="$OUT/E8/workflows_small" exec="$EXE"
    fi
    rmode=both
    [[ $CPU_PASSES == no ]] && rmode=gpu
    for n in ${RECORD//,/ }; do
        wnthr=${NTHR:-$(( NCORES / n > 0 ? NCORES / n : 1 ))}
        run_step E8 "workflows: the record, all at $n x $wnthr, bench$([[ $rmode == gpu ]] && echo ', gpu')" \
            "record_$n.log" "$WF" all nparts=$n nthr=$wnthr one_nthr=$wnthr size=bench passes=3 mode=$rmode \
            out="$OUT/E8/workflows_$n" exec="$EXE"
    done
    if [[ $GPU -eq 1 ]]; then
        for wf in match pose; do
            for n in ${PARTS//,/ }; do
                snthr=${NTHR:-$(( NCORES / n > 0 ? NCORES / n : 1 ))}
                run_step E8 "series: $wf at $n x $snthr, gpu, bench" "series_${wf}_$n.log" "$WF" $wf nparts=$n \
                    nthr=$snthr size=bench passes=3 mode=gpu out="$OUT/E8/series_$wf" exec="$EXE"
            done
        done
    else
        skip E8 "the series of parts sharing the card" "no CUDA GPU in this session"
    fi
fi

# ---- E9: TF32, an experiment ----
if want E9; then
    if [[ $GPU -eq 1 ]]; then
        n=${RECORD%%,*}
        tnthr=${NTHR:-$(( NCORES / n > 0 ? NCORES / n : 1 ))}
        for tf in 0 1; do
            for wf in match pcg; do
                run_step E9 "$wf agreement at small, MLX_ENABLE_TF32=$tf" "agree_${wf}_tf32_$tf.log" \
                    env MLX_ENABLE_TF32=$tf "$EXE" test=bench_workflow suite=$wf mode=agree size=small nthr=$tnthr
                run_step E9 "$wf on the GPU at $n x $tnthr, bench, MLX_ENABLE_TF32=$tf" "${wf}_tf32_$tf.log" \
                    env MLX_ENABLE_TF32=$tf "$ROOT/scripts/run_workflow.sh" $wf nparts=$n nthr=$tnthr \
                    one_nthr=$tnthr size=bench passes=3 mode=gpu out="$OUT/E9/tf32_$tf" exec="$EXE"
            done
        done
    else
        skip E9 "TF32" "no CUDA GPU in this session"
    fi
fi

# ---- fetched: the library as a parent project's build takes it ----
if want fetched; then
    if run_step fetched "check_fetched.sh, deps= the checkout's .deps" check_fetched.log \
            "$ROOT/scripts/check_fetched.sh" --keep deps="$ROOT/.deps" && [[ $PLAN -eq 0 ]]; then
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

# ---- rows: the joint search's device forms ----
if want rows; then
    if [[ $GPU -eq 1 && -n "$CASES" ]]; then
        rnthr=${NTHR:-8}
        for suite in polar_shiftmap eul_prob_tab eul_prob_tab_map_path_seeds pftc_shsrch_grad_device \
            eul_prob_tab_screen_judged; do
            run_step rows "unit_kernels suite=$suite" "$suite.log" "$EXE" test=unit_kernels suite=$suite
        done
        for map in window screen; do
            mpasses=3
            [[ $map == screen ]] && mpasses=2
            for pool in 238 1466 2500; do
                run_step rows "polar table suite=maps form=rows maps=$map pool=$pool, one part of $rnthr" \
                    "sweep_${map}_$pool.log" env OMP_NUM_THREADS="$rnthr" "$EXE" test=bench_polar_table suite=maps \
                    form=rows device=gpu cases="$CASES" case=2500_1 grid="$ROWS_GRID" maps=$map pool=$pool passes=$mpasses
            done
        done
        # bracket GRID N REFINE: one invocation of match at N parts under REFINE on the grid, its log numbered in
        # the order of the brackets (a form runs twice on a grid)
        nbr=0
        bracket() {
            local scr=()
            [[ $1 == disk ]] && scr=(screen=disk)
            nbr=$((nbr + 1))
            run_step rows "match refine=$3 on the $1 at $2 x $rnthr, gpu, bench" "match_${nbr}_${1}_$3_n$2.log" \
                "$ROOT/scripts/run_workflow.sh" match nparts="$2" nthr="$rnthr" size=bench passes=3 mode=gpu \
                refine="$3" ${scr[@]+"${scr[@]}"} out="$OUT/rows/match_$1" exec="$EXE"
        }
        for grid in window disk; do
            first=map_rows
            forms=(map map)
            [[ $grid == window ]] && { first=joint_rows; forms=(map map_rows map); }
            # the count: the first of rows_parts= at which the grid's first form runs
            found=""
            for n in ${ROWS_PARTS//,/ }; do
                if bracket "$grid" "$n" "$first"; then found=$n; break; fi
            done
            if [[ -z "$found" ]]; then
                skip rows "match's brackets on the $grid" "refine=$first ran at none of rows_parts=$ROWS_PARTS"
                continue
            fi
            [[ $PLAN -eq 0 ]] && echo "$grid: $found parts of $rnthr" >> "$OUT/rows/parts_found.txt"
            for f in "${forms[@]}"; do bracket "$grid" "$found" "$f"; done
        done
    elif [[ $GPU -eq 1 ]]; then
        skip rows "the joint search's forms" "needs --cases"
    else
        skip rows "the joint search's forms" "no CUDA GPU in this session"
    fi
fi

# ---- the record ----
[[ $PLAN -eq 1 ]] && plan_end
"$PY" -I "$ROOT/scripts/cuda_session_tables.py" all "$OUT" "$ROOT/benchmarks" > "$OUT/TABLES.md" 2> "$OUT/tables.err" || \
    echo "cuda_session: the tables failed (tables.err)"
{
    echo "cuda_session: $(date '+%F %T'), $([[ $GPU -eq 1 ]] && echo 'a GPU session' || echo 'a CPU-only session')"
    echo "E1 and gate: $([[ $FAILED_E1 -eq 0 ]] && echo passed || echo FAILED)"
    echo "steps: $(awk -F'\t' 'NR > 1 {n[$3]++} END {for (s in n) printf "%s %d; ", s, n[s]}' "$STEPS")"
} | tee "$OUT/summary.txt"
pack
exit $FAILED_E1
