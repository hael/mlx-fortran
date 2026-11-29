# common.sh: sourced by this directory's scripts with their own arguments, which are the machine's setting:
#   out=<dir>    the directory for the sources, builds, executables and records (outside the repository), required
#   nthr=<n>     threads per part, required (10 on the M5, 8 on the M2);   nparts=<n>   parts, default 3
# pcg runs as one process of nparts x nthr threads (run_workflow.sh does that itself), reproject as nparts of nthr.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$HERE/../.." && pwd)"
usage() { echo "usage: $(basename "$0") out=<dir outside the repository> nthr=<threads a part> [nparts=3]" >&2; exit 2; }
K=""; NT=""; NP=3
for kv in "$@"; do
    case "$kv" in
        out=*) K=${kv#*=} ;;
        nthr=*) NT=${kv#*=} ;;
        nparts=*) NP=${kv#*=} ;;
        *) echo "$(basename "$0"): unknown argument $kv" >&2; usage ;;
    esac
done
[ -n "$K" ] && [ -n "$NT" ] || usage
case "$NT$NP" in *[!0-9]*) usage ;; esac
case "$K" in /*) ;; *) K="$PWD/$K" ;; esac
# the setting as the other scripts of this directory take it
ARGS=("out=$K" "nthr=$NT" "nparts=$NP")
NT1=$((NP * NT))
T="$HERE/timed.sh"
B="$K/base/mlxf_test_exec_release"
I="$K/instr/mlxf_test_exec_release"
M="$K/fftw_plan/mlxf_test_exec_measure_release"
FB="$K/fftw_plan/fftw_plan_bench"
# MLX's own variable, as CTest sets it: no TF32 in the timed and compared passes
export MLX_ENABLE_TF32=0
