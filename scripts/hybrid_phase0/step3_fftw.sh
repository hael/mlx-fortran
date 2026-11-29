#!/bin/bash
# step3_fftw.sh: the planner's flag against FFTW alone: the padded cube's pair at small (128) and bench (320), at
# the part's and the whole machine's threads, FFTW_ESTIMATE (one planning) and FFTW_MEASURE (five fresh plannings).
set -u
source "$(dirname "$0")/common.sh" "$@"
OUT="$K/records/step3_fftw"
for n in 128 320; do for t in $NT $NT1; do
    "$T" fftw_n${n}_t${t}_estimate "$OUT" "$FB" $n $t estimate 1
    "$T" fftw_n${n}_t${t}_measure "$OUT" "$FB" $n $t measure 5
done; done
