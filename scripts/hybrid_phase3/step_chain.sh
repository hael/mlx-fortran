#!/bin/bash
# step_chain.sh: the connected chain with the final executable (plan=measure, run_workflow.sh's default), both
# modes, at bench and small, at 2 and 5 PCG iterations, as one process of nparts x nthr threads and of `one`.
set -u
source "$(dirname "$0")/common.sh" "$@"
status=0
OUT="$K/records/chain"
for size in bench small; do
    for it in 2 5; do
        "$T" chain_${size}_it${it}_${NT1} "$OUT" "$RW" hybrid nparts=$NP nthr=$NT size=$size passes=9 mode=both \
            pcg_iters=$it out="$OUT/${size}" exec="$F" || status=1
        "$T" chain_${size}_it${it}_${ONE} "$OUT" "$RW" hybrid nparts=$NP nthr=$NT one_nthr=$ONE size=$size passes=9 \
            mode=both pcg_iters=$it out="$OUT/${size}" exec="$F" || status=1
    done
done
exit $status
