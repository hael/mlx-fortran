#!/bin/bash
# scripts/build_mlx_deps.sh -- build MLX and mlx-c as shared libraries into .deps/install from the pinned refs.
#
#   scripts/build_mlx_deps.sh [--cpu-only | --cuda [--cuda-arch LIST]] [--jobs N] [mlx=<clone|archive>]
#                             [mlxc=<clone|archive>] [mlx_ref=<tag>] [mlxc_ref=<ref>] [prefix=<dir>] [work=<dir>]
#                             [deps=<dir>] [python=<interpreter>] [cudnn=<dir>] [host_cxx=<g++>]
#   scripts/build_mlx_deps.sh --check-metal    # check the compiler without fetching or building
#
# The configure runs it by itself when a checkout holds no mlx-c (cmake/BuildMLX.cmake, which fetches the
# archives); by hand it rebuilds a prefix. It takes the pinned refs from clones (git archive: read, never checked
# out or changed) or from GitHub's archives of the refs, builds them with Apple's clang, and installs both under
# one prefix that cmake/Dependencies.cmake searches. Homebrew's mlx-c (brew install mlx-c) is the alternative.
#   mlx=      clone of ml-explore/mlx   or the archive of its tag    mlx_ref=   tag (default v0.32.5)
#   mlxc=     clone of ml-explore/mlx-c or a commit archive        mlxc_ref=  source commit (package 0.8.0)
#             defaults: ~/src/mlx and ~/src/mlx-c where they are clones, else the archives the configure fetched,
#             <deps>/downloads/mlx-<version>.tar.gz and mlx-c-<commit>.tar.gz
#             (https://github.com/ml-explore/<repo>/archive/<ref>.tar.gz; the header's commit is recorded)
#   deps=     the dependency directory (default <repo>/.deps; the configure passes its MLXF_DEPS_ROOT, which a
#             build that fetched the library points outside the extracted source): where the fetched archives and
#             the defaults of prefix= and work= lie, and whose prefixes install, install-cuda and install-cpu hold
#             one build each (below)
#   python=   Python 3.7 or newer (CMake passes its interpreter, otherwise selected on PATH)
#   prefix=   install prefix (default <deps>/install; with --cpu-only <deps>/install-cpu)
#   work=     scratch directory, removed and made anew by every run (default <deps>/work; with --cpu-only
#             <deps>/work-cpu); a named one is new, empty or an earlier run's, and holds nothing of the
#             build's (the prefix, the dependency directory, the checkout, a source) nor the home directory, else
#             the run is refused
#   --jobs    the build's job count (default CMAKE_BUILD_PARALLEL_LEVEL, CMake's variable, else the CPUs)
# Its settings are these arguments and options: it reads no environment variable of its own, an unknown argument
# is an error, and a relative path is taken from the current directory. The variables it reads belong to others
# and are named where they act: CUDA_HOME and CUDA_PATH (NVIDIA's), LD_LIBRARY_PATH (the loader's), MODULEPATH,
# MODULES_CMD and LMOD_CMD (the site's module system's), CMAKE_BUILD_PARALLEL_LEVEL and CMAKE_INCLUDE_PATH (CMake's).
# --cpu-only builds MLX without the Metal backend (MLX_BUILD_METAL=OFF): no Xcode, no GPU; it allocates on the CPU.
# The pinned mlx-c commit still reports 0.8.0. Use its source ref to select the attention ABI. The MLX configure step
# fetches its own dependencies (metal-cpp, json, fmt) and needs the network, and the Metal toolchain unless
# --cpu-only.
# On Linux MLX is built CPU-only (--cpu-only is implied) with GCC (gcc and g++ on PATH), the libraries find each
# other through $ORIGIN, and MLX needs BLAS, LAPACK and LAPACKE's headers (Ubuntu: liblapacke-dev and either
# libopenblas-dev or libblas-dev and liblapack-dev).
# --cuda (Linux) builds MLX with its CUDA backend into <deps>/install-cuda (work: <deps>/work-cuda), MLX and
# mlx-c with nvcc's host compiler:
#   CUDA_HOME    NVIDIA's variable: the toolkit, 12.8 or newer up to 13.x but not 13.1 (MLX 0.32.5 refuses it); unset: CUDA_PATH
#                (NVIDIA's too), then the toolkit of the nvcc on PATH (a loaded module), then /usr/local/cuda,
#                then the site's (below)
#   cudnn=       cuDNN 9 for that CUDA (include/, lib/), passed to MLX and mlx-c; not given: the one whose library
#                directory is on LD_LIBRARY_PATH (the loader's variable, as a loaded module sets it), then the
#                system's, then the site's
#                The site's, with no module loaded and nothing named: the newest toolkit this build takes and the
#                newest cuDNN 9, one named for that CUDA (9.14.0-cuda13) before one without a name, among
#                - the site's modules cuda/<version> and cudnn/<version>: the module files under MODULEPATH (the
#                  module system's variable) are read for the directories they name, and the module is asked what
#                  it adds to PATH and the loader's path (the shell's module function, else MODULES_CMD of
#                  Environment Modules or LMOD_CMD of Lmod); nothing stays loaded
#                - <root>/cuda/<version> and <root>/cudnn/<version>, where a tool the shell already has sits at
#                  <root>/<tool>/<version>/bin (a compiler at /apps/gcc/15.2.0/bin)
#                What was found is printed, and a refusal says what was looked at
#   host_cxx=    the host compiler, a g++ (default: the newest g++-N or g++ nvcc accepts, the limit the toolkit's
#                crt/host_config.h names: GCC 14 for 12.8 and 12.9, 15 for 13.0 and 13.2); the gcc beside it compiles
#                their C
#   --cuda-arch  MLX_CUDA_ARCHITECTURES, 100a (B200), 120a (RTX-class Blackwell) or '100a;120a'; default the GPU's
#                own, required where nvidia-smi lists no GPU
# It stops before configuring when a 12.x toolkit's crt/math_functions.h clashes with glibc 2.41 or newer (the fix
# is in its message; the toolkit is never edited). libmlx.so finds the toolkit's and cuDNN's libraries through its
# run path, with the driver and possibly BLAS from the system. Without a driver the prefix is build-only: a
# link takes libcuda.so.1 from <prefix>/cuda-stub, the toolkit's stub (mlx-fortran: -DMLXF_CUDA_STUB_DIR=<that>).
# At run time MLX compiles kernels with NVRTC, which reads the toolkit's headers from <prefix>/../nvidia/<cu13, or
# cuda_runtime for CUDA 12>/include, then from CUDA_HOME (MLX's variable) or /usr/local/cuda, and opens
# libnvrtc-builtins by name, which the libraries' run path does not serve. mlx-fortran's configure provides both for
# every program that links it (cmake/Dependencies.cmake: a link to the toolkit's headers at the first place, the
# builtins as a needed library). Another consumer of this prefix sets CUDA_HOME and puts the toolkit's library
# directory (the record's run-time line names it) on LD_LIBRARY_PATH (or in ld.so.conf).
# On a distribution that keeps OpenBLAS's lapacke.h and cblas.h in /usr/include/openblas (Red Hat's family), where
# MLX's configure does not look, that directory is added to CMAKE_INCLUDE_PATH (CMake's variable) for the build.
# mlxf_deps.txt records the toolkit, cuDNN, compiler, architectures, glibc and the driver.
# <prefix>/mlxf_deps.txt is the record of every build, written last: the two tags with their commits, the backend
# and the recipe (RECIPE below). The configure reads it in the checkout's own prefixes (<deps>/install*): one that
# holds another pair, another backend or another recipe than the checkout's is built again (cmake/BuildMLX.cmake).
# So a prefix under <deps> holds the pinned pair and nothing else: what an earlier build left there is removed
# when the new MLX is ready to be installed, and a build of other tags to keep goes to a prefix= elsewhere.
# The attention line records the argument count of the installed prototype.
# MLX's tree is the tag's with the patches of the tag applied: every scripts/patches/mlx-<tag>-*.patch, in the order
# of their names, with git apply (no fuzz: a patch that does not apply whole stops the build). The record's line
# "patches" names each with its SHA-256, or says none (another mlx_ref= has no patch of its name).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/mlxf_build_jobs.sh"
source "$ROOT/scripts/mlxf_python.sh"
usage() { sed -n '4,7p' "$0" >&2; exit 1; }

# Match SIMPLE's metal_developer_dir. Keep the selection local to this process and
# its children, including MLX's configure and the commands that compile its shaders.
mlxf_check_metal() {
    local xcode=/Applications/Xcode.app/Contents/Developer
    if [[ -z "${DEVELOPER_DIR:-}" && -d "$xcode" ]] &&
            [[ "$(xcode-select -p 2>/dev/null)" == /Library/Developer/CommandLineTools ]]; then
        export DEVELOPER_DIR="$xcode"
        echo "Using $xcode for Metal"
    fi
    xcrun -sdk macosx metal --version >/dev/null || {
        echo "Check the Xcode selected by DEVELOPER_DIR or xcode-select and install Metal Toolchain in Xcode > Settings > Components." >&2
        return 1
    }
}
if [[ $# -eq 1 && $1 == --check-metal ]]; then
    mlxf_check_metal
    exit 0
fi

# the pinned pair: CMakeLists.txt and the CI name the same refs (rule mlxpin)
MLX_TAG=v0.32.5
MLXC_REF=3a6834635226a4c3d72135ade8a5cbc8fd2cfd76
# the recipe: raised by one in the change that makes this script build something else into a prefix (a flag of
# MLX's or mlx-c's configure, the run path, what is installed, a patch of MLX's source), so that every checkout's
# prefix is built again
RECIPE=3
PINNED_PAIR="$MLX_TAG $MLXC_REF"
JOBS=""
CPU_ONLY=0
CUDA=0
CUDA_ARCH=""
MLX_SOURCE=""
MLXC_SOURCE=""
DEPS=""
PY=""
PREFIX=""
WORK=""
CUDNN=""
HOST_CXX=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --jobs|-j)
            [[ $# -ge 2 ]] || { echo "build_mlx_deps.sh: --jobs requires a positive integer" >&2; exit 1; }
            shift; JOBS="$1" ;;
        --jobs=*) JOBS="${1#*=}" ;;
        --cpu-only) CPU_ONLY=1 ;;
        --cuda) CUDA=1 ;;
        --cuda-arch)
            [[ $# -ge 2 ]] || { echo "build_mlx_deps.sh: --cuda-arch requires a list of architectures (100a, '100a;120a')" >&2; exit 1; }
            shift; CUDA_ARCH="$1" ;;
        --cuda-arch=*) CUDA_ARCH="${1#*=}" ;;
        -h|--help) sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d'; exit 0 ;;
        mlx=?*) MLX_SOURCE="${1#*=}" ;;
        mlxc=?*) MLXC_SOURCE="${1#*=}" ;;
        mlx_ref=?*) MLX_TAG="${1#*=}" ;;
        mlxc_ref=?*) MLXC_REF="${1#*=}" ;;
        deps=?*) DEPS="${1#*=}" ;;
        python=?*) PY="${1#*=}" ;;
        prefix=?*) PREFIX="${1#*=}" ;;
        work=?*) WORK="${1#*=}" ;;
        cudnn=?*) CUDNN="${1#*=}" ;;
        host_cxx=?*) HOST_CXX="${1#*=}" ;;
        mlx=|mlxc=|mlx_ref=|mlxc_ref=|deps=|python=|prefix=|work=|cudnn=|host_cxx=)
            echo "build_mlx_deps.sh: $1 names nothing" >&2; usage ;;
        *) echo "build_mlx_deps.sh: unknown argument: $1" >&2; usage ;;
    esac
    shift
done
JOBS=$(mlxf_build_jobs "$JOBS")
if [[ $CUDA -eq 1 && $CPU_ONLY -eq 1 ]]; then
    echo "build_mlx_deps.sh: --cuda and --cpu-only exclude each other" >&2; exit 1
fi
if [[ $CUDA -eq 0 && -n "$CUDA_ARCH" ]]; then
    echo "build_mlx_deps.sh: --cuda-arch needs --cuda" >&2; exit 1
fi
if [[ $CUDA -eq 0 && -n "$CUDNN$HOST_CXX" ]]; then
    echo "build_mlx_deps.sh: cudnn= and host_cxx= need --cuda" >&2; exit 1
fi
for ref in "$MLX_TAG" "$MLXC_REF"; do
    [[ "$ref" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]] || {
        echo "build_mlx_deps.sh: $ref is not a tag (mlx_ref=, mlxc_ref=)" >&2; exit 1; }
done
OS="$(uname -s)"
case "$OS" in
    Darwin) ;;
    Linux) CPU_ONLY=1 ;;
    *) echo "build_mlx_deps.sh: macOS or Linux only (this is $OS)" >&2; exit 1 ;;
esac
if [[ $CUDA -eq 1 ]]; then
    [[ $OS == Linux ]] || { echo "build_mlx_deps.sh: --cuda is for Linux (MLX's CUDA backend); on macOS MLX runs on Metal" >&2; exit 1; }
    CPU_ONLY=0
fi
# absolute PATH: a relative path is the caller's, taken from the current directory; no trailing slash
absolute() {
    local p="$1"
    [[ "$p" == /* ]] || p="$PWD/$p"
    while [[ "$p" == */ && "$p" != / ]]; do p="${p%/}"; done
    echo "$p"
}
# the dependency directory: the checkout's .deps unless the caller (the configure of a fetched library) names one
[[ -n "$DEPS" ]] || DEPS="$ROOT/.deps"
DEPS="$(absolute "$DEPS")"
# default_source NAME REF: the clone ~/src/NAME where it is one, else the archive the configure fetched
default_source() {
    if git -C "$HOME/src/$1" rev-parse --git-dir >/dev/null 2>&1; then
        echo "$HOME/src/$1"
    else
        echo "$DEPS/downloads/$1-${2#v}.tar.gz"
    fi
}
[[ -n "$MLX_SOURCE" ]] || MLX_SOURCE="$(default_source mlx "$MLX_TAG")"
[[ -n "$MLXC_SOURCE" ]] || MLXC_SOURCE="$(default_source mlx-c "$MLXC_REF")"
MLX_SOURCE="$(absolute "$MLX_SOURCE")"
MLXC_SOURCE="$(absolute "$MLXC_SOURCE")"
if [[ $CUDA -eq 1 ]]; then
    KIND=-cuda
    METAL=OFF
elif [[ $CPU_ONLY -eq 1 ]]; then
    KIND=-cpu
    METAL=OFF
else
    KIND=""
    METAL=ON
fi
[[ -n "$PREFIX" ]] || PREFIX="$DEPS/install$KIND"
WORK_NAMED=1
[[ -n "$WORK" ]] || { WORK="$DEPS/work$KIND"; WORK_NAMED=0; }
PREFIX="$(absolute "$PREFIX")"
WORK="$(absolute "$WORK")"
# physical PATH: an existing path without links and dots; anything else as it is
physical() {
    if [[ -d "$1" ]]; then
        (cd "$1" && pwd -P)
    elif [[ -e "$1" && -d "$(dirname "$1")" ]]; then
        echo "$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"
    else
        echo "$1"
    fi
}
# the scratch directory is removed below: never one that holds something else of the build or the user's, and a
# named one that exists only when an earlier run made it (WORK_MARK inside) or it is empty
WORK_MARK=.mlxf_deps_work
WORK="$(physical "$WORK")"
for held in "$PREFIX" "$DEPS" "$ROOT" "$HOME" "$MLX_SOURCE" "$MLXC_SOURCE"; do
    case "$(physical "$held")/" in
        "${WORK%/}"/*)
            echo "build_mlx_deps.sh: work=$WORK holds $held and a run removes it: name a directory of its own" >&2
            exit 1 ;;
    esac
done
if [[ $WORK_NAMED -eq 1 && -e "$WORK" && ! -f "$WORK/$WORK_MARK" ]]; then
    if [[ ! -d "$WORK" || -n "$(ls -A "$WORK")" ]]; then
        echo "build_mlx_deps.sh: work=$WORK exists and is not a scratch directory of this script (no $WORK_MARK" \
            "in it): a run removes it, so name a new directory or an empty one" >&2
        exit 1
    fi
fi

if [[ $METAL == ON ]]; then
    mlxf_check_metal
fi
for src in "$MLX_SOURCE" "$MLXC_SOURCE"; do
    [[ -f "$src" ]] && continue
    git -C "$src" rev-parse --git-dir >/dev/null 2>&1 || {
        echo "build_mlx_deps.sh: $src is neither a git clone nor an archive of the ref: a build of the checkout" \
            "fetches the archives by itself (./compile_clean.sh); by hand, name them with mlx= and mlxc=" >&2
        exit 1; }
done

# Resolve the interpreter before the CUDA toolkit changes PATH.
PY=$(mlxf_python "$PY")
PY=$(command -v "$PY")

# extract_source SRC REF NAME: the tree of REF as $WORK/NAME, its commit in COMMIT; from a clone (git archive) or
# from GitHub's archive (top directory NAME-<commit or tag without v>, the commit in its pax header)
extract_source() {
    local src="$1" ref="$2" name="$3" top commit
    if [[ -f "$src" ]]; then
        read -r top commit < <("$PY" -I -c 'import sys, tarfile
try:
    t = tarfile.open(sys.argv[1])
    print(t.next().name.split("/")[0], t.pax_headers.get("comment", "-"))
except Exception:
    print("- -")' "$src")
        [[ "$top" == "$name-${ref#v}" && "$commit" =~ ^[0-9a-f]{40}$ ]] || {
            echo "build_mlx_deps.sh: $src is not GitHub's archive of $name $ref" \
                "(top directory $top, commit $commit)" >&2
            exit 1; }
        if [[ "$ref" =~ ^[0-9a-f]{40}$ && "$ref" != "$commit" ]]; then
            die "$name archive has commit $commit, expected $ref"
        fi
        mkdir -p "$WORK/$name"
        tar -xzf "$src" -C "$WORK/$name" --strip-components=1
    else
        git -C "$src" archive --prefix="$name/" "$ref" | tar -x -C "$WORK"
        commit=$(git -C "$src" rev-parse "$ref^{commit}")
    fi
    COMMIT="$commit"
}

die() { echo "build_mlx_deps.sh: $*" >&2; exit 1; }

# apply_patches NAME REF: the patches of tag REF (scripts/patches/NAME-REF-*.patch) applied to $WORK/NAME in the
# order of their names; PATCHES is the record's line. git looks for no repository above the tree (its
# GIT_CEILING_DIRECTORIES), where it would take the paths as the checkout's and skip them without a word; and each
# patch is then shown to be in the tree, by reversing it as a check
apply_patches() {
    local name="$1" ref="$2" patch sum list=""
    for patch in "$ROOT/scripts/patches/$name-$ref"-*.patch; do
        [[ -f "$patch" ]] || continue
        command -v git >/dev/null 2>&1 || die "no git to apply $patch with"
        GIT_CEILING_DIRECTORIES="$WORK" git -C "$WORK/$name" apply --whitespace=nowarn "$patch" ||
            die "$patch does not apply to $name $ref: nothing is built"
        GIT_CEILING_DIRECTORIES="$WORK" git -C "$WORK/$name" apply --check --reverse "$patch" ||
            die "$patch left $name $ref as it was: nothing is built"
        sum=$("$PY" -I -c 'import hashlib, sys
print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$patch")
        list="$list${list:+, }$(basename "$patch") $sum"
    done
    PATCHES="${list:-none}"
}

# gcc_major CXX: the major version of a GCC driver (fails for anything else)
# cuda_takes V: whether a --cuda build takes CUDA release V (major.minor): 12.8 or newer up to 13.x, but not 13.1,
# which MLX 0.32.5's configure refuses (it takes 13.2 and later again)
cuda_takes() {
    local major="${1%%.*}" minor="${1#*.}"
    [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ ]] || return 1
    (( (major == 12 && minor >= 8) || (major == 13 && minor != 1) ))
}

# cuda_rank V: release V as one number for picking the newest (13.2 is 1302)
cuda_rank() {
    echo $(( ${1%%.*} * 100 + ${1#*.} ))
}

# nvcc_gcc_max ROOT: the newest GCC the toolkit's nvcc accepts, as its crt/host_config.h says ("gcc versions later
# than N are not supported"); fails when no header says it
nvcc_gcc_max() {
    local h n
    for h in "$1/include/crt/host_config.h" "$1"/targets/*/include/crt/host_config.h; do
        [[ -f "$h" ]] || continue
        n="$(sed -n 's/.*gcc versions later than \([0-9][0-9]*\) are not supported.*/\1/p' "$h" | head -n 1)"
        [[ -n "$n" ]] || continue
        echo "$n"
        return 0
    done
    return 1
}

# cuda_lib_dir ROOT: the toolkit's library directory, the first of lib64 (NVIDIA's installer), targets/<arch>/lib (a
# copy without the installer's links, as a site's module may be) and lib (conda-forge's) that holds libcudart.so
cuda_lib_dir() {
    local d
    for d in "$1/lib64" "$1"/targets/*/lib "$1/lib"; do
        if [[ -e "$d/libcudart.so" ]]; then
            echo "$d"
            return 0
        fi
    done
    return 1
}

gcc_major() {
    local v
    v=$("$1" -dumpfullversion 2>/dev/null) || return 1
    v="${v%%.*}"
    [[ "$v" =~ ^[0-9]+$ ]] || return 1
    echo "$v"
}

# site_roots: the roots of a site that keeps its software as <root>/<name>/<version>, one per line. A root is read
# from the tools the shell already has: an entry <root>/<tool>/<version>/(bin|lib|lib64) of PATH or of the loader's
# path names <root> (a compiler at /apps/gcc/15.2.0/bin names /apps). An entry is read as it is written, without
# the slash a module file may leave at its end, and as the file system resolves it, so that a link to such a
# directory names its root too; nothing else is assumed about a site.
site_roots() {
    local d p root entries seen=":"
    IFS=: read -r -a entries <<< "${PATH:-}:${LD_LIBRARY_PATH:-}"
    for d in ${entries[@]+"${entries[@]}"}; do
        if [[ "$d" != /* || ! -d "$d" ]]; then continue; fi
        while [[ "$d" == */ && "$d" != / ]]; do d="${d%/}"; done
        for p in "$d" "$(cd "$d" 2>/dev/null && pwd -P)"; do
            case "$p" in
                /*/bin|/*/lib|/*/lib64) ;;
                *) continue ;;
            esac
            root="$(dirname "$(dirname "$(dirname "$p")")")"
            if [[ "$root" == / || "$seen" == *":$root:"* ]]; then continue; fi
            seen="$seen$root:"
            echo "$root"
        done
    done
}

# site_versions NAME: the directories <root>/NAME/<version> under the site's roots, one per line
site_versions() {
    local root v
    while read -r root; do
        for v in "$root/$1"/*/; do
            if [[ -d "$v" ]]; then echo "${v%/}"; fi
        done
    done < <(site_roots)
}

# module_adds MODULE: the entries a module of the site adds to PATH and to the loader's path, one per line, read in
# a shell of its own that loads it (the shell's module function, else the command of Environment Modules or of
# Lmod); nothing where the shell has no module system or the load fails, and nothing stays loaded here
module_adds() {
    (
        set +eu
        before=":${PATH:-}:${LD_LIBRARY_PATH:-}:"
        if declare -F module > /dev/null; then
            module load "$1" > /dev/null 2>&1
        elif [[ -x "${MODULES_CMD:-}" ]]; then
            eval "$("$MODULES_CMD" bash load "$1" 2> /dev/null)" > /dev/null 2>&1
        elif [[ -x "${LMOD_CMD:-}" ]]; then
            eval "$("$LMOD_CMD" bash load "$1" 2> /dev/null)" > /dev/null 2>&1
        else
            exit 0
        fi
        IFS=: read -r -a after <<< "${PATH:-}:${LD_LIBRARY_PATH:-}"
        for d in "${after[@]}"; do
            if [[ -n "$d" && "$before" != *":$d:"* ]]; then echo "$d"; fi
        done
    ) < /dev/null 2> /dev/null || true
}

# site_candidates NAME PROBE: where the site keeps NAME (cuda, cudnn), a line "<label>|<directory>|<how found>" each,
# the directories holding PROBE (bin/nvcc, include/cudnn_version.h), each once. First the site's modules
# NAME/<version>, the files of that name under MODULEPATH (the module system's variable): every absolute path the
# module file names and every entry the module adds to PATH and the loader's path, with its parent (a module names
# <directory>/bin and <directory>/lib64); the label is the module's version, and a module that leads to no such
# directory gives a line without one. Then <root>/NAME/<version> under the site's roots, whatever they hold, the
# label the directory's name.
site_candidates() {
    local name="$1" probe="$2" d f m t c found dirs taken=":"
    IFS=: read -r -a dirs <<< "${MODULEPATH:-}"
    for d in ${dirs[@]+"${dirs[@]}"}; do
        for f in "$d/$name"/*; do
            if [[ ! -f "$f" || ! -r "$f" ]]; then continue; fi
            m="${f##*/}"
            m="${m%.lua}"
            found=0
            while read -r t; do
                while [[ "$t" == */ && "$t" != / ]]; do t="${t%/}"; done
                for c in "$t" "$(dirname "$t")"; do
                    if [[ ! -e "$c/$probe" ]]; then continue; fi
                    found=1
                    if [[ "$taken" == *":$c:"* ]]; then continue; fi
                    taken="$taken$c:"
                    echo "$m|$c|the site's module $name/$m"
                done
            done < <(grep -oE '/[A-Za-z0-9._+/-]+' "$f" 2> /dev/null || true; module_adds "$name/$m")
            if [[ $found -eq 0 ]]; then echo "$m||the site's module $name/$m"; fi
        done
    done
    while read -r d; do
        if [[ "$taken" == *":$d:"* ]]; then continue; fi
        taken="$taken$d:"
        echo "${d##*/}|$d|<root>/$name/<version> beside the tools on PATH"
    done < <(site_versions "$name")
}

# site_looked NAME SEEN: for a refusal, what the search of the site saw: the module path, the roots, and SEEN, a
# line for everything that was not taken with the reason
site_looked() {
    local roots
    roots="$(site_roots | tr '\n' ' ')"
    echo "build_mlx_deps.sh: the site's $1 was looked for in the modules $1/<version> under MODULEPATH" \
        "(${MODULEPATH:-not set: this shell has no module system}) and as <root>/$1/<version> under the roots read" \
        "from PATH and LD_LIBRARY_PATH (${roots:-none: no entry has the form <root>/<tool>/<version>/bin}).${2:+ Not taken:$2}" >&2
}

# cuda_setup: what a --cuda build takes from the system, checked before anything is configured or removed: the
# toolkit (CUDA_HOME, CUDA_VERSION, NVCC_LINE), the host compilers (HOST_CXX, HOST_CC), glibc against the toolkit's
# math header (GLIBC), cuDNN (CUDNN_ARGS, CUDNN_LINE), the architectures (ARCH_ARGS, ARCH_LINE), the driver (DRIVER:
# 1 when libcuda.so.1 loads), the toolkit's library directory (CUDA_LIB) and the run path of the installed libraries
# (RUNPATH)
cuda_setup() {
    local gcc_max c major best=-1 asked="$HOST_CXX" hdr decl clash="" minor inc="" lib d dirs re='^[0-9]+[a-z]?(;[0-9]+[a-z]?)*$'
    local v from="CUDA_HOME" named="" other="" searched=0 seen="" label how
    local fix='s/^(extern .*[[:space:]](rsqrtf?|sinpif?|cospif?)\((double|float) x\));/\1 noexcept (true);/'
    if [[ -z "${CUDA_HOME:-}" ]]; then
        CUDA_HOME="${CUDA_PATH:-}"
        from="CUDA_PATH"
        if [[ -z "$CUDA_HOME" ]] && c="$(command -v nvcc 2>/dev/null)"; then
            CUDA_HOME="$(cd "$(dirname "$c")/.." && pwd -P)"
            from="the nvcc on PATH"
        fi
        if [[ -z "$CUDA_HOME" && ! -x /usr/local/cuda/bin/nvcc ]]; then
            # the site's: the newest release this build takes (cuda_takes; compared by cuda_rank).
            # Every nvcc there is asked, an old one too: it gets no input (the list of candidates is this loop's)
            # and one that fails is passed over
            searched=1
            while IFS='|' read -r label d how; do
                if [[ -z "$d" ]]; then
                    seen="$seen"$'\n'"    $how: leads to no directory with bin/nvcc"
                    continue
                fi
                if [[ ! -x "$d/bin/nvcc" ]]; then
                    seen="$seen"$'\n'"    $d: no bin/nvcc"
                    continue
                fi
                v="$("$d/bin/nvcc" --version < /dev/null 2>/dev/null \
                    | sed -n 's/.*release \([0-9][0-9]*\.[0-9][0-9]*\),.*/\1/p' | head -n 1 || true)"
                if [[ -z "$v" ]]; then
                    seen="$seen"$'\n'"    $d: its nvcc names no release"
                    continue
                fi
                if ! cuda_takes "$v"; then
                    seen="$seen"$'\n'"    $d: CUDA $v, not one this build takes"
                    continue
                fi
                if [[ $(cuda_rank "$v") -gt $best ]]; then
                    best=$(cuda_rank "$v")
                    CUDA_HOME="$d"
                    from="$how; CUDA_HOME names another"
                fi
            done < <(site_candidates cuda bin/nvcc)
            best=-1
        fi
        if [[ -z "$CUDA_HOME" ]]; then
            CUDA_HOME=/usr/local/cuda
            from="the default place"
        fi
    fi
    if [[ ! -x "$CUDA_HOME/bin/nvcc" ]]; then
        if [[ $searched -eq 1 ]]; then site_looked cuda "$seen"; fi
        die "no CUDA toolkit found (no nvcc in $CUDA_HOME/bin; looked at CUDA_HOME," \
            "CUDA_PATH, the nvcc on PATH, /usr/local/cuda, the site's modules cuda/<version> and" \
            "<root>/cuda/<version> beside the tools on PATH): load the site's CUDA module or set CUDA_HOME to the" \
            "toolkit (12.8 or newer up to 13.x, not 13.1)"
    fi
    CUDA_HOME="$(cd "$CUDA_HOME" && pwd -P)"
    echo "build_mlx_deps.sh: CUDA toolkit $CUDA_HOME ($from)"
    NVCC_LINE="$("$CUDA_HOME/bin/nvcc" --version | grep 'release' || true)"
    CUDA_VERSION="$(sed -n 's/.*release \([0-9][0-9]*\.[0-9][0-9]*\),.*/\1/p' <<< "$NVCC_LINE")"
    cuda_takes "$CUDA_VERSION" || die "CUDA ${CUDA_VERSION:-of unknown version} in $CUDA_HOME: --cuda takes 12.8 or" \
        "newer up to 13.x, not 13.1 (Blackwell needs 12.8 or newer; MLX 0.32.5 refuses 13.1)"
    gcc_max="$(nvcc_gcc_max "$CUDA_HOME")" || die "CUDA $CUDA_VERSION in $CUDA_HOME: no crt/host_config.h names" \
        "the newest GCC its nvcc accepts"
    if [[ -n "$asked" ]]; then
        command -v "$asked" >/dev/null 2>&1 || die "host_cxx=$asked: not found"
        major=$(gcc_major "$asked") || die "host_cxx=$asked: not a GCC driver (g++ or g++-N)"
        [[ $major -le $gcc_max ]] || die "host_cxx=$asked is GCC $major; nvcc $CUDA_VERSION accepts GCC $gcc_max at most"
    else
        for c in $(compgen -c g++- | grep -E '^g\+\+-[0-9]+$' | sort -u) g++; do
            command -v "$c" >/dev/null 2>&1 || continue
            major=$(gcc_major "$c") || continue
            if [[ $major -le $gcc_max && $major -gt $best ]]; then
                best=$major
                HOST_CXX="$c"
            fi
        done
        [[ -n "$HOST_CXX" ]] || die "no g++ of GCC $gcc_max or older for nvcc $CUDA_VERSION: install one" \
            "(Ubuntu: g++-$gcc_max) or name it with host_cxx="
    fi
    case "$HOST_CXX" in
        *g++*) ;;
        *) die "host_cxx=$HOST_CXX: name a GCC driver (g++ or g++-N)" ;;
    esac
    # absolute paths: the toolkit's bin/ goes first on PATH later
    HOST_CXX="$(command -v "$HOST_CXX")"
    HOST_CC="${HOST_CXX%g++*}gcc${HOST_CXX##*g++}"
    [[ -x "$HOST_CC" ]] || die "no $HOST_CC beside $HOST_CXX (it compiles MLX's and mlx-c's C)"
    # glibc 2.41 declares cospi, sinpi, rsqrt and their f forms noexcept; CUDA 12.x's math header does not, and nvcc
    # then fails on every file (CUDA 13.0 has the fix)
    GLIBC="$(getconf GNU_LIBC_VERSION 2>/dev/null | sed 's/^glibc //' || true)"
    minor="${GLIBC#2.}"
    minor="${minor%%.*}"
    if [[ $CUDA_VERSION == 12.* && ${GLIBC%%.*} == 2 && "$minor" =~ ^[0-9]+$ && $minor -ge 41 ]]; then
        hdr="$CUDA_HOME/include/crt/math_functions.h"
        [[ -f "$hdr" ]] || die "no $hdr in the toolkit"
        for decl in rsqrt rsqrtf sinpi sinpif cospi cospif; do
            grep -Eq "[[:space:]]$decl\((double|float) x\);" "$hdr" && clash="$clash $decl"
        done
        if [[ -n "$clash" ]]; then
            {
                echo "build_mlx_deps.sh: CUDA $CUDA_VERSION's crt/math_functions.h declares$clash without noexcept,"
                echo "which glibc $GLIBC declares noexcept: nvcc fails on every file. The fix, once, by the toolkit's"
                echo "owner (the original kept as math_functions.h.orig):"
                echo "    sed -i.orig -E '$fix' $hdr"
                echo "or CUDA 13.0, which declares them so. This script never edits the toolkit."
            } >&2
            exit 1
        fi
    fi
    if [[ -z "$CUDNN" ]]; then
        # a site's cuDNN module: the library directory it put on the loader's path (LD_LIBRARY_PATH, the loader's
        # variable), under a root with the header
        IFS=: read -r -a dirs <<< "${LD_LIBRARY_PATH:-}"
        for d in ${dirs[@]+"${dirs[@]}"}; do
            if [[ -e "$d/libcudnn.so.9" && -f "$d/../include/cudnn_version.h" ]]; then
                CUDNN="$(cd "$d/.." && pwd -P)"
                break
            fi
        done
    fi
    if [[ -z "$CUDNN" ]]; then
        for d in "$CUDA_HOME/include" /usr/include "/usr/include/$(uname -m)-linux-gnu"; do
            if [[ -f "$d/cudnn_version.h" ]]; then inc="$d"; break; fi
        done
        if [[ -z "$inc" ]]; then
            # the site's: cuDNN 9, one named for this CUDA (9.14.0-cuda13) before one whose name says no CUDA, the
            # newest of them; one named for another CUDA is not taken
            searched=2
            seen=""
            while IFS='|' read -r label d how; do
                if [[ -z "$d" ]]; then
                    seen="$seen"$'\n'"    $how: leads to no directory with include/cudnn_version.h"
                elif [[ ! -f "$d/include/cudnn_version.h" ]] || [[ ! -d "$d/lib" && ! -d "$d/lib64" ]]; then
                    seen="$seen"$'\n'"    $d: no include/cudnn_version.h with lib/"
                elif ! grep -Eq '^#define CUDNN_MAJOR +9[[:space:]]*$' "$d/include/cudnn_version.h"; then
                    seen="$seen"$'\n'"    $d: not cuDNN 9"
                else
                    case "$label" in
                        *cuda"${CUDA_VERSION%%.*}"*) named="$named$d|$how"$'\n' ;;
                        *cuda[0-9]*) seen="$seen"$'\n'"    $d: named for another CUDA than ${CUDA_VERSION%%.*}" ;;
                        *) other="$other$d|$how"$'\n' ;;
                    esac
                fi
            done < <(site_candidates cudnn include/cudnn_version.h)
            c="$(printf '%s' "${named:-$other}" | sort -V | tail -n 1)"
            CUDNN="${c%%|*}"
            if [[ -n "$CUDNN" ]]; then
                echo "build_mlx_deps.sh: cuDNN $CUDNN (${c#*|}; cudnn= names another)"
            fi
        fi
    fi
    if [[ -n "$CUDNN" ]]; then
        [[ -d "$CUDNN" ]] || die "cudnn=$CUDNN: no such directory"
        CUDNN="$(cd "$CUDNN" && pwd -P)"
        inc="$CUDNN/include"
        lib="$CUDNN/lib"
        [[ -d "$lib" ]] || lib="$CUDNN/lib64"
        [[ -f "$inc/cudnn_version.h" && -d "$lib" ]] || die "cudnn=$CUDNN holds no include/cudnn_version.h and lib/"
        CUDNN_ARGS=(-DCUDNN_INCLUDE_PATH="$inc" -DCUDNN_LIBRARY_PATH="$lib")
    else
        if [[ -z "$inc" && $searched -eq 2 ]]; then site_looked cudnn "$seen"; fi
        [[ -n "$inc" ]] || die "no cuDNN found (cudnn_version.h): load the site's cuDNN module, name" \
            "cuDNN 9 for CUDA ${CUDA_VERSION%%.*} (include/, lib/) with cudnn= or install it (Ubuntu: libcudnn9-dev-cuda-${CUDA_VERSION%%.*})"
        CUDNN_ARGS=()
    fi
    CUDNN_LINE="$(awk '/#define CUDNN_MAJOR /{a=$3} /#define CUDNN_MINOR /{b=$3} /#define CUDNN_PATCHLEVEL /{c=$3}
                       END {print a "." b "." c}' "$inc/cudnn_version.h")"
    [[ "${CUDNN_LINE%%.*}" == 9 ]] || die "cuDNN $CUDNN_LINE in $inc: --cuda takes cuDNN 9 (for CUDA ${CUDA_VERSION%%.*})"
    CUDNN_LINE="$CUDNN_LINE (${CUDNN:-from the system, $inc})"
    if [[ -n "$CUDA_ARCH" ]]; then
        CUDA_ARCH="${CUDA_ARCH//,/;}"
        [[ "$CUDA_ARCH" =~ $re ]] || die "--cuda-arch $CUDA_ARCH: a list of architectures such as 100a or '100a;120a'"
        ARCH_ARGS=(-DMLX_CUDA_ARCHITECTURES="$CUDA_ARCH")
        ARCH_LINE="$CUDA_ARCH"
    elif [[ "$(nvidia-smi -L 2>/dev/null | grep -c '^GPU ' || true)" -gt 0 ]]; then
        # MLX takes the first visible GPU's architecture from the toolkit's __nvcc_device_query and adds a from 90
        ARCH_ARGS=()
        ARCH_LINE="native, $("$CUDA_HOME/bin/__nvcc_device_query" 2>/dev/null || true) by __nvcc_device_query"
        ARCH_LINE="$ARCH_LINE (MLX adds a from 90); GPUs: $(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null \
            | paste -sd, - || true)"
    else
        die "no NVIDIA GPU on this host (nvidia-smi lists none): name the architectures to build for with" \
            "--cuda-arch: 100a (B200, GB200), 120a (RTX PRO 6000 Blackwell, RTX 50 series) or '100a;120a'"
    fi
    CUDA_LIB="$(cuda_lib_dir "$CUDA_HOME")" || die "no libcudart.so in the toolkit $CUDA_HOME (lib64, targets/*/lib" \
        "or lib): not a complete CUDA toolkit"
    if "$PY" -I -c 'import ctypes; ctypes.CDLL("libcuda.so.1")' >/dev/null 2>&1; then
        DRIVER=1
    else
        DRIVER=0
        [[ -f "$CUDA_LIB/stubs/libcuda.so" ]] || die "no NVIDIA driver here and no stub $CUDA_LIB/stubs/libcuda.so to link through"
    fi
    RUNPATH="\$ORIGIN;$CUDA_LIB${CUDNN:+;$lib}"
}

# cuda_link_check: a C program links against the installed mlx-c, the driver's libcuda.so.1 resolved through the
# toolkit's stub (STUB_DIR, <prefix>/cuda-stub, -rpath-link only) where no driver is installed; linked, never run
cuda_link_check() {
    local link_path
    local stub_args=()
    link_path="$("$PY" -I "$ROOT/scripts/cuda_link_path.py" "$PREFIX/lib/libmlx.so")"
    STUB_DIR="$(cd "$PREFIX" && pwd)/cuda-stub"
    rm -rf "$STUB_DIR"
    if [[ $DRIVER -eq 0 ]]; then
        mkdir -p "$STUB_DIR"
        ln -s "$CUDA_LIB/stubs/libcuda.so" "$STUB_DIR/libcuda.so.1"
        stub_args=("-Wl,-rpath-link,$STUB_DIR")
    fi
    printf '%s\n' '#include <stdio.h>' '#include "mlx/c/mlx.h"' 'int main(void) {' '    mlx_string s = mlx_string_new();' \
        '    mlx_version(&s);' '    printf("%s\n", mlx_string_data(s));' '    mlx_string_free(s);' '    return 0;' '}' \
        > "$WORK/link_check.c"
    "$HOST_CC" -std=c11 -I"$PREFIX/include" "$WORK/link_check.c" -o "$WORK/link_check" -L"$PREFIX/lib" -lmlxc \
        "-Wl,-rpath-link,$link_path" ${stub_args[@]+"${stub_args[@]}"} \
        || die "a C program does not link against the installed mlx-c ($WORK/link_check.c)"
}

MLXC_ARGS=()
if [[ $CUDA -eq 1 ]]; then
    cuda_setup
    # MLX's configure runs the toolkit's __nvcc_device_query by name for the native architecture
    export PATH="$CUDA_HOME/bin:$PATH"
fi

rm -rf "$WORK"
mkdir -p "$WORK" "$PREFIX"
: > "$WORK/$WORK_MARK"
extract_source "$MLX_SOURCE" "$MLX_TAG" mlx
MLX_COMMIT="$COMMIT"
apply_patches mlx "$MLX_TAG"
extract_source "$MLXC_SOURCE" "$MLXC_REF" mlx-c
MLXC_COMMIT="$COMMIT"
if [[ $OS == Darwin ]]; then
    # MLX and mlx-c are C++ built with Apple's clang, whatever CC and CXX say (the Fortran side uses gcc).
    COMPILER_ARGS=(-DCMAKE_C_COMPILER=/usr/bin/clang -DCMAKE_CXX_COMPILER=/usr/bin/clang++)
    MLX_ARGS=(-DMLX_BUILD_METAL="$METAL")
    # Link with the final run paths. Editing them during installation invalidates Mach-O signatures.
    PLATFORM_ARGS=(-DCMAKE_BUILD_WITH_INSTALL_RPATH=ON)
else
    # OpenBLAS's lapacke.h and cblas.h where Red Hat's family installs them, which MLX's configure does not search
    if [[ ! -f /usr/include/lapacke.h && -f /usr/include/openblas/lapacke.h ]]; then
        export CMAKE_INCLUDE_PATH="${CMAKE_INCLUDE_PATH:+$CMAKE_INCLUDE_PATH:}/usr/include/openblas"
    fi
    # GCC builds both, and MLX leaves Metal out by itself off Apple. mlx-c links mlx privately and an executable's
    # run path does not reach its libraries' own dependencies, so libmlxc.so finds libmlx.so beside it ($ORIGIN).
    COMPILER_ARGS=(-DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++)
    MLX_ARGS=()
    PLATFORM_ARGS=('-DCMAKE_INSTALL_RPATH=$ORIGIN')
    if [[ $CUDA -eq 1 ]]; then
        # nvcc's host compiler builds all of MLX and mlx-c; MLX's installed package looks for cuDNN again in every
        # consumer, so mlx-c gets the cuDNN paths too; libmlx.so's run path reaches the toolkit and cuDNN; the
        # libraries go to <prefix>/lib on every distribution (GNUInstallDirs would pick lib64 on RPM-based ones)
        COMPILER_ARGS=(-DCMAKE_C_COMPILER="$HOST_CC" -DCMAKE_CXX_COMPILER="$HOST_CXX")
        MLX_ARGS=(-DCMAKE_INSTALL_LIBDIR=lib -DMLX_BUILD_CUDA=ON -DCMAKE_CUDA_COMPILER="$CUDA_HOME/bin/nvcc"
                  -DCMAKE_CUDA_HOST_COMPILER="$HOST_CXX" -DCUDAToolkit_ROOT="$CUDA_HOME"
                  ${CUDNN_ARGS[@]+"${CUDNN_ARGS[@]}"} ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"})
        MLXC_ARGS=(-DCMAKE_INSTALL_LIBDIR=lib -DCUDAToolkit_ROOT="$CUDA_HOME" ${CUDNN_ARGS[@]+"${CUDNN_ARGS[@]}"})
        PLATFORM_ARGS=("-DCMAKE_INSTALL_RPATH=$RUNPATH")
    fi
fi
BUILD_ARGS=("${COMPILER_ARGS[@]}" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DCMAKE_INSTALL_PREFIX="$PREFIX"
            ${PLATFORM_ARGS[@]+"${PLATFORM_ARGS[@]}"})
cmake -S "$WORK/mlx" -B "$WORK/build-mlx" "${BUILD_ARGS[@]}" \
    -DMLX_BUILD_TESTS=OFF -DMLX_BUILD_EXAMPLES=OFF -DMLX_BUILD_BENCHMARKS=OFF -DMLX_BUILD_PYTHON_BINDINGS=OFF \
    ${MLX_ARGS[@]+"${MLX_ARGS[@]}"}
cmake --build "$WORK/build-mlx" -j "$JOBS"
# the checkout's own prefix holds one build: an earlier one goes now that the new MLX is built, and not before, so
# that a build that fails leaves it; its files would mix with the new ones (the bindings are generated from every
# header of mlx-c in the prefix). A prefix named elsewhere is the caller's and is installed over
if [[ "$PREFIX" == "$DEPS/install$KIND" ]]; then
    rm -rf "$DEPS/install$KIND"
    mkdir -p "$PREFIX"
fi
cmake --install "$WORK/build-mlx"
if [[ $OS == Darwin && $METAL == ON ]]; then
    # Keep MLX's deployment target for NAX and build the C wrapper for the same system.
    minos=$(/usr/bin/otool -l "$PREFIX/lib/libmlx.dylib" | awk '$1=="minos" && !seen++ {print $2}')
    [[ -n "$minos" ]] || die "cannot read the macOS deployment target of libmlx.dylib"
    MLXC_ARGS=("-DCMAKE_OSX_DEPLOYMENT_TARGET=$minos")
fi
cmake -S "$WORK/mlx-c" -B "$WORK/build-mlx-c" "${BUILD_ARGS[@]}" \
    -DMLX_C_USE_SYSTEM_MLX=ON -DMLX_C_BUILD_EXAMPLES=OFF -DCMAKE_PREFIX_PATH="$PREFIX" \
    ${MLXC_ARGS[@]+"${MLXC_ARGS[@]}"}
cmake --build "$WORK/build-mlx-c" -j "$JOBS"
cmake --install "$WORK/build-mlx-c"
[[ $CUDA -eq 0 ]] || cuda_link_check
ATTENTION=$(cmake "-DHEADER=$PREFIX/include/mlx/c/fast.h" -P "$ROOT/cmake/MLXCIdentity.cmake") ||
    die "cannot identify the installed attention prototype"

{
    echo "MLX   $MLX_TAG  $MLX_COMMIT"
    echo "mlx-c $MLXC_REF $MLXC_COMMIT"
    echo "Metal $METAL"
    echo "recipe $RECIPE"
    echo "patches $PATCHES"
    echo "attention $ATTENTION"
    if [[ $OS == Darwin ]]; then
        echo "built $(date -u +%Y-%m-%dT%H:%M:%SZ) with $(/usr/bin/clang --version | head -n 1)"
    elif [[ $CUDA -eq 1 ]]; then
        echo "CUDA  $CUDA_VERSION ($NVCC_LINE; $CUDA_HOME)"
        echo "cuDNN $CUDNN_LINE"
        echo "host compiler $("$HOST_CXX" --version | head -n 1) ($HOST_CXX, $HOST_CC)"
        echo "architectures $ARCH_LINE"
        echo "glibc $GLIBC"
        if [[ $DRIVER -eq 1 ]]; then
            echo "driver: libcuda.so.1 loads on this host"
        else
            echo "build-only: no NVIDIA driver (libcuda.so.1) on this host; a link takes it from $STUB_DIR" \
                "(mlx-fortran: -DMLXF_CUDA_STUB_DIR=$STUB_DIR), and a program runs only where the driver is"
        fi
        echo "run time: libmlx.so runs with RUNPATH $RUNPATH; NVRTC's headers and builtins are provided by" \
            "mlx-fortran's configure for the programs it links (another consumer: CUDA_HOME, MLX's variable, and" \
            "$CUDA_LIB on LD_LIBRARY_PATH)"
        echo "built $(date -u +%Y-%m-%dT%H:%M:%SZ) on Linux $(uname -m) with $("$HOST_CXX" --version | head -n 1)"
    else
        echo "built $(date -u +%Y-%m-%dT%H:%M:%SZ) on Linux $(uname -m) with $(g++ --version | head -n 1)"
    fi
} > "$PREFIX/mlxf_deps.txt"
cat "$PREFIX/mlxf_deps.txt"
if [[ $CUDA -eq 1 && $DRIVER -eq 0 ]]; then
    echo "build_mlx_deps.sh: installed into $PREFIX, build only; mlx-fortran: MLXC_ROOT=$PREFIX -DMLXF_CUDA_STUB_DIR=$STUB_DIR"
elif [[ "$PREFIX" != "$DEPS/install$KIND" ]]; then
    echo "build_mlx_deps.sh: installed into $PREFIX; mlx-fortran: MLXC_ROOT=$PREFIX"
else
    echo "build_mlx_deps.sh: installed into $PREFIX (found by cmake/Dependencies.cmake)"
    if [[ "$MLX_TAG $MLXC_REF" != "$PINNED_PAIR" ]]; then
        echo "build_mlx_deps.sh: $MLX_TAG and $MLXC_REF are not the pinned pair ($PINNED_PAIR), and this prefix is" \
            "the checkout's: its next configure builds the pinned pair there again. A build to keep goes to a" \
            "prefix= elsewhere, named to the configure by MLXC_ROOT"
    fi
fi
