# common.sh: sourced by this directory's scripts with their own arguments, which are the machine's setting:
#   out=<dir>    the directory for the sources, builds, executables and records (outside the repository), required
#   nthr=<n>     threads per part, required (10 on the M5, 8 on the M2 and on a Linux host with hyperthreads)
#   nparts=<n>   parts, default 3 (6 on the Blackwell host, whose setting is six of eight)
#   one=<n>      the chain's second process size, default 8 (the common allocation of both machines)
# The chain and pcg run as one process of nparts x nthr threads (run_workflow.sh does that itself) and the chain
# also as one process of `one`; reproject, pose and the chain's parts' phase as nparts of nthr.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$HERE/../.." && pwd)"
usage() { echo "usage: $(basename "$0") out=<dir outside the repository> nthr=<threads a part> [nparts=3] [one=8]" >&2; exit 2; }
K=""; NT=""; NP=3; ONE=8
for kv in "$@"; do
    case "$kv" in
        out=*) K=${kv#*=} ;;
        nthr=*) NT=${kv#*=} ;;
        nparts=*) NP=${kv#*=} ;;
        one=*) ONE=${kv#*=} ;;
        *) echo "$(basename "$0"): unknown argument $kv" >&2; usage ;;
    esac
done
[ -n "$K" ] && [ -n "$NT" ] || usage
case "$NT$NP$ONE" in *[!0-9]*) usage ;; esac
case "$K" in /*) ;; *) K="$PWD/$K" ;; esac
# the setting as the other scripts of this directory take it
ARGS=("out=$K" "nthr=$NT" "nparts=$NP" "one=$ONE")
NT1=$((NP * NT))
# each timed step with the machine's state before and after (Phase 0's recorder)
T="$R/scripts/hybrid_phase0/timed.sh"
RW="$R/scripts/run_workflow.sh"
# the executables compared: the base (before the chain) and the final one (the checkout's HEAD, which holds it)
B="$K/base/mlxf_test_exec_release"
F="$K/final/mlxf_test_exec_release"
# MLX's own variable, as CTest sets it: no TF32 in the timed and compared passes
export MLX_ENABLE_TF32=0
