!@descr: tests of the toy gridding reconstructor and its driver calc_3Drec against the gridding oracle, per form and device
! Sub-suites: reconstructor (the oracle's three planes at n = 8, a fixture of exact ties, the stored half and the
! correction on the oracle's accumulators, the adjoint identity at n = 8), reconstructor_n16 (64 seeded planes with
! weights, both halves and a twofold axis, in several batches; the driver; the adjoint at n = 16),
! reconstructor_host (the host route: the same gates, its team, its table) and oracle_gridding (the oracle's 13
! checks). Errors: a voxel's |toy - reference| over the sum of the |terms| of its deposits (the numerator) or over the
! reference (the density), the largest over the voxels with terms; the gates are POLAR_ROW_FACTOR times the errors
! frozen on seed 1 (REC_INS_TOLERANCES), and an unfrozen row runs seed 1 only.
module mlxf_toy_reconstructor_tester
use, intrinsic :: iso_fortran_env,    only: real32, real64
use mlxf,                             only: mlx_set_default_device, mlx_default_device, MLX_DEVICES
use mlxf_test_defs,                   only: POLAR_ROW_FACTOR, REC_INS_TOLERANCES, REC_RHO_FLOOR, REC_DATA_TINY, &
                                            FIXTURE_COORD_FMA, FIXTURE_COORD_TWO, RH_BOX, RH_NPTCLS, REC_FORMS, &
                                            REC_PULL_TILE, parameters, probe_case, fplane_type, ori, sym, builder, &
                                            rec_partial, rec_ins_tolerance, slab_layout
use mlxf_toy_reconstructor,           only: reconstructor
use mlxf_toy_reconstructor_workspace, only: pull_kernels_build
use mlxf_toy_matcher_3drec,           only: calc_3Drec
use mlxf_reconstructor_host_fixture,  only: make_reconstructor_host_builder, make_slab_batch, &
                                            write_reconstructor_host_table
use mlxf_oracle_insert_fixture,       only: oracle_case, seeded_case, oracle_insert, symmetric_case, twofold_axis, &
                                            pack_planes, case_subset, insert_reference, lattice_shape
use mlxf_oracle_gridding,             only: oracle_grid_plane, oracle_grid_lattice, oracle_grid_correct, &
                                            oracle_grid_selfcheck
use mlxf_oracle_projection,           only: oracle_proj_matrix
use mlxf_test_utils,                  only: assert_true, assert_int, test_devices, device_name, judge_error, &
                                            family_seeds, bits_equal
use mlxf_test_random,                 only: set_fixed_seed, seeded_random
use mlxf_test_reduce,                 only: nan_maxval
implicit none
private

public :: run_all_reconstructor_tests, run_all_reconstructor_n16_tests, run_all_reconstructor_host_tests
public :: run_all_oracle_gridding_tests

! the fixtures: the oracle's box, the seeded box and its planes, the planes of the adjoint at n = 8, the batch of
! the several-batch insertion, the team of the host route's check
integer,      parameter :: N8               = 8
integer,      parameter :: N16              = 16
integer,      parameter :: NP16             = 64
integer,      parameter :: NP_ADJ8          = 12
integer,      parameter :: BATCH16          = 7
integer,      parameter :: NTEAM            = 4
! the teams of the host route's batch insertion held to the plane-by-plane loop (the environment's thread limit
! caps a team, not the slab rule's), the team of the reversed batch (the rule gives it slabs at n = 16), the planes
! of a slab rule's batch
integer,      parameter :: SLAB_TEAMS(6)    = [1, 2, 3, 4, 10, 30]
integer,      parameter :: REVERSE_TEAM     = 4
integer,      parameter :: NP_SLAB          = 8
! the seed streams of the fixtures beside the planes': the adjoint's volume
integer,      parameter :: ADJ_SEED         = 900
! a density within this factor of a floor is counted, not judged
real(real64), parameter :: FLOOR_MARGIN     = 1.e-3_real64
! the oracle's floor under which a compressed voxel counts as nothing (SIMPLE's TINY)
real(real64), parameter :: COMPRESS_FLOOR   = real(REC_DATA_TINY, real64)
! the correction from single-precision inputs: a quotient's rounding and its inputs' (four float32 units)
real(real64), parameter :: CORRECT_ROUNDING = 4._real64 * real(epsilon(1._real32), real64)

! what a run of the toy needs: its backend, the point group, the planes and orientations, the half inserted, the
! batch size (0: one batch through the driver's entry), the host team
type :: ins_setup
    logical                        :: l_mlx = .true.
    integer                        :: n     = 0
    integer                        :: half  = 0
    integer                        :: batch = 0
    integer                        :: nthr  = 1
    integer                        :: form  = REC_FORMS%auto
    logical                        :: refuse = .false.
    integer                        :: tile(3)
    type(sym)                      :: se
    type(ori),         allocatable :: os(:)
    type(fplane_type), allocatable :: fpls(:)
end type ins_setup

! a case of the slab rule: the box, the kind of batch (make_slab_batch), the team, and the slabs and the axis the
! rule gives (0: plane by plane), derived from SIMPLE's estimate with a margin of at least 5 % (the cases' comment)
type :: slab_case
    integer          :: box  = 0
    character(len=7) :: kind = ''
    integer          :: team = 0
    integer          :: nsl  = 0
    integer          :: ax   = 0
end type slab_case

! at box b the second and third index have n = b + 5 layers and the rule takes s = min(n/3, 2 team) slabs of
! t = n/s; a normal at sine q to an axis puts min(1, 2t/(pi b q/2)) of its plane into the heaviest slab, and the
! batch takes the loop where the mean over its planes on the lighter axis times the team exceeds 1.5
type(slab_case), parameter :: SLAB_CASES(19) = [ &
    &slab_case(16, 'top', 1, 0, 0), slab_case(16, 'top', 2, 4, 2), slab_case(16, 'top', 3, 6, 2), &
    &slab_case(16, 'top', 4, 7, 2), slab_case(16, 'top', 10, 0, 0), slab_case(16, 'top', 30, 0, 0), &
    &slab_case(16, 'side', 2, 4, 3), slab_case(16, 'side', 3, 6, 3), slab_case(16, 'side', 4, 7, 3), &
    &slab_case(16, 'side', 10, 0, 0), slab_case(16, 'side', 30, 0, 0), slab_case(16, 'cross', 2, 4, 3), &
    &slab_case(16, 'cross', 3, 0, 0), slab_case(16, 'cross', 4, 0, 0), slab_case(8, 'cross30', 2, 0, 0), &
    &slab_case(32, 'top', 10, 12, 2), slab_case(32, 'side', 10, 12, 3), slab_case(96, 'top', 30, 33, 2), &
    &slab_case(96, 'side', 30, 33, 3)]

! a run's expanded grids, flat: the numerator and the density
type :: grid_pair
    complex(real32), allocatable :: gnum(:)
    real(real32),    allocatable :: gdens(:)
end type grid_pair

! a form and device: its label in messages, its backend, its coordinate rule, the label of the rows it is judged
! by (blank: its own) and its form of the insertion on the device
type :: form_dev
    character(len=9) :: label  = ''
    logical          :: l_mlx  = .true.
    integer          :: dev    = 0
    integer          :: rule   = FIXTURE_COORD_TWO
    character(len=9) :: rowlab = ''
    integer          :: form   = REC_FORMS%auto
end type form_dev

contains

    ! ---- the entries -------------------------------------------------------------------------------------------

    subroutine run_all_reconstructor_tests
        type(form_dev), allocatable :: fds(:)
        integer                     :: i, original
        write(*,'(a)') '**** running all reconstructor tests ****'
        original = mlx_default_device()
        fds = graph_forms()
        do i = 1, size(fds)
            call mlx_set_default_device(fds(i)%dev)
            call test_oracle_planes(fds(i))
            call test_ties(fds(i))
            call test_adjoint(fds(i), N8)
        end do
        do i = 1, size(fds)
            if( fds(i)%dev /= MLX_DEVICES%gpu .or. fds(i)%form /= REC_FORMS%graph ) cycle
            call mlx_set_default_device(fds(i)%dev)
            call test_pull_refusal(fds(i)%dev)
        end do
        call mlx_set_default_device(original)
        call test_compress_on_oracle
    end subroutine run_all_reconstructor_tests

    subroutine run_all_reconstructor_n16_tests
        type(form_dev), allocatable :: fds(:)
        integer                     :: i, original
        write(*,'(a)') '**** running all reconstructor_n16 tests ****'
        original = mlx_default_device()
        fds = graph_forms()
        do i = 1, size(fds)
            call mlx_set_default_device(fds(i)%dev)
            call test_seeded(fds(i))
            if( fds(i)%form /= REC_FORMS%pull ) call test_driver(fds(i))
            if( fds(i)%form == REC_FORMS%pull ) call test_batch_split(fds(i))
            call test_adjoint(fds(i), N16)
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_reconstructor_n16_tests

    subroutine run_all_reconstructor_host_tests
        type(form_dev) :: fd
        write(*,'(a)') '**** running all reconstructor_host tests ****'
        fd = form_dev('host', .false., mlx_default_device(), FIXTURE_COORD_FMA)
        call test_oracle_planes(fd)
        call test_ties(fd)
        call test_seeded(fd)
        call test_driver(fd)
        call test_adjoint(fd, N8)
        call test_host_team
        call test_host_slabs
        call test_slab_worker
        call test_slab_rule
        call test_host_table
    end subroutine run_all_reconstructor_host_tests

    subroutine run_all_oracle_gridding_tests
        character(len=:), allocatable :: labels(:)
        real(real64),     allocatable :: errors(:), limits(:)
        integer                       :: i
        write(*,'(a)') '**** running all oracle_gridding tests ****'
        write(*,'(a)') 'test_oracle_grid_selfcheck'
        call oracle_grid_selfcheck(labels, errors, limits)
        call assert_int(13, size(labels), 'the gridding oracle runs its 13 self-checks')
        do i = 1, size(labels)
            call assert_true(errors(i) <= limits(i), 'the gridding oracle''s check '//trim(labels(i))// &
                &' lies within its limit')
        end do
    end subroutine run_all_oracle_gridding_tests

    ! the graph form on every device the session tests, and the pull on the GPU
    function graph_forms() result(fds)
        type(form_dev), allocatable :: fds(:)
        integer,        allocatable :: devs(:)
        integer                     :: i
        call test_devices(devs)
        allocate(fds(size(devs)))
        do i = 1, size(devs)
            fds(i) = form_dev('graph '//device_name(devs(i)), .true., devs(i), FIXTURE_COORD_TWO, '', REC_FORMS%graph)
        end do
        do i = 1, size(devs)
            if( devs(i) /= MLX_DEVICES%gpu ) cycle
            ! the pull where MLX builds its kernels
            if( .not. pull_kernels_build() )then
                write(*,'(a)') 'SKIP: MLX refuses the fused form''s kernel here: the pull'
                cycle
            endif
            fds = [fds, form_dev('pull gpu', .true., devs(i), FIXTURE_COORD_FMA, 'graph gpu', REC_FORMS%pull)]
        end do
    end function graph_forms

    ! the label of the rows a form is judged by: the pull on the GPU by the graph form's frozen rows of the GPU
    function rl( fd ) result(lab)
        type(form_dev), intent(in) :: fd
        character(len=:), allocatable :: lab
        lab = trim(fd%label)
        if( len_trim(fd%rowlab) > 0 ) lab = trim(fd%rowlab)
    end function rl

    ! ---- the toy and the measures ------------------------------------------------------------------------------

    ! the setup of a case's planes under the operators smats (one identity when absent) on a form, every plane in
    ! the half eo when halves is false, else alternate halves (plane i in half mod(i, 2)); the reference case of the
    ! copies, in the order plane, then copy
    subroutine setup_of( cs, fd, halves, st, cc )
        type(probe_case), intent(in)  :: cs
        type(form_dev),   intent(in)  :: fd
        logical,          intent(in)  :: halves
        type(ins_setup),  intent(out) :: st
        type(probe_case), intent(out) :: cc
        real(real32), allocatable :: smats(:,:,:)
        integer,      allocatable :: firsts(:)
        integer                   :: i, ns, np
        if( halves )then
            smats = twofold_axis()
        else
            allocate(smats(3, 3, 1))
            smats = 0._real32
            smats(1, 1, 1) = 1._real32
            smats(2, 2, 1) = 1._real32
            smats(3, 3, 1) = 1._real32
        endif
        ns = size(smats, 3)
        np = size(cs%omega)
        cc = symmetric_case(cs, smats)
        firsts = [(1 + ns * (i - 1), i = 1, np)]
        st%fpls     = pack_planes(case_subset(cc, firsts))
        st%se%nsym  = ns
        st%se%rmats = smats
        st%n        = cs%n
        st%l_mlx    = fd%l_mlx
        st%form     = fd%form
        st%tile     = REC_PULL_TILE
        allocate(st%os(np))
        do i = 1, np
            st%os(i)%rmat  = cs%rot(:, :, i)
            st%os(i)%state = 1
            st%os(i)%eo    = 0
            if( halves ) st%os(i)%eo = mod(i, 2)
            st%os(i)%w     = cs%omega(i)
        end do
    end subroutine setup_of

    ! the copies of the case cc (from setup_of) whose plane is in half eo
    function half_case( cc, st, eo ) result(ch)
        type(probe_case), intent(in) :: cc
        type(ins_setup),  intent(in) :: st
        integer,          intent(in) :: eo
        type(probe_case)     :: ch
        integer, allocatable :: idx(:)
        integer              :: i, s, ns
        ns = st%se%nsym
        allocate(idx(0))
        do i = 1, size(st%os)
            if( st%os(i)%eo /= eo ) cycle
            do s = 1, ns
                idx = [idx, s + ns * (i - 1)]
            end do
        end do
        ch = case_subset(cc, idx)
    end function half_case

    ! the toy's expanded grids of half st%half, flat, inserted in batches of st%batch planes through
    ! insert_planes_batch (the first plane of each batch through insert_plane_oversamp) or in one batch; rec is
    ! left holding them; slabs, the slabs and the axis of the last batch (0: plane by plane)
    subroutine run_toy( st, rec, gnum, gdens, slabs )
        type(ins_setup),              intent(in)    :: st
        type(reconstructor),          intent(inout) :: rec
        complex(real32), allocatable, intent(out)   :: gnum(:)
        real(real32),    allocatable, intent(out)   :: gdens(:)
        integer, optional,            intent(out)   :: slabs(2)
        complex(real32), allocatable :: c3(:,:,:)
        real(real32),    allocatable :: d3(:,:,:)
        integer,         allocatable :: idx(:)
        integer                      :: i, b0, b1, nb, sl(2)
        sl = 0
        call rec%new_accumulator(parameters(box=st%n, nthr=st%nthr, l_mlx=st%l_mlx), expand=.true.)
        if( st%l_mlx ) call rec%set_insert_form(st%form, tile=st%tile, refuse=st%refuse)
        idx = pack([(i, i = 1, size(st%os))], st%os(:)%eo == st%half)
        nb  = size(idx)
        if( st%batch <= 0 )then
            call rec%insert_planes_batch(st%se, st%os(idx), st%fpls(idx), st%os(idx)%w, nslabs=sl(1), axis=sl(2))
        else
            do b0 = 1, nb, st%batch
                b1 = min(nb, b0 + st%batch - 1)
                call rec%insert_plane_oversamp(st%se, st%os(idx(b0)), st%fpls(idx(b0)), w=st%os(idx(b0))%w)
                if( b1 > b0 ) call rec%insert_planes_batch(st%se, st%os(idx(b0+1:b1)), st%fpls(idx(b0+1:b1)), &
                    &st%os(idx(b0+1:b1))%w, nslabs=sl(1), axis=sl(2))
            end do
        endif
        if( present(slabs) ) slabs = sl
        call rec%get_exp(c3, d3)
        gnum  = reshape(c3, [size(c3)])
        gdens = reshape(d3, [size(d3)])
    end subroutine run_toy

    ! the numerator's and the density's largest error against a reference (over the sum of |terms| scale and over
    ! the reference density), and the voxels that hold a toy deposit where the reference has none
    function grid_errors( gnum, gdens, rnum, rdens, scale ) result(e)
        complex(real32), intent(in) :: gnum(:)
        real(real32),    intent(in) :: gdens(:)
        complex(real64), intent(in) :: rnum(:)
        real(real64),    intent(in) :: rdens(:), scale(:)
        real(real64) :: e(3)
        e(1) = nan_maxval(merge(abs(cmplx(gnum, kind=real64) - rnum) / max(scale, tiny(1._real64)), 0._real64, &
            &scale > 0._real64))
        e(2) = nan_maxval(merge(abs(real(gdens, real64) - rdens) / max(rdens, tiny(1._real64)), 0._real64, &
            &rdens > 0._real64))
        e(3) = real(count((.not. (scale > 0._real64) .and. abs(gnum) > 0._real32) .or. &
            &(.not. (rdens > 0._real64) .and. abs(gdens) > 0._real32)), real64)
    end function grid_errors

    ! the frozen tolerance of a row (zero when it has none)
    function row_tol( name ) result(t)
        character(len=*), intent(in) :: name
        type(rec_ins_tolerance) :: t
        integer                 :: k
        t = rec_ins_tolerance(name, 0._real64, 0._real64)
        do k = 1, size(REC_INS_TOLERANCES)
            if( trim(REC_INS_TOLERANCES(k)%name) == trim(name) ) t = REC_INS_TOLERANCES(k)
        end do
    end function row_tol

    ! an error judged against its row: printed; within POLAR_ROW_FACTOR times the frozen error, which lies under the
    ! ceiling; a row not frozen fails (its seed-1 error is the calibration's record)
    subroutine judge_row( err, row, what, seed )
        real(real64),     intent(in) :: err
        character(len=*), intent(in) :: row, what
        integer,          intent(in) :: seed
        type(rec_ins_tolerance) :: t
        t = row_tol(row)
        call judge_error(err, POLAR_ROW_FACTOR * t%frozen, trim(row)//' '//what, 'float32', seed)
        call assert_true(t%frozen > 0._real64 .and. POLAR_ROW_FACTOR * t%frozen <= t%ceiling, 'row '//trim(row)// &
            &' is frozen and its gate lies under its ceiling')
    end subroutine judge_row

    ! whether every row of the small fixtures (T1, T2, T5, T6) of a form's prefix is frozen (else only the
    ! calibration seed runs)
    logical function rows_frozen( prefix )
        character(len=*), intent(in) :: prefix
        integer :: k
        rows_frozen = .true.
        do k = 1, size(REC_INS_TOLERANCES)
            if( index(REC_INS_TOLERANCES(k)%name, trim(prefix)) == 0 ) cycle
            if( index('T1 T2 T5 T6', REC_INS_TOLERANCES(k)%name(1:2)) == 0 ) cycle
            if( .not. (REC_INS_TOLERANCES(k)%frozen > 0._real64) ) rows_frozen = .false.
        end do
    end function rows_frozen

    ! T1, T2 and the stray deposits of a half's grids against the oracle and the form's reference
    subroutine judge_grids( fd, cs_half, g, what, seed )
        type(form_dev),   intent(in) :: fd
        type(probe_case), intent(in) :: cs_half
        type(grid_pair),  intent(in) :: g
        character(len=*), intent(in) :: what
        integer,          intent(in) :: seed
        complex(real64), allocatable :: onum(:), rnum(:)
        real(real64),    allocatable :: odens(:), scale(:), rdens(:)
        real(real64)                 :: e(3)
        call oracle_insert(cs_half, onum, odens, scale)
        call assert_int(size(onum), size(g%gnum), trim(fd%label)//' '//what//': the grids have the oracle''s shape')
        if( size(onum) /= size(g%gnum) ) return
        e = grid_errors(g%gnum, g%gdens, onum, odens, scale)
        call judge_row(e(1), 'T1 '//rl(fd)//' num', what, seed)
        call judge_row(e(2), 'T1 '//rl(fd)//' dens', what, seed)
        call assert_true(e(3) < 0.5_real64, trim(fd%label)//' '//what//': no deposit where the oracle has none')
        call insert_reference(cs_half, fd%rule, rnum, rdens)
        e = grid_errors(g%gnum, g%gdens, rnum, rdens, scale)
        call judge_row(e(1), 'T2 '//rl(fd)//' num', what, seed)
        call judge_row(e(2), 'T2 '//rl(fd)//' dens', what, seed)
    end subroutine judge_grids

    ! T5: the toy's stored half and its correction against the oracle's from the oracle's accumulators of the same
    ! copies (elements whose density lies within FLOOR_MARGIN of a floor counted, not judged)
    subroutine judge_packed( fd, cs_half, rec, what, seed )
        type(form_dev),      intent(in)    :: fd
        type(probe_case),    intent(in)    :: cs_half
        type(reconstructor), intent(inout) :: rec
        character(len=*),    intent(in)    :: what
        integer,             intent(in)    :: seed
        type(oracle_grid_lattice)    :: lat, lab
        complex(real32), allocatable :: cmat(:,:,:)
        real(real32),    allocatable :: rho(:,:,:)
        complex(real64), allocatable :: s(:,:,:), sa(:,:,:), v(:,:,:)
        real(real64),    allocatable :: r(:,:,:), ra(:,:,:), sc(:,:,:)
        logical,         allocatable :: near(:,:,:)
        real(real64)                 :: e(3)
        integer                      :: n, p
        n = cs_half%n
        call lat%new(n)
        call lab%new(n)
        do p = 1, size(cs_half%omega)
            call lat%insert(cs_half%oc(:, :, p), cs_half%oq(:, :, p), real(cs_half%rot(:, :, p), real64), &
                &real(cs_half%omega(p), real64))
            call lab%insert(cmplx(abs(cs_half%oc(:, :, p)), 0._real64, real64), cs_half%oq(:, :, p), &
                &real(cs_half%rot(:, :, p), real64), real(cs_half%omega(p), real64))
        end do
        allocate(s(n / 2 + 1, n, n), r(n / 2 + 1, n, n), sa(n / 2 + 1, n, n), ra(n / 2 + 1, n, n))
        call lat%compress(s, r)
        call lab%compress(sa, ra)
        call lat%kill()
        call lab%kill()
        sc = real(sa)
        call rec%compress_exp()
        call rec%get_cmat_rho(cmat, rho)
        call assert_int(size(s), size(cmat), trim(fd%label)//' '//what//': the stored half has the oracle''s shape')
        if( size(s) /= size(cmat) ) return
        near = abs(r - COMPRESS_FLOOR) <= FLOOR_MARGIN * COMPRESS_FLOOR .or. &
            &abs(r - real(REC_RHO_FLOOR, real64)) <= FLOOR_MARGIN * real(REC_RHO_FLOOR, real64)
        e(1) = nan_maxval(merge(abs(cmplx(cmat, kind=real64) - s) / max(sc, tiny(1._real64)), 0._real64, &
            &sc > 0._real64 .and. .not. near))
        e(2) = nan_maxval(merge(abs(real(rho, real64) - r) / max(r, tiny(1._real64)), 0._real64, r > 0._real64 .and. &
            &.not. near))
        call judge_row(e(1), 'T5 '//rl(fd)//' num', what//' stored half', seed)
        call judge_row(e(2), 'T5 '//rl(fd)//' dens', what//' stored half', seed)
        v = oracle_grid_correct(s, r)
        call rec%sampl_dens_correct()
        call rec%get_cmat_rho(cmat, rho)
        e(3) = nan_maxval(merge(abs(cmplx(cmat, kind=real64) - v) / max(abs(v) + sc / max(r, tiny(1._real64)), &
            &tiny(1._real64)), 0._real64, sc > 0._real64 .and. r > real(REC_RHO_FLOOR, real64) .and. .not. near))
        call judge_row(e(3), 'T5 '//rl(fd)//' corr', what//' corrected', seed)
        write(*,'(a,i0)') '    '//trim(fd%label)//' '//what//': elements near a floor, counted: ', count(near)
    end subroutine judge_packed

    ! ---- the tests ---------------------------------------------------------------------------------------------

    ! the oracle's three planes at n = 8, one half, one batch: T1, T2 and T5
    subroutine test_oracle_planes( fd )
        type(form_dev), intent(in) :: fd
        type(ins_setup)              :: st
        type(probe_case)             :: cc
        type(reconstructor)          :: rec
        complex(real32), allocatable :: gnum(:)
        real(real32),    allocatable :: gdens(:)
        write(*,'(a)') 'test_oracle_planes '//trim(fd%label)
        call setup_of(oracle_case(), fd, .false., st, cc)
        call run_toy(st, rec, gnum, gdens)
        call assert_true(len(rec%message()) == 0, trim(fd%label)//': the oracle''s planes are inserted: '// &
            &rec%message())
        call judge_grids(fd, cc, grid_pair(gnum, gdens), 'oracle planes n=8', 1)
        call judge_packed(fd, cc, rec, 'oracle planes n=8', 1)
        call rec%kill()
    end subroutine test_oracle_planes

    ! exact ties: one plane at n = 8 under a turn of 60 degrees about z (r1 = (1/2, -sin 60, 0): the pixels (h, 0)
    ! of odd h lie on half-integers), data on the row k = 0 only; a base rounded half to even moves their deposits
    subroutine test_ties( fd )
        type(form_dev), intent(in) :: fd
        type(probe_case)             :: cs, cc
        type(ins_setup)              :: st
        type(reconstructor)          :: rec
        complex(real32), allocatable :: gnum(:)
        real(real32),    allocatable :: gdens(:)
        real(real64)                 :: s60
        integer                      :: h, nyq, i
        write(*,'(a)') 'test_ties '//trim(fd%label)
        cs  = oracle_case()
        nyq = N8 / 2
        cs  = case_subset(cs, [1])
        s60 = sqrt(3._real64) / 2._real64
        cs%rot(:, :, 1) = real(reshape([0.5_real64, -s60, 0._real64, s60, 0.5_real64, 0._real64, 0._real64, 0._real64, &
            &1._real64], [3, 3]), real32)
        cs%oc = (0._real64, 0._real64)
        cs%oq = 0._real64
        do h = -nyq, nyq
            cs%oc(h+nyq+1, nyq+1, 1) = cmplx(real(1._real64 / (1 + abs(h)), real32), real(0.25_real64 * h, real32), real64)
            cs%oq(h+nyq+1, nyq+1, 1) = real(real(0.5_real64 + 0.1_real64 * abs(h), real32), real64)
        end do
        do i = 1, cs%npix
            call fill_case_pixel(cs, i)
        end do
        call setup_of(cs, fd, .false., st, cc)
        call run_toy(st, rec, gnum, gdens)
        call judge_grids(fd, cc, grid_pair(gnum, gdens), 'exact ties n=8', 1)
        call rec%kill()
    end subroutine test_ties

    ! the data of disc pixel i of plane 1 from the half arrays (the conjugate of the mate where k > 0)
    subroutine fill_case_pixel( cs, i )
        type(probe_case), intent(inout) :: cs
        integer,          intent(in)    :: i
        integer :: h, k, nyq
        nyq = cs%n / 2
        h   = nint(cs%hk(1, i))
        k   = nint(cs%hk(2, i))
        if( k <= 0 )then
            cs%c(i, 1) = cmplx(cs%oc(h+nyq+1, k+nyq+1, 1), kind=real32)
            cs%q(i, 1) = real(cs%oq(h+nyq+1, k+nyq+1, 1), real32)
        else
            cs%c(i, 1) = cmplx(conjg(cs%oc(nyq+1-h, nyq+1-k, 1)), kind=real32)
            cs%q(i, 1) = real(cs%oq(nyq+1-h, nyq+1-k, 1), real32)
        endif
    end subroutine fill_case_pixel

    ! 64 seeded planes at n = 16 with weights, both halves, a twofold axis, inserted in batches of BATCH16 (a
    ! batch's first plane alone): T1, T2 and T5 per half, seeds 1 to 3 (seed 1 only while a row is not frozen)
    subroutine test_seeded( fd )
        type(form_dev), intent(in) :: fd
        type(ins_setup)              :: st
        type(probe_case)             :: cc, ch
        type(reconstructor)          :: rec
        complex(real32), allocatable :: gnum(:)
        real(real32),    allocatable :: gdens(:)
        integer,         allocatable :: seeds(:)
        integer                      :: is, eo
        character(len=32)            :: what
        write(*,'(a)') 'test_seeded '//trim(fd%label)
        seeds = family_seeds()
        if( .not. rows_frozen(rl(fd)) ) seeds = seeds(1:1)
        do is = 1, size(seeds)
            call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=seeds(is)), fd, .true., st, cc)
            st%batch = BATCH16
            do eo = 0, 1
                st%half = eo
                write(what, '(a,i0)') 'seeded n=16 half ', eo
                call run_toy(st, rec, gnum, gdens)
                call assert_true(len(rec%message()) == 0, trim(fd%label)//' '//trim(what)//': inserted: '// &
                    &rec%message())
                ch = half_case(cc, st, eo)
                call judge_grids(fd, ch, grid_pair(gnum, gdens), trim(what), seeds(is))
                call judge_packed(fd, ch, rec, trim(what), seeds(is))
                call rec%kill()
            end do
        end do
    end subroutine test_seeded

    ! a refused pull is a fallback, not a stop: the pull asked for with its kernels' specs forced to refuse inserts
    ! the seeded fixture's half 0 by the graph form, judged by the graph form's frozen rows of the GPU, and makes no
    ! pre-pass (the kernel objects are at most new_accumulator's pull)
    subroutine test_pull_refusal( dev )
        integer, intent(in) :: dev
        type(form_dev)               :: fd
        type(ins_setup)              :: st
        type(probe_case)             :: cc, ch
        type(reconstructor)          :: rec
        complex(real32), allocatable :: gnum(:)
        real(real32),    allocatable :: gdens(:)
        integer,         allocatable :: seeds(:)
        write(*,'(a)') 'test_pull_refusal'
        fd    = form_dev('pull refd', .true., dev, FIXTURE_COORD_TWO, 'graph gpu', REC_FORMS%pull)
        seeds = family_seeds()
        call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=seeds(1)), fd, .true., st, cc)
        st%batch  = BATCH16
        st%half   = 0
        st%refuse = .true.
        call run_toy(st, rec, gnum, gdens)
        call assert_true(len(rec%message()) == 0, 'the pull whose kernels MLX refuses inserts: '//rec%message())
        call assert_true(rec%kernels_made() <= 1, 'a refused pull falls back to the graph form: no pre-pass is made')
        ch = half_case(cc, st, 0)
        call judge_grids(fd, ch, grid_pair(gnum, gdens), 'seeded n=16 half 0', seeds(1))
        call rec%kill()
    end subroutine test_pull_refusal

    ! the driver on the seeded fixture (seed 1), its form the device's default (the pull on the GPU): each half's
    ! stored numerator and density, in its own slot, against the oracle's within the T5 rows (the halves not exchanged)
    subroutine test_driver( fd )
        type(form_dev), intent(in) :: fd
        type(ins_setup)              :: st
        type(probe_case)             :: cc, ch
        type(builder)                :: build
        type(rec_partial)            :: parts
        type(oracle_grid_lattice)    :: lat, lab
        complex(real64), allocatable :: s(:,:,:), sa(:,:,:)
        real(real64),    allocatable :: r(:,:,:), ra(:,:,:)
        real(real64)                 :: e
        integer                      :: i, eo, p, n
        write(*,'(a)') 'test_driver '//trim(fd%label)
        call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=1), fd, .true., st, cc)
        build%pgrpsyms     = st%se
        build%spproj_field = st%os
        build%fpls         = st%fpls
        call calc_3Drec(parameters(box=N16, l_mlx=fd%l_mlx), build, size(st%os), [(i, i = 1, size(st%os))], parts)
        call assert_true(len(parts%msg) == 0, trim(fd%label)//': calc_3Drec reconstructs both halves: '//parts%msg)
        if( len(parts%msg) > 0 ) return
        n = N16
        allocate(s(n / 2 + 1, n, n), r(n / 2 + 1, n, n), sa(n / 2 + 1, n, n), ra(n / 2 + 1, n, n))
        do eo = 0, 1
            ch = half_case(cc, st, eo)
            call lat%new(n)
            call lab%new(n)
            do p = 1, size(ch%omega)
                call lat%insert(ch%oc(:, :, p), ch%oq(:, :, p), real(ch%rot(:, :, p), real64), real(ch%omega(p), real64))
                call lab%insert(cmplx(abs(ch%oc(:, :, p)), 0._real64, real64), ch%oq(:, :, p), &
                    &real(ch%rot(:, :, p), real64), real(ch%omega(p), real64))
            end do
            call lat%compress(s, r)
            call lab%compress(sa, ra)
            call lat%kill()
            call lab%kill()
            e = nan_maxval(merge(abs(cmplx(parts%cmat(:, :, :, eo + 1), kind=real64) - s) / &
                &max(real(sa), tiny(1._real64)), 0._real64, real(sa) > 0._real64))
            call judge_row(e, 'T5 '//rl(fd)//' num', 'calc_3Drec half '//char(48 + eo), 1)
            e = nan_maxval(merge(abs(real(parts%rho(:, :, :, eo + 1), real64) - r) / max(r, tiny(1._real64)), &
                &0._real64, r > 0._real64))
            call judge_row(e, 'T5 '//rl(fd)//' dens', 'calc_3Drec half '//char(48 + eo), 1)
        end do
    end subroutine test_driver

    ! the adjoint identity <G z, y> = <z, W y> at box n: G the toy's insertion of seeded planes (n = 8: NP_ADJ8
    ! planes; n = 16: the seeded fixture, both copies, one half), y a seeded volume on the accumulators, W the
    ! explicit matrix of each copy (the projection oracle's weights on a grid too large to wrap, the halo
    ! unwrapped), the numerator with its scale 4 and the weights and the density apart; relative to the sums of the
    ! moduli of the terms; seeds 1 to 3
    subroutine test_adjoint( fd, n )
        type(form_dev), intent(in) :: fd
        integer,        intent(in) :: n
        type(ins_setup)              :: st
        type(probe_case)             :: cc
        type(reconstructor)          :: rec
        complex(real32), allocatable :: gnum(:)
        real(real32),    allocatable :: gdens(:)
        complex(real64), allocatable :: y(:)
        real(real64),    allocatable :: yr(:,:), yd(:)
        integer,         allocatable :: seeds(:)
        real(real64)                 :: lhs(2), rhs(2), mag(2), e(2)
        integer                      :: is, nvox
        write(*,'(a,i0)') 'test_adjoint '//trim(fd%label)//' n=', n
        seeds = family_seeds()
        if( .not. rows_frozen(rl(fd)) ) seeds = seeds(1:1)
        do is = 1, size(seeds)
            if( n == N8 )then
                call setup_of(seeded_case('adjoint n=8', N8, NP_ADJ8, .false., seed=seeds(is)), fd, .false., st, cc)
            else
                call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=seeds(is)), fd, .true., st, cc)
                cc = half_case(cc, st, 0)
            endif
            st%half = 0
            call run_toy(st, rec, gnum, gdens)
            call rec%kill()
            nvox = product(lattice_shape(n))
            allocate(yr(nvox, 3))
            call set_fixed_seed(ADJ_SEED + seeds(is) + n)
            call seeded_random(yr)
            y  = cmplx(2._real64 * yr(:, 1) - 1._real64, 2._real64 * yr(:, 2) - 1._real64, real64)
            yd = 2._real64 * yr(:, 3) - 1._real64
            deallocate(yr)
            lhs(1) = sum(real(conjg(cmplx(gnum, kind=real64)) * y))
            lhs(2) = sum(real(gdens, real64) * yd)
            call adjoint_rhs(cc, y, yd, rhs, mag)
            e = abs(lhs - rhs) / max(mag, tiny(1._real64))
            call judge_row(e(1), 'T6 '//rl(fd)//' num', 'adjoint', seeds(is))
            call judge_row(e(2), 'T6 '//rl(fd)//' dens', 'adjoint', seeds(is))
        end do
    end subroutine test_adjoint

    ! <z, W y> of a case's copies: per copy and disc pixel with data and an h tap not negative, the explicit row of
    ! its coordinate (double precision) on the unwrapped grid, read at the accumulators' voxels; mag the sums of
    ! the moduli of the terms
    subroutine adjoint_rhs( cs, y, yd, rhs, mag )
        type(probe_case), intent(in)  :: cs
        complex(real64),  intent(in)  :: y(:)
        real(real64),     intent(in)  :: yd(:)
        real(real64),     intent(out) :: rhs(2), mag(2)
        real(real64), allocatable :: g(:,:)
        real(real64)              :: loc(3, 1), wy, om
        complex(real64)           :: wyc
        integer                   :: nyq, mbig, p, i, g1, g2, g3, v, col
        nyq  = cs%n / 2
        mbig = cs%n + 2 * 2 + 2
        rhs  = 0._real64
        mag  = 0._real64
        do p = 1, size(cs%omega)
            om = real(cs%omega(p), real64)
            do i = 1, cs%npix
                if( abs(real(cs%c(i, p))) + abs(aimag(cs%c(i, p))) <= REC_DATA_TINY .and. cs%q(i, p) <= REC_DATA_TINY ) &
                    &cycle
                loc(:, 1) = matmul(real(cs%hk(:, i), real64), real(cs%rot(1:2, :, p), real64))
                if( loc(1, 1) <= -1.5_real64 ) cycle
                g   = oracle_proj_matrix(loc, mbig)
                wyc = (0._real64, 0._real64)
                wy  = 0._real64
                v   = 0
                do g3 = -(nyq + 2), nyq + 2
                    do g2 = -(nyq + 2), nyq + 2
                        do g1 = -3, nyq + 2
                            v   = v + 1
                            col = 1 + modulo(g1, mbig) + mbig * modulo(g2, mbig) + mbig * mbig * modulo(g3, mbig)
                            if( .not. (g(1, col) > 0._real64) ) cycle
                            wyc = wyc + g(1, col) * y(v)
                            wy  = wy + g(1, col) * yd(v)
                            mag(1) = mag(1) + g(1, col) * 4._real64 * om * abs(cmplx(cs%c(i, p), kind=real64)) * abs(y(v))
                            mag(2) = mag(2) + g(1, col) * om * real(cs%q(i, p), real64) * abs(yd(v))
                        end do
                    end do
                end do
                rhs(1) = rhs(1) + 4._real64 * om * real(conjg(cmplx(cs%c(i, p), kind=real64)) * wyc)
                rhs(2) = rhs(2) + om * real(cs%q(i, p), real64) * wy
            end do
        end do
    end subroutine adjoint_rhs

    ! the stored half and the correction of the host route on the oracle's own accumulators (its three planes at
    ! n = 4 and 8, rounded once to single precision): the compression a permutation with the conjugate on h = 0,
    ! so the oracle's stored half rounded once, bit for bit; the correction within the rounding of a quotient
    subroutine test_compress_on_oracle
        type(oracle_grid_lattice)    :: lat
        type(oracle_grid_plane)      :: pl
        type(reconstructor)          :: rec
        complex(real64), allocatable :: acc(:,:,:), s(:,:,:), v(:,:,:), c(:,:)
        real(real64),    allocatable :: den(:,:,:), r(:,:,:), q(:,:)
        complex(real32), allocatable :: cmat(:,:,:)
        real(real32),    allocatable :: rho(:,:,:)
        integer                      :: in, n, p, ndiff
        real(real64)                 :: e
        integer, parameter           :: NS(2) = [4, 8]
        write(*,'(a)') 'test_compress_on_oracle'
        do in = 1, size(NS)
            n = NS(in)
            allocate(c(n+1, n+1), q(n+1, n+1), s(n / 2 + 1, n, n), r(n / 2 + 1, n, n))
            call lat%new(n)
            do p = 1, 3
                call pl%new(p, n)
                call pl%samples(c, q)
                c = cmplx(cmplx(c, kind=real32), kind=real64)
                q = real(real(q, real32), real64)
                call lat%insert(c, q, real(real(pl%rotation(), real32), real64), real(real(pl%weight(), real32), real64))
                call pl%kill()
            end do
            acc = lat%numerator()
            den = lat%density()
            call lat%compress(s, r)
            call lat%kill()
            call rec%new_accumulator(parameters(box=n, l_mlx=.false.), expand=.true.)
            rec%cmat_exp = cmplx(acc, kind=real32)
            rec%rho_exp  = real(den, real32)
            call rec%compress_exp()
            call rec%get_cmat_rho(cmat, rho)
            ndiff = count(.not. (bits_equal(cmat, cmplx(s, kind=real32)) .and. bits_equal(rho, real(r, real32))))
            call assert_int(0, ndiff, 'host compress_exp at n='//char(48 + n)//': the oracle''s stored half rounded '// &
                &'once, bit for bit (the conjugate rule of h = 0 at the mate)')
            v = oracle_grid_correct(cmplx(cmplx(s, kind=real32), kind=real64), real(real(r, real32), real64))
            call rec%sampl_dens_correct()
            call rec%get_cmat_rho(cmat, rho)
            e = nan_maxval(abs(cmplx(cmat, kind=real64) - v) / max(abs(v), tiny(1._real64)))
            call assert_true(e <= CORRECT_ROUNDING, 'host sampl_dens_correct at n='//char(48 + n)// &
                &': the oracle''s correction within four float32 units')
            call rec%kill()
            deallocate(c, q, s, r)
        end do
    end subroutine test_compress_on_oracle

    ! the host route's team: NTEAM threads give the bits of one (a voxel has one owner, or the colours keep two
    ! threads off it)
    subroutine test_host_team
        type(form_dev)               :: fd
        type(ins_setup)              :: st
        type(probe_case)             :: cc
        type(reconstructor)          :: rec
        complex(real32), allocatable :: g1(:), g4(:)
        real(real32),    allocatable :: d1(:), d4(:)
        write(*,'(a)') 'test_host_team'
        fd = form_dev('host', .false., mlx_default_device(), FIXTURE_COORD_FMA)
        call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=1), fd, .true., st, cc)
        st%nthr = 1
        call run_toy(st, rec, g1, d1)
        call rec%kill()
        st%nthr = NTEAM
        call run_toy(st, rec, g4, d4)
        call rec%kill()
        call assert_int(0, count(.not. (bits_equal(g1, g4) .and. bits_equal(d1, d4))), 'host route: a team of four '// &
            &'inserts the bits of one thread')
    end subroutine test_host_team

    ! the host route's batch entry against SIMPLE's loop: the seeded fixture at n = 16 (seed 1, a twofold axis)
    ! inserted plane by plane through insert_plane_oversamp by one thread is the reference; one batch, and batches of
    ! BATCH16 planes, give its bits with every team of SLAB_TEAMS, in both halves; the negative control, the same
    ! planes in reverse order, does not
    subroutine test_host_slabs
        type(form_dev)               :: fd
        type(ins_setup)              :: st, sr
        type(probe_case)             :: cc
        type(reconstructor)          :: rec
        complex(real32), allocatable :: g1(:), g(:)
        real(real32),    allocatable :: d1(:), d(:)
        integer                      :: it, half, np, sl(2)
        write(*,'(a)') 'test_host_slabs'
        fd = form_dev('host', .false., mlx_default_device(), FIXTURE_COORD_FMA)
        call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=1), fd, .true., st, cc)
        np = size(st%os)
        do half = 0, 1
            st%half  = half
            st%nthr  = 1
            st%batch = 1
            call run_toy(st, rec, g1, d1)
            call assert_true(len(rec%message()) == 0, 'host route: the planes insert one by one: '//rec%message())
            call rec%kill()
            do it = 1, size(SLAB_TEAMS)
                st%nthr  = SLAB_TEAMS(it)
                st%batch = 0
                call run_toy(st, rec, g, d, slabs=sl)
                call rec%kill()
                write(*,'(a,i0,a,i0,a,i0,a,i0)') '    half ', half, ', team ', SLAB_TEAMS(it), ': slabs ', sl(1), &
                    &', axis ', sl(2)
                call assert_int(0, count(.not. (bits_equal(g1, g) .and. bits_equal(d1, d))), 'host route: one batch with '// &
                    &'a team of '//int_str(SLAB_TEAMS(it))//' has the bits of the planes inserted one by one by one thread')
                st%batch = BATCH16
                call run_toy(st, rec, g, d)
                call rec%kill()
                call assert_int(0, count(.not. (bits_equal(g1, g) .and. bits_equal(d1, d))), 'host route: batches of '// &
                    &'seven planes with a team of '//int_str(SLAB_TEAMS(it))//' have the bits of the planes inserted '// &
                    &'one by one by one thread')
            end do
            sr       = st
            sr%os    = st%os(np:1:-1)
            sr%fpls  = st%fpls(np:1:-1)
            sr%nthr  = REVERSE_TEAM
            sr%batch = 0
            call run_toy(sr, rec, g, d, slabs=sl)
            call rec%kill()
            call assert_true(sl(1) > 0, 'host route: the reversed batch is inserted by slabs')
            call assert_true(count(.not. (bits_equal(g1, g) .and. bits_equal(d1, d))) > 0, 'host route: the batch in '// &
                &'reverse order does not have the bits of the planes in order (the check sees the order)')
        end do
    end subroutine test_host_slabs

    ! SIMPLE's cases of the slab worker at one thread, on the seeded fixture at n = 16 (seed 1, a twofold axis, half
    ! 0): forced on the second and the third index with 1, 2, max(3, n/6), n/3 and n slabs and two unequal layouts
    ! (one-layer slabs at both ends, and in the middle), the bits of the plane by plane loop; the batch in reverse
    ! on an unequal layout differs; the worker's refusals
    subroutine test_slab_worker
        type(form_dev)               :: fd
        type(ins_setup)              :: st
        type(probe_case)             :: cc
        type(reconstructor)          :: rec
        type(slab_layout)            :: lay(7)
        complex(real32), allocatable :: g1(:), g(:)
        real(real32),    allocatable :: d1(:), d(:)
        integer,         allocatable :: idx(:), counts(:)
        integer                      :: ax, il, n, n0, i, nb
        write(*,'(a)') 'test_slab_worker'
        fd = form_dev('host', .false., mlx_default_device(), FIXTURE_COORD_FMA)
        call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=1), fd, .true., st, cc)
        st%half  = 0
        st%nthr  = 1
        st%batch = 1
        call run_toy(st, rec, g1, d1)
        call rec%kill()
        idx   = pack([(i, i = 1, size(st%os))], st%os(:)%eo == 0)
        nb    = size(idx)
        do ax = 2, 3
            call rec%new_accumulator(parameters(box=st%n, nthr=1, l_mlx=.false.), expand=.true.)
            n0 = rec%ldim_exp(ax, 1)
            n  = rec%ldim_exp(ax, 2) - n0 + 1
            call rec%kill()
            counts = [1, 2, max(3, n / 6), n / 3, n]
            do il = 1, size(counts)
                lay(il)%axis    = ax
                lay(il)%slab_lo = [(n0 + ((i - 1) * n) / counts(il), i = 1, counts(il) + 1)]
            end do
            lay(6)%axis    = ax
            lay(6)%slab_lo = [n0, n0 + 1, n0 + n - 1, n0 + n]
            lay(7)%axis    = ax
            lay(7)%slab_lo = [n0, n0 + n / 2 - 1, n0 + n / 2, n0 + n / 2 + 1, n0 + n]
            do il = 1, size(lay)
                call worker_grids(st, idx, lay(il), g, d)
                call assert_int(0, count(.not. (bits_equal(g1, g) .and. bits_equal(d1, d))), 'host route: the slab '// &
                    &'worker on index '//int_str(ax)//' with '//int_str(size(lay(il)%slab_lo) - 1)//' slabs (layout '// &
                    &int_str(il)//') has the bits of the planes inserted one by one by one thread')
            end do
            call worker_grids(st, idx(nb:1:-1), lay(7), g, d)
            call assert_true(count(.not. (bits_equal(g1, g) .and. bits_equal(d1, d))) > 0, 'host route: the slab '// &
                &'worker on the batch in reverse order does not have the bits of the planes in order (index '// &
                &int_str(ax)//')')
        end do
        ! the refusals: the first index, slabs that leave a layer out, a slab without a layer, weights of another
        ! count; nothing is added
        lay(1)%axis = 1
        call worker_refused(st, idx, lay(1), 'the slab axis')
        lay(1)%axis    = 3
        lay(1)%slab_lo = [n0 + 1, n0 + n]
        call worker_refused(st, idx, lay(1), 'the slabs do not cover')
        lay(1)%slab_lo = [n0, n0, n0 + n]
        call worker_refused(st, idx, lay(1), 'a slab without a layer')
        call rec%new_accumulator(parameters(box=st%n, nthr=1, l_mlx=.false.), expand=.true.)
        call rec%insert_planes_slabs(batch_rmats(st, idx), st%fpls(idx), st%os(idx(2:))%w, lay(7))
        call assert_true(index(rec%message(), 'do not agree in number') > 0, 'host route: the slab worker refuses '// &
            &'weights of another count: '//rec%message())
        call rec%kill()
    end subroutine test_slab_worker

    ! the copies' rotations of the setup's planes idx as the class makes them: the particle's matrix times each
    ! operator in double precision, rounded once
    function batch_rmats( st, idx ) result(rmats)
        type(ins_setup), intent(in) :: st
        integer,         intent(in) :: idx(:)
        real(real32), allocatable :: rmats(:,:,:,:)
        integer                   :: i, s
        allocate(rmats(3, 3, st%se%nsym, size(idx)))
        do i = 1, size(idx)
            do s = 1, st%se%nsym
                rmats(:, :, s, i) = real(matmul(real(st%os(idx(i))%rmat, real64), real(st%se%rmats(:, :, s), real64)), &
                    &real32)
            end do
        end do
    end function batch_rmats

    ! the expanded grids, flat, of the setup's planes idx in that order, with their weights, inserted by the slab
    ! worker with one thread over the layout
    subroutine worker_grids( st, idx, lay, g, d )
        type(ins_setup),              intent(in)  :: st
        integer,                      intent(in)  :: idx(:)
        type(slab_layout),            intent(in)  :: lay
        complex(real32), allocatable, intent(out) :: g(:)
        real(real32),    allocatable, intent(out) :: d(:)
        type(reconstructor)          :: rec
        complex(real32), allocatable :: c3(:,:,:)
        real(real32),    allocatable :: d3(:,:,:)
        call rec%new_accumulator(parameters(box=st%n, nthr=1, l_mlx=.false.), expand=.true.)
        call rec%insert_planes_slabs(batch_rmats(st, idx), st%fpls(idx), st%os(idx)%w, lay)
        call assert_true(len(rec%message()) == 0, 'host route: the slab worker inserts: '//rec%message())
        call rec%get_exp(c3, d3)
        g = reshape(c3, [size(c3)])
        d = reshape(d3, [size(d3)])
        call rec%kill()
    end subroutine worker_grids

    ! the slab worker refuses the layout with a message holding what, and adds nothing
    subroutine worker_refused( st, idx, lay, what )
        type(ins_setup),   intent(in) :: st
        integer,           intent(in) :: idx(:)
        type(slab_layout), intent(in) :: lay
        character(len=*),  intent(in) :: what
        type(reconstructor)          :: rec
        complex(real32), allocatable :: c3(:,:,:)
        real(real32),    allocatable :: d3(:,:,:)
        call rec%new_accumulator(parameters(box=st%n, nthr=1, l_mlx=.false.), expand=.true.)
        call rec%insert_planes_slabs(batch_rmats(st, idx), st%fpls(idx), st%os(idx)%w, lay)
        call assert_true(index(rec%message(), what) > 0, 'host route: the slab worker refuses ('//what//'): '// &
            &rec%message())
        call rec%get_exp(c3, d3)
        call assert_true(all(abs(c3) <= 0._real32) .and. all(abs(d3) <= 0._real32), 'host route: a refused layout '// &
            &'adds nothing ('//what//')')
        call rec%kill()
    end subroutine worker_refused

    ! the slab rule through the entry (SLAB_CASES): each batch's slabs and axis as the rule gives them, and its bits
    ! those of the planes inserted one by one by one thread; every team above one meets both branches
    subroutine test_slab_rule
        type(builder)                :: build
        complex(real32), allocatable :: g1(:), g(:)
        real(real32),    allocatable :: d1(:), d(:)
        integer                      :: ic, sl(2), sl1(2)
        write(*,'(a)') 'test_slab_rule'
        do ic = 1, size(SLAB_CASES)
            build = make_slab_batch(SLAB_CASES(ic)%box, trim(SLAB_CASES(ic)%kind), NP_SLAB)
            call rule_grids(build, 1, g1, d1, sl1)
            call rule_grids(build, SLAB_CASES(ic)%team, g, d, sl)
            write(*,'(a,i0,a,a,a,i0,a,i0,a,i0)') '    box ', SLAB_CASES(ic)%box, ', ', trim(SLAB_CASES(ic)%kind), &
                &', team ', SLAB_CASES(ic)%team, ': slabs ', sl(1), ', axis ', sl(2)
            call assert_true(all(sl1 == 0), 'host route: a team of one inserts plane by plane')
            call assert_true(sl(1) == SLAB_CASES(ic)%nsl .and. sl(2) == SLAB_CASES(ic)%ax, 'host route: the slab '// &
                &'rule gives '//int_str(SLAB_CASES(ic)%nsl)//' slabs on index '//int_str(SLAB_CASES(ic)%ax)//' to '// &
                &trim(SLAB_CASES(ic)%kind)//' views at box '//int_str(SLAB_CASES(ic)%box)//' and a team of '// &
                &int_str(SLAB_CASES(ic)%team))
            call assert_int(0, count(.not. (bits_equal(g1, g) .and. bits_equal(d1, d))), 'host route: '// &
                &trim(SLAB_CASES(ic)%kind)//' views at box '//int_str(SLAB_CASES(ic)%box)//' with a team of '// &
                &int_str(SLAB_CASES(ic)%team)//' have the bits of the planes inserted one by one by one thread')
        end do
    end subroutine test_slab_rule

    ! the expanded grids, flat, of the builder's batch inserted by the entry with a team, and its slabs and axis
    subroutine rule_grids( build, team, g, d, sl )
        type(builder),                intent(in)  :: build
        integer,                      intent(in)  :: team
        complex(real32), allocatable, intent(out) :: g(:)
        real(real32),    allocatable, intent(out) :: d(:)
        integer,                      intent(out) :: sl(2)
        type(reconstructor)          :: rec
        complex(real32), allocatable :: c3(:,:,:)
        real(real32),    allocatable :: d3(:,:,:)
        call rec%new_accumulator(parameters(box=2 * build%fpls(1)%nyq, nthr=team, l_mlx=.false.), expand=.true.)
        call rec%insert_planes_batch(build%pgrpsyms, build%spproj_field, build%fpls, build%spproj_field(:)%w, &
            &nslabs=sl(1), axis=sl(2))
        call assert_true(len(rec%message()) == 0, 'host route: the batch inserts: '//rec%message())
        call rec%get_exp(c3, d3)
        g = reshape(c3, [size(c3)])
        d = reshape(d3, [size(d3)])
        call rec%kill()
    end subroutine rule_grids

    ! the host route's table of the host fixture (what the off-state program writes, byte for byte)
    subroutine test_host_table
        type(builder)     :: build
        type(rec_partial) :: parts
        integer           :: i
        write(*,'(a)') 'test_host_table'
        build = make_reconstructor_host_builder()
        call calc_3Drec(parameters(box=RH_BOX, nthr=1, l_mlx=.false.), build, RH_NPTCLS, [(i, i = 1, RH_NPTCLS)], parts)
        call assert_true(len(parts%msg) == 0, 'host route: calc_3Drec on the host fixture: '//parts%msg)
        if( len(parts%msg) == 0 ) call write_reconstructor_host_table(parts)
    end subroutine test_host_table

    ! the pull's batch-split identity on the seeded fixture at n = 16 (seed 1, half 0, a twofold axis): one batch,
    ! batches of 16 planes and of one plane give the same bits; the host route's batch by slabs (SIMPLE's order in
    ! single precision) gives them word for word; reported, not judged: the voxels that differ from the graph form's
    subroutine test_batch_split( fd )
        type(form_dev), intent(in) :: fd
        type(ins_setup)              :: st
        type(probe_case)             :: cc
        type(reconstructor)          :: rec
        complex(real32), allocatable :: g1(:), g(:)
        real(real32),    allocatable :: d1(:), d(:)
        integer,         parameter   :: BATCHES(2) = [16, 1]
        integer                      :: ib, nd, sl(2)
        write(*,'(a)') 'test_batch_split '//trim(fd%label)
        call setup_of(seeded_case('seeded n=16', N16, NP16, .false., seed=1), fd, .true., st, cc)
        st%half  = 0
        st%batch = 0
        call run_toy(st, rec, g1, d1)
        call rec%kill()
        do ib = 1, size(BATCHES)
            st%batch = BATCHES(ib)
            call run_toy(st, rec, g, d)
            call rec%kill()
            nd = count(.not. (bits_equal(g, g1) .and. bits_equal(d, d1)))
            call assert_int(0, nd, trim(fd%label)//': batches of '//trim(int_str(BATCHES(ib)))//' planes give the '// &
                &'bits of one batch')
        end do
        call tiles_equal(fd, st, g1, d1)
        ! the host route by slabs (a team the slab rule gives slabs at this size): the pull's bits, word for word
        st%l_mlx = .false.
        st%batch = 0
        st%nthr  = REVERSE_TEAM
        call run_toy(st, rec, g, d, slabs=sl)
        call rec%kill()
        nd = count(.not. (bits_equal(g, g1) .and. bits_equal(d, d1)))
        write(*,'(a,i0,a,i0,a,i0,a,i0,a,i0)') '    '//trim(fd%label)//': the host route''s batch with a team of ', &
            &st%nthr, ' takes ', sl(1), ' slabs on index ', sl(2), '; voxels whose bits differ from it: ', nd
        call assert_true(sl(1) > 0, trim(fd%label)//': the host route''s batch takes slabs at this size and team')
        call assert_int(0, nd, trim(fd%label)//': the pull has the bits of the host route''s batch by slabs, word for '// &
            &'word')
        st%nthr  = 1
        st%l_mlx = .true.
        st%form  = REC_FORMS%graph
        call run_toy(st, rec, g, d)
        call rec%kill()
        write(*,'(a,i0,a,i0)') '    '//trim(fd%label)//': voxels whose bits differ from the graph form''s: ', &
            &count(.not. (bits_equal(g, g1) .and. bits_equal(d, d1))), ' of ', size(d1)
    end subroutine test_batch_split

    ! the pull with threadgroups of 4 x 8 x 8 and 4 x 4 x 4 gives the bits of the default tiles on the same
    ! insertion
    subroutine tiles_equal( fd, st, g1, d1 )
        type(form_dev),  intent(in)    :: fd
        type(ins_setup), intent(inout) :: st
        complex(real32), intent(in)    :: g1(:)
        real(real32),    intent(in)    :: d1(:)
        type(reconstructor)           :: rec
        complex(real32),  allocatable :: g(:)
        real(real32),     allocatable :: d(:)
        integer,          parameter   :: VFORMS(2) = [REC_FORMS%pull, REC_FORMS%pull]
        integer,          parameter   :: VTILES(3, 2) = reshape([4, 8, 8, 4, 4, 4], [3, 2])
        character(len=*), parameter   :: VNAMES(2) = [character(len=16) :: 'tiles of 4x8x8', 'tiles of 4x4x4']
        integer                       :: iv, form0, tile0(3), batch0
        form0  = st%form
        tile0  = st%tile
        batch0 = st%batch
        do iv = 1, size(VFORMS)
            st%batch = 0
            st%form  = VFORMS(iv)
            st%tile  = VTILES(:, iv)
            call run_toy(st, rec, g, d)
            call assert_true(len(rec%message()) == 0, trim(fd%label)//': '//trim(VNAMES(iv))//' inserts: '// &
                &rec%message())
            call rec%kill()
            call assert_int(0, count(.not. (bits_equal(g, g1) .and. bits_equal(d, d1))), trim(fd%label)//': '// &
                &trim(VNAMES(iv))//' gives the bits of the default tiles')
        end do
        st%form  = form0
        st%tile  = tile0
        st%batch = batch0
    end subroutine tiles_equal

    function int_str( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function int_str

end module mlxf_toy_reconstructor_tester
