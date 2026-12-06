#!/bin/bash
# scripts/check_fetched.sh -- mlx-fortran fetched and built by a parent project's own build, as SIMPLE takes OpenBLAS.
#
#   scripts/check_fetched.sh [deps=<dir>] [--jobs N] [--fc GFORTRAN] [--keep]
#
# Makes a release archive of this tree (the files git tracks or does not ignore; every file where the tree is an
# export) and writes a parent project in a scratch directory under TMPDIR (its path holds a space) that takes the
# library the way a build that fetches it does, all of it at the parent's configure: the library is configured
# with the parent's compilers, tests and editor tooling off and the dependency directory deps= (MLXF_DEPS_ROOT;
# default this checkout's .deps), built in Release and installed into a cache prefix outside the parent's build
# tree, keyed by the system and the Fortran compiler; the recipe is written beside it; and the parent finds the
# installed package in that prefix alone and links its program to mlxf::mlxf. The parent takes the source in two
# ways, and both are proved.
#
# A pinned release: the archive is checked against its SHA-256 and extracted into the parent's build tree.
#   - the library builds from an extracted archive, which holds no .git and no .deps, and writes nothing into it;
#   - nothing names mlx-c to the parent: the installed package leads it to the mlx-c the library was built with;
#   - the parent's program builds without a warning, passes the installed lifetime checker and runs on the CPU
#     device, and the library says that no commit was recorded;
#   - a second parent build tree, configured from nothing, finds the cache current, builds nothing of the library
#     and links and runs the same program.
#
# A source that moves (a clone that follows a branch, a developer's checkout): a copy of the tree, made a git
# repository of its own in the scratch directory, is built where it lies, with the library's build tree in the
# cache, and every build of the parent refreshes the library from it before the parent's own files compile.
#   - the library and the package name the commit built, and nothing is written into the source;
#   - a build of the parent with nothing changed touches no file of the prefix and rebuilds nothing of the parent;
#   - after an edit of one library source, a build of the parent, with no configure of anything, compiles it,
#     installs the archive and links the program again, which then reports uncommitted edits; the installed
#     module file is not touched, since the library's interface did not change;
#   - a new source file, as a pull brings, is found and compiled the same way;
#   - after a commit of those edits the program names the new commit;
#   - the builds print no warning: the library's under the parent's compilers, the parent's link, make's job
#     server;
#   - a second parent build tree, configured from nothing, builds nothing of the library.
#
# MLX is never built here (MLXF_BUILD_MLX=OFF): mlx-c is the one the library's search finds under deps= or on the
# system, or the one MLXC_ROOT names when set, which is passed to the library's configure and to nothing else.
# --fc names the parent's Fortran compiler (a name on PATH or a path; without it CMake chooses). --keep keeps the
# scratch directory and says where it is. git is needed (the scratch repository; no repository of yours is
# written to). Run by scripts/release_gate.sh and scripts/ci_linux_job.sh.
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
        -h|--help) sed -n '2,42p' "$0"; exit 0 ;;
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
command -v git > /dev/null || { echo "check_fetched: git is needed (the case of a source that moves)" >&2; exit 2; }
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
# GNU ld writes the dependency file CMake asks of it with a path's spaces unescaped, so a library under a path with
# a space became two files that do not exist and every build linked the program again; CMake's own link
# dependencies name the library's archive correctly
set(CMAKE_LINK_DEPENDS_USE_LINKER OFF)
# The library's source is one of two: a pin (the version and SHA-256 of a release archive, with the archive as it
# was fetched), or PARENT_MLXF_SOURCE_DIR, a source directory that moves, built as it is and refreshed at every
# build. The cache outlives the build tree; the dependency directory is handed to the library; PARENT_MLXC_ROOT is
# the check's, never a parent's
set(PARENT_MLXF_VERSION "" CACHE STRING "the pinned release of mlx-fortran")
set(PARENT_MLXF_SHA256 "" CACHE STRING "the SHA-256 of its archive")
set(PARENT_MLXF_ARCHIVE "" CACHE FILEPATH "the archive, fetched")
set(PARENT_MLXF_SOURCE_DIR "" CACHE PATH "instead of the pin: a source directory, built as it is")
set(PARENT_CACHE_ROOT "" CACHE PATH "the cache of the built library, outside the build tree")
set(PARENT_DEPS_ROOT "" CACHE PATH "the dependency directory the library keeps its own MLX in")
set(PARENT_MLXC_ROOT "" CACHE PATH "the check's: an mlx-c named to the library's configure")
set(PARENT_JOBS 2 CACHE STRING "the jobs of the library's build")

# one build per system and Fortran compiler (a module file is the compiler's), found again by every later build
string(MAKE_C_IDENTIFIER
    "${CMAKE_SYSTEM_NAME}-${CMAKE_SYSTEM_PROCESSOR}-${CMAKE_Fortran_COMPILER_ID}-${CMAKE_Fortran_COMPILER_VERSION}"
    _key)
set(_named "")
if(PARENT_MLXC_ROOT)
    set(_named "-DMLXC_ROOT=${PARENT_MLXC_ROOT}")
endif()
# parent_step NAME COMMAND...: one step with its log in ${_logs}; a failure shows the end of the log
function(parent_step name)
    execute_process(COMMAND ${ARGN} RESULT_VARIABLE _status
        OUTPUT_FILE "${_logs}/${name}.log" ERROR_FILE "${_logs}/${name}.log")
    if(NOT _status EQUAL 0)
        execute_process(COMMAND tail -n 40 "${_logs}/${name}.log" OUTPUT_VARIABLE _tail ERROR_QUIET)
        message(FATAL_ERROR "mlx-fortran: the ${name} step failed (${_status}). The end of ${_logs}/${name}.log:\n${_tail}")
    endif()
endfunction()
# parent_library SOURCE BUILD: the library's own configure, build and install into ${_prefix}; its install says
# only what it installs, so that a refresh with nothing changed is silent
function(parent_library source build)
    parent_step(configure "${CMAKE_COMMAND}" -S "${source}" -B "${build}" -DCMAKE_BUILD_TYPE=Release
        -DBUILD_TESTS=OFF -DFORTLS=OFF -DMLXF_BUILD_MLX=OFF "-DMLXF_DEPS_ROOT=${PARENT_DEPS_ROOT}" ${_named}
        "-DCMAKE_Fortran_COMPILER=${CMAKE_Fortran_COMPILER}" "-DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}"
        "-DCMAKE_INSTALL_PREFIX=${_prefix}" -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_INSTALL_MESSAGE=LAZY)
    parent_step(build "${CMAKE_COMMAND}" --build "${build}" --parallel "${PARENT_JOBS}")
    parent_step(install "${CMAKE_COMMAND}" --install "${build}" --component mlxf)
endfunction()
# recipe_is_current STAMP RECIPE OUT: whether the recipe written beside a cached build is the present one
function(recipe_is_current stamp recipe out)
    set(${out} FALSE PARENT_SCOPE)
    if(EXISTS "${stamp}")
        file(READ "${stamp}" _had)
        string(STRIP "${_had}" _had)
        if(_had STREQUAL recipe)
            set(${out} TRUE PARENT_SCOPE)
        endif()
    endif()
endfunction()
string(JOIN " " _toolchain
    "Fortran=${CMAKE_Fortran_COMPILER_ID}-${CMAKE_Fortran_COMPILER_VERSION}-${CMAKE_Fortran_COMPILER}"
    "deps=${PARENT_DEPS_ROOT}"
    "mlxc=${PARENT_MLXC_ROOT}")

if(PARENT_MLXF_SOURCE_DIR)
    # A source that moves: the library's build tree lies in the cache beside its prefix and outlives the parent's,
    # so that every configure and every build of the parent builds only what changed in the source. Another
    # compiler or dependency directory starts it afresh.
    set(_root "${PARENT_CACHE_ROOT}/${_key}/mlx-fortran-source")
    set(_prefix "${_root}/install")
    set(_library_build "${_root}/build")
    set(_logs "${_root}/logs")
    set(_stamp "${_root}/parent-mlxf-recipe.txt")
    set(_recipe "source=${PARENT_MLXF_SOURCE_DIR} ${_toolchain}")
    recipe_is_current("${_stamp}" "${_recipe}" _current)
    if(NOT _current)
        file(REMOVE_RECURSE "${_root}")
    endif()
    file(MAKE_DIRECTORY "${_logs}")
    message(STATUS "mlx-fortran from ${PARENT_MLXF_SOURCE_DIR}: building what changed into ${_prefix} (logs: ${_logs})")
    parent_library("${PARENT_MLXF_SOURCE_DIR}" "${_library_build}")
    file(WRITE "${_stamp}" "${_recipe}\n")
else()
    # A pinned release: built once from the archive, in the parent's build tree, and reused from the cache
    set(_prefix "${PARENT_CACHE_ROOT}/${_key}/mlx-fortran-${PARENT_MLXF_VERSION}")
    set(_stamp "${_prefix}/parent-mlxf-recipe.txt")
    set(_recipe "mlx-fortran=${PARENT_MLXF_VERSION} sha256=${PARENT_MLXF_SHA256} ${_toolchain}")
    recipe_is_current("${_stamp}" "${_recipe}" _current)
    if(_current)
        message(STATUS "mlx-fortran ${PARENT_MLXF_VERSION}: reusing ${_prefix}; nothing of it is built")
    else()
        file(SHA256 "${PARENT_MLXF_ARCHIVE}" _sum)
        if(NOT _sum STREQUAL PARENT_MLXF_SHA256)
            message(FATAL_ERROR "The archive ${PARENT_MLXF_ARCHIVE} has SHA-256 ${_sum}; the pin is ${PARENT_MLXF_SHA256}")
        endif()
        set(_logs "${PROJECT_BINARY_DIR}/_deps/mlx-fortran")
        file(REMOVE_RECURSE "${_prefix}" "${_logs}")
        file(ARCHIVE_EXTRACT INPUT "${PARENT_MLXF_ARCHIVE}" DESTINATION "${_logs}/src")
        message(STATUS "mlx-fortran ${PARENT_MLXF_VERSION}: building into ${_prefix} (logs: ${_logs})")
        parent_library("${_logs}/src/mlx-fortran-${PARENT_MLXF_VERSION}" "${_logs}/build")
        file(WRITE "${_stamp}" "${_recipe}\n")
    endif()
endif()
# the installed package of that prefix and no other: it brings mlx-c, OpenMP and what a CUDA MLX needs at the
# link, and it names the commit the library was built from
find_package(mlxf CONFIG PATHS "${_prefix}" NO_DEFAULT_PATH)
if(NOT mlxf_FOUND)
    message(FATAL_ERROR "No usable mlx-fortran in ${_prefix}: ${mlxf_NOT_FOUND_MESSAGE}")
endif()
message(STATUS "mlx-fortran: commit '${mlxf_SOURCE_COMMIT}', uncommitted edits '${mlxf_SOURCE_DIRTY}'")
add_executable(parent_program parent_program.f90)
target_link_libraries(parent_program PRIVATE mlxf::mlxf)
mlxf_check_lifetime(parent_program)
if(PARENT_MLXF_SOURCE_DIR)
    # The refresh: every build of the parent builds and installs what changed in the library's source before the
    # parent's own files compile. With nothing changed no file of the prefix is touched, and nothing of the
    # parent is rebuilt. The library's build is a make of its own, with its own jobs: handed the outer make's
    # flags, make warns at every build that it leaves the outer job server.
    add_custom_target(parent_mlxf_refresh
        COMMAND "${CMAKE_COMMAND}" -E env --unset=MAKEFLAGS --unset=MFLAGS --unset=MAKELEVEL
                "${CMAKE_COMMAND}" --build "${_library_build}" --parallel "${PARENT_JOBS}"
        COMMAND "${CMAKE_COMMAND}" --install "${_library_build}" --component mlxf
        COMMENT "mlx-fortran: refreshing from ${PARENT_MLXF_SOURCE_DIR}" VERBATIM)
    add_dependencies(parent_program parent_mlxf_refresh)
endif()
file(WRITE "${PROJECT_BINARY_DIR}/parent_facts.txt"
    "${_prefix}\n${MLXC_DIR}\n${_current}\n${mlxf_SOURCE_COMMIT}\n${mlxf_SOURCE_DIRTY}\n")
CMAKE
cat > "$WORK/parent/parent_program.f90" <<'FORTRAN'
program parent_program
use, intrinsic :: iso_fortran_env, only: real32
use mlxf, only: mlx_array, mlx_from, mlx_to_alloc, mlx_set_default_device, mlx_live_count, MLX_DEVICES, &
                mlxf_build_description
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
write(*,'(a)') 'parent_program passed: '//mlxf_build_description()
end program parent_program
FORTRAN

# parent_configure TREE SOURCE...: the parent configured in TREE with the source named by SOURCE (the pin or a
# source directory) and with nothing naming mlx-c to it; its facts in PREFIX, PARENT_MLXC, REUSED, COMMIT and DIRTY
parent_configure() {
    local tree="$1"
    shift
    if ! env -u MLXC_ROOT cmake -S "$WORK/parent" -B "$tree" "$@" "-DPARENT_CACHE_ROOT=$WORK/cache" \
            "-DPARENT_DEPS_ROOT=$DEPS" "-DPARENT_MLXC_ROOT=${MLXC_ROOT:-}" "-DPARENT_JOBS=$JOBS" \
            ${FC_ARGS[@]+"${FC_ARGS[@]}"} > "$tree.configure.log" 2>&1; then
        tail -n 60 "$tree.configure.log"
        echo "check_fetched: FAILED: the parent project does not configure (the library was not fetched, built or found)"
        return 1
    fi
    { IFS= read -r PREFIX; IFS= read -r PARENT_MLXC; IFS= read -r REUSED; IFS= read -r COMMIT; IFS= read -r DIRTY; } \
        < "$tree/parent_facts.txt"
}
# warnings FILE...: the lines of the logs that hold a warning (the configure's summary names its own option)
warnings() { grep -i -n 'warning' "$@" | grep -v 'Warnings as errors: '; }
# quiet_library LOGS: the library's configure, build and install under the parent's compilers gave no warning
quiet_library() {
    if warnings "$1/configure.log" "$1/build.log" "$1/install.log"; then
        echo "check_fetched: FAILED: the library's own configure, build or install prints the warnings above ($1)"
        return 1
    fi
}
# parent_make TREE: the parent's program built by a parallel make with no configure, then run; its last line in SAID
parent_make() {
    local tree="$1"
    if ! cmake --build "$tree" --target parent_program -j "$JOBS" > "$tree.build.log" 2>&1; then
        tail -n 40 "$tree.build.log"
        echo "check_fetched: FAILED: a parent program that uses mlxf does not build (or the lifetime checker refused it)"
        return 1
    fi
    if warnings "$tree.build.log"; then
        echo "check_fetched: FAILED: the parent's build prints the warnings above (a compiler's, the linker's or make's)"
        return 1
    fi
    if ! (cd "$WORK" && MLX_ENABLE_TF32=0 OMP_NUM_THREADS=1 "$tree/parent_program") > "$tree.run.log" 2>&1; then
        cat "$tree.run.log"
        echo "check_fetched: FAILED: the parent program failed"
        return 1
    fi
    SAID=$(tail -n 1 "$tree.run.log")
    echo "$SAID"
}
# said WHAT TEXT: the program's line ends with TEXT
said() {
    if [[ "$SAID" != *"$2" ]]; then
        echo "check_fetched: FAILED: $1: the library's description does not end with '$2'"
        return 1
    fi
}
PREFIX=""
PARENT_MLXC=""
REUSED=""
COMMIT=""
DIRTY=""
SAID=""
PIN=("-DPARENT_MLXF_VERSION=$VERSION" "-DPARENT_MLXF_SHA256=$SUM" "-DPARENT_MLXF_ARCHIVE=$ARCHIVE")

# ---- a pinned release, the first build: fetched, built, installed, found --------------------------------
parent_configure "$WORK/build first" "${PIN[@]}" && parent_make "$WORK/build first" || exit 1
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
if [[ -n "$COMMIT" || -n "$DIRTY" ]]; then
    echo "check_fetched: FAILED: the package of an extracted archive names a commit ($COMMIT, edits '$DIRTY')"
    exit 1
fi
said "an extracted archive" "), no commit recorded" || exit 1
quiet_library "$EP" || exit 1
FIRST_PREFIX="$PREFIX"

# ---- a pinned release, a second build tree from nothing: the cache is current -----------------------------
parent_configure "$WORK/build second" "${PIN[@]}" && parent_make "$WORK/build second" || exit 1
if [[ "$REUSED" != TRUE || -e "$WORK/build second/_deps" || "$PREFIX" != "$FIRST_PREFIX" ]]; then
    echo "check_fetched: FAILED: a second parent build tree did not reuse the library in $FIRST_PREFIX"
    exit 1
fi
if [[ "$PARENT_MLXC" != "$LIBRARY_MLXC" ]]; then
    echo "check_fetched: FAILED: the second parent build found mlx-c at $PARENT_MLXC, not $LIBRARY_MLXC"
    exit 1
fi

# ---- a source that moves: a repository of the scratch directory, built where it lies ----------------------
MOVING="$WORK/moving source"
cmake -E copy_directory "$STAGE" "$MOVING" || { echo "check_fetched: FAILED: no copy of the tree"; exit 1; }
# git in the scratch repository: an identity of its own, no signing, no hooks, whatever the user's settings are
sgit() {
    git -C "$MOVING" -c user.name=check_fetched -c user.email=check_fetched@localhost -c commit.gpgsign=false \
        -c core.hooksPath=/dev/null -c init.defaultBranch=main "$@"
}
sgit init -q && sgit add -A && sgit commit -q -m "the tree as it is" ||
    { echo "check_fetched: FAILED: no scratch repository of the tree"; exit 1; }
FIRST_COMMIT=$(sgit rev-parse HEAD)
TREE="$WORK/build moving"
MARK="$WORK/mark"
# mark: a file older than anything written from now on, by a second and more, since the make of macOS compares
# whole seconds: a build that follows another within the second sees nothing to link. touched PATH: PATH, or a
# file under it, was written since the mark (a directory's own time is not looked at: macOS's ranlib replaces the
# archive it reads)
mark() { touch "$MARK" && sleep 1; }
touched() { [[ -n "$(find "$1" -type f -newer "$MARK" 2>/dev/null)" ]]; }

parent_configure "$TREE" "-DPARENT_MLXF_SOURCE_DIR=$MOVING" && parent_make "$TREE" || exit 1
LIBRARY_BUILD="$(dirname "$PREFIX")/build"
if [[ "$COMMIT" != "$FIRST_COMMIT" || "$DIRTY" != FALSE ]]; then
    echo "check_fetched: FAILED: the package names commit '$COMMIT' (edits '$DIRTY'), not $FIRST_COMMIT without edits"
    exit 1
fi
said "a source directory" "), commit ${FIRST_COMMIT:0:12}" || exit 1
if [[ -e "$TREE/_deps" || ! -f "$LIBRARY_BUILD/CMakeCache.txt" || ! "$PREFIX/../../.." -ef "$WORK/cache" ]]; then
    echo "check_fetched: FAILED: the library's build tree and prefix of a source directory are not in the cache"
    exit 1
fi
if [[ "$PARENT_MLXC" != "$LIBRARY_MLXC" ]]; then
    echo "check_fetched: FAILED: the parent of a source directory found mlx-c at $PARENT_MLXC, not $LIBRARY_MLXC"
    exit 1
fi
untouched_source() {
    local changes
    changes=$(sgit --no-optional-locks status --porcelain --ignored) || return 1
    if [[ -n "$changes" ]]; then
        echo "$changes" | head -n 20
        echo "check_fetched: FAILED: $1 wrote into the source directory"
        return 1
    fi
}
untouched_source "the library's build" || exit 1
quiet_library "$(dirname "$PREFIX")/logs" || exit 1

# nothing changed: a build of the parent touches no file of the prefix and links nothing
mark
parent_make "$TREE" || exit 1
if touched "$PREFIX" || touched "$TREE/parent_program"; then
    find "$PREFIX" "$TREE/parent_program" -type f -newer "$MARK" | head -n 20
    echo "check_fetched: FAILED: a build with nothing changed in the source wrote the files above"
    exit 1
fi
untouched_source "a refresh" || exit 1

# an edited source, not committed: compiled, installed, linked and reported, with no configure of anything (the
# commit and the edits are read at the library's build)
EDITED=$(cd "$MOVING" && ls src/core/runtime/mlxf_*.f90 | grep -v -e _tester -e mlxf_version | head -n 1)
[[ -n "$EDITED" ]] || { echo "check_fetched: FAILED: no source under src/core/runtime to edit"; exit 1; }
printf '! an edit of the check\n' >> "$MOVING/$EDITED"
# rebuilt WHAT OBJECT: the library's build compiled OBJECT since the mark, installed the archive, and the parent
# linked its program again
rebuilt() {
    if [[ -z "$(find "$LIBRARY_BUILD" -name "$2" -newer "$MARK")" ]]; then
        echo "check_fetched: FAILED: after $1, the parent's build did not compile $2"
        return 1
    fi
    if ! touched "$PREFIX/lib/libmlxf.a" || ! touched "$TREE/parent_program"; then
        echo "check_fetched: FAILED: after $1, the library was not installed or the program not linked again"
        return 1
    fi
}
mark
parent_make "$TREE" || exit 1
rebuilt "an edit of a source" "$(basename "$EDITED").o" || exit 1
if touched "$PREFIX/include/mlxf/mlxf.mod"; then
    echo "check_fetched: FAILED: an edit that changes no interface rewrote the installed mlxf.mod (the parent would recompile)"
    exit 1
fi
said "an edited source" "), commit ${FIRST_COMMIT:0:12} with uncommitted edits" || exit 1
if ! grep -q '^set(mlxf_SOURCE_DIRTY "TRUE")$' "$PREFIX/lib/cmake/mlxf/mlxfSourceRecord.cmake"; then
    echo "check_fetched: FAILED: the installed package does not record the uncommitted edits"
    exit 1
fi

# a new source file, as a pull brings: the library's build finds it and compiles it
cat > "$MOVING/src/core/runtime/mlxf_check_fetched_added.f90" <<'FORTRAN'
!@descr: a source file the fetched check adds to a source that moves
module mlxf_check_fetched_added
implicit none
public :: check_fetched_added
private

contains

    pure integer function check_fetched_added()
        check_fetched_added = 1
    end function check_fetched_added

end module mlxf_check_fetched_added
FORTRAN
mark
parent_make "$TREE" || exit 1
rebuilt "a new source file" mlxf_check_fetched_added.f90.o || exit 1

# the edits committed: the new commit is the one named
sgit add -A && sgit commit -q -m "an edit and a new source" ||
    { echo "check_fetched: FAILED: no second commit in the scratch repository"; exit 1; }
SECOND_COMMIT=$(sgit rev-parse HEAD)
mark
parent_make "$TREE" || exit 1
rebuilt "a commit" mlxf_version.f90.o || exit 1
said "a new commit" "), commit ${SECOND_COMMIT:0:12}" || exit 1
untouched_source "the builds after the edits" || exit 1

# a second build tree from nothing: the library's build tree in the cache is current
mark
parent_configure "$WORK/build moving second" "-DPARENT_MLXF_SOURCE_DIR=$MOVING" &&
    parent_make "$WORK/build moving second" || exit 1
if [[ "$REUSED" != TRUE || "$COMMIT" != "$SECOND_COMMIT" || "$DIRTY" != FALSE ]] || touched "$PREFIX"; then
    find "$PREFIX" -type f -newer "$MARK" | head -n 20
    echo "check_fetched: FAILED: a second parent build tree of the source directory built the library again," \
        "or names commit '$COMMIT' (edits '$DIRTY') and not $SECOND_COMMIT"
    exit 1
fi
said "a second build tree" "), commit ${SECOND_COMMIT:0:12}" || exit 1

echo "check_fetched: passed (a pinned archive: extracted, built with MLXF_DEPS_ROOT=$DEPS and installed at the" \
    "parent's configure, source untouched, mlx-c ${LIBRARY_MLXC%/share/cmake/MLXC} found through the package, the" \
    "program ran, a second build tree reused the cache; a source that moves: built where it lies and named by its" \
    "commit, nothing rebuilt when nothing changed, an edit and then a new file compiled and linked at the parent's" \
    "build and reported as uncommitted, the new commit named, a second build tree built nothing)"
