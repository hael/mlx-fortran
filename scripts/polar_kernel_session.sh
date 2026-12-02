#!/usr/bin/env bash
# scripts/polar_kernel_session.sh -- the measurements that decide and tune the polar continuous solve's two GPU kernels
# (the shift evaluation, F2; the view's cut, F1) and their tiles on one machine, from one command, packed to carry home.
#
#   scripts/polar_kernel_session.sh [nparts=<n>] [nthr=<n>] [out=<dir>] [stages=<list>] [tiles=<list>] [passes=<n>]
#                                   [table_passes=<n>] [table_one=no|yes] [wait=<minutes>] [max_load=<load>]
#                                   [exec=<mlxf_test_exec>]
#
# Run after ./compile_clean.sh (Release, with tests), from any directory; a failed gate does not stop it (the
# executable is the build tree's, build/test/mlxf_test_exec, not the installed copy). The stages, in this order
# (stages= picks some, comma separated; default all):
#   facts    the machine, the GPU, the compilers, the commit and its uncommitted files, mlx-c's prefix
#   gate     the fast gate again (ctest, every entry's transcript kept: Testing/Temporary/LastTest.log) and the
#            continuous solve's device and fused sub-suites by name, with pftc_shsrch_grad_n64_device
#   bench    bench_polar_solve on one process of nparts x nthr threads at the tree's tiles: a pass of 1,920 solves of
#            each solve and form on the device and on the host, the stages of a round with the break-even ratios
#            and the fused forms' ceilings, the cost of an entry by the round's size, the fused forms' terms
#   verdict  the 30 % rule of the two kernels: the shift and view workflows at size=bench, mode=gpu, passes=9,
#            calls in the order graph, fused, graph, fused, at nparts x nthr and at one process of all the threads
#   table    the workflows' table: shift, joint and view at size small and bench, mode=both (CPU, GPU, CPU, GPU) in
#            the graph form, and the fused forms' GPU lines, at nparts x nthr (and at one process with table_one=yes)
#   sweep    the tiles: one scratch copy of the checkout built once (Release, the build tree's configuration), the
#            test executable rebuilt for each tile with the five tile constants set to it; at each tile the device
#            and fused sub-suites (a tile must not move a bit) and a one-process pass of each solve and form; then
#            each pair's workflow at nparts x nthr, size=bench, mode=gpu, passes=3, frozen by the rule of K9 Part C
#            (the smallest tile within 3 % of the fastest median; a pair stops once two consecutive tiles are each
#            over twice its best; a best at the smallest tile extends the sweep downwards by halves)
#   report   REPORT.md from what the stages left (always run last; stages=report rebuilds it alone)
# Every timed step first waits up to wait= minutes (default 5) for a one-minute load of at most max_load= (default 4)
# and is marked loaded when the load before it was higher, a foreign process used half a core or more before or after
# it, or (Linux) a process held a card before it. steps.tsv has a row a step. A step that finished is not run again
# when the same out= is given (resume after an interruption); delete <out>/.done/<step> to repeat one.
#   nparts, nthr  the table's setting (default: macOS 3 x 8, the M2's; Linux 6 x 8, the Blackwell hosts')
#   out           default $HOME/mlxf_evidence/polar_kernels_<host>_<date>; packed as <out>.tar.gz without the scratch
#                 trees
#   tiles         the sweep's tiles (default 4,8,16,32,64,128,256,512)
#   passes        the verdict's passes (default 9)
#   table_passes  the table's passes (default 5)
#   table_one     yes: the table at one process of all the threads too (about as long again as the table)
#   exec          default build/test/mlxf_test_exec of this checkout; its build tree is the gate's
# Hours, not minutes: run it under nohup, screen or tmux. Times never pass or fail. Exit status: 0 every step ran,
# 1 a step failed (see steps.tsv), 2 usage. MLX_ENABLE_TF32=0. The script reads no environment variable of its own.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
usage() { sed -n '2,7p' "$0" >&2; exit 2; }
refuse() { echo "polar_kernel_session: refused: $1" >&2; exit 2; }
ALL_STAGES="facts,gate,bench,verdict,table,sweep"
# the pairs of a solve and a form of its device stage (the joint solve has no fused form)
PAIRS="shift_graph shift_fused joint_graph view_graph view_fused"
# the device and fused sub-suites of unit_kernels whose digests a tile must not move
DIGEST_SUITES="polarft_cont_device polarft_cont_fused pftc_shsrch_grad_device pftc_shsrch_grad_fused"
DEFS_REL="src/test/framework/mlxf_test_defs.f90"
OS=$(uname -s)
if [ "$OS" = Darwin ]; then NPARTS=3; else NPARTS=6; fi
NTHR=8
OUT=""
STAGES=$ALL_STAGES
TILES="4,8,16,32,64,128,256,512"
PASSES=9
TABLE_PASSES=5
TABLE_ONE=no
WAIT_MIN=5
MAX_LOAD=4
EXEC="$ROOT/build/test/mlxf_test_exec"
for kv in "$@"; do
    case "$kv" in
        nparts=*) NPARTS=${kv#*=} ;;
        nthr=*) NTHR=${kv#*=} ;;
        out=?*) OUT=${kv#*=} ;;
        stages=?*) STAGES=${kv#*=} ;;
        tiles=?*) TILES=${kv#*=} ;;
        passes=*) PASSES=${kv#*=} ;;
        table_passes=*) TABLE_PASSES=${kv#*=} ;;
        table_one=*) TABLE_ONE=${kv#*=} ;;
        wait=*) WAIT_MIN=${kv#*=} ;;
        max_load=*) MAX_LOAD=${kv#*=} ;;
        exec=?*) EXEC=${kv#*=} ;;
        -h|--help) sed -n '2,42p' "$0"; exit 0 ;;
        *) echo "polar_kernel_session: unknown argument $kv" >&2; usage ;;
    esac
done
case "$NPARTS$NTHR$PASSES$TABLE_PASSES$WAIT_MIN" in *[!0-9]*|'') usage ;; esac
[ "$NPARTS" -ge 1 ] && [ "$NTHR" -ge 1 ] && [ "$PASSES" -ge 1 ] && [ "$TABLE_PASSES" -ge 1 ] || usage
case "$TABLE_ONE" in yes|no) ;; *) refuse "table_one= is yes or no" ;; esac
case "$MAX_LOAD" in ''|*[!0-9.]*) usage ;; esac
case ",$TILES," in *[!0-9,]*|*,,*) refuse "tiles= is a comma-separated list of positive integers" ;; esac
for s in $(echo "$STAGES" | tr ',' ' '); do
    case ",$ALL_STAGES,report," in *",$s,"*) ;; *) refuse "stage $s is not one of $ALL_STAGES,report" ;; esac
done
want() { case ",$STAGES," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }
case "$EXEC" in /*) ;; *) EXEC="$PWD/$EXEC" ;; esac
[ -x "$EXEC" ] || refuse "no executable $EXEC (./compile_clean.sh builds it; or name one: exec=<mlxf_test_exec>)"
# the executable's build tree: the gate's ctest and the sweep's configuration
BUILD="$(cd "$(dirname "$EXEC")/.." && pwd)"
[ -f "$BUILD/CMakeCache.txt" ] || BUILD="$ROOT/build"
[ -f "$BUILD/CMakeCache.txt" ] || refuse "no build tree with a CMakeCache.txt for $EXEC"
BUILD_TYPE=$(sed -n 's/^CMAKE_BUILD_TYPE:STRING=//p' "$BUILD/CMakeCache.txt")
[ "$BUILD_TYPE" = Release ] || refuse "the build tree $BUILD is $BUILD_TYPE; times are Release's (./compile_clean.sh)"
if command -v nproc > /dev/null 2>&1; then NCPU=$(nproc); else NCPU=$(sysctl -n hw.ncpu 2>/dev/null || echo 1); fi
TOT=$((NPARTS * NTHR))
[ "$TOT" -gt "$NCPU" ] && echo "polar_kernel_session: warning: nparts x nthr = $TOT threads on $NCPU logical cores"
HOST=$(hostname -s 2>/dev/null || hostname)
[ -n "$OUT" ] || OUT="$HOME/mlxf_evidence/polar_kernels_${HOST}_$(date +%Y-%m-%d_%H%M)"
mkdir -p "$OUT/.done" || exit 2
OUT="$(cd "$OUT" && pwd)"
. "$ROOT/scripts/mlxf_python.sh"
PY=$(mlxf_python) || exit 2
export MLX_ENABLE_TF32=0
WF="$ROOT/scripts/run_workflow.sh"
STEPS="$OUT/steps.tsv"
[ -f "$STEPS" ] || printf 'stage\tstep\tstatus\twall_s\tload_before\tload_after\tstate\tbusy_before\tbusy_after\tcard_before\n' > "$STEPS"
STATUS=0
exec > >(tee -a "$OUT/session.log") 2>&1

# ---- the machine's state around a step ----
load1() {
    if [ "$OS" = Darwin ]; then sysctl -n vm.loadavg | awk '{print $2}'; else awk '{print $1}' /proc/loadavg; fi
}
# the processes other than this session's executables that use half a core or more
busy() {
    if [ "$OS" = Darwin ]; then ps -Ao pcpu=,comm= -r; else ps -eo pcpu=,comm= --sort=-pcpu; fi 2>/dev/null \
        | awk '$1 + 0 >= 50 {n = split($2, a, "/"); c = a[n]; if (c != "mlxf_test_exec" && c != "ps") printf "%s(%s%%) ", c, $1}' \
        | cut -c1-200
}
card_apps() {
    [ "$OS" = Linux ] && command -v nvidia-smi > /dev/null 2>&1 || return 0
    nvidia-smi --query-compute-apps=gpu_uuid,pid,process_name,used_memory --format=csv,noheader 2>/dev/null | tr '\n' ';' \
        | cut -c1-300
}
wait_quiet() {
    local t0
    t0=$(date +%s)
    while awk -v l="$(load1)" -v m="$MAX_LOAD" 'BEGIN{exit !(l > m)}' && [ $(( $(date +%s) - t0 )) -lt $((WAIT_MIN * 60)) ]; do
        sleep 15
    done
}

# run_step STAGE NAME TIMED CMD...: CMD with its output in OUT/STAGE/logs/NAME.log, a row of steps.tsv; a step that
# finished (not killed by a signal) has its mark in OUT/.done and is not run again
run_step() {
    local stage=$1 name=$2 timed=$3 log mark lb la bb ba cb t0 t1 rc st state
    shift 3
    log="$OUT/$stage/logs/$name.log"
    mark="$OUT/.done/${stage}__$name"
    if [ -f "$mark" ]; then
        echo "  $stage/$name: ran before ($(cat "$mark")), kept"
        [ "$(cat "$mark")" = ok ] || STATUS=1
        return 0
    fi
    mkdir -p "$OUT/$stage/logs"
    [ "$timed" = 1 ] && wait_quiet
    lb=$(load1); bb=$(busy); cb=$(card_apps)
    echo "  $(date '+%H:%M:%S') $stage/$name (load $lb)"
    {
        echo "== $stage/$name"
        echo "command: $*"
        echo "start: $(date '+%F %T')  load: $lb"
        echo "busy before: $bb"
        echo "card before: $cb"
    } > "$log"
    t0=$(date +%s)
    "$@" >> "$log" 2>&1
    rc=$?
    t1=$(date +%s)
    la=$(load1); ba=$(busy)
    echo "exit: $rc  end: $(date '+%F %T')  load: $la  busy after: $ba" >> "$log"
    st=ok
    [ $rc -eq 0 ] || { st="failed($rc)"; STATUS=1; }
    state=quiet
    if awk -v l="$lb" -v m="$MAX_LOAD" 'BEGIN{exit !(l > m)}' || [ -n "$bb$ba$cb" ]; then state=loaded; fi
    [ "$timed" = 1 ] || state=untimed
    printf '%s\t%s\t%s\t%d\t%s\t%s\t%s\t%s\t%s\t%s\n' "$stage" "$name" "$st" $((t1 - t0)) "$lb" "$la" "$state" "$bb" "$ba" \
        "$cb" >> "$STEPS"
    [ $rc -lt 128 ] && echo "$st" > "$mark"
    echo "  $(date '+%H:%M:%S') $stage/$name: $st, $((t1 - t0)) s, $state"
    return $rc
}
stage_banner() { echo "== $(date '+%F %T') stage $1"; }

echo "polar_kernel_session: $HOST, nparts=$NPARTS nthr=$NTHR, stages $STAGES, out $OUT"
echo "polar_kernel_session: executable $EXEC"

# ---- facts ----
facts() {
    echo "date: $(date '+%F %T %Z')"
    echo "host: $HOST"
    echo "setting: nparts=$NPARTS nthr=$NTHR (one process: $TOT threads); logical cores: $NCPU"
    echo "commit: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null) ($(git -C "$ROOT" log -1 --format=%s 2>/dev/null | cut -c1-100))"
    echo "branch: $(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    echo "uncommitted files: $(git -C "$ROOT" status --short 2>/dev/null | wc -l | tr -d ' ')"
    echo "executable: $EXEC"
    echo "build tree: $BUILD ($BUILD_TYPE)"
    echo "tiles of the tree: $(grep -E 'POLAR_CONT_TILE_(GRAPH|FUSED)\(3\) =' "$ROOT/$DEFS_REL" | sed 's/.*:: //' | tr '\n' ';')"
    echo "mlx-c: $(sed -n 's/^MLXC_DIR:PATH=//p' "$BUILD/CMakeCache.txt")"
    local fc
    fc=$(sed -n 's/^CMAKE_Fortran_COMPILER:[A-Z]*=//p' "$BUILD/CMakeCache.txt")
    echo "fortran: $fc, $("${fc:-gfortran}" --version 2>/dev/null | head -n 1)"
    echo "cmake: $(cmake --version 2>/dev/null | head -n 1)"
    echo "load: $(uptime)"
    if [ "$OS" = Darwin ]; then
        echo "os: macOS $(sw_vers -productVersion 2>/dev/null) $(uname -m)"
        echo "cpu: $(sysctl -n machdep.cpu.brand_string 2>/dev/null), cores $(sysctl -n hw.perflevel0.logicalcpu 2>/dev/null) $(sysctl -n hw.perflevel0.name 2>/dev/null) + $(sysctl -n hw.perflevel1.logicalcpu 2>/dev/null) $(sysctl -n hw.perflevel1.name 2>/dev/null)"
        echo "memory: $(sysctl -n hw.memsize) B"
        echo "gpu: $(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model|Total Number of Cores|Metal Support/{printf "%s %s; ", $1, $2}' | tr -s ' ')"
        echo "homebrew: $(brew list --versions mlx mlx-c fftw gcc 2>/dev/null | tr '\n' ';')"
    else
        echo "os: $(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '"') $(uname -r) $(uname -m)"
        echo "cpu: $(lscpu 2>/dev/null | sed -n 's/^Model name: *//p' | head -n 1)"
        echo "memory: $(free -b 2>/dev/null | awk '/^Mem:/{print $2}') B"
        echo "glibc: $(getconf GNU_LIBC_VERSION 2>/dev/null)"
        echo "gpus: $(nvidia-smi -L 2>/dev/null | tr '\n' ';')"
        echo "driver: $(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null | head -n 1)"
        echo "nvcc: $(nvcc --version 2>/dev/null | grep release)"
        echo "card apps: $(card_apps)"
        type module > /dev/null 2>&1 && echo "loaded modules: $(module -t list 2>&1 | tr '\n' ' ')"
    fi
    local prefix
    prefix=$(sed -n 's/^MLXC_DIR:PATH=//p' "$BUILD/CMakeCache.txt")
    prefix=${prefix%/share/cmake/MLXC}; prefix=${prefix%/lib/cmake/MLXC}; prefix=${prefix%/lib64/cmake/MLXC}
    echo "---- mlxf_deps.txt of $prefix"
    cat "$prefix/mlxf_deps.txt" 2>/dev/null || echo "none"
    echo "---- uncommitted"
    git -C "$ROOT" status --short 2>/dev/null
}
if want facts; then
    stage_banner facts
    facts > "$OUT/facts.txt" 2>&1
    [ "$OS" = Linux ] && { nvidia-smi -q > "$OUT/facts_nvidia_smi_q.txt" 2>&1 || true; }
    sed -n '1,20p' "$OUT/facts.txt"
fi

# ---- gate ----
gate_ctest() {
    (cd "$BUILD" && ctest --output-on-failure)
    local rc=$?
    cp "$BUILD/Testing/Temporary/LastTest.log" "$OUT/gate/LastTest.log" 2>/dev/null
    return $rc
}
if want gate; then
    stage_banner gate
    run_step gate ctest 0 gate_ctest
    for s in $DIGEST_SUITES pftc_shsrch_grad_n64_device; do
        run_step gate "suite_$s" 0 "$EXEC" test=unit_kernels suite="$s"
    done
fi

# ---- bench: one process at the tree's tiles ----
if want bench; then
    stage_banner bench
    for p in $PAIRS; do
        run_step bench "time_device_$p" 1 "$EXEC" test=bench_polar_solve suite=time route=device solve="${p%_*}" \
            form="${p#*_}" nsolve=1920 nthr="$TOT"
    done
    for s in shift joint view; do
        run_step bench "time_host_$s" 1 "$EXEC" test=bench_polar_solve suite=time route=host solve="$s" nsolve=1920 \
            nthr="$TOT"
    done
    for f in graph fused; do
        run_step bench "stages_device_$f" 1 "$EXEC" test=bench_polar_solve suite=stages route=device form="$f" \
            nsolve=1920 nthr="$TOT" reps=20
    done
    for p in $PAIRS; do
        run_step bench "sweep_$p" 1 "$EXEC" test=bench_polar_solve suite=sweep device=gpu solve="${p%_*}" \
            form="${p#*_}" reps=10 seed=1
    done
    for s in shift view; do
        run_step bench "terms_$s" 1 "$EXEC" test=bench_polar_solve suite=terms device=gpu solve="$s" seed=1
    done
fi

# ---- verdict: graph over fused, four invocations a form and setting ----
SETTINGS="$NPARTS:$NTHR 1:$TOT"
if want verdict; then
    stage_banner verdict
    for wf in shift view; do
        for set in $SETTINGS; do
            np=${set%:*}; nt=${set#*:}; k=1
            for form in graph fused graph fused; do
                run_step verdict "${wf}_${np}x${nt}_${form}_$k" 1 "$WF" "$wf" mode=gpu form="$form" size=bench \
                    nparts="$np" nthr="$nt" passes="$PASSES" exec="$EXEC" out="$OUT/verdict/${wf}_${np}x${nt}_$form"
                k=$((k + 1))
            done
        done
    done
fi

# ---- table: CPU against GPU, the graph form, and the fused forms' GPU lines ----
if want table; then
    stage_banner table
    TABLE_SETTINGS="$NPARTS:$NTHR"
    [ "$TABLE_ONE" = yes ] && TABLE_SETTINGS=$SETTINGS
    for set in $TABLE_SETTINGS; do
        np=${set%:*}; nt=${set#*:}
        for size in small bench; do
            for wf in shift joint view; do
                run_step table "${np}x${nt}_${wf}_${size}_graph" 1 "$WF" "$wf" mode=both form=graph size="$size" \
                    nparts="$np" nthr="$nt" passes="$TABLE_PASSES" exec="$EXEC" out="$OUT/table/${np}x${nt}"
            done
            for wf in shift view; do
                run_step table "${np}x${nt}_${wf}_${size}_fused" 1 "$WF" "$wf" mode=gpu form=fused size="$size" \
                    nparts="$np" nthr="$nt" passes="$TABLE_PASSES" exec="$EXEC" out="$OUT/table/${np}x${nt}"
            done
        done
    done
fi

# ---- sweep: a tile for each solve and form ----
SW="$OUT/sweep"
SRC="$SW/src"
SB="$SW/build"
CELLS="$SW/cells.tsv"
# the scratch copy: the checkout's tracked and untracked files (not ignored ones, not .git, not this session's out)
sweep_copy() {
    rm -rf "$SRC"
    mkdir -p "$SRC"
    "$PY" -I - "$ROOT" "$SRC" "$OUT" <<'PYEOF'
import os
import shutil
import subprocess
import sys
root, dst, out = sys.argv[1:4]
names = subprocess.check_output(['git', '-C', root, 'ls-files', '-z', '--cached', '--others', '--exclude-standard'])
skip = os.path.relpath(out, root)
n = 0
for rel in names.decode('utf-8', 'replace').split('\0'):
    src = os.path.join(root, rel)
    if not rel or rel == skip or rel.startswith(skip + os.sep) or not os.path.isfile(src):
        continue
    os.makedirs(os.path.dirname(os.path.join(dst, rel)), exist_ok=True)
    shutil.copy2(src, os.path.join(dst, rel))
    n += 1
print('copied %d files of %s' % (n, root))
PYEOF
}
# the scratch tree's configuration: the build tree's compilers, mlx-c and options, Release with tests
sweep_configure() {
    local opts=() line name type value
    while IFS= read -r line; do
        name=${line%%:*}; type=${line#*:}; type=${type%%=*}; value=${line#*=}
        case "$type" in INTERNAL|STATIC|UNINITIALIZED) continue ;; esac
        case "$name" in
            MLXF_*|MLXC_DIR|CMAKE_Fortran_COMPILER|CMAKE_C_COMPILER|CMAKE_CXX_COMPILER) opts+=("-D$name:$type=$value") ;;
        esac
    done < <(grep -E '^[A-Za-z_][A-Za-z0-9_]*:[A-Z]+=' "$BUILD/CMakeCache.txt")
    local prefix
    prefix=$(sed -n 's/^MLXC_DIR:PATH=//p' "$BUILD/CMakeCache.txt")
    prefix=${prefix%/share/cmake/MLXC}; prefix=${prefix%/lib/cmake/MLXC}; prefix=${prefix%/lib64/cmake/MLXC}
    [ -n "$prefix" ] && opts+=("-DMLXC_ROOT=$prefix")
    echo "options: ${opts[*]}"
    cmake -S "$SRC" -B "$SB" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTS=ON "${opts[@]}" -DFORTLS=OFF -DMLXF_WERROR=OFF
}
sweep_build_tile() { # tile: the five constants set to it, the test executable rebuilt and kept as mlxf_test_exec_t<tile>
    local t=$1 f="$SRC/$DEFS_REL"
    sed -E -e "s/(POLAR_CONT_TILE_GRAPH\(3\) = )\[[0-9, ]*\]/\1[$t, $t, $t]/" \
        -e "s/(POLAR_CONT_TILE_FUSED\(3\) = )\[[0-9, ]*\]/\1[$t, $t, $t]/" "$f" > "$f.new" && mv "$f.new" "$f"
    grep -E 'POLAR_CONT_TILE_(GRAPH|FUSED)\(3\) =' "$f"
    [ "$(grep -cE "POLAR_CONT_TILE_(GRAPH|FUSED)\(3\) = \[$t, $t, $t\]" "$f")" = 2 ] || { echo "the constants were not set"; return 1; }
    cmake --build "$SB" --target mlxf_test_exec -j "$NCPU" && cp "$SB/test/mlxf_test_exec" "$SB/test/mlxf_test_exec_t$t"
}
# the median of a pair at a tile, from its cell's summary ("" when not measured)
cell_median() { awk -F'\t' -v p="$1" -v t="$2" '$1 == p && $2 == t {print $3}' "$CELLS" 2>/dev/null | tail -n 1; }
# a pair runs at a tile unless the two measured tiles next to it on the side already swept (the two largest when
# the sweep goes up, the two smallest when it goes down) were each over twice its best so far
rule_allows() { # pair tile
    awk -F'\t' -v p="$1" -v t="$2" 'NR > 1 && $1 == p && $3 != "" && $3 != "nan" {
            n++; tl[n] = $2 + 0; m[n] = $3 + 0; if (best == "" || $3 + 0 < best) best = $3 + 0 }
        END {
            if (n < 2) exit 0
            for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (tl[j] < tl[i]) {
                x = tl[i]; tl[i] = tl[j]; tl[j] = x; x = m[i]; m[i] = m[j]; m[j] = x }
            blocked = 0
            if (t > tl[n]) blocked = (m[n] > 2 * best && m[n - 1] > 2 * best)
            if (t < tl[1]) blocked = (m[1] > 2 * best && m[2] > 2 * best)
            exit blocked }' "$CELLS"
}
sweep_tile() { # tile [pairs]: build, digests, one-process passes, then each pair's workflow cell by the rule
    local t=$1 pairs=${2:-$PAIRS} exe="$SB/test/mlxf_test_exec_t$1" p o med spread seeded
    [ -x "$exe" ] || rm -f "$OUT/.done/sweep__build_t$t"
    run_step sweep "build_t$t" 0 sweep_build_tile "$t" || return 1
    for s in $DIGEST_SUITES; do run_step sweep "digest_t${t}_$s" 0 "$exe" test=unit_kernels suite="$s"; done
    for p in $pairs; do
        run_step sweep "onepass_t${t}_$p" 1 "$exe" test=bench_polar_solve suite=time route=device solve="${p%_*}" \
            form="${p#*_}" nsolve=1920 nthr="$TOT"
    done
    for p in $pairs; do
        [ -n "$(cell_median "$p" "$t")" ] && continue
        if ! rule_allows "$p" "$t"; then
            printf '%s\t%s\tnan\t\tnot run, by the rule\n' "$p" "$t" >> "$CELLS"
            echo "  sweep: $p at $t not run, by the rule"
            continue
        fi
        o="$SW/cells/${p}_t$t"
        # the pair's seed (one untimed part, which the memory guard predicts the split from) is taken from its first
        # cell that has one, so that a cell launches only its two timed invocations
        seeded=$(ls "$SW"/cells/"${p}"_t*/series/*_gpu.tsv 2>/dev/null | head -n 1)
        if [ -n "$seeded" ] && [ ! -e "$o/series/$(basename "$seeded")" ]; then
            mkdir -p "$o/series" && cp "$seeded" "$o/series/"
        fi
        run_step sweep "cell_${p}_t$t" 1 "$WF" "${p%_*}" mode=gpu form="${p#*_}" size=bench nparts="$NPARTS" \
            nthr="$NTHR" passes=3 exec="$exe" out="$o"
        med=$(awk -F'\t' '$5 == "headline" {print $7}' "$o/BENCH/WORKFLOW_SUMMARY.tsv" 2>/dev/null | head -n 1)
        spread=$(awk -F'\t' '$5 == "headline" {print $12}' "$o/BENCH/WORKFLOW_SUMMARY.tsv" 2>/dev/null | head -n 1)
        printf '%s\t%s\t%s\t%s\t%s\n' "$p" "$t" "${med:-nan}" "$spread" \
            "$(awk -F'\t' -v s="cell_${p}_t$t" '$2 == s {st = $7} END {print st}' "$STEPS")" >> "$CELLS"
        echo "  sweep: $p at $t: ${med:-nan} s a pass"
    done
}
if want sweep; then
    stage_banner sweep
    mkdir -p "$SW"
    [ -f "$CELLS" ] || printf 'pair\ttile\tmedian_s\tspread\tstate\n' > "$CELLS"
    if [ ! -f "$SB/CMakeCache.txt" ]; then rm -f "$OUT/.done/sweep__copy" "$OUT/.done/sweep__configure"; fi
    run_step sweep copy 0 sweep_copy && run_step sweep configure 0 sweep_configure
    if [ -f "$SB/CMakeCache.txt" ]; then
        for t in $(echo "$TILES" | tr ',' '\n' | sort -n -u); do sweep_tile "$t"; done
        # a pair whose best is at the smallest tile of the sweep: halves below it, by the same rule
        for p in $PAIRS; do
            t=$(awk -F'\t' -v p="$p" '$1 == p && $3 != "nan" && $3 != "" {if (b == "" || $3 + 0 < b) {b = $3 + 0; t = $2}} END {print t}' "$CELLS")
            lo=$(awk -F'\t' -v p="$p" '$1 == p {if (lo == "" || $2 + 0 < lo) lo = $2 + 0} END {print lo}' "$CELLS")
            while [ -n "$t" ] && [ "$t" = "$lo" ] && [ "$t" -gt 1 ]; do
                t=$((t / 2)); lo=$t
                sweep_tile "$t" "$p"
                t=$(awk -F'\t' -v p="$p" '$1 == p && $3 != "nan" && $3 != "" {if (b == "" || $3 + 0 < b) {b = $3 + 0; t = $2}} END {print t}' "$CELLS")
            done
        done
    fi
fi

# ---- report ----
stage_banner report
"$PY" -I - "$OUT" "$ROOT" "$NPARTS" "$NTHR" "$DEFS_REL" > "$OUT/REPORT.md" <<'PYEOF'
import glob
import os
import re
import sys

out, root, nparts, nthr, defs = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
tot = nparts * nthr
PAIRS = ['shift_graph', 'shift_fused', 'joint_graph', 'view_graph', 'view_fused']
KEEP = 1.30
WITHIN = 0.03


def lines(path):
    try:
        with open(path, encoding='utf-8', errors='replace') as h:
            return h.read().splitlines()
    except OSError:
        return []


def num(s):
    try:
        return float(s)
    except (TypeError, ValueError):
        return None


def fmt(v, f='%.3f'):
    return '-' if v is None else f % v


def headlines(d):
    """(workflow, size) -> the headline row of a run_workflow out directory's summary"""
    rows = {}
    for ln in lines(os.path.join(d, 'BENCH', 'WORKFLOW_SUMMARY.tsv'))[1:]:
        f = ln.split('\t')
        if len(f) >= 12 and f[4] == 'headline':
            rows[(f[0], f[1])] = {'cpu': num(f[5]), 'gpu': num(f[6]), 'ratio': num(f[7]), 'ncpu': f[8],
                                  'ngpu': f[9], 'scpu': num(f[10]), 'sgpu': num(f[11])}
    return rows


md = ['# Polar continuous solve: kernels and tiles on %s' % next(
    (l.split(': ', 1)[1] for l in lines(os.path.join(out, 'facts.txt')) if l.startswith('host: ')), '?'), '']
md += ['Setting %d x %d (one process: %d threads). Seconds a pass; times never pass or fail. A row marked loaded had '
       'a load above the limit, a busy foreign process or a card process around it (steps.tsv).' % (nparts, nthr, tot), '']
facts = lines(os.path.join(out, 'facts.txt'))
if facts:
    head = facts[:next((i for i, l in enumerate(facts) if l.startswith('---- uncommitted')), len(facts))]
    md += ['## Facts', '', '```'] + head + ['```', '']

# gate
md += ['## Gate', '']
ct = lines(os.path.join(out, 'gate', 'logs', 'ctest.log'))
summ = [l for l in ct if 'tests passed' in l or 'tests failed' in l]
md += ['- ctest: %s' % (summ[-1].strip() if summ else 'not run')]
failed_entries = [l.strip() for l in ct if re.match(r'\s+\d+ - \S+ \(', l)]
for l in failed_entries:
    md.append('  - failed: %s' % l)
entry, fails = None, []
for l in lines(os.path.join(out, 'gate', 'LastTest.log')):
    m = re.match(r'\d+/\d+ Testing: (\S+)', l)
    if m:
        entry = m.group(1)
    elif l.startswith('FAIL') or l.startswith('EXPECTED ON CUDA'):
        fails.append('%s: %s' % (entry, l.strip()))
if fails:
    md += ['', 'Failure lines of the transcript (gate/LastTest.log):', '', '```'] + fails[:80] + ['```']
md.append('')
for log in sorted(glob.glob(os.path.join(out, 'gate', 'logs', 'suite_*.log'))):
    ls = lines(log)
    res = [l.strip() for l in ls if l.startswith('RESULT:') or l.startswith('Assertions:')]
    fl = [l.strip() for l in ls if l.startswith('FAIL')]
    md.append('- %s: %s%s' % (os.path.basename(log)[6:-4], '; '.join(res) or 'no result line (see the log)',
                              '' if not fl else ' (' + str(len(fl)) + ' FAIL lines)'))
    for l in fl[:20]:
        md.append('  - %s' % l)
md.append('')

# steps
steps = [l.split('\t') for l in lines(os.path.join(out, 'steps.tsv'))[1:]]
state = {s[1]: s[6] for s in steps if len(s) > 6}
status = {s[1]: s[2] for s in steps if len(s) > 2}

# verdict
vrows = []
for wf, name in (('shift', 'F2, the shift evaluation'), ('view', 'F1, the cut')):
    for setting in ('%dx%d' % (nparts, nthr), '1x%d' % tot):
        g = headlines(os.path.join(out, 'verdict', '%s_%s_graph' % (wf, setting))).get((wf, 'bench form=graph'))
        f = headlines(os.path.join(out, 'verdict', '%s_%s_fused' % (wf, setting))).get((wf, 'bench form=fused'))
        if not g and not f:
            continue
        r = g['gpu'] / f['gpu'] if g and f and g['gpu'] and f['gpu'] else None
        loaded = [k for k, v in state.items() if k.startswith('%s_%s_' % (wf, setting)) and v == 'loaded']
        vrows.append('| %s | %s | %s (%s, %s) | %s (%s, %s) | %s | %s | %s |' % (
            name, setting, fmt(g and g['gpu']), g and g['ngpu'], fmt(g and g['sgpu'], '%.3f'),
            fmt(f and f['gpu']), f and f['ngpu'], fmt(f and f['sgpu'], '%.3f'), fmt(r, '%.2f'),
            '-' if r is None else ('keeps' if r >= KEEP else 'below 1.30'), ', '.join(loaded) or 'quiet'))
if vrows:
    md += ['## Verdict of the two kernels (graph over fused, GPU pass at size=bench)', '',
           'A kernel is kept at %.2f or more in both settings (K9\'s decision 7).' % KEEP, '',
           '| Kernel | Setting | Graph s (invocations, spread) | Fused s (invocations, spread) | Ratio | Rule | Loaded |',
           '| --- | --- | --- | --- | --- | --- | --- |'] + vrows + ['']

# table
for setting in ('%dx%d' % (nparts, nthr), '1x%d' % tot):
    h = headlines(os.path.join(out, 'table', setting))
    if not h:
        continue
    md += ['## Table at %s' % setting, '', '| Workflow | Size | CPU s | GPU s | CPU over GPU | GPU spread |',
           '| --- | --- | --- | --- | --- | --- |']
    for (wf, size) in sorted(h, key=lambda k: (['shift', 'joint', 'view'].index(k[0]) if k[0] in
                                               ('shift', 'joint', 'view') else 9, k[1])):
        r = h[(wf, size)]
        md.append('| %s | %s | %s | %s | %s | %s |' % (wf, size, fmt(r['cpu']), fmt(r['gpu']), fmt(r['ratio'], '%.2f'),
                                                     fmt(r['sgpu'])))
    md.append('')

# bench
blogs = sorted(glob.glob(os.path.join(out, 'bench', 'logs', '*.log')))
if blogs:
    md += ['## Bench, one process of %d threads, the tree\'s tiles' % tot, '', '```']
    for log in blogs:
        ls = [l.strip() for l in lines(log) if l.startswith('polar_solve ') and not l.startswith('polar_solve stages sink')]
        md.append('# %s (%s, %s)' % (os.path.basename(log)[:-4], status.get(os.path.basename(log)[:-4], '?'),
                                    state.get(os.path.basename(log)[:-4], '?')))
        md += ls[:40] if ls else ['(no polar_solve line: see the log)']
    md += ['```', '']

# sweep
cells = [l.split('\t') for l in lines(os.path.join(out, 'sweep', 'cells.tsv'))[1:]]
if cells:
    tiles = sorted(set(int(c[1]) for c in cells))
    cur = {}
    for l in lines(os.path.join(root, defs)):
        m = re.search(r'POLAR_CONT_TILE_(GRAPH|FUSED)\(3\) = \[([0-9, ]+)\]', l)
        if m:
            cur[m.group(1).lower()] = [int(x) for x in m.group(2).split(',')]
    solves = {'shift': 0, 'joint': 1, 'view': 2}
    md += ['## Tile sweep (workflow GPU pass at %dx%d, size=bench, passes=3, median of two invocations)' % (nparts, nthr),
           '', '| Pair | ' + ' | '.join(str(t) for t in tiles) + ' | Frozen by the rule | The tree\'s |',
           '| --- | ' + ' | '.join('---' for _ in tiles) + ' | --- | --- |']
    for p in PAIRS:
        row, meas = [], {}
        for t in tiles:
            c = [x for x in cells if x[0] == p and int(x[1]) == t]
            if not c:
                row.append('')
                continue
            v = num(c[-1][2])
            if v is None or v != v:
                row.append('not run' if 'rule' in c[-1][4] else 'failed')
            else:
                meas[t] = v
                row.append(fmt(v) + ('*' if c[-1][4] == 'loaded' else ''))
        frozen = '-'
        if meas:
            best = min(meas.values())
            frozen = str(min(t for t, v in meas.items() if v <= best * (1 + WITHIN)))
        s, form = p.split('_')
        tree = cur.get(form, [None] * 3)[solves[s]]
        md.append('| %s | %s | %s | %s |' % (p, ' | '.join(row), frozen, tree))
    md += ['', '\\* loaded. Frozen: the smallest tile within 3 % of the fastest median.', '']
    # digests at each tile
    md += ['Device and fused sub-suites at each tile (a tile must not move a bit: the same result and the same '
           'failure lines at every tile):', '']
    seen = {}
    for t in tiles:
        parts = []
        for log in sorted(glob.glob(os.path.join(out, 'sweep', 'logs', 'digest_t%d_*.log' % t))):
            ls = lines(log)
            res = next((l.split(':', 1)[1].strip() for l in ls if l.startswith('Assertions:')), 'no result')
            fl = tuple(sorted(l.strip() for l in ls if l.startswith('FAIL')))
            suite = os.path.basename(log)[len('digest_t%d_' % t):-4]
            seen.setdefault(suite, set()).add(fl)
            parts.append('%s %s' % (suite, res))
        if parts:
            md.append('- %d: %s' % (t, '; '.join(parts)))
    moved = [s for s, v in seen.items() if len(v) > 1]
    md += ['', 'Failure lines the same at every tile: %s' % ('yes' if not moved else 'NO: ' + ', '.join(moved)), '']
    # one process
    md += ['One process of %d threads, a pass of 1,920 solves (bench_polar_solve suite=time route=device), seconds:'
           % tot, '', '| Pair | ' + ' | '.join(str(t) for t in tiles) + ' |', '| --- | ' + ' | '.join(
               '---' for _ in tiles) + ' |']
    for p in PAIRS:
        row = []
        for t in tiles:
            ls = lines(os.path.join(out, 'sweep', 'logs', 'onepass_t%d_%s.log' % (t, p)))
            m = next((re.search(r'seconds=\s*([0-9.]+)', l) for l in ls if l.startswith('polar_solve time solve=')), None)
            row.append(m.group(1) if m else '')
        md.append('| %s | %s |' % (p, ' | '.join(row)))
    md.append('')

bad = [s for s in steps if len(s) > 2 and s[2] != 'ok']
md += ['## Steps', '', '%d steps; %d not ok; %d loaded.' % (len(steps), len(bad), sum(1 for s in steps if len(s) > 6
                                                                                   and s[6] == 'loaded')), '']
for s in bad:
    md.append('- %s/%s: %s' % (s[0], s[1], s[2]))
print('\n'.join(md))
PYEOF
echo "polar_kernel_session: report $OUT/REPORT.md"

# ---- pack ----
PARENT=$(dirname "$OUT"); BASE=$(basename "$OUT")
(cd "$PARENT" && find "$BASE" -type f -size -50M ! -path "$BASE/sweep/src/*" ! -path "$BASE/sweep/build/*" -print \
    | tar -czf "$BASE.tar.gz" -T -) && echo "polar_kernel_session: packed $OUT.tar.gz"
exit $STATUS
