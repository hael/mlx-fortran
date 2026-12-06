#!/bin/bash
# scripts/ci_linux_job.sh -- one Linux CI job: the tree against a CPU-only MLX, its fast gate, the installed consumer,
# the library inside a parent project and the toys without MLX.
#
#   scripts/ci_linux_job.sh BUILD_TYPE FORTRAN_COMPILER [--jobs N] [mlx=<clone|archive>] [mlxc=<clone|archive>]
#                           [mlx_ref=<ref>] [mlxc_ref=<ref>]          (BUILD_TYPE Debug or Release)
#
# The Linux job of .github/workflows/ci.yml runs this script and nothing else. Its first part is
# scripts/ci_cpu_job.sh, as the macOS CPU-only jobs run it: the prefix is MLXC_ROOT, or .deps/install-cpu, built by
# scripts/build_mlx_deps.sh when it holds no mlx-c (on Linux MLX is built CPU-only; mlx= and mlxc= name the
# clones or the tags' archives for it, mlx_ref= and mlxc_ref= their tags or branches, the pinned pair by default,
# and all four are passed on as they are); the tree configured in build_ci_<type>/ and
# built; the fast gate with no no-device skip and the GPU-only skips counted; the install and
# scripts/check_install.sh. Then what scripts/release_gate.sh adds on a Mac and no other Linux job runs:
# scripts/check_embed.sh (the library inside a parent project, built with add_subdirectory),
# scripts/check_fetched.sh (the tree as a release archive that a parent project's build fetches and builds, then
# as a source directory it refreshes at every build) and
# scripts/check_toy_offstate.sh (the toys' host files in Debug and Release without MLX), whose table must equal
# the job's mlxf_test_exec's byte for byte in a Release job (--exec). MLX's CPU backend compiles the kernels of
# compiled graphs with g++ at run time and caches them under TMPDIR. Exit 0 when every part passes.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/ci_annotate.sh" || exit $?
positional=()
JOBS_ARGS=()
DEPS_ARGS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --jobs|-j) shift; JOBS_ARGS=(--jobs "${1:-}") ;;
        --jobs=*) JOBS_ARGS=(--jobs "${1#*=}") ;;
        -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
        mlx=?*|mlxc=?*|mlx_ref=?*|mlxc_ref=?*) DEPS_ARGS+=("$1") ;;
        -*|*=*) echo "ci_linux_job: unknown argument: $1 (see --help)" >&2; exit 2 ;;
        *) positional+=("$1") ;;
    esac
    shift
done
[[ ${#positional[@]} -eq 2 ]] || { echo "usage: scripts/ci_linux_job.sh Debug|Release FORTRAN_COMPILER [--jobs N] [mlx=<clone|archive>] [mlxc=<clone|archive>] [mlx_ref=<ref>] [mlxc_ref=<ref>]" >&2
    exit 2; }
TYPE="${positional[0]}"
FC_NAME="${positional[1]}"
case "$TYPE" in Debug|Release) ;; *) echo "ci_linux_job: build type Debug or Release, not $TYPE" >&2; exit 2 ;; esac
[[ "$(uname -s)" == Linux ]] || { echo "ci_linux_job: Linux only; on macOS run scripts/ci_cpu_job.sh" >&2; exit 2; }
FC=$(command -v "$FC_NAME") || { echo "ci_linux_job: no Fortran compiler $FC_NAME" >&2; exit 2; }
cd "$ROOT" || exit 2
export MLXC_ROOT="${MLXC_ROOT:-$ROOT/.deps/install-cpu}"
"$ROOT/scripts/ci_cpu_job.sh" "$TYPE" "$FC_NAME" ${JOBS_ARGS[@]+"${JOBS_ARGS[@]}"} ${DEPS_ARGS[@]+"${DEPS_ARGS[@]}"} || { echo "ci_linux_job: FAILED ($TYPE, $FC_NAME)"; exit 1; }
B="$ROOT/build_ci_$(echo "$TYPE" | tr '[:upper:]' '[:lower:]')"
failed=0
echo "==== the library inside a parent project (check_embed.sh)"
"$ROOT/scripts/check_embed.sh" --fc "$FC" ${JOBS_ARGS[@]+"${JOBS_ARGS[@]}"} 2>&1 | tee "${B}_embed.log"
if [[ ${PIPESTATUS[0]} -ne 0 ]]; then
    failed=1
    tail -n 40 "${B}_embed.log" | ci_annotate "ci_linux_job $TYPE $FC_NAME - the library inside a parent project failed"
fi
echo "==== the library fetched and built by a parent project's build (check_fetched.sh)"
"$ROOT/scripts/check_fetched.sh" --fc "$FC" ${JOBS_ARGS[@]+"${JOBS_ARGS[@]}"} 2>&1 | tee "${B}_fetched.log"
if [[ ${PIPESTATUS[0]} -ne 0 ]]; then
    failed=1
    tail -n 40 "${B}_fetched.log" | ci_annotate "ci_linux_job $TYPE $FC_NAME - the library fetched by a parent project failed"
fi
echo "==== the toys without MLX (check_toy_offstate.sh)"
offstate=(--fc "$FC")
[[ "$TYPE" == Release ]] && offstate+=(--exec "$B/test/mlxf_test_exec")
"$ROOT/scripts/check_toy_offstate.sh" "${offstate[@]}" ${JOBS_ARGS[@]+"${JOBS_ARGS[@]}"} 2>&1 | tee "${B}_offstate.log"
if [[ ${PIPESTATUS[0]} -ne 0 ]]; then
    failed=1
    tail -n 40 "${B}_offstate.log" | ci_annotate "ci_linux_job $TYPE $FC_NAME - the toys without MLX failed"
fi
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
        echo ""
        echo "Linux: the library inside a parent project, fetched by one, and the toys without MLX $([[ $failed -eq 0 ]] && echo passed || echo FAILED)."
    } >> "$GITHUB_STEP_SUMMARY"
fi
if [[ $failed -ne 0 ]]; then
    echo "ci_linux_job: FAILED ($TYPE, $FC_NAME)"
    exit 1
fi
echo "ci_linux_job: passed ($TYPE, $FC_NAME)"
