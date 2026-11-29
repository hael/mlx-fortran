#!/bin/bash
# tables.sh: everything the half measured, as text: the machine, the executables, each step's tables, the FFTW
# probe's output, the steps that failed, and every timed step's machine state before and after.
set -u
source "$(dirname "$0")/common.sh" "$@"
REC="$K/records"
echo "# Phase 0, one machine's half: $NP parts of $NT threads, pcg as one process of $NT1"
echo "## machine"
sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize 2>/dev/null
sw_vers 2>/dev/null
gfortran --version | head -1
echo "checkout: $(git -C "$R" rev-parse HEAD)"
grep -h -E "^-- (MLX|mlx-c|FFTW)" "$K/logs/build_instr.log" 2>/dev/null
echo "## executables (SHA-256)"; cat "$K/SHA256SUMS.exes" 2>/dev/null
echo "## steps that did not return 0"; BAD=$(grep -L "^rc=0$" "$REC"/*/*.state 2>/dev/null); echo "${BAD:-none}"
echo "## step 2: the baseline (base executable)"; "$HERE/ab_table.py" "$REC/step2_base"
echo "## step 3: the CPU passes with measured cube plans"; "$HERE/ab_table.py" "$REC/step3_measure"
echo "## step 3: the planner's flag against FFTW alone"
for f in "$REC"/step3_fftw/*.log; do echo "--- $(basename "$f")"; cat "$f"; done
echo "## step 4: base (B), instrumented (I), measured plans (M), interleaved"; "$HERE/ab_table.py" "$REC/step4_ab"
echo "## step 4: the parts' profile (instrumented executable)"; "$HERE/parts_table.py" "$REC/step4_parts/runs"
echo "## machine states"
for f in "$REC"/*/*.state; do echo "--- $f"; cat "$f"; done
