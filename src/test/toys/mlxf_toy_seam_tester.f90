!@descr: tests of the toys' seam: the opaque device state's lifecycle on a test double, each class's backends, refusals and cycles
! The double is a device type of this tester: it extends device_work and holds one MLX array. A holder keeps a
! scalar and an array class(device_work), allocatable, as a toy class does, kills every element before it
! deallocates and resolves the dynamic type where it needs the device. The checks count the registry's live
! handles: an explicit kill releases them whatever the compiler finalizes afterwards. Of each toy class (the
! calculator, the projector, the reconstructor, the Cartesian calculator): 1,000 cycles of new and kill leave the registry's count as it was,
! the host backend makes no device object, and what the host backend cannot do is refused with a message. The
! neighbourhood driver: 1,000 cycles of new_neigh_pipeline and kill around list fills leave the count, and its
! refusals. The gridding reconstructor: 100 cycles of new_accumulator and kill per backend leave the count and the
! active memory, and its refusals (a batch before new_accumulator, an odd box, rows that are not a rotation's, a
! plane of another box). The classic reductions: 100 cycles of a classic block on both objectives, a calculator
! made again under the other objective, a block killed in flight, all leave the count; their refusals. The polar
! continuous solve's sections and searches hold no device object: 1,000 cycles leave the count, the host cut refuses a
! Cartesian calculator whose references are on the device, and their refusals. The connected chain's driver: cycles
! of new and kill, and of an iteration, leave the count (the CPU route makes no device object), and its refusals.
module mlxf_toy_seam_tester
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use mlxf,                        only: mlx_array, mlx_from, mlx_to, mlx_eval, mlx_live_count, mlx_active_memory, &
                                       mlx_synchronize, mlx_set_default_device, mlx_default_device, mlx_clear_cache, &
                                       sum, MLX_DEVICES
use mlxf_test_defs,              only: POLARFT_REF_ROUTES, PH_PFTSZ, PH_NPTCLS, PH_NREFS, PH_NCELLS, NEIGH_ORDERS, &
                                       OBJFUN_CC, OBJFUN_EUCLID, STRATEGY3D_REDUCE, polar_block_peaks, &
                                       polarft_tile_spec, polarft_block_spec, parameters, polarft_host_fixture, &
                                       cartft_pose_batch, CARTFT_FORMS, fplane_type, ori, sym, FFTW_MISSING, &
                                       polar_cont_solve_batch, polar_cont_fixture, polar_cont_round, polar_cont_terms, &
                                       POLAR_CONT_SOLVES, HYBRID_TINY, hybrid_fixture, hybrid_cycle_spec
use mlxf_toy_device_work,        only: device_work
use mlxf_toy_polarft_calc,       only: polarft_calc
use mlxf_toy_eul_prob_tab_neigh, only: eul_prob_tab_neigh
use mlxf_polarft_host_fixture,   only: make_polarft_host_fixture, polarft_host_calc, polarft_host_half
use mlxf_toy_polarft_workspace,  only: polarft_workspace
use mlxf_toy_projector,          only: projector
use mlxf_toy_reconstructor_pcg,  only: reconstructor_pcg
use mlxf_toy_cartft_calc,        only: cartft_calc
use mlxf_toy_cartft_pose_opt,    only: cartft_pose_opt
use mlxf_toy_cartft_workspace,   only: cartft_kernel_source_available
use mlxf_toy_reconstructor,      only: reconstructor
use mlxf_toy_polarft_cont_calc,  only: polarft_cont_calc
use mlxf_toy_pftc_shsrch_grad,   only: pftc_shsrch_grad
use mlxf_oracle_polar_cont,      only: oracle_polar_cont
use mlxf_polar_cont_fixture,     only: polar_cont_small_fixture, polar_cont_device_calcs, polar_cont_round_terms
use mlxf_toy_hybrid_cycle,       only: hybrid_cycle
use mlxf_oracle_hybrid_fixture,  only: hybrid_fixture_make
use mlxf_test_utils,             only: assert_true, assert_int, device_name, test_devices
use mlxf_test_fftw,              only: fftw_available
implicit none
private
public :: run_all_seam_tests

! the cycles of the lifecycle checks, and how often a cycle of a class also makes its device arrays
integer, parameter :: NCYCLES    = 1000
integer, parameter :: FULL_EVERY = 100
! the cycles of a shift map's lifecycle
integer, parameter :: NMAPCYCLES = 100
! the classes' smallest fixtures: a calculator of two references and two particles on a ring of eight samples
integer, parameter :: C_PFTSZ    = 4
integer, parameter :: C_NK       = 2
integer, parameter :: C_NREFS    = 2
! a projector of a 4-cube padded to 8
integer, parameter :: P_N        = 4
! a reconstructor of a 4-cube on the padded lattice of 8
integer, parameter :: R_N        = 4
! a Cartesian calculator of an 8-cube padded to 16, one state, two slots
integer, parameter :: CF_N       = 8
! a gridding reconstructor of an 8-cube, and its cycles per backend
integer, parameter :: G_N        = 8
integer, parameter :: GCYCLES    = 100

! the double of a workspace: one device array, and how often its kill released one
type, extends(device_work) :: work_double
    logical         :: exists = .false.
    integer         :: nreleased = 0
    type(mlx_array) :: bank
  contains
    procedure :: new  => work_double_new
    procedure :: kill => work_double_kill
    final     :: work_double_final
end type work_double

! another extension, which no holder expects
type, extends(device_work) :: work_stranger
  contains
    procedure :: kill => work_stranger_kill
end type work_stranger

! the double of a toy class: its device state, opaque
type :: holder
    class(device_work), allocatable :: w
    class(device_work), allocatable :: ws(:)
  contains
    procedure :: new    => holder_new
    procedure :: total  => holder_total
    procedure :: kill   => holder_kill
    final     :: holder_final
end type holder

contains

    subroutine run_all_seam_tests
        integer, allocatable :: devs(:)
        integer              :: i, original
        write(*,'(a)') '**** running all seam tests ****'
        call test_devices(devs)
        original = mlx_default_device()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            call test_opaque_lifecycle(devs(i))
            call test_wrong_type(devs(i))
            call test_polarft_calc(devs(i))
            call test_classic(devs(i))
            call test_polarft_maps(devs(i))
            call test_neigh_driver(devs(i))
            call test_projector(devs(i))
            call test_reconstructor_pcg(devs(i))
            call test_cartft(devs(i))
            call test_reconstructor(devs(i))
            call test_polar_cont(devs(i))
            call test_polar_cont_device(devs(i))
            call test_hybrid_cycle(devs(i))
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_seam_tests

    ! ---- the doubles ---------------------------------------------------------------------------------------------

    subroutine work_double_new( self, x )
        class(work_double), intent(inout) :: self
        real(real32),       intent(in)    :: x(:)
        call self%kill()
        self%bank = mlx_from(x)
        call mlx_eval(self%bank)
        self%exists = .true.
    end subroutine work_double_new

    subroutine work_double_kill( self )
        class(work_double), intent(inout) :: self
        if( .not. self%exists ) return
        call self%bank%kill()
        self%exists    = .false.
        self%nreleased = self%nreleased + 1
    end subroutine work_double_kill

    subroutine work_double_final( self )
        type(work_double), intent(inout) :: self
        call self%kill()
    end subroutine work_double_final

    subroutine work_stranger_kill( self )
        class(work_stranger), intent(inout) :: self
    end subroutine work_stranger_kill

    ! the device state made: a scalar and two elements, each with its array; stranger makes the scalar of the type
    ! no holder expects
    subroutine holder_new( self, x, stranger )
        class(holder), intent(inout) :: self
        real(real32),  intent(in)    :: x(:)
        logical,       intent(in)    :: stranger
        integer :: i
        call self%kill()
        if( stranger )then
            allocate(work_stranger :: self%w)
        else
            allocate(work_double :: self%w)
        endif
        allocate(work_double :: self%ws(2))
        select type( w => self%w )
            type is( work_double )
                call w%new(x)
        end select
        select type( ws => self%ws )
            type is( work_double )
                do i = 1, size(ws)
                    call ws(i)%new(real(i, real32) * x)
                end do
        end select
    end subroutine holder_new

    ! the sum of the three arrays, from the device; status 1 and msg when the device state is not the double's
    subroutine holder_total( self, total, status, msg )
        class(holder),                 intent(inout) :: self
        real(real32),                  intent(out)   :: total
        integer,                       intent(out)   :: status
        character(len=:), allocatable, intent(out)   :: msg
        type(mlx_array) :: s
        real(real32)    :: v(1)
        total  = 0._real32
        status = 1
        msg    = 'holder: no device state'
        if( .not. allocated(self%w) .or. .not. allocated(self%ws) ) return
        msg = 'holder: the device state is not a work_double'
        select type( w => self%w )
            type is( work_double )
                select type( ws => self%ws )
                    type is( work_double )
                        s = sum(w%bank) + sum(ws(1)%bank) + sum(ws(2)%bank)
                        call mlx_to(v, reshape_one(s), status=status)
                        total = v(1)
                        msg   = ''
                end select
        end select
    end subroutine holder_total

    function reshape_one( s ) result(r)
        use mlxf, only: reshape
        type(mlx_array), intent(in) :: s
        type(mlx_array) :: r
        r = reshape(s, [1])
    end function reshape_one

    ! every element killed, then deallocated: the handles' release does not rest on finalization
    subroutine holder_kill( self )
        class(holder), intent(inout) :: self
        integer :: i
        if( allocated(self%w) )then
            call self%w%kill()
            deallocate(self%w)
        endif
        if( allocated(self%ws) )then
            do i = 1, size(self%ws)
                call self%ws(i)%kill()
            end do
            deallocate(self%ws)
        endif
    end subroutine holder_kill

    subroutine holder_final( self )
        type(holder), intent(inout) :: self
        call self%kill()
    end subroutine holder_final

    ! ---- the tests -----------------------------------------------------------------------------------------------

    ! new, a device result, kill (twice), a holder left to its final procedure, an intent(out) dummy, and 1,000
    ! cycles: the live handles and the active memory return
    subroutine test_opaque_lifecycle( dev )
        integer, intent(in) :: dev
        type(holder)                  :: h
        real(real32)                  :: x(8), total
        character(len=:), allocatable :: msg
        integer                       :: live0, st, i
        integer(int64)                :: mem0, mem1
        write(*,'(a)') 'test_opaque_lifecycle'
        x     = [(real(i, real32), i = 1, 8)]
        live0 = mlx_live_count()
        call h%new(x, .false.)
        call assert_int(live0 + 3, mlx_live_count(), device_name(dev)//': the holder''s device state holds three arrays')
        call h%total(total, st, msg)
        call assert_true(st == 0 .and. abs(total - 144._real32) <= 1.e-3_real32, device_name(dev)//': the device '// &
            &'state is reached through its dynamic type (the sum is 36 + 36 + 72)')
        call h%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': an explicit kill releases every array of the '// &
            &'opaque components')
        call h%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': kill is idempotent')
        call h%new(x, .false.)
        call h%new(x, .false.)
        call assert_int(live0 + 3, mlx_live_count(), device_name(dev)//': new on a holder in use releases its '// &
            &'device state first')
        call h%kill()
        call scope_exit(x)
        call assert_int(live0, mlx_live_count(), device_name(dev)//': a holder that leaves its scope releases its '// &
            &'device state through its final procedure')
        call h%new(x, .false.)
        call take_out(h)
        call assert_int(live0, mlx_live_count(), device_name(dev)//': a holder passed to an intent(out) dummy '// &
            &'releases its device state')
        ! the device releases a buffer when the work that used it completes: wait before each sample
        call mlx_synchronize()
        mem0 = mlx_active_memory()
        do i = 1, NCYCLES
            call h%new(x, .false.)
            call h%kill()
        end do
        call mlx_synchronize()
        mem1 = mlx_active_memory()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': 1,000 cycles of new and kill leave the live '// &
            &'handles as they were')
        call assert_true(mem1 == mem0, device_name(dev)//': 1,000 cycles of new and kill leave the active memory '// &
            &'as it was')
    end subroutine test_opaque_lifecycle

    subroutine scope_exit( x )
        real(real32), intent(in) :: x(:)
        type(holder) :: loc
        call loc%new(x, .false.)
    end subroutine scope_exit

    subroutine take_out( h )
        type(holder), intent(out) :: h
    end subroutine take_out

    ! a device state of another type is found by the holder and refused with a message; kill still releases all
    subroutine test_wrong_type( dev )
        integer, intent(in) :: dev
        type(holder)                  :: h
        real(real32)                  :: x(4), total
        character(len=:), allocatable :: msg
        integer                       :: live0, st
        write(*,'(a)') 'test_wrong_type'
        x     = 1._real32
        live0 = mlx_live_count()
        call h%new(x, .true.)
        call h%total(total, st, msg)
        call assert_true(st /= 0 .and. index(msg, 'not a work_double') > 0, device_name(dev)//': a device state of '// &
            &'another type is refused with a message')
        call h%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': kill releases the device state whatever its '// &
            &'dynamic type')
    end subroutine test_wrong_type

    ! ---- the polar calculator ------------------------------------------------------------------------------------

    ! a calculator of the smallest fixture on the backend l_mlx; full also sets and memoizes its references (on
    ! the MLX backend with the device tiles); nbad counts the refusals
    subroutine small_calc( pftc, l_mlx, full, nbad )
        type(polarft_calc), intent(inout) :: pftc
        logical,            intent(in)    :: l_mlx, full
        integer,            intent(inout) :: nbad
        complex(real64) :: pft(C_PFTSZ, C_NK)
        integer         :: iref, ieo, j, k
        call pftc%new(parameters(pftsz=C_PFTSZ, box=2 * C_PFTSZ, l_mlx=l_mlx), C_NREFS, [1, 2], [1, C_NK])
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
        if( .not. full ) return
        do ieo = 1, 2
            do iref = 1, C_NREFS
                do k = 1, C_NK
                    do j = 1, C_PFTSZ
                        pft(j, k) = cmplx(real(j + iref, real64), real(k - ieo, real64) / 4._real64, real64)
                    end do
                end do
                call pftc%set_ref_pft(iref, pft, ieo == 1)
                if( len(pftc%message()) > 0 ) nbad = nbad + 1
            end do
        end do
        call pftc%memoize_refs()
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
    end subroutine small_calc

    ! the calculator's cycles on the MLX backend, the host backend's device silence, and its refusals
    subroutine test_polarft_calc( dev )
        integer, intent(in) :: dev
        type(polarft_calc)        :: pftc
        real(real32)              :: dists(C_NREFS, 1), temps(1)
        real(real64), allocatable :: xy(:,:)
        integer                   :: irots(C_NREFS, 1), live0, nbad, i
        integer(int64)            :: mem0, mem1
        write(*,'(a)') 'test_polarft_calc'
        nbad  = 0
        live0 = mlx_live_count()
        call small_calc(pftc, .true., .true., nbad)
        call assert_true(mlx_live_count() > live0, device_name(dev)//': polarft_calc on the MLX backend holds device '// &
            &'arrays once its reference tiles are made')
        call pftc%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': polarft_calc%kill releases them')
        call mlx_synchronize()
        mem0 = mlx_active_memory()
        do i = 1, NCYCLES
            call small_calc(pftc, .true., mod(i, FULL_EVERY) == 0, nbad)
            call pftc%kill()
        end do
        call mlx_synchronize()
        mem1 = mlx_active_memory()
        call assert_int(0, nbad, device_name(dev)//': polarft_calc: every cycle was carried out')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': polarft_calc: 1,000 cycles of new and kill '// &
            &'leave the live handles as they were')
        call assert_true(mem1 == mem0, device_name(dev)//': polarft_calc: 1,000 cycles of new and kill leave the '// &
            &'active memory as it was')
        ! the host backend: no device object from new to kill, and what needs the device is refused
        call small_calc(pftc, .false., .true., nbad)
        call assert_int(0, nbad, device_name(dev)//': polarft_calc on the host backend is made, set and memoized')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': polarft_calc on the host backend makes no '// &
            &'device object')
        call pftc%set_ref_route(POLARFT_REF_ROUTES%device)
        call assert_true(index(pftc%message(), 'MLX backend') > 0, device_name(dev)//': the device route is refused '// &
            &'on the host backend')
        call pftc%new_shiftmap(1, [0._real64, 1._real64], 8, C_NK)
        call assert_true(index(pftc%message(), 'MLX backend') > 0, device_name(dev)//': a shift map is refused on '// &
            &'the host backend')
        call pftc%shiftmap_shifts(xy)
        call assert_true(index(pftc%message(), 'MLX backend') > 0 .and. .not. allocated(xy), device_name(dev)// &
            &': the modes'' shifts are refused on the host backend')
        temps = 1._real32
        call pftc%submit_block(1, 1, [1], temps)
        call assert_true(index(pftc%message(), 'MLX backend') > 0, device_name(dev)//': a block in flight is '// &
            &'refused on the host backend')
        call pftc%collect_block(1, dists, irots)
        call assert_true(index(pftc%message(), 'refused') > 0, device_name(dev)//': a collection without a block '// &
            &'is refused on the host backend')
        call pftc%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': polarft_calc on the host backend left no '// &
            &'device object')
    end subroutine test_polarft_calc

    ! the classic reductions on the fixture of the polar host route: cycles of new, a classic block of either
    ! objective in turn, collection and kill; a calculator made again under the other objective; a block killed in
    ! flight; then the refusals: no peaks, the hill climb without its ranks, a reference list, the posterior draw
    ! under the correlation, the device's reductions on the host backend, the correlation on tiles made for the
    ! Euclidean objective, a shifted score
    subroutine test_classic( dev )
        integer, intent(in) :: dev
        integer,          parameter   :: NCLASSIC = 100
        type(polarft_host_fixture)    :: fx
        type(polarft_calc)            :: pftc
        type(polarft_workspace)       :: ws
        type(polarft_block_spec)      :: blk
        type(polar_block_peaks)       :: peaks
        type(polarft_tile_spec)       :: spec
        character(len=:), allocatable :: msg
        complex(real32),  allocatable :: terms(:,:,:), memo(:,:,:)
        integer,          allocatable :: iptcls(:)
        real(real32)                  :: vals(2 * PH_PFTSZ)
        integer                       :: live0, i, b, nbad, obj
        write(*,'(a)') 'test_classic'
        fx     = make_polarft_host_fixture(1)
        iptcls = pack([(b, b = 1, PH_NPTCLS)], [(polarft_host_half(b) == 1, b = 1, PH_NPTCLS)])
        live0  = mlx_live_count()
        nbad   = 0
        do i = 1, NCLASSIC
            obj = merge(OBJFUN_CC, OBJFUN_EUCLID, mod(i, 2) == 0)
            call polarft_host_calc(fx, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, l_mlx=.true., cc_objfun=obj), &
                &pftc, msg)
            if( len(msg) > 0 ) nbad = nbad + 1
            call pftc%set_block_reduction(STRATEGY3D_REDUCE%peaks, 3)
            call pftc%submit_block(1, size(iptcls), iptcls, [(0._real32, b = 1, size(iptcls))])
            if( mod(i, 10) == 0 )then
                ! killed in flight
                call pftc%kill()
                cycle
            endif
            call pftc%collect_block_peaks(1, peaks)
            if( len(pftc%message()) > 0 .or. size(peaks%refs, 1) /= 3 ) nbad = nbad + 1
            call pftc%kill()
        end do
        call mlx_synchronize()
        call assert_int(0, nbad, device_name(dev)//': the classic blocks of both objectives were carried out')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': 100 cycles of a classic block on either '// &
            &'objective, a calculator made again under the other, a block killed in flight, leave the live handles')
        ! the refusals
        call polarft_host_calc(fx, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, l_mlx=.true., cc_objfun=OBJFUN_CC), &
            &pftc, msg)
        call pftc%set_block_reduction(STRATEGY3D_REDUCE%peaks, 0)
        call assert_true(index(pftc%message(), 'npeaks is at least 1') > 0, device_name(dev)//': no peaks are '// &
            &'refused: '//pftc%message())
        call pftc%set_block_reduction(STRATEGY3D_REDUCE%shc, 1)
        call pftc%submit_block(1, size(iptcls), iptcls, [(0._real32, b = 1, size(iptcls))])
        call assert_true(index(pftc%message(), 'ranks and the previous references') > 0, device_name(dev)//': the '// &
            &'hill climb without its ranks is refused: '//pftc%message())
        call pftc%set_block_reduction(STRATEGY3D_REDUCE%greedy, 1)
        call pftc%set_block_refs([2, 1])
        call pftc%submit_block(1, size(iptcls), iptcls, [(0._real32, b = 1, size(iptcls))])
        call assert_true(index(pftc%message(), 'dense block') > 0, device_name(dev)//': a classic block of a '// &
            &'reference list is refused: '//pftc%message())
        call pftc%set_block_reduction(0, 1)
        call pftc%submit_block(1, size(iptcls), iptcls, [(0._real32, b = 1, size(iptcls))])
        call assert_true(index(pftc%message(), 'requires the Euclidean objective') > 0, device_name(dev)//': the '// &
            &'posterior draw is refused under the correlation: '//pftc%message())
        call pftc%gen_objfun_vals(1, 1, [0._real32, 0._real32], vals)
        call assert_true(index(pftc%message(), 'host backend') > 0, device_name(dev)//': gen_objfun_vals is refused '// &
            &'on the MLX backend: '//pftc%message())
        call pftc%kill()
        call polarft_host_calc(fx, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, l_mlx=.false., cc_objfun=OBJFUN_CC), &
            &pftc, msg)
        call pftc%set_block_reduction(STRATEGY3D_REDUCE%greedy, 1)
        call assert_true(index(pftc%message(), 'MLX backend') > 0, device_name(dev)//': the device''s reductions are '// &
            &'refused on the host backend: '//pftc%message())
        call pftc%gen_objfun_vals(1, 1, [0._real32, 1._real32], vals)
        call assert_true(index(pftc%message(), 'zero shift only') > 0, device_name(dev)//': a shifted score is '// &
            &'refused: '//pftc%message())
        call pftc%kill()
        ! the correlation's block on tiles made for the Euclidean objective, at the workspace
        allocate(memo(2 * C_NK, PH_PFTSZ + 1, 4), terms(2 * C_NK, PH_PFTSZ + 1, 2))
        memo  = cmplx(1._real32, 0._real32, real32)
        terms = cmplx(1._real32, 0._real32, real32)
        spec  = polarft_tile_spec(pftsz=PH_PFTSZ, nk=C_NK, rt=4, bt=2)
        call ws%new(spec, memo, i)
        blk = polarft_block_spec(objfun=OBJFUN_CC, reduce=STRATEGY3D_REDUCE%greedy, npeaks=1, islots=[1, 2], &
            &wsq=[1._real64, 1._real64], sqsum=[1._real64, 1._real64])
        call ws%submit(blk, terms, i)
        call assert_true(i /= 0 .and. index(ws%message(), 'tiles were made') > 0, device_name(dev)//': the '// &
            &'correlation on tiles made for the Euclidean objective is refused: '//ws%message())
        call ws%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': the refusals leave the live handles')
    end subroutine test_classic

    ! the neighbourhood driver on the fixture of the polar host route: 1,000 cycles of new_neigh_pipeline and kill,
    ! a list fill every FULL_EVERY of them, leave the registry's count once the calculator is killed; its refusals:
    ! a fill before the directions, an unknown mode, a cone outside 0 to 180 degrees, the state fill without the
    ! subspace, directions that do not divide the references, a cell out of range
    subroutine test_neigh_driver( dev )
        integer, intent(in) :: dev
        type(polarft_host_fixture)    :: fx
        type(polarft_calc), target    :: pftc
        type(eul_prob_tab_neigh)      :: drv
        type(parameters)              :: params
        character(len=:), allocatable :: msg
        integer                       :: live0, i, nbad, k
        write(*,'(a)') 'test_neigh_driver'
        fx     = make_polarft_host_fixture(1)
        params = parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, l_mlx=.true.)
        live0  = mlx_live_count()
        call polarft_host_calc(fx, params, pftc, msg)
        call assert_int(0, len(msg), device_name(dev)//': the fixture''s calculator is made: '//msg)
        nbad = 0
        do i = 1, NCYCLES
            call drv%new_neigh_pipeline(params, pftc, [(k, k = 1, PH_NPTCLS)])
            if( len(drv%message()) > 0 ) nbad = nbad + 1
            if( mod(i, FULL_EVERY) == 0 )then
                call set_neigh(drv, fx, 'geom', 30._real64)
                call drv%fill_tab_range(1, PH_NPTCLS)
                if( len(drv%message()) > 0 ) nbad = nbad + 1
            endif
            call drv%kill()
        end do
        call assert_int(0, nbad, device_name(dev)//': eul_prob_tab_neigh: every cycle and fill was carried out')
        ! the refusals
        call drv%new_neigh_pipeline(params, pftc, [(k, k = 1, PH_NPTCLS)])
        call drv%set_draw_keys(fx%seed, fx%ref_full)
        call drv%set_temps(fx%temps)
        call drv%set_neigh_options('geom', 30._real64, 2, NEIGH_ORDERS%batch)
        call drv%fill_tab_range(1, PH_NPTCLS)
        call assert_true(index(drv%message(), 'set_eulspace') > 0, device_name(dev)//': a fill before the '//&
            &'directions is refused')
        call drv%set_neigh_options('cones', 30._real64, 2, NEIGH_ORDERS%batch)
        call assert_true(index(drv%message(), 'unknown mode') > 0, device_name(dev)//': an unknown mode is refused')
        call drv%set_neigh_options('geom', 180.5_real64, 2, NEIGH_ORDERS%batch)
        call assert_true(index(drv%message(), '0 to 180') > 0, device_name(dev)//': a cone above 180 degrees is '//&
            &'refused')
        call drv%set_neigh_options('geom', -1._real64, 2, NEIGH_ORDERS%batch)
        call assert_true(index(drv%message(), '0 to 180') > 0, device_name(dev)//': a negative cone is refused')
        call drv%set_eulspace(fx%dirs(:, 1:3), fx%prev)
        call assert_true(index(drv%message(), 'states of nspace') > 0, device_name(dev)//': directions that do not '//&
            &'divide the references are refused')
        call drv%set_eulspace(fx%dirs, fx%prev)
        call drv%set_neigh_options('state', 30._real64, 2, NEIGH_ORDERS%batch)
        call drv%fill_tab_range(1, PH_NPTCLS)
        call assert_true(index(drv%message(), 'set_subspace') > 0, device_name(dev)//': the state fill without the '//&
            &'subspace is refused')
        call drv%set_subspace([(PH_NCELLS + 1, k = 1, size(fx%dirs, 2))], [(k, k = 1, PH_NCELLS)])
        call assert_true(index(drv%message(), 'out of range') > 0, device_name(dev)//': a cell out of range is refused')
        call drv%kill()
        call pftc%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': eul_prob_tab_neigh: 1,000 cycles of '//&
            &'new_neigh_pipeline and kill around list fills leave the live handles as they were')
    end subroutine test_neigh_driver

    ! a driver's keys, temperatures, directions, cells (by direction: a cell of PH_NCELLS each, in turn) and mode
    subroutine set_neigh( drv, fx, mode, cone )
        type(eul_prob_tab_neigh),   intent(inout) :: drv
        type(polarft_host_fixture), intent(in)    :: fx
        character(len=*),           intent(in)    :: mode
        real(real64),               intent(in)    :: cone
        integer :: k
        call drv%set_draw_keys(fx%seed, fx%ref_full)
        call drv%set_temps(fx%temps)
        call drv%set_fill_options(8, 2, .false., .false.)
        call drv%set_eulspace(fx%dirs, fx%prev)
        call drv%set_subspace([(mod(k - 1, PH_NCELLS) + 1, k = 1, size(fx%dirs, 2))], [(k, k = 1, PH_NCELLS)])
        call drv%set_neigh_options(mode, cone, 2, NEIGH_ORDERS%simple)
    end subroutine set_neigh

    ! the smallest calculator with its particles and weights memoized; nbad counts the refusals
    subroutine small_map_calc( pftc, nbad )
        type(polarft_calc), intent(inout) :: pftc
        integer,            intent(inout) :: nbad
        complex(real32) :: pft(C_PFTSZ, C_NK)
        real(real32)    :: ctf(C_PFTSZ, C_NK)
        real(real64)    :: w(C_NK, 2)
        integer         :: i, j, k
        call small_calc(pftc, .true., .true., nbad)
        w = 1._real64
        call pftc%set_sigma2_weights(w)
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
        do i = 1, 2
            do k = 1, C_NK
                do j = 1, C_PFTSZ
                    pft(j, k) = cmplx(real(j - i, real32), real(k, real32) / 2._real32, real32)
                    ctf(j, k) = 0.5_real32 + 0.1_real32 * real(j, real32)
                end do
            end do
            call pftc%set_eo(i, i == 1)
            call pftc%set_ptcl_ctfmat(i, ctf)
            call pftc%set_ptcl_pft(i, pft)
            if( len(pftc%message()) > 0 ) nbad = nbad + 1
        end do
        call pftc%memoize_ptcls()
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
    end subroutine small_map_calc

    ! 100 cycles of new_shiftmap, gen_shiftmap, shiftmap_mode and kill_shiftmap on one calculator leave the live
    ! handles and the active memory where a warm cycle left them
    subroutine test_polarft_maps( dev )
        integer, intent(in) :: dev
        type(polarft_calc) :: pftc
        integer(int64)     :: mem0
        integer            :: live0, nbad, i
        write(*,'(a)') 'test_polarft_maps'
        nbad = 0
        call small_map_calc(pftc, nbad)
        call map_cycle(pftc, nbad)
        call mlx_synchronize()
        call mlx_clear_cache()
        live0 = mlx_live_count()
        mem0  = mlx_active_memory()
        do i = 1, NMAPCYCLES
            call map_cycle(pftc, nbad)
        end do
        call mlx_synchronize()
        call mlx_clear_cache()
        call assert_int(0, nbad, device_name(dev)//': polarft_calc: every map cycle was carried out')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': polarft_calc: 100 map cycles leave the live '//&
            &'handles as they were')
        call assert_true(mlx_active_memory() == mem0, device_name(dev)//': polarft_calc: 100 map cycles leave the '//&
            &'active memory as it was')
        call pftc%kill()
    end subroutine test_polarft_maps

    ! one map's cycle: made, the modes of particle 1 against both references read, every map released
    subroutine map_cycle( pftc, nbad )
        type(polarft_calc), intent(inout) :: pftc
        integer,            intent(inout) :: nbad
        real(real32) :: loss(C_NREFS)
        integer      :: irot(C_NREFS), irho(C_NREFS), ialpha(C_NREFS)
        call pftc%new_shiftmap(1, [0._real64, 1._real64], 8, C_NK)
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
        call pftc%gen_shiftmap(1, [1, 2], [1, 1])
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
        call pftc%shiftmap_mode(1, [1._real64, 1._real64], 0._real64, irot, irho, ialpha, loss)
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
        call pftc%kill_shiftmap()
        if( len(pftc%message()) > 0 ) nbad = nbad + 1
    end subroutine map_cycle

    ! ---- the projector -------------------------------------------------------------------------------------------

    ! a volume and its padded projector on the backend l_mlx names; full also pads, transforms and expands (the
    ! device arrays, or the host's cube); nbad counts the refusals
    subroutine small_projector( vol, vol_pad, full, nbad, l_mlx )
        type(projector), intent(inout) :: vol, vol_pad
        logical,         intent(in)    :: full
        integer,         intent(inout) :: nbad
        logical,         intent(in)    :: l_mlx
        real(real32) :: rmat(P_N, P_N, P_N)
        call vol%new([P_N, P_N, P_N], 1._real32, params=parameters(l_mlx=l_mlx))
        if( len(vol%message()) > 0 ) nbad = nbad + 1
        call vol_pad%new([2 * P_N, 2 * P_N, 2 * P_N], 1._real32, params=parameters(l_mlx=l_mlx))
        if( len(vol_pad%message()) > 0 ) nbad = nbad + 1
        if( .not. full ) return
        rmat          = 0._real32
        rmat(2, 3, 1) = 1._real32
        call vol%set_rmat(rmat, .false.)
        call vol%pad_fft(vol_pad)
        call vol_pad%expand_cmat()
        if( len(vol_pad%message()) > 0 .or. .not. vol_pad%is_expanded() ) nbad = nbad + 1
    end subroutine small_projector

    ! the projector's cycles on both backends (the host's make no device object, and without FFTW are refused for
    ! want of it), and a device state of another type
    subroutine test_projector( dev )
        integer, intent(in) :: dev
        type(projector) :: vol, vol_pad
        integer         :: live0, nbad, i
        integer(int64)  :: mem0, mem1
        write(*,'(a)') 'test_projector'
        nbad  = 0
        live0 = mlx_live_count()
        call small_projector(vol, vol_pad, .true., nbad, .true.)
        call assert_true(mlx_live_count() > live0, device_name(dev)//': an expanded projector holds device arrays')
        call vol_pad%kill()
        call vol%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': projector%kill releases them')
        call mlx_synchronize()
        mem0 = mlx_active_memory()
        do i = 1, NCYCLES
            call small_projector(vol, vol_pad, mod(i, FULL_EVERY) == 0, nbad, .true.)
            call vol_pad%kill()
            call vol%kill()
        end do
        call mlx_synchronize()
        mem1 = mlx_active_memory()
        call assert_int(0, nbad, device_name(dev)//': projector: every cycle was carried out')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': projector: 1,000 cycles of new and kill leave '// &
            &'the live handles as they were')
        call assert_true(mem1 == mem0, device_name(dev)//': projector: 1,000 cycles of new and kill leave the active '// &
            &'memory as it was')
        ! the host backend: the same cycles without a device object from new to kill; a build without FFTW refuses
        ! the projector for want of it
        if( fftw_available() )then
            nbad = 0
            call small_projector(vol, vol_pad, .true., nbad, .false.)
            call assert_true(.not. allocated(vol%ws) .and. .not. allocated(vol_pad%ws), device_name(dev)// &
                &': a projector on the host backend has no device state')
            call assert_true(allocated(vol_pad%cmat_exp), device_name(dev)//': an expanded projector on the host '// &
                &'backend holds its cube on the host')
            call vol_pad%kill()
            call vol%kill()
            do i = 1, NCYCLES
                call small_projector(vol, vol_pad, mod(i, FULL_EVERY) == 0, nbad, .false.)
                call vol_pad%kill()
                call vol%kill()
            end do
            call assert_int(0, nbad, device_name(dev)//': projector on the host backend: every cycle was carried out')
            call assert_true(.not. allocated(vol_pad%cmat_exp), device_name(dev)//': projector%kill on the host '// &
                &'backend releases the cube')
        else
            call vol%new([P_N, P_N, P_N], 1._real32, params=parameters(l_mlx=.false.))
            call assert_true(index(vol%message(), FFTW_MISSING) > 0, device_name(dev)//': projector%new on the host '// &
                &'backend is refused only for want of FFTW: '//vol%message())
            call assert_true(.not. allocated(vol%ws), device_name(dev)//': a refused projector has no device state')
        endif
        call assert_int(live0, mlx_live_count(), device_name(dev)//': a projector on the host backend makes no device '// &
            &'object')
        ! a device state of another type is refused with a message, and kill still releases it
        call small_projector(vol, vol_pad, .true., nbad, .true.)
        call vol_pad%ws%kill()
        deallocate(vol_pad%ws)
        allocate(work_stranger :: vol_pad%ws)
        call vol_pad%expand_cmat()
        call assert_true(index(vol_pad%message(), 'not a projector_workspace') > 0, device_name(dev)//': a projector '// &
            &'whose device state has another type refuses with a message')
        call vol_pad%kill()
        call vol%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': projector%kill releases a device state of any type')
    end subroutine test_projector

    ! ---- the reconstructor ---------------------------------------------------------------------------------------

    ! a reconstructor of the small box on the backend l_mlx names; full also takes accumulators of a uniform
    ! density, closes the accumulation and applies the operator to a host volume; nbad counts what was refused
    subroutine small_reconstructor( rec, full, nbad, l_mlx )
        type(reconstructor_pcg), intent(inout) :: rec
        logical,                 intent(in)    :: full, l_mlx
        integer,                 intent(inout) :: nbad
        complex(real32)           :: b(R_N + 1, 2 * R_N, 2 * R_N)
        real(real32)              :: d(R_N + 1, 2 * R_N, 2 * R_N), u(R_N, R_N, R_N)
        real(real32), allocatable :: hu(:,:,:)
        call rec%new(R_N, params=parameters(l_mlx=l_mlx))
        if( len(rec%message()) > 0 ) nbad = nbad + 1
        if( .not. full ) return
        b          = cmplx(0._real32, 0._real32, real32)
        b(1, 1, 1) = cmplx(1._real32, 0._real32, real32)
        d          = 1._real32
        u          = 0._real32
        u(2, 3, 1) = 1._real32
        call rec%set_raw_accum(b, d)
        call rec%end_accum(.true.)
        hu = rec%apply_normal(u)
        if( len(rec%message()) > 0 .or. size(hu) /= R_N**3 ) nbad = nbad + 1
    end subroutine small_reconstructor

    ! the reconstructor's cycles on both backends (the host's make no device object, and without FFTW are refused
    ! for want of it), and the operator it hands out
    subroutine test_reconstructor_pcg( dev )
        integer, intent(in) :: dev
        type(reconstructor_pcg), target      :: rec
        class(device_work),      allocatable :: op
        integer                              :: live0, live1, nbad, i
        integer(int64)                       :: mem0, mem1
        write(*,'(a)') 'test_reconstructor_pcg'
        nbad  = 0
        live0 = mlx_live_count()
        call small_reconstructor(rec, .true., nbad, .true.)
        live1 = mlx_live_count()
        call assert_true(live1 > live0, device_name(dev)//': a reconstructor after end_accum holds device arrays')
        ! the operator the engine solves with, opaque: it holds no device object and is let go before the class
        call rec%get_pcg_operator(op)
        call assert_true(allocated(op), device_name(dev)//': reconstructor_pcg%get_pcg_operator hands out its operator '// &
            &'as the opaque device state')
        call assert_int(live1, mlx_live_count(), device_name(dev)//': the operator handed out holds no device object')
        if( allocated(op) )then
            call op%kill()
            deallocate(op)
        endif
        call rec%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': reconstructor_pcg%kill releases the device arrays')
        call mlx_synchronize()
        mem0 = mlx_active_memory()
        do i = 1, NCYCLES
            call small_reconstructor(rec, mod(i, FULL_EVERY) == 0, nbad, .true.)
            call rec%kill()
        end do
        call mlx_synchronize()
        mem1 = mlx_active_memory()
        call assert_int(0, nbad, device_name(dev)//': reconstructor_pcg: every cycle was carried out')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': reconstructor_pcg: 1,000 cycles of new and kill '// &
            &'leave the live handles as they were')
        call assert_true(mem1 == mem0, device_name(dev)//': reconstructor_pcg: 1,000 cycles of new and kill leave the '// &
            &'active memory as it was')
        ! the host backend: the same cycles without a device object from new to kill, and no operator on device
        ! vectors to hand out; a build without FFTW refuses the reconstructor for want of it
        if( fftw_available() )then
            nbad = 0
            call small_reconstructor(rec, .true., nbad, .false.)
            call assert_int(live0, mlx_live_count(), device_name(dev)//': a reconstructor on the host backend after '// &
                &'end_accum holds no device array')
            call rec%kill()
            do i = 1, NCYCLES
                call small_reconstructor(rec, mod(i, FULL_EVERY) == 0, nbad, .false.)
                call rec%kill()
            end do
            call assert_int(0, nbad, device_name(dev)//': reconstructor_pcg on the host backend: every cycle was '// &
                &'carried out')
            call small_reconstructor(rec, .false., nbad, .false.)
            call rec%get_pcg_operator(op)
            call assert_true(.not. allocated(op) .and. index(rec%message(), 'get_pcg_operator: refused: the host '// &
                &'backend has no operator on device vectors') > 0, device_name(dev)//': a reconstructor on the host '// &
                &'backend hands out no operator on device vectors: '//rec%message())
            call rec%kill()
        else
            call rec%new(R_N, params=parameters(l_mlx=.false.))
            call assert_true(index(rec%message(), 'new: refused: '//FFTW_MISSING) > 0, device_name(dev)// &
                &': reconstructor_pcg%new on the host backend is refused only for want of FFTW: '//rec%message())
            call rec%kill()
        endif
        call assert_int(live0, mlx_live_count(), device_name(dev)//': a reconstructor on the host backend makes no '// &
            &'device object')
    end subroutine test_reconstructor_pcg

    ! ---- the Cartesian calculator --------------------------------------------------------------------------------

    ! a Cartesian calculator of the small box on the backend l_mlx names; full also sets both references (the
    ! device cubes, or the host's); nbad counts what was refused
    subroutine small_cartft( calc, full, nbad, l_mlx )
        type(cartft_calc), intent(inout) :: calc
        logical,           intent(in)    :: full, l_mlx
        integer,           intent(inout) :: nbad
        real(real32) :: vol(CF_N, CF_N, CF_N)
        call calc%new(1, CF_N, 2, params=parameters(l_mlx=l_mlx))
        if( len(calc%message()) > 0 ) nbad = nbad + 1
        if( .not. full ) return
        vol = 1._real32
        call calc%set_ref(1, .true., vol)
        call calc%set_ref(1, .false., vol)
        if( len(calc%message()) > 0 ) nbad = nbad + 1
    end subroutine small_cartft

    subroutine test_cartft( dev )
        integer, intent(in) :: dev
        type(cartft_calc)       :: calc
        type(cartft_pose_opt)   :: opt
        type(cartft_pose_batch) :: batch
        complex(real32)         :: obs(-CF_N/2:CF_N/2, -CF_N/2:CF_N/2)
        real(real32)            :: ctf(-CF_N/2:CF_N/2, -CF_N/2:CF_N/2)
        real(real64)            :: f, g(5), h(5, 5), kern(2), eye(3, 3)
        integer                 :: live0, nbad, i
        integer(int64)          :: mem0, mem1
        logical                 :: l_fused
        write(*,'(a)') 'test_cartft'
        eye = reshape([1._real64, 0._real64, 0._real64, 0._real64, 1._real64, 0._real64, 0._real64, 0._real64, 1._real64], &
              &[3, 3])
        nbad  = 0
        live0 = mlx_live_count()
        call small_cartft(calc, .true., nbad, .true.)
        call assert_true(mlx_live_count() > live0, device_name(dev)//': a Cartesian calculator with references holds '// &
            &'device arrays')
        call calc%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': cartft_calc%kill releases them')
        call mlx_synchronize()
        mem0 = mlx_active_memory()
        do i = 1, NCYCLES
            call small_cartft(calc, mod(i, FULL_EVERY) == 0, nbad, .true.)
            call calc%kill()
        end do
        call mlx_synchronize()
        mem1 = mlx_active_memory()
        call assert_int(0, nbad, device_name(dev)//': cartft_calc: every cycle was carried out')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': cartft_calc: 1,000 cycles of new and kill leave '// &
            &'the live handles as they were')
        call assert_true(mem1 == mem0, device_name(dev)//': cartft_calc: 1,000 cycles of new and kill leave the active '// &
            &'memory as it was')
        ! the host backend: the same cycles and a transaction of the optimizer, which holds no device state, without
        ! a device object from new to kill; a build without FFTW refuses it at new, and the optimizer evaluates nothing
        call opt%new(CF_N, CF_N, 1._real32, 10._real32)
        batch%iptcl  = [1]
        batch%state  = [1]
        batch%iseven = [.true.]
        batch%rotmat = reshape([1._real64, 0._real64, 0._real64, 0._real64, 1._real64, 0._real64, 0._real64, 0._real64, &
                       &1._real64], [3, 3, 1])
        batch%shift  = reshape([0._real64, 0._real64], [2, 1])
        if( fftw_available() )then
            nbad = 0
            call small_cartft(calc, .true., nbad, .false.)
            call assert_true(.not. allocated(calc%ws), device_name(dev)//': a Cartesian calculator on the host backend '// &
                &'has no device state')
            obs = (1._real32, 0._real32)
            ctf = 1._real32
            call calc%set_ptcl(1, obs, ctf, [1, CF_N / 2 - 1])
            call opt%refine_pose_batch(calc, batch)
            call assert_true(len(opt%message()) == 0 .and. batch%passes(1) > 0, device_name(dev)//': cartft_pose_opt '// &
                &'evaluates on the host calculator: '//opt%message())
            call calc%kill()
            do i = 1, NCYCLES
                call small_cartft(calc, mod(i, FULL_EVERY) == 0, nbad, .false.)
                call calc%kill()
            end do
            call assert_int(0, nbad, device_name(dev)//': cartft_calc on the host backend: every cycle was carried out')
        else
            call calc%new(1, CF_N, 2, params=parameters(l_mlx=.false.))
            call assert_true(index(calc%message(), FFTW_MISSING) > 0, device_name(dev)//': cartft_calc%new on the host '// &
                &'backend is refused only for want of FFTW')
            call assert_true(.not. allocated(calc%ws), device_name(dev)//': a refused Cartesian calculator has no '// &
                &'device state')
            call opt%refine_pose_batch(calc, batch)
            call assert_true(batch%passes(1) == 0, device_name(dev)//': cartft_pose_opt evaluates nothing on a '// &
                &'refused calculator')
        endif
        call assert_int(live0, mlx_live_count(), device_name(dev)//': a Cartesian calculator on the host backend and '// &
            &'its optimizer make no device object')
        ! the fused form's kernel objects are the calculator's too: kill releases them with the rest (where MLX
        ! builds the kernel)
        l_fused = cartft_kernel_source_available()
        if( dev == MLX_DEVICES%gpu .and. .not. l_fused ) write(*,'(a)') 'SKIP: MLX refuses the fused form''s kernel '//&
            &'here: the fused pose evaluation'
        if( dev == MLX_DEVICES%gpu .and. l_fused )then
            call small_cartft(calc, .true., nbad, .true.)
            call calc%set_eval_form(CARTFT_FORMS%fused)
            obs = (1._real32, 0._real32)
            ctf = 1._real32
            call calc%set_ptcl(1, obs, ctf, [1, CF_N / 2 - 1])
            call calc%set_ptcl(2, obs, ctf, [1, CF_N / 2 - 1])
            call calc%pose_normal_terms(1, .true., 1, eye, [0._real64, 0._real64], f, g, h)
            kern = calc%eval_kernels()
            call assert_true(len(calc%message()) == 0 .and. kern(1) >= 1._real64, device_name(dev)//': the fused '// &
                &'form evaluates with a kernel object of its own: '//calc%message())
            call calc%kill()
            call assert_int(live0, mlx_live_count(), device_name(dev)//': cartft_calc%kill releases the fused kernel '// &
                &'objects')
        endif
        ! a device state of another type is refused with a message, and kill still releases it
        call small_cartft(calc, .false., nbad, .true.)
        call calc%ws%kill()
        deallocate(calc%ws)
        allocate(work_stranger :: calc%ws)
        call calc%set_ref(1, .true., reshape([(1._real32, i = 1, CF_N**3)], [CF_N, CF_N, CF_N]))
        call assert_true(index(calc%message(), 'not a cartft_workspace') > 0, device_name(dev)//': a Cartesian '// &
            &'calculator whose device state has another type refuses with a message')
        call calc%kill()
        call assert_int(live0, mlx_live_count(), device_name(dev)//': cartft_calc%kill releases a device state of any '// &
            &'type')
    end subroutine test_cartft

    ! ---- the gridding reconstructor ------------------------------------------------------------------------------

    ! one prepared plane of box n with data on its half, the identity orientation and point group
    subroutine small_plane( n, fpl, o, se )
        integer,           intent(in)  :: n
        type(fplane_type), intent(out) :: fpl
        type(ori),         intent(out) :: o
        type(sym),         intent(out) :: se
        allocate(fpl%cmplx_plane(-n / 2:n / 2, -n / 2:0), fpl%ctfsq_plane(-n / 2:n / 2, -n / 2:0))
        fpl%cmplx_plane = (0.5_real32, -0.25_real32)
        fpl%ctfsq_plane = 0.75_real32
        fpl%nyq         = n / 2
        fpl%frlims(1, :) = [-n, n]
        fpl%frlims(2, :) = [-n, n - 2]
        o%rmat = 0._real32
        o%rmat(1, 1) = 1._real32
        o%rmat(2, 2) = 1._real32
        o%rmat(3, 3) = 1._real32
        se%nsym  = 1
        se%rmats = reshape(o%rmat, [3, 3, 1])
    end subroutine small_plane

    ! a reconstructor's cycles of new_accumulator, one insertion, compress_exp and kill on both backends, and its
    ! refusals
    subroutine test_reconstructor( dev )
        integer, intent(in) :: dev
        type(reconstructor)          :: rec
        type(fplane_type)            :: fpl, other
        type(ori)                    :: o, bad
        type(sym)                    :: se
        complex(real32), allocatable :: cmat(:,:,:)
        real(real32),    allocatable :: rho(:,:,:)
        integer                      :: live0, i, nbad, ib
        integer(int64)               :: mem0, mem1
        logical                      :: l_mlx
        write(*,'(a)') 'test_reconstructor'
        call small_plane(G_N, fpl, o, se)
        do ib = 1, 2
            l_mlx = ib == 1
            nbad  = 0
            call mlx_synchronize()
            live0 = mlx_live_count()
            mem0  = mlx_active_memory()
            do i = 1, GCYCLES
                call rec%new_accumulator(parameters(box=G_N, l_mlx=l_mlx), expand=.true.)
                call rec%insert_plane_oversamp(se, o, fpl, w=1._real32)
                call rec%compress_exp()
                call rec%get_cmat_rho(cmat, rho)
                if( len(rec%message()) > 0 .or. size(cmat) /= (G_N / 2 + 1) * G_N**2 ) nbad = nbad + 1
                if( l_mlx .and. i == 1 ) call assert_true(mlx_live_count() > live0, device_name(dev)// &
                    &': a reconstructor on MLX holds device arrays')
                if( .not. l_mlx .and. i == 1 ) call assert_int(live0, mlx_live_count(), device_name(dev)// &
                    &': a reconstructor on the host backend makes no device object')
                call rec%kill()
            end do
            call mlx_synchronize()
            mem1 = mlx_active_memory()
            call assert_int(0, nbad, device_name(dev)//': reconstructor: every cycle was carried out on the '// &
                &trim(merge('MLX ', 'host', l_mlx))//' backend')
            call assert_int(live0, mlx_live_count(), device_name(dev)//': reconstructor: 100 cycles of '// &
                &'new_accumulator and kill leave the live handles as they were')
            call assert_true(mem1 == mem0, device_name(dev)//': reconstructor: 100 cycles leave the active memory '// &
                &'as it was')
        end do
        ! a batch before new_accumulator
        call rec%insert_plane_oversamp(se, o, fpl)
        call assert_true(index(rec%message(), 'no accumulators') > 0, device_name(dev)//': reconstructor: a '// &
            &'plane before new_accumulator is refused: '//rec%message())
        ! an odd box
        call rec%new_accumulator(parameters(box=G_N + 1), expand=.true.)
        call assert_true(index(rec%message(), 'the box is even') > 0, device_name(dev)//': reconstructor: an odd '// &
            &'box is refused: '//rec%message())
        call rec%kill()
        ! rows that are not a rotation's, a plane of another box
        call rec%new_accumulator(parameters(box=G_N), expand=.true.)
        bad = o
        bad%rmat(1, 1) = 1.1_real32
        call rec%insert_plane_oversamp(se, bad, fpl)
        call assert_true(index(rec%message(), 'not a rotation') > 0, device_name(dev)//': reconstructor: rows '// &
            &'that are not a rotation''s are refused: '//rec%message())
        call small_plane(2 * G_N, other, bad, se)
        call rec%insert_plane_oversamp(se, o, other)
        call assert_true(index(rec%message(), 'another box') > 0, device_name(dev)//': reconstructor: a plane of '// &
            &'another box is refused: '//rec%message())
        call rec%kill()
    end subroutine test_reconstructor

    ! ---- the polar continuous solve -----------------------------------------------------------------------------

    ! the sections and the searches on the MLX backend's calculators: 1,000 cycles of new and kill leave the live handles
    ! (they hold no device object), the host cut refuses a Cartesian calculator whose references are on the device, and
    ! the refusals of a calculator that does not exist, a prior without a positive variance, an empty batch and a batch
    ! of another solve
    subroutine test_polar_cont( dev )
        integer, intent(in) :: dev
        type(polarft_calc),     target :: pftc, none
        type(cartft_calc),      target :: cftc
        type(polarft_cont_calc)        :: cont
        type(pftc_shsrch_grad)         :: srch
        type(polar_cont_solve_batch)   :: batch
        complex(real32)                :: sect(C_PFTSZ, C_NK), dsect(C_PFTSZ, C_NK, 2)
        real(real32)                   :: lims(3, 2)
        real(real64)                   :: eye(3, 3)
        character(len=:), allocatable  :: msg
        integer                        :: live0, nbad, i
        write(*,'(a)') 'test_polar_cont'
        eye = reshape([1._real64, 0._real64, 0._real64, 0._real64, 1._real64, 0._real64, 0._real64, 0._real64, 1._real64], &
              &[3, 3])
        lims(:, 1) = [-1._real32, -1._real32, 1._real32]
        lims(:, 2) = [1._real32, 1._real32, real(2 * C_PFTSZ, real32)]
        nbad = 0
        call small_cartft(cftc, .true., nbad, .true.)
        call pftc%new(parameters(pftsz=C_PFTSZ, box=CF_N, l_mlx=.true.), 1, [1, 1], [1, C_NK])
        call pftc%new_grad_work()
        msg = pftc%message()
        if( .not. fftw_available() )then
            call assert_true(index(msg, 'need FFTW') > 0, device_name(dev)//': the continuous evaluators without '// &
                &'FFTW are refused: '//msg)
            call pftc%kill()
            call cftc%kill()
            return
        endif
        call assert_true(nbad == 0 .and. len(msg) == 0, device_name(dev)//': the continuous evaluators are set up on '// &
            &'the MLX backend''s calculator: '//msg)
        live0 = mlx_live_count()
        do i = 1, NCYCLES
            call cont%new(pftc, cftc)
            call cont%kill()
            call srch%new_joint(pftc, lims, 10)
            call srch%kill()
        end do
        call assert_int(live0, mlx_live_count(), device_name(dev)//': 1,000 cycles of polarft_cont_calc and '// &
            &'pftc_shsrch_grad leave the live handles as they were')
        call cont%new(pftc, cftc)
        call cont%set_view_ref(1, .true., eye)
        call cont%cut_section(1, [0._real64, 0._real64], sect, dsect)
        msg = cont%message()
        call assert_true(index(msg, 'reference is absent on the host') > 0, device_name(dev)//': the host cut refuses '// &
            &'a Cartesian calculator whose references are on the device: '//msg)
        call cont%new(none, cftc)
        msg = cont%message()
        call assert_true(index(msg, 'does not exist') > 0, device_name(dev)//': polarft_cont_calc refuses a polar '// &
            &'calculator that does not exist: '//msg)
        call srch%new_joint(none, lims, 10)
        msg = srch%message()
        call assert_true(index(msg, 'does not exist') > 0, device_name(dev)//': pftc_shsrch_grad refuses a polar '// &
            &'calculator that does not exist: '//msg)
        call srch%new_joint(pftc, lims, 10)
        call srch%set_shift_prior(0._real32, 1._real32)
        msg = srch%message()
        call assert_true(index(msg, 'positive variance') > 0, device_name(dev)//': a prior without a positive '// &
            &'variance is refused: '//msg)
        call srch%minimize_joint_batch(batch, 1)
        msg = srch%message()
        call assert_true(index(msg, 'needs a team and its entries') > 0, device_name(dev)//': an empty batch is '// &
            &'refused: '//msg)
        call srch%minimize_batch(batch, 1)
        msg = srch%message()
        call assert_true(index(msg, 'not of the solve') > 0, device_name(dev)//': a batch of another solve is '// &
            &'refused: '//msg)
        call srch%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
    end subroutine test_polar_cont

    ! the device rounds of the continuous evaluations: after the resident data is made, 200 rounds of the joint and of
    ! the view solve leave the live handles as they were, and the teardown of the calculators returns them to what they
    ! were before; the Cartesian references stay with the Cartesian calculator
    subroutine test_polar_cont_device( dev )
        integer, intent(in) :: dev
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc)             :: cont
        type(polar_cont_round)              :: rnd
        type(polar_cont_terms), allocatable :: t(:)
        integer                             :: live0, live1, i, solve
        write(*,'(a)') 'test_polar_cont_device'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous device lifecycle fixtures need FFTW'
            return
        endif
        do solve = POLAR_CONT_SOLVES%joint, POLAR_CONT_SOLVES%view
            live0 = mlx_live_count()
            fx = polar_cont_small_fixture(prob, solve, 1)
            call polar_cont_device_calcs(fx, pftc, cftc, cont)
            call polar_cont_round_terms(fx, pftc, cont, rnd, t)
            live1 = mlx_live_count()
            do i = 1, 200
                call polar_cont_round_terms(fx, pftc, cont, rnd, t)
            end do
            call assert_int(live1, mlx_live_count(), device_name(dev)//': 200 device rounds of the '// &
                &merge('joint', 'view ', solve == POLAR_CONT_SOLVES%joint)//' solve leave the live handles as they were')
            call cont%kill()
            call pftc%kill()
            call cftc%kill()
            call prob%kill()
            call assert_int(live0, mlx_live_count(), device_name(dev)//': the calculators of the '// &
                &merge('joint', 'view ', solve == POLAR_CONT_SOLVES%joint)//' rounds release every handle')
        end do
    end subroutine test_polar_cont_device

    ! the connected chain on the tiny fixture: on the CPU route 20 cycles of new and kill and two of an iteration
    ! make no device object; on the GPU, with the MLX backend's calculators, 20 cycles of new and kill and two of an
    ! iteration leave the live handles as they were; a stage before new is refused
    subroutine test_hybrid_cycle( dev )
        integer, intent(in) :: dev
        type(hybrid_fixture), target :: fx
        type(hybrid_cycle)           :: hc
        integer                      :: live0, i, nbad
        logical                      :: l_gpu
        write(*,'(a)') 'test_hybrid_cycle'
        call hc%iterate()
        call assert_true(index(hc%message(), 'no chain (new)') > 0, device_name(dev)//': hybrid_cycle refuses a '// &
            &'stage before new: '//hc%message())
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the chain''s host routes need FFTW'
            return
        endif
        call hybrid_fixture_make(HYBRID_TINY, fx)
        l_gpu = dev == MLX_DEVICES%gpu
        nbad  = 0
        live0 = mlx_live_count()
        do i = 1, 20
            call hc%new(hybrid_cycle_spec(l_gpu=l_gpu), fx)
            if( len(hc%message()) > 0 ) nbad = nbad + 1
            if( i > 18 ) call hc%iterate()
            if( len(hc%message()) > 0 ) nbad = nbad + 1
            call hc%kill()
        end do
        call assert_int(0, nbad, device_name(dev)//': hybrid_cycle: every cycle was carried out')
        call assert_int(live0, mlx_live_count(), device_name(dev)//': hybrid_cycle ('//trim(merge('gpu', 'cpu', &
            &l_gpu))//' route): 20 cycles of new and kill, two with an iteration, leave the live handles as they were')
    end subroutine test_hybrid_cycle

end module mlxf_toy_seam_tester
