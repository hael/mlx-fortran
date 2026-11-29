#!/bin/bash
# step2.sh: the baseline with the base executable (run_workflow.sh mode=both: warm-up, nine timed passes, CPU GPU
# CPU GPU interleaved, a third invocation beyond 2.3 %): pcg and reproject, at small and bench.
set -u
source "$(dirname "$0")/common.sh" "$@"
OUT="$K/records/step2_base"
export MLXF_TEST_EXEC=$B
for wl in "pcg small" "pcg bench" "reproject small" "reproject bench"; do
    set -- $wl
    "$T" ${1}_$2 "$OUT" "$R/scripts/run_workflow.sh" $1 nparts=$NP nthr=$NT size=$2 passes=9 mode=both out="$OUT/${1}_$2"
done
