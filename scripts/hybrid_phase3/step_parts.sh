#!/bin/bash
# step_parts.sh: the chain's parts' phase with the final executable (plan=measure): nparts processes of nthr threads,
# each with its share of the particles through one iteration's reference preparation, matching, pose and insertion,
# no PCG, both modes, at bench and small.
set -u
source "$(dirname "$0")/common.sh" "$@"
status=0
OUT="$K/records/parts"
for size in bench small; do
    "$T" parts_${size} "$OUT" "$RW" hybrid nparts=$NP nthr=$NT size=$size passes=9 mode=both phase=parts \
        out="$OUT/${size}" exec="$F" || status=1
done
exit $status
