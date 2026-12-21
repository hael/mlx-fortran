# cmake/Dependencies.cmake
#
# The Python of the build scripts, mlx-c (the C API of MLX) with what a CUDA MLX needs at run time, OpenMP and, for
# a CUDA MLX without a driver, its stub.
# ------------------------------------------------------------------------------
# The interpreter of the build's scripts and of the fast gate (scripts/run_fast_gate.sh reads MLXF_PYTHON3),
# not the python3 on PATH; the floor is the newest Python those scripts need (SIMPLE's floor).
# ------------------------------------------------------------------------------
find_package(Python3 3.7 COMPONENTS Interpreter)
if(NOT Python3_Interpreter_FOUND)
    message(FATAL_ERROR
        "No Python 3.7 or newer found; the build generates its C layer and runs its gate with it.\n"
        "  macOS: xcode-select --install, or brew install python\n"
        "  A specific one: cmake -S . -B build -DPython3_EXECUTABLE=/path/to/python3")
endif()
set(MLXF_PYTHON3 "${Python3_EXECUTABLE}" CACHE INTERNAL "Python of the build scripts and the fast gate")

# ------------------------------------------------------------------------------
# mlx-c: an installed package with its CMake config (share/cmake/MLXC). Nobody names it for a build of the checkout:
# searched, in order, under MLXC_ROOT (cache or environment, for an install elsewhere), the prefixes
# scripts/build_mlx_deps.sh installs with a GPU backend (install, Metal; install-cuda, CUDA, only where
# the loader finds NVIDIA's driver: without one that prefix links through a stub and runs nothing), the default
# prefixes (Homebrew's when its bin/ is on PATH: brew install mlx-c) and last the CPU-only prefix
# (install-cpu), so that a CPU-only MLX never hides one with a GPU. The three prefixes of the build's own lie in the
# dependency directory (MLXF_DEPS_ROOT: the checkout's .deps, or the directory a build that fetched the library
# names). A build where all of that finds nothing
# builds the pinned MLX and mlx-c itself into the prefix of the backend the machine has (cmake/BuildMLX.cmake; SIMPLE's
# and XEMA's way with OpenBLAS), unless MLXC_ROOT names a place (which then holds nothing: an error of the name) or
# MLXF_BUILD_MLX is OFF. With MLXF_OWN_MLX ON only the build's own prefixes are searched: MLXC_ROOT, the default
# prefixes and an MLXC_DIR an earlier configure cached from elsewhere are left out, and a miss builds.
# ------------------------------------------------------------------------------
# mlx-c's MLXCConfig.cmake (0.8.0) calls find_package_handle_standard_args(MLX_C ...) inside the package MLXC,
# which makes CMake print a developer warning on every configure. FPHSA_NAME_MISMATCHED acknowledges that one
# mismatch; it is set only around this call, so a mismatch in any other package still warns. Our checks below
# read the target and MLXC_VERSION, never MLX_C_FOUND.
# Not REQUIRED: a miss that the build does not answer itself is answered with what was searched and the ways to
# provide mlx-c (SIMPLE's and XEMA's policy: a missing dependency fails loudly and says how to install it), not
# CMake's list of file names.
set(_mlxf_own "${MLXF_DEPS_ROOT}/install")
set(_mlxf_cuda_line "")
# NVIDIA's driver, as the loader finds it: what makes a CUDA MLX runnable here, and the backend of an own build
set(MLXF_NVIDIA_DRIVER OFF)
if(NOT APPLE)
    execute_process(COMMAND "${MLXF_PYTHON3}" -I -c "import ctypes; ctypes.CDLL('libcuda.so.1')"
        RESULT_VARIABLE _mlxf_driver_status OUTPUT_QUIET ERROR_QUIET)
    if(_mlxf_driver_status EQUAL 0)
        set(MLXF_NVIDIA_DRIVER ON)
    endif()
endif()
if(NOT APPLE AND EXISTS "${MLXF_DEPS_ROOT}/install-cuda")
    if(MLXF_NVIDIA_DRIVER)
        list(APPEND _mlxf_own "${MLXF_DEPS_ROOT}/install-cuda")
    else()
        string(CONCAT _mlxf_cuda_line "${MLXF_DEPS_ROOT}/install-cuda: present, not searched (no NVIDIA "
            "driver, libcuda.so.1, on this host: build only, with MLXC_ROOT and -DMLXF_CUDA_STUB_DIR)")
    endif()
endif()
# A prefix of the checkout's own is built once and taken by every later configure, as long as its record says the
# pinned pair, the backend of its place and the script's recipe; one that does not is built again in its place
# before it is taken (mlxf_refresh_prefix; XEMA's rule for its OpenBLAS). Only the one the search is about to take
# is looked at, and none where MLXC_ROOT names mlx-c.
include(BuildMLX)
set(_mlxf_named OFF)
if(MLXC_ROOT OR NOT "$ENV{MLXC_ROOT}" STREQUAL "")
    set(_mlxf_named ON)
endif()
# MLXF_OWN_MLX: the own prefixes alone (NO_DEFAULT_PATH keeps HINTS and drops everything else, MLXC_ROOT included)
set(_mlxf_search "")
if(MLXF_OWN_MLX)
    set(_mlxf_search NO_DEFAULT_PATH)
    if(_mlxf_named)
        message(WARNING "MLXF_OWN_MLX is ON: MLXC_ROOT is ignored; the MLX built into ${MLXF_DEPS_ROOT} is taken.")
        set(_mlxf_named OFF)
    endif()
    if(MLXC_DIR)
        file(REAL_PATH "${MLXC_DIR}" _mlxf_cached)
        file(REAL_PATH "${MLXF_DEPS_ROOT}" _mlxf_deps_real)
        string(FIND "${_mlxf_cached}/" "${_mlxf_deps_real}/" _mlxf_at)
        if(NOT _mlxf_at EQUAL 0)
            message(STATUS "MLXF_OWN_MLX is ON: leaving out the mlx-c an earlier configure found at ${MLXC_DIR}")
            unset(MLXC_DIR CACHE)
        endif()
    endif()
endif()
if(NOT _mlxf_named)
    if(APPLE AND EXISTS "${MLXF_DEPS_ROOT}/install/share/cmake/MLXC")
        mlxf_refresh_prefix("${MLXF_DEPS_ROOT}/install" metal)
    elseif(NOT APPLE AND MLXF_NVIDIA_DRIVER AND EXISTS "${MLXF_DEPS_ROOT}/install-cuda/share/cmake/MLXC"
            AND NOT EXISTS "${MLXF_DEPS_ROOT}/install/share/cmake/MLXC")
        mlxf_refresh_prefix("${MLXF_DEPS_ROOT}/install-cuda" cuda)
    endif()
endif()
set(FPHSA_NAME_MISMATCHED TRUE)
find_package(MLXC CONFIG QUIET HINTS ${_mlxf_own} ${_mlxf_search})
if(NOT MLXC_FOUND AND NOT MLXC_DIR)
    if(NOT _mlxf_named AND EXISTS "${MLXF_DEPS_ROOT}/install-cpu/share/cmake/MLXC")
        mlxf_refresh_prefix("${MLXF_DEPS_ROOT}/install-cpu" cpu)
    endif()
    find_package(MLXC CONFIG QUIET HINTS "${MLXF_DEPS_ROOT}/install-cpu" ${_mlxf_search})
endif()
if(NOT MLXC_FOUND AND NOT MLXC_DIR AND NOT _mlxf_named AND MLXF_BUILD_MLX)
    mlxf_build_mlx(_mlxf_built)
    find_package(MLXC CONFIG QUIET HINTS "${_mlxf_built}" ${_mlxf_search})
    if(NOT MLXC_FOUND AND NOT MLXC_DIR)
        message(FATAL_ERROR "MLX and mlx-c were built into ${_mlxf_built}, which holds no share/cmake/MLXC: see "
            "${MLXF_DEPS_ROOT}/build_mlx_*.log")
    endif()
endif()
unset(FPHSA_NAME_MISMATCHED)
# A config that was found but rejected itself (a dependency of it missing) leaves MLXC_DIR set: its own
# reason is the useful message there, not the search.
if(NOT MLXC_FOUND AND MLXC_DIR)
    message(FATAL_ERROR
        "mlx-c's package config at ${MLXC_DIR} was found but did not load:\n"
        "  ${MLXC_NOT_FOUND_MESSAGE}\n"
        "Reinstall that mlx-c (brew reinstall mlx-c, or scripts/build_mlx_deps.sh), or point MLXC_ROOT at another.")
endif()
if(NOT MLXC_FOUND AND MLXF_OWN_MLX)
    # only the build's own was searched, and MLXF_BUILD_MLX OFF kept it from being built
    message(FATAL_ERROR
        "================================================================================\n"
        "  mlx-fortran takes only its own MLX here (MLXF_OWN_MLX), and ${MLXF_DEPS_ROOT} holds none.\n"
        "  Build it: reconfigure with MLXF_BUILD_MLX ON (its default), which fetches and builds the pinned\n"
        "  MLX ${MLXF_MLX_PINNED_VERSION} and mlx-c ${MLXF_MLXC_PINNED_VERSION} there once (macOS: Xcode's Metal toolchain;\n"
        "  Linux: the CUDA toolkit and cuDNN 9 with an NVIDIA GPU).\n"
        "================================================================================\n")
elseif(NOT MLXC_FOUND)
    if(MLXC_ROOT)
        set(_mlxf_root "MLXC_ROOT=${MLXC_ROOT}: no share/cmake/MLXC under it")
    elseif(DEFINED ENV{MLXC_ROOT})
        set(_mlxf_root "MLXC_ROOT=$ENV{MLXC_ROOT} (environment): no share/cmake/MLXC under it")
    else()
        set(_mlxf_root "MLXC_ROOT: not set")
    endif()
    set(_mlxf_deps "")
    foreach(_mlxf_kind "" "-cuda" "-cpu")
        set(_mlxf_one "${MLXF_DEPS_ROOT}/install${_mlxf_kind}")
        if(_mlxf_kind STREQUAL "-cuda" AND NOT _mlxf_cuda_line STREQUAL "")
            string(APPEND _mlxf_deps "    ${_mlxf_cuda_line}\n")
        elseif(EXISTS "${_mlxf_one}")
            string(APPEND _mlxf_deps "    ${_mlxf_one}: present, but holds no mlx-c\n")
        else()
            string(APPEND _mlxf_deps "    ${_mlxf_one}: absent\n")
        endif()
    endforeach()
    find_program(_mlxf_brew brew)
    if(_mlxf_brew)
        get_filename_component(_mlxf_brew_prefix "${_mlxf_brew}" DIRECTORY)
        get_filename_component(_mlxf_brew_prefix "${_mlxf_brew_prefix}" DIRECTORY)
        set(_mlxf_brew_line "Homebrew (${_mlxf_brew_prefix}): mlx-c not installed")
    else()
        set(_mlxf_brew_line "Homebrew: no brew on PATH")
    endif()
    message(FATAL_ERROR
        "================================================================================\n"
        "  mlx-fortran needs mlx-c (the C API of MLX) as a shared library, and none was found.\n"
        "  Searched:\n"
        "    ${_mlxf_root}\n"
        "${_mlxf_deps}"
        "    ${_mlxf_brew_line}\n"
        "  Provide it one way, then reconfigure (./compile_clean.sh, or rm -rf build && cmake -S . -B build):\n"
        "    the build's own:                    leave MLXC_ROOT unset and MLXF_BUILD_MLX ON (its default): the configure\n"
        "                                        fetches and builds the pinned MLX ${MLXF_MLX_PINNED_VERSION} and mlx-c ${MLXF_MLXC_PINNED_VERSION} into\n"
        "                                        ${MLXF_DEPS_ROOT}\n"
        "    macOS, Homebrew, no Xcode needed:   brew install mlx-c\n"
        "    by hand, the same recipe:           scripts/build_mlx_deps.sh   (macOS: Xcode's Metal toolchain. Linux: --cuda\n"
        "                                        with an NVIDIA GPU, CPU-only otherwise; its --help has the rest)\n"
        "    an install elsewhere:               MLXC_ROOT=<prefix holding share/cmake/MLXC> ./compile_clean.sh\n"
        "================================================================================\n")
endif()
if(NOT TARGET mlxc)
    message(FATAL_ERROR "The MLXC package config defines no mlxc target (${MLXC_DIR})")
endif()
# A static libmlxc links mlx privately and its exported config does not find mlx, so a consumer cannot
# link it; the shared library carries its own dependencies (mlx, libc++, Metal).
get_target_property(_mlxc_type mlxc TYPE)
if(NOT _mlxc_type STREQUAL "SHARED_LIBRARY")
    message(FATAL_ERROR "mlx-c at ${MLXC_DIR} is a ${_mlxc_type}; mlx-fortran needs the shared library "
        "(build it with -DBUILD_SHARED_LIBS=ON, as scripts/build_mlx_deps.sh and Homebrew do)")
endif()
get_target_property(MLXF_MLXC_LIBRARY mlxc LOCATION)
if(NOT MLXC_VERSION VERSION_EQUAL MLXF_MLXC_PINNED_VERSION)
    message(WARNING "mlx-c ${MLXC_VERSION} found; mlx-fortran is written against ${MLXF_MLXC_PINNED_VERSION}. "
        "The generated layer follows the headers found, the hand-written layer may not.")
endif()
# MLX's version, a build fact (BUILD_INFO_MLX of cmake/mlxf_build_info.inc.in), read from the three macros of the
# mlx/version.h that MLX installs beside mlx-c's headers. The library compares it with the version MLX reports at
# run time and stops at its first entry in a process whose MLX is another.
set(MLXF_MLX_VERSION "")
foreach(_mlxf_inc IN LISTS MLX_C_INCLUDE_DIRS)
    if(MLXF_MLX_VERSION STREQUAL "" AND EXISTS "${_mlxf_inc}/mlx/version.h")
        file(STRINGS "${_mlxf_inc}/mlx/version.h" _mlxf_version_lines REGEX "^#define MLX_VERSION_(MAJOR|MINOR|PATCH) ")
        set(_mlxf_parts "")
        foreach(_mlxf_part MAJOR MINOR PATCH)
            string(REGEX MATCH "#define MLX_VERSION_${_mlxf_part} ([0-9]+)" _mlxf_match "${_mlxf_version_lines}")
            if(_mlxf_match STREQUAL "")
                message(FATAL_ERROR "${_mlxf_inc}/mlx/version.h defines no MLX_VERSION_${_mlxf_part}: MLX's version "
                    "cannot be read")
            endif()
            list(APPEND _mlxf_parts "${CMAKE_MATCH_1}")
        endforeach()
        list(JOIN _mlxf_parts "." MLXF_MLX_VERSION)
    endif()
endforeach()
if(MLXF_MLX_VERSION STREQUAL "")
    message(FATAL_ERROR "No mlx/version.h beside mlx-c's headers (${MLX_C_INCLUDE_DIRS}): MLX's version, which the "
        "library compares with the MLX it runs on, cannot be read. Install MLX's headers with mlx-c.")
endif()
message(STATUS "MLX:                  ${MLXF_MLX_VERSION} (${MLX_C_INCLUDE_DIRS}/mlx/version.h)")
# Whether the MLX under mlx-c is a CUDA build, read from libmlx.so beside libmlxc: a CUDA build of MLX links NVIDIA's
# driver library (libcuda.so.1). Off Apple only, where MLX's GPU backend is Metal. MLXF_REQUIRE_GPU defaults ON then.
set(MLXF_MLX_CUDA OFF)
get_filename_component(_mlxf_mlxc_dir "${MLXF_MLXC_LIBRARY}" DIRECTORY)
if(NOT APPLE AND CMAKE_READELF AND EXISTS "${_mlxf_mlxc_dir}/libmlx.so")
    execute_process(COMMAND "${CMAKE_READELF}" -d "${_mlxf_mlxc_dir}/libmlx.so"
        OUTPUT_VARIABLE _mlxf_dynamic RESULT_VARIABLE _mlxf_readelf_status ERROR_QUIET)
    if(_mlxf_readelf_status EQUAL 0 AND _mlxf_dynamic MATCHES "\\[libcuda\\.so\\.1\\]")
        set(MLXF_MLX_CUDA ON)
        message(STATUS "MLX is a CUDA build (its libmlx.so links libcuda.so.1)")
    endif()
elseif(NOT APPLE)
    message(STATUS "No libmlx.so read beside ${MLXF_MLXC_LIBRARY}: whether MLX is a CUDA build is not known, and "
        "MLXF_REQUIRE_GPU defaults OFF")
endif()
# ------------------------------------------------------------------------------
# What a CUDA MLX needs at run time beyond the driver, provided here so that no program built on mlx-fortran needs a
# variable in its shell. MLX compiles its kernels with NVRTC:
#   - NVRTC opens libnvrtc-builtins by name, and libmlx.so's run path does not reach a library opened that way, so
#     every executable that links mlxf carries the builtins as a needed library (MLXF_CUDA_BUILTINS, linked by
#     src/CMakeLists.txt): the loader has it mapped when NVRTC asks for it;
#   - MLX reads the toolkit's headers from <prefix>/../nvidia/<cu13, or cuda_runtime for CUDA 12>/include before it
#     reads CUDA_HOME, CUDA_PATH or /usr/local/cuda: a link to the toolkit's include/ is made there unless something
#     is there already, so the headers are those of the toolkit MLX was built with whatever the shell names.
# The toolkit is the one MLX was built with, read from libmlx.so: the directory of its run path that holds the
# libnvrtc it needs.
# ------------------------------------------------------------------------------
set(MLXF_CUDA_LINK_PATH "")
set(MLXF_CUDA_BUILTINS "")
set(MLXF_CUDA_TOOLKIT "")
if(MLXF_MLX_CUDA)
    # Use the same indirect library search as the C link check, including for an existing MLX, with the Fortran
    # compiler's own directories (consumers link with it) ahead of the system's.
    if(NOT CMAKE_CROSSCOMPILING)
        execute_process(COMMAND "${MLXF_PYTHON3}" -I "${PROJECT_SOURCE_DIR}/scripts/cuda_link_path.py"
                "${_mlxf_mlxc_dir}/libmlx.so" ${CMAKE_Fortran_IMPLICIT_LINK_DIRECTORIES}
            OUTPUT_VARIABLE MLXF_CUDA_LINK_PATH OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
    endif()
    set(_mlxf_toolkit_lib "")
    if(_mlxf_dynamic MATCHES "\\[libnvrtc\\.so\\.([0-9]+)\\]")
        set(_mlxf_cuda_major "${CMAKE_MATCH_1}")
        if(_mlxf_dynamic MATCHES "(RUNPATH|RPATH)[^[]*\\[([^]]*)\\]")
            string(REPLACE ":" ";" _mlxf_runpath "${CMAKE_MATCH_2}")
            foreach(_mlxf_dir IN LISTS _mlxf_runpath)
                if(NOT _mlxf_toolkit_lib AND EXISTS "${_mlxf_dir}/libnvrtc.so.${_mlxf_cuda_major}")
                    set(_mlxf_toolkit_lib "${_mlxf_dir}")
                endif()
            endforeach()
        endif()
    endif()
    if(_mlxf_toolkit_lib)
        get_filename_component(MLXF_CUDA_TOOLKIT "${_mlxf_toolkit_lib}" DIRECTORY)
        file(GLOB _mlxf_builtins "${_mlxf_toolkit_lib}/libnvrtc-builtins.so.${_mlxf_cuda_major}.*")
        foreach(_mlxf_one IN LISTS _mlxf_builtins)
            if(_mlxf_one MATCHES "/libnvrtc-builtins\\.so\\.[0-9]+\\.[0-9]+$")
                set(MLXF_CUDA_BUILTINS "${_mlxf_one}")
            endif()
        endforeach()
    endif()
    if(MLXF_CUDA_BUILTINS)
        list(APPEND CMAKE_INSTALL_RPATH "${_mlxf_toolkit_lib}")
        message(STATUS "CUDA toolkit of this MLX: ${MLXF_CUDA_TOOLKIT}; executables link ${MLXF_CUDA_BUILTINS}")
    else()
        message(WARNING "The CUDA toolkit this MLX was built with is not found through libmlx.so's run path "
            "(${_mlxf_mlxc_dir}/libmlx.so): programs then need its lib64 on LD_LIBRARY_PATH for NVRTC's builtins "
            "and CUDA_HOME for its headers (MLX's variable).")
    endif()
    if(MLXF_CUDA_TOOLKIT)
        if(_mlxf_cuda_major EQUAL 12)
            set(_mlxf_cudart_dir cuda_runtime)
        else()
            set(_mlxf_cudart_dir "cu${_mlxf_cuda_major}")
        endif()
        get_filename_component(_mlxf_mlx_root "${_mlxf_mlxc_dir}" DIRECTORY)
        get_filename_component(_mlxf_headers "${_mlxf_mlx_root}/../nvidia/${_mlxf_cudart_dir}/include" ABSOLUTE)
        # Pixi installs the CUDA runtime headers under the target triple.
        set(_mlxf_cuda_include "${MLXF_CUDA_TOOLKIT}/include")
        set(_mlxf_target_include "${MLXF_CUDA_TOOLKIT}/targets/${CMAKE_SYSTEM_PROCESSOR}-linux/include")
        if(NOT EXISTS "${_mlxf_cuda_include}/cuda_bf16.h" AND EXISTS "${_mlxf_target_include}/cuda_bf16.h")
            set(_mlxf_cuda_include "${_mlxf_target_include}")
        endif()
        # a link of an earlier configure that names another toolkit (MLX rebuilt with it) is made again
        if(IS_SYMLINK "${_mlxf_headers}")
            file(READ_SYMLINK "${_mlxf_headers}" _mlxf_linked)
            if(NOT _mlxf_linked STREQUAL "${_mlxf_cuda_include}")
                file(REMOVE "${_mlxf_headers}")
            endif()
        endif()
        if(EXISTS "${_mlxf_headers}")
            message(STATUS "MLX reads the CUDA headers from ${_mlxf_headers}")
        else()
            get_filename_component(_mlxf_headers_dir "${_mlxf_headers}" DIRECTORY)
            execute_process(COMMAND "${CMAKE_COMMAND}" -E make_directory "${_mlxf_headers_dir}"
                RESULT_VARIABLE _mlxf_link_status OUTPUT_QUIET ERROR_QUIET)
            if(_mlxf_link_status EQUAL 0)
                file(CREATE_LINK "${_mlxf_cuda_include}" "${_mlxf_headers}" SYMBOLIC RESULT _mlxf_link_status)
            endif()
            if(_mlxf_link_status EQUAL 0)
                message(STATUS "Linked ${_mlxf_headers} to ${_mlxf_cuda_include}: MLX reads the CUDA headers "
                    "there, and no program needs CUDA_HOME")
            else()
                message(WARNING "No link could be made at ${_mlxf_headers} (${_mlxf_link_status}): programs need "
                    "CUDA_HOME=${MLXF_CUDA_TOOLKIT} in their shell (MLX's variable) to compile kernels.")
            endif()
        endif()
    endif()
    # A driver of an older major CUDA release than the one MLX was built with opens no GPU (cudaGetDeviceCount
    # fails with cudaErrorInsufficientDriver): MLX counts none, and the device tests fail under MLXF_REQUIRE_GPU.
    # The driver's release is the "CUDA Version" of nvidia-smi's header; without nvidia-smi nothing is said.
    find_program(MLXF_NVIDIA_SMI nvidia-smi)
    mark_as_advanced(MLXF_NVIDIA_SMI)
    if(_mlxf_cuda_major AND MLXF_NVIDIA_SMI AND NOT CMAKE_CROSSCOMPILING)
        execute_process(COMMAND "${MLXF_NVIDIA_SMI}" OUTPUT_VARIABLE _mlxf_smi RESULT_VARIABLE _mlxf_smi_status
            ERROR_QUIET)
        set(_mlxf_driver_cuda "")
        if(_mlxf_smi_status EQUAL 0 AND _mlxf_smi MATCHES "CUDA Version: *([0-9]+)\\.([0-9]+)")
            set(_mlxf_driver_cuda "${CMAKE_MATCH_1}.${CMAKE_MATCH_2}")
            set(_mlxf_driver_major "${CMAKE_MATCH_1}")
        endif()
        if(_mlxf_driver_cuda AND _mlxf_driver_major LESS _mlxf_cuda_major)
            message(WARNING "MLX is a CUDA ${_mlxf_cuda_major} build (${_mlxf_mlxc_dir}/libmlx.so), and this "
                "machine's NVIDIA driver supports CUDA ${_mlxf_driver_cuda} (nvidia-smi): MLX opens no GPU here. The "
                "device tests fail under MLXF_REQUIRE_GPU (ON for a CUDA build) and skip without it. To test on this "
                "machine's CPU, build the suite against a CPU-only MLX:\n"
                "  scripts/build_mlx_deps.sh --cpu-only\n"
                "  ./compile_clean.sh -DMLXC_ROOT=${MLXF_DEPS_ROOT}/install-cpu -DMLXF_REQUIRE_GPU=OFF\n"
                "To test the GPU, install a driver for CUDA ${_mlxf_cuda_major}, or build MLX with a toolkit the "
                "driver supports (scripts/build_mlx_deps.sh --cuda).")
        endif()
    endif()
endif()
# libmlxc and libmlx are named @rpath/... when built from source; CMAKE_INSTALL_RPATH_USE_LINK_PATH adds
# only directories outside the project, and the checkout's .deps/install is inside it, so installed executables get
# the mlx-c library directory explicitly (dyld searches the executable's rpaths for libmlx too).
list(APPEND CMAKE_INSTALL_RPATH "${MLX_C_LIBRARY_DIRS}")

# ------------------------------------------------------------------------------
# OpenMP: only so that the library can refuse calls from inside a parallel region (the !$ lines)
# ------------------------------------------------------------------------------
if(USE_OPENMP)
    find_package(OpenMP COMPONENTS Fortran)
    if(NOT OpenMP_Fortran_FOUND)
        message(FATAL_ERROR
            "${CMAKE_Fortran_COMPILER} cannot build an OpenMP program.\n"
            "  macOS: brew reinstall gcc (Homebrew's GCC ships libgomp)\n"
            "  The compiler's own error is in CMakeFiles/CMakeConfigureLog.yaml of the build directory.\n"
            "  Without OpenMP (calls from inside a parallel region are then not refused): -DUSE_OPENMP=OFF")
    endif()
endif()

# ------------------------------------------------------------------------------
# A CUDA build of MLX linked where NVIDIA's driver is not installed (build only): libmlx.so needs the driver's
# libcuda.so.1, and MLXF_CUDA_STUB_DIR names a directory holding libcuda.so.1, the toolkit's stub
# (scripts/build_mlx_deps.sh --cuda makes <prefix>/cuda-stub there and names it in mlxf_deps.txt). Only the linker
# reads it (-rpath-link), never the loader: what links this way runs only where the driver is. Refused where the
# loader finds the driver, which needs no stub.
# ------------------------------------------------------------------------------
set(MLXF_CUDA_STUB_DIR "" CACHE PATH
    "Build only: a directory holding libcuda.so.1 (the CUDA toolkit's stub) to link against a CUDA MLX without a driver")
if(MLXF_CUDA_STUB_DIR)
    if(APPLE)
        message(FATAL_ERROR "MLXF_CUDA_STUB_DIR is for a CUDA build of MLX on Linux; unset it on macOS")
    endif()
    if(NOT EXISTS "${MLXF_CUDA_STUB_DIR}/libcuda.so.1")
        message(FATAL_ERROR "MLXF_CUDA_STUB_DIR=${MLXF_CUDA_STUB_DIR} holds no libcuda.so.1 (the toolkit's "
            "lib64/stubs/libcuda.so under that name: scripts/build_mlx_deps.sh --cuda makes <prefix>/cuda-stub)")
    endif()
    execute_process(COMMAND "${MLXF_PYTHON3}" -I -c "import ctypes; ctypes.CDLL('libcuda.so.1')"
        RESULT_VARIABLE _mlxf_driver_status OUTPUT_QUIET ERROR_QUIET)
    if(_mlxf_driver_status EQUAL 0)
        message(FATAL_ERROR "The loader finds NVIDIA's driver (libcuda.so.1) on this host, so the link needs no stub: "
            "reconfigure with -DMLXF_CUDA_STUB_DIR= (MLXF_CUDA_STUB_DIR is for hosts without a driver)")
    endif()
    target_link_options(mlxf_build_flags INTERFACE "LINKER:-rpath-link,${MLXF_CUDA_STUB_DIR}")
    message(STATUS "Linking through the CUDA driver's stub in ${MLXF_CUDA_STUB_DIR}: build only, nothing runs here")
elseif(MLXF_MLX_CUDA)
    execute_process(COMMAND "${MLXF_PYTHON3}" -I -c "import ctypes; ctypes.CDLL('libcuda.so.1')"
        RESULT_VARIABLE _mlxf_driver_status OUTPUT_QUIET ERROR_QUIET)
    if(NOT _mlxf_driver_status EQUAL 0)
        message(STATUS "No NVIDIA driver (libcuda.so.1) here: an executable links against this CUDA MLX only "
            "through the toolkit's stub, -DMLXF_CUDA_STUB_DIR=<the mlx-c prefix>/cuda-stub (build only)")
    endif()
endif()
