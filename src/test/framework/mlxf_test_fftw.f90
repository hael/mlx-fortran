!@descr: the host transform of test code: FFTW in single precision (batched transforms of rows, inverse real and forward, 3D real transforms) behind plans, and its stub without FFTW
! Every bind(c) interface to FFTW is in this module. Plans are made with FFTW_ESTIMATE (the same algorithm in every
! process) outside any parallel region, a cube's by measurement where its caller asks; a team shares one one-thread
! plan, made on the first thread's buffers, and each thread executes it on its own buffers, which FFTW allocated
! (fftw_alloc_cbuf, fftw_alloc_rbuf). A plan runs only on arrays aligned as those it was made on. A large cube gets
! FFTW's own threads, as SIMPLE's images do; a smaller one a one-thread plan. Built without MLXF_HAVE_FFTW, every
! plan and buffer is refused with FFTW_MISSING.
module mlxf_test_fftw
use, intrinsic :: iso_c_binding,   only: c_ptr, c_int, c_size_t, c_float, c_float_complex, c_null_ptr, c_associated, &
                                         c_loc, c_f_pointer
use, intrinsic :: iso_fortran_env, only: real32
!$ use omp_lib,     only: omp_in_parallel
use mlxf_test_defs, only: FFTW_MISSING, fftw_rows_spec
implicit none
private

public :: fftw_plan, fftw_available, fftw_threads_library, fftw_version_text, fftw_status_text, fftw_alloc_cbuf, &
          fftw_alloc_rbuf, fftw_free_cbuf, fftw_free_rbuf, fftw_forget_wisdom

#ifdef MLXF_HAVE_FFTW
! the planner's flags: the estimate (no measurement, so the same plan in every process), the measurement (the
! fastest of the timed candidates, on the planner's own arrays) and the input kept
integer(c_int), parameter :: FFTW_ESTIMATE       = 64
integer(c_int), parameter :: FFTW_MEASURE        = 0
integer(c_int), parameter :: FFTW_PRESERVE_INPUT = 16
! the sign of the forward transform's exponent
integer(c_int), parameter :: FFTW_FORWARD        = -1
! a cube is planned on FFTW's threads when a dimension reaches FFTW_THREADS_DIM or the third FFTW_THREADS_DIM3
! (SIMPLE's gate for its images); a smaller one on one thread
integer,        parameter :: FFTW_THREADS_DIM    = 200
integer,        parameter :: FFTW_THREADS_DIM3   = 100

interface
    type(c_ptr) function fftwf_plan_many_dft_c2r( rank, n, howmany, in, inembed, istride, idist, out, onembed, &
        &ostride, odist, flags ) bind(c, name='fftwf_plan_many_dft_c2r')
        import :: c_ptr, c_int
        integer(c_int), value      :: rank, howmany, istride, idist, ostride, odist, flags
        integer(c_int), intent(in) :: n(*)
        type(c_ptr),    value      :: in, inembed, out, onembed
    end function fftwf_plan_many_dft_c2r

    type(c_ptr) function fftwf_plan_many_dft( rank, n, howmany, in, inembed, istride, idist, out, onembed, ostride, &
        &odist, sign, flags ) bind(c, name='fftwf_plan_many_dft')
        import :: c_ptr, c_int
        integer(c_int), value      :: rank, howmany, istride, idist, ostride, odist, sign, flags
        integer(c_int), intent(in) :: n(*)
        type(c_ptr),    value      :: in, inembed, out, onembed
    end function fftwf_plan_many_dft

    type(c_ptr) function fftwf_plan_many_dft_r2c( rank, n, howmany, in, inembed, istride, idist, out, onembed, &
        &ostride, odist, flags ) bind(c, name='fftwf_plan_many_dft_r2c')
        import :: c_ptr, c_int
        integer(c_int), value      :: rank, howmany, istride, idist, ostride, odist, flags
        integer(c_int), intent(in) :: n(*)
        type(c_ptr),    value      :: in, inembed, out, onembed
    end function fftwf_plan_many_dft_r2c

    subroutine fftwf_execute_dft( p, in, out ) bind(c, name='fftwf_execute_dft')
        import :: c_ptr
        type(c_ptr), value :: p, in, out
    end subroutine fftwf_execute_dft

    type(c_ptr) function fftwf_plan_dft_r2c_3d( n0, n1, n2, in, out, flags ) bind(c, name='fftwf_plan_dft_r2c_3d')
        import :: c_ptr, c_int
        integer(c_int), value :: n0, n1, n2, flags
        type(c_ptr),    value :: in, out
    end function fftwf_plan_dft_r2c_3d

    type(c_ptr) function fftwf_plan_dft_c2r_3d( n0, n1, n2, in, out, flags ) bind(c, name='fftwf_plan_dft_c2r_3d')
        import :: c_ptr, c_int
        integer(c_int), value :: n0, n1, n2, flags
        type(c_ptr),    value :: in, out
    end function fftwf_plan_dft_c2r_3d

    subroutine fftwf_execute_dft_c2r( p, in, out ) bind(c, name='fftwf_execute_dft_c2r')
        import :: c_ptr
        type(c_ptr), value :: p, in, out
    end subroutine fftwf_execute_dft_c2r

    subroutine fftwf_execute_dft_r2c( p, in, out ) bind(c, name='fftwf_execute_dft_r2c')
        import :: c_ptr
        type(c_ptr), value :: p, in, out
    end subroutine fftwf_execute_dft_r2c

    pure integer(c_int) function fftwf_alignment_of( p ) bind(c, name='fftwf_alignment_of')
        import :: c_ptr, c_int
        type(c_ptr), value :: p
    end function fftwf_alignment_of

    subroutine fftwf_destroy_plan( p ) bind(c, name='fftwf_destroy_plan')
        import :: c_ptr
        type(c_ptr), value :: p
    end subroutine fftwf_destroy_plan

    type(c_ptr) function fftwf_alloc_complex( n ) bind(c, name='fftwf_alloc_complex')
        import :: c_ptr, c_size_t
        integer(c_size_t), value :: n
    end function fftwf_alloc_complex

    type(c_ptr) function fftwf_alloc_real( n ) bind(c, name='fftwf_alloc_real')
        import :: c_ptr, c_size_t
        integer(c_size_t), value :: n
    end function fftwf_alloc_real

    subroutine fftwf_free( p ) bind(c, name='fftwf_free')
        import :: c_ptr
        type(c_ptr), value :: p
    end subroutine fftwf_free

    subroutine fftwf_forget_wisdom() bind(c, name='fftwf_forget_wisdom')
    end subroutine fftwf_forget_wisdom
#if defined(MLXF_FFTW_THREADS)

    integer(c_int) function fftwf_init_threads() bind(c, name='fftwf_init_threads')
        import :: c_int
    end function fftwf_init_threads

    subroutine fftwf_plan_with_nthreads( nthreads ) bind(c, name='fftwf_plan_with_nthreads')
        import :: c_int
        integer(c_int), value :: nthreads
    end subroutine fftwf_plan_with_nthreads
#endif
end interface

#endif

! the kinds of plan
integer, parameter :: KIND_NONE    = 0
integer, parameter :: KIND_ROWS    = 1
integer, parameter :: KIND_R2C3    = 2
integer, parameter :: KIND_C2R3    = 3
integer, parameter :: KIND_FWD_C2C = 4
integer, parameter :: KIND_FWD_R2C = 5
integer, parameter :: KIND_C2R2    = 6
! an execution's status
integer, parameter :: STATUS_OK    = 0
integer, parameter :: STATUS_KIND  = 1
integer, parameter :: STATUS_SIZE  = 2
integer, parameter :: STATUS_ALIGN = 3

! a plan of FFTW: made by new_rows (inverse real transforms of rows), new_fwd_c2c or new_fwd_r2c (forward transforms of
! contiguous rows, complex in place or real), new_c2r_2d (inverse real transforms of a batch of planes), new_r2c_3d or
! new_c2r_3d, run by rows, fwd_c2c, fwd_r2c, c2r_2d, r2c_3d or c2r_3d, released by kill; never copied (a copy would
! release the plan twice)
type :: fftw_plan
    private
    type(c_ptr)          :: p     = c_null_ptr
    integer              :: kind  = KIND_NONE
    type(fftw_rows_spec) :: spec
    integer              :: n(3)  = 0
    integer              :: align(2) = 0
    logical              :: l_measure = .false.

contains

    procedure :: new_rows
    procedure :: new_fwd_c2c
    procedure :: new_fwd_r2c
    procedure :: new_c2r_2d
    procedure :: new_r2c_3d
    procedure :: new_c2r_3d
    procedure :: rows
    procedure :: fwd_c2c
    procedure :: fwd_r2c
    procedure :: c2r_2d
    procedure :: r2c_3d
    procedure :: c2r_3d
    procedure :: exists
    procedure :: kill
    final     :: final_plan
end type fftw_plan

contains

    ! whether this build has FFTW
    pure logical function fftw_available()
#ifdef MLXF_HAVE_FFTW
        fftw_available = .true.
#else
        fftw_available = .false.
#endif
    end function fftw_available

    ! the threaded library linked beside FFTW: omp, threads, none (serial 3D transforms) or missing (no FFTW)
    pure function fftw_threads_library() result(s)
        character(len=:), allocatable :: s
#if !defined(MLXF_HAVE_FFTW)
        s = 'missing'
#elif MLXF_FFTW_THREADS == 1
        s = 'omp'
#elif MLXF_FFTW_THREADS == 2
        s = 'threads'
#else
        s = 'none'
#endif
    end function fftw_threads_library

    ! FFTW's version as the build found it (pkg-config's, else unknown), or missing
    pure function fftw_version_text() result(s)
        character(len=:), allocatable :: s
#ifdef MLXF_HAVE_FFTW
        s = MLXF_FFTW_VERSION
#else
        s = 'missing'
#endif
    end function fftw_version_text

    ! drops the process's wisdom (outside a parallel region): a plan made after it by the estimate is the one every
    ! process makes, also after a measured planning of the same transform; the plans made are kept
    subroutine fftw_forget_wisdom()
#ifdef MLXF_HAVE_FFTW
        call fftwf_forget_wisdom()
#endif
    end subroutine fftw_forget_wisdom

    ! the refusal of a planner call: empty when the planner may run (FFTW built in, outside a parallel region)
    function planner_refusal() result(msg)
        character(len=:), allocatable :: msg
        msg = ''
        if( .not. fftw_available() ) msg = FFTW_MISSING
        !$ if( omp_in_parallel() ) msg = 'an FFTW plan is made outside a parallel region'
    end function planner_refusal

    ! a plan of spec%howmany inverse real transforms of length spec%n (unscaled: FFTW's c2r), made on the buffers cin
    ! and rout (a team's first thread's, FFTW's allocation) or, without them, on buffers of its own; executable from
    ! any thread on arrays of the layout aligned as those; msg is empty on success
    subroutine new_rows( self, spec, msg, cin, rout )
        class(fftw_plan),                                  intent(inout) :: self
        type(fftw_rows_spec),                              intent(in)    :: spec
        character(len=:), allocatable,                     intent(out)   :: msg
        complex(real32), optional, contiguous, target,     intent(inout) :: cin(:,:)
        real(real32),    optional, contiguous, target,     intent(inout) :: rout(:,:)
#ifdef MLXF_HAVE_FFTW
        complex(real32), pointer, contiguous :: c(:,:)
        real(real32),    pointer, contiguous :: r(:,:)
        integer(c_int)                       :: n(1)
        integer                              :: st(2), ni, no
#endif
        call self%kill()
        msg = planner_refusal()
        if( len(msg) > 0 ) return
        if( spec%n < 2 .or. spec%howmany < 1 .or. spec%istride < 1 .or. spec%ostride < 1 .or. spec%idist < 0 .or. &
            &spec%odist < 0 )then
            msg = 'fftw_plan%new_rows: a length of at least 2, one row or more, positive strides'
            return
        endif
        if( present(cin) .neqv. present(rout) )then
            msg = 'fftw_plan%new_rows: both buffers or neither'
            return
        endif
        self%spec = spec
        if( self%spec%idist == 0 ) self%spec%idist = spec%n / 2 + 1
        if( self%spec%odist == 0 ) self%spec%odist = spec%n
#ifdef MLXF_HAVE_FFTW
        ni = rows_extent(self%spec%howmany, self%spec%idist, spec%n / 2 + 1, spec%istride)
        no = rows_extent(self%spec%howmany, self%spec%odist, spec%n, spec%ostride)
        if( present(cin) )then
            if( size(cin) < ni .or. size(rout) < no )then
                msg = 'fftw_plan%new_rows: buffers smaller than the layout'
                return
            endif
            c => cin
            r => rout
        else
            call fftw_alloc_cbuf(c, ni, 1, st(1))
            call fftw_alloc_rbuf(r, no, 1, st(2))
            if( any(st /= 0) )then
                msg = 'fftw_plan%new_rows: FFTW allocated no buffer'
                call fftw_free_cbuf(c)
                call fftw_free_rbuf(r)
                return
            endif
        endif
        n(1) = int(spec%n, c_int)
#if defined(MLXF_FFTW_THREADS)
        if( fftwf_init_threads() == 0 )then
            msg = 'fftw_plan%new_rows: fftwf_init_threads failed'
            return
        endif
        call fftwf_plan_with_nthreads(1_c_int)
#endif
        self%p = fftwf_plan_many_dft_c2r(1_c_int, n, int(spec%howmany, c_int), c_loc(c), c_null_ptr, &
            &int(spec%istride, c_int), int(self%spec%idist, c_int), c_loc(r), c_null_ptr, int(spec%ostride, c_int), &
            &int(self%spec%odist, c_int), ior(FFTW_ESTIMATE, FFTW_PRESERVE_INPUT))
        self%align = [int(fftwf_alignment_of(c_loc(c))), int(fftwf_alignment_of(c_loc(r)))]
        if( .not. present(cin) )then
            call fftw_free_cbuf(c)
            call fftw_free_rbuf(r)
        endif
#endif
        if( .not. c_associated(self%p) )then
            msg = 'fftw_plan%new_rows: FFTW made no plan'
            return
        endif
        self%kind = KIND_ROWS
    end subroutine new_rows

    ! a plan of howmany forward complex transforms of length n (nh holds both), in place, of the contiguous columns of
    ! an (n, howmany) array (unscaled, the exponent negative), made on the buffer c (a team's first thread's, FFTW's allocation) or,
    ! without it, on a buffer of its own; executable from any thread on an array aligned as that; msg is empty on
    ! success
    subroutine new_fwd_c2c( self, nh, msg, c )
        class(fftw_plan),                              intent(inout) :: self
        integer,                                       intent(in)    :: nh(2)
        character(len=:), allocatable,                 intent(out)   :: msg
        complex(real32), optional, contiguous, target, intent(inout) :: c(:,:)
        integer :: n, howmany
#ifdef MLXF_HAVE_FFTW
        complex(real32), pointer, contiguous :: cb(:,:)
        integer(c_int)                       :: nn(1)
        integer                              :: st
#endif
        call self%kill()
        n       = nh(1)
        howmany = nh(2)
        msg     = planner_refusal()
        if( len(msg) > 0 ) return
        if( n < 2 .or. howmany < 1 )then
            msg = 'fftw_plan%new_fwd_c2c: a length of at least 2 and one row or more'
            return
        endif
        self%spec = fftw_rows_spec(n=n, howmany=howmany, idist=n, odist=n)
#ifdef MLXF_HAVE_FFTW
        if( present(c) )then
            if( size(c) < n * howmany )then
                msg = 'fftw_plan%new_fwd_c2c: a buffer smaller than the layout'
                return
            endif
            cb => c
        else
            call fftw_alloc_cbuf(cb, n, howmany, st)
            if( st /= 0 )then
                msg = 'fftw_plan%new_fwd_c2c: FFTW allocated no buffer'
                return
            endif
        endif
        nn(1) = int(n, c_int)
#if defined(MLXF_FFTW_THREADS)
        if( fftwf_init_threads() == 0 )then
            msg = 'fftw_plan%new_fwd_c2c: fftwf_init_threads failed'
            return
        endif
        call fftwf_plan_with_nthreads(1_c_int)
#endif
        self%p = fftwf_plan_many_dft(1_c_int, nn, int(howmany, c_int), c_loc(cb), c_null_ptr, 1_c_int, int(n, c_int), &
            &c_loc(cb), c_null_ptr, 1_c_int, int(n, c_int), FFTW_FORWARD, FFTW_ESTIMATE)
        self%align = int(fftwf_alignment_of(c_loc(cb)))
        if( .not. present(c) ) call fftw_free_cbuf(cb)
#endif
        if( .not. c_associated(self%p) )then
            msg = 'fftw_plan%new_fwd_c2c: FFTW made no plan'
            return
        endif
        self%kind = KIND_FWD_C2C
    end subroutine new_fwd_c2c

    ! a plan of howmany forward real transforms of length n (even): the contiguous columns of an (n, howmany) real
    ! array into the bins 0 .. n/2 of an (n/2+1, howmany) complex one, unscaled, the input kept; made on the buffers
    ! rin and cout or, without them, on buffers of its own; as new_fwd_c2c
    subroutine new_fwd_r2c( self, nh, msg, rin, cout )
        class(fftw_plan),                              intent(inout) :: self
        integer,                                       intent(in)    :: nh(2)
        character(len=:), allocatable,                 intent(out)   :: msg
        real(real32),    optional, contiguous, target, intent(inout) :: rin(:,:)
        complex(real32), optional, contiguous, target, intent(inout) :: cout(:,:)
        integer :: n, howmany
#ifdef MLXF_HAVE_FFTW
        complex(real32), pointer, contiguous :: c(:,:)
        real(real32),    pointer, contiguous :: r(:,:)
        integer(c_int)                       :: nn(1)
        integer                              :: st(2)
#endif
        call self%kill()
        n       = nh(1)
        howmany = nh(2)
        msg     = planner_refusal()
        if( len(msg) > 0 ) return
        if( n < 2 .or. mod(n, 2) /= 0 .or. howmany < 1 )then
            msg = 'fftw_plan%new_fwd_r2c: an even length of at least 2 and one row or more'
            return
        endif
        if( present(rin) .neqv. present(cout) )then
            msg = 'fftw_plan%new_fwd_r2c: both buffers or neither'
            return
        endif
        self%spec = fftw_rows_spec(n=n, howmany=howmany, idist=n, odist=n / 2 + 1)
#ifdef MLXF_HAVE_FFTW
        if( present(rin) )then
            if( size(rin) < n * howmany .or. size(cout) < (n / 2 + 1) * howmany )then
                msg = 'fftw_plan%new_fwd_r2c: buffers smaller than the layout'
                return
            endif
            r => rin
            c => cout
        else
            call fftw_alloc_rbuf(r, n, howmany, st(1))
            call fftw_alloc_cbuf(c, n / 2 + 1, howmany, st(2))
            if( any(st /= 0) )then
                msg = 'fftw_plan%new_fwd_r2c: FFTW allocated no buffer'
                call fftw_free_rbuf(r)
                call fftw_free_cbuf(c)
                return
            endif
        endif
        nn(1) = int(n, c_int)
#if defined(MLXF_FFTW_THREADS)
        if( fftwf_init_threads() == 0 )then
            msg = 'fftw_plan%new_fwd_r2c: fftwf_init_threads failed'
            return
        endif
        call fftwf_plan_with_nthreads(1_c_int)
#endif
        self%p = fftwf_plan_many_dft_r2c(1_c_int, nn, int(howmany, c_int), c_loc(r), c_null_ptr, 1_c_int, int(n, c_int), &
            &c_loc(c), c_null_ptr, 1_c_int, int(n / 2 + 1, c_int), ior(FFTW_ESTIMATE, FFTW_PRESERVE_INPUT))
        self%align = [int(fftwf_alignment_of(c_loc(r))), int(fftwf_alignment_of(c_loc(c)))]
        if( .not. present(rin) )then
            call fftw_free_rbuf(r)
            call fftw_free_cbuf(c)
        endif
#endif
        if( .not. c_associated(self%p) )then
            msg = 'fftw_plan%new_fwd_r2c: FFTW made no plan'
            return
        endif
        self%kind = KIND_FWD_R2C
    end subroutine new_fwd_r2c

    ! a plan of nh(3) inverse real 2D transforms of nh(1) x nh(2) planes (Fortran order, the first axis the halved
    ! one): the half spectra (nh(1)/2+1, nh(2) nh(3)) into the planes (nh(1), nh(2) nh(3)), unscaled, the input
    ! overwritten; made on the buffers cin and rout (a team's first thread's, FFTW's allocation) or on buffers of its
    ! own; executable from any thread on arrays aligned as those; msg is empty on success
    subroutine new_c2r_2d( self, nh, msg, cin, rout )
        class(fftw_plan),                              intent(inout) :: self
        integer,                                       intent(in)    :: nh(3)
        character(len=:), allocatable,                 intent(out)   :: msg
        complex(real32), optional, contiguous, target, intent(inout) :: cin(:,:)
        real(real32),    optional, contiguous, target, intent(inout) :: rout(:,:)
#ifdef MLXF_HAVE_FFTW
        complex(real32), pointer, contiguous :: c(:,:)
        real(real32),    pointer, contiguous :: r(:,:)
        integer(c_int)                       :: nn(2)
        integer                              :: st(2)
#endif
        call self%kill()
        msg = planner_refusal()
        if( len(msg) > 0 ) return
        if( nh(1) < 2 .or. nh(2) < 1 .or. nh(3) < 1 )then
            msg = 'fftw_plan%new_c2r_2d: planes of at least 2 by 1 and one plane or more'
            return
        endif
        if( present(cin) .neqv. present(rout) )then
            msg = 'fftw_plan%new_c2r_2d: both buffers or neither'
            return
        endif
        self%n = nh
#ifdef MLXF_HAVE_FFTW
        if( present(cin) )then
            if( size(cin) < (nh(1) / 2 + 1) * nh(2) * nh(3) .or. size(rout) < nh(1) * nh(2) * nh(3) )then
                msg = 'fftw_plan%new_c2r_2d: buffers smaller than the layout'
                return
            endif
            c => cin
            r => rout
        else
            call fftw_alloc_cbuf(c, nh(1) / 2 + 1, nh(2) * nh(3), st(1))
            call fftw_alloc_rbuf(r, nh(1), nh(2) * nh(3), st(2))
            if( any(st /= 0) )then
                msg = 'fftw_plan%new_c2r_2d: FFTW allocated no buffer'
                call fftw_free_cbuf(c)
                call fftw_free_rbuf(r)
                return
            endif
        endif
#if defined(MLXF_FFTW_THREADS)
        if( fftwf_init_threads() == 0 )then
            msg = 'fftw_plan%new_c2r_2d: fftwf_init_threads failed'
            return
        endif
        call fftwf_plan_with_nthreads(1_c_int)
#endif
        ! FFTW's dimensions are C's, the last the fastest: Fortran's (n1, n2) plane is C's [n2][n1]; the planes are
        ! packed (no embedding), the half spectrum's last dimension n1/2+1
        nn = int([nh(2), nh(1)], c_int)
        self%p = fftwf_plan_many_dft_c2r(2_c_int, nn, int(nh(3), c_int), c_loc(c), c_null_ptr, 1_c_int, &
            &int((nh(1) / 2 + 1) * nh(2), c_int), c_loc(r), c_null_ptr, 1_c_int, int(nh(1) * nh(2), c_int), FFTW_ESTIMATE)
        self%align = [int(fftwf_alignment_of(c_loc(c))), int(fftwf_alignment_of(c_loc(r)))]
        if( .not. present(cin) )then
            call fftw_free_cbuf(c)
            call fftw_free_rbuf(r)
        endif
#endif
        if( .not. c_associated(self%p) )then
            msg = 'fftw_plan%new_c2r_2d: FFTW made no plan'
            return
        endif
        self%kind = KIND_C2R2
    end subroutine new_c2r_2d

    ! the forward real transform of an n(1) x n(2) x n(3) cube (Fortran order) into its n(1)/2+1 x n(2) x n(3) half
    ! spectrum, unscaled, on nthr threads of FFTW's own when the cube is large (FFTW_THREADS_DIM, FFTW_THREADS_DIM3) and
    ! a threaded library is linked, else on one; planned by the estimate, or by measurement when measure is true
    subroutine new_r2c_3d( self, n, nthr, msg, measure )
        class(fftw_plan),              intent(inout) :: self
        integer,                       intent(in)    :: n(3), nthr
        character(len=:), allocatable, intent(out)   :: msg
        logical,             optional, intent(in)    :: measure
        self%l_measure = .false.
        if( present(measure) ) self%l_measure = measure
        call new_cube(self, KIND_R2C3, n, nthr, msg)
    end subroutine new_r2c_3d

    ! the inverse of new_r2c_3d's transform, unscaled (the product of the sizes times the cube); its execution
    ! overwrites its input; planned as new_r2c_3d's
    subroutine new_c2r_3d( self, n, nthr, msg, measure )
        class(fftw_plan),              intent(inout) :: self
        integer,                       intent(in)    :: n(3), nthr
        character(len=:), allocatable, intent(out)   :: msg
        logical,             optional, intent(in)    :: measure
        self%l_measure = .false.
        if( present(measure) ) self%l_measure = measure
        call new_cube(self, KIND_C2R3, n, nthr, msg)
    end subroutine new_c2r_3d

    ! a cube's plan, by the estimate or by measurement (self%l_measure). A measured planning runs the transforms on
    ! this procedure's own arrays, never a caller's; the process keeps its wisdom, so that the cube planned again is
    ! planned at once (fftw_forget_wisdom drops it)
    subroutine new_cube( self, kind, n, nthr, msg )
        class(fftw_plan),              intent(inout) :: self
        integer,                       intent(in)    :: kind, n(3), nthr
        character(len=:), allocatable, intent(out)   :: msg
#ifdef MLXF_HAVE_FFTW
        real(c_float),            allocatable, target :: r(:,:,:)
        complex(c_float_complex), allocatable, target :: c(:,:,:)
        integer(c_int)                                :: flags
#endif
        call self%kill()
        msg = planner_refusal()
        if( len(msg) > 0 ) return
        if( any(n < 2) .or. nthr < 1 )then
            msg = 'fftw_plan: a cube of at least 2 per axis and one thread or more'
            return
        endif
#ifdef MLXF_HAVE_FFTW
        allocate(r(n(1), n(2), n(3)), c(n(1) / 2 + 1, n(2), n(3)))
#if defined(MLXF_FFTW_THREADS)
        if( fftwf_init_threads() == 0 )then
            msg = 'fftw_plan: fftwf_init_threads failed'
            return
        endif
        if( maxval(n) >= FFTW_THREADS_DIM .or. n(3) >= FFTW_THREADS_DIM3 )then
            call fftwf_plan_with_nthreads(int(nthr, c_int))
        else
            call fftwf_plan_with_nthreads(1_c_int)
        endif
#endif
        flags = FFTW_ESTIMATE
        if( self%l_measure ) flags = FFTW_MEASURE
        ! FFTW's dimensions are C's, the last the fastest: Fortran's (n1, n2, n3) is C's [n3][n2][n1]
        if( kind == KIND_R2C3 )then
            self%p = fftwf_plan_dft_r2c_3d(int(n(3), c_int), int(n(2), c_int), int(n(1), c_int), c_loc(r), c_loc(c), &
                &flags)
            self%align = [int(fftwf_alignment_of(c_loc(r))), int(fftwf_alignment_of(c_loc(c)))]
        else
            self%p = fftwf_plan_dft_c2r_3d(int(n(3), c_int), int(n(2), c_int), int(n(1), c_int), c_loc(c), c_loc(r), &
                &flags)
            self%align = [int(fftwf_alignment_of(c_loc(c))), int(fftwf_alignment_of(c_loc(r)))]
        endif
#if defined(MLXF_FFTW_THREADS)
        call fftwf_plan_with_nthreads(1_c_int)
#endif
#endif
        if( .not. c_associated(self%p) )then
            msg = 'fftw_plan: FFTW made no plan'
            return
        endif
        self%kind = kind
        self%n    = n
    end subroutine new_cube

    ! the rows' inverse transforms of cin into rout (arrays in the plan's layout, element order), cin kept.
    ! Thread-safe (each thread its own arrays); status 0, else a refusal that fftw_status_text names (rout unset)
    subroutine rows( self, cin, rout, status )
        class(fftw_plan),                    intent(in)  :: self
        complex(real32), contiguous, target, intent(in)  :: cin(:,:)
        real(real32),    contiguous, target, intent(out) :: rout(:,:)
        integer,                             intent(out) :: status
        status = STATUS_KIND
        if( self%kind /= KIND_ROWS ) return
        status = STATUS_SIZE
        if( size(cin) < rows_extent(self%spec%howmany, self%spec%idist, self%spec%n / 2 + 1, self%spec%istride) ) return
        if( size(rout) < rows_extent(self%spec%howmany, self%spec%odist, self%spec%n, self%spec%ostride) ) return
        status = STATUS_OK
#ifdef MLXF_HAVE_FFTW
        if( fftwf_alignment_of(c_loc(cin)) /= self%align(1) .or. fftwf_alignment_of(c_loc(rout)) /= self%align(2) )then
            status = STATUS_ALIGN
            return
        endif
        call fftwf_execute_dft_c2r(self%p, c_loc(cin), c_loc(rout))
#endif
    end subroutine rows

    ! the columns of c replaced by their forward transforms (the plan's layout). Thread-safe (each thread its own
    ! array); status as rows'
    subroutine fwd_c2c( self, c, status )
        class(fftw_plan),                    intent(in)    :: self
        complex(real32), contiguous, target, intent(inout) :: c(:,:)
        integer,                             intent(out)   :: status
        status = STATUS_KIND
        if( self%kind /= KIND_FWD_C2C ) return
        status = STATUS_SIZE
        if( size(c) < self%spec%n * self%spec%howmany ) return
        status = STATUS_OK
#ifdef MLXF_HAVE_FFTW
        if( fftwf_alignment_of(c_loc(c)) /= self%align(1) )then
            status = STATUS_ALIGN
            return
        endif
        call fftwf_execute_dft(self%p, c_loc(c), c_loc(c))
#endif
    end subroutine fwd_c2c

    ! the forward real transforms of r's columns into c's (the plan's layout), r kept. Thread-safe as fwd_c2c
    subroutine fwd_r2c( self, r, c, status )
        class(fftw_plan),                    intent(in)  :: self
        real(real32),    contiguous, target, intent(in)  :: r(:,:)
        complex(real32), contiguous, target, intent(out) :: c(:,:)
        integer,                             intent(out) :: status
        status = STATUS_KIND
        if( self%kind /= KIND_FWD_R2C ) return
        status = STATUS_SIZE
        if( size(r) < self%spec%n * self%spec%howmany .or. size(c) < (self%spec%n / 2 + 1) * self%spec%howmany ) return
        status = STATUS_OK
#ifdef MLXF_HAVE_FFTW
        if( fftwf_alignment_of(c_loc(r)) /= self%align(1) .or. fftwf_alignment_of(c_loc(c)) /= self%align(2) )then
            status = STATUS_ALIGN
            return
        endif
        call fftwf_execute_dft_r2c(self%p, c_loc(r), c_loc(c))
#endif
    end subroutine fwd_r2c

    ! the inverse real 2D transforms of c's planes into r's (the plan's layout), c overwritten. Thread-safe, each
    ! thread its own arrays aligned as the plan's
    subroutine c2r_2d( self, c, r, status )
        class(fftw_plan),                    intent(in)    :: self
        complex(real32), contiguous, target, intent(inout) :: c(:,:)
        real(real32),    contiguous, target, intent(out)   :: r(:,:)
        integer,                             intent(out)   :: status
        status = STATUS_KIND
        if( self%kind /= KIND_C2R2 ) return
        status = STATUS_SIZE
        if( size(c) < (self%n(1) / 2 + 1) * self%n(2) * self%n(3) .or. size(r) < self%n(1) * self%n(2) * self%n(3) ) &
            &return
        status = STATUS_OK
#ifdef MLXF_HAVE_FFTW
        if( fftwf_alignment_of(c_loc(c)) /= self%align(1) .or. fftwf_alignment_of(c_loc(r)) /= self%align(2) )then
            status = STATUS_ALIGN
            return
        endif
        call fftwf_execute_dft_c2r(self%p, c_loc(c), c_loc(r))
#endif
    end subroutine c2r_2d

    ! the forward 3D transform of r into c (sizes of the plan); r is kept. Thread-safe, each thread its own arrays;
    ! status as rows'
    subroutine r2c_3d( self, r, c, status )
        class(fftw_plan),                    intent(in)  :: self
        real(real32),    contiguous, target, intent(in)  :: r(:,:,:)
        complex(real32), contiguous, target, intent(out) :: c(:,:,:)
        integer,                             intent(out) :: status
        status = cube_status(self, KIND_R2C3, shape(r), shape(c))
        if( status /= STATUS_OK ) return
#ifdef MLXF_HAVE_FFTW
        if( fftwf_alignment_of(c_loc(r)) /= self%align(1) .or. fftwf_alignment_of(c_loc(c)) /= self%align(2) )then
            status = STATUS_ALIGN
            return
        endif
        call fftwf_execute_dft_r2c(self%p, c_loc(r), c_loc(c))
#endif
    end subroutine r2c_3d

    ! the inverse 3D transform of c into r (sizes of the plan), unscaled; c is overwritten. Thread-safe as r2c_3d
    subroutine c2r_3d( self, c, r, status )
        class(fftw_plan),                    intent(in)    :: self
        complex(real32), contiguous, target, intent(inout) :: c(:,:,:)
        real(real32),    contiguous, target, intent(out)   :: r(:,:,:)
        integer,                             intent(out)   :: status
        status = cube_status(self, KIND_C2R3, shape(r), shape(c))
        if( status /= STATUS_OK ) return
#ifdef MLXF_HAVE_FFTW
        if( fftwf_alignment_of(c_loc(c)) /= self%align(1) .or. fftwf_alignment_of(c_loc(r)) /= self%align(2) )then
            status = STATUS_ALIGN
            return
        endif
        call fftwf_execute_dft_c2r(self%p, c_loc(c), c_loc(r))
#endif
    end subroutine c2r_3d

    ! what an execution's status means
    pure function fftw_status_text( status ) result(s)
        integer, intent(in) :: status
        character(len=:), allocatable :: s
        select case( status )
            case( STATUS_OK )
                s = ''
            case( STATUS_KIND )
                s = 'fftw_plan: not a plan of this transform (or no plan)'
            case( STATUS_SIZE )
                s = 'fftw_plan: arrays of another size or shape than the plan''s'
            case( STATUS_ALIGN )
                s = 'fftw_plan: arrays aligned otherwise than the plan''s'
            case default
                s = 'fftw_plan: unknown status'
        end select
    end function fftw_status_text

    pure integer function cube_status( self, kind, rshape, cshape )
        class(fftw_plan), intent(in) :: self
        integer,          intent(in) :: kind, rshape(3), cshape(3)
        cube_status = STATUS_KIND
        if( self%kind /= kind ) return
        cube_status = STATUS_SIZE
        if( any(rshape /= self%n) .or. any(cshape /= [self%n(1) / 2 + 1, self%n(2), self%n(3)]) ) return
        cube_status = STATUS_OK
    end function cube_status

    ! the elements a batch of rows spans: the last row's offset plus its last element's
    pure integer function rows_extent( howmany, dist, len, stride )
        integer, intent(in) :: howmany, dist, len, stride
        rows_extent = (howmany - 1) * dist + (len - 1) * stride + 1
    end function rows_extent

    ! a buffer of n1 x n2 complex values that FFTW allocated (its alignment); status 0, else no buffer (built without
    ! FFTW, or FFTW allocated none). Released by fftw_free_cbuf, outside a parallel region
    subroutine fftw_alloc_cbuf( p, n1, n2, status )
        complex(real32), pointer, contiguous, intent(out) :: p(:,:)
        integer,                              intent(in)  :: n1, n2
        integer,                              intent(out) :: status
#ifdef MLXF_HAVE_FFTW
        type(c_ptr) :: cp
#endif
        p      => null()
        status = 1
        if( n1 < 1 .or. n2 < 1 ) return
#ifdef MLXF_HAVE_FFTW
        cp = fftwf_alloc_complex(int(n1, c_size_t) * int(n2, c_size_t))
        if( .not. c_associated(cp) ) return
        call c_f_pointer(cp, p, [n1, n2])
        status = 0
#endif
    end subroutine fftw_alloc_cbuf

    ! a buffer of n1 x n2 real values that FFTW allocated; as fftw_alloc_cbuf
    subroutine fftw_alloc_rbuf( p, n1, n2, status )
        real(real32), pointer, contiguous, intent(out) :: p(:,:)
        integer,                           intent(in)  :: n1, n2
        integer,                           intent(out) :: status
#ifdef MLXF_HAVE_FFTW
        type(c_ptr) :: cp
#endif
        p      => null()
        status = 1
        if( n1 < 1 .or. n2 < 1 ) return
#ifdef MLXF_HAVE_FFTW
        cp = fftwf_alloc_real(int(n1, c_size_t) * int(n2, c_size_t))
        if( .not. c_associated(cp) ) return
        call c_f_pointer(cp, p, [n1, n2])
        status = 0
#endif
    end subroutine fftw_alloc_rbuf

    ! releases a buffer of fftw_alloc_cbuf and nullifies the pointer; idempotent
    subroutine fftw_free_cbuf( p )
        complex(real32), pointer, contiguous, intent(inout) :: p(:,:)
#ifdef MLXF_HAVE_FFTW
        if( associated(p) ) call fftwf_free(c_loc(p))
#endif
        p => null()
    end subroutine fftw_free_cbuf

    ! releases a buffer of fftw_alloc_rbuf and nullifies the pointer; idempotent
    subroutine fftw_free_rbuf( p )
        real(real32), pointer, contiguous, intent(inout) :: p(:,:)
#ifdef MLXF_HAVE_FFTW
        if( associated(p) ) call fftwf_free(c_loc(p))
#endif
        p => null()
    end subroutine fftw_free_rbuf

    pure logical function exists( self )
        class(fftw_plan), intent(in) :: self
        exists = self%kind /= KIND_NONE
    end function exists

    ! releases the plan (outside a parallel region); idempotent
    subroutine kill( self )
        class(fftw_plan), intent(inout) :: self
#ifdef MLXF_HAVE_FFTW
        if( c_associated(self%p) ) call fftwf_destroy_plan(self%p)
#endif
        self%p    = c_null_ptr
        self%kind = KIND_NONE
        self%n    = 0
    end subroutine kill

    subroutine final_plan( self )
        type(fftw_plan), intent(inout) :: self
        call self%kill()
    end subroutine final_plan

end module mlxf_test_fftw
