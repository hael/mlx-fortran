#!/bin/bash
# step_plans.sh: the standalone pcg, reproject and pose at bench, both routes, in two brackets a workflow in one
# window: the base executable, the final one (plan=estimate, the base's planning), the base again; then the final one
# under plan=estimate, plan=measure (the padded cubes planned by measurement), plan=estimate again.
set -u
source "$(dirname "$0")/common.sh" "$@"
status=0
OUT="$K/records/plans"
for wf in pcg reproject pose; do
    "$T" ${wf}_1_base "$OUT" "$K/src_base/scripts/run_workflow.sh" $wf nparts=$NP nthr=$NT size=bench passes=9 \
        mode=both out="$OUT/$wf" exec="$B" || status=1
    "$T" ${wf}_2_final_estimate "$OUT" "$RW" $wf nparts=$NP nthr=$NT size=bench passes=9 mode=both plan=estimate \
        out="$OUT/$wf" exec="$F" || status=1
    "$T" ${wf}_3_base "$OUT" "$K/src_base/scripts/run_workflow.sh" $wf nparts=$NP nthr=$NT size=bench passes=9 \
        mode=both out="$OUT/$wf" exec="$B" || status=1
    for plan in estimate measure estimate; do
        k=$(ls "$OUT"/${wf}_*.state 2>/dev/null | wc -l | tr -d ' ')
        "$T" ${wf}_$((k + 1))_final_$plan "$OUT" "$RW" $wf nparts=$NP nthr=$NT size=bench passes=9 mode=both \
            plan=$plan out="$OUT/$wf" exec="$F" || status=1
    done
done
exit $status
