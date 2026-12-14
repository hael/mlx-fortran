!@descr: the area suites and guard groups of mlxf_test_exec: sub-suites per area, and the members of each guard group
! A tester runs only from here; scripts/check_test_registry.py holds the areas to the CTest entries of
! test/CMakeLists.txt, every run_all_<x>_tests of a tester to a row, and the guard groups to the table below.
! A guard member is a stop the library makes by contract: it runs in a child process (mlxf_test_exec
! expect_aborts <group>) and its last reachable statement is the guarded call.
module mlxf_test_registry
use, intrinsic :: iso_fortran_env,      only: int32, int64, real32, real64
use mlxf,                               only: mlx_array, mlx_from, mlx_eval, mlx_live_count, mlx_last_error, &
                                              mlx_set_build_limit, mlx_slice, mlx_set_default_device, MLX_DEVICES, &
                                              MLX_DTYPES, exp, mlx_fft, mlx_fft2, mlx_astype, mlx_zeros, mlx_arange, &
                                              mlx_custom_kernel, mlx_custom_kernel_spec, mlx_segmented_mm, mlx_qr, &
                                              mlx_eigvalsh, mlx_conv1d, mlx_conv2d, mlx_conv_general, mlx_conv_spec, &
                                              mlx_hadamard_transform, mlx_as_strided, matmul, mlx_random_categorical, &
                                              mlx_random_normal, mlx_function, mlx_grad_function, mlx_value_and_grad, &
                                              mlx_set_compile_mode, mlx_scaled_dot_product_attention, &
                                              mlx_attention_spec, mlx_rope, mlx_layer_norm, mlx_send, &
                                              mlx_clamp_indices, mlx_device_info_size
use mlxf_device,                        only: mlxf_require_mlx_version
use mlxf_array_tester,                  only: run_all_array_tests
use mlxf_device_tester,                 only: run_all_device_tests
use mlxf_error_tester,                  only: run_all_error_tests, run_all_recovery_half_tests, &
                                              run_all_checked_construction_tests
use mlxf_memory_tester,                 only: run_all_memory_tests
use mlxf_registry_tester,               only: run_all_registry_tests
use mlxf_stream_tester,                 only: run_all_stream_tests
use mlxf_io_tester,                     only: run_all_io_tests, run_all_golden_tests
use mlxf_distributed_tester,            only: run_all_distributed_tests, run_all_distributed_ring_tests
use mlxf_version_tester,                only: run_all_version_tests
use mlxf_kernel_cache_tester,           only: run_all_kernel_cache_k_tests, run_all_kernel_cache_k2_tests, &
                                              run_all_kernel_cache_call_tests, run_all_kernel_cache_env_tests
use mlxf_ops_tester,                    only: run_all_ops_tests
use mlxf_ops_math_tester,               only: run_all_ops_math_tests
use mlxf_ops_logic_tester,              only: run_all_ops_logic_tests
use mlxf_ops_create_tester,             only: run_all_ops_create_tests
use mlxf_ops_reduce_tester,             only: run_all_ops_reduce_tests
use mlxf_ops_sort_tester,               only: run_all_ops_sort_tests
use mlxf_ops_shape_tester,              only: run_all_ops_shape_tests
use mlxf_ops_index_tester,              only: run_all_ops_index_tests
use mlxf_linalg_tester,                 only: run_all_linalg_tests
use mlxf_linalg_mm_tester,              only: run_all_linalg_mm_tests
use mlxf_linalg_products_tester,        only: run_all_linalg_products_tests
use mlxf_linalg_matrix_tester,          only: run_all_linalg_matrix_tests
use mlxf_conv_tester,                   only: run_all_conv_tests
use mlxf_fft_tester,                    only: run_all_fft_tests
use mlxf_fft_nd_tester,                 only: run_all_fft_nd_tests
use mlxf_fast_tester,                   only: run_all_fast_tests, run_all_kernel_sources_tests
use mlxf_fast_layers_tester,            only: run_all_fast_layers_tests
use mlxf_random_tester,                 only: run_all_random_tests
use mlxf_compile_tester,                only: run_all_compile_tests
use mlxf_transforms_tester,             only: run_all_transforms_tests
use mlxf_export_tester,                 only: run_all_export_tests, run_all_golden_function_tests
use mlxf_print_tester,                  only: run_all_print_tests
use mlxf_toy_polarft_calc_tester,       only: run_all_polarft_calc_tests
use mlxf_toy_polarft_shiftmap_tester,   only: run_all_polar_shiftmap_tests, run_all_polar_shiftmap_accuracy_tests
use mlxf_toy_eul_prob_tab_tester,       only: run_all_eul_prob_tab_tests, run_all_eul_prob_tab_map_path_seeds_tests, &
                                              run_all_eul_prob_tab_screen_judged_tests
use mlxf_toy_eul_prob_tab_neigh_tester, only: run_all_eul_prob_tab_neigh_tests
use mlxf_toy_polarft_tail_tester,       only: run_all_polarft_tail_tests
use mlxf_oracle_projection_tester,      only: run_all_oracle_projection_tests
use mlxf_oracle_polar_tester,           only: run_all_oracle_polar_tests
use mlxf_oracle_neigh_tester,           only: run_all_oracle_neigh_tests
use mlxf_oracle_pose_tester,            only: run_all_oracle_pose_tests
use mlxf_toy_cartft_calc_tester,        only: run_all_cartft_calc_tests, run_all_cartft_calc_n64_tests
use mlxf_toy_cartft_pose_opt_tester,    only: run_all_cartft_pose_opt_tests
use mlxf_toy_projector_tester,          only: run_all_projector_tests, run_all_projector_chain_tests
use mlxf_toy_reconstructor_tester,      only: run_all_reconstructor_tests, run_all_reconstructor_n32_tests, &
                                              run_all_reconstructor_teams_tests
use mlxf_toy_hybrid_cycle_tester,       only: run_all_hybrid_cycle_tests, run_all_hybrid_cycle_checks_tests
use mlxf_toy_pcg_solver_tester,         only: run_all_pcg_solver_tests
use mlxf_toy_seam_tester,               only: run_all_seam_tests
use mlxf_toy_polarft_host_tester,       only: run_all_polarft_host_tests
use mlxf_toy_polarft_objfun_tester,     only: run_all_polarft_objfun_tests
use mlxf_toy_strategy3D_tester,         only: run_all_strategy3D_tests
use mlxf_oracle_polar_cont_tester,      only: run_all_oracle_polar_cont_tests
use mlxf_toy_pftc_shsrch_grad_tester,   only: run_all_pftc_shsrch_grad_tests, run_all_pftc_shsrch_grad_n64_tests, &
                                              run_all_pftc_shsrch_grad_device_tests, &
                                              run_all_pftc_shsrch_grad_n64_device_tests, &
                                              run_all_pftc_shsrch_grad_fused_tests, &
                                              run_all_pftc_shsrch_grad_judged_tests
use mlxf_toy_polarft_cont_calc_tester,  only: run_all_polarft_cont_calc_tests, run_all_polarft_cont_device_tests, &
                                              run_all_polarft_cont_fused_tests
use mlxf_abi_tester,                    only: run_all_abi_tests
use mlxf_bench_polar_table,             only: run_bench_polar_table
use mlxf_bench_recon_pcg,               only: run_bench_recon_pcg
use mlxf_bench_projector,               only: run_bench_projector
use mlxf_bench_blas,                    only: run_bench_blas
use mlxf_bench_kernel_forms,            only: run_bench_kernel_forms
use mlxf_bench_user_costs,              only: run_bench_user_costs
use mlxf_bench_cartft,                  only: run_bench_cartft
use mlxf_bench_polar_solve,             only: run_bench_polar_solve
use mlxf_oracle_gridding_tester,        only: run_all_oracle_gridding_tests
use mlxf_bench_workflow,                only: run_bench_workflow
use mlxf_test_fftw_tester,              only: run_all_test_fftw_tests
use mlxf_test_bench_io_tester,          only: run_all_test_bench_io_tests
use mlxf_test_utils_tester,             only: run_all_test_utils_tests
use mlxf_test_random_tester,            only: run_all_test_random_tests
use mlxf_test_grad_tester,              only: run_all_test_grad_tests
use mlxf_test_utils,                    only: begin_test_suite, end_test_suite
implicit none
private

public :: run_area, list_areas, run_guard, guard_members, guard_need, run_bench

abstract interface
    subroutine tester_entry()
    end subroutine tester_entry
end interface

character(len=*), parameter :: AREAS(12) = [character(len=16) :: 'core', 'array', 'ops', 'linalg', 'fft', 'compile', &
    &'transforms', 'fast', 'random', 'io', 'distributed', 'kernels']

! the measure-only benchmarks, run by hand (never by CTest): mlxf_test_exec test=bench_<x> suite=<mode>
character(len=*), parameter :: BENCHES(9) = [character(len=32) :: 'polar_table', 'recon_pcg', 'projector', 'blas', &
    &'kernel_forms', 'user_costs', 'cartft', 'workflow', 'polar_solve']

! sub-suites an area runs only when suite= names them (too costly for the fast gate)
character(len=*), parameter :: NAMED_ONLY(17) = [character(len=32) :: 'recovery_half', 'polar_shiftmap_accuracy', &
    &'reconstructor_n32', 'distributed_ring', 'kernel_sources', 'cartft_calc_n64', 'pftc_shsrch_grad_n64', &
    &'pftc_shsrch_grad_n64_device', 'reconstructor_teams', 'hybrid_cycle_checks', 'pftc_shsrch_grad_judged', &
    &'eul_prob_tab_screen_judged', 'eul_prob_tab_map_path_seeds', 'kernel_cache_k', 'kernel_cache_k2', &
    &'kernel_cache_call', 'kernel_cache_env']

! the areas whose rows stand in in_part blocks (the fast gate runs each as several entries, one a part); part=
! names a part of one of them, and of no other area
character(len=*), parameter :: SPLIT_AREAS(1) = [character(len=16) :: 'kernels']

! a member of a guard group and the device its fixture needs: 'cpu' (any session that allocates), 'gpu' (a
! GPU device; on a CPU-only MLX the member skips) or 'mtl' (a GPU on Metal, whose allocator the fixture needs;
! on a CPU-only MLX and on a CUDA build the member skips)
type :: guard_member
    character(len=32) :: name   = ''
    character(len=32) :: group  = ''
    character(len=3)  :: device = 'cpu'
end type guard_member

type(guard_member), parameter :: GUARDS(49) = [&
    &guard_member('guard_empty_operation',   'object_contracts', 'cpu'), &
    &guard_member('guard_stale_handle',      'object_contracts', 'cpu'), &
    &guard_member('guard_openmp_region',     'object_contracts', 'cpu'), &
    &guard_member('guard_float64_on_gpu',    'object_contracts', 'gpu'), &
    &guard_member('guard_region_empty_eval', 'object_contracts', 'cpu'), &
    &guard_member('guard_region_live_count', 'object_contracts', 'cpu'), &
    &guard_member('guard_region_last_error', 'object_contracts', 'cpu'), &
    &guard_member('guard_region_private',    'object_contracts', 'cpu'), &
    &guard_member('guard_region_nested',     'object_contracts', 'cpu'), &
    &guard_member('guard_region_inner_team', 'object_contracts', 'cpu'), &
    &guard_member('guard_fft_norm',          'object_contracts', 'cpu'), &
    &guard_member('guard_fft2_norm',         'object_contracts', 'cpu'), &
    &guard_member('guard_dtype_astype',      'object_contracts', 'cpu'), &
    &guard_member('guard_dtype_zeros',       'object_contracts', 'cpu'), &
    &guard_member('guard_dtype_arange',      'object_contracts', 'cpu'), &
    &guard_member('guard_kernel_spec',       'object_contracts', 'cpu'), &
    &guard_member('guard_kernel_empty',      'object_contracts', 'cpu'), &
    &guard_member('guard_segments_shape',    'object_contracts', 'cpu'), &
    &guard_member('guard_matrix_rank',       'object_contracts', 'cpu'), &
    &guard_member('guard_eigh_uplo',         'object_contracts', 'cpu'), &
    &guard_member('guard_conv_spec',         'object_contracts', 'cpu'), &
    &guard_member('guard_conv_input64',      'object_contracts', 'cpu'), &
    &guard_member('guard_conv_weight64',     'object_contracts', 'cpu'), &
    &guard_member('guard_hadamard64',        'object_contracts', 'cpu'), &
    &guard_member('guard_strided_span',      'object_contracts', 'cpu'), &
    &guard_member('guard_matmul_integer',    'object_contracts', 'cpu'), &
    &guard_member('guard_categorical_forms', 'object_contracts', 'cpu'), &
    &guard_member('guard_normal_shape',      'object_contracts', 'cpu'), &
    &guard_member('guard_grad_argnums',      'object_contracts', 'cpu'), &
    &guard_member('guard_compile_mode',      'object_contracts', 'cpu'), &
    &guard_member('guard_attention_mask',    'object_contracts', 'cpu'), &
    &guard_member('guard_rope_offset',       'object_contracts', 'cpu'), &
    &guard_member('guard_optional_empty',    'object_contracts', 'cpu'), &
    &guard_member('guard_fused_on_cpu',      'object_contracts', 'cpu'), &
    &guard_member('guard_send_rank',         'object_contracts', 'cpu'), &
    &guard_member('guard_from_unknown_size', 'object_contracts', 'cpu'), &
    &guard_member('guard_scalar_int8',       'object_contracts', 'cpu'), &
    &guard_member('guard_scalar_unsigned',   'object_contracts', 'cpu'), &
    &guard_member('guard_scalar_uint8',      'object_contracts', 'cpu'), &
    &guard_member('guard_build_limit',       'object_contracts', 'cpu'), &
    &guard_member('guard_slice_dim_rank',    'object_contracts', 'cpu'), &
    &guard_member('guard_slice_dim_bound',   'object_contracts', 'cpu'), &
    &guard_member('guard_runtime_version',   'object_contracts', 'cpu'), &
    &guard_member('guard_clamp_kind',        'object_contracts', 'cpu'), &
    &guard_member('guard_clamp_extent',      'object_contracts', 'cpu'), &
    &guard_member('guard_clamp_size_low',    'object_contracts', 'cpu'), &
    &guard_member('guard_clamp_size_high',   'object_contracts', 'cpu'), &
    &guard_member('guard_clamp_empty',       'object_contracts', 'cpu'), &
    &guard_member('guard_from_over_maximum', 'object_contracts', 'mtl')]

contains

    ! runs the sub-suites of one area, or only the one named by suite (empty: all but the named-only ones); part
    ! runs the part of that name of an area the fast gate splits (empty: the whole area)
    subroutine run_area( area, suite, part, found )
        character(len=*), intent(in)  :: area, suite, part
        logical,          intent(out) :: found
        logical :: ran
        found = .true.
        ran   = .false.
        if( len_trim(part) > 0 .and. .not. any(SPLIT_AREAS == area) )then
            found = .false.
            return
        endif
        select case( trim(area) )
            case('core')
                call run_suite('version',       run_all_version_tests,       suite, ran)
                call run_suite('device',        run_all_device_tests,        suite, ran)
                call run_suite('memory',        run_all_memory_tests,        suite, ran)
                call run_suite('registry',      run_all_registry_tests,      suite, ran)
                call run_suite('error',         run_all_error_tests,         suite, ran)
                call run_suite('recovery_half', run_all_recovery_half_tests, suite, ran)
                call run_suite('checked_construction', run_all_checked_construction_tests, suite, ran)
                call run_suite('abi',           run_all_abi_tests,           suite, ran)
                call run_suite('test_utils',    run_all_test_utils_tests,    suite, ran)
                call run_suite('test_random',   run_all_test_random_tests,   suite, ran)
                call run_suite('stream',        run_all_stream_tests,        suite, ran)
                ! the members of the kernel-cache check, each a process of scripts/check_kernel_cache.py
                call run_suite('kernel_cache_k',    run_all_kernel_cache_k_tests,    suite, ran)
                call run_suite('kernel_cache_k2',   run_all_kernel_cache_k2_tests,   suite, ran)
                call run_suite('kernel_cache_call', run_all_kernel_cache_call_tests, suite, ran)
                call run_suite('kernel_cache_env',  run_all_kernel_cache_env_tests,  suite, ran)
            case('array')
                call run_suite('array',    run_all_array_tests,    suite, ran)
            case('ops')
                call run_suite('ops',        run_all_ops_tests,        suite, ran)
                call run_suite('ops_math',   run_all_ops_math_tests,   suite, ran)
                call run_suite('ops_logic',  run_all_ops_logic_tests,  suite, ran)
                call run_suite('ops_create', run_all_ops_create_tests, suite, ran)
                call run_suite('ops_reduce', run_all_ops_reduce_tests, suite, ran)
                call run_suite('ops_sort',   run_all_ops_sort_tests,   suite, ran)
                call run_suite('ops_shape',  run_all_ops_shape_tests,  suite, ran)
                call run_suite('ops_index',  run_all_ops_index_tests,  suite, ran)
            case('linalg')
                call run_suite('linalg', run_all_linalg_tests, suite, ran)
                call run_suite('linalg_mm', run_all_linalg_mm_tests, suite, ran)
                call run_suite('linalg_products', run_all_linalg_products_tests, suite, ran)
                call run_suite('linalg_matrix', run_all_linalg_matrix_tests, suite, ran)
                call run_suite('conv', run_all_conv_tests, suite, ran)
            case('fft')
                call run_suite('fft', run_all_fft_tests, suite, ran)
                call run_suite('fft_nd', run_all_fft_nd_tests, suite, ran)
                call run_suite('test_fftw', run_all_test_fftw_tests, suite, ran)
            case('compile')
                call run_suite('compile', run_all_compile_tests, suite, ran)
            case('transforms')
                call run_suite('transforms', run_all_transforms_tests, suite, ran)
                call run_suite('export', run_all_export_tests, suite, ran)
                call run_suite('test_grad', run_all_test_grad_tests, suite, ran)
            case('fast')
                call run_suite('fast', run_all_fast_tests, suite, ran)
                call run_suite('fast_layers', run_all_fast_layers_tests, suite, ran)
                ! kernel_sources: the CUDA sources of the kernels' tests, written for scripts/check_cuda_sources.sh
                call run_suite('kernel_sources', run_all_kernel_sources_tests, suite, ran)
            case('random')
                call run_suite('random', run_all_random_tests, suite, ran)
            case('io')
                call run_suite('io', run_all_io_tests, suite, ran)
                call run_suite('print', run_all_print_tests, suite, ran)
                call run_suite('test_bench_io', run_all_test_bench_io_tests, suite, ran)
                call run_suite('golden', run_all_golden_tests, suite, ran)
                call run_suite('golden_functions', run_all_golden_function_tests, suite, ran)
            case('distributed')
                call run_suite('distributed', run_all_distributed_tests, suite, ran)
                call run_suite('distributed_ring', run_all_distributed_ring_tests, suite, ran)
            case('kernels')
                ! the fast gate runs the area as three processes, part=table, recon and pose (test/CMakeLists.txt), one
                ! a family of rows; each family keeps its rows' order. A process each, since on a CUDA card every
                ! process compiles its custom kernels again (the three took about 39, 42 and 32 s there)
                ! the polar table of the discrete search: scoring, shift maps, the table drivers and their neighbour
                ! lists, the objectives and the classic strategies
                if( in_part(part, 'table') )then
                    call run_suite('polarft_calc', run_all_polarft_calc_tests, suite, ran)
                    call run_suite('polar_shiftmap', run_all_polar_shiftmap_tests, suite, ran)
                    call run_suite('polar_shiftmap_accuracy', run_all_polar_shiftmap_accuracy_tests, suite, ran)
                    call run_suite('eul_prob_tab', run_all_eul_prob_tab_tests, suite, ran)
                    call run_suite('eul_prob_tab_map_path_seeds', run_all_eul_prob_tab_map_path_seeds_tests, suite, ran)
                    call run_suite('polarft_tail', run_all_polarft_tail_tests, suite, ran)
                    call run_suite('oracle_polar', run_all_oracle_polar_tests, suite, ran)
                    call run_suite('oracle_neigh', run_all_oracle_neigh_tests, suite, ran)
                    call run_suite('polarft_host', run_all_polarft_host_tests, suite, ran)
                    call run_suite('eul_prob_tab_neigh', run_all_eul_prob_tab_neigh_tests, suite, ran)
                    ! polarft_objfun: above 0.5 s in Release: the oracle's direct sums in double precision of every
                    ! rotation of 1,760 pairs for three seeds and two objectives
                    call run_suite('polarft_objfun', run_all_polarft_objfun_tests, suite, ran)
                    ! strategy3D: above 0.5 s in Release: the same oracle tables for gate D, and every reduction, peak
                    ! count and team of the classic strategies on three seeds and two objectives
                    call run_suite('strategy3D', run_all_strategy3D_tests, suite, ran)
                endif
                ! projection and reconstruction: the projector, the PCG engine and reconstructor with the gridding
                ! fixture's oracle; and the seam, the toys' shared device state
                if( in_part(part, 'recon') )then
                    call run_suite('oracle_projection', run_all_oracle_projection_tests, suite, ran)
                    ! projector: above 0.5 s in Release: the oracle's explicit matrices and DFTs for every fixture, and
                    ! the GPU's first compilation of the fused gather
                    call run_suite('projector', run_all_projector_tests, suite, ran)
                    call run_suite('projector_chain', run_all_projector_chain_tests, suite, ran)
                    call run_suite('pcg_solver', run_all_pcg_solver_tests, suite, ran)
                    ! reconstructor: above 0.5 s in Release: the oracle's explicit matrices of 512 unknowns per
                    ! seed, the operator's 512 columns on each device, and the fixed solves of every iterate up to the
                    ! stop
                    call run_suite('reconstructor', run_all_reconstructor_tests, suite, ran)
                    call run_suite('reconstructor_n32', run_all_reconstructor_n32_tests, suite, ran)
                    call run_suite('reconstructor_teams', run_all_reconstructor_teams_tests, suite, ran)
                    ! hybrid_cycle: above 0.5 s in Release: the tiny chain's two iterations on both routes beside their
                    ! plain compositions, the fixture made several times, and the packed accumulators' solves
                    call run_suite('hybrid_cycle', run_all_hybrid_cycle_tests, suite, ran)
                    call run_suite('hybrid_cycle_checks', run_all_hybrid_cycle_checks_tests, suite, ran)
                    call run_suite('seam', run_all_seam_tests, suite, ran)
                    call run_suite('oracle_gridding', run_all_oracle_gridding_tests, suite, ran)
                endif
                ! continuous pose refinement: the Cartesian calculator and pose optimizer, the polar continuous
                ! calculator and its searches
                if( in_part(part, 'pose') )then
                    call run_suite('oracle_pose', run_all_oracle_pose_tests, suite, ran)
                    call run_suite('cartft_calc', run_all_cartft_calc_tests, suite, ran)
                    call run_suite('cartft_calc_n64', run_all_cartft_calc_n64_tests, suite, ran)
                    ! cartft_pose_opt: above 0.5 s in Release: the oracle's references and its double-precision
                    ! reference solves (the recovery starts' selection, the noisy fixture's solves) for three seeds and
                    ! two objectives
                    call run_suite('cartft_pose_opt', run_all_cartft_pose_opt_tests, suite, ran)
                    call run_suite('oracle_polar_cont', run_all_oracle_polar_cont_tests, suite, ran)
                    call run_suite('polarft_cont_calc', run_all_polarft_cont_calc_tests, suite, ran)
                    call run_suite('polarft_cont_device', run_all_polarft_cont_device_tests, suite, ran)
                    call run_suite('polarft_cont_fused', run_all_polarft_cont_fused_tests, suite, ran)
                    call run_suite('pftc_shsrch_grad', run_all_pftc_shsrch_grad_tests, suite, ran)
                    call run_suite('pftc_shsrch_grad_device', run_all_pftc_shsrch_grad_device_tests, suite, ran)
                    call run_suite('pftc_shsrch_grad_fused', run_all_pftc_shsrch_grad_fused_tests, suite, ran)
                    call run_suite('pftc_shsrch_grad_n64', run_all_pftc_shsrch_grad_n64_tests, suite, ran)
                    call run_suite('pftc_shsrch_grad_judged', run_all_pftc_shsrch_grad_judged_tests, suite, ran)
                    call run_suite('eul_prob_tab_screen_judged', run_all_eul_prob_tab_screen_judged_tests, suite, ran)
                    call run_suite('pftc_shsrch_grad_n64_device', run_all_pftc_shsrch_grad_n64_device_tests, suite, ran)
                endif
            case default
                found = .false.
                return
        end select
        if( (len_trim(suite) > 0 .or. len_trim(part) > 0) .and. .not. ran ) found = .false.
    end subroutine run_area

    ! whether the rows of the part named name run: all of them when no part is asked for (empty)
    logical function in_part( part, name )
        character(len=*), intent(in) :: part, name
        in_part = len_trim(part) == 0 .or. trim(part) == name
    end function in_part

    subroutine list_areas
        integer :: i
        write(*,'(A)') 'mlxf_test_exec test=<name> [suite=<sub-suite>] [part=<name>] [device=cpu|gpu|all]; tests:'
        do i = 1, size(AREAS)
            write(*,'(A)') '    unit_'//trim(AREAS(i))
        end do
        write(*,'(A)') 'mlxf_test_exec expect_aborts <group> | expect_abort <member>; guard members:'
        do i = 1, size(GUARDS)
            write(*,'(A)') '    '//trim(GUARDS(i)%group)//': '//trim(GUARDS(i)%name)
        end do
        write(*,'(A)') 'benchmarks, by hand: mlxf_test_exec test=bench_<x> suite=<mode> [key=value ...]:'
        do i = 1, size(BENCHES)
            write(*,'(A)') '    bench_'//trim(BENCHES(i))
        end do
        write(*,'(A)') 'sub-suites run only when named (suite=<name>):'
        do i = 1, size(NAMED_ONLY)
            write(*,'(A)') '    '//trim(NAMED_ONLY(i))
        end do
    end subroutine list_areas

    ! runs one mode of a benchmark (found: the benchmark and the mode exist)
    subroutine run_bench( name, mode, found )
        character(len=*), intent(in)  :: name, mode
        logical,          intent(out) :: found
        found = .false.
        select case( trim(name) )
            case('polar_table')
                call run_bench_polar_table(mode, found)
            case('recon_pcg')
                call run_bench_recon_pcg(mode, found)
            case('projector')
                call run_bench_projector(mode, found)
            case('blas')
                call run_bench_blas(mode, found)
            case('kernel_forms')
                call run_bench_kernel_forms(mode, found)
            case('user_costs')
                call run_bench_user_costs(mode, found)
            case('cartft')
                call run_bench_cartft(mode, found)
            case('workflow')
                call run_bench_workflow(mode, found)
            case('polar_solve')
                call run_bench_polar_solve(mode, found)
        end select
    end subroutine run_bench

    subroutine run_suite( name, entry, only, ran )
        character(len=*), intent(in)    :: name, only
        procedure(tester_entry)         :: entry
        logical,          intent(inout) :: ran
        if( len_trim(only) > 0 )then
            if( trim(only) /= name ) return
        else
            if( any(NAMED_ONLY == name) ) return
        endif
        call begin_test_suite(name)
        call entry()
        call end_test_suite
        ran = .true.
    end subroutine run_suite

    ! the members of a guard group (none: no such group)
    function guard_members( group ) result(names)
        character(len=*), intent(in) :: group
        character(len=32), allocatable :: names(:)
        integer                        :: i
        allocate(names(0))
        do i = 1, size(GUARDS)
            if( trim(GUARDS(i)%group) == trim(group) ) names = [names, GUARDS(i)%name]
        end do
    end function guard_members

    ! the device a guard member's fixture needs, 'cpu' or 'gpu' (blank: no such member)
    function guard_need( name ) result(need)
        character(len=*), intent(in) :: name
        character(len=3) :: need
        integer          :: i
        need = ''
        do i = 1, size(GUARDS)
            if( trim(GUARDS(i)%name) == trim(name) ) need = GUARDS(i)%device
        end do
    end function guard_need

    ! runs one guard member in this process; returns only when the member did not stop
    subroutine run_guard( name, found )
        character(len=*), intent(in)  :: name
        logical,          intent(out) :: found
        found = .true.
        select case( trim(name) )
            case('guard_fft_norm')
                call guard_fft_norm
            case('guard_fft2_norm')
                call guard_fft2_norm
            case('guard_dtype_astype')
                call guard_dtype_astype
            case('guard_scalar_int8')
                call guard_scalar_int8
            case('guard_build_limit')
                call guard_build_limit
            case('guard_slice_dim_rank')
                call guard_slice_dim_rank
            case('guard_slice_dim_bound')
                call guard_slice_dim_bound
            case('guard_runtime_version')
                call guard_runtime_version
            case('guard_clamp_kind')
                call guard_clamp('guard_clamp_kind')
            case('guard_clamp_extent')
                call guard_clamp('guard_clamp_extent')
            case('guard_clamp_size_low')
                call guard_clamp('guard_clamp_size_low')
            case('guard_clamp_size_high')
                call guard_clamp('guard_clamp_size_high')
            case('guard_clamp_empty')
                call guard_clamp('guard_clamp_empty')
            case('guard_scalar_unsigned')
                call guard_scalar_unsigned
            case('guard_scalar_uint8')
                call guard_scalar_uint8
            case('guard_from_unknown_size')
                call guard_from_unknown_size
            case('guard_from_over_maximum')
                call guard_from_over_maximum
            case('guard_dtype_zeros')
                call guard_dtype_zeros
            case('guard_dtype_arange')
                call guard_dtype_arange
            case('guard_kernel_spec')
                call guard_kernel_spec
            case('guard_kernel_empty')
                call guard_kernel_empty
            case('guard_segments_shape')
                call guard_segments_shape
            case('guard_matrix_rank')
                call guard_matrix_rank
            case('guard_eigh_uplo')
                call guard_eigh_uplo
            case('guard_conv_spec')
                call guard_conv_spec
            case('guard_conv_input64')
                call guard_conv_input64
            case('guard_conv_weight64')
                call guard_conv_weight64
            case('guard_hadamard64')
                call guard_hadamard64
            case('guard_strided_span')
                call guard_strided_span
            case('guard_matmul_integer')
                call guard_matmul_integer
            case('guard_categorical_forms')
                call guard_categorical_forms
            case('guard_normal_shape')
                call guard_normal_shape
            case('guard_grad_argnums')
                call guard_grad_argnums
            case('guard_compile_mode')
                call guard_compile_mode
            case('guard_attention_mask')
                call guard_attention_mask
            case('guard_rope_offset')
                call guard_rope_offset
            case('guard_optional_empty')
                call guard_optional_empty
            case('guard_fused_on_cpu')
                call guard_fused_on_cpu
            case('guard_send_rank')
                call guard_send_rank
            case('guard_empty_operation')
                call guard_empty_operation
            case('guard_stale_handle')
                call guard_stale_handle
            case('guard_openmp_region')
                call guard_openmp_region
            case('guard_float64_on_gpu')
                call guard_float64_on_gpu
            case('guard_region_empty_eval')
                call guard_region_empty_eval
            case('guard_region_live_count')
                call guard_region_live_count
            case('guard_region_last_error')
                call guard_region_last_error
            case('guard_region_private')
                call guard_region_private
            case('guard_region_nested')
                call guard_region_nested
            case('guard_region_inner_team')
                call guard_region_inner_team
            case default
                found = .false.
        end select
    end subroutine run_guard

    ! an operation on a declared, never-assigned mlx_array stops
    ! a one-dimensional FFT with a normalisation outside MLX_FFT_NORMS stops
    subroutine guard_fft_norm
        type(mlx_array) :: a, r
        write(*,'(a)') 'guard_fft_norm: invalid one-dimensional FFT normalization'
        a = mlx_from([1._real32, 2._real32])
        r = mlx_fft(a, 1, norm=-42)
    end subroutine guard_fft_norm

    ! a two-dimensional FFT with a normalisation outside MLX_FFT_NORMS stops
    subroutine guard_fft2_norm
        type(mlx_array) :: a, r
        write(*,'(a)') 'guard_fft2_norm: invalid two-dimensional FFT normalization'
        a = mlx_from(reshape([1._real32, 2._real32, 3._real32, 4._real32], [2, 2]))
        r = mlx_fft2(a, [1, 2], norm=-42)
    end subroutine guard_fft2_norm

    ! a dtype outside MLX_DTYPES stops before it reaches mlx-c, which indexes a table with it unchecked
    subroutine guard_dtype_astype
        type(mlx_array) :: a, r
        write(*,'(a)') 'guard_dtype_astype: mlx_astype to a dtype outside MLX_DTYPES'
        a = mlx_from([1._real32, 2._real32])
        r = mlx_astype(a, 99)
    end subroutine guard_dtype_astype

    ! a default-integer scalar the int8 kind cannot hold: the operator stops rather than wrap 300
    subroutine guard_scalar_int8
        type(mlx_array) :: r
        write(*,'(a)') 'guard_scalar_int8: an int8 array plus 300'
        r = mlx_astype(mlx_from([1]), MLX_DTYPES%int8)+300
    end subroutine guard_scalar_int8

    ! the one-dimension section of a dimension the array does not have stops, as every dimension argument does
    subroutine guard_slice_dim_rank
        type(mlx_array) :: a, r
        write(*,'(a)') 'guard_slice_dim_rank: dimension 3 of a rank-2 array'
        a = mlx_zeros([2, 3])
        r = mlx_slice(a, 3, 1, 1)
    end subroutine guard_slice_dim_rank

    ! a one-dimension section beyond the extent stops in the full form's bounds check
    subroutine guard_slice_dim_bound
        type(mlx_array) :: a, r
        write(*,'(a)') 'guard_slice_dim_bound: rows 1 to 3 of a (2, 3) array'
        a = mlx_zeros([2, 3])
        r = mlx_slice(a, 1, 1, 3)
    end subroutine guard_slice_dim_bound

    ! the 101st operator after an evaluation, under a build limit of 100, stops (test_build_limit of the array
    ! tester builds the first 100)
    subroutine guard_build_limit
        type(mlx_array) :: a, b
        integer         :: i
        write(*,'(a)') 'guard_build_limit: the 101st operator under a build limit of 100'
        a = mlx_from([1._real32, 2._real32])
        call mlx_eval(a)
        call mlx_set_build_limit(100)
        do i = 1, 101
            b = a + a
        end do
    end subroutine guard_build_limit

    ! the check of the library's first entry, handed a version that is not the MLX running, stops: the path a
    ! process takes whose MLX is not the one the library was built against
    subroutine guard_runtime_version
        write(*,'(a)') 'guard_runtime_version: the first entry''s check of MLX''s version, built against MLX 0.0.0'
        call mlxf_require_mlx_version('guard_runtime_version', '0.0.0')
    end subroutine guard_runtime_version

    ! the program errors of mlx_clamp_indices stop, as an operator's do: indices that are not integers, an extent
    ! below 1, a slab size below 1 or above the extent, and an array never assigned
    subroutine guard_clamp( which )
        character(len=*), intent(in) :: which
        type(mlx_array) :: idx, empty, clamped, in_range
        write(*,'(a)') which//': mlx_clamp_indices given a program error'
        idx = mlx_from([1, 2, 3])
        select case( which )
            case('guard_clamp_kind')
                call mlx_clamp_indices(mlx_from([1._real32, 2._real32]), 5, clamped, in_range)
            case('guard_clamp_extent')
                call mlx_clamp_indices(idx, 0, clamped, in_range)
            case('guard_clamp_size_low')
                call mlx_clamp_indices(idx, 5, clamped, in_range, size=0)
            case('guard_clamp_size_high')
                call mlx_clamp_indices(idx, 5, clamped, in_range, size=6)
            case default
                call mlx_clamp_indices(empty, 5, clamped, in_range)
        end select
    end subroutine guard_clamp

    ! a negative default-integer scalar with an unsigned array: a stop, not a wrapped 2**32-1
    subroutine guard_scalar_unsigned
        type(mlx_array) :: r
        write(*,'(a)') 'guard_scalar_unsigned: -1 plus a uint32 array'
        r = -1+mlx_astype(mlx_from([1]), MLX_DTYPES%uint32)
    end subroutine guard_scalar_unsigned

    ! 256 compared with a uint8 array: a stop, not a comparison with 0
    subroutine guard_scalar_uint8
        type(mlx_array) :: r
        write(*,'(a)') 'guard_scalar_uint8: a uint8 array compared with 256'
        r = mlx_astype(mlx_from([1]), MLX_DTYPES%uint8) == 256
    end subroutine guard_scalar_uint8

    ! as guard_dtype_astype, through mlx_zeros
    subroutine guard_dtype_zeros
        type(mlx_array) :: r
        write(*,'(a)') 'guard_dtype_zeros: mlx_zeros of a dtype outside MLX_DTYPES'
        r = mlx_zeros([2, 3], dtype=-1)
    end subroutine guard_dtype_zeros

    ! as guard_dtype_astype, through mlx_arange
    subroutine guard_dtype_arange
        type(mlx_array) :: r
        write(*,'(a)') 'guard_dtype_arange: mlx_arange of a dtype outside MLX_DTYPES'
        r = mlx_arange(0.d0, 4.d0, dtype=99)
    end subroutine guard_dtype_arange

    ! a kernel spec that names no output stops when the kernel is built (it has both backends' sources, so the stop
    ! is the missing output's on either)
    subroutine guard_kernel_spec
        type(mlx_custom_kernel_spec) :: spec
        type(mlx_custom_kernel)      :: k
        write(*,'(a)') 'guard_kernel_spec: a custom kernel built from a spec without outputs'
        spec%name = 'mlxf_guard_no_output'
        spec%source = 'uint elem = thread_position_in_grid.x;'
        spec%cuda_source = 'int elem = blockIdx.x * blockDim.x + threadIdx.x;'
        k = mlx_custom_kernel(spec)
    end subroutine guard_kernel_spec

    ! applying a declared, never-built custom kernel stops, with or without a status
    subroutine guard_kernel_empty
        type(mlx_custom_kernel)      :: k
        type(mlx_array)              :: none(0)
        type(mlx_array), allocatable :: outputs(:)
        integer                      :: st
        write(*,'(a)') 'guard_kernel_empty: applying an empty custom kernel'
        call k%apply(none, outputs, status=st)
    end subroutine guard_kernel_empty

    ! segments whose first dimension is not of extent 2 stop: the shift of their bounds would broadcast a (1, n)
    ! array into pairs before MLX saw it
    subroutine guard_segments_shape
        type(mlx_array) :: a, b, r
        write(*,'(a)') 'guard_segments_shape: mlx_segmented_mm with a (1, 3) array of segments'
        a = mlx_from(reshape([1._real32, 2._real32, 3._real32, 4._real32], [2, 2]))
        b = mlx_from(reshape([1._real32, 2._real32, 3._real32, 4._real32], [2, 2]))
        r = mlx_segmented_mm(a, b, mlx_from(reshape([1, 2, 1], [1, 3])))
    end subroutine guard_segments_shape

    ! a factorisation of an array without a second dimension stops
    subroutine guard_matrix_rank
        type(mlx_array) :: a, q, r
        write(*,'(a)') 'guard_matrix_rank: mlx_qr of a rank-1 array'
        a = mlx_from([1._real32, 2._real32, 3._real32])
        call mlx_qr(a, q, r)
    end subroutine guard_matrix_rank

    ! a triangle that is neither 'L' nor 'U' stops
    subroutine guard_eigh_uplo
        type(mlx_array) :: a, r
        write(*,'(a)') 'guard_eigh_uplo: mlx_eigvalsh with the triangle X'
        a = mlx_from(reshape([2._real32, 1._real32, 1._real32, 3._real32], [2, 2]))
        r = mlx_eigvalsh(a, uplo='X')
    end subroutine guard_eigh_uplo

    ! a list of the convolution spec with neither one value nor one per spatial dimension stops
    subroutine guard_conv_spec
        type(mlx_array) :: a, w, r
        real(real32)    :: x(1, 4, 4, 1), k(1, 2, 2, 1)
        write(*,'(a)') 'guard_conv_spec: mlx_conv2d with three strides'
        x = 1._real32
        k = 1._real32
        a = mlx_from(x)
        w = mlx_from(k)
        r = mlx_conv2d(a, w, mlx_conv_spec(stride=[1, 1, 1]))
    end subroutine guard_conv_spec

    ! an otherwise valid identity convolution must not silently round a float64 input through float32
    subroutine guard_conv_input64
        type(mlx_array) :: a, w, r
        write(*,'(a)') 'guard_conv_input64: float64 input with float32 kernels'
        a = mlx_from(reshape([1._real64+2._real64**(-30)], [1, 1, 1]))
        w = mlx_from(reshape([1._real32], [1, 1, 1]))
        r = mlx_conv1d(a, w)
    end subroutine guard_conv_input64

    ! the kernels alone can promote a convolution to float64, so that operand is guarded too
    subroutine guard_conv_weight64
        type(mlx_array) :: a, w, r
        write(*,'(a)') 'guard_conv_weight64: float32 input with float64 kernels'
        a = mlx_from(reshape([1._real32], [1, 1, 1, 1]))
        w = mlx_from(reshape([1._real64+2._real64**(-30)], [1, 1, 1, 1]))
        r = mlx_conv_general(a, w)
    end subroutine guard_conv_weight64

    ! a float64 Hadamard input is rejected at construction, before MLX's deferred type error
    subroutine guard_hadamard64
        type(mlx_array) :: a, r
        write(*,'(a)') 'guard_hadamard64: float64 Hadamard input'
        a = mlx_from([1._real64, 2._real64, 3._real64, 4._real64])
        r = mlx_hadamard_transform(a)
    end subroutine guard_hadamard64

    ! a strided view that reaches one element past the end of its input stops
    subroutine guard_strided_span
        type(mlx_array) :: a, r
        real(real32)    :: x(3, 4)
        write(*,'(a)') 'guard_strided_span: mlx_as_strided reaching past the last element'
        x = 1._real32
        a = mlx_from(x)
        r = mlx_as_strided(a, [3, 4], [1, 3], offset=1)
    end subroutine guard_strided_span

    ! MLX multiplies inexact matrices only: matmul of two integer arrays stops, unlike Fortran's
    subroutine guard_matmul_integer
        type(mlx_array) :: a, b, r
        integer(int32)  :: x(2, 2)
        write(*,'(a)') 'guard_matmul_integer: matmul of two int32 arrays'
        x = 1
        a = mlx_from(x)
        b = mlx_from(x)
        r = matmul(a, b)
    end subroutine guard_matmul_integer

    ! num_samples and shape are two forms of a categorical draw: both together stop
    subroutine guard_categorical_forms
        type(mlx_array) :: logits, r
        real(real32)    :: x(3)
        write(*,'(a)') 'guard_categorical_forms: mlx_random_categorical with num_samples and shape'
        x = 0._real32
        logits = mlx_from(x)
        r = mlx_random_categorical(logits, num_samples=2, shape=[2])
    end subroutine guard_categorical_forms

    ! an array mean that does not broadcast to the sample's shape stops (MLX 0.32.4 would return its shape)
    subroutine guard_normal_shape
        type(mlx_array) :: loc, r
        real(real32)    :: x(5)
        write(*,'(a)') 'guard_normal_shape: mlx_random_normal of shape [1] with a mean of 5 elements'
        x = 0._real32
        loc = mlx_from(x)
        r = mlx_random_normal([1], loc)
    end subroutine guard_normal_shape

    ! a position among the inputs is one-based: 0 stops (MLX would take it for the first input)
    subroutine guard_grad_argnums
        type(mlx_function)      :: f
        type(mlx_grad_function) :: g
        write(*,'(a)') 'guard_grad_argnums: mlx_value_and_grad with argnums [0]'
        f = mlx_function(guard_callback)
        g = mlx_value_and_grad(f, [0])
    end subroutine guard_grad_argnums

    ! a compile mode outside MLX_COMPILE_MODES stops
    subroutine guard_compile_mode
        write(*,'(a)') 'guard_compile_mode: mlx_set_compile_mode(99)'
        call mlx_set_compile_mode(99)
    end subroutine guard_compile_mode

    ! a causal attention is its own mask: an array mask with it stops
    subroutine guard_attention_mask
        type(mlx_array) :: q, m, r
        real(real32)    :: x(2, 3, 1, 1), keep(3, 3)
        write(*,'(a)') 'guard_attention_mask: mlx_scaled_dot_product_attention, causal and with a mask'
        x = 1._real32
        keep = 0._real32
        q = mlx_from(x)
        m = mlx_from(keep)
        r = mlx_scaled_dot_product_attention(q, q, q, mlx_attention_spec(causal=.true.), mask=m)
    end subroutine guard_attention_mask

    ! a rank-1 offset of one element for two batches stops (MLX's GPU kernel would read one per batch)
    subroutine guard_rope_offset
        type(mlx_array) :: a, o, r
        real(real32)    :: x(4, 3, 2)
        write(*,'(a)') 'guard_rope_offset: mlx_rope with a rank-1 offset of one element for two batches'
        x = 1._real32
        a = mlx_from(x)
        o = mlx_from([7_int32])
        r = mlx_rope(a, offset=o)
    end subroutine guard_rope_offset

    ! an optional array that is given must be live: an empty weight stops instead of counting as absent
    subroutine guard_optional_empty
        type(mlx_array) :: a, empty, r
        real(real32)    :: x(4, 3)
        write(*,'(a)') 'guard_optional_empty: mlx_layer_norm with an empty weight'
        x = 1._real32
        a = mlx_from(x)
        r = mlx_layer_norm(a, weight=empty)
    end subroutine guard_optional_empty

    ! MLX's fused attention kernel is the GPU's: demanded on the CPU device, the attention stops
    subroutine guard_fused_on_cpu
        type(mlx_array) :: q, r
        real(real32)    :: x(64, 3, 1, 1)
        write(*,'(a)') 'guard_fused_on_cpu: mlx_scaled_dot_product_attention with force_fused on the CPU device'
        call mlx_set_default_device(MLX_DEVICES%cpu)
        x = 1._real32
        q = mlx_from(x)
        r = mlx_scaled_dot_product_attention(q, q, q, mlx_attention_spec(force_fused=.true.))
    end subroutine guard_fused_on_cpu

    ! a rank is one-based: sending to rank 0 stops (MLX would take it for the first member)
    subroutine guard_send_rank
        type(mlx_array) :: a, r
        real(real32)    :: x(3)
        integer         :: st
        write(*,'(a)') 'guard_send_rank: mlx_send to rank 0, with a status that MLX''s own refusals would fill'
        x = 1._real32
        a = mlx_from(x)
        r = mlx_send(a, 0, status=st)
    end subroutine guard_send_rank

    ! mlx_from of an array of unknown size stops: GNU Fortran passes an empty array constructor to the assumed-rank
    ! dummy with extent -1 (an assumed-size actual has the same extent, and the compiler warns of it). When a
    ! compiler passes the constructor with extent 0, this guard stops failing and becomes a plain empty array
    subroutine guard_from_unknown_size
        type(mlx_array) :: a
        write(*,'(a)') 'guard_from_unknown_size: mlx_from of an empty array constructor'
        a = mlx_from([real(real32) ::])
    end subroutine guard_from_unknown_size

    ! mlx_from of an array beyond the maximum buffer of the Metal allocator stops: the allocator refuses it before
    ! it copies, so the array is allocated and never written. mlx_from_checked returns a status there. A session
    ! whose allocator names no maximum, or that cannot reserve the array, returns: the guard then fails
    subroutine guard_from_over_maximum
        real(real32), allocatable :: big(:,:)
        type(mlx_array)           :: a
        integer(int64)            :: maxbuf
        integer                   :: ierr
        write(*,'(a)') 'guard_from_over_maximum: mlx_from of an array beyond the maximum buffer'
        maxbuf = mlx_device_info_size(MLX_DEVICES%gpu, 'max_buffer_length')
        if( maxbuf <= 0_int64 ) return
        allocate(big(2**20, int(maxbuf / (4_int64 * 2_int64**20)) + 1), stat=ierr)
        if( ierr /= 0 ) return
        a = mlx_from(big)
    end subroutine guard_from_over_maximum

    ! the callback of the guards that need a function: its first input back
    subroutine guard_callback( inputs, outputs, status )
        type(mlx_array), intent(in)               :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,         intent(out)              :: status
        allocate(outputs(1))
        outputs(1) = inputs(1)
        status = 0
    end subroutine guard_callback

    subroutine guard_empty_operation
        type(mlx_array) :: a, b
        write(*,'(A)') 'guard_empty_operation: exp of an empty mlx_array'
        b = exp(a)
    end subroutine guard_empty_operation

    ! a copy made by allocate(source=) is used after its object was released: it stops as stale
    subroutine guard_stale_handle
        real(real32)                 :: x(3)
        type(mlx_array)              :: a, b
        type(mlx_array), allocatable :: s
        x = 1.0_real32
        a = mlx_from(x)
        allocate(s, source=a)
        call a%kill()
        write(*,'(A)') 'guard_stale_handle: exp of a stale copy'
        b = exp(s)
    end subroutine guard_stale_handle

    ! a library call from a thread of a parallel region other than the initial thread stops
    subroutine guard_openmp_region
        real(real32)    :: x(3)
        type(mlx_array) :: a
        x = 1.0_real32
        write(*,'(A)') 'guard_openmp_region: mlx_from on a worker thread of a parallel region'
        !$omp parallel num_threads(2) default(shared) private(a)
        if( on_worker_thread() ) a = mlx_from(x)
        !$omp end parallel
    end subroutine guard_openmp_region

    ! a float64 operation built on the GPU stops (Metal has no float64)
    subroutine guard_float64_on_gpu
        real(real64)    :: x(3)
        type(mlx_array) :: a, b
        x = 1.0_real64
        call mlx_set_default_device(MLX_DEVICES%gpu)
        a = mlx_from(x)
        write(*,'(A)') 'guard_float64_on_gpu: a float64 addition on the GPU'
        b = a + a
    end subroutine guard_float64_on_gpu

    ! the one-thread guard runs before the operands are looked at: evaluating an empty list on a worker thread of
    ! a parallel region stops although there is nothing to evaluate
    subroutine guard_region_empty_eval
        type(mlx_array) :: none(0)
        write(*,'(A)') 'guard_region_empty_eval: mlx_eval of an empty list on a worker thread of a parallel region'
        !$omp parallel num_threads(2) default(shared)
        if( on_worker_thread() ) call mlx_eval(none)
        !$omp end parallel
    end subroutine guard_region_empty_eval

    ! the registry's count is read only from the thread that builds graphs
    subroutine guard_region_live_count
        integer :: n
        write(*,'(A)') 'guard_region_live_count: mlx_live_count on a worker thread of a parallel region'
        !$omp parallel num_threads(2) default(shared) private(n)
        if( on_worker_thread() ) n = mlx_live_count()
        !$omp end parallel
    end subroutine guard_region_live_count

    ! the last error is process-global: it is read only from the thread that builds graphs
    subroutine guard_region_last_error
        character(len=:), allocatable :: msg
        write(*,'(A)') 'guard_region_last_error: mlx_last_error on a worker thread of a parallel region'
        !$omp parallel num_threads(2) default(shared) private(msg)
        if( on_worker_thread() ) msg = mlx_last_error()
        !$omp end parallel
    end subroutine guard_region_last_error

    ! a live handle copied into a parallel region (firstprivate, a bitwise copy) and released by a worker thread
    ! stops: the registry would be updated from several threads
    subroutine guard_region_private
        real(real32)    :: x(3)
        type(mlx_array) :: a
        x = 1.0_real32
        a = mlx_from(x)
        write(*,'(A)') 'guard_region_private: a firstprivate live handle released on a worker thread'
        !$omp parallel num_threads(2) default(shared) firstprivate(a)
        if( on_worker_thread() ) call a%kill()
        !$omp end parallel
    end subroutine guard_region_private

    ! thread 0 of a nested region is the initial thread only when the thread of every enclosing level is: a call
    ! in a region a worker thread opens stops
    subroutine guard_region_nested
        real(real32)    :: x(3)
        type(mlx_array) :: a
        x = 1.0_real32
        write(*,'(A)') 'guard_region_nested: mlx_from in a region a worker thread opens'
        !$omp parallel num_threads(2) default(shared) private(a)
        if( on_worker_thread() )then
            !$omp parallel num_threads(1) default(shared) private(a)
            a = mlx_from(x)
            !$omp end parallel
        endif
        !$omp end parallel
    end subroutine guard_region_nested

    ! a worker thread of a team the initial thread opens inside a parallel region is not the initial thread either: a
    ! call there stops. The inner region has a second thread only where the runtime nests: an OpenMP 5 runtime
    ! reads the number of active levels, an older one (the libgomp of GCC 8, which Red Hat's later compilers link)
    ! its nesting switch as well. OpenMP 5.0 deprecates the switch, so it is declared here and not taken from
    ! omp_lib, where a compiler may warn on its use
    subroutine guard_region_inner_team
        !$ use omp_lib, only: omp_set_max_active_levels
        !$ interface
        !$     subroutine omp_set_nested( nested )
        !$         logical, intent(in) :: nested
        !$     end subroutine omp_set_nested
        !$ end interface
        real(real32)    :: x(3)
        type(mlx_array) :: a
        x = 1.0_real32
        write(*,'(A)') 'guard_region_inner_team: mlx_from on a worker thread of a team inside a parallel region'
        !$ call omp_set_nested(.true.)
        !$ call omp_set_max_active_levels(2)
        !$omp parallel num_threads(2) default(shared) private(a)
        if( .not. on_worker_thread() )then
            !$omp parallel num_threads(2) default(shared) private(a)
            if( on_worker_thread() ) a = mlx_from(x)
            !$omp end parallel
        endif
        !$omp end parallel
    end subroutine guard_region_inner_team

    ! a thread other than thread 0 of the innermost parallel region
    logical function on_worker_thread()
        !$ use omp_lib, only: omp_get_thread_num
        on_worker_thread = .false.
        !$ on_worker_thread = omp_get_thread_num() /= 0
    end function on_worker_thread

end module mlxf_test_registry
