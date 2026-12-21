# cmake/BuildMLX.cmake
#
# mlxf_build_mlx(<variable>): for a checkout whose search found no mlx-c. Fetches GitHub's archives of the pinned
# tags of MLX and mlx-c into downloads/ of the dependency directory (MLXF_DEPS_ROOT, the checkout's .deps unless a
# build that fetched the library names another; written .deps below), checks them against the pinned SHA-256, and
# builds them with scripts/build_mlx_deps.sh into the prefix of the backend the machine has, which it returns in
# <variable>:
#   macOS                          Metal      .deps/install       (needs Xcode's Metal compiler)
#   Linux with NVIDIA's driver     CUDA       .deps/install-cuda  (needs the toolkit and cuDNN)
#   Linux without                  CPU-only   .deps/install-cpu
#   MLXF_BUILD_MLX=CPU             CPU-only   .deps/install-cpu
# It runs at the configure because mlx-c's package and headers are read there. It stops the configure, saying what
# is missing, rather than build another backend than the machine's. MLXF_NVIDIA_DRIVER is the caller's finding.
#
# mlxf_refresh_prefix(<prefix> <kind>): for a prefix of the checkout's own that the search is about to take
# (<kind>: metal, cuda or cpu, by its place). A prefix under .deps is built once and found by every later
# configure; it is built again, in its place, only when its record (<prefix>/mlxf_deps.txt) does not say the pair
# the checkout pins, the backend of its place and the recipe of the script. XEMA's rule for its own OpenBLAS: a
# library built under another recipe, or before recipes were recorded, is not this library, and nobody has to know
# to remove .deps. With MLXF_BUILD_MLX=OFF nothing is built and the prefix is taken as it is, with a warning.
# ------------------------------------------------------------------------------

# What every refusal ends with; nothing with MLXF_OWN_MLX, where the build's own MLX is the only way.
set(_MLXF_BUILD_MLX_OTHER_WAYS "")
if(NOT MLXF_OWN_MLX)
    string(CONCAT _MLXF_BUILD_MLX_OTHER_WAYS
        "  Other ways to provide mlx-c (then ./compile_clean.sh again):\n"
        "    an mlx-c installed elsewhere:   MLXC_ROOT=<prefix holding share/cmake/MLXC> ./compile_clean.sh\n"
        "    no automatic build:             ./compile_clean.sh -DMLXF_BUILD_MLX=OFF\n")
endif()

# mlxf_fetch_archive(<repo> <version> <sha256> <variable>): GitHub's archive of tag v<version> of ml-explore/<repo>
# as .deps/downloads/<repo>-<version>.tar.gz, its path in <variable>. A file already there with the pinned sum is
# taken as it is (kept from an earlier build, or placed by hand on a host that cannot download); anything else is
# fetched again, and a download that does not have the pinned sum is deleted and refused.
function(mlxf_fetch_archive repo version sha256 out_file)
    set(_dir "${MLXF_DEPS_ROOT}/downloads")
    set(_file "${_dir}/${repo}-${version}.tar.gz")
    set(_url "https://github.com/ml-explore/${repo}/archive/refs/tags/v${version}.tar.gz")
    set(_there "")
    if(EXISTS "${_file}")
        file(SHA256 "${_file}" _have)
        if(_have STREQUAL "${sha256}")
            set(${out_file} "${_file}" PARENT_SCOPE)
            return()
        endif()
        set(_there "  The file already there is not that archive (SHA-256 ${_have}).\n")
    endif()
    file(MAKE_DIRECTORY "${_dir}")
    message(STATUS "  fetching ${_url}")
    file(DOWNLOAD "${_url}" "${_file}.part" STATUS _status TLS_VERIFY ON TIMEOUT 600 INACTIVITY_TIMEOUT 60)
    list(GET _status 0 _code)
    list(GET _status 1 _reason)
    if(NOT _code EQUAL 0)
        file(REMOVE "${_file}.part")
        message(FATAL_ERROR
            "================================================================================\n"
            "  MLX is built for this checkout here, and the archive of ${repo} ${version} to build it from could not be fetched:\n"
            "    ${_url}\n"
            "    ${_reason}\n"
            "${_there}"
            "  On a host that cannot download: place that archive as\n"
            "    ${_file}\n"
            "  (SHA-256 ${sha256}) and configure again. MLX's own configure fetches its\n"
            "  dependencies too, so the build itself also needs the network (a login node).\n"
            "${_MLXF_BUILD_MLX_OTHER_WAYS}"
            "================================================================================\n")
    endif()
    file(SHA256 "${_file}.part" _have)
    if(NOT _have STREQUAL "${sha256}")
        file(REMOVE "${_file}.part")
        message(FATAL_ERROR
            "================================================================================\n"
            "  The archive of ${repo} ${version} that was fetched is not the pinned one, and nothing is built from it:\n"
            "    ${_url}\n"
            "    SHA-256 fetched: ${_have}\n"
            "    SHA-256 pinned:  ${sha256}   (CMakeLists.txt)\n"
            "  Either the download was altered on its way or GitHub made the archive of the tag anew; the pin is\n"
            "  changed only after the new archive's tree is compared with the tag.\n"
            "${_MLXF_BUILD_MLX_OTHER_WAYS}"
            "================================================================================\n")
    endif()
    file(RENAME "${_file}.part" "${_file}")
    set(${out_file} "${_file}" PARENT_SCOPE)
endfunction()

# mlxf_prefix_reason(<prefix> <kind> <variable>): why <prefix> is not the checkout's build of <kind>, empty when it
# is. The record names the tags (MLX <tag> <commit>, mlx-c <tag> <commit>), the backend (Metal ON, a CUDA line, or
# neither: CPU-only) and the recipe (a record without one is of recipe 1, the first).
function(mlxf_prefix_reason prefix kind out_reason)
    set(${out_reason} "" PARENT_SCOPE)
    if(NOT EXISTS "${prefix}/mlxf_deps.txt")
        set(${out_reason} "it has no record (mlxf_deps.txt), so scripts/build_mlx_deps.sh did not build it"
            PARENT_SCOPE)
        return()
    endif()
    file(STRINGS "${PROJECT_SOURCE_DIR}/scripts/build_mlx_deps.sh" _now REGEX "^RECIPE=[0-9]+$")
    string(REGEX REPLACE "^RECIPE=" "" _now "${_now}")
    if(NOT _now MATCHES "^[0-9]+$")
        message(FATAL_ERROR "scripts/build_mlx_deps.sh: no one line RECIPE=<number> (rule mlxpin)")
    endif()
    file(STRINGS "${prefix}/mlxf_deps.txt" _lines REGEX "^(MLX|mlx-c|Metal|CUDA|recipe) ")
    set(_mlx "no tag")
    set(_mlxc "no tag")
    set(_has cpu)
    set(_recipe 1)
    foreach(_line IN LISTS _lines)
        if(_line MATCHES "^MLX +([^ ]+)")
            set(_mlx "${CMAKE_MATCH_1}")
        elseif(_line MATCHES "^mlx-c +([^ ]+)")
            set(_mlxc "${CMAKE_MATCH_1}")
        elseif(_line MATCHES "^Metal +ON")
            set(_has metal)
        elseif(_line MATCHES "^CUDA ")
            set(_has cuda)
        elseif(_line MATCHES "^recipe +([0-9]+)")
            set(_recipe "${CMAKE_MATCH_1}")
        endif()
    endforeach()
    if(NOT _mlx STREQUAL "v${MLXF_MLX_PINNED_VERSION}" OR NOT _mlxc STREQUAL "v${MLXF_MLXC_PINNED_VERSION}")
        set(${out_reason} "it holds MLX ${_mlx} and mlx-c ${_mlxc}, and the checkout pins v${MLXF_MLX_PINNED_VERSION} and v${MLXF_MLXC_PINNED_VERSION}"
            PARENT_SCOPE)
    elseif(NOT _has STREQUAL "${kind}")
        set(${out_reason} "it is a ${_has} build in the place of the ${kind} one" PARENT_SCOPE)
    elseif(NOT _recipe EQUAL _now)
        set(${out_reason} "it was built under recipe ${_recipe}, and scripts/build_mlx_deps.sh is at recipe ${_now}"
            PARENT_SCOPE)
    endif()
endfunction()

function(mlxf_refresh_prefix prefix kind)
    mlxf_prefix_reason("${prefix}" "${kind}" _why)
    if(_why STREQUAL "")
        return()
    endif()
    if(NOT MLXF_BUILD_MLX)
        message(WARNING "The checkout's own MLX in ${prefix} is not the build the checkout pins: ${_why}. "
            "MLXF_BUILD_MLX is OFF, so it is taken as it is.")
        return()
    endif()
    mlxf_build_mlx(_built "${kind}" "${_why}")
endfunction()

# mlxf_build_mlx(<variable> [<kind> <reason>]): with <kind> and <reason>, the build again of an own prefix that is
# not the pinned build, for <reason>
function(mlxf_build_mlx out_prefix)
    set(_deps "${MLXF_DEPS_ROOT}")
    set(_again "")
    string(TOUPPER "${MLXF_BUILD_MLX}" _asked)
    if(ARGC GREATER 2)
        set(_kind "${ARGV1}")
        set(_again "${ARGV2}")
    elseif(_asked STREQUAL "CPU")
        set(_kind cpu)
    elseif(APPLE)
        set(_kind metal)
    elseif(MLXF_NVIDIA_DRIVER)
        set(_kind cuda)
    else()
        set(_kind cpu)
    endif()
    if(_kind STREQUAL "metal")
        # checked before anything is fetched: without the Metal compiler the build of MLX fails late
        set(_none "None was found")
        if(NOT _again STREQUAL "")
            set(_none "The checkout's own in ${_deps}/install is not the build the checkout pins (${_again})")
        endif()
        execute_process(COMMAND xcrun -sdk macosx metal --version
            RESULT_VARIABLE _metal_status OUTPUT_QUIET ERROR_QUIET)
        if(NOT _metal_status EQUAL 0 AND MLXF_OWN_MLX)
            message(FATAL_ERROR
                "================================================================================\n"
                "  mlx-fortran builds its own MLX ${MLXF_MLX_PINNED_VERSION} with Metal here (MLXF_OWN_MLX). ${_none}, and\n"
                "  Xcode's Metal compiler is not installed (xcrun -sdk macosx metal). Install Xcode (the App Store),\n"
                "  open it once, select it and download its Metal toolchain:\n"
                "    sudo xcode-select -s /Applications/Xcode.app/Contents/Developer\n"
                "    xcodebuild -downloadComponent MetalToolchain\n"
                "  and build again: the configure builds MLX into ${_deps} by itself, once.\n"
                "================================================================================\n")
        elseif(NOT _metal_status EQUAL 0)
            message(FATAL_ERROR
                "================================================================================\n"
                "  mlx-fortran needs mlx-c (the C API of MLX). ${_none}, and this Mac cannot build MLX itself:\n"
                "  Xcode's Metal compiler is not installed (xcrun -sdk macosx metal). One of:\n"
                "    brew install mlx-c                             Homebrew's build, no Xcode needed\n"
                "    xcodebuild -downloadComponent MetalToolchain   with Xcode installed; the configure then builds\n"
                "                                                   the pinned MLX ${MLXF_MLX_PINNED_VERSION} into ${_deps} by itself\n"
                "  then ./compile_clean.sh again.\n"
                "${_MLXF_BUILD_MLX_OTHER_WAYS}"
                "================================================================================\n")
        endif()
    endif()
    if(_kind STREQUAL "metal")
        set(_label "Metal")
        set(_prefix "${_deps}/install")
        set(_args "")
        set(_needs "")
    elseif(_kind STREQUAL "cuda")
        set(_label "CUDA, for this host's NVIDIA GPU")
        set(_prefix "${_deps}/install-cuda")
        set(_args --cuda)
        string(CONCAT _needs
            "  A CUDA build needs the toolkit (12.8 to 13.x, not 13.1), cuDNN 9 for it and a g++ that nvcc accepts. They\n"
            "  are taken from loaded modules (the nvcc on PATH, the cuDNN on LD_LIBRARY_PATH), from the system, from\n"
            "  the site's modules cuda/<version> and cudnn/<version> under MODULEPATH without loading them, or from\n"
            "  <root>/cuda/<version> and <root>/cudnn/<version> beside a tool already on PATH\n"
            "  (<root>/<tool>/<version>/bin). If none of these has them, load the modules and configure again.\n"
            "  A toolkit elsewhere is named by CUDA_HOME (NVIDIA's variable); a cuDNN or a g++ elsewhere by\n"
            "  the script's arguments, once and by hand, and the next configure finds what it built:\n"
            "    scripts/build_mlx_deps.sh --cuda cudnn=<cuDNN 9: include/, lib/> host_cxx=<g++>\n"
            "    a CPU-only MLX on this host:    ./compile_clean.sh -DMLXF_BUILD_MLX=CPU\n")
    else()
        set(_label "CPU-only")
        set(_prefix "${_deps}/install-cpu")
        set(_args --cpu-only)
        set(_needs "")
        if(NOT APPLE)
            string(CONCAT _needs
                "  A CPU-only MLX needs gcc and g++, and BLAS, LAPACK and LAPACKE with their headers (Ubuntu:\n"
                "  libopenblas-dev liblapacke-dev; Red Hat's family: openblas-devel).\n")
        endif()
    endif()
    if(_again STREQUAL "")
        set(_what "This checkout holds no mlx-c")
        set(_kept "")
        message(STATUS "No mlx-c in this checkout or on the system: building MLX ${MLXF_MLX_PINNED_VERSION} and "
            "mlx-c ${MLXF_MLXC_PINNED_VERSION} (${_label}) into ${_prefix}")
    else()
        set(_what "The checkout's own MLX in ${_prefix} is not the build the checkout pins (${_again})")
        string(CONCAT _kept
            "  The build that was there stays until the new MLX is built and ready to be installed in its place;\n"
            "  -DMLXF_BUILD_MLX=OFF goes on with it as it is.\n")
        message(STATUS "The checkout's own MLX in ${_prefix} is not the build the checkout pins: ${_again}. "
            "Building MLX ${MLXF_MLX_PINNED_VERSION} and mlx-c ${MLXF_MLXC_PINNED_VERSION} (${_label}) there again")
    endif()
    mlxf_fetch_archive(mlx "${MLXF_MLX_PINNED_VERSION}" "${MLXF_MLX_PINNED_SHA256}" _mlx)
    mlxf_fetch_archive(mlx-c "${MLXF_MLXC_PINNED_VERSION}" "${MLXF_MLXC_PINNED_SHA256}" _mlxc)
    set(_log "${_deps}/build_mlx_${_kind}.log")
    message(STATUS "  building, once and for several minutes (about ten with CUDA); log: ${_log}")
    # the script's settings are its arguments: the fetched archives, the pinned tags, the dependency directory (its
    # scratch, and the prefixes it keeps to one build) and the prefix that is searched
    execute_process(
        COMMAND bash "${PROJECT_SOURCE_DIR}/scripts/build_mlx_deps.sh" ${_args} "mlx=${_mlx}" "mlxc=${_mlxc}"
            "mlx_ref=v${MLXF_MLX_PINNED_VERSION}" "mlxc_ref=v${MLXF_MLXC_PINNED_VERSION}" "deps=${_deps}"
            "prefix=${_prefix}" "python=${MLXF_PYTHON3}"
        WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
        RESULT_VARIABLE _status OUTPUT_FILE "${_log}" ERROR_FILE "${_log}")
    if(NOT _status EQUAL 0)
        execute_process(COMMAND tail -n 25 "${_log}" OUTPUT_VARIABLE _tail ERROR_QUIET)
        string(REGEX REPLACE "\n$" "" _tail "${_tail}")
        string(REPLACE "\n" "\n    " _tail "${_tail}")
        message(FATAL_ERROR
            "================================================================================\n"
            "  ${_what}, and the build of MLX ${MLXF_MLX_PINNED_VERSION} (${_label}) failed (status ${_status}).\n"
            "  The end of ${_log}:\n"
            "    ${_tail}\n"
            "${_needs}"
            "${_kept}"
            "${_MLXF_BUILD_MLX_OTHER_WAYS}"
            "================================================================================\n")
    endif()
    message(STATUS "  built: ${_prefix} (${_prefix}/mlxf_deps.txt)")
    set(${out_prefix} "${_prefix}" PARENT_SCOPE)
endfunction()
