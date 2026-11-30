#!/bin/bash
# step4_parts.sh: the parts' profile (profile=parts) at step 2's settings with the instrumented executable, through
# run_parts.sh as run_workflow.sh runs them: pcg one process of NP x NT threads, reproject NP of NT; small and bench,
# cpu and gpu, two invocations each (interleaved cpu gpu cpu gpu). Needs step 2's records.
set -u
source "$(dirname "$0")/common.sh" "$@"
OUT="$K/records/step4_parts"
mkdir -p "$OUT/series"
for wl in "pcg small 1 $NT1" "pcg bench 1 $NT1" "reproject small $NP $NT" "reproject bench $NP $NT"; do
    set -- $wl
    for k in 1 2; do for m in cpu gpu; do
        # the memory guard reads the earlier rows of the mode's series: step 2's, copied
        TSV="$OUT/series/${1}_${2}_$m.tsv"
        [ -f "$TSV" ] || cp "$K/records/step2_base/${1}_$2/series/${1}_${2}_$m.tsv" "$TSV"
        "$T" ${1}_${2}_${3}x${4}_${m}_$k "$OUT" "$R/scripts/run_parts.sh" "$I" $3 $4 "$OUT/runs/${1}_${2}_${3}x${4}_${m}_$k" \
            test=bench_workflow suite=$1 unit=units tsv="$TSV" mode=$m size=$2 passes=9 profile=parts
    done; done
done
