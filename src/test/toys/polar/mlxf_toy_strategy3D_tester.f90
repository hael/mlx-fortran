!@descr: tests of the toy's classic strategies: the best pair, the best peaks and the hill climb against the oracle's reductions, on the fixture and on handmade columns
! Gate L: the oracle's reduction applied to the route's own table (float32, promoted) equals the strategies' result
! exactly (references, their order, rotations, references evaluated), on the strategy fixture and on handmade rows
! and columns with exact ties, NaN and invalid entries, all-invalid columns and more peaks than valid references.
! Gate D: the result against the oracle's reduction of the oracle's own table, a mismatch admitted only where the
! oracle's scores explain it within twice the frozen tolerance, the admitted ones within bounds frozen on seed 1.
! A team of four finds the bytes of one thread. On the MLX backend, on every device, the same gates hold on the
! device's own table at the device's frozen tolerances, the device's reductions hold on handmade tables, the two
! backends' decisions agree under gate D's rule, and a search repeated gives the same bits (its digest lines are
! compared over two invocations). The suite writes the lines scripts/check_toy_offstate.sh compares.
module mlxf_toy_strategy3D_tester
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan
use mlxf,                        only: mlx_set_default_device, mlx_default_device
use mlxf_test_defs,              only: PH_PFTSZ, PH_NROTS, PH_NREFS, PH_NPTCLS, OBJFUN_CC, OBJFUN_EUCLID, &
                                       NPEAKS_DEFAULT, NPEAKS_INPL_DEFAULT, POLAR_CC_TOL, POLAR_SCORE_TOL, &
                                       POLAR_ROW_FACTOR, POLAR_PEAK_NEAR, POLAR_SHC_NEAR, POLAR_SCORE_INVALID, &
                                       POLAR_CC_TOL_DEV, POLAR_SCORE_TOL_DEV, POLAR_PEAK_NEAR_DEV, POLAR_SHC_NEAR_DEV, &
                                       STRATEGY3D_REDUCE, parameters, strategy3D_fixture, strategy3D_table, &
                                       strategy3D_spec, oris, polarft_block_spec, polar_block_peaks
use mlxf_toy_polarft_calc,       only: polarft_calc
use mlxf_toy_strategy3D_srch,    only: inpl_best
use mlxf_toy_strategy3D_greedy,  only: strategy3D_greedy
use mlxf_toy_strategy3D_shc,     only: strategy3D_shc
use mlxf_toy_strategy3D_utils,   only: extract_peak_oris
use mlxf_toy_strategy3D_matcher, only: strategy3D_batch
use mlxf_toy_polarft_workspace,  only: polarft_workspace
use mlxf_polarft_host_fixture,   only: make_strategy3D_fixture, polarft_host_calc, fill_strategy3D_table, &
                                       write_strategy3D_table
use mlxf_strategy3D_tables,      only: route_rows, oracle_rows, table_of_rows, expected_order, valid_greedy, &
                                       valid_best_k, valid_shc
use mlxf_test_utils,             only: assert_true, assert_int, bits_equal, test_devices, device_name, digest_bits
implicit none
private
public :: run_all_strategy3D_tests

! the fixture's seeds: the calibration's, then the judged ones; the peaks asked for (one, SIMPLE's two defaults, and
! more than the references); the team compared with one thread
integer,        parameter :: SEEDS(3)     = [1, 2, 3]
integer,        parameter :: KS(4)        = [1, NPEAKS_DEFAULT, NPEAKS_INPL_DEFAULT, PH_NREFS + 10]
integer,        parameter :: NTEAM        = 4
! the reductions whose lines are written, in their order
integer,        parameter :: REDS(3)      = [STRATEGY3D_REDUCE%greedy, STRATEGY3D_REDUCE%peaks, STRATEGY3D_REDUCE%shc]
! the near-tie bounds' ceiling: this share of a seed's decisions
real(real64),   parameter :: NEAR_CEILING = 0.01_real64
! the device's configurations: the best pair, the peaks of KS, the hill climb
integer,        parameter :: DEV_REDS(6)  = [STRATEGY3D_REDUCE%greedy, STRATEGY3D_REDUCE%peaks, STRATEGY3D_REDUCE%peaks, &
                                     STRATEGY3D_REDUCE%peaks, STRATEGY3D_REDUCE%peaks, STRATEGY3D_REDUCE%shc]
integer,        parameter :: DEV_KS(6)    = [NPEAKS_DEFAULT, KS(1), KS(2), KS(3), KS(4), NPEAKS_DEFAULT]
! the start of a digest
integer(int64), parameter :: DIGEST0      = 88172645463325252_int64

! a seed's tables: the route's and the oracle's in-plane bests (references, particles) of one objective
type :: seed_tables
    real(real64), allocatable :: rs(:,:), os(:,:)
    integer,      allocatable :: ri(:,:), oi(:,:)
    real(real64)              :: tol = 0._real64
end type seed_tables

! a seed's counts of gate D: decisions, admitted near-ties and unexplained mismatches, for the best pair and peaks
! (1) and the hill climb (2); and gate L's mismatches of the run judged last
type :: near_counts
    integer :: lmiss        = 0
    integer :: decisions(2) = 0
    integer :: admitted(2)  = 0
    integer :: bad(2)       = 0
end type near_counts

contains

    subroutine run_all_strategy3D_tests
        type(strategy3D_fixture)       :: fx
        type(seed_tables)              :: tb
        type(near_counts)              :: nc
        type(near_counts), allocatable :: ncd(:)
        character(len=:),  allocatable :: msg
        character(len=32)              :: label
        integer,           allocatable :: devs(:)
        integer                        :: is, io, obj, id, original
        write(*,'(a)') '**** running all strategy3D tests ****'
        call test_inpl_rows()
        fx = make_strategy3D_fixture(SEEDS(1))
        call test_columns(fx)
        call test_refusals(fx)
        call test_places(fx)
        call test_devices(devs)
        original = mlx_default_device()
        do id = 1, size(devs)
            call mlx_set_default_device(devs(id))
            call test_device_columns(fx, device_name(devs(id)))
            call test_device_raw(fx, OBJFUN_CC, device_name(devs(id)))
            call test_device_raw(fx, OBJFUN_EUCLID, device_name(devs(id)))
        end do
        call mlx_set_default_device(original)
        allocate(ncd(size(devs)))
        do is = 1, size(SEEDS)
            fx  = make_strategy3D_fixture(SEEDS(is))
            nc  = near_counts()
            ncd = near_counts()
            do io = 1, 2
                obj = merge(OBJFUN_CC, OBJFUN_EUCLID, io == 1)
                call make_tables(fx, obj, tb, msg)
                call assert_int(0, len(msg), 'strategy3D: the route scores the fixture: '//msg)
                if( len(msg) > 0 ) cycle
                call judge_seed(fx, obj, tb, nc)
                do id = 1, size(devs)
                    call mlx_set_default_device(devs(id))
                    call judge_device_seed(fx, obj, tb, ncd(id), device_name(devs(id)))
                end do
                call mlx_set_default_device(original)
            end do
            write(label,'(a,i0)') 'seed=', fx%seed
            call report_near(trim(label), nc, POLAR_PEAK_NEAR, POLAR_SHC_NEAR)
            do id = 1, size(devs)
                call report_near(trim(label)//' '//device_name(devs(id)), ncd(id), POLAR_PEAK_NEAR_DEV, POLAR_SHC_NEAR_DEV)
            end do
            call test_team_and_lines(fx)
        end do
    end subroutine run_all_strategy3D_tests

    ! the route's and the oracle's tables of one objective
    subroutine make_tables( fx, obj, tb, msg )
        type(strategy3D_fixture),      intent(in)    :: fx
        integer,                       intent(in)    :: obj
        type(seed_tables),             intent(inout) :: tb
        character(len=:), allocatable, intent(out)   :: msg
        real(real32), allocatable :: rr(:,:,:)
        real(real64), allocatable :: orow(:,:,:)
        allocate(rr(PH_NROTS, PH_NREFS, PH_NPTCLS), orow(PH_NROTS, PH_NREFS, PH_NPTCLS))
        call route_rows(fx, obj, rr, msg)
        if( len(msg) > 0 ) return
        call oracle_rows(fx, obj, orow)
        if( allocated(tb%rs) ) deallocate(tb%rs, tb%os, tb%ri, tb%oi)
        allocate(tb%rs(PH_NREFS, PH_NPTCLS), tb%os(PH_NREFS, PH_NPTCLS), tb%ri(PH_NREFS, PH_NPTCLS), &
            &tb%oi(PH_NREFS, PH_NPTCLS))
        call table_of_rows(real(rr, real64), tb%rs, tb%ri)
        call table_of_rows(orow, tb%os, tb%oi)
        tb%tol = tolerance(obj)
    end subroutine make_tables

    ! a score as the strategies report it: a negative correlation as 0, an invalid entry as POLAR_SCORE_INVALID
    pure real(real32) function reported( obj, score, irot )
        integer,      intent(in) :: obj, irot
        real(real64), intent(in) :: score
        reported = POLAR_SCORE_INVALID
        if( irot == 0 ) return
        reported = real(score, real32)
        if( obj == OBJFUN_CC ) reported = max(0._real32, reported)
    end function reported

    ! ---- handmade rows and columns -------------------------------------------------------------------------------

    ! the in-plane best of handmade rows: the first maximum, NaN skipped, none for a row of NaN
    subroutine test_inpl_rows()
        real(real32) :: nan, row(6)
        integer      :: irot
        real(real32) :: corr
        write(*,'(a)') 'test_inpl_rows'
        nan = ieee_value(nan, ieee_quiet_nan)
        row = [0.1_real32, 0.5_real32, 0.5_real32, 0.2_real32, 0.5_real32, -0.3_real32]
        call inpl_best(row, irot, corr)
        call assert_int(2, irot, 'strategy3D: the in-plane best is the first of equal maxima')
        row = [nan, 0.3_real32, nan, 0.3_real32, 0.1_real32, nan]
        call inpl_best(row, irot, corr)
        call assert_int(2, irot, 'strategy3D: NaN rotations are skipped and equals keep the first')
        row = nan
        call inpl_best(row, irot, corr)
        call assert_true(irot == 0 .and. bits_equal(corr, POLAR_SCORE_INVALID), 'strategy3D: a row without a '// &
            &'finite rotation has no in-plane best and the invalid score')
        row = [-0.2_real32, -0.2_real32, -0.2_real32, -0.2_real32, -0.2_real32, -0.1_real32]
        call inpl_best(row, irot, corr)
        call assert_int(6, irot, 'strategy3D: a single maximum at the last rotation is found')
    end subroutine test_inpl_rows

    ! the strategies on handmade columns given instead of scored: ties, invalid entries, an all-invalid column, two
    ! valid entries under more peaks, negative correlations, a constant column; every previous reference in turn
    subroutine test_columns( fx )
        type(strategy3D_fixture), intent(in) :: fx
        type(polarft_calc), target      :: pftc
        type(strategy3D_greedy)         :: g
        type(strategy3D_shc)            :: h
        type(oris)                      :: os
        type(parameters)                :: params
        character(len=:),   allocatable :: msg
        real(real32)                    :: corrs(PH_NREFS)
        integer                         :: inpls(PH_NREFS), ic, r, p, ik, k, e, en, nbad, pk(2)
        integer,            allocatable :: ek(:)
        real(real64)                    :: prevc
        write(*,'(a)') 'test_columns'
        params = parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, l_mlx=.false., cc_objfun=OBJFUN_CC, &
            &npeaks=maxval(KS))
        call polarft_host_calc(fx%polarft_host_fixture, params, pftc, msg)
        call assert_int(0, len(msg), 'strategy3D: the columns'' calculator is made: '//msg)
        if( len(msg) > 0 ) return
        call g%new(params, strategy3D_spec(iptcl=1), pftc)
        call h%new(params, strategy3D_spec(iptcl=1), pftc)
        call g%s%set_order_keys(fx%seed, fx%ref_full)
        call h%s%set_order_keys(fx%seed, fx%ref_full)
        allocate(os%ref(PH_NPTCLS), os%inpl(PH_NPTCLS), os%corr(PH_NPTCLS), os%nevals(PH_NPTCLS))
        nbad = 0
        do ic = 1, 5
            call column(ic, corrs, inpls)
            do p = 1, PH_NREFS, 3
                ! the best pair and the peaks
                os%ref(1) = p
                call g%s%set_column(corrs, inpls)
                call g%srch(os, 1)
                e = valid_greedy(real(corrs, real64), inpls)
                if( os%ref(1) /= e .or. os%nevals(1) /= PH_NREFS ) nbad = nbad + 1
                if( e > 0 )then
                    if( os%inpl(1) /= inpls(e) .or. .not. bits_equal(os%corr(1), &
                        &reported(OBJFUN_CC, real(corrs(e), real64), inpls(e))) ) nbad = nbad + 1
                endif
                do ik = 1, size(KS)
                    k = KS(ik)
                    call extract_peak_oris(g%s, k)
                    ek = valid_best_k(real(corrs, real64), inpls, k)
                    if( any(g%s%peak_refs(1:k) /= ek) ) nbad = nbad + 1
                    do r = 1, k
                        if( ek(r) > 0 )then
                            if( g%s%peak_inpls(r) /= inpls(ek(r)) .or. .not. bits_equal(g%s%peak_corrs(r), &
                                &reported(OBJFUN_CC, real(corrs(ek(r)), real64), inpls(ek(r)))) ) nbad = nbad + 1
                        else if( .not. bits_equal(g%s%peak_corrs(r), POLAR_SCORE_INVALID) )then
                            nbad = nbad + 1
                        endif
                    end do
                end do
                ! the hill climb from p
                os%ref(1) = p
                call h%s%set_column(corrs, inpls)
                call h%srch(os, 1)
                prevc = 0._real64
                if( inpls(p) > 0 ) prevc = max(0._real64, real(corrs(p), real64))
                pk = valid_shc(real(corrs, real64), inpls, expected_order(fx%seed, 1, fx%ref_full, p), prevc)
                e  = pk(1)
                en = pk(2)
                if( os%ref(1) /= e .or. os%nevals(1) /= en ) nbad = nbad + 1
            end do
        end do
        call assert_int(0, nbad, 'strategy3D: on handmade columns the best pair, the peaks and the hill climb are '// &
            &'the oracle''s reductions exactly (ties to the lower index, invalid entries never chosen, zeros beyond '// &
            &'the valid ones)')
        call g%kill()
        call h%kill()
        call pftc%kill()
    end subroutine test_columns

    ! handmade column ic: per reference its in-plane score and rotation (0: no finite rotation)
    subroutine column( ic, corrs, inpls )
        integer,      intent(in)  :: ic
        real(real32), intent(out) :: corrs(PH_NREFS)
        integer,      intent(out) :: inpls(PH_NREFS)
        integer :: r
        do r = 1, PH_NREFS
            inpls(r) = 1 + mod(5 * r, PH_NROTS)
            select case( ic )
                case( 1 )
                    corrs(r) = real(mod(13 * r, 9), real32) / 10._real32
                case( 2 )
                    corrs(r) = 0.5_real32
                    inpls(r) = 0
                case( 3 )
                    corrs(r) = 0.5_real32
                    if( r /= 7 .and. r /= 30 ) inpls(r) = 0
                case( 4 )
                    corrs(r) = -0.1_real32 - real(mod(r, 4), real32) / 10._real32
                case default
                    corrs(r) = 0.25_real32
            end select
        end do
        if( ic == 1 )then
            inpls(3)  = 0
            inpls(17) = 0
        endif
    end subroutine column

    ! ---- the fixture ---------------------------------------------------------------------------------------------

    ! gates L and D of every reduction on one seed and objective
    subroutine judge_seed( fx, obj, tb, nc )
        type(strategy3D_fixture), intent(in)    :: fx
        integer,                  intent(in)    :: obj
        type(seed_tables),        intent(in)    :: tb
        type(near_counts),        intent(inout) :: nc
        type(strategy3D_table) :: tab
        character(len=32)      :: label
        integer                :: ik
        write(label,'(a,a,i0)') trim(merge('cc     ', 'euclid ', obj == OBJFUN_CC)), ' seed=', fx%seed
        write(*,'(a)') 'judge_seed '//trim(label)
        tab = strategy3D_table(cc_objfun=obj, reduce=STRATEGY3D_REDUCE%greedy)
        call fill_strategy3D_table(fx, tab)
        call assert_int(0, len(tab%msg), 'strategy3D '//trim(label)//': the best pair runs: '//tab%msg)
        if( len(tab%msg) == 0 )then
            call gate_greedy(obj, tab%os, tb, nc)
            call assert_int(0, nc%lmiss, 'strategy3D '//trim(label)//': gate L, the best pair is the oracle''s reduction '// &
                &'of the route''s table exactly (reference, rotation, score, references evaluated)')
        endif
        do ik = 1, size(KS)
            tab = strategy3D_table(cc_objfun=obj, reduce=STRATEGY3D_REDUCE%peaks, npeaks=KS(ik))
            call fill_strategy3D_table(fx, tab)
            call assert_int(0, len(tab%msg), 'strategy3D '//trim(label)//': the peaks run: '//tab%msg)
            if( len(tab%msg) > 0 ) cycle
            call gate_peaks(obj, tab%os, tb, KS(ik), nc)
            call assert_int(0, nc%lmiss, 'strategy3D '//trim(label)//': gate L, the best peaks are the oracle''s best k '// &
                &'of the route''s table exactly (order, rotations, zeros beyond the valid references)')
            call assert_true(all(tab%os%peak_ref(1, :) == tab%os%ref), 'strategy3D '//trim(label)//': the first '// &
                &'peak is the best pair')
        end do
        tab = strategy3D_table(cc_objfun=obj, reduce=STRATEGY3D_REDUCE%shc)
        call fill_strategy3D_table(fx, tab)
        call assert_int(0, len(tab%msg), 'strategy3D '//trim(label)//': the hill climb runs: '//tab%msg)
        if( len(tab%msg) == 0 )then
            call gate_shc(fx, obj, tab%os, tb, nc)
            call assert_int(0, nc%lmiss, 'strategy3D '//trim(label)//': gate L, the hill climb is the oracle''s on the '// &
                &'route''s table in the keyed order exactly (reference, rotation, references evaluated)')
        endif
    end subroutine judge_seed

    ! the best pair: gate L's mismatches and gate D's admitted near-ties and unexplained ones in nc
    subroutine gate_greedy( obj, os, tb, nc )
        integer,           intent(in)    :: obj
        type(oris),        intent(in)    :: os
        type(seed_tables), intent(in)    :: tb
        type(near_counts), intent(inout) :: nc
        integer :: i, e, o, t, nbad
        nbad = 0
        do i = 1, PH_NPTCLS
            e = valid_greedy(tb%rs(:, i), tb%ri(:, i))
            t = os%ref(i)
            if( t /= e .or. os%nevals(i) /= PH_NREFS ) nbad = nbad + 1
            if( e > 0 )then
                if( os%inpl(i) /= tb%ri(e, i) .or. .not. bits_equal(os%corr(i), &
                    &reported(obj, tb%rs(e, i), tb%ri(e, i))) ) nbad = nbad + 1
            endif
            o = valid_greedy(tb%os(:, i), tb%oi(:, i))
            call count_pick(nc, 1, near_kind(t, o, tb%os(:, i), tb%tol))
        end do
        nc%lmiss = nbad
    end subroutine gate_greedy

    ! the best k peaks: gate L and gate D per position
    subroutine gate_peaks( obj, os, tb, k, nc )
        integer,           intent(in)    :: obj
        type(oris),        intent(in)    :: os
        type(seed_tables), intent(in)    :: tb
        integer,           intent(in)    :: k
        type(near_counts), intent(inout) :: nc
        integer, allocatable :: ek(:), ok(:)
        integer              :: i, j, nbad
        nbad = 0
        do i = 1, PH_NPTCLS
            ek = valid_best_k(tb%rs(:, i), tb%ri(:, i), k)
            ok = valid_best_k(tb%os(:, i), tb%oi(:, i), k)
            if( any(os%peak_ref(:, i) /= ek) ) nbad = nbad + 1
            do j = 1, k
                if( ek(j) > 0 )then
                    if( os%peak_inpl(j, i) /= tb%ri(ek(j), i) .or. .not. bits_equal(os%peak_corr(j, i), &
                        &reported(obj, tb%rs(ek(j), i), tb%ri(ek(j), i))) ) nbad = nbad + 1
                else if( .not. bits_equal(os%peak_corr(j, i), POLAR_SCORE_INVALID) )then
                    nbad = nbad + 1
                endif
                call count_pick(nc, 1, near_kind(os%peak_ref(j, i), ok(j), tb%os(:, i), tb%tol))
            end do
        end do
        nc%lmiss = nbad
    end subroutine gate_peaks

    ! the hill climb: gate L in the expected order, gate D against the oracle's climb
    subroutine gate_shc( fx, obj, os, tb, nc )
        type(strategy3D_fixture), intent(in)    :: fx
        integer,                  intent(in)    :: obj
        type(oris),               intent(in)    :: os
        type(seed_tables),        intent(in)    :: tb
        type(near_counts),        intent(inout) :: nc
        integer      :: order(PH_NREFS), i, p, e, en, o, on, j, last, nbad, pk(2)
        real(real64) :: prevr, prevo, tol
        logical      :: near
        nbad = 0
        tol  = tb%tol
        do i = 1, PH_NPTCLS
            p     = fx%prev_refs(i)
            order = expected_order(fx%seed, i, fx%ref_full, p)
            prevr = max(0._real64, tb%rs(p, i))
            pk = valid_shc(tb%rs(:, i), tb%ri(:, i), order, prevr)
            e  = pk(1)
            en = pk(2)
            if( os%ref(i) /= e .or. os%nevals(i) /= en ) nbad = nbad + 1
            if( e > 0 )then
                if( os%inpl(i) /= tb%ri(e, i) .or. .not. bits_equal(os%corr(i), reported(obj, tb%rs(e, i), &
                    &tb%ri(e, i))) ) nbad = nbad + 1
            endif
            prevo = max(0._real64, tb%os(p, i))
            pk = valid_shc(tb%os(:, i), tb%oi(:, i), order, prevo)
            o  = pk(1)
            on = pk(2)
            nc%decisions(2) = nc%decisions(2) + 1
            if( os%ref(i) == o .and. os%nevals(i) == on ) cycle
            ! admitted when a reference visited no later than the later of the two picks lies near the threshold
            near = .false.
            last = max(os%nevals(i), on)
            do j = 1, last
                if( tb%oi(order(j), i) == 0 ) cycle
                if( abs(tb%os(order(j), i) - prevo) <= POLAR_ROW_FACTOR * tol ) near = .true.
            end do
            if( near )then
                nc%admitted(2) = nc%admitted(2) + 1
            else
                nc%bad(2) = nc%bad(2) + 1
            endif
        end do
        nc%lmiss = nbad
    end subroutine gate_shc

    ! gate D of one pick t against the oracle's o, the oracle's scores of the particle's references given: 0 the
    ! same, 1 admitted (both valid, their oracle scores within twice the tolerance), 2 unexplained
    pure integer function near_kind( t, o, oscores, tol ) result(code)
        integer,      intent(in) :: t, o
        real(real64), intent(in) :: oscores(:), tol
        code = 0
        if( t == o ) return
        code = 2
        if( t > 0 .and. o > 0 )then
            if( abs(oscores(t) - oscores(o)) <= POLAR_ROW_FACTOR * tol ) code = 1
        endif
    end function near_kind

    ! one decision of gate D's kind counted by its code
    subroutine count_pick( nc, kind, code )
        type(near_counts), intent(inout) :: nc
        integer,           intent(in)    :: kind, code
        nc%decisions(kind) = nc%decisions(kind) + 1
        if( code == 1 ) nc%admitted(kind) = nc%admitted(kind) + 1
        if( code == 2 ) nc%bad(kind) = nc%bad(kind) + 1
    end subroutine count_pick

    pure real(real64) function tolerance( obj )
        integer, intent(in) :: obj
        tolerance = merge(POLAR_CC_TOL, POLAR_SCORE_TOL, obj == OBJFUN_CC)
    end function tolerance

    ! gate D's counts of a seed against the frozen bounds
    subroutine report_near( label, nc, peak_bound, shc_bound )
        character(len=*),  intent(in) :: label
        type(near_counts), intent(in) :: nc
        integer,           intent(in) :: peak_bound, shc_bound
        write(*,'(a,i0,a,i0,a,i0,a,i0,a,i0,a,i0)') '    '//trim(label)//': gate D best pair and peaks ', &
            &nc%admitted(1), ' admitted, ', nc%bad(1), ' unexplained of ', nc%decisions(1), '; hill climb ', &
            &nc%admitted(2), ' admitted, ', nc%bad(2), ' unexplained of ', nc%decisions(2)
        call assert_int(0, nc%bad(1), 'strategy3D '//trim(label)//': gate D, every best pair and peak is the oracle''s '// &
            &'or a near-tie of its scores')
        call assert_int(0, nc%bad(2), 'strategy3D '//trim(label)//': gate D, every hill climb is the oracle''s or '// &
            &'explained by a score near the threshold')
        call assert_true(nc%admitted(1) <= peak_bound, 'strategy3D '//trim(label)//': the admitted near-ties of '// &
            &'the best pair and peaks are within the frozen bound')
        call assert_true(nc%admitted(2) <= shc_bound, 'strategy3D '//trim(label)//': the admitted near-threshold '// &
            &'climbs are within the frozen bound')
        call assert_true(real(peak_bound, real64) <= NEAR_CEILING * real(nc%decisions(1), real64) .and. &
            &real(shc_bound, real64) <= NEAR_CEILING * real(nc%decisions(2), real64), 'strategy3D '// &
            &trim(label)//': the near-tie bounds are within 1 % of the decisions')
    end subroutine report_near

    ! gates L and D of every reduction on the current device's own table at the device's tolerances, the same search
    ! repeated in the same bits, and the decisions of the host route against the device's under gate D's rule; a
    ! digest line per configuration for the comparison of two invocations
    subroutine judge_device_seed( fx, obj, tbh, nc, dname )
        type(strategy3D_fixture), intent(in)    :: fx
        integer,                  intent(in)    :: obj
        type(seed_tables),        intent(in)    :: tbh
        type(near_counts),        intent(inout) :: nc
        character(len=*),         intent(in)    :: dname
        type(strategy3D_table) :: dev, again, host
        type(seed_tables)      :: tbd
        character(len=64)      :: label
        integer                :: ic, red, k, nback, i, nrep
        integer(int64)         :: dig
        write(label,'(a,a,i0,a)') trim(merge('cc     ', 'euclid ', obj == OBJFUN_CC)), ' seed=', fx%seed, ' '//dname
        write(*,'(a)') 'judge_device_seed '//trim(label)
        tbd     = tbh
        tbd%tol = merge(POLAR_CC_TOL_DEV, POLAR_SCORE_TOL_DEV, obj == OBJFUN_CC)
        nback   = 0
        nrep    = 0
        do ic = 1, size(DEV_REDS)
            red = DEV_REDS(ic)
            k   = DEV_KS(ic)
            dev = strategy3D_table(l_mlx=.true., cc_objfun=obj, reduce=red, npeaks=k, l_rows=.true., nslots=1 + mod(ic, 2))
            call fill_strategy3D_table(fx, dev)
            call assert_int(0, len(dev%msg), 'strategy3D '//trim(label)//': the MLX branch runs: '//dev%msg)
            if( len(dev%msg) > 0 ) cycle
            tbd%rs = real(dev%tab_scores, real64)
            tbd%ri = dev%tab_irots
            select case( red )
                case( STRATEGY3D_REDUCE%greedy )
                    call gate_greedy(obj, dev%os, tbd, nc)
                case( STRATEGY3D_REDUCE%peaks )
                    call gate_peaks(obj, dev%os, tbd, k, nc)
                case default
                    call gate_shc(fx, obj, dev%os, tbd, nc)
            end select
            call assert_int(0, nc%lmiss, 'strategy3D '//trim(label)//': gate L on the device''s table, reduction '// &
                &trim(red_name(red)))
            ! decision 21 within the invocation, and its digest for the comparison of two
            ! the repeat on the calibration's seed; every seed's digest is compared over two invocations
            if( fx%seed == SEEDS(1) )then
                again = dev
                call fill_strategy3D_table(fx, again)
                if( .not. same_search(dev, again) ) nrep = nrep + 1
            endif
            dig = DIGEST0
            call digest_bits(dig, transfer(dev%tab_scores, [0_int32]))
            call digest_bits(dig, int(reshape(dev%tab_irots, [size(dev%tab_irots)]), int32))
            call digest_bits(dig, int(dev%os%ref, int32))
            call digest_bits(dig, int(dev%os%nevals, int32))
            call digest_bits(dig, transfer(dev%os%corr, [0_int32]))
            write(*,'(a,i0,a,z16.16)') '    digest strategy3D '//trim(label)//' '//trim(red_name(red))//' k=', k, ' ', dig
            ! the host route's decisions against the device's
            host = strategy3D_table(cc_objfun=obj, reduce=red, npeaks=k)
            call fill_strategy3D_table(fx, host)
            do i = 1, PH_NPTCLS
                if( near_kind(host%os%ref(i), dev%os%ref(i), tbh%os(:, i), tbd%tol) == 2 ) nback = nback + 1
                if( red == STRATEGY3D_REDUCE%shc .and. host%os%ref(i) == dev%os%ref(i) .and. &
                    &host%os%nevals(i) /= dev%os%nevals(i) ) nback = nback + 1
            end do
        end do
        call assert_int(0, nrep, 'strategy3D '//trim(label)//': the same search on the device gives the same bits '// &
            &'(table, references, scores, references evaluated)')
        call assert_int(0, nback, 'strategy3D '//trim(label)//': the host route''s and the device''s decisions agree '// &
            &'under gate D''s rule')
    end subroutine judge_device_seed

    ! whether two searches found the same bits: the table, and every orientation and peak
    logical function same_search( a, b )
        type(strategy3D_table), intent(in) :: a, b
        same_search = all(bits_equal(a%tab_scores, b%tab_scores)) .and. all(a%tab_irots == b%tab_irots) .and. &
            &all(a%os%ref == b%os%ref) .and. all(a%os%inpl == b%os%inpl) .and. all(a%os%nevals == b%os%nevals) .and. &
            &all(bits_equal(a%os%corr, b%os%corr))
        if( .not. same_search ) return
        if( allocated(a%os%peak_ref) ) same_search = all(a%os%peak_ref == b%os%peak_ref) .and. &
            &all(bits_equal(a%os%peak_corr, b%os%peak_corr))
    end function same_search

    pure function red_name( red ) result(name)
        integer, intent(in) :: red
        character(len=6) :: name
        name = 'shc'
        if( red == STRATEGY3D_REDUCE%greedy ) name = 'greedy'
        if( red == STRATEGY3D_REDUCE%peaks ) name = 'peaks'
    end function red_name

    ! the reductions a calculator returns on the device, before any strategy reads them, against the oracle's
    ! reductions of the block's own table exactly: the best k with more peaks than references (zeros beyond them,
    ! never a padded reference), the hill climb with the fixture's previous references; and the same block queued
    ! twice on one calculator gives the same bits
    subroutine test_device_raw( fx, obj, dname )
        type(strategy3D_fixture), intent(in) :: fx
        integer,                  intent(in) :: obj
        character(len=*),         intent(in) :: dname
        type(polarft_calc)            :: pftc
        type(polar_block_peaks)       :: p1, p2
        character(len=:), allocatable :: msg
        integer,          allocatable :: iptcls(:), ranks(:,:), order(:), ek(:)
        real(real32),     allocatable :: temps(:)
        character(len=48)             :: label
        integer                       :: h, b, j, nbad, nrep, k, pk(2)
        real(real64)                  :: prevc
        label = trim(merge('cc     ', 'euclid ', obj == OBJFUN_CC))//' '//dname
        write(*,'(a)') 'test_device_raw '//trim(label)
        call polarft_host_calc(fx%polarft_host_fixture, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, &
            &l_mlx=.true., cc_objfun=obj), pftc, msg)
        call assert_int(0, len(msg), 'strategy3D '//trim(label)//': the device''s calculator is made: '//msg)
        if( len(msg) > 0 ) return
        call pftc%set_block_options(.true., .false.)
        k    = PH_NREFS + 10
        nbad = 0
        nrep = 0
        do h = 1, 2
            iptcls = pack([(b, b = 1, PH_NPTCLS)], [(mod(b, 2) == 2 - h, b = 1, PH_NPTCLS)])
            temps  = [(0._real32, b = 1, size(iptcls))]
            call pftc%set_block_reduction(STRATEGY3D_REDUCE%peaks, k)
            call pftc%submit_block(1, size(iptcls), iptcls, temps)
            call pftc%collect_block_peaks(1, p1)
            call pftc%submit_block(1, size(iptcls), iptcls, temps)
            call pftc%collect_block_peaks(1, p2)
            if( len(pftc%message()) > 0 ) nbad = nbad + 1
            if( .not. all(bits_equal(p1%table_scores, p2%table_scores)) .or. any(p1%refs /= p2%refs) ) nrep = nrep + 1
            do b = 1, size(iptcls)
                ek = valid_best_k(real(p1%table_scores(:, b), real64), p1%table_irots(:, b), k)
                if( any(p1%refs(:, b) /= ek) .or. p1%nevals(b) /= PH_NREFS ) nbad = nbad + 1
                do j = 1, k
                    if( ek(j) == 0 ) cycle
                    if( p1%inpls(j, b) /= p1%table_irots(ek(j), b) ) nbad = nbad + 1
                end do
            end do
            allocate(ranks(PH_NREFS, size(iptcls)))
            do b = 1, size(iptcls)
                order = expected_order(fx%seed, iptcls(b), fx%ref_full, fx%prev_refs(iptcls(b)))
                do j = 1, PH_NREFS
                    ranks(order(j), b) = j
                end do
            end do
            call pftc%set_block_reduction(STRATEGY3D_REDUCE%shc, 1)
            call pftc%set_prev_refs(fx%prev_refs(iptcls), ranks)
            call pftc%submit_block(1, size(iptcls), iptcls, temps)
            call pftc%collect_block_peaks(1, p1)
            if( len(pftc%message()) > 0 ) nbad = nbad + 1
            do b = 1, size(iptcls)
                order = expected_order(fx%seed, iptcls(b), fx%ref_full, fx%prev_refs(iptcls(b)))
                prevc = 0._real64
                if( p1%table_irots(fx%prev_refs(iptcls(b)), b) > 0 ) prevc = max(0._real64, &
                    &real(p1%table_scores(fx%prev_refs(iptcls(b)), b), real64))
                pk = valid_shc(real(p1%table_scores(:, b), real64), p1%table_irots(:, b), order, prevc)
                if( p1%refs(1, b) /= pk(1) .or. p1%nevals(b) /= pk(2) ) nbad = nbad + 1
            end do
            deallocate(ranks)
        end do
        call pftc%kill()
        call assert_int(0, nbad, 'strategy3D '//trim(label)//': the device''s own reductions are the oracle''s of its '// &
            &'table exactly (no padded reference, zeros beyond the valid ones, the hill climb in the keyed order)')
        call assert_int(0, nrep, 'strategy3D '//trim(label)//': a block queued twice on one calculator gives the same '// &
            &'bits')
    end subroutine test_device_raw

    ! the device's reductions on handmade tables (the handmade columns of test_columns, a particle per previous
    ! reference): the oracle's reductions of the same table exactly, ties to the lower index, invalid entries never
    ! picked, zeros beyond the valid ones, the hill climb's previous score clamped at 0
    subroutine test_device_columns( fx, dname )
        type(strategy3D_fixture), intent(in) :: fx
        character(len=*),         intent(in) :: dname
        type(polarft_workspace)   :: ws
        type(polarft_block_spec)  :: blk
        type(polar_block_peaks)   :: peaks
        real(real32)              :: corrs(PH_NREFS)
        integer                   :: inpls(PH_NREFS)
        real(real32), allocatable :: sc(:,:)
        integer,      allocatable :: ir(:,:), order(:), ek(:)
        integer                   :: ic, b, nb, ik, j, nbad, pk(2)
        real(real64)              :: prevc
        write(*,'(a)') 'test_device_columns '//dname
        nb = (PH_NREFS + 2) / 3
        allocate(sc(PH_NREFS, nb), ir(PH_NREFS, nb))
        nbad = 0
        do ic = 1, 5
            call column(ic, corrs, inpls)
            where( inpls == 0 ) corrs = POLAR_SCORE_INVALID
            do b = 1, nb
                sc(:, b) = corrs
                ir(:, b) = inpls
            end do
            ! the best pair and the best k
            blk        = polarft_block_spec(reduce=STRATEGY3D_REDUCE%greedy, npeaks=1)
            call ws%reduce_table(blk, sc, ir, peaks)
            if( len(ws%message()) > 0 ) nbad = nbad + 1
            if( any(peaks%refs(1, :) /= valid_greedy(real(corrs, real64), inpls)) ) nbad = nbad + 1
            do ik = 1, size(KS)
                blk = polarft_block_spec(reduce=STRATEGY3D_REDUCE%peaks, npeaks=KS(ik))
                call ws%reduce_table(blk, sc, ir, peaks)
                ek = valid_best_k(real(corrs, real64), inpls, KS(ik))
                do b = 1, nb
                    if( any(peaks%refs(:, b) /= ek) ) nbad = nbad + 1
                    do j = 1, KS(ik)
                        if( ek(j) == 0 ) cycle
                        if( peaks%inpls(j, b) /= inpls(ek(j)) .or. .not. bits_equal(peaks%corrs(j, b), corrs(ek(j))) ) &
                            &nbad = nbad + 1
                    end do
                end do
            end do
            ! the hill climb from every third reference, particle b's order keyed as on the host
            blk = polarft_block_spec(reduce=STRATEGY3D_REDUCE%shc, npeaks=1)
            allocate(blk%ranks(PH_NREFS, nb), blk%prev_refs(nb))
            do b = 1, nb
                blk%prev_refs(b) = 1 + 3 * (b - 1)
                order = expected_order(fx%seed, b, fx%ref_full, blk%prev_refs(b))
                do j = 1, PH_NREFS
                    blk%ranks(order(j), b) = j
                end do
            end do
            call ws%reduce_table(blk, sc, ir, peaks)
            if( len(ws%message()) > 0 ) nbad = nbad + 1
            do b = 1, nb
                order = expected_order(fx%seed, b, fx%ref_full, blk%prev_refs(b))
                prevc = 0._real64
                if( inpls(blk%prev_refs(b)) > 0 ) prevc = max(0._real64, real(corrs(blk%prev_refs(b)), real64))
                pk = valid_shc(real(corrs, real64), inpls, order, prevc)
                if( peaks%refs(1, b) /= pk(1) .or. peaks%nevals(b) /= pk(2) ) nbad = nbad + 1
            end do
        end do
        call assert_int(0, nbad, 'strategy3D '//dname//': on handmade tables the device''s best pair, best k and hill '// &
            &'climb are the oracle''s reductions exactly')
        blk = polarft_block_spec(reduce=STRATEGY3D_REDUCE%shc, npeaks=1)
        call ws%reduce_table(blk, sc, ir, peaks)
        call assert_true(index(ws%message(), 'ranks and the previous references') > 0, 'strategy3D '//dname//': the '// &
            &'device''s hill climb without ranks is refused: '//ws%message())
        blk = polarft_block_spec(reduce=STRATEGY3D_REDUCE%peaks, npeaks=0)
        call ws%reduce_table(blk, sc, ir, peaks)
        call assert_true(index(ws%message(), 'one peak at least') > 0, 'strategy3D '//dname//': no peaks are refused: '// &
            &ws%message())
        call ws%kill()
    end subroutine test_device_columns

    ! a team of four finds the bytes of one thread for every objective and reduction; one thread's lines are written
    subroutine test_team_and_lines( fx )
        type(strategy3D_fixture), intent(in) :: fx
        type(strategy3D_table) :: one, team
        integer                :: io, ired, obj, red
        logical                :: same
        write(*,'(a,i0)') 'test_team_and_lines seed=', fx%seed
        do io = 1, 2
            obj = merge(OBJFUN_CC, OBJFUN_EUCLID, io == 1)
            do ired = 1, 3
                red  = REDS(ired)
                one  = strategy3D_table(nthr=1, cc_objfun=obj, reduce=red)
                team = strategy3D_table(nthr=NTEAM, cc_objfun=obj, reduce=red)
                call fill_strategy3D_table(fx, one)
                call fill_strategy3D_table(fx, team)
                call assert_true(len(one%msg) == 0 .and. len(team%msg) == 0, 'strategy3D: one thread and a team run: '// &
                    &one%msg//team%msg)
                if( len(one%msg) > 0 .or. len(team%msg) > 0 ) cycle
                call write_strategy3D_table(fx, one)
                same = all(one%os%ref == team%os%ref) .and. all(one%os%inpl == team%os%inpl) .and. &
                    &all(one%os%nevals == team%os%nevals) .and. all(bits_equal(one%os%corr, team%os%corr))
                if( red == STRATEGY3D_REDUCE%peaks ) same = same .and. all(one%os%peak_ref == team%os%peak_ref) .and. &
                    &all(one%os%peak_inpl == team%os%peak_inpl) .and. &
                    &all(bits_equal(one%os%peak_corr, team%os%peak_corr))
                call assert_true(same, 'strategy3D: a team of four finds the orientations of one thread, byte for byte')
            end do
        end do
    end subroutine test_team_and_lines

    ! a batch of every other particle in reverse finds each particle's orientation of the whole batch: nothing is
    ! keyed by a particle's place in its batch
    subroutine test_places( fx )
        type(strategy3D_fixture), intent(in) :: fx
        type(polarft_calc), target      :: pftc
        type(strategy3D_batch)          :: bat
        type(parameters)                :: params
        type(oris)                      :: whole, part
        character(len=:),   allocatable :: msg
        integer,            allocatable :: sub(:)
        integer                         :: ired, i, nbad
        write(*,'(a)') 'test_places'
        params = parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, l_mlx=.false., cc_objfun=OBJFUN_CC)
        call polarft_host_calc(fx%polarft_host_fixture, params, pftc, msg)
        call assert_int(0, len(msg), 'strategy3D: the places'' calculator is made: '//msg)
        if( len(msg) > 0 ) return
        sub  = [(i, i = PH_NPTCLS, 2, -2)]
        nbad = 0
        do ired = 1, size(REDS)
            call bat%new(params, pftc, [(i, i = 1, PH_NPTCLS)], REDS(ired))
            call bat%set_draw_keys(fx%seed, fx%ref_full)
            whole%ref = fx%prev_refs
            call bat%srch_batch(whole)
            call bat%new(params, pftc, sub, REDS(ired))
            call bat%set_draw_keys(fx%seed, fx%ref_full)
            part%ref = fx%prev_refs
            call bat%srch_batch(part)
            call assert_int(0, len(bat%message()), 'strategy3D: a batch of a subset runs: '//bat%message())
            if( len(bat%message()) > 0 ) cycle
            if( any(whole%ref(sub) /= part%ref(sub)) .or. any(whole%inpl(sub) /= part%inpl(sub)) .or. &
                &any(whole%nevals(sub) /= part%nevals(sub)) ) nbad = nbad + 1
            if( REDS(ired) == STRATEGY3D_REDUCE%peaks )then
                if( any(whole%peak_ref(:, sub) /= part%peak_ref(:, sub)) ) nbad = nbad + 1
            endif
        end do
        call assert_int(0, nbad, 'strategy3D: every other particle in reverse finds the orientations of the whole '// &
            &'batch, for every reduction')
        call bat%kill()
        call pftc%kill()
    end subroutine test_places

    ! the batch refuses no peaks, a repeated particle, an unknown reduction, its MLX branch on a host calculator, a
    ! search without keys and a hill climb without previous references
    subroutine test_refusals( fx )
        type(strategy3D_fixture), intent(in) :: fx
        type(polarft_calc), target      :: pftc
        type(strategy3D_batch)          :: bat
        type(parameters)                :: params
        type(oris)                      :: os
        character(len=:),   allocatable :: msg
        integer                         :: i
        write(*,'(a)') 'test_refusals'
        params = parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, l_mlx=.false.)
        call polarft_host_calc(fx%polarft_host_fixture, params, pftc, msg)
        call assert_int(0, len(msg), 'strategy3D: the refusals'' calculator is made: '//msg)
        if( len(msg) > 0 ) return
        call bat%new(parameters(pftsz=PH_PFTSZ, nthr=1, l_mlx=.false., npeaks=0), pftc, [1, 2], STRATEGY3D_REDUCE%peaks)
        call assert_true(index(bat%message(), 'npeaks is at least 1') > 0, 'strategy3D: no peaks are refused: '// &
            &bat%message())
        call bat%new(params, pftc, [1, 2, 1], STRATEGY3D_REDUCE%greedy)
        call assert_true(index(bat%message(), 'repeat') > 0, 'strategy3D: a batch repeating a particle is refused: '// &
            &bat%message())
        call bat%new(params, pftc, [1, 2], 7)
        call assert_true(index(bat%message(), 'greedy, peaks or shc') > 0, 'strategy3D: an unknown reduction is '// &
            &'refused: '//bat%message())
        call bat%new(parameters(pftsz=PH_PFTSZ, nthr=1, l_mlx=.true.), pftc, [1, 2], STRATEGY3D_REDUCE%greedy)
        call bat%set_draw_keys(fx%seed, fx%ref_full)
        allocate(os%ref(PH_NPTCLS))
        os%ref = fx%prev_refs
        call bat%srch_batch(os)
        call assert_true(index(bat%message(), 'MLX backend') > 0, 'strategy3D: the MLX branch refuses a calculator '// &
            &'on the host backend: '//bat%message())
        deallocate(os%ref)
        call bat%new(params, pftc, [(i, i = 1, PH_NPTCLS)], STRATEGY3D_REDUCE%shc)
        call assert_int(0, len(bat%message()), 'strategy3D: a hill climb''s batch is made: '//bat%message())
        allocate(os%ref(PH_NPTCLS))
        os%ref = fx%prev_refs
        call bat%srch_batch(os)
        call assert_true(index(bat%message(), 'no keys') > 0, 'strategy3D: a search without keys is refused: '// &
            &bat%message())
        call bat%set_draw_keys(fx%seed, fx%ref_full)
        os%ref(3) = 0
        call bat%srch_batch(os)
        call assert_true(index(bat%message(), 'previous') > 0 .and. .not. allocated(os%inpl), 'strategy3D: a hill '// &
            &'climb without a particle''s previous reference is refused and finds nothing: '//bat%message())
        call bat%kill()
        call pftc%kill()
    end subroutine test_refusals

end module mlxf_toy_strategy3D_tester
