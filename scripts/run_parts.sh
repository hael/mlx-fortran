#!/bin/bash
# scripts/run_parts.sh -- one split of a benchmark among simultaneous part processes, measured.
#
#   scripts/run_parts.sh EXEC NPARTS NTHR OUTDIR [test=BENCH] [suite=SUITE] [unit=UNIT] [tsv=FILE]
#                        [mem_share=0.8] [key=value ...]
#
# Starts NPARTS processes of `EXEC test=BENCH suite=SUITE nparts=NPARTS part=<p> nthr=NTHR` (plus the benchmark's
# keys given: for the dense table cases=, case=, bt=, rt=, passes=, ...), each in OUTDIR/part_<p> with
# OMP_NUM_THREADS=NTHR and, unless it is set, MLX_ENABLE_TF32=0 (MLX's variable). The launcher's own settings are
# the five named arguments, in any order among the keys: test= the benchmark (default bench_polar_table), suite=
# its suite (default time), unit= the rate's unit in the table's column names (default pairs), tsv= the series
# table (default OUTDIR/../run_parts.tsv) and mem_share= the guard's share (below); every other key goes to the
# benchmark as it is. No environment variable of the launcher's own is read. The benchmark writes its
# rows to BENCH.tsv with the rate in column 20, the work in 21, the MLX peak and cache in 26 and 27 and the median
# pass in 30. Every process makes its data and writes its ready file; when all are ready the
# go file is created and they work together. One row of the series table records the split:
#   the seconds from go to the last exit, the processes' rates (units per second over the best pass) and their sum,
#   the largest and the summed peak footprint, maximum resident size, MLX peak and MLX cache, the machine's
#   lowest free and available memory (sampled once a second from go), the load before and after, the status,
#   the keys, the sum of the processes' median rates (each its units over its median pass), and on a CUDA host
#   the card's: its total, what it held before the start, its peak during the run, the parts' share of that peak
#   (the peak less what it held before) and the predicted share.
# OUTDIR/summary.txt adds the spread of the processes' exits (the last less the first).
# OUTDIR/summary.txt has the same per process, with each digest line.
#
# Before anything starts:
#   the guard   a split above one process is not run when its summed footprint, predicted from the series
#               table's earlier rows, is above mem_share (default 0.8) of the machine's memory:
#               from one measured split, NPARTS times its largest process; from two or more, NPARTS times
#               the line through the two finest splits' largest processes against the share 1/n. With no
#               earlier row it is not run either. Status not_run, exit 3. On a CUDA host (nvidia-smi answers for the
#               first device CUDA_VISIBLE_DEVICES names, else device 0; never on macOS, where host memory is the
#               GPU's) the card is guarded too: the parts' share of its memory, predicted the same way from the
#               earlier splits' shares (each split's share over its processes), above mem_share of the
#               card's free memory now (nvidia-smi's total less used) is not run. An earlier split that held
#               nothing on the card (a CPU pass) is a measurement of 0 and predicts none.
# Machine load is recorded, never gated. The user controls other work on the machine; an unrelated process
# does not delay a launch or invalidate its measurements.
# Exit status: 0 measured, 1 a process failed, 2 usage, 3 not run by the guard.
# Processes that are not this script's are never touched. macOS and Linux.
set -u
usage() { sed -n '2,6p' "$0" >&2; exit 2; }
. "$(dirname "$0")/mlxf_former_settings.sh"
mlxf_former_settings run_parts RUN_PARTS_BENCH 'the argument test=<benchmark>' \
    RUN_PARTS_SUITE 'the argument suite=<suite>' RUN_PARTS_UNIT 'the argument unit=<unit>' \
    RUN_PARTS_TSV 'the argument tsv=<file>' RUN_PARTS_MEM_SHARE 'the argument mem_share=<share>' || exit 2
[ $# -ge 4 ] || usage
EXEC=$1; NPARTS=$2; NTHR=$3; OUTDIR=$4; shift 4
BENCH=bench_polar_table; SUITE=time; UNIT=pairs; TSV=""; SHARE=0.8
case "$NPARTS$NTHR" in *[!0-9]*|'') usage ;; esac
[ "$NPARTS" -ge 1 ] && [ "$NTHR" -ge 1 ] || usage
[ -x "$EXEC" ] || { echo "run_parts: no executable $EXEC" >&2; exit 2; }
case "$EXEC" in /*) ;; *) EXEC="$PWD/$EXEC" ;; esac
KEYS=()
for kv in "$@"; do
    case "$kv" in
        nparts=*|part=*|nthr=*|go=*) echo "run_parts: $kv is set by the launcher" >&2; exit 2 ;;
        test=?*) BENCH=${kv#*=} ;;
        suite=?*) SUITE=${kv#*=} ;;
        unit=?*) UNIT=${kv#*=} ;;
        tsv=?*) TSV=${kv#*=} ;;
        mem_share=?*) SHARE=${kv#*=} ;;
        test=|suite=|unit=|tsv=|mem_share=) echo "run_parts: $kv names nothing" >&2; exit 2 ;;
        cases=/*) KEYS+=("$kv") ;;
        cases=*) KEYS+=("cases=$PWD/${kv#cases=}") ;;
        *=*) KEYS+=("$kv") ;;
        *) usage ;;
    esac
done
case "$SHARE" in *[!0-9.]*|.|*.*.*) echo "run_parts: mem_share=$SHARE is not a share (0.8)" >&2; exit 2 ;; esac
[ -e "$OUTDIR" ] && { echo "run_parts: $OUTDIR exists" >&2; exit 2; }
mkdir -p "$OUTDIR" || exit 2
OUTDIR="$(cd "$OUTDIR" && pwd)"
# the series table: beside OUTDIR unless named; a relative name is taken from where the launcher was started
case "$TSV" in "") TSV="$(dirname "$OUTDIR")/run_parts.tsv" ;; /*) ;; *) TSV="$PWD/$TSV" ;; esac
OS=$(uname -s)
TAB=$(printf '\t')
# the CUDA device to read, or none: the first device CUDA_VISIBLE_DEVICES names (index, UUID or PCI id), else 0.
# nvidia-smi numbers the cards by PCI bus, CUDA by default fastest first: the parts are started with CUDA's order set
# to the bus's, so that an index names the same card for both (a UUID or PCI id names one card either way)
CUDA_GPU=""
if [ "$OS" != Darwin ] && command -v nvidia-smi > /dev/null 2>&1; then
    export CUDA_DEVICE_ORDER=PCI_BUS_ID
    if [ "${CUDA_VISIBLE_DEVICES+set}" != set ] || [ -n "$CUDA_VISIBLE_DEVICES" ]; then
        CUDA_GPU="${CUDA_VISIBLE_DEVICES:-0}"
        CUDA_GPU="${CUDA_GPU%%,*}"
        nvidia-smi -i "$CUDA_GPU" --query-gpu=memory.total --format=csv,noheader,nounits > /dev/null 2>&1 || CUDA_GPU=""
    fi
fi

now() { python3 -c 'import time; print("%.3f" % time.time())'; }
load1() {
    if [ "$OS" = Darwin ]; then sysctl -n vm.loadavg | awk '{print $2}'; else awk '{print $1}' /proc/loadavg; fi
}
mem_total() {
    if [ "$OS" = Darwin ]; then sysctl -n hw.memsize; else awk '/^MemTotal:/{printf "%.0f\n", $2 * 1024}' /proc/meminfo; fi
}
# "free available" in bytes: free is what nothing uses; available adds what the system gives back on demand
mem_free() {
    if [ "$OS" = Darwin ]; then
        vm_stat | awk '/page size of/{ps = $8}
            /^Pages free:/{f = $3} /^Pages speculative:/{s = $3} /^Pages inactive:/{i = $3} /^Pages purgeable:/{p = $3}
            END{printf "%.0f %.0f\n", (f + s) * ps, (f + s + i + p) * ps}'
    else
        awk '/^MemFree:/{f = $2} /^MemAvailable:/{a = $2} END{printf "%.0f %.0f\n", f * 1024, a * 1024}' /proc/meminfo
    fi
}
# "used total" of the CUDA device in bytes (nvidia-smi reports MiB)
dev_mem() {
    nvidia-smi -i "$CUDA_GPU" --query-gpu=memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null \
        | awk -F', *' 'NR == 1 {printf "%.0f %.0f\n", $1 * 1048576, $2 * 1048576}'
}
header() {
    [ -s "$TSV" ] && return
    printf 'date\tdir\tnparts\tnthr\tstatus\tgo_to_last_exit_s\tsum_%s_per_s\tmin_%s_per_s\tmax_%s_per_s\tmax_footprint_B\tsum_footprint_B\tmax_rss_B\tsum_rss_B\tmax_mlx_peak_B\tsum_mlx_peak_B\tsum_mlx_cache_B\tmin_free_B\tmin_available_B\tmem_total_B\tpredicted_sum_footprint_B\tload_before\tload_after\tkeys\tsum_median_%s_per_s' "$UNIT" "$UNIT" "$UNIT" "$UNIT" > "$TSV"
    [ -n "$CUDA_GPU" ] && printf '\tdevice_total_B\tdevice_used_before_B\tdevice_peak_used_B\tdevice_parts_peak_B\tpredicted_device_parts_B' >> "$TSV"
    printf '\n' >> "$TSV"
}
# the card's columns of a row on a CUDA host (nothing elsewhere): total, used before, peak used, the parts' share, the
# predicted share
dev_cols() {
    [ -n "$CUDA_GPU" ] && printf '\t%s\t%s\t%s\t%s\t%s' "$DEV_TOTAL" "$DEV_USED0" "$1" "$2" "$PRED_DEV"
}
row() {
    header
    printf '%s\t%s\t%s\t%s\t%s\n' "$(date '+%F %T')" "$OUTDIR" "$NPARTS" "$NTHR" "$1" >> "$TSV"
}

# a row without measurements: status, predicted footprint, load before
row_unmeasured() {
    if [ -n "$CUDA_GPU" ]; then
        row "$1$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TOTAL$TAB$2$TAB$3$TAB$TAB${KEYS[*]}$TAB$(dev_cols "" "")"
    else
        row "$1$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TAB$TOTAL$TAB$2$TAB$3$TAB$TAB${KEYS[*]}"
    fi
}

# ---- the guard ----
TOTAL=$(mem_total)
PRED=-1
PRED_DEV=""
DEV_TOTAL=""
DEV_USED0=""
if [ -n "$CUDA_GPU" ]; then
    set -- $(dev_mem)
    DEV_USED0=${1:-0}; DEV_TOTAL=${2:-0}
fi
if [ "$NPARTS" -gt 1 ]; then
    [ -s "$TSV" ] && PRED=$(awk -F'\t' -v N="$NPARTS" '
        NR > 1 && $5 == "ok" && $3 + 0 < N && $10 + 0 > 0 { if ($10 + 0 > fp[$3 + 0]) fp[$3 + 0] = $10 + 0 }
        END {
            a = 0; b = 0
            for (n in fp) { n += 0; if (n > b) { a = b; b = n } else if (n > a) a = n }
            if (b == 0) { print -1; exit }
            f = fp[b]
            if (a > 0) f = fp[a] + (fp[b] - fp[a]) * (1 / N - 1 / a) / (1 / b - 1 / a)
            printf "%.0f\n", N * f
        }' "$TSV")
    if [ "$PRED" = -1 ]; then
        echo "run_parts: no measured split in $TSV to predict $NPARTS processes from: not run" >&2
        row_unmeasured not_run -1 ""
        exit 3
    fi
    if [ -n "$CUDA_GPU" ]; then
        # the card: the earlier splits' shares of its memory (column 28) over their processes, the same prediction;
        # a share of 0 is a measurement (a pass that makes no array on the card predicts none)
        PRED_DEV=$(awk -F'\t' -v N="$NPARTS" '
            NR > 1 && $5 == "ok" && $3 + 0 < N && $28 != "" {
                f = $28 / $3; if (!(($3 + 0) in fp) || f > fp[$3 + 0]) fp[$3 + 0] = f }
            END {
                a = 0; b = 0
                for (n in fp) { n += 0; if (n > b) { a = b; b = n } else if (n > a) a = n }
                if (b == 0) { print -1; exit }
                f = fp[b]
                if (a > 0) f = fp[a] + (fp[b] - fp[a]) * (1 / N - 1 / a) / (1 / b - 1 / a)
                if (f < 0) f = 0
                printf "%.0f\n", N * f
            }' "$TSV")
        if [ "$PRED_DEV" = -1 ]; then
            echo "run_parts: no measured split on the card in $TSV to predict $NPARTS processes from: not run" >&2
            row_unmeasured not_run "$PRED" ""
            exit 3
        fi
    fi
    if awk -v p="$PRED" -v t="$TOTAL" -v s="$SHARE" 'BEGIN{exit !(p > s * t)}'; then
        echo "run_parts: $NPARTS processes are predicted to hold $PRED B, above $SHARE of $TOTAL B: not run" >&2
        row_unmeasured not_run "$PRED" ""
        exit 3
    fi
    if [ -n "$CUDA_GPU" ] && awk -v p="$PRED_DEV" -v t="$DEV_TOTAL" -v u="$DEV_USED0" -v s="$SHARE" \
            'BEGIN{exit !(p > s * (t - u))}'; then
        echo "run_parts: $NPARTS processes are predicted to add $PRED_DEV B on the card, above $SHARE of its" \
            "$((DEV_TOTAL - DEV_USED0)) free B: not run" >&2
        row_unmeasured not_run "$PRED" ""
        exit 3
    fi
fi

# ---- machine state, recorded without delaying the launch ----
LOAD_BEFORE=$(load1)
UP_BEFORE=$(uptime)
if [ -n "$CUDA_GPU" ]; then
    set -- $(dev_mem)
    DEV_USED0=${1:-0}; DEV_TOTAL=${2:-0}
    DEV_PEAK=$DEV_USED0
    DEV_APPS=$(nvidia-smi -i "$CUDA_GPU" --query-compute-apps=pid,process_name,used_memory --format=csv,noheader 2>/dev/null \
        | tr '\n' ';')
fi

# ---- the processes ----
GO="$OUTDIR/go"
PIDS=()
# ends this launcher's processes by their PIDs: each part's shell, its timer and its executable
stop_parts() {
    local pid c e
    for pid in ${PIDS[@]+"${PIDS[@]}"}; do
        for c in $(pgrep -P "$pid"); do
            for e in $(pgrep -P "$c"); do kill "$e" 2>/dev/null; done
            kill "$c" 2>/dev/null
        done
        kill "$pid" 2>/dev/null
    done
}
trap 'stop_parts; exit 1' INT TERM
if [ "$OS" = Darwin ]; then TIMER="/usr/bin/time -l"; else TIMER="/usr/bin/time -v"; fi
export OMP_NUM_THREADS=$NTHR
export MLX_ENABLE_TF32="${MLX_ENABLE_TF32:-0}"
p=1
while [ $p -le "$NPARTS" ]; do
    d="$OUTDIR/part_$p"
    mkdir -p "$d"
    (
        cd "$d" || exit 1
        $TIMER "$EXEC" test="$BENCH" suite="$SUITE" nparts="$NPARTS" part=$p nthr="$NTHR" go="$GO" \
            ${KEYS[@]+"${KEYS[@]}"} > stdout.log 2> time.log
        echo $? > rc
        now > end_time
    ) &
    PIDS+=($!)
    p=$((p + 1))
done
# every ready file, or a process that ended before it was ready
nready=0
while [ $nready -lt "$NPARTS" ]; do
    sleep 0.2
    nready=$(ls "$OUTDIR"/go.ready.* 2>/dev/null | wc -l | tr -d ' ')
    if ls "$OUTDIR"/part_*/rc > /dev/null 2>&1; then
        echo "run_parts: a process ended before it was ready (see $OUTDIR/part_*/stdout.log)" >&2
        stop_parts
        row_unmeasured failed "$PRED" "$LOAD_BEFORE"
        exit 1
    fi
done
status=ok
set -- $(mem_free)
MINFREE=$1; MINAVAIL=$2
T_GO=$(now)
: > "$GO"
while [ "$(ls "$OUTDIR"/part_*/rc 2>/dev/null | wc -l | tr -d ' ')" -lt "$NPARTS" ]; do
    set -- $(mem_free)
    f=$1; a=$2
    if [ -n "$CUDA_GPU" ]; then
        set -- $(dev_mem)
        du=${1:-0}
        [ "$du" -gt "$DEV_PEAK" ] && DEV_PEAK=$du
        echo "$(date '+%T')$TAB$f$TAB$a$TAB$(load1)$TAB$du" >> "$OUTDIR/samples.tsv"
    else
        echo "$(date '+%T')$TAB$f$TAB$a$TAB$(load1)" >> "$OUTDIR/samples.tsv"
    fi
    [ "$f" -lt "$MINFREE" ] && MINFREE=$f
    [ "$a" -lt "$MINAVAIL" ] && MINAVAIL=$a
    sleep 1
done
wait
LOAD_AFTER=$(load1)
UP_AFTER=$(uptime)

# ---- the record ----
field() { awk -v pat="$1" '$0 ~ pat {print $1}' "$2" | tail -1; }
{
    echo "run_parts: $NPARTS processes, $NTHR threads each, $BENCH suite=$SUITE, keys: ${KEYS[*]}"
    echo "executable: $EXEC"
    echo "MLX_ENABLE_TF32=$MLX_ENABLE_TF32 OMP_NUM_THREADS=$OMP_NUM_THREADS"
    echo "uptime before: $UP_BEFORE"
    echo "uptime after:  $UP_AFTER"
    echo "go at $T_GO"
} > "$OUTDIR/summary.txt"
SUMMED=0
T_FIRST=""
T_LAST=0; SUMR=0; MINR=0; MAXR=0; MAXFP=0; SUMFP=0; MAXRSS=0; SUMRSS=0; MAXPK=0; SUMPK=0; SUMCA=0
p=1
while [ $p -le "$NPARTS" ]; do
    d="$OUTDIR/part_$p"
    rc=$(cat "$d/rc"); te=$(cat "$d/end_time")
    T_FIRST=$(awk -v a="$T_FIRST" -v b="$te" 'BEGIN{if (a == "" || b < a) print b; else print a}')
    [ "$rc" = 0 ] || status=failed
    rate=$(awk -F'\t' 'NR > 1 {v = $20} END{print v + 0}' "$d/$BENCH.tsv" 2>/dev/null)
    peak=$(awk -F'\t' 'NR > 1 {v = $26} END{print v + 0}' "$d/$BENCH.tsv" 2>/dev/null)
    cache=$(awk -F'\t' 'NR > 1 {v = $27} END{print v + 0}' "$d/$BENCH.tsv" 2>/dev/null)
    # the median rate: the useful units over the median pass (0 when the row has no median)
    mrate=$(awk -F'\t' 'NR > 1 {v = ($30 + 0 > 0) ? $21 / $30 : 0} END{printf "%.5e\n", v + 0}' "$d/$BENCH.tsv" 2>/dev/null)
    if [ "$OS" = Darwin ]; then
        rss=$(field 'maximum resident set size' "$d/time.log"); fp=$(field 'peak memory footprint' "$d/time.log")
    else
        rss=$(awk '/Maximum resident set size/{print $NF * 1024}' "$d/time.log"); fp=$rss
    fi
    mrate=${mrate:-0}; SUMMED=$(awk -v a="$SUMMED" -v b="$mrate" 'BEGIN{printf "%.5e", a + b}')
    rate=${rate:-0}; peak=${peak:-0}; cache=${cache:-0}; rss=${rss:-0}; fp=${fp:-0}
    echo "part $p: exit $rc, end $te, ${UNIT}_per_s $rate, median_${UNIT}_per_s $mrate, mlx_peak_B $peak, mlx_cache_B $cache, max_rss_B $rss, peak_footprint_B $fp" >> "$OUTDIR/summary.txt"
    grep -h -E '^ +(digest|part|passes) ' "$d/stdout.log" >> "$OUTDIR/summary.txt"
    set -- $(awk -v p=$p -v tl="$T_LAST" -v te="$te" -v sr="$SUMR" -v mn="$MINR" -v mx="$MAXR" -v r="$rate" -v mf="$MAXFP" \
    -v sf="$SUMFP" -v f="$fp" -v mr="$MAXRSS" -v srs="$SUMRSS" -v rs="$rss" -v mp="$MAXPK" -v sp="$SUMPK" -v pk="$peak" \
    -v sc="$SUMCA" -v ca="$cache" 'BEGIN{
        if (te > tl) tl = te
        if (p == 1 || r < mn) mn = r
        if (r > mx) mx = r
        if (f > mf) mf = f
        if (rs > mr) mr = rs
        if (pk > mp) mp = pk
        printf "%.3f %.5e %.5e %.5e %.0f %.0f %.0f %.0f %.0f %.0f %.0f\n", tl, sr + r, mn, mx, mf, sf + f, mr, srs + rs, mp, sp + pk, sc + ca }')
    T_LAST=$1; SUMR=$2; MINR=$3; MAXR=$4; MAXFP=$5; SUMFP=$6; MAXRSS=$7; SUMRSS=$8; MAXPK=$9; SUMPK=${10}; SUMCA=${11}
    p=$((p + 1))
done
ELAPSED=$(awk -v a="$T_GO" -v b="$T_LAST" 'BEGIN{printf "%.3f", b - a}')
SPREAD=$(awk -v a="$T_FIRST" -v b="$T_LAST" 'BEGIN{printf "%.3f", b - a}')
{
    echo "status: $status"
    echo "go_to_last_exit_s: $ELAPSED"
    echo "exit_spread_s: $SPREAD (the last exit less the first)"
    echo "sum_${UNIT}_per_s: $SUMR (per process $MINR to $MAXR)"
    echo "sum_median_${UNIT}_per_s: $SUMMED"
    echo "peak_footprint_B: largest $MAXFP, summed $SUMFP (predicted $PRED)"
    echo "max_rss_B: largest $MAXRSS, summed $SUMRSS"
    echo "mlx_peak_B: largest $MAXPK, summed $SUMPK; mlx_cache_B summed $SUMCA"
    echo "machine: lowest free $MINFREE B, lowest available $MINAVAIL B of $TOTAL B"
    echo "load: before $LOAD_BEFORE, after $LOAD_AFTER"
    if [ -n "$CUDA_GPU" ]; then
        echo "device $CUDA_GPU: total $DEV_TOTAL B, used before $DEV_USED0 B, peak used $DEV_PEAK B, the parts' share" \
            "$((DEV_PEAK - DEV_USED0)) B (predicted ${PRED_DEV:-none}), sampled once a second"
        echo "device processes before the start: ${DEV_APPS:-none}"
    fi
} >> "$OUTDIR/summary.txt"
if [ -n "$CUDA_GPU" ]; then
    row "$status$TAB$ELAPSED$TAB$SUMR$TAB$MINR$TAB$MAXR$TAB$MAXFP$TAB$SUMFP$TAB$MAXRSS$TAB$SUMRSS$TAB$MAXPK$TAB$SUMPK$TAB$SUMCA$TAB$MINFREE$TAB$MINAVAIL$TAB$TOTAL$TAB$PRED$TAB$LOAD_BEFORE$TAB$LOAD_AFTER$TAB${KEYS[*]}$TAB$SUMMED$(dev_cols "$DEV_PEAK" "$((DEV_PEAK - DEV_USED0))")"
else
    row "$status$TAB$ELAPSED$TAB$SUMR$TAB$MINR$TAB$MAXR$TAB$MAXFP$TAB$SUMFP$TAB$MAXRSS$TAB$SUMRSS$TAB$MAXPK$TAB$SUMPK$TAB$SUMCA$TAB$MINFREE$TAB$MINAVAIL$TAB$TOTAL$TAB$PRED$TAB$LOAD_BEFORE$TAB$LOAD_AFTER$TAB${KEYS[*]}$TAB$SUMMED"
fi
cat "$OUTDIR/summary.txt"
case "$status" in
    ok) exit 0 ;;
    *) exit 1 ;;
esac
