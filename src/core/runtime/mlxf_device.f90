!@descr: devices and initialisation: the backend, the device count, the default device, device information, the default stream
! The first public call installs the error handler and compares the MLX the process runs on with the MLX the library
! was built against: on another MLX the process stops there, since the generated layer and the binding's measured
! behaviour belong to the build's MLX. A GPU is present when MLX can open one; without one a Metal or CUDA build of
! MLX cannot allocate on either device, and the first operation that would allocate stops.
! A CPU-only build of MLX (no GPU backend) has no GPU and allocates on the CPU device.
module mlxf_device
use, intrinsic :: iso_c_binding,   only: c_bool, c_int, c_null_char, c_ptr, c_size_t
use, intrinsic :: iso_fortran_env, only: int64
use mlxf_c_types,                  only: mlxc_device, mlxc_device_info, mlxc_stream, mlxc_string, MLXC_CPU, MLXC_GPU
use mlxf_c_device,                 only: mlxc_device_new, mlxc_device_new_type, mlxc_device_free, &
                                         mlxc_get_default_device, mlxc_set_default_device, mlxc_device_get_type, &
                                         mlxc_device_count, mlxc_device_info_new, mlxc_device_info_get, &
                                         mlxc_device_info_free, mlxc_device_info_get_size, mlxc_device_info_get_string, &
                                         mlxc_device_info_has_key, mlxc_device_is_available
use mlxf_c_metal,                  only: mlxc_metal_is_available, mlxc_metal_start_capture, mlxc_metal_stop_capture
use mlxf_c_cuda,                   only: mlxc_cuda_is_available
use mlxf_c_stream,                 only: mlxc_stream_new, mlxc_get_default_stream, mlxc_stream_free, mlxc_synchronize
use mlxf_c_string,                 only: mlxc_string_new, mlxc_string_data, mlxc_string_free
use mlxf_c_version,                only: mlxc_version
use mlxf_defs,                     only: MLX_ERROR_CLASSES
use mlxf_libc,                     only: c_string_copy
use mlxf_error,                    only: mlxf_check, mlxf_fail, mlxf_report, mlxf_install_error_handler, &
                                         mlxf_guard_thread
implicit none

public :: mlx_metal_is_available, mlx_cuda_is_available, mlx_device_count, mlx_default_device, mlx_set_default_device
public :: mlx_device_info_size
public :: mlx_device_info_string, mlxf_enter, mlxf_require_device, mlxf_default_stream, mlxf_synchronize_device
public :: mlx_device_is_available, mlx_metal_start_capture, mlx_metal_stop_capture
public :: mlxf_backend_description
public :: mlxf_mlx_version, mlxf_version_mismatch, mlxf_require_mlx_version, mlxf_initialised
private

#include "mlxf_build_info.inc"
#include "mlxf_c_features.inc"

integer, parameter :: NOT_INITIALISED = 0, WITH_DEVICE = 1, METAL_WITHOUT_DEVICE = 2, CUDA_WITHOUT_DEVICE = 3

! whether the library has initialised (error handler installed) and whether it can allocate on a device
integer :: init_state = NOT_INITIALISED

contains

    ! Compiled targets describe the build even without a CUDA device. NAX needs an open Metal device.
    function mlxf_backend_description() result(d)
#if MLXF_HAS_CUDA_ARCH_LIST
        use mlxf_c_cuda,   only: mlxc_cuda_get_arch_list
        use mlxf_c_types,  only: mlxc_vector_string
        use mlxf_c_vector, only: mlxc_vector_string_new, mlxc_vector_string_size, mlxc_vector_string_get, &
                                 mlxc_vector_string_free
#endif
#if MLXF_HAS_METAL_NAX
        use mlxf_c_metal, only: mlxc_metal_is_nax_available
#endif
        character(len=:), allocatable :: d, targets, nax
#if MLXF_HAS_CUDA_ARCH_LIST
        type(mlxc_vector_string) :: v
        type(c_ptr)              :: p
        integer                  :: i, status
#endif
#if MLXF_HAS_METAL_NAX
        logical(c_bool) :: available
#endif
        call mlxf_enter('mlxf_runtime_description')
#if MLXF_HAS_CUDA_ARCH_LIST
        v = mlxc_vector_string_new()
        call mlxf_check(mlxc_cuda_get_arch_list(v), 'mlxf_runtime_description', status=status)
        targets = '['
        if( status == 0 )then
            do i = 1, int(mlxc_vector_string_size(v))
                call mlxf_check(mlxc_vector_string_get(p, v, int(i-1, c_size_t)), 'mlxf_runtime_description', status=status)
                if( status /= 0 ) exit
                if( i > 1 ) targets = targets//','
                targets = targets//c_string_copy(p)
            end do
        endif
        call mlxf_check(mlxc_vector_string_free(v), 'mlxf_runtime_description')
        if( status /= 0 ) call mlxf_fail('mlxf_runtime_description', 'cannot read compiled CUDA targets')
        targets = targets//']'
#else
        targets = 'unknown'
#endif
        nax = 'unknown'
#if MLXF_HAS_METAL_NAX
        if( init_state == WITH_DEVICE )then
            if( mlx_metal_is_available() )then
                call mlxf_check(mlxc_metal_is_nax_available(available), 'mlxf_runtime_description')
                nax = 'false'
                if( available ) nax = 'true'
            endif
        endif
#endif
        d = '; CUDA targets '//targets//'; Metal NAX '//nax
    end function mlxf_backend_description

    ! every public entry: the one-thread guard, then initialisation on the first call
    subroutine mlxf_enter( proc )
        character(len=*), intent(in) :: proc
        logical(c_bool) :: metal, cuda
        integer(c_int)  :: n
        call mlxf_guard_thread(proc)
        if( init_state /= NOT_INITIALISED ) return
        call mlxf_install_error_handler()
        call mlxf_require_mlx_version(proc, BUILD_INFO_MLX)
        init_state = WITH_DEVICE
        metal = .false.
        cuda  = .false.
        call mlxf_check(mlxc_metal_is_available(metal), proc)
        call mlxf_check(mlxc_cuda_is_available(cuda), proc)
        if( .not. (metal .or. cuda) ) return
        n = 0
        call mlxf_check(mlxc_device_count(n, MLXC_GPU), proc)
        if( n > 0 ) return
        init_state = METAL_WITHOUT_DEVICE
        if( cuda ) init_state = CUDA_WITHOUT_DEVICE
    end subroutine mlxf_enter

    ! whether the first public entry has been made: what MLX reads once a process is settled before it
    logical function mlxf_initialised()
        mlxf_initialised = init_state /= NOT_INITIALISED
    end function mlxf_initialised

    ! the version of the MLX library loaded, as MLX reports it (mlx_version); enters nothing, so that the first
    ! entry can read it
    function mlxf_mlx_version( proc ) result(v)
        character(len=*), intent(in) :: proc
        character(len=:), allocatable :: v
        type(mlxc_string) :: str
        str = mlxc_string_new()
        call mlxf_check(mlxc_version(str), proc)
        v = c_string_copy(mlxc_string_data(str))
        call mlxf_check(mlxc_string_free(str), proc)
    end function mlxf_mlx_version

    ! the message for a process whose MLX (running) is not the one the library was built against (built), compared
    ! as text; empty when the two are equal
    pure function mlxf_version_mismatch( built, running ) result(msg)
        character(len=*), intent(in) :: built, running
        character(len=:), allocatable :: msg
        msg = ''
        if( len(built) == len(running) )then
            if( built == running ) return
        endif
        msg = 'built against MLX '//built//', running on MLX '//running//'; rebuild mlx-fortran against the MLX in use'
    end function mlxf_version_mismatch

    ! stops when the version of the MLX loaded is not built, the one the library was built against
    subroutine mlxf_require_mlx_version( proc, built )
        character(len=*), intent(in) :: proc, built
        character(len=:), allocatable :: msg
        msg = mlxf_version_mismatch(built, mlxf_mlx_version(proc))
        if( len(msg) > 0 ) call mlxf_fail(proc, msg)
    end subroutine mlxf_require_mlx_version

    ! an operation that allocates: stops when MLX cannot allocate in this session
    subroutine mlxf_require_device( proc )
        character(len=*), intent(in) :: proc
        call mlxf_enter(proc)
        if( init_state == METAL_WITHOUT_DEVICE ) call mlxf_fail(proc, 'no Metal device can be opened in this '//&
            &'session (headless, sandboxed or virtual); a Metal build of MLX cannot allocate on either device')
        if( init_state == CUDA_WITHOUT_DEVICE ) call mlxf_fail(proc, 'no CUDA GPU can be opened in this session '//&
            &'(none present, or none visible through CUDA_VISIBLE_DEVICES); a CUDA build of MLX cannot allocate on '//&
            &'either device')
    end subroutine mlxf_require_device

    ! whether MLX was built with its Metal backend; true on a Metal build also when no GPU opens in this session
    ! (mlx_device_count says whether one does), false on a CPU-only build, which allocates on the CPU device
    logical function mlx_metal_is_available()
        logical(c_bool) :: metal
        call mlxf_enter('mlx_metal_is_available')
        metal = .false.
        call mlxf_check(mlxc_metal_is_available(metal), 'mlx_metal_is_available')
        mlx_metal_is_available = logical(metal)
    end function mlx_metal_is_available

    ! whether MLX was built with its CUDA backend; true on a CUDA build also when no GPU opens in this session (none
    ! present, or none visible through CUDA_VISIBLE_DEVICES: mlx_device_count says whether one does)
    logical function mlx_cuda_is_available()
        logical(c_bool) :: cuda
        call mlxf_enter('mlx_cuda_is_available')
        cuda = .false.
        call mlxf_check(mlxc_cuda_is_available(cuda), 'mlx_cuda_is_available')
        mlx_cuda_is_available = logical(cuda)
    end function mlx_cuda_is_available

    ! the number of devices of a type (MLX_DEVICES%cpu or %gpu) MLX can open here
    integer function mlx_device_count( device_type )
        integer, intent(in) :: device_type
        integer(c_int) :: n
        call mlxf_enter('mlx_device_count')
        mlx_device_count = 0
        if( .not. known_device(device_type, 'mlx_device_count') ) return
        n = 0
        call mlxf_check(mlxc_device_count(n, int(device_type, c_int)), 'mlx_device_count')
        mlx_device_count = int(n)
    end function mlx_device_count

    ! whether MLX can use the first device of a type (MLX_DEVICES%cpu or %gpu) in this session
    logical function mlx_device_is_available( device_type )
        integer, intent(in) :: device_type
        type(mlxc_device) :: dev
        logical(c_bool)   :: available
        integer(c_int)    :: ierr
        call mlxf_enter('mlx_device_is_available')
        mlx_device_is_available = .false.
        if( .not. known_device(device_type, 'mlx_device_is_available') ) return
        dev = mlxc_device_new_type(int(device_type, c_int), 0_c_int)
        available = .false.
        ierr = mlxc_device_is_available(available, dev)
        call mlxf_check(mlxc_device_free(dev), 'mlx_device_is_available')
        call mlxf_check(ierr, 'mlx_device_is_available')
        mlx_device_is_available = logical(available)
    end function mlx_device_is_available

    ! starts a Metal capture of the GPU's work into the trace file path (for Xcode); Metal refuses it unless the
    ! process was started with MTL_CAPTURE_ENABLED=1, and the refusal is a status
    subroutine mlx_metal_start_capture( path, status )
        character(len=*),  intent(in)  :: path
        integer, optional, intent(out) :: status
        call mlxf_enter('mlx_metal_start_capture')
        call mlxf_check(mlxc_metal_start_capture(trim(path)//c_null_char), 'mlx_metal_start_capture', status)
    end subroutine mlx_metal_start_capture

    ! ends the Metal capture
    subroutine mlx_metal_stop_capture( status )
        integer, optional, intent(out) :: status
        call mlxf_enter('mlx_metal_stop_capture')
        call mlxf_check(mlxc_metal_stop_capture(), 'mlx_metal_stop_capture', status)
    end subroutine mlx_metal_stop_capture

    ! the type of MLX's default device: MLX_DEVICES%cpu or %gpu
    integer function mlx_default_device()
        type(mlxc_device) :: dev
        integer(c_int)    :: dtype
        call mlxf_enter('mlx_default_device')
        dev = mlxc_device_new()
        call mlxf_check(mlxc_get_default_device(dev), 'mlx_default_device')
        dtype = 0
        call mlxf_check(mlxc_device_get_type(dtype, dev), 'mlx_default_device')
        call mlxf_check(mlxc_device_free(dev), 'mlx_default_device')
        mlx_default_device = int(dtype)
    end function mlx_default_device

    ! makes a device type (MLX_DEVICES%cpu or %gpu) MLX's default for the operations that follow
    subroutine mlx_set_default_device( device_type, status )
        integer,           intent(in)  :: device_type
        integer, optional, intent(out) :: status
        type(mlxc_device) :: dev
        integer(c_int)    :: ierr
        call mlxf_enter('mlx_set_default_device')
        if( .not. known_device(device_type, 'mlx_set_default_device', status) ) return
        dev  = mlxc_device_new_type(int(device_type, c_int), 0_c_int)
        ierr = mlxc_set_default_device(dev)
        call mlxf_check(mlxc_device_free(dev), 'mlx_set_default_device')
        call mlxf_check(ierr, 'mlx_set_default_device', status)
    end subroutine mlx_set_default_device

    ! a size MLX reports for a device (max_buffer_length, memory_size, ...); -1 with status 0 when the device or
    ! the key is absent. A failure inside MLX is an error, never a -1 alone: the status, or a stop without one
    function mlx_device_info_size( device_type, key, status ) result(n)
        integer,           intent(in)  :: device_type
        character(len=*),  intent(in)  :: key
        integer, optional, intent(out) :: status
        integer(int64)         :: n
        type(mlxc_device_info) :: info
        integer(c_size_t)      :: v
        integer(c_int)         :: ierr
        logical                :: has
        call mlxf_enter('mlx_device_info_size')
        n = -1_int64
        if( .not. known_device(device_type, 'mlx_device_info_size', status) ) return
        call info_of(device_type, key, info, has, ierr)
        if( has )then
            v    = 0
            ierr = mlxc_device_info_get_size(v, info, trim(key)//c_null_char)
            if( ierr == 0 ) n = int(v, int64)
            call free_info(info, ierr)
        endif
        call mlxf_check(ierr, 'mlx_device_info_size', status)
    end function mlx_device_info_size

    ! a string MLX reports for a device (device_name, architecture, ...); empty with status 0 when the device or
    ! the key is absent. A failure inside MLX is an error, never an empty string alone: the status, or a stop
    function mlx_device_info_string( device_type, key, status ) result(s)
        integer,           intent(in)  :: device_type
        character(len=*),  intent(in)  :: key
        integer, optional, intent(out) :: status
        character(len=:), allocatable :: s
        type(mlxc_device_info) :: info
        type(c_ptr)            :: p
        integer(c_int)         :: ierr
        logical                :: has
        call mlxf_enter('mlx_device_info_string')
        s = ''
        if( .not. known_device(device_type, 'mlx_device_info_string', status) ) return
        call info_of(device_type, key, info, has, ierr)
        if( has )then
            ierr = mlxc_device_info_get_string(p, info, trim(key)//c_null_char)
            if( ierr == 0 ) s = c_string_copy(p)
            call free_info(info, ierr)
        endif
        call mlxf_check(ierr, 'mlx_device_info_string', status)
    end function mlx_device_info_string

    ! the information of a device and whether it holds key; has is true only on success, and then the caller
    ! frees info. ierr is MLX's first failure (0 for an absent device or key), and a failure leaves nothing to free
    subroutine info_of( device_type, key, info, has, ierr )
        integer,                intent(in)    :: device_type
        character(len=*),       intent(in)    :: key
        type(mlxc_device_info), intent(inout) :: info
        logical,                intent(out)   :: has
        integer(c_int),         intent(out)   :: ierr
        type(mlxc_device) :: dev
        logical(c_bool)   :: has_key
        integer(c_int)    :: ndev, ierr_free
        has  = .false.
        ndev = 0
        ierr = mlxc_device_count(ndev, int(device_type, c_int))
        if( ierr /= 0 .or. ndev == 0 ) return
        dev       = mlxc_device_new_type(int(device_type, c_int), 0_c_int)
        info      = mlxc_device_info_new()
        ierr      = mlxc_device_info_get(info, dev)
        ierr_free = mlxc_device_free(dev)
        if( ierr == 0 ) ierr = ierr_free
        has_key = .false.
        if( ierr == 0 ) ierr = mlxc_device_info_has_key(has_key, info, trim(key)//c_null_char)
        has = ierr == 0 .and. logical(has_key)
        if( .not. has ) call free_info(info, ierr)
    end subroutine info_of

    ! whether device_type is MLX_DEVICES%cpu or %gpu; another value is reported (the status, or a stop), since
    ! mlx-c indexes a table with it unchecked
    logical function known_device( device_type, proc, status )
        integer,           intent(in)  :: device_type
        character(len=*),  intent(in)  :: proc
        integer, optional, intent(out) :: status
        known_device = device_type == int(MLXC_CPU) .or. device_type == int(MLXC_GPU)
        if( known_device )then
            if( present(status) ) status = 0
        else
            call mlxf_report(proc, 'an unknown device type (MLX_DEVICES%cpu or %gpu)', &
                &MLX_ERROR_CLASSES%argument, status)
        endif
    end function known_device

    ! frees device information, keeping the first failure in ierr
    subroutine free_info( info, ierr )
        type(mlxc_device_info), intent(inout) :: info
        integer(c_int),         intent(inout) :: ierr
        integer(c_int) :: ierr_free
        ierr_free = mlxc_device_info_free(info)
        if( ierr == 0 ) ierr = ierr_free
    end subroutine free_info

    ! the default stream of the default device; the caller frees it with mlxc_stream_free
    function mlxf_default_stream( proc ) result(s)
        character(len=*), intent(in) :: proc
        type(mlxc_stream) :: s
        type(mlxc_device) :: dev
        dev = mlxc_device_new()
        call mlxf_check(mlxc_get_default_device(dev), proc)
        s = mlxc_stream_new()
        call mlxf_check(mlxc_get_default_stream(s, dev), proc)
        call mlxf_check(mlxc_device_free(dev), proc)
    end function mlxf_default_stream

    ! waits for the work queued on the default stream of a device type present here
    subroutine mlxf_synchronize_device( device_type, proc, status )
        integer,           intent(in)  :: device_type
        character(len=*),  intent(in)  :: proc
        integer, optional, intent(out) :: status
        type(mlxc_device) :: dev
        type(mlxc_stream) :: s
        integer(c_int)    :: ierr
        if( present(status) ) status = 0
        if( mlx_device_count(device_type) == 0 ) return
        dev  = mlxc_device_new_type(int(device_type, c_int), 0_c_int)
        s    = mlxc_stream_new()
        ierr = mlxc_get_default_stream(s, dev)
        if( ierr == 0 ) ierr = mlxc_synchronize(s)
        call mlxf_check(mlxc_stream_free(s), proc)
        call mlxf_check(mlxc_device_free(dev), proc)
        call mlxf_check(ierr, proc, status)
    end subroutine mlxf_synchronize_device

end module mlxf_device
