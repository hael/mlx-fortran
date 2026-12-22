!@descr: versions of mlx-fortran, of the mlx-c and MLX it was built against and of the MLX it runs on; the runtime description
module mlxf_version
use mlxf_defs,   only: MLX_DEVICES
use mlxf_device, only: mlxf_backend_description, mlxf_enter, mlxf_mlx_version, mlx_device_count, mlx_default_device, &
                       mlx_device_info_string
implicit none

public :: mlxf_version_string, mlxf_build_description, mlx_runtime_version, mlxf_runtime_description
private

#include "mlxf_build_info.inc"

contains

    ! the mlx-fortran release
    pure function mlxf_version_string() result(v)
        character(len=:), allocatable :: v
        v = BUILD_INFO_RELEASE
    end function mlxf_version_string

    ! the release, build type and Fortran compiler, the mlx-c and MLX the library was configured with, and the
    ! commit its source was at when it was built ("commit <12 digits>", "with uncommitted edits" where its tree
    ! had any; "no commit recorded" where the source was not a git checkout)
    pure function mlxf_build_description() result(d)
        character(len=:), allocatable :: d
        ! written at every build; local to this function, so that a new commit leaves the module file as it is
#include "mlxf_source_info.inc"
        d = 'mlx-fortran '//BUILD_INFO_RELEASE//' ('//BUILD_INFO_BUILD_TYPE//', '//BUILD_INFO_FC//&
            &', mlx-c '//BUILD_INFO_MLXC//', MLX '//BUILD_INFO_MLX//'), '//BUILD_INFO_SOURCE
    end function mlxf_build_description

    ! the version of the MLX library loaded at run time: the one the library was built against, since the first
    ! entry stops on another
    function mlx_runtime_version() result(v)
        character(len=:), allocatable :: v
        call mlxf_enter('mlx_runtime_version')
        v = mlxf_mlx_version('mlx_runtime_version')
    end function mlx_runtime_version

    ! what decides MLX's arithmetic and its start-up here: its version, the default device, the GPU's architecture,
    ! MLX_ENABLE_TF32 (MLX's own variable: unset or 1 lets GPUs with matrix units multiply float32 at reduced
    ! precision; the library never changes it) and MLX_PTX_CACHE_DIR (MLX's own too: the directory of its cache of
    ! compiled CUDA kernels, which mlx_set_kernel_cache_dir names)
    function mlxf_runtime_description() result(d)
        character(len=:), allocatable :: d, dev, arch
        call mlxf_enter('mlxf_runtime_description')
        dev = 'cpu'
        if( mlx_default_device() == MLX_DEVICES%gpu ) dev = 'gpu'
        arch = 'none'
        if( mlx_device_count(MLX_DEVICES%gpu) > 0 ) arch = mlx_device_info_string(MLX_DEVICES%gpu, 'architecture')
        d = 'MLX '//mlx_runtime_version()//'; default device '//dev//'; GPU architecture '//arch//&
            &mlxf_backend_description()//&
            &'; MLX_ENABLE_TF32='//environment_value('MLX_ENABLE_TF32')//&
            &'; MLX_PTX_CACHE_DIR='//environment_value('MLX_PTX_CACHE_DIR')
    end function mlxf_runtime_description

    ! what a variable of MLX's holds in the environment of the process, or "unset"
    function environment_value( name ) result(v)
        character(len=*), intent(in) :: name
        character(len=:), allocatable :: v
        integer :: n, stat
        v = 'unset'
        call get_environment_variable(name, length=n, status=stat)
        if( stat /= 0 ) return
        deallocate(v)
        allocate(character(len=n) :: v)
        if( n > 0 ) call get_environment_variable(name, value=v, status=stat)
    end function environment_value

end module mlxf_version
