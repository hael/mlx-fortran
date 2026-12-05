#!/usr/bin/env bash
# scripts/cuda_session.sh -- the CUDA plan's measurements on one CUDA machine from one command, packed to carry home.
#
#   scripts/cuda_session.sh [--gate] [--out DIR] [--cases FILE] [--grid FILE] [mlx=<tree|archive>] [nthr=<n>]
#                           [parts=<list>] [steps=<list>] [release=<tree>]
#
# The experiments of doc/implementation_notes/completed/mlxf_cuda.md (decision 11), each with fixed parameters, every
# log and table under one directory (default build/cuda_session/<date>):
#   facts  the machine: nvidia-smi -q and -L, the driver, the toolkit, cuDNN, glibc, the compilers, the CPU, memory,
#          the load, the commit and its uncommitted files, the mlx-c prefix's mlxf_deps.txt
#   build  Debug and Release trees from scratch against MLXC_ROOT (warnings as errors, the tests; MLXF_REQUIRE_GPU on
#          a GPU session)
#   E1     bring-up: the fast gate in both builds, the named-only sub-suites in Release (distributed_ring aside), and
#          the CUDA sources compiled as MLX compiles them (scripts/check_cuda_sources.sh, when mlx= is given)
#   E2     transfer costs: bench_user_costs suite=costs on both devices, two invocations
#   E3     parts sharing one card: scripts/run_parts.sh at parts= parts (default 1, 2, 3, 4 and 6; nthr= threads a
#          part, default cores / parts) on the polar table (suite time) and the shift maps (suite maps), without and
#          with MPS when nvidia-cuda-mps-control starts
#   E4     the toys' graph forms at SIMPLE's sizes on the GPU and on the host's CPU device, two invocations each: the
#          polar table and maps, the projector (GPU only: its suite=time selects the GPU), the PCG reconstructor at
#          n = 160 and 256
#   E5     precision: the accuracy suites on the GPU, two invocations each, their lines compared (E5/repeat.txt)
#   E6     the kernel twins: each kept kernel's form against its graph form at one process (the polar tail, the
#          projector's gather, the pair list, the pose evaluation, the pull), and at the best part count each
#          benchmark that splits into parts
#   E7     the fused forms against their graph forms and the pull against the host route: the unit sub-suites that
#          print them, on the GPU, their lines gathered in E7/forms.txt
#   E8     the workflows: a dry run (all, 2 x 2, small), the record (all, bench, passes=3, at each record= part count
#          of nthr= threads, a one-process workflow at nthr=), and the match and pose workflows on the GPU at each
#          parts= count (the series of parts sharing the card)
#   E9     TF32 (an experiment, never a default): the match and pcg workflows' agreement at small and their GPU
#          pass at bench, with MLX_ENABLE_TF32=1 beside 0
# A GPU session needs nvidia-smi to list a GPU and MLXC_ROOT's MLX to be a CUDA build (its libmlx.so links
# libcuda.so.1). Elsewhere a step that needs the GPU prints a SKIP line and the CPU parts run. The polar table and
# its maps need --cases and --grid (SIMPLE's case and grid files). Every step records its wall time, the load and the
# card's processes before it (steps.tsv). The directory is packed as <dir>.tar.gz without the build trees and MLX's
# caches. --gate runs facts, build and E1 alone and exits 1 on any failure: the CUDA release check. Exit status: 1
# when the build or E1 failed, 2 on a usage error, else 0 (E2 to E9 are reported, not gated). MLX_ENABLE_TF32=0.
#   mlx=                  MLX's source tree or its tag's archive, for the source check (without it, skipped)
#   nthr=                 the threads a part of E3's series and E6's split (default: the cores over the parts)
#   parts=                E3's part counts, comma separated (default 1,2,3,4,6)
#   steps=                the steps after facts, comma separated, from build, E1, ..., E9 (default all); E1 needs build
#   release=              a Release tree built with the tests, used in place of build's (steps= without build)
#   record=               E8's part counts of the workflows' record, comma separated (default 3)
#   best=                 the best part count E6 splits at when E3 does not run (default E3's, else 1)
# The variables read are others': no setting of the script's own is one.
#   MLXC_ROOT             CMake's package root of mlx-c: the prefix (default .deps/install-cuda, which
#                         scripts/build_mlx_deps.sh --cuda makes; without a GPU, one whose MLX runs here)
#   CUDA_HOME             NVIDIA's: the toolkit (default /usr/local/cuda): nvcc's version, NVRTC for the source check
#   CUDA_VISIBLE_DEVICES  NVIDIA's: pins the card
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GATE=0
OUT=""
CASES=""
GRID=""
MLX_SOURCE=""
NTHR=""
PARTS="1,2,3,4,6"
ALL_STEPS="build,E1,E2,E3,E4,E5,E6,E7,E8,E9"
RECORD="3"
BEST_GIVEN=""
SEL=$ALL_STEPS
RELEASE_TREE=""
usage() { sed -n '2,5p' "$0" >&2; exit 2; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        --gate) GATE=1 ;;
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
        -h|--help) sed -n '2,34p' "$0"; exit 0 ;;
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
[[ -z "$BEST_GIVEN" || "$BEST_GIVEN" =~ ^[1-9][0-9]*$ ]] || \
    { echo "cuda_session: best= is a positive integer" >&2; exit 2; }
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
        { echo "cuda_session: steps= without build needs release=<a Release tree built with the tests>" >&2; exit 2; }
    RELEASE_TREE="$(cd "$RELEASE_TREE" && pwd)"
fi
MLXC_ROOT="${MLXC_ROOT:-$ROOT/.deps/install-cuda}"
[[ -d "$MLXC_ROOT" ]] || { echo "cuda_session: no mlx-c prefix $MLXC_ROOT (scripts/build_mlx_deps.sh --cuda makes it; MLXC_ROOT names another)" >&2; exit 2; }
MLXC_ROOT="$(cd "$MLXC_ROOT" && pwd)"
for f in "$CASES" "$GRID"; do
    [[ -z "$f" || -f "$f" ]] || { echo "cuda_session: no file $f" >&2; exit 2; }
done
[[ -z "$MLX_SOURCE" || -e "$MLX_SOURCE" ]] || { echo "cuda_session: no $MLX_SOURCE (mlx=)" >&2; exit 2; }
# the steps run in their own directories: a relative name is taken from here
case "$MLX_SOURCE" in ""|/*) ;; *) MLX_SOURCE="$PWD/$MLX_SOURCE" ;; esac
[[ -n "$CASES" ]] && CASES="$(cd "$(dirname "$CASES")" && pwd)/$(basename "$CASES")"
[[ -n "$GRID" ]] && GRID="$(cd "$(dirname "$GRID")" && pwd)/$(basename "$GRID")"
[[ -n "$OUT" ]] || OUT="$ROOT/build/cuda_session/$(date +%Y-%m-%d_%H%M%S)"
[[ -e "$OUT" ]] && { echo "cuda_session: $OUT exists" >&2; exit 2; }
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
# skip STEP WHAT REASON: the step's SKIP line and its row
skip() {
    echo "SKIP $1 ($2): $3" | tee -a "$OUT/skips.txt"
    printf '%s\t%s\tskipped\t0\t%s\t%s\n' "$1" "$2" "$(load1)" "$3" >> "$STEPS"
}
# run_step STEP WHAT LOG CMD...: CMD in $OUT/STEP/run, its output in $OUT/STEP/LOG with the load and the card's
# processes before it and the load after it; a row of steps.tsv; returns CMD's status
run_step() {
    local step=$1 what=$2 log=$3 d lb t0 t1 rc st
    shift 3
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
{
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
nvidia-smi -q > "$OUT/facts_nvidia_smi_q.txt" 2>&1 || echo "no nvidia-smi" > "$OUT/facts_nvidia_smi_q.txt"
cat "$OUT/facts.txt"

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
    cp "$RELEASE/Testing/Temporary/LastTest.log" "$OUT/E1/LastTest_release.log"
    cp "$DEBUG/Testing/Temporary/LastTest.log" "$OUT/E1/LastTest_debug.log"
    "$PY" -I - "$OUT/E1/LastTest_release.log" "$OUT/E1/LastTest_debug.log" > "$OUT/E1/counts.tsv" <<'PYEOF'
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
if [[ $GATE -eq 1 ]]; then
    pack
    [[ $FAILED_E1 -eq 0 ]] && echo "cuda_session --gate: passed" || echo "cuda_session --gate: FAILED (steps.tsv)"
    exit $FAILED_E1
fi

if [[ ! -x "$EXE" ]]; then
    skip E2-E9 "the measurements" "no Release build"
    pack
    exit 1
fi

# the best part count E6 splits at: E3's, else best=, else 1
BEST_N=${BEST_GIVEN:-1}
twice() {  # twice STEP WHAT LOG CMD...: two invocations into one run directory
    local step=$1 what=$2 log=$3 k
    shift 3
    for k in 1 2; do run_step "$step" "$what, invocation $k" "${log}_$k.log" "$@"; done
}
# ---- E2: transfer costs ----
if want E2; then
    if [[ $GPU -eq 1 ]]; then
        for k in 1 2; do run_step E2 "bench_user_costs suite=costs device=all, invocation $k" "user_costs_$k.log" \
            "$EXE" test=bench_user_costs suite=costs device=all; done
    else
        for k in 1 2; do run_step E2 "bench_user_costs suite=costs device=cpu, invocation $k" "user_costs_cpu_$k.log" \
            "$EXE" test=bench_user_costs suite=costs device=cpu; done
        skip E2 "bench_user_costs on the GPU" "no CUDA GPU in this session"
    fi
fi

# ---- E3: parts sharing one card ----
if want E3; then
    series() {  # series SUITE UNIT MPS: one table of parts= parts
        local suite=$1 unit=$2 mps=$3 n nthr keys
        keys=(cases="$CASES" passes=3)
        [[ $suite == maps ]] && keys+=(grid="$GRID" maps=screen ptiles=16)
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
        series maps maps off
        export CUDA_MPS_PIPE_DIRECTORY="$OUT/tmp/mps_pipe" CUDA_MPS_LOG_DIRECTORY="$OUT/E3/mps_log"
        mkdir -p "$CUDA_MPS_PIPE_DIRECTORY" "$CUDA_MPS_LOG_DIRECTORY"
        if command -v nvidia-cuda-mps-control > /dev/null 2>&1 && \
                nvidia-cuda-mps-control -d > "$OUT/E3/mps_start.log" 2>&1; then
            series time pairs on
            series maps maps on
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
        twice E4 "polar table suite=maps device=gpu" polar_maps_gpu "$EXE" test=bench_polar_table suite=maps \
            cases="$CASES" grid="$GRID" maps=screen device=gpu passes=3
        twice E4 "polar table suite=time device=cpu" polar_time_cpu "$EXE" test=bench_polar_table suite=time \
            cases="$CASES" device=cpu nthr="$NCORES" passes=3
        twice E4 "polar table suite=maps device=cpu" polar_maps_cpu "$EXE" test=bench_polar_table suite=maps \
            cases="$CASES" grid="$GRID" maps=screen device=cpu nthr="$NCORES" passes=3
    elif [[ $GPU -eq 1 ]]; then
        skip E4 "the polar table and its maps" "needs --cases and --grid"
    else
        skip E4 "the polar table and its maps, both devices" \
            "their memory budget is the GPU's: no CUDA GPU in this session"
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
        twice E4 "reconstructor n=$n device=cpu" "recon_${n}_cpu" env OMP_NUM_THREADS="$NCORES" "$EXE" \
            test=bench_recon_pcg suite=time n=$n device=cpu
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
        for seed in 1 2 3; do
            twice E5 "gridding reconstructor suite=accuracy seed=$seed device=gpu" "gridding_accuracy_$seed" "$EXE" \
                test=bench_reconstructor suite=accuracy seed=$seed device=gpu
        done
        twice E5 "gridding reconstructor suite=repeat device=gpu" gridding_repeat "$EXE" test=bench_reconstructor \
            suite=repeat device=gpu
        twice E5 "PCG reconstructor suite=accuracy n=160 device=gpu" recon_accuracy "$EXE" test=bench_recon_pcg \
            suite=accuracy n=160 device=gpu
        # the two invocations' lines compared (Phase 2 item 1): the count of lines that differ, and the lines
        for first in "$OUT"/E5/*_1.log; do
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

# ---- E7: the fused forms against their graph forms, and the pull against the host route ----
if want E7; then
    if [[ $GPU -eq 1 ]]; then
        for suite in polarft_calc projector eul_prob_tab_neigh cartft_calc reconstructor_n16 polarft_cont_device \
                polarft_cont_fused; do
            run_step E7 "unit_kernels suite=$suite device=gpu" "$suite.log" "$EXE" test=unit_kernels suite=$suite \
                device=gpu
        done
        # the lines that state a fused form's difference from its graph form, its error against the oracle beside
        # the graph form's, or the pull's voxels against the host route and the graph form (Phase 2 items 3 and 4)
        grep -h -E 'fused against compiled|forms (phantom|seeded)|reused fused against graph|pairs .*dense table|'\
'cartft (euclid|cc) (fused )?(objective|gradient|matrix|scale)|bits differ|polarft_cont_calc (fused|device)' \
            "$OUT"/E7/*.log "$OUT"/E5/gridding_accuracy_*_1.log 2> /dev/null > "$OUT/E7/forms.txt"
    else
        skip E7 "the fused forms against their graph forms" "no CUDA GPU in this session"
    fi
fi

# ---- E6: the kernel twins ----
if want E6; then
    if [[ $GPU -eq 1 && -n "$CASES" ]]; then
        for tail in graph metal; do
            twice E6 "polar table suite=time tail=$tail" "polar_tail_$tail" "$EXE" test=bench_polar_table suite=time \
                cases="$CASES" device=gpu tail=$tail passes=3
        done
        for form in graph fused; do
            twice E6 "projector suite=time form=$form" "projector_$form" "$EXE" test=bench_projector suite=time \
                form=$form passes=3
        done
        for lists in route pairs; do
            twice E6 "polar table suite=neigh lists=$lists" "neigh_$lists" "$EXE" test=bench_polar_table suite=neigh \
                cases="$CASES" device=gpu lists=$lists passes=3
        done
        for form in graph fused; do
            twice E6 "cartft suite=time form=$form" "cartft_$form" "$EXE" test=bench_cartft suite=time form=$form \
                passes=3
        done
        for form in graph pull; do
            twice E6 "gridding reconstructor suite=driver form=$form" "gridding_$form" "$EXE" \
                test=bench_reconstructor suite=driver device=gpu form=$form passes=3
        done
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
            for form in graph pull; do
                split_pair "gridding_$form" copies test=bench_reconstructor suite=driver device=gpu form=$form passes=3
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
    run_step E8 "workflows: dry run, all at 2 x 2, small" dry_run.log "$WF" all nparts=2 nthr=2 size=small \
        out="$OUT/E8/workflows_small" exec="$EXE"
    for n in ${RECORD//,/ }; do
        wnthr=${NTHR:-$(( NCORES / n > 0 ? NCORES / n : 1 ))}
        run_step E8 "workflows: the record, all at $n x $wnthr, bench" "record_$n.log" "$WF" all nparts=$n \
            nthr=$wnthr one_nthr=$wnthr size=bench passes=3 out="$OUT/E8/workflows_$n" exec="$EXE"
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

# ---- the record ----
{
    echo "cuda_session: $(date '+%F %T'), $([[ $GPU -eq 1 ]] && echo 'a GPU session' || echo 'a CPU-only session')"
    echo "E1: $([[ $FAILED_E1 -eq 0 ]] && echo passed || echo FAILED)"
    echo "steps: $(awk -F'\t' 'NR > 1 {n[$3]++} END {for (s in n) printf "%s %d; ", s, n[s]}' "$STEPS")"
} | tee "$OUT/summary.txt"
pack
exit $FAILED_E1
