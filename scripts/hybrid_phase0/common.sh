# common.sh: sourced by the step scripts. The machine's setting comes from the environment:
#   K   the directory that holds the executables and the records (outside the repository), required
#   NT  threads per part, required (10 on the M5, 8 on the M2);  NP  parts, default 3
# pcg runs as one process of NP x NT threads (run_workflow.sh does that itself), reproject as NP parts of NT.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$HERE/../.." && pwd)"
: "${K:?set K to the directory for the executables and the records}"
: "${NT:?set NT to the threads per part (10 on the M5, 8 on the M2)}"
NP=${NP:-3}
NT1=$((NP * NT))
T="$HERE/timed.sh"
B="$K/base/mlxf_test_exec_release"
I="$K/instr/mlxf_test_exec_release"
M="$K/fftw_plan/mlxf_test_exec_measure_release"
FB="$K/fftw_plan/fftw_plan_bench"
export MLX_ENABLE_TF32=0
