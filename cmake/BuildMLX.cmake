# cmake/BuildMLX.cmake
#
# mlxf_build_mlx(<kind> <reason>): the managed backend. Fetches GitHub's archives of the pinned
# tags of MLX and mlx-c into downloads/ of the dependency directory (MLXF_DEPS_ROOT, the checkout's .deps unless a
# build that fetched the library names another; written .deps below), checks them against the pinned SHA-256, and
# builds them with scripts/build_mlx_deps.sh into the selected backend prefix:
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
# to remove .deps. With MLXF_BUILD_MLX=OFF nothing is built.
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

# Compare the resolved commits as well as the tags. A recipe 2 prefix from before
# attention was recorded can still be used in place after checking its header.
function(mlxf_prefix_reason prefix kind out_reason)
    mlxf_attention("${prefix}/include/mlx/c/fast.h" _arity)
    mlxf_identity("${prefix}" "${_arity}" _identity)
    file(STRINGS "${PROJECT_SOURCE_DIR}/scripts/build_mlx_deps.sh" _recipe REGEX "^RECIPE=[0-9]+$")
    string(REPLACE "RECIPE=" "" _recipe "${_recipe}")
    file(GLOB _patches "${PROJECT_SOURCE_DIR}/scripts/patches/mlx-v${MLXF_MLX_PINNED_VERSION}-*.patch")
    set(_digests "")
    foreach(_patch IN LISTS _patches)
        file(SHA256 "${_patch}" _sha)
        get_filename_component(_name "${_patch}" NAME)
        list(APPEND _digests "${_name} ${_sha}")
    endforeach()
    if(_digests)
        list(JOIN _digests ", " _digest)
    else()
        set(_digest none)
    endif()
    string(CONCAT _expected "${kind}|v${MLXF_MLX_PINNED_VERSION} ${MLXF_MLX_COMMIT}|"
        "v${MLXF_MLXC_PINNED_VERSION} ${MLXF_MLXC_COMMIT}|${_recipe}|${_digest}|")
    set(_why "")
    if(NOT _identity STREQUAL "${_expected}10" AND NOT _identity STREQUAL "${_expected}legacy-10")
        set(_why "missing or incompatible mlxf_deps.txt or attention header (expected ${_expected}10, got '${_identity}')")
    endif()
    set(${out_reason} "${_why}" PARENT_SCOPE)
endfunction()

function(mlxf_refresh_prefix prefix kind)
    mlxf_prefix_reason("${prefix}" "${kind}" _why)
    if(NOT EXISTS "${prefix}/share/cmake/MLXC/MLXCConfig.cmake")
        set(_why "missing mlx-c package")
    elseif(NOT _why)
        return()
    endif()
    if(NOT MLXF_BUILD_MLX)
        message(FATAL_ERROR "MLXF_OWN_MLX requires the pinned ${kind} pair at ${prefix}: ${_why}. "
            "MLXF_BUILD_MLX=OFF prevents rebuilding it.")
    endif()
    if(NOT EXISTS "${prefix}/share/cmake/MLXC/MLXCConfig.cmake")
        set(_why "")
    endif()
    mlxf_build_mlx("${kind}" "${_why}")
endfunction()

function(mlxf_build_mlx _kind _again)
    set(_deps "${MLXF_DEPS_ROOT}")
    if(_kind STREQUAL "metal")
        # checked before anything is fetched: without the Metal compiler the build of MLX fails late
        execute_process(COMMAND bash "${PROJECT_SOURCE_DIR}/scripts/build_mlx_deps.sh" --check-metal
            RESULT_VARIABLE _metal_status ERROR_VARIABLE _metal_error)
        if(NOT _metal_status EQUAL 0)
            message(FATAL_ERROR "The pinned Metal build needs Xcode's Metal compiler.\n${_metal_error}"
                "  Check with scripts/build_mlx_deps.sh --check-metal.\n${_MLXF_BUILD_MLX_OTHER_WAYS}")
        endif()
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
        message(STATUS "No managed mlx-c for ${_kind}: building MLX ${MLXF_MLX_PINNED_VERSION} and "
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
endfunction()
