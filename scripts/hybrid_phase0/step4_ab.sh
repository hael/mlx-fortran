#!/bin/bash
# step4_ab.sh: the unprofiled passes of the base executable (B) and the instrumented one (I), interleaved B I B I per
# workload (run_workflow.sh mode=both); at bench the executable whose cube plans are FFTW_MEASURE (M, mode=cpu) runs
# after each I, so that the planner's comparison shares the time window.
set -u
source "$(dirname "$0")/common.sh" "$@"
OUT="$K/records/step4_ab"
for wl in "pcg small" "pcg bench" "reproject small" "reproject bench"; do
    set -- $wl
    for round in 1 2; do
        "$T" ${1}_${2}_B$round "$OUT" "$R/scripts/run_workflow.sh" $1 nparts=$NP nthr=$NT size=$2 mode=both out="$OUT/${1}_${2}_B$round" exec="$B"
        "$T" ${1}_${2}_I$round "$OUT" "$R/scripts/run_workflow.sh" $1 nparts=$NP nthr=$NT size=$2 mode=both out="$OUT/${1}_${2}_I$round" exec="$I"
        if [ "$2" = bench ]; then
            "$T" ${1}_${2}_M$round "$OUT" "$R/scripts/run_workflow.sh" $1 nparts=$NP nthr=$NT size=$2 mode=cpu out="$OUT/${1}_${2}_M$round" exec="$M"
        fi
    done
done
