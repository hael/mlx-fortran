cmake_minimum_required(VERSION 3.25 FATAL_ERROR)

# Helper modules first; pick a GNU toolchain before project() unless the user set compilers.
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}/cmake")
include(AutoDetectGCC)

# ------------------------------------------------------------------------------
# Project
# ------------------------------------------------------------------------------
project(mlx_fortran
    VERSION 0.1.0
    DESCRIPTION "A modern Fortran interface to the MLX array framework"
    HOMEPAGE_URL "https://github.com/hael/mlx-fortran"
    LANGUAGES Fortran C)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# ------------------------------------------------------------------------------
# Build options
# ------------------------------------------------------------------------------
option(BUILD_TESTS       "Build mlxf_test_exec and the *_tester modules" ON)
option(USE_OPENMP        "Compile with OpenMP so that calls from a worker thread of a parallel region are refused" ON)
option(FORTLS            "Install the fortls Fortran language server and its Claude Code plugin in the build tree" ON)
option(MLXF_WERROR       "Treat compiler warnings as errors (CI)" OFF)
option(MLXF_DEBUG_TRAPS  "Debug build: trap invalid, zero and overflow; initialise reals to signalling NaN" OFF)
# MLXF_REQUIRE_GPU is declared after the dependencies, whose CUDA build of MLX makes it default ON
# The mlx-c release the hand-written layer is written against; another one configures with a warning.
set(MLXF_MLXC_PINNED_VERSION 0.8.0)
# The MLX that mlx-c release pins, and the SHA-256 of GitHub's archives of the two tags
# (https://github.com/ml-explore/<repo>/archive/refs/tags/v<version>.tar.gz): what the configure fetches and builds
# when a checkout holds no mlx-c (cmake/BuildMLX.cmake). A sum changes only with its version, after the new
# archive's tree is compared with the tag; scripts/build_mlx_deps.sh and the CI name the same tags (rule mlxpin).
set(MLXF_MLX_PINNED_VERSION 0.32.4)
set(MLXF_MLX_COMMIT 36969c094354086e15d2a327a9c50feb20b9cf11)
set(MLXF_MLXC_COMMIT a26f2d584a14ec619ae8db9a09be03becd47598a)
set(MLXF_MLX_PINNED_SHA256 0276db8d7bf1af8db6d4ae25c7c550abea4d5b3b6a16207610a5d4a0c19fe1a0)
set(MLXF_MLXC_PINNED_SHA256 ea6251d37968ec3a7975982d2eb38b008ee2a6bfa75bee1132cae178a39765e2)
set(MLXF_BUILD_MLX ON CACHE STRING
    "MLX selection (ON: pinned native backend; CPU: pinned CPU-only; OFF: installed only)")
set_property(CACHE MLXF_BUILD_MLX PROPERTY STRINGS ON CPU OFF)
# Only the build's own MLX, for a consumer that pins every library it links (SIMPLE): the search for mlx-c leaves out
# MLXC_ROOT and the system's prefixes (Homebrew's among them), so the pinned MLX and mlx-c in MLXF_DEPS_ROOT are taken,
# or built when absent, on every platform alike (cmake/Dependencies.cmake).
option(MLXF_OWN_MLX "Take only the MLX and mlx-c built into MLXF_DEPS_ROOT, never an mlx-c installed elsewhere" OFF)
# The dependency directory: where the build keeps its own MLX and mlx-c (the prefixes install, install-cuda and
# install-cpu), the archives it fetched (downloads), the scratch and the logs of their build, and off macOS the
# tests' temporary files. The checkout's .deps by default. A build that fetches the library as a release archive
# (SIMPLE's, as it fetches OpenBLAS) names a directory of its own that outlives the extracted source and the build
# tree, so that MLX is built once and found by every later build; nothing else in the library names .deps
# (rule depsroot).
set(MLXF_DEPS_ROOT "${PROJECT_SOURCE_DIR}/.deps" CACHE PATH
    "The dependency directory: the build's own MLX and mlx-c, their archives, scratch and logs")
if(NOT IS_ABSOLUTE "${MLXF_DEPS_ROOT}")
    message(FATAL_ERROR "MLXF_DEPS_ROOT=${MLXF_DEPS_ROOT} is not an absolute path")
endif()

# ------------------------------------------------------------------------------
# Install layout and default build type
# ------------------------------------------------------------------------------
include(GNUInstallDirs)
# Paths are the library's own (PROJECT_*), never CMAKE_SOURCE_DIR or CMAKE_BINARY_DIR, so that a parent project
# can add_subdirectory() it (rule cmakeroot); the defaults below are set only when it is the top-level project.
if(PROJECT_IS_TOP_LEVEL AND CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
    set(CMAKE_INSTALL_PREFIX "${PROJECT_BINARY_DIR}" CACHE PATH "Installation prefix" FORCE)
endif()
if(PROJECT_IS_TOP_LEVEL AND NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS Debug Release RelWithDebInfo MinSizeRel)
endif()

# ------------------------------------------------------------------------------
# Generated-source directory (each target owns its module directory: mlxf_add_library)
# ------------------------------------------------------------------------------
set(MLXF_GEN_DIR "${PROJECT_BINARY_DIR}/gen")
file(MAKE_DIRECTORY "${MLXF_GEN_DIR}")

# ------------------------------------------------------------------------------
# Compiler configuration and dependencies (mlx-c, OpenMP, Python for the scripts)
# ------------------------------------------------------------------------------
include(CompilerConfig)
include(Dependencies)
# On a development Mac, and with a CUDA build of MLX, the device tests must run: a session that cannot open a GPU
# fails them instead of skipping (the CI's virtual runners set it OFF).
if((APPLE AND CMAKE_SYSTEM_PROCESSOR MATCHES "arm64|aarch64") OR MLXF_MLX_CUDA)
    set(_mlxf_require_gpu_default ON)
else()
    set(_mlxf_require_gpu_default OFF)
endif()
option(MLXF_REQUIRE_GPU  "Fail the device tests when no GPU can be opened (a compile definition of mlxf_test_exec)"
    ${_mlxf_require_gpu_default})

# Build facts the library reports at run time (mlxf_version)
configure_file(
    "${PROJECT_SOURCE_DIR}/cmake/mlxf_build_info.inc.in"
    "${MLXF_GEN_DIR}/mlxf_build_info.inc"
    @ONLY)
# The source's commit and whether its tree has uncommitted edits (cmake/SourceRecord.cmake), taken here and again
# at every build: a parent's build refreshes the library from a source that moves without configuring it again.
# mlxf_build_description() reports it and the installed package carries it; neither file is rewritten, and so
# nothing is compiled or installed, while the record stays the same. Only the include is named as the target's
# product: an install rule may not take a file that a target merely produces on the side.
find_package(Git QUIET)
set(_mlxf_git "")
if(Git_FOUND)
    set(_mlxf_git "${GIT_EXECUTABLE}")
endif()
set(_mlxf_source_record "${CMAKE_COMMAND}" "-DSOURCE_DIR=${PROJECT_SOURCE_DIR}" "-DGIT=${_mlxf_git}"
    "-DINC=${MLXF_GEN_DIR}/mlxf_source_info.inc" "-DRECORD=${PROJECT_BINARY_DIR}/mlxfSourceRecord.cmake"
    -P "${PROJECT_SOURCE_DIR}/cmake/SourceRecord.cmake")
execute_process(COMMAND ${_mlxf_source_record} RESULT_VARIABLE _mlxf_source_record_status)
if(NOT _mlxf_source_record_status EQUAL 0)
    message(FATAL_ERROR "cmake/SourceRecord.cmake failed: the source's commit was not recorded")
endif()
add_custom_target(mlxf_source_record ALL COMMAND ${_mlxf_source_record}
    BYPRODUCTS "${MLXF_GEN_DIR}/mlxf_source_info.inc" VERBATIM)

# ------------------------------------------------------------------------------
# Subdirectories. Testing is enabled before test/ so that its add_test calls register.
# ------------------------------------------------------------------------------
if(BUILD_TESTS)
    enable_testing()
endif()
add_subdirectory(src)      # the library target mlxf
if(BUILD_TESTS)
    add_subdirectory(test) # mlxf_test_exec (with the testers) and the CTest entries
endif()
add_subdirectory(scripts)  # fortls for Claude Code

# Installed consumers need only mlxf.mod, the archive and these dependency/compiler facts.
include(CMakePackageConfigHelpers)
set(MLXF_CMAKE_INSTALL_DIR "${CMAKE_INSTALL_LIBDIR}/cmake/mlxf")
configure_package_config_file(cmake/mlxfConfig.cmake.in
    "${PROJECT_BINARY_DIR}/mlxfConfig.cmake"
    INSTALL_DESTINATION "${MLXF_CMAKE_INSTALL_DIR}")
write_basic_package_version_file("${PROJECT_BINARY_DIR}/mlxfConfigVersion.cmake"
    VERSION "${PROJECT_VERSION}" COMPATIBILITY SameMajorVersion)
install(EXPORT mlxfTargets NAMESPACE mlxf:: DESTINATION "${MLXF_CMAKE_INSTALL_DIR}" COMPONENT mlxf)
install(FILES cmake/MLXCIdentity.cmake "${PROJECT_BINARY_DIR}/mlxfConfig.cmake" "${PROJECT_BINARY_DIR}/mlxfConfigVersion.cmake"
    "${PROJECT_BINARY_DIR}/mlxfSourceRecord.cmake" DESTINATION "${MLXF_CMAKE_INSTALL_DIR}" COMPONENT mlxf)
set(MLXF_PC_OPENMP "")
if(USE_OPENMP)
    set(MLXF_PC_OPENMP "${OpenMP_Fortran_FLAGS}")
endif()
# CUDA consumers need the same indirect library search and NVRTC builtins as the CMake target.
set(MLXF_PC_CUDA "")
if(MLXF_CUDA_LINK_PATH)
    set(MLXF_PC_CUDA "-Wl,-rpath-link,${MLXF_CUDA_LINK_PATH}")
endif()
if(MLXF_CUDA_BUILTINS)
    get_filename_component(_mlxf_builtins_dir "${MLXF_CUDA_BUILTINS}" DIRECTORY)
    string(APPEND MLXF_PC_CUDA " -Wl,--push-state,--no-as-needed ${MLXF_CUDA_BUILTINS} -Wl,--pop-state -Wl,-rpath,${_mlxf_builtins_dir}")
endif()
configure_file(cmake/mlxf.pc.in "${PROJECT_BINARY_DIR}/mlxf.pc" @ONLY)
install(FILES "${PROJECT_BINARY_DIR}/mlxf.pc" DESTINATION "${CMAKE_INSTALL_LIBDIR}/pkgconfig" COMPONENT mlxf)
# the lifetime checker consumers run on their own sources, with the analysis module the repository's rules share
install(PROGRAMS scripts/check_consumer.py DESTINATION "${CMAKE_INSTALL_DATADIR}/mlxf" COMPONENT mlxf)
install(FILES scripts/mlxf_consumer_checks.py DESTINATION "${CMAKE_INSTALL_DATADIR}/mlxf" COMPONENT mlxf)

# ------------------------------------------------------------------------------
# Testing
# ------------------------------------------------------------------------------
if(BUILD_TESTS)
    # `make check` is the fast gate by hand: the same gate every compile_*.sh runs between build and
    # install unless given --exclude-tests (scripts/run_fast_gate.sh).
    add_custom_target(check
        COMMAND "${PROJECT_SOURCE_DIR}/scripts/run_fast_gate.sh" "${PROJECT_BINARY_DIR}"
        USES_TERMINAL)
endif()

# ------------------------------------------------------------------------------
# Summary
# ------------------------------------------------------------------------------
message(STATUS "========================================")
message(STATUS "mlx-fortran configuration summary")
message(STATUS "========================================")
message(STATUS "Version:              ${PROJECT_VERSION}")
message(STATUS "Build type:           ${CMAKE_BUILD_TYPE}")
message(STATUS "Install prefix:       ${CMAKE_INSTALL_PREFIX}")
message(STATUS "Fortran compiler:     ${CMAKE_Fortran_COMPILER} (${CMAKE_Fortran_COMPILER_ID} ${CMAKE_Fortran_COMPILER_VERSION})")
message(STATUS "C compiler:           ${CMAKE_C_COMPILER} (${CMAKE_C_COMPILER_ID} ${CMAKE_C_COMPILER_VERSION})")
message(STATUS "----------------------------------------")
message(STATUS "mlx-c:                ${MLXC_VERSION} (${MLXF_MLXC_LIBRARY})")
message(STATUS "mlx-c headers:        ${MLX_C_INCLUDE_DIRS}")
message(STATUS "OpenMP:               ${USE_OPENMP}")
message(STATUS "Build tests:          ${BUILD_TESTS}")
message(STATUS "Require a GPU:        ${MLXF_REQUIRE_GPU}")
message(STATUS "Warnings as errors:   ${MLXF_WERROR}")
message(STATUS "========================================")
