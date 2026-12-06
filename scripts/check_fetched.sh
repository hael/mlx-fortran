#!/bin/bash
# scripts/check_fetched.sh -- mlx-fortran fetched and built by a parent project's own build, as SIMPLE takes OpenBLAS.
#
#   scripts/check_fetched.sh [deps=<dir>] [--jobs N] [--fc GFORTRAN] [--keep]
#
# Makes a release archive of this tree (the files git tracks or does not ignore; every file where the tree is an
# export) and writes a parent project in a scratch directory under TMPDIR (its path holds a space) that takes the
# library the way a build that fetches it does, all of it at the parent's configure: the archive is checked
# against its SHA-256 and extracted into the parent's build tree; the library is configured from the extracted
# source with the parent's compilers, tests and editor tooling off and the dependency directory deps=
# (MLXF_DEPS_ROOT; default this checkout's .deps), built in Release and installed into a cache prefix outside the
# parent's build tree, keyed by the system and the Fortran compiler; the recipe is written beside it; and the
# parent finds the installed package in that prefix alone and links its program to mlxf::mlxf. It proves that
#   - the library builds from an extracted archive, which holds no .git and no .deps, and writes nothing into it;
#   - nothing names mlx-c to the parent: the installed package leads it to the mlx-c the library was built with;
#   - the parent's program builds, passes the installed lifetime checker and runs on the CPU device;
#   - a second parent build tree, configured from nothing, finds the cache current, builds nothing of the library
#     and links and runs the same program.
# MLX is never built here (MLXF_BUILD_MLX=OFF): mlx-c is the one the library's search finds under deps= or on the
# system, or the one MLXC_ROOT names when set, which is passed to the library's configure and to nothing else.
# --fc names the parent's Fortran compiler (a name on PATH or a path; without it CMake chooses). --keep keeps the
# scratch directory and says where it is. Run by scripts/release_gate.sh and scripts/ci_linux_job.sh.
# Exit 0 when all of it holds.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/mlxf_build_jobs.sh" || exit $?
JOBS=""
FC=""
DEPS=""
KEEP=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --jobs|-j) shift; JOBS="${1:-}" ;;
        --jobs=*) JOBS="${1#*=}" ;;
        --fc) shift; FC="${1:-}" ;;
        --fc=*) FC="${1#*=}" ;;
        --keep) KEEP=1 ;;
        deps=?*) DEPS="${1#*=}" ;;
        -h|--help) sed -n '2,23p' "$0"; exit 0 ;;
        *) echo "check_fetched: unknown argument: $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done
JOBS=$(mlxf_build_jobs "$JOBS") || exit $?
[[ -n "$DEPS" ]] || DEPS="$ROOT/.deps"
[[ "$DEPS" == /* ]] || DEPS="$PWD/$DEPS"
FC_ARGS=()
if [[ -n "$FC" ]]; then
    FC_PATH=$(command -v "$FC") || { echo "check_fetched: no compiler $FC (--fc)" >&2; exit 2; }
    # the parent project is configured in a scratch directory: a path relative to the caller's is made absolute
    [[ "$FC_PATH" == /* ]] || FC_PATH="$(cd "$(dirname "$FC_PATH")" && pwd)/$(basename "$FC_PATH")"
    FC_ARGS=("-DCMAKE_Fortran_COMPILER=$FC_PATH")
fi
VERSION=$(sed -n '/^project(/,/)/s/^ *VERSION \([0-9][0-9.]*\).*/\1/p' "$ROOT/CMakeLists.txt" | head -n 1)
[[ -n "$VERSION" ]] || { echo "check_fetched: no VERSION in the project() of CMakeLists.txt" >&2; exit 2; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/mlxf fetched.XXXXXX") || exit 2
cleanup() {
    if [[ $KEEP -eq 1 ]]; then
        echo "check_fetched: retained $WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

# ---- the release archive: one top directory mlx-fortran-<version>, as the archive of a tag has ---------------
NAME="mlx-fortran-$VERSION"
STAGE="$WORK/stage/$NAME"
mkdir -p "$STAGE" "$WORK/parent" || exit 2
# a checkout (the tree is git's top directory, compared as directories: a path through a link is the same one)
# or an export, which lies inside no repository or, as the release gate's, inside the checkout it was taken from
TOP="$(git -C "$ROOT" --no-optional-locks rev-parse --show-toplevel 2>/dev/null)"
if [[ -n "$TOP" && "$TOP" -ef "$ROOT" ]]; then
    # tracked and not-ignored untracked files as they are in the working tree; a deleted file is left out
    (cd "$ROOT" && git --no-optional-locks ls-files -z --cached --others --exclude-standard |
        while IFS= read -r -d '' f; do [[ -e "$f" || -L "$f" ]] && printf '%s\0' "$f"; done |
        tar -c --null -T - -f -) | tar -x -C "$STAGE" || { echo "check_fetched: FAILED: the tree was not exported"; exit 1; }
else
    (cd "$ROOT" && tar -c -f - .) | tar -x -C "$STAGE" || { echo "check_fetched: FAILED: the tree was not exported"; exit 1; }
fi
if [[ -e "$STAGE/.deps" || -e "$STAGE/.git" ]]; then
    echo "check_fetched: FAILED: the archive would hold .deps or .git, which a release archive does not"
    exit 1
fi
ARCHIVE="$WORK/$NAME.tar.gz"
(cd "$WORK/stage" && cmake -E tar czf "$ARCHIVE" "$NAME") || { echo "check_fetched: FAILED: no archive"; exit 1; }
SUM=$(cmake -E sha256sum "$ARCHIVE" | cut -d ' ' -f 1)
[[ "$SUM" =~ ^[0-9a-f]{64}$ ]] || { echo "check_fetched: FAILED: no SHA-256 of the archive"; exit 1; }

# ---- the parent project: what a build that fetches the library holds in its own CMake files ------------------
cat > "$WORK/parent/CMakeLists.txt" <<'CMAKE'
cmake_minimum_required(VERSION 3.25)
project(mlxf_fetched_parent LANGUAGES C Fortran)
# the pin (version and SHA-256 of the release archive), the archive as it was fetched, the cache that outlives the
# build tree and the dependency directory handed to the library; PARENT_MLXC_ROOT is the check's, never a parent's
set(PARENT_MLXF_VERSION "" CACHE STRING "the pinned release of mlx-fortran")
set(PARENT_MLXF_SHA256 "" CACHE STRING "the SHA-256 of its archive")
set(PARENT_MLXF_ARCHIVE "" CACHE FILEPATH "the archive, fetched")
set(PARENT_CACHE_ROOT "" CACHE PATH "the cache of the built library, outside the build tree")
set(PARENT_DEPS_ROOT "" CACHE PATH "the dependency directory the library keeps its own MLX in")
set(PARENT_MLXC_ROOT "" CACHE PATH "the check's: an mlx-c named to the library's configure")
set(PARENT_JOBS 2 CACHE STRING "the jobs of the library's build")

# one build per system and Fortran compiler (a module file is the compiler's), found again by every later build
string(MAKE_C_IDENTIFIER
    "${CMAKE_SYSTEM_NAME}-${CMAKE_SYSTEM_PROCESSOR}-${CMAKE_Fortran_COMPILER_ID}-${CMAKE_Fortran_COMPILER_VERSION}"
    _key)
set(_prefix "${PARENT_CACHE_ROOT}/${_key}/mlx-fortran-${PARENT_MLXF_VERSION}")
set(_stamp "${_prefix}/parent-mlxf-recipe.txt")
string(JOIN " " _recipe
    "mlx-fortran=${PARENT_MLXF_VERSION}"
    "sha256=${PARENT_MLXF_SHA256}"
    "Fortran=${CMAKE_Fortran_COMPILER_ID}-${CMAKE_Fortran_COMPILER_VERSION}-${CMAKE_Fortran_COMPILER}"
    "deps=${PARENT_DEPS_ROOT}"
    "mlxc=${PARENT_MLXC_ROOT}")
set(_current FALSE)
if(EXISTS "${_stamp}")
    file(READ "${_stamp}" _had)
    string(STRIP "${_had}" _had)
    if(_had STREQUAL _recipe)
        set(_current TRUE)
    endif()
endif()
if(_current)
    message(STATUS "mlx-fortran ${PARENT_MLXF_VERSION}: reusing ${_prefix}; nothing of it is built")
else()
    file(SHA256 "${PARENT_MLXF_ARCHIVE}" _sum)
    if(NOT _sum STREQUAL PARENT_MLXF_SHA256)
        message(FATAL_ERROR "The archive ${PARENT_MLXF_ARCHIVE} has SHA-256 ${_sum}; the pin is ${PARENT_MLXF_SHA256}")
    endif()
    set(_ep "${PROJECT_BINARY_DIR}/_deps/mlx-fortran")
    file(REMOVE_RECURSE "${_prefix}" "${_ep}")
    file(ARCHIVE_EXTRACT INPUT "${PARENT_MLXF_ARCHIVE}" DESTINATION "${_ep}/src")
    set(_src "${_ep}/src/mlx-fortran-${PARENT_MLXF_VERSION}")
    set(_named "")
    if(PARENT_MLXC_ROOT)
        set(_named "-DMLXC_ROOT=${PARENT_MLXC_ROOT}")
    endif()
    message(STATUS "mlx-fortran ${PARENT_MLXF_VERSION}: building into ${_prefix} (logs: ${_ep})")
    # the library's own configure, build and install, each with its log; a failure shows the end of the log
    function(parent_step name)
        execute_process(COMMAND ${ARGN} RESULT_VARIABLE _status
            OUTPUT_FILE "${_ep}/${name}.log" ERROR_FILE "${_ep}/${name}.log")
        if(NOT _status EQUAL 0)
            execute_process(COMMAND tail -n 40 "${_ep}/${name}.log" OUTPUT_VARIABLE _tail ERROR_QUIET)
            message(FATAL_ERROR "mlx-fortran: the ${name} step failed (${_status}). The end of ${_ep}/${name}.log:\n${_tail}")
        endif()
    endfunction()
    parent_step(configure "${CMAKE_COMMAND}" -S "${_src}" -B "${_ep}/build" -DCMAKE_BUILD_TYPE=Release
        -DBUILD_TESTS=OFF -DFORTLS=OFF -DMLXF_BUILD_MLX=OFF "-DMLXF_DEPS_ROOT=${PARENT_DEPS_ROOT}" ${_named}
        "-DCMAKE_Fortran_COMPILER=${CMAKE_Fortran_COMPILER}" "-DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}"
        "-DCMAKE_INSTALL_PREFIX=${_prefix}" -DCMAKE_INSTALL_LIBDIR=lib)
    parent_step(build "${CMAKE_COMMAND}" --build "${_ep}/build" --parallel "${PARENT_JOBS}")
    parent_step(install "${CMAKE_COMMAND}" --install "${_ep}/build" --component mlxf)
    file(WRITE "${_stamp}" "${_recipe}\n")
endif()
# the installed package of that prefix and no other: it brings mlx-c, OpenMP and what a CUDA MLX needs at the link
find_package(mlxf CONFIG PATHS "${_prefix}" NO_DEFAULT_PATH)
if(NOT mlxf_FOUND)
    message(FATAL_ERROR "No usable mlx-fortran in ${_prefix}: ${mlxf_NOT_FOUND_MESSAGE}")
endif()
add_executable(parent_program parent_program.f90)
target_link_libraries(parent_program PRIVATE mlxf::mlxf)
mlxf_check_lifetime(parent_program)
file(WRITE "${PROJECT_BINARY_DIR}/parent_facts.txt" "${_prefix}\n${MLXC_DIR}\n${_current}\n")
CMAKE
cat > "$WORK/parent/parent_program.f90" <<'FORTRAN'
program parent_program
use, intrinsic :: iso_fortran_env, only: real32
use mlxf, only: mlx_array, mlx_from, mlx_to_alloc, mlx_set_default_device, mlx_live_count, MLX_DEVICES
implicit none
type(mlx_array)           :: a, b
real(real32), allocatable :: y(:)
integer                   :: st
call mlx_set_default_device(MLX_DEVICES%cpu)
a = mlx_from([1._real32, 2._real32, 3._real32])
b = a * 2._real32 + 1._real32
call mlx_to_alloc(y, b, status=st)
if( st /= 0 ) error stop 'parent_program: transfer failed'
if( .not. all(abs(y - [3._real32, 5._real32, 7._real32]) <= 0._real32) ) error stop 'parent_program: wrong values'
call a%kill()
call b%kill()
if( mlx_live_count() /= 0 ) error stop 'parent_program: a handle leaked'
write(*,'(a)') 'parent_program passed'
end program parent_program
FORTRAN

# parent_build TREE: the parent configured from nothing in TREE, with nothing naming mlx-c to it; its program
# built and run; its facts in PREFIX, PARENT_MLXC and REUSED
parent_build() {
    local tree="$1"
    if ! env -u MLXC_ROOT cmake -S "$WORK/parent" -B "$tree" "-DPARENT_MLXF_VERSION=$VERSION" \
            "-DPARENT_MLXF_SHA256=$SUM" "-DPARENT_MLXF_ARCHIVE=$ARCHIVE" "-DPARENT_CACHE_ROOT=$WORK/cache" \
            "-DPARENT_DEPS_ROOT=$DEPS" "-DPARENT_MLXC_ROOT=${MLXC_ROOT:-}" "-DPARENT_JOBS=$JOBS" \
            ${FC_ARGS[@]+"${FC_ARGS[@]}"} > "$tree.configure.log" 2>&1; then
        tail -n 60 "$tree.configure.log"
        echo "check_fetched: FAILED: the parent project does not configure (the library was not fetched, built or found)"
        return 1
    fi
    { IFS= read -r PREFIX; IFS= read -r PARENT_MLXC; IFS= read -r REUSED; } < "$tree/parent_facts.txt"
    if ! cmake --build "$tree" --target parent_program -j "$JOBS" > "$tree.build.log" 2>&1; then
        tail -n 40 "$tree.build.log"
        echo "check_fetched: FAILED: a parent program that uses mlxf does not build (or the lifetime checker refused it)"
        return 1
    fi
    if ! (cd "$WORK" && MLX_ENABLE_TF32=0 OMP_NUM_THREADS=1 "$tree/parent_program"); then
        echo "check_fetched: FAILED: the parent program failed"
        return 1
    fi
}
PREFIX=""
PARENT_MLXC=""
REUSED=""

# ---- the first build: fetched, built, installed, found ---------------------------------------------------
parent_build "$WORK/build first" || exit 1
EP="$WORK/build first/_deps/mlx-fortran"
if [[ "$REUSED" != FALSE ]]; then
    echo "check_fetched: FAILED: the first parent build did not build the library"
    exit 1
fi
LIBRARY_DEPS=$(sed -n 's/^MLXF_DEPS_ROOT:PATH=//p' "$EP/build/CMakeCache.txt")
if [[ "$LIBRARY_DEPS" != "$DEPS" ]]; then
    echo "check_fetched: FAILED: the library's dependency directory is $LIBRARY_DEPS, not $DEPS"
    exit 1
fi
if [[ -e "$EP/src/$NAME/.deps" ]] || ! diff -r "$STAGE" "$EP/src/$NAME" > "$WORK/source.diff" 2>&1; then
    head -n 20 "$WORK/source.diff"
    echo "check_fetched: FAILED: the library's build wrote into the extracted source"
    exit 1
fi
LIBRARY_MLXC=$(sed -n 's/^MLXC_DIR:PATH=//p' "$EP/build/CMakeCache.txt")
if [[ -z "$LIBRARY_MLXC" || "$PARENT_MLXC" != "$LIBRARY_MLXC" ]]; then
    echo "check_fetched: FAILED: the parent found mlx-c at $PARENT_MLXC, not the one the library was built with ($LIBRARY_MLXC)"
    exit 1
fi
FIRST_PREFIX="$PREFIX"

# ---- a second build tree, from nothing: the cache is current ----------------------------------------------
parent_build "$WORK/build second" || exit 1
if [[ "$REUSED" != TRUE || -e "$WORK/build second/_deps" || "$PREFIX" != "$FIRST_PREFIX" ]]; then
    echo "check_fetched: FAILED: a second parent build tree did not reuse the library in $FIRST_PREFIX"
    exit 1
fi
if [[ "$PARENT_MLXC" != "$LIBRARY_MLXC" ]]; then
    echo "check_fetched: FAILED: the second parent build found mlx-c at $PARENT_MLXC, not $LIBRARY_MLXC"
    exit 1
fi
echo "check_fetched: passed (archive $NAME.tar.gz extracted, built with MLXF_DEPS_ROOT=$DEPS and installed at the" \
    "parent's configure; source untouched; mlx-c ${LIBRARY_MLXC%/share/cmake/MLXC} found through the package; the" \
    "parent's program ran; a second build tree reused the cache)"
