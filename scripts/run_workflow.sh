#!/bin/bash
# scripts/run_workflow.sh -- a toy's workflow on the CPU alone and with the GPU, in the same nparts x nthr setting.
#
#   scripts/run_workflow.sh <workflow|all> [nparts=3] [nthr=10] [size=bench|small] [passes=9] [mode=both|cpu|gpu]
#                           [out=<dir>] [one_nthr=<threads>]
#
# Runs `mlxf_test_exec test=bench_workflow suite=<workflow>` through scripts/run_parts.sh: nparts processes of nthr
# threads, gated on one go file, each with its share of the work. mode=both runs four invocations interleaved, CPU,
# GPU, CPU, GPU; mode=cpu or gpu two of that mode. Every invocation is reported, with the spread of a mode's (the
# summary marks one beyond WORKFLOW_SPREAD of scripts/workflow_summary.py); repeating a setting is the user's call:
# a second run into the same out adds its invocations to the table. The
# CPU pass is the toy's own CPU route (plain Fortran under OpenMP, no MLX array); the GPU pass adds the one GPU,
# shared by the parts. Launches start without waiting for a quiet machine; the user controls its state.
# Times never pass or fail. A workflow that is one step of a job (ONE_PROCESS: pcg, the master's assembly and
# solve) runs as one process with all the threads of the setting: nparts=3 nthr=10 is run, recorded and summarised
# as nparts=1 nthr=30. one_nthr gives that process another thread count (one_nthr=8: nparts=1 nthr=8), for a host
# whose threads beyond a number slow the step down.
#
# out (default ./workflow_runs) receives: runs/<workflow>_<size>_<nparts>x<nthr>_<mode>_<k>/ (each invocation's
# run_parts directory), series/<workflow>_<size>_<mode>.tsv (run_parts.sh's rows, a table per mode),
# BENCH/WORKFLOW_<NAME>_<MODE>_BENCH_PART<p>.txt
# (every invocation's record of each part, appended, with the part's peak resident size and footprint, the
# invocation's number and the load before and after added by this script), and BENCH/WORKFLOW_SUMMARY.md and .tsv
# (scripts/workflow_summary.py, which merges every invocation in out). A mode's series with no measured row first
# gets a seed: one untimed invocation of that mode at one part, which run_parts.sh's memory guard predicts the
# split from (the host's memory, and on a CUDA host the card's: a CPU pass holds nothing there, a GPU pass is
# predicted from a GPU pass); it is kept under runs/ (suffix _seed) and is not in the table. A mode whose seed
# fails is not run.
#
# The executable is MLXF_TEST_EXEC, else build/bin/mlxf_test_exec of this checkout (built with tests, Release for
# times). Without FFTW the CPU pass of a workflow that transforms is refused (brew install fftw, or FFTW_ROOT).
# Exit status: 0 every invocation measured, 1 an invocation failed or was refused, 2 usage.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
usage() { sed -n '2,6p' "$0" >&2; exit 2; }
# the workflows `all` runs, in the order of the table
ALL_WORKFLOWS="insert match reproject pose pcg"
# the workflows that one process runs with nparts x nthr threads
ONE_PROCESS="pcg"
[ $# -ge 1 ] || usage
WHAT=$1; shift
NPARTS=3; NTHR=10; SIZE=bench; PASSES=9; MODE=both; OUT="$PWD/workflow_runs"; ONE_NTHR=""
for kv in "$@"; do
    case "$kv" in
        nparts=*) NPARTS=${kv#*=} ;;
        nthr=*) NTHR=${kv#*=} ;;
        size=*) SIZE=${kv#*=} ;;
        passes=*) PASSES=${kv#*=} ;;
        mode=*) MODE=${kv#*=} ;;
        out=*) OUT=${kv#*=} ;;
        one_nthr=*) ONE_NTHR=${kv#*=}; case "$ONE_NTHR" in *[!0-9]*|''|0) usage ;; esac ;;
        *) echo "run_workflow: unknown argument $kv" >&2; usage ;;
    esac
done
case "$NPARTS$NTHR$PASSES" in *[!0-9]*|'') usage ;; esac
case "$SIZE" in bench|small) ;; *) usage ;; esac
case "$MODE" in both|cpu|gpu) ;; *) usage ;; esac
if [ "$WHAT" = all ]; then
    WORKFLOWS=$ALL_WORKFLOWS
    [ -n "$WORKFLOWS" ] || { echo "run_workflow: no workflow is in the table yet (name one)" >&2; exit 2; }
else
    WORKFLOWS=$WHAT
fi
EXEC="${MLXF_TEST_EXEC:-$ROOT/build/bin/mlxf_test_exec}"
[ -x "$EXEC" ] || { echo "run_workflow: no executable $EXEC (build with tests, or set MLXF_TEST_EXEC)" >&2; exit 2; }
case "$EXEC" in /*) ;; *) EXEC="$PWD/$EXEC" ;; esac
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
mkdir -p "$OUT/runs" "$OUT/series" "$OUT/BENCH" || exit 2
# a Python the summary runs with: python3 where it is 3.7 or newer, else the newest python3.N on PATH
. "$ROOT/scripts/mlxf_python.sh"
PY=$(mlxf_python) || exit 2
export MLX_ENABLE_TF32="${MLX_ENABLE_TF32:-0}"
if command -v nproc > /dev/null 2>&1; then NCPU=$(nproc); else NCPU=$(sysctl -n hw.ncpu 2>/dev/null || echo 0); fi
[ $((NPARTS * NTHR)) -gt "$NCPU" ] && echo "run_workflow: warning: nparts x nthr = $((NPARTS * NTHR)) threads on $NCPU logical cores"
status=0

# the peak resident size and footprint of a part, from its timer's log (macOS's time -l, Linux's time -v)
peaks() {
    if [ "$(uname -s)" = Darwin ]; then
        awk '/maximum resident set size/{r = $1} /peak memory footprint/{f = $1} END{printf "%s %s\n", r + 0, f + 0}' "$1"
    else
        awk '/Maximum resident set size/{r = $NF * 1024} END{printf "%s %s\n", r + 0, r + 0}' "$1"
    fi
}

# one invocation: run_parts.sh in dir; the records of a measured invocation are completed and appended to
# out/BENCH unless it is a seed
invoke() { # workflow mode nparts passes dir tag
    local wf=$1 mode=$2 np=$3 passes=$4 dir=$5 tag=$6 rc p rec
    echo "run_workflow: starting $(basename "$dir") ($np processes, $NT threads each); log: $dir.log"
    RUN_PARTS_BENCH=bench_workflow RUN_PARTS_SUITE=$wf RUN_PARTS_UNIT=units \
    RUN_PARTS_TSV="$OUT/series/${wf}_${SIZE}_$mode.tsv" \
        "$ROOT/scripts/run_parts.sh" "$EXEC" "$np" "$NT" "$dir" mode="$mode" size="$SIZE" passes="$passes" \
        > "$dir.log" 2>&1
    rc=$?
    echo "run_workflow: $(basename "$dir"): run_parts status $rc ($(grep -E '^go_to_last_exit_s' "$dir.log" 2>/dev/null))"
    [ $rc -eq 0 ] || { status=1; return 1; }
    [ "$tag" = seed ] && return 0
    local lb la
    lb=$(awk '/^load:/{print $3}' "$dir.log" | tr -d ','); la=$(awk '/^load:/{print $5}' "$dir.log")
    p=1
    while [ $p -le "$np" ]; do
        for rec in "$dir/part_$p"/BENCH/*.txt; do
            [ -f "$rec" ] || continue
            set -- $(peaks "$dir/part_$p/time.log")
            {
                printf '%-16s : %s\n' 'peak resident (B)' "$1"
                printf '%-16s : %s\n' 'peak footprint (B)' "$2"
                printf '%-16s : %s\n' 'invocation' "$tag"
                printf '%-16s : %s\n' 'load before' "$lb"
                printf '%-16s : %s\n' 'load after' "$la"
            } >> "$rec"
            cat "$rec" >> "$OUT/BENCH/$(basename "$rec")"
        done
        p=$((p + 1))
    done
    return 0
}

# the next free invocation number of a setting
next_k() {
    local k=1
    while [ -e "$OUT/runs/$1_$k" ]; do k=$((k + 1)); done
    echo $k
}

for wf in $WORKFLOWS; do
    NP=$NPARTS; NT=$NTHR
    case " $ONE_PROCESS " in *" $wf "*) NP=1; NT=${ONE_NTHR:-$((NPARTS * NTHR))} ;; esac
    base="${wf}_${SIZE}_${NP}x${NT}"
    case "$MODE" in both) MODES="cpu gpu" ;; *) MODES=$MODE ;; esac
    # each mode's seed first, into the mode's own series; a mode without one is left out
    SEEDED=""
    for mode in $MODES; do
        series="$OUT/series/${wf}_${SIZE}_$mode.tsv"
        if [ "$NP" -gt 1 ] && ! awk -F'\t' 'NR > 1 && $5 == "ok" && $3 == 1 {f = 1} END{exit !f}' "$series" 2>/dev/null
        then
            invoke "$wf" "$mode" 1 1 "$OUT/runs/${wf}_${SIZE}_1x${NT}_${mode}_seed" seed || continue
        fi
        SEEDED="$SEEDED $mode"
    done
    for mode in $MODES $MODES; do
        case " $SEEDED " in *" $mode "*) ;; *) continue ;; esac
        k=$(next_k "${base}_$mode")
        invoke "$wf" "$mode" "$NP" "$PASSES" "$OUT/runs/${base}_${mode}_$k" "$k"
    done
done
"$PY" -I "$ROOT/scripts/workflow_summary.py" "$OUT" || status=1
echo "run_workflow: summary in $OUT/BENCH/WORKFLOW_SUMMARY.md"
exit $status
