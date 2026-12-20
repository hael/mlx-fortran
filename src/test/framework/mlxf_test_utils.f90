!@descr: assertions, suite tracking and the summary of mlxf_test_exec
! Adapted from SIMPLE's simple_test_utils: same names and output, without SIMPLE's types.
module mlxf_test_utils
use, intrinsic :: iso_c_binding,   only: c_int
use, intrinsic :: iso_fortran_env, only: output_unit, int32, int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite, ieee_is_nan
use mlxf,                          only: MLX_DEVICES, MLX_DTYPES, mlx_array, mlx_from, mlx_to, reshape, &
                                         mlx_device_count, mlx_default_device, mlx_metal_is_available, &
                                         mlx_cuda_is_available, mlx_last_error
use mlxf_test_defs,                only: elem_tolerance, ELEM_SEED_CALIBRATION, ELEM_SEEDS_JUDGED, CUDA_EXPECTED, &
                                         expected_failure
use mlxf_test_reduce,              only: nan_maxval
use mlxf_test_random,              only: set_fixed_seed, seeded_random
implicit none
private

public :: assert_true, assert_false, assert_int, assert_real, assert_double, assert_char
public :: begin_test_suite, end_test_suite, report_summary
public :: tests_run, tests_failed
public :: bits_equal, test_devices, device_name, gpu_present, cpu_only_mlx, gpu_check_runs
public :: gpu_only_skip, cpu_matmul_shape_exact, metal_check_runs
public :: judge_error, find_tolerance, family_seeds, seeded_uniform, seeded_array, shaped_error, digest_bits
public :: checked_error, comparison_report
public :: wait_for_go_file, expected_question, require_gpu

integer,      parameter :: MSGLEN      = 512
! a part process polls for its go file this often (microseconds), and gives up after this many seconds
integer,      parameter :: GO_POLL_US  = 10000
real(real64), parameter :: GO_WAIT_MAX = 3600._real64
! the neighbours each way along dimension 1 that the record of the worst element keeps
integer,      parameter :: WINDOW      = 2
! MLXF_REQUIRE_GPU, a compile definition of mlxf_test_exec (test/CMakeLists.txt): a session that opens no GPU stops
! before any test
#ifdef MLXF_REQUIRE_GPU
logical, parameter :: GPU_REQUIRED = .true.
#else
logical, parameter :: GPU_REQUIRED = .false.
#endif

type :: test_suite_result
    character(len=MSGLEN) :: name      = ''
    integer               :: checks    = 0
    integer               :: failures  = 0
    logical               :: completed = .false.
    integer(int64)        :: t_start   = 0_int64
    real                  :: seconds   = 0.
end type test_suite_result

! question: above 0 for a failure the CUDA session expects, the stable upstream exception ID in the test policy
type :: test_failure
    character(len=MSGLEN) :: suite    = ''
    character(len=MSGLEN) :: message  = ''
    integer               :: question = 0
end type test_failure

! the comparison with the largest error since the last assertion: the result's shape, the subscripts of its worst
! element, and the values, references and bounds of the window along dimension 1 (subscripts lo to hi)
type :: comparison_record
    logical              :: held = .false.
    real(real64)         :: err  = 0._real64
    integer, allocatable :: shp(:), at(:)
    integer              :: lo                = 0
    integer              :: hi                = 0
    real(real64)         :: got(2*WINDOW+1)   = 0._real64
    real(real64)         :: ref(2*WINDOW+1)   = 0._real64
    real(real64)         :: bound(2*WINDOW+1) = 0._real64
end type comparison_record

interface bits_equal
    module procedure bits_equal_r32, bits_equal_r64, bits_equal_c32
end interface bits_equal

! a seeded operand of any rank up to five, float64 when wide and rounded to float32 otherwise
interface seeded_array
    module procedure seeded_array1, seeded_array2, seeded_array3, seeded_array4, seeded_array5
end interface seeded_array

! a result's largest error against a reference relative to max(1, bound); the reference's shape is the shape the
! result must have, and a result of another shape or dtype gives huge
interface shaped_error
    module procedure shaped_error0, shaped_error1, shaped_error2, shaped_error3, shaped_error4, shaped_error5
end interface shaped_error

integer :: tests_run    = 0
integer :: tests_failed = 0
integer :: active_suite = 0
type(test_suite_result), allocatable :: suites(:)
type(test_failure),      allocatable :: failures(:)
type(comparison_record) :: worst

interface
    integer(c_int) function usleep( useconds ) bind(c, name='usleep')
        import :: c_int
        integer(c_int), value :: useconds
    end function usleep
end interface

contains

    ! storage identity of reals, NaN payloads and signed zeros included (never == on reals)
    elemental logical function bits_equal_r32( a, b )
        real(real32), intent(in) :: a, b
        bits_equal_r32 = transfer(a, 0_int32) == transfer(b, 0_int32)
    end function bits_equal_r32

    elemental logical function bits_equal_r64( a, b )
        real(real64), intent(in) :: a, b
        bits_equal_r64 = transfer(a, 0_int64) == transfer(b, 0_int64)
    end function bits_equal_r64

    elemental logical function bits_equal_c32( a, b )
        complex(real32), intent(in) :: a, b
        bits_equal_c32 = transfer(a, 0_int64) == transfer(b, 0_int64)
    end function bits_equal_c32

    ! the devices a test runs on, by the session and device=cpu|gpu|all (default all): with a GPU (Metal or CUDA),
    ! those asked for; a GPU backend without a GPU, none, since MLX cannot allocate (a skip: under MLXF_REQUIRE_GPU
    ! mlxf_test_exec stops before any test); a CPU-only MLX, the CPU device (device=gpu asks for a GPU-only check)
    subroutine test_devices( devs )
        integer, allocatable, intent(out) :: devs(:)
        character(len=64) :: arg, which
        integer           :: i
        which = 'all'
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            if( index(arg, 'device=') == 1 ) which = arg(8:)
        end do
        allocate(devs(0))
        if( .not. gpu_present() )then
            if( .not. cpu_only_mlx() )then
                write(output_unit,'(A)') no_device_skip()
                return
            endif
            if( trim(which) == 'gpu' )then
                call gpu_only_skip('device=gpu')
            else
                devs = [MLX_DEVICES%cpu]
            endif
            return
        endif
        select case( trim(which) )
            case( 'cpu' )
                devs = [MLX_DEVICES%cpu]
            case( 'gpu' )
                devs = [MLX_DEVICES%gpu]
            case default
                devs = [MLX_DEVICES%cpu, MLX_DEVICES%gpu]
        end select
    end subroutine test_devices

    ! a GPU device opens in this session (the one query of the GPU count in test code outside the device tester)
    logical function gpu_present()
        gpu_present = mlx_device_count(MLX_DEVICES%gpu) > 0
    end function gpu_present

    ! this MLX was built without a GPU backend (neither Metal nor CUDA): no GPU, and the CPU device allocates on
    ! the heap
    logical function cpu_only_mlx()
        logical :: metal, cuda
        metal = mlx_metal_is_available()
        cuda  = mlx_cuda_is_available()
        cpu_only_mlx = .not. (metal .or. cuda)
    end function cpu_only_mlx

    ! the skip of a session whose GPU backend opens no GPU, naming the backend (MLX allocates on neither device)
    function no_device_skip() result(line)
        character(len=:), allocatable :: line
        line = '    SKIP: no GPU device in this session; a Metal build of MLX cannot allocate'
        if( mlx_cuda_is_available() ) line = '    SKIP: no GPU device in this session; a CUDA build of MLX cannot allocate'
    end function no_device_skip

    ! whether a check that needs the GPU, or Metal's allocator, can run; when it cannot, the skip says why (the
    ! GPU-only skip on a CPU-only MLX, the no-device skip on Metal or CUDA without a GPU)
    logical function gpu_check_runs( what )
        character(len=*), intent(in) :: what
        gpu_check_runs = gpu_present()
        if( gpu_check_runs ) return
        if( cpu_only_mlx() )then
            call gpu_only_skip(what)
        else
            write(output_unit,'(A)') no_device_skip()
        endif
    end function gpu_check_runs

    ! whether a check of Metal's own behaviour (its allocator's maximum buffer and keys, the wired limit, a capture)
    ! can run: a GPU on Metal. A CUDA GPU skips it by name; without a GPU it skips (or fails) as gpu_check_runs does
    logical function metal_check_runs( what )
        character(len=*), intent(in) :: what
        metal_check_runs = gpu_check_runs(what)
        if( .not. metal_check_runs ) return
        metal_check_runs = mlx_metal_is_available()
        if( .not. metal_check_runs ) write(output_unit,'(A)') '    SKIP: Metal-only check on a CUDA build: '//trim(what)
    end function metal_check_runs

    ! built with MLXF_REQUIRE_GPU, a session that opens no GPU fails before any test runs, with what a GPU needs on
    ! this backend and how to build a suite that tests this machine's CPU
    subroutine require_gpu
        if( .not. GPU_REQUIRED ) return
        if( gpu_present() ) return
        write(output_unit,'(A)') 'FAIL: no GPU device opens in this session, and this test suite was built to '// &
            &'require one (MLXF_REQUIRE_GPU=ON): no test is run'
        if( cpu_only_mlx() )then
            write(output_unit,'(A)') '    This MLX has no GPU backend. Reconfigure without the requirement:'
            write(output_unit,'(A)') '        ./recompile.sh -DMLXF_REQUIRE_GPU=OFF'
            error stop 1
        endif
        if( mlx_cuda_is_available() )then
            write(output_unit,'(A)') '    MLX is a CUDA build: the NVIDIA driver must support the CUDA release MLX '// &
                &'was built with (nvidia-smi''s "CUDA Version"; the configure warns when it does not), and the '// &
                &'card must be visible to the process (CUDA_VISIBLE_DEVICES).'
        else if( mlx_metal_is_available() )then
            write(output_unit,'(A)') '    MLX is a Metal build: the process must reach the GPU (a sandbox can deny it).'
        endif
        write(output_unit,'(A)') '    To test on this machine''s CPU, build the suite against a CPU-only MLX, '// &
            &'from the checkout:'
        write(output_unit,'(A)') '        scripts/build_mlx_deps.sh --cpu-only'
        write(output_unit,'(A)') '        ./compile_clean.sh -DMLXC_ROOT="$PWD/.deps/install-cpu" '// &
            &'-DMLXF_REQUIRE_GPU=OFF'
        error stop 1
    end subroutine require_gpu

    ! the skip of a check that needs the GPU, on a CPU-only MLX
    subroutine gpu_only_skip( what )
        character(len=*), intent(in) :: what
        write(output_unit,'(A)') '    SKIP: GPU-only check on a CPU-only MLX build: '//trim(what)
    end subroutine gpu_only_skip

    ! whether a product on MLX's CPU device has the same bits whatever the shape of the tile it is computed in:
    ! measured so on Apple's CPU (Accelerate, MLXF_ACCELERATE_CPU from test/CMakeLists.txt); OpenBLAS on Linux
    ! blocks by shape, and a list tile and a dense tile of the same pairs differ in the last bits there
    logical function cpu_matmul_shape_exact()
#ifdef MLXF_ACCELERATE_CPU
        cpu_matmul_shape_exact = .true.
#else
        cpu_matmul_shape_exact = .false.
#endif
    end function cpu_matmul_shape_exact

    function device_name( dev ) result(name)
        integer, intent(in) :: dev
        character(len=:), allocatable :: name
        name = 'cpu'
        if( dev == MLX_DEVICES%gpu ) name = 'gpu'
    end function device_name

    ! one measured error against its frozen tolerance, printed in float32 epsilons for the calibration record
    subroutine judge_error( err, tol, label, dtype, seed )
        real(real64),     intent(in) :: err, tol
        character(len=*), intent(in) :: label, dtype
        integer,          intent(in) :: seed
        character(len=160) :: line
        write(line,'(A,I0,A,ES16.9,A,F8.3,A)') '    error '//trim(label)//' '//device_name(mlx_default_device())// &
            &' '//dtype//' seed=', seed, ': ', err, ' (', err/real(epsilon(1._real32), real64), ' eps32)'
        write(output_unit,'(A)') trim(line)
        call record_assertion(err <= tol, trim(label)//' '//dtype//' within its frozen tolerance on the '// &
            &device_name(mlx_default_device()))
    end subroutine judge_error

    ! the frozen tolerances of a function in a table (zero, failing every inexact check, when it has none)
    function find_tolerance( table, name ) result(t)
        type(elem_tolerance), intent(in) :: table(:)
        character(len=*),     intent(in) :: name
        type(elem_tolerance) :: t
        integer              :: k
        t = elem_tolerance(name, 0._real64, 0._real64)
        do k = 1, size(table)
            if( trim(table(k)%name) == trim(name) ) t = table(k)
        end do
    end function find_tolerance

    ! the digest after the bit patterns of bits, in order: each pattern enters by exclusive or and the state
    ! then takes one 64-bit shift-register step, so a changed bit or a changed order changes the digest
    pure subroutine digest_bits( h, bits )
        integer(int64), intent(inout) :: h
        integer(int32), intent(in)    :: bits(:)
        integer :: i
        do i = 1, size(bits)
            h = ieor(h, iand(int(bits(i), int64), 4294967295_int64))
            h = ieor(h, ishft(h, 13))
            h = ieor(h, ishft(h, -7))
            h = ieor(h, ishft(h, 17))
        end do
    end subroutine digest_bits

    ! a part process of a split: writes <go>.ready.<part>, then waits until the launcher creates the go file; who
    ! names the benchmark in the message when none appears within GO_WAIT_MAX
    subroutine wait_for_go_file( go, part, who )
        character(len=*), intent(in) :: go, who
        integer,          intent(in) :: part
        character(len=16) :: cpart
        integer(int64)    :: c0, c1, rate
        integer           :: u
        integer(c_int)    :: rc
        logical           :: l_go
        write(cpart, '(i0)') part
        open(newunit=u, file=go//'.ready.'//trim(cpart), action='write', status='replace')
        write(u,'(a)') 'ready'
        close(u)
        write(*,'(a)') '    ready; waiting for '//go
        flush(output_unit)
        call system_clock(c0, rate)
        do
            inquire(file=go, exist=l_go)
            if( l_go ) exit
            call system_clock(c1)
            if( real(c1 - c0, real64) / real(rate, real64) > GO_WAIT_MAX )then
                write(*,'(a)') who//': no go file '//go//' appeared'
                error stop 2
            endif
            rc = usleep(int(GO_POLL_US, c_int))
        end do
    end subroutine wait_for_go_file

    ! the seeds a calibrated family runs: the calibration seed, then the judged ones
    function family_seeds() result(seeds)
        integer, allocatable :: seeds(:)
        seeds = [ELEM_SEED_CALIBRATION, ELEM_SEEDS_JUDGED]
    end function family_seeds

    ! n values from a fixed seed, uniform in [-1, 1] and rounded once to float32, so that a float32 and a float64
    ! operand hold the same numbers
    function seeded_uniform( n, seed ) result(x)
        integer, intent(in) :: n, seed
        real(real64) :: x(n)
        call set_fixed_seed(seed)
        call seeded_random(x)
        x = real(real(2*x-1, real32), real64)
    end function seeded_uniform

    ! the array of Fortran shape shp that holds x in array element order: float64 when wide, else rounded to float32
    function flat_array( x, shp, wide ) result(a)
        real(real64), intent(in) :: x(:)
        integer,      intent(in) :: shp(:)
        logical,      intent(in) :: wide
        type(mlx_array) :: a, flat
        if( wide )then
            flat = mlx_from(x)
        else
            flat = mlx_from(real(x, real32))
        endif
        a = reshape(flat, shp)
    end function flat_array

    function seeded_array1( x, wide ) result(a)
        real(real64), intent(in) :: x(:)
        logical,      intent(in) :: wide
        type(mlx_array) :: a
        a = flat_array(reshape(x, [size(x)]), shape(x), wide)
    end function seeded_array1

    function seeded_array2( x, wide ) result(a)
        real(real64), intent(in) :: x(:,:)
        logical,      intent(in) :: wide
        type(mlx_array) :: a
        a = flat_array(reshape(x, [size(x)]), shape(x), wide)
    end function seeded_array2

    function seeded_array3( x, wide ) result(a)
        real(real64), intent(in) :: x(:,:,:)
        logical,      intent(in) :: wide
        type(mlx_array) :: a
        a = flat_array(reshape(x, [size(x)]), shape(x), wide)
    end function seeded_array3

    function seeded_array4( x, wide ) result(a)
        real(real64), intent(in) :: x(:,:,:,:)
        logical,      intent(in) :: wide
        type(mlx_array) :: a
        a = flat_array(reshape(x, [size(x)]), shape(x), wide)
    end function seeded_array4

    function seeded_array5( x, wide ) result(a)
        real(real64), intent(in) :: x(:,:,:,:,:)
        logical,      intent(in) :: wide
        type(mlx_array) :: a
        a = flat_array(reshape(x, [size(x)]), shape(x), wide)
    end function seeded_array5

    ! the largest error of a float32 or float64 result against ref, in array element order, relative to
    ! max(1, bound); huge when r has another shape than want, another dtype or cannot be read, or when ref or
    ! bound is not finite, and then one line says why; +infinity when the result holds a NaN or an infinity
    function flat_error( r, want, ref, bound ) result(err)
        type(mlx_array), intent(in) :: r
        integer,         intent(in) :: want(:)
        real(real64),    intent(in) :: ref(:), bound(:)
        real(real64) :: err
        character(len=:), allocatable :: cause
        err = checked_error(r, want, ref, bound, cause)
        if( len(cause) > 0 ) write(output_unit,'(A)') '    comparison refused: '//cause
    end function flat_error

    ! flat_error's measure and the cause of a refusal (empty when the values were compared); a comparison whose
    ! error exceeds the record's since the last assertion becomes the record
    function checked_error( r, want, ref, bound, cause ) result(err)
        type(mlx_array),               intent(in)  :: r
        integer,                       intent(in)  :: want(:)
        real(real64),                  intent(in)  :: ref(:), bound(:)
        character(len=:), allocatable, intent(out) :: cause
        real(real64) :: err
        real(real32), allocatable :: got32(:)
        real(real64), allocatable :: got(:), e(:)
        integer,      allocatable :: sh(:)
        integer :: st, k
        err   = huge(1._real64)
        cause = ''
        sh = r%shape()
        if( size(sh) /= size(want) )then
            cause = 'the result has rank '//int_text(size(sh))//' and shape '//subscript_text(sh)//&
                &', the reference rank '//int_text(size(want))//' and shape '//subscript_text(want)
            return
        endif
        if( any(sh /= want) )then
            cause = 'the result has shape '//subscript_text(sh)//' and the reference shape '//subscript_text(want)
            return
        endif
        allocate(got(size(ref)))
        if( r%kind() == MLX_DTYPES%float64 )then
            call mlx_to(got, r, status=st)
        else if( r%kind() == MLX_DTYPES%float32 )then
            allocate(got32(size(ref)))
            call mlx_to(got32, r, status=st)
            got = real(got32, real64)
        else
            cause = 'the result is '//dtype_text(r%kind())//'; only float32 and float64 are compared'
            return
        endif
        if( st /= 0 )then
            cause = 'reading the result returned status '//int_text(st)//': '//mlx_last_error()
            return
        endif
        if( .not. all(ieee_is_finite(ref)) )then
            k = findloc(ieee_is_finite(ref), .false., 1)
            cause = 'the reference is '//real_text(ref(k))//' at '//subscript_text(subscripts(k, want))
            return
        endif
        if( .not. all(ieee_is_finite(bound)) )then
            k = findloc(ieee_is_finite(bound), .false., 1)
            cause = 'the bound is '//real_text(bound(k))//' at '//subscript_text(subscripts(k, want))
            return
        endif
        err = 0._real64
        if( size(ref) == 0 ) return
        e   = abs(got-ref)/max(1._real64, bound)
        err = nan_maxval(e)
        if( worst%held )then
            if( .not. (err > worst%err) ) return
        endif
        k = findloc(ieee_is_nan(e), .true., 1)
        if( k == 0 ) k = maxloc(e, 1)
        call keep_worst(err, k, want, [got, ref, bound])
    end function checked_error

    ! the record of a comparison whose largest error is err, at element k in array element order of shape shp;
    ! values holds the result, the reference and the bound one after the other
    subroutine keep_worst( err, k, shp, values )
        real(real64), intent(in) :: err
        integer,      intent(in) :: k, shp(:)
        real(real64), intent(in) :: values(:)
        integer :: first, n, m
        m = size(values) / 3
        worst%held = .true.
        worst%err  = err
        worst%shp  = shp
        worst%at   = subscripts(k, shp)
        worst%lo   = 1
        worst%hi   = 1
        first      = k
        if( size(shp) > 0 )then
            worst%lo = max(1, worst%at(1) - WINDOW)
            worst%hi = min(shp(1), worst%at(1) + WINDOW)
            first    = k - (worst%at(1) - worst%lo)
        endif
        n = worst%hi - worst%lo + 1
        worst%got(:n)   = values(first:first+n-1)
        worst%ref(:n)   = values(m+first:m+first+n-1)
        worst%bound(:n) = values(2*m+first:2*m+first+n-1)
    end subroutine keep_worst

    ! the record of the worst element since the last assertion, its lines separated by newlines; empty when none
    function comparison_report() result(text)
        character(len=:), allocatable :: text
        integer,          allocatable :: at(:)
        integer          :: i, j
        character(len=1) :: mark
        text = ''
        if( .not. worst%held ) return
        text = '    worst element '//subscript_text(worst%at)//' of a result of shape '//subscript_text(worst%shp)//&
            &': error '//real_text(worst%err)//' relative to max(1, bound); along dimension 1:'
        at = worst%at
        do i = worst%lo, worst%hi
            j    = i - worst%lo + 1
            mark = '>'
            if( size(at) > 0 )then
                at(1) = i
                if( i /= worst%at(1) ) mark = ' '
            endif
            text = text//new_line('a')//'    '//mark//' '//subscript_text(at)//' value '//real_text(worst%got(j))//&
                &', reference '//real_text(worst%ref(j))//', bound '//real_text(worst%bound(j))
        end do
    end function comparison_report

    ! the Fortran subscripts of element k, in array element order, of an array of shape shp
    pure function subscripts( k, shp ) result(at)
        integer, intent(in) :: k, shp(:)
        integer :: at(size(shp))
        integer :: d, rest
        rest = k - 1
        do d = 1, size(shp)
            at(d) = mod(rest, max(1, shp(d))) + 1
            rest  = rest / max(1, shp(d))
        end do
    end function subscripts

    ! (i, j, ...) of a list of integers, () of none
    function subscript_text( v ) result(text)
        integer, intent(in) :: v(:)
        character(len=:), allocatable :: text
        integer :: i
        text = '('
        do i = 1, size(v)
            if( i > 1 ) text = text//', '
            text = text//int_text(v(i))
        end do
        text = text//')'
    end function subscript_text

    function int_text( i ) result(text)
        integer, intent(in) :: i
        character(len=:), allocatable :: text
        character(len=16) :: buf
        write(buf,'(I0)') i
        text = trim(buf)
    end function int_text

    function real_text( x ) result(text)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: text
        character(len=32) :: buf
        write(buf,'(ES16.9)') x
        text = trim(adjustl(buf))
    end function real_text

    ! the name of a code of MLX_DTYPES
    function dtype_text( code ) result(text)
        integer, intent(in) :: code
        character(len=:), allocatable :: text
        character(len=9), parameter   :: NAMES(14) = [character(len=9) :: 'bool', 'int32', 'int64', 'float32', &
            &'float64', 'complex64', 'int8', 'int16', 'uint8', 'uint16', 'uint32', 'uint64', 'float16', 'bfloat16']
        integer :: codes(14), k
        codes = [MLX_DTYPES%bool, MLX_DTYPES%int32, MLX_DTYPES%int64, MLX_DTYPES%float32, MLX_DTYPES%float64, &
            &MLX_DTYPES%complex64, MLX_DTYPES%int8, MLX_DTYPES%int16, MLX_DTYPES%uint8, MLX_DTYPES%uint16, &
            &MLX_DTYPES%uint32, MLX_DTYPES%uint64, MLX_DTYPES%float16, MLX_DTYPES%bfloat16]
        k = findloc(codes, code, 1)
        text = 'dtype '//int_text(code)
        if( k > 0 ) text = trim(NAMES(k))
    end function dtype_text

    function shaped_error0( r, ref, bound ) result(err)
        type(mlx_array), intent(in) :: r
        real(real64),    intent(in) :: ref, bound
        real(real64) :: err
        integer      :: none(0)
        err = flat_error(r, none, [ref], [bound])
    end function shaped_error0

    function shaped_error1( r, ref, bound ) result(err)
        type(mlx_array), intent(in) :: r
        real(real64),    intent(in) :: ref(:), bound(:)
        real(real64) :: err
        err = flat_error(r, shape(ref), reshape(ref, [size(ref)]), reshape(bound, [size(bound)]))
    end function shaped_error1

    function shaped_error2( r, ref, bound ) result(err)
        type(mlx_array), intent(in) :: r
        real(real64),    intent(in) :: ref(:,:), bound(:,:)
        real(real64) :: err
        err = flat_error(r, shape(ref), reshape(ref, [size(ref)]), reshape(bound, [size(bound)]))
    end function shaped_error2

    function shaped_error3( r, ref, bound ) result(err)
        type(mlx_array), intent(in) :: r
        real(real64),    intent(in) :: ref(:,:,:), bound(:,:,:)
        real(real64) :: err
        err = flat_error(r, shape(ref), reshape(ref, [size(ref)]), reshape(bound, [size(bound)]))
    end function shaped_error3

    function shaped_error4( r, ref, bound ) result(err)
        type(mlx_array), intent(in) :: r
        real(real64),    intent(in) :: ref(:,:,:,:), bound(:,:,:,:)
        real(real64) :: err
        err = flat_error(r, shape(ref), reshape(ref, [size(ref)]), reshape(bound, [size(bound)]))
    end function shaped_error4

    function shaped_error5( r, ref, bound ) result(err)
        type(mlx_array), intent(in) :: r
        real(real64),    intent(in) :: ref(:,:,:,:,:), bound(:,:,:,:,:)
        real(real64) :: err
        err = flat_error(r, shape(ref), reshape(ref, [size(ref)]), reshape(bound, [size(bound)]))
    end function shaped_error5

    subroutine begin_test_suite( name )
        character(len=*), intent(in) :: name
        type(test_suite_result) :: suite
        if( active_suite > 0 ) call end_test_suite
        suite%name = trim(name)
        if( allocated(suites) )then
            suites = [suites, suite]
        else
            allocate(suites(1))
            suites(1) = suite
        endif
        active_suite = size(suites)
        call system_clock(suites(active_suite)%t_start)
        write(output_unit,'(A)') '---- TEST SUITE: '//trim(suite%name)//' ----'
    end subroutine begin_test_suite

    subroutine end_test_suite
        character(len=MSGLEN) :: name
        character(len=32)     :: tstr
        integer               :: checks, nfailed
        integer(int64)        :: t_end, rate
        if( active_suite == 0 ) return
        call system_clock(t_end, rate)
        if( rate > 0_int64 ) suites(active_suite)%seconds = real(t_end - suites(active_suite)%t_start) / real(rate)
        write(tstr,'(F0.2,A)') suites(active_suite)%seconds, ' s'
        name    = suites(active_suite)%name
        checks  = suites(active_suite)%checks
        nfailed = suites(active_suite)%failures
        if( nfailed == 0 )then
            write(output_unit,'(A,I0,A)') 'PASS: '//trim(name)//' (', checks, ' checks, '//trim(tstr)//')'
        else
            write(output_unit,'(A,I0,A,I0,A)') 'FAIL: '//trim(name)//' (', nfailed, ' of ', checks, &
                &' checks failed, '//trim(tstr)//')'
        endif
        suites(active_suite)%completed = .true.
        active_suite = 0
    end subroutine end_test_suite

    subroutine assert_true( cond, msg )
        logical,          intent(in) :: cond
        character(len=*), intent(in) :: msg
        call record_assertion(cond, msg)
    end subroutine assert_true

    subroutine assert_false( cond, msg )
        logical,          intent(in) :: cond
        character(len=*), intent(in) :: msg
        call record_assertion(.not. cond, msg)
    end subroutine assert_false

    subroutine assert_int( expected, actual, msg )
        integer,          intent(in) :: expected, actual
        character(len=*), intent(in) :: msg
        character(len=MSGLEN) :: detail
        if( expected == actual )then
            call record_assertion(.true., msg)
        else
            write(detail,'(A,I0,A,I0)') trim(msg)//' expected=', expected, ' actual=', actual
            call record_assertion(.false., detail)
        endif
    end subroutine assert_int

    ! |expected - actual| <= tol in single precision
    subroutine assert_real( expected, actual, tol, msg )
        real(real32),     intent(in) :: expected, actual, tol
        character(len=*), intent(in) :: msg
        character(len=MSGLEN) :: detail
        if( abs(expected - actual) <= tol )then
            call record_assertion(.true., msg)
        else
            write(detail,'(A,G0,A,G0,A,G0)') trim(msg)//' expected=', expected, ' actual=', actual, ' tolerance=', tol
            call record_assertion(.false., detail)
        endif
    end subroutine assert_real

    ! |expected - actual| <= tol in double precision
    subroutine assert_double( expected, actual, tol, msg )
        real(real64),     intent(in) :: expected, actual, tol
        character(len=*), intent(in) :: msg
        character(len=MSGLEN) :: detail
        if( abs(expected - actual) <= tol )then
            call record_assertion(.true., msg)
        else
            write(detail,'(A,ES24.16,A,ES24.16,A,ES14.6)') trim(msg)//' expected=', expected, &
                &' actual=', actual, ' tolerance=', tol
            call record_assertion(.false., detail)
        endif
    end subroutine assert_double

    subroutine assert_char( expected, actual, msg )
        character(len=*), intent(in) :: expected, actual, msg
        character(len=MSGLEN) :: detail
        if( trim(expected) == trim(actual) )then
            call record_assertion(.true., msg)
        else
            detail = trim(msg)//' expected="'//trim(expected)//'" actual="'//trim(actual)//'"'
            call record_assertion(.false., detail)
        endif
    end subroutine assert_char

    ! On a CUDA session an assertion that CUDA_EXPECTED lists is expected to fail: its failure is printed and
    ! summarised apart and is not counted as failed, and its passing is a failure, which deleting its line ends.
    subroutine record_assertion( passed, message )
        logical,          intent(in) :: passed
        character(len=*), intent(in) :: message
        type(test_failure) :: failure
        tests_run     = tests_run + 1
        failure%suite = 'unscoped'
        if( active_suite > 0 )then
            suites(active_suite)%checks = suites(active_suite)%checks + 1
            failure%suite               = suites(active_suite)%name
        endif
        failure%question = expected_question(CUDA_EXPECTED, failure%suite, message)
        if( failure%question > 0 )then
            if( .not. mlx_cuda_is_available() ) failure%question = 0
        endif
        if( passed .and. failure%question == 0 )then
            worst%held = .false.
            return
        endif
        failure%message = trim(message)
        if( passed )then
            write(failure%message,'(A,I0,A)') trim(message)//': passes on CUDA, delete its line of CUDA_EXPECTED '// &
                &'(MLX exception ', failure%question, ')'
            failure%question = 0
        endif
        if( failure%question == 0 )then
            tests_failed = tests_failed + 1
            if( active_suite > 0 ) suites(active_suite)%failures = suites(active_suite)%failures + 1
            write(output_unit,'(A)') 'FAIL: '//trim(failure%message)
            if( worst%held ) write(output_unit,'(A)') comparison_report()
        else
            write(output_unit,'(A,I0,A)') 'EXPECTED ON CUDA: '//trim(failure%message)//' (MLX exception ', &
                &failure%question, ')'
        endif
        if( allocated(failures) )then
            failures = [failures, failure]
        else
            allocate(failures(1))
            failures(1) = failure
        endif
        worst%held = .false.
    end subroutine record_assertion

    ! the question that owns the failure a ledger expects of this suite's assertion, 0 when it lists none. A
    ! message is the tester's text, alone or followed by the values a failed assertion appends (' expected=...')
    pure function expected_question( ledger, suite, message ) result( question )
        type(expected_failure), intent(in) :: ledger(:)
        character(len=*),       intent(in) :: suite, message
        integer :: question, i, n
        question = 0
        do i = 1, size(ledger)
            if( ledger(i)%suite /= suite ) cycle
            n = len_trim(ledger(i)%message)
            if( len_trim(message) < n ) cycle
            if( message(:n) /= ledger(i)%message(:n) ) cycle
            if( len_trim(message) > n )then
                if( index(message(n+1:), ' expected=') /= 1 ) cycle
            endif
            question = ledger(i)%question
            return
        enddo
    end function expected_question

    ! closes an open suite, prints the summary and says whether any assertion failed
    subroutine report_summary( failed )
        logical, intent(out) :: failed
        integer :: i, nsuites, npassed, nfailed, nexpected
        if( active_suite > 0 ) call end_test_suite
        nsuites = 0
        npassed = 0
        nfailed = 0
        if( allocated(suites) )then
            nsuites = size(suites)
            npassed = count(suites%completed .and. suites%failures == 0)
            nfailed = count(suites%completed .and. suites%failures > 0)
        endif
        write(output_unit,'(A)') ''
        write(output_unit,'(A)') '========== MLXF TEST SUMMARY =========='
        if( tests_failed == 0 )then
            write(output_unit,'(A)') 'RESULT: PASS'
        else
            write(output_unit,'(A)') 'RESULT: FAIL'
        endif
        write(output_unit,'(A,I0,A,I0,A,I0,A)') 'Test groups: ', nsuites, ' run; ', npassed, ' passed; ', &
            &nfailed, ' failed.'
        nexpected = 0
        if( allocated(failures) ) nexpected = count(failures%question > 0)
        write(output_unit,'(A,I0,A,I0,A,I0,A)') 'Assertions: ', tests_run, ' evaluated; ', &
            &tests_run - tests_failed - nexpected, ' passed; ', tests_failed, ' failed.'
        if( tests_failed > 0 )then
            write(output_unit,'(A)') 'Failures:'
            do i = 1, size(failures)
                if( failures(i)%question > 0 ) cycle
                write(output_unit,'(A)') '  ['//trim(failures(i)%suite)//'] '//trim(failures(i)%message)
            enddo
        endif
        if( nexpected > 0 )then
            write(output_unit,'(A,I0,A)') 'Expected on CUDA: ', nexpected, ' failed as listed (defects of MLX, '// &
                &'not counted as failed).'
            do i = 1, size(failures)
                if( failures(i)%question == 0 ) cycle
                write(output_unit,'(A,I0,A)') '  ['//trim(failures(i)%suite)//'] '//trim(failures(i)%message)// &
                    &' (MLX exception ', failures(i)%question, ')'
            enddo
        endif
        write(output_unit,'(A)') '======================================='
        failed = tests_failed > 0
    end subroutine report_summary

end module mlxf_test_utils
