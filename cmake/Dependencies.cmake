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
# The default backend is exclusive. Only OFF without a named root searches installed packages.
include(MLXCIdentity)
include(BuildMLX)
string(TOUPPER "${MLXF_BUILD_MLX}" _mode)
if(NOT _mode MATCHES "^(ON|OFF|CPU)$")
    message(FATAL_ERROR "MLXF_BUILD_MLX must be ON, CPU or OFF (got '${MLXF_BUILD_MLX}').")
endif()
# NVIDIA's driver, as the loader finds it: what makes a CUDA MLX runnable here, and the backend of an own build
set(MLXF_NVIDIA_DRIVER OFF)
if(NOT APPLE)
    execute_process(COMMAND "${MLXF_PYTHON3}" -I -c "import ctypes; ctypes.CDLL('libcuda.so.1')"
        RESULT_VARIABLE _mlxf_driver_status OUTPUT_QUIET ERROR_QUIET)
    if(_mlxf_driver_status EQUAL 0)
        set(MLXF_NVIDIA_DRIVER ON)
    endif()
endif()
if(_mode STREQUAL "CPU" OR (NOT APPLE AND NOT MLXF_NVIDIA_DRIVER))
    set(_kind cpu)
    set(_own "${MLXF_DEPS_ROOT}/install-cpu")
elseif(APPLE)
    set(_kind metal)
    set(_own "${MLXF_DEPS_ROOT}/install")
else()
    set(_kind cuda)
    set(_own "${MLXF_DEPS_ROOT}/install-cuda")
endif()
set(_prefix "${MLXC_ROOT}")
if(NOT _prefix)
    set(_prefix "$ENV{MLXC_ROOT}")
endif()
if(MLXF_OWN_MLX AND _prefix)
    message(STATUS "MLXF_OWN_MLX ignores MLXC_ROOT=${_prefix}")
    set(_prefix "")
endif()
set(_managed FALSE)
if(NOT _prefix AND (MLXF_OWN_MLX OR NOT _mode STREQUAL "OFF"))
    set(_prefix "${_own}")
    set(_managed TRUE)
    mlxf_refresh_prefix("${_prefix}" "${_kind}")
endif()

# mlx-c calls find_package_handle_standard_args(MLX_C ...) in package MLXC.
set(FPHSA_NAME_MISMATCHED TRUE)
unset(MLX_C_LIBRARY CACHE)
if(_prefix)
    get_filename_component(_prefix "${_prefix}" ABSOLUTE)
    mlxf_select_prefix("${_prefix}")
    find_package(MLXC CONFIG QUIET PATHS "${_prefix}/share/cmake/MLXC" NO_DEFAULT_PATH)
else()
    find_package(MLXC CONFIG QUIET HINTS "${_own}")
    if(NOT MLXC_FOUND AND NOT MLXC_DIR)
        find_package(MLXC CONFIG QUIET PATHS "${MLXF_DEPS_ROOT}/install-cpu" NO_DEFAULT_PATH)
    endif()
endif()
unset(FPHSA_NAME_MISMATCHED)
if(NOT MLXC_FOUND)
    message(FATAL_ERROR "No usable shared mlx-c (selected prefix '${_prefix}', MLXF_BUILD_MLX=${_mode}). "
        "${MLXC_NOT_FOUND_MESSAGE} Set MLXC_ROOT to a prefix with share/cmake/MLXC, or unset it and "
        "use MLXF_BUILD_MLX=ON to build the pinned pair.")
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
# Record what actually supplied the generated bindings. Reconfigure after in-place
# header or recipe changes and regenerate also when switching to older headers.
get_filename_component(MLXF_PREFIX "${MLX_C_INCLUDE_DIRS}" DIRECTORY)
if(NOT _prefix)
    set(_prefix "${MLXF_PREFIX}")
endif()
mlxf_package_paths("${_prefix}" _match)
if(NOT _match)
    message(FATAL_ERROR "mlx-c paths outside ${_prefix}: ${MLXC_DIR}, ${MLX_C_INCLUDE_DIRS}, ${MLXF_MLXC_LIBRARY}")
endif()
set(MLXF_FAST_HEADER "${MLX_C_INCLUDE_DIRS}/mlx/c/fast.h")
file(REAL_PATH "${MLXF_FAST_HEADER}" MLXF_REAL_FAST)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${MLXF_FAST_HEADER}"
    "${MLX_C_INCLUDE_DIRS}/mlx/version.h" "${PROJECT_SOURCE_DIR}/scripts/build_mlx_deps.sh")
mlxf_attention("${MLXF_FAST_HEADER}" MLXF_ATTENTION_ARITY)
if(MLXF_ATTENTION_ARITY STREQUAL "unknown")
    message(FATAL_ERROR "Unknown mlx-c attention prototype in ${MLXF_FAST_HEADER}. Use a supported mlx-c and rebuild mlx-fortran.")
endif()
if(EXISTS "${MLXF_PREFIX}/mlxf_deps.txt")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${MLXF_PREFIX}/mlxf_deps.txt")
endif()
mlxf_identity("${MLXF_PREFIX}" "${MLXF_ATTENTION_ARITY}" MLXF_IDENTITY)
set(_backend cpu)
if(MLXF_MLX_CUDA)
    set(_backend cuda)
elseif(APPLE AND EXISTS "${MLXF_PREFIX}/lib/mlx.metallib")
    set(_backend metal)
endif()
set(_verified no)
mlxf_prefix_reason("${MLXF_PREFIX}" "${_backend}" _reason)
if(NOT _reason AND MLXF_MLX_VERSION VERSION_EQUAL MLXF_MLX_PINNED_VERSION
        AND MLXC_VERSION VERSION_EQUAL MLXF_MLXC_PINNED_VERSION)
    set(_verified yes)
endif()
if(_managed AND (NOT _verified OR NOT _backend STREQUAL _kind))
    message(FATAL_ERROR "Cannot verify the pinned ${_kind} pair in ${MLXF_PREFIX} (found ${_backend}). ${_reason}")
endif()
message(STATUS "mlx-c attention: ${MLXF_ATTENTION_ARITY} arguments (${MLXF_FAST_HEADER})")
message(STATUS "mlx-c library: ${MLXF_MLXC_LIBRARY}, verified pin: ${_verified} (${_backend})")
configure_file("${PROJECT_SOURCE_DIR}/cmake/mlxf_dependencies.txt.in" "${PROJECT_BINARY_DIR}/mlxf_dependencies.txt" @ONLY)

# CUDA executables need NVRTC's builtins at launch and a matching toolkit header directory.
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
# GNU Fortran links for the major OS release. Lowering MLX to that target can drop NAX
# kernels. Use the actual minimum of the pinned Metal library for default consumer links.
set(MLXF_MACOS_LINK_OPTION "")
if(APPLE AND _verified AND _backend STREQUAL "metal")
    execute_process(COMMAND /usr/bin/otool -l "${MLXF_MLXC_LIBRARY}" OUTPUT_VARIABLE _load_commands
        COMMAND_ERROR_IS_FATAL ANY)
    if(NOT _load_commands MATCHES "minos +([0-9.]+)")
        message(FATAL_ERROR "Cannot read the macOS deployment target of ${MLXF_MLXC_LIBRARY}")
    endif()
    if(CMAKE_MATCH_1 VERSION_GREATER MLXF_MACOS_TARGET)
        set(MLXF_MACOS_LINK_OPTION "-mmacosx-version-min=${CMAKE_MATCH_1}")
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
