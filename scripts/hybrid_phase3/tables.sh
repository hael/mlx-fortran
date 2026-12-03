#!/bin/bash
# tables.sh: everything the half measured, as text: the machine, the executables, the steps that did not return 0,
# every summary the launcher wrote (the standalone brackets, the chain, the parts' phase), and every timed step's
# machine state before and after.
set -u
source "$(dirname "$0")/common.sh" "$@"
REC="$K/records"
echo "# Phase 3, one machine's half: $NP parts of $NT threads, the chain and pcg as one process of $NT1 (and of $ONE)"
echo "## machine"
sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize 2>/dev/null
sw_vers 2>/dev/null
gfortran --version | head -1
echo "checkout: $(git -C "$R" rev-parse HEAD)"
grep -h -E "^-- (MLX|mlx-c|FFTW)" "$K/logs/build_final.log" 2>/dev/null
echo "## executables (SHA-256)"; cat "$K/SHA256SUMS.exes" 2>/dev/null
echo "## steps that did not return 0"; BAD=$(grep -L "^rc=0$" "$REC"/*/*.state 2>/dev/null); echo "${BAD:-none}"
for md in "$REC"/*/*/BENCH/WORKFLOW_SUMMARY.md; do
    [ -f "$md" ] || continue
    echo "## summary: ${md#$REC/}"; cat "$md"; echo
done
echo "## machine states"
for f in "$REC"/*/*.state; do echo "--- $f"; cat "$f"; done
