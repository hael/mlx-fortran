# test/CMakeLists.txt
#
# mlxf_test_exec, the one test executable: its program, the test-only sources of src/ (src/test/ and the
# *_tester.f90 beside the modules they test; src/CMakeLists.txt keeps them out of the library) and the
# CTest entries. Its modules go to their own directory, so installing the library never installs one.
#
# Checks are free, processes are budgeted (XEMA): a CTest entry is an isolation unit, not an assertion.
# Checks grow inside the existing area suites (src/test/framework/mlxf_test_registry.f90); a new entry needs a
# reason in its registration comment and raises MLXF_CTEST_BUDGET below, which configuration holds to the
# registered count. The budget changes only with an owner decision or a plan that names the entry.
# scripts/check_test_registry.py holds the areas here and in the registry to each other. The fast label as
# a whole stays under 60 s of real time, 90 s in a Debug build (scripts/run_fast_gate.sh); an entry above
# 0.5 s in Release says why in its registration comment.

# The ABI probe (unit_core, sub-suite abi): the interfaces of src/test/framework/mlxf_abi_probe.h, generated with the library's
# mapping table into gen_test/ (never the library's gen/), and its echo functions compiled by Apple's clang, the
# compiler of mlx-c, as an object of this executable: CMake's C compiler is GCC, whose ABI agrees with GNU Fortran's
# by construction. Elsewhere than macOS the C compiler of the build stands in for Apple's clang.
set(_probe_header "${PROJECT_SOURCE_DIR}/src/test/framework/mlxf_abi_probe.h")
set(_probe_c      "${PROJECT_SOURCE_DIR}/src/test/framework/mlxf_abi_probe.c")
set(_probe_dir    "${PROJECT_BINARY_DIR}/gen_test")
set(_probe_f90    "${_probe_dir}/mlxf_c_abi_probe.f90")
set(_probe_obj    "${_probe_dir}/mlxf_abi_probe.o")
file(MAKE_DIRECTORY "${_probe_dir}")
file(GLOB _probe_mlxc_headers CONFIGURE_DEPENDS "${MLX_C_INCLUDE_DIRS}/mlx/c/*.h")
add_custom_command(
    OUTPUT "${_probe_f90}"
    COMMAND "${MLXF_PYTHON3}" -I "${PROJECT_SOURCE_DIR}/scripts/gen_mlxc_bindings.py" "${MLX_C_INCLUDE_DIRS}"
            "${_probe_dir}" --probe "${_probe_header}"
    DEPENDS "${_probe_header}" "${PROJECT_SOURCE_DIR}/scripts/gen_mlxc_bindings.py" ${_probe_mlxc_headers}
    COMMENT "Generating the ABI probe's interfaces (mlxf_c_abi_probe)"
    VERBATIM)
if(APPLE)
    # the target of GNU's linker (cmake/CompilerConfig.cmake)
    set(_probe_cc xcrun clang "-mmacosx-version-min=${MLXF_MACOS_TARGET}")
    set(_probe_system "")
else()
    set(_probe_cc "${CMAKE_C_COMPILER}")
    # mlx-c's array.h defines a static it does not use, which GCC reports in every file that includes it: GCC reads a
    # directory named by -isystem and -I as a system directory, so mlx-c's headers are a dependency's and the
    # probe's own code keeps every warning
    set(_probe_system -isystem "${MLX_C_INCLUDE_DIRS}")
endif()
add_custom_command(
    OUTPUT "${_probe_obj}"
    COMMAND ${_probe_cc} -std=c11 -O1 -Wall -Wextra -Werror ${_probe_system} "-I${MLX_C_INCLUDE_DIRS}" -c "${_probe_c}"
            -o "${_probe_obj}"
    DEPENDS "${_probe_c}" "${_probe_header}" ${_probe_mlxc_headers}
    COMMENT "Compiling the ABI probe's echo functions with the compiler of mlx-c"
    VERBATIM)
set_source_files_properties("${_probe_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

add_executable(mlxf_test_exec "${CMAKE_CURRENT_SOURCE_DIR}/mlxf_test_exec.f90" ${MLXF_TEST_ONLY_SOURCES}
    "${_probe_f90}" "${_probe_obj}")
set(_moddir "${PROJECT_BINARY_DIR}/modules/mlxf_test_exec")
file(MAKE_DIRECTORY "${_moddir}")
set_target_properties(mlxf_test_exec PROPERTIES
    LINKER_LANGUAGE          Fortran
    Fortran_MODULE_DIRECTORY "${_moddir}")
# the library's own tests import its private modules (testers are submodules of the modules they test); a
# target that only links mlxf sees mlxf.mod alone (src/CMakeLists.txt)
# Bake the configured dependency facts into workflow records, even for a copied executable.
file(STRINGS "${PROJECT_BINARY_DIR}/mlxf_dependencies.txt" _facts)
set(_context "")
foreach(_fact IN LISTS _facts)
    string(REPLACE "'" "''" _fact "${_fact}")
    string(REGEX MATCH "^([^ ]+) (.*)$" _matched "${_fact}")
    string(APPEND _context "call rec%add('build ${CMAKE_MATCH_1}', '${CMAKE_MATCH_2}')\n")
endforeach()
file(CONFIGURE OUTPUT "${MLXF_GEN_DIR}/mlxf_bench_dependencies.inc" CONTENT "${_context}" @ONLY)
target_include_directories(mlxf_test_exec PRIVATE "${PROJECT_BINARY_DIR}/modules/mlxf" "${MLXF_GEN_DIR}")
target_link_libraries(mlxf_test_exec PRIVATE mlxf mlxf_build_flags)
# Pixi's macOS Fortran driver supplies the runtime path already. Apply the
# same driver option to the installed-consumer probes in check_install.sh.
set(_driver_flag "")
if(APPLE)
    get_filename_component(_fc_bin "${CMAKE_Fortran_COMPILER}" DIRECTORY)
    if(EXISTS "${_fc_bin}/../conda-meta")
        set(_driver_flag -nodefaultrpaths)
        target_link_options(mlxf_test_exec PRIVATE "${_driver_flag}")
    endif()
endif()
set(MLXF_TEST_DRIVER_FLAG "${_driver_flag}" CACHE INTERNAL "Fortran link option for test executables")
# MLXF_REQUIRE_GPU (CMakeLists.txt) is a compile definition, not an environment variable: the library and its
# tests read no variable of their own. With it, a session that cannot open a GPU fails the device tests.
if(MLXF_REQUIRE_GPU)
    target_compile_definitions(mlxf_test_exec PRIVATE MLXF_REQUIRE_GPU)
endif()
# USE_MLX: the glue submodules of the toys (src/test/toys/*/mlxf_toy_*_mlx.f90) hold their bodies under it and stubs
# beside them, as SIMPLE holds a device body under USE_OPENMP_OFFLOAD. This executable always has MLX; the project
# test/offstate compiles the same files without the definition and without the library.
target_compile_definitions(mlxf_test_exec PRIVATE USE_MLX)
# The golden files, test/golden/mlx-<version>/<name>.hex: files this library wrote at each pin, as text. The
# sub-suites golden and golden_functions of unit_io read every directory present (MLXF_GOLDEN_VERSIONS, the versions
# separated by blanks, globbed again at each build) under MLXF_GOLDEN_DIR; `mlxf_test_exec golden=<dir>` writes the
# set of the MLX it runs on into <dir>/mlx-<version>.
file(GLOB _mlxf_golden_dirs LIST_DIRECTORIES true CONFIGURE_DEPENDS "${PROJECT_SOURCE_DIR}/test/golden/mlx-*")
set(_mlxf_golden_versions "")
foreach(_mlxf_dir IN LISTS _mlxf_golden_dirs)
    if(IS_DIRECTORY "${_mlxf_dir}")
        get_filename_component(_mlxf_name "${_mlxf_dir}" NAME)
        string(REGEX REPLACE "^mlx-" "" _mlxf_name "${_mlxf_name}")
        list(APPEND _mlxf_golden_versions "${_mlxf_name}")
    endif()
endforeach()
list(JOIN _mlxf_golden_versions " " _mlxf_golden_versions)
target_compile_definitions(mlxf_test_exec PRIVATE "MLXF_GOLDEN_DIR=\"${PROJECT_SOURCE_DIR}/test/golden\""
    "MLXF_GOLDEN_VERSIONS=\"${_mlxf_golden_versions}\"")
# MLXF_ACCELERATE_CPU: on Apple, MLX's CPU device computes its products with Accelerate, whose bits do not depend on
# the shape of the tile a product is computed in (measured); OpenBLAS elsewhere blocks by shape. Tests that promise
# bit identity across tile shapes on the CPU device read it through cpu_matmul_shape_exact.
if(APPLE)
    target_compile_definitions(mlxf_test_exec PRIVATE MLXF_ACCELERATE_CPU)
endif()
# The BLAS crossover bench (test=bench_blas) times the host's sgemm and cgemm through CBLAS. On macOS the system's
# BLAS is Accelerate, linked to this executable only, never to the library; elsewhere, or when it is not found,
# MLXF_HAVE_BLAS stays undefined and the bench's host route is Fortran's matmul.
if(APPLE)
    set(BLA_VENDOR Apple)
    find_package(BLAS QUIET)
    if(BLAS_FOUND)
        # as a link flag: the framework's path as a library would add -F, a C option, to the Fortran compiles
        target_link_libraries(mlxf_test_exec PRIVATE "-framework Accelerate")
        target_compile_definitions(mlxf_test_exec PRIVATE MLXF_HAVE_BLAS)
    endif()
endif()
# FFTW in single precision, the host transform of the toys' CPU routes and of the workflow benchmark
# (test=bench_workflow), linked to this executable only, never to the library, its package files or its install. It
# is built from pinned source inside Pixi. Outside Pixi the search starts under FFTW_ROOT (a CMake or an
# environment variable), then through pkg-config (fftw3f), then under
# Homebrew's prefixes. When found, MLXF_HAVE_FFTW is defined, MLXF_FFTW_VERSION holds pkg-config's version (or
# unknown) and the threaded library beside it is linked in SIMPLE's order: fftw3f_threads (MLXF_FFTW_THREADS=2), else
# fftw3f_omp (MLXF_FFTW_THREADS=1), else none, and the 3D transforms run serially. The pthreads library first keeps one
# OpenMP runtime in the process: a packaged fftw3f_omp may load another compiler's (Homebrew's loads LLVM's libomp). Without it, src/test/framework/mlxf_test_fftw.f90
# compiles its stub branch, which refuses with "built without FFTW".
include("${CMAKE_CURRENT_LIST_DIR}/PinnedFFTW.cmake")
if(FFTW_PIXI_BUILD)
    build_pinned_fftw("${MLXF_DEPS_ROOT}" fftw3f)
    if(TARGET fftw3f_ep)
        add_dependencies(mlxf_test_exec fftw3f_ep)
    endif()
    set(_fftw_version "${FFTW_PIN}")
    set(MLXF_FFTW3F_LIBRARY "${fftw3f_archive}")
    set(MLXF_FFTW3F_THREADS_LIBRARY "${fftw3f_threads_archive}")
    find_package(Threads)
    if(NOT Threads_FOUND)
        message(FATAL_ERROR "The bundled FFTW requires POSIX threads")
    endif()
else()
    set(_fftw_hints "")
    foreach(_root IN ITEMS "${FFTW_ROOT}" "$ENV{FFTW_ROOT}")
        if(_root)
            list(APPEND _fftw_hints "${_root}")
        endif()
    endforeach()
    set(_fftw_version unknown)
    find_package(PkgConfig QUIET)
    if(PKG_CONFIG_FOUND)
        pkg_check_modules(_mlxf_fftw3f QUIET fftw3f)
        if(_mlxf_fftw3f_FOUND)
            list(APPEND _fftw_hints ${_mlxf_fftw3f_LIBRARY_DIRS} ${_mlxf_fftw3f_PREFIX})
            set(_fftw_version "${_mlxf_fftw3f_VERSION}")
        endif()
    endif()
    list(APPEND _fftw_hints /opt/homebrew/opt/fftw /usr/local/opt/fftw /opt/homebrew /usr/local)
    find_library(MLXF_FFTW3F_LIBRARY NAMES fftw3f HINTS ${_fftw_hints} PATH_SUFFIXES lib)
    if(MLXF_FFTW3F_LIBRARY)
        get_filename_component(_fftw_dir "${MLXF_FFTW3F_LIBRARY}" DIRECTORY)
        find_library(MLXF_FFTW3F_OMP_LIBRARY NAMES fftw3f_omp HINTS "${_fftw_dir}" NO_DEFAULT_PATH)
        find_library(MLXF_FFTW3F_THREADS_LIBRARY NAMES fftw3f_threads HINTS "${_fftw_dir}" NO_DEFAULT_PATH)
    endif()
endif()
if(MLXF_FFTW3F_LIBRARY)
    target_compile_definitions(mlxf_test_exec PRIVATE MLXF_HAVE_FFTW "MLXF_FFTW_VERSION=\"${_fftw_version}\"")
    if(MLXF_FFTW3F_THREADS_LIBRARY)
        target_link_libraries(mlxf_test_exec PRIVATE "${MLXF_FFTW3F_THREADS_LIBRARY}")
        target_compile_definitions(mlxf_test_exec PRIVATE MLXF_FFTW_THREADS=2)
        set(_fftw_threads "${MLXF_FFTW3F_THREADS_LIBRARY}")
    elseif(MLXF_FFTW3F_OMP_LIBRARY)
        target_link_libraries(mlxf_test_exec PRIVATE "${MLXF_FFTW3F_OMP_LIBRARY}")
        target_compile_definitions(mlxf_test_exec PRIVATE MLXF_FFTW_THREADS=1)
        set(_fftw_threads "${MLXF_FFTW3F_OMP_LIBRARY}")
    else()
        set(_fftw_threads "none: the 3D transforms run serially")
    endif()
    target_link_libraries(mlxf_test_exec PRIVATE "${MLXF_FFTW3F_LIBRARY}")
    if(FFTW_PIXI_BUILD)
        target_link_libraries(mlxf_test_exec PRIVATE Threads::Threads)
    endif()
    message(STATUS "FFTW (single precision, mlxf_test_exec only): ${MLXF_FFTW3F_LIBRARY}, version ${_fftw_version}, "
        "threads ${_fftw_threads}")
else()
    message(STATUS "FFTW (single precision) not found: mlxf_test_exec is built without it (the CPU passes of the "
        "workflows that transform are refused; continuous-polar fixtures are skipped; brew install fftw, "
        "apt install libfftw3-dev, or set FFTW_ROOT)")
endif()
install(TARGETS mlxf_test_exec RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

set(MLXF_TEST_RUNS_DIR "${PROJECT_BINARY_DIR}/test_runs")

# mlxf_add_test(<name> <label> <timeout> COMMAND <args...>): runs in its own directory under test_runs/
# on one OpenMP thread, with MLX's float32 matrix products in full precision (MLX_ENABLE_TF32=0: on GPUs
# with matrix units MLX otherwise computes them at reduced precision, and the tolerances assume float32).
# Off macOS an entry's temporary directory is tmp/ of the dependency directory (MLXF_DEPS_ROOT, the checkout's
# .deps): MLX keeps the CPU kernels of compiled graphs
# under TMPDIR and loads them as shared objects, which a /tmp mounted noexec refuses, and there its caches (the CUDA
# kernels' too) outlive the compile scripts' rm -rf build, so a clean build's gate does not compile them again.
# The custom kernels' compiled code is cached only in a directory MLX's variable MLX_PTX_CACHE_DIR names (the MLX
# that scripts/build_mlx_deps.sh builds; mlx_set_kernel_cache_dir is how a program names it): kernel_cache/ there,
# so that an entry compiles a kernel with NVRTC once a source and not in every process.
set(MLXF_TEST_ENVIRONMENT "OMP_NUM_THREADS=1;OMP_WAIT_POLICY=PASSIVE;OMP_THREAD_LIMIT=4;GFORTRAN_UNBUFFERED_ALL=y;MLX_ENABLE_TF32=0")
if(NOT APPLE)
    file(MAKE_DIRECTORY "${MLXF_DEPS_ROOT}/tmp/kernel_cache")
    list(APPEND MLXF_TEST_ENVIRONMENT "TMPDIR=${MLXF_DEPS_ROOT}/tmp"
        "MLX_PTX_CACHE_DIR=${MLXF_DEPS_ROOT}/tmp/kernel_cache")
endif()
function(mlxf_add_test name label timeout)
    cmake_parse_arguments(ARG "" "" "COMMAND" ${ARGN})
    file(MAKE_DIRECTORY "${MLXF_TEST_RUNS_DIR}/${name}")
    add_test(NAME ${name} COMMAND ${ARG_COMMAND} WORKING_DIRECTORY "${MLXF_TEST_RUNS_DIR}/${name}")
    set_tests_properties(${name} PROPERTIES
        LABELS "${label}"
        TIMEOUT ${timeout}
        ENVIRONMENT "${MLXF_TEST_ENVIRONMENT}")
endfunction()

# ---- the fast gate: one entry per area suite -------------------------------------------------------
# An explicit TIMEOUT overrides ctest --timeout; keep it in sync with scripts/run_fast_gate.sh.
# unit_core: its recovery gate fails, per device, a graph one buffer beyond the GPU's maximum (refused before
#   allocating) and evaluates the same graph at 1 GiB; the half-batch form, half the GPU's maximum buffer
#   (64.9 GB on a 192 GB M2 Ultra), is the sub-suite recovery_half, run by name only.
# unit_array (above 0.5 s, the area named by the design plan): its leak gate runs 10,000 iterations of every
#   supported form of the handle model per device.
# ops, linalg and fft isolate the operation families and run independent CPU/GPU oracles.
# unit_ops (above 0.5 s in Release): its reduction sub-suite runs every form of every reduction and scan on 16
#   seeded fixtures per seed, the whole-array forms one fixture at a time, on both devices; most of the time is
#   the GPU's small evaluations and the first compilation of each of its kernels.
# compile isolates callback tracing, checked callback failures and shapeless reuse on both devices.
# Cold CPU/GPU JIT compilation can put it above 0.5 s; cached invocations are much shorter.
# transforms (a new area the parity plan names): gradients, vector-Jacobian and Jacobian-vector products and custom
#   rules against closed-form derivatives, on both devices; exported and imported functions; the compilation
#   controls. A process of its own: it switches compilation off and on for the whole process and writes files
#   (and deletes them) in its working directory. Above 0.5 s in Release beside the other entries (0.4 s alone): its
#   leak check runs every transform 300 times on each device.
# fast (a new area the parity plan names): custom kernels (Metal or CUDA), which MLX compiles from source text at their
#   first evaluation; on the GPU they are checked exactly, on the CPU device their refusal is. A process of its
#   own keeps a kernel that fails to compile, which the suite provokes on purpose, apart from the other areas.
#   Alone it takes 0.1 s in Release; beside the gate's other entries, which share the GPU, 0.6 s. Its sub-suite
#   fast_layers checks the fused layers (normalisations, rotary embeddings, attention, cross entropy) against
#   real64 loops on both devices. Its sub-suite kernel_sources, run by name only, holds the kernels' CUDA sources
#   to their records for scripts/check_cuda_sources.sh, which compiles them without a GPU.
# random (a new area the parity plan names): keys and samplers, each judged by the mean and the variance of 2^20
#   values against its distribution's, on both devices and three seeds; a process of its own keeps MLX's global
#   key, which the suite seeds, apart from the other areas. Above 0.5 s in Release (0.7 s alone): the moments are
#   computed on the host in real64 from some 80 samples of 2^20 values.
# io (a new area the parity plan names): arrays written to .npy, safetensors and GGUF files and read back, the
#   .npy files also as bytes; a process of its own, since it writes files (and deletes them) in its working
#   directory.
# distributed (a new area the parity plan names): the group of one process the gate gets, its collectives and its
#   refusals; a process of its own, since MLX's backends are initialised once per process. Its sub-suite
#   distributed_ring, for two processes on MLX's ring backend, runs by name only.
# kernels: test-only models of SIMPLE's pipelines (the polar table's scoring
#   workspace and its shift maps, the polar reprojection) on seeded or analytic fixtures against double-precision
#   oracles, on both
#   devices; its own process keeps the workspace's lifecycle checks (live count and active memory back to warm
#   values) apart from other areas. Above 0.5 s in Release: the oracles' direct sums over every rotation and
#   cell, the GPU's first compilation of its kernels, and the map path's replay on both devices, where a
#   search answered alone in a batch still fills a whole device tile; the gate replays it on one seed, and
#   the sub-suite eul_prob_tab_map_path_seeds, run by name only, on the family's other two.
#   Three entries, one a family of the registry's rows
#   (the owner's decision of 2026-12-01, budget 13 to 15): unit_kernels_table, the polar table of the discrete
#   search; unit_kernels_recon, projection and reconstruction (and the toys' seam); unit_kernels_pose, continuous
#   pose refinement. One process for the area took 94 s of the gate on a CUDA card, where NVRTC compiles each
#   custom kernel in every process (about 1.3 s each) and MLX keeps no disk cache of them; each part still keeps
#   its lifecycle checks apart from other areas. test=unit_kernels without part= runs them all.
set(MLXF_TEST_AREAS core array ops linalg fft compile transforms fast random io distributed kernels)
# the areas the gate runs as several processes, and their parts (the registry's in_part blocks, in order)
set(MLXF_TEST_PARTS_kernels table recon pose)
foreach(_area IN LISTS MLXF_TEST_AREAS)
    if(DEFINED MLXF_TEST_PARTS_${_area})
        foreach(_part IN LISTS MLXF_TEST_PARTS_${_area})
            mlxf_add_test(unit_${_area}_${_part} fast 600
                COMMAND $<TARGET_FILE:mlxf_test_exec> test=unit_${_area} part=${_part})
        endforeach()
    else()
        mlxf_add_test(unit_${_area} fast 600 COMMAND $<TARGET_FILE:mlxf_test_exec> test=unit_${_area})
    endif()
endforeach()

# ---- guard groups: stops that are the contract, each member in a child (expect_aborts) ----------------
# object_contracts: an operation on an empty array, a stale handle used, a call on a worker thread of an OpenMP
#   region (also in a region a worker opens, and in a team the initial thread opens inside a region), a
#   float64 operation built on the GPU, and the one-thread guard on the paths that touch no operand (an empty
#   evaluation list, mlx_live_count, mlx_last_error) and on a live private copy released by a worker; a
#   invalid 1D/2D FFT normalizations; a custom kernel built from a spec without outputs and an empty kernel
#   applied; segments of the wrong shape; a factorisation of a rank-1 array, a triangle that is neither 'L' nor
#   'U' and a convolution spec with a list of the wrong length; a strided view reaching past its input; matmul of
#   two integer arrays; a categorical draw given num_samples and shape together and a normal draw whose array mean
#   does not broadcast to its shape; a gradient with respect to position 0 and a compile mode outside its
#   vocabulary; a causal attention given a mask, a rotary
#   embedding given one offset for two batches, a normalisation given an empty weight, the fused attention
#   kernel demanded on the CPU device, a message sent to rank 0, mlx_from of an array of unknown size and of one
#   beyond the maximum buffer of Metal's allocator (which mlx_from_checked reports with a status); a separate
#   entry because every member ends its process.
mlxf_add_test(object_contracts fast 600 COMMAND $<TARGET_FILE:mlxf_test_exec> expect_aborts object_contracts)

# ---- the kernel cache: a directory's contents across processes ---------------------------------------
# kernel_cache: scripts/check_kernel_cache.py runs the members of the registry's rows kernel_cache_* (area core,
#   by name only), each in a process of its own, with a cache directory named in the member's environment, by the
#   member's first call, or not at all, and judges what the directory holds afterwards: nothing written when none
#   is named; one whole entry after a first process and the same entry after a second; an entry that was cut
#   short, altered or made for another compiler compiled again; one entry from six processes started together;
#   and the refusals of mlx_set_kernel_cache_dir, which acts only as the first call of the library in a process.
#   A separate entry because every step is a process and the judge reads directories between them. It takes MLX's
#   record beside the libraries (mlxf_deps.txt): the steps that need the cache's entries run on a CUDA MLX built
#   with the cache patch. A Metal record selects only the call checks. About 20 s on a CUDA card (each member opens the
#   GPU, and half of them compile the kernel); under a second on Metal, where only the call's members run.
get_filename_component(_mlxf_mlx_libdir "${MLXF_MLXC_LIBRARY}" DIRECTORY)
get_filename_component(_mlxf_mlx_record "${_mlxf_mlx_libdir}/../mlxf_deps.txt" ABSOLUTE)
mlxf_add_test(kernel_cache fast 600 COMMAND "${MLXF_PYTHON3}" -I "${PROJECT_SOURCE_DIR}/scripts/check_kernel_cache.py"
    $<TARGET_FILE:mlxf_test_exec> "${_mlxf_mlx_record}")

# ---- the budget ----------------------------------------------------------------------------------
set(MLXF_CTEST_BUDGET 16)
get_property(_mlxf_tests DIRECTORY PROPERTY TESTS)
list(LENGTH _mlxf_tests _mlxf_ntests)
if(NOT _mlxf_ntests EQUAL MLXF_CTEST_BUDGET)
    message(FATAL_ERROR "${_mlxf_ntests} CTest entries do not match the budget of ${MLXF_CTEST_BUDGET} "
        "(test/CMakeLists.txt): add checks to an existing area suite, or justify the new process and raise the "
        "budget with the owner's or the plan's decision")
endif()
