# cmake/BuildMLX.cmake
#
# mlxf_build_mlx(<variable>): for a checkout whose search found no mlx-c. Fetches GitHub's archives of the pinned
# tags of MLX and mlx-c into <checkout>/.deps/downloads, checks them against the pinned SHA-256, and builds them
# with scripts/build_mlx_deps.sh into the prefix of the backend the machine has, which it returns in <variable>:
#   macOS                          Metal      .deps/install       (needs Xcode's Metal compiler)
#   Linux with NVIDIA's driver     CUDA       .deps/install-cuda  (needs the toolkit and cuDNN)
#   Linux without                  CPU-only   .deps/install-cpu
#   MLXF_BUILD_MLX=CPU             CPU-only   .deps/install-cpu
# It runs at the configure because mlx-c's package and headers are read there. It stops the configure, saying what
# is missing, rather than build another backend than the machine's. MLXF_NVIDIA_DRIVER is the caller's finding.
# ------------------------------------------------------------------------------

# What every refusal ends with.
string(CONCAT _MLXF_BUILD_MLX_OTHER_WAYS
    "  Other ways to provide mlx-c (then ./compile_clean.sh again):\n"
    "    an mlx-c installed elsewhere:   MLXC_ROOT=<prefix holding share/cmake/MLXC> ./compile_clean.sh\n"
    "    no automatic build:             ./compile_clean.sh -DMLXF_BUILD_MLX=OFF\n")

# mlxf_fetch_archive(<repo> <version> <sha256> <variable>): GitHub's archive of tag v<version> of ml-explore/<repo>
# as .deps/downloads/<repo>-<version>.tar.gz, its path in <variable>. A file already there with the pinned sum is
# taken as it is (kept from an earlier build, or placed by hand on a host that cannot download); anything else is
# fetched again, and a download that does not have the pinned sum is deleted and refused.
function(mlxf_fetch_archive repo version sha256 out_file)
    set(_dir "${PROJECT_SOURCE_DIR}/.deps/downloads")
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
            "  This checkout holds no mlx-c, and the archive of ${repo} ${version} to build it from could not be fetched:\n"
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

function(mlxf_build_mlx out_prefix)
    set(_deps "${PROJECT_SOURCE_DIR}/.deps")
    string(TOUPPER "${MLXF_BUILD_MLX}" _asked)
    if(_asked STREQUAL "CPU")
        set(_kind cpu)
    elseif(APPLE)
        # checked before anything is fetched: without the Metal compiler the build of MLX fails late
        execute_process(COMMAND xcrun -sdk macosx metal --version
            RESULT_VARIABLE _metal_status OUTPUT_QUIET ERROR_QUIET)
        if(NOT _metal_status EQUAL 0)
            message(FATAL_ERROR
                "================================================================================\n"
                "  mlx-fortran needs mlx-c (the C API of MLX). None was found, and this Mac cannot build MLX itself:\n"
                "  Xcode's Metal compiler is not installed (xcrun -sdk macosx metal). One of:\n"
                "    brew install mlx-c                             Homebrew's build, no Xcode needed\n"
                "    xcodebuild -downloadComponent MetalToolchain   with Xcode installed; the configure then builds\n"
                "                                                   the pinned MLX ${MLXF_MLX_PINNED_VERSION} into .deps by itself\n"
                "  then ./compile_clean.sh again.\n"
                "${_MLXF_BUILD_MLX_OTHER_WAYS}"
                "================================================================================\n")
        endif()
        set(_kind metal)
    elseif(MLXF_NVIDIA_DRIVER)
        set(_kind cuda)
    else()
        set(_kind cpu)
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
            "  A CUDA build needs the toolkit (12.8, 12.9 or 13.0), cuDNN 9 for it and a g++ that nvcc accepts. They\n"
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
    message(STATUS "No mlx-c in this checkout or on the system: building MLX ${MLXF_MLX_PINNED_VERSION} and mlx-c "
        "${MLXF_MLXC_PINNED_VERSION} (${_label}) into ${_prefix}")
    mlxf_fetch_archive(mlx "${MLXF_MLX_PINNED_VERSION}" "${MLXF_MLX_PINNED_SHA256}" _mlx)
    mlxf_fetch_archive(mlx-c "${MLXF_MLXC_PINNED_VERSION}" "${MLXF_MLXC_PINNED_SHA256}" _mlxc)
    set(_log "${_deps}/build_mlx_${_kind}.log")
    message(STATUS "  building, once and for several minutes (about ten with CUDA); log: ${_log}")
    # the script's settings are its arguments: the fetched archives, the pinned tags and the prefix that is searched
    execute_process(
        COMMAND bash "${PROJECT_SOURCE_DIR}/scripts/build_mlx_deps.sh" ${_args} "mlx=${_mlx}" "mlxc=${_mlxc}"
            "mlx_ref=v${MLXF_MLX_PINNED_VERSION}" "mlxc_ref=v${MLXF_MLXC_PINNED_VERSION}" "prefix=${_prefix}"
        WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
        RESULT_VARIABLE _status OUTPUT_FILE "${_log}" ERROR_FILE "${_log}")
    if(NOT _status EQUAL 0)
        execute_process(COMMAND tail -n 25 "${_log}" OUTPUT_VARIABLE _tail ERROR_QUIET)
        string(REGEX REPLACE "\n$" "" _tail "${_tail}")
        string(REPLACE "\n" "\n    " _tail "${_tail}")
        message(FATAL_ERROR
            "================================================================================\n"
            "  This checkout holds no mlx-c, and the build of MLX ${MLXF_MLX_PINNED_VERSION} (${_label}) failed (status ${_status}).\n"
            "  The end of ${_log}:\n"
            "    ${_tail}\n"
            "${_needs}"
            "${_MLXF_BUILD_MLX_OTHER_WAYS}"
            "================================================================================\n")
    endif()
    message(STATUS "  built: ${_prefix} (${_prefix}/mlxf_deps.txt)")
    set(${out_prefix} "${_prefix}" PARENT_SCOPE)
endfunction()
