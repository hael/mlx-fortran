#!/bin/bash
# step_profile.sh: the connected chain's parts profile with the final executable: at bench, one process of
# nparts x nthr threads, two PCG iterations, plan=measure, both modes, with profile=parts, which times the parts
# inside the PCG's assembly (end_accum) and the reference preparation in one more pass after the profile pass. The
# two ceilings an optimization of either could give the connected pass are read from these records (tables.sh).
set -u
source "$(dirname "$0")/common.sh" "$@"
status=0
OUT="$K/records/profile"
mkdir -p "$OUT"
for mode in cpu hybrid; do
    "$T" profile_bench_$mode "$OUT" "$R/scripts/run_parts.sh" "$F" 1 "$NT1" "$OUT/run_$mode" test=bench_workflow \
        suite=hybrid unit=units tsv="$OUT/series_$mode.tsv" mode=$mode size=bench passes=9 plan=measure pcg_iters=2 \
        profile=parts || status=1
done
exit $status
