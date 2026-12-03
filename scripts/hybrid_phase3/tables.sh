#!/bin/bash
# tables.sh: everything the half measured, as text: the machine, the executables, the steps that did not return 0,
# every summary the launcher wrote (the standalone brackets, the chain, the parts' phase), the chain's parts profile
# with the two ceilings read from it, and every timed step's machine state before and after. macOS and Linux.
set -u
source "$(dirname "$0")/common.sh" "$@"
REC="$K/records"
echo "# Phase 3, one machine's half: $NP parts of $NT threads, the chain and pcg as one process of $NT1 (and of $ONE)"
echo "## machine"
if [ "$(uname -s)" = Darwin ]; then
    sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize 2>/dev/null
    sw_vers 2>/dev/null
else
    lscpu 2>/dev/null | grep -E '^(Model name|Socket\(s\)|Core\(s\) per socket|Thread\(s\) per core|CPU\(s\)):'
    grep -E '^MemTotal:' /proc/meminfo 2>/dev/null
    grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null
    nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>/dev/null
fi
gfortran --version | head -1
echo "checkout: $(git -C "$R" rev-parse HEAD)"
grep -h -E "^-- (MLX|mlx-c|FFTW)" "$K/logs/build_final.log" 2>/dev/null
echo "## executables (SHA-256)"; cat "$K/SHA256SUMS.exes" 2>/dev/null
echo "## steps that did not return 0"; BAD=$(grep -L "^rc=0$" "$REC"/*/*.state 2>/dev/null); echo "${BAD:-none}"
for md in "$REC"/*/*/BENCH/WORKFLOW_SUMMARY.md; do
    [ -f "$md" ] || continue
    echo "## summary: ${md#$REC/}"; cat "$md"; echo
done
# the chain's parts profile: the stages of the profile pass, the parts inside the PCG's assembly and the reference
# preparation, and the ceiling each gives the connected pass (the pass over the pass less the whole operation)
for rec in "$REC"/profile/run_*/part_1/BENCH/WORKFLOW_HYBRID_*_BENCH_PART1.txt; do
    [ -f "$rec" ] || continue
    echo "## parts profile: ${rec#$REC/}"
    grep -E '^(mode|nthr|plan|pcg_iters|route |median pass|profile pass|stage |parts )' "$rec"
    awk -F' : ' '/^profile pass \(s\)/{p = $2 + 0} /^parts end_accum, the parts summed/{a = $2 + 0}
        /^parts prepare_references_total/{r = $2 + 0}
        END{if (p > 0 && p > a && p > r) printf "ceiling of the PCG assembly (end_accum): %.3f\nceiling of the reference preparation: %.3f\n", p / (p - a), p / (p - r)}' "$rec"
    echo
done
echo "## machine states"
for f in "$REC"/*/*.state; do echo "--- $f"; cat "$f"; done
