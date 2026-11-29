#!/bin/bash
# step3_workflows.sh: the CPU passes of pcg and reproject at bench (mode=cpu: two invocations, a third beyond
# 2.3 %) with the executable whose cube plans are FFTW_MEASURE.
set -u
source "$(dirname "$0")/common.sh" "$@"
OUT="$K/records/step3_measure"
export MLXF_TEST_EXEC=$M
for wl in pcg reproject; do
    "$T" ${wl}_bench_cpu "$OUT" "$R/scripts/run_workflow.sh" $wl nparts=$NP nthr=$NT size=bench passes=9 mode=cpu out="$OUT/${wl}_bench"
done
