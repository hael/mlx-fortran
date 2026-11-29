#!/bin/bash
# run_half.sh: one machine's half of the hybrid batch's Phase 0, start to end: the executables, the baseline, the
# planner's measurement, the base against the instrumented executable, the parts' profile, and one text file of
# tables and machine states to carry back ($K/PHASE0_TABLES.txt). Run it on a quiet machine:
#   scripts/hybrid_phase0/run_half.sh out=<dir outside the repository> nthr=<threads per part> [nparts=3]
set -u
source "$(dirname "$0")/common.sh" "$@"
mkdir -p "$K"
echo "== executables $(date)"; "$HERE/build_exes.sh" "${ARGS[@]}" || exit 1
for s in step2 step3_fftw step3_workflows step4_ab step4_parts; do
    echo "== $s $(date)"; "$HERE/$s.sh" "${ARGS[@]}"
done
echo "== tables $(date)"; "$HERE/tables.sh" "${ARGS[@]}" > "$K/PHASE0_TABLES.txt" 2>&1
echo "== done $(date): $K/PHASE0_TABLES.txt"
