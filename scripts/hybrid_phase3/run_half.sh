#!/bin/bash
# run_half.sh: one machine's half of the hybrid batch's Phase 3, start to end: the two executables (with the chain's
# unit checks and agreement), the standalone workflows' brackets of executables and of FFTW's planning, the connected
# chain at two process sizes and two PCG counts, its parts' phase, its parts profile (the two ceilings), and one text
# file of tables and machine states to carry back ($K/PHASE3_TABLES.txt). macOS and Linux:
#   scripts/hybrid_phase3/run_half.sh out=<dir outside the repository> nthr=<threads per part> [nparts=3] [one=8]
set -u
source "$(dirname "$0")/common.sh" "$@"
mkdir -p "$K"
echo "== executables $(date)"; "$HERE/build_exes.sh" "${ARGS[@]}" || exit 1
# every step runs; a step with a failed invocation is named at the end and in the exit status
status=0
for s in step_plans step_chain step_parts step_profile; do
    echo "== $s $(date)"; "$HERE/$s.sh" "${ARGS[@]}" || { echo "== $s: an invocation failed"; status=1; }
done
echo "== tables $(date)"; "$HERE/tables.sh" "${ARGS[@]}" > "$K/PHASE3_TABLES.txt" 2>&1
echo "== done $(date): $K/PHASE3_TABLES.txt (status $status)"
exit $status
