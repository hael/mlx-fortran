!@descr: tests of the toy continuous polar searches: the engine fed the oracle's terms against the oracle's solve, the recovery of planted poses, the transaction's branches, repeatability and independence of the batch and the team, the middle fixture
! The engine with the bounded problem and opt_lm's stops, fed the oracle's terms, ends where the oracle's solve ends.
! pftc_shsrch_grad on the host calculators of the small fixtures recovers the planted poses (on seed 1 within the
! ceilings of the oracle's minimiser, and on every seed the oracle's objective there within POLAR_CONT_REC_OBJ_TOL of
! its minimum),
! returns the seed in each of the transaction's branches bit for bit, and
! gives every solve the same bits alone, in a batch of 64 and under teams of one and four. The named-only sub-suite
! holds the middle fixture's sections, terms and recovery to their frozen measures; the judged one measures the
! control's four quantities against the oracle of each search's cell on the judged set. Host only.
module mlxf_toy_pftc_shsrch_grad_tester
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan, ieee_is_nan
!$ use omp_lib,                 only: omp_get_max_threads, omp_set_num_threads
use mlxf,                       only: mlx_set_default_device, mlx_default_device, MLX_DEVICES
use mlxf_test_defs,             only: LM_REQUEST_NONE, LM_REQUEST_TRIAL, POLAR_CONT_SOLVES, POLAR_CONT_MAXITS, &
                                      POLAR_CONT_FACTR, POLAR_CONT_PGTOL, POLAR_CONT_TRS, POLAR_CONT_TILT_BOUND, &
                                      POLAR_CONT_SOLVE_TOL, POLAR_CONT_REC_CEIL, POLAR_CONT_REC_OBJ_TOL, &
                                      POLAR_CONT_REC_ERR, POLAR_CONT_CEIL_SIZES, POLAR_CONT_N64_SECT_ERR, &
                                      POLAR_CONT_N64_TERM_ERR, POLAR_CONT_N64_REC_ERR, POLAR_CONT_DEV_N64_SECT_ERR, &
                                      POLAR_CONT_DEV_N64_TERM_ERR, POLAR_CONT_DEV_FACTOR, POLAR_ROW_FACTOR, &
                                      ELEM_SEED_CALIBRATION, polar_cont_fixture, oracle_polar_cont_spec, &
                                      oracle_polar_cont_outcome, polar_cont_solve_batch, polar_cont_round, &
                                      polar_cont_terms, POLAR_CONT_REF_FACTR, POLAR_CONT_REF_MAXITS, SHSRCH_MAX_EVALS, &
                                      JUDGED_NSEEDS, JUDGED_NSEARCH, JUDGED_DENSE, JUDGED_NEIGH, JUDGED_LOGP_TOL, &
                                      JUDGED_BARS, JUDGED_NFORMS, CELL_FORMS, CELL_FORM_NAMES, judged_search, &
                                      judged_measures, judged_profile, polar_cell_rows, polar_cell_batch, &
                                      CELL_PATCH_HALF, CELL_PATCH_NODES, CELL_FITS, POLAR_FIXTURE_ERR_CPU
use mlxf_toy_lm_solver,         only: lm_state, lm_begin, lm_advance, lm_answer
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_cartft_calc,       only: cartft_calc
use mlxf_toy_polarft_cont_calc, only: polarft_cont_calc
use mlxf_toy_pftc_shsrch_grad,  only: pftc_shsrch_grad, bounded_problem, bounded_lm_options
use mlxf_oracle_polar_cont,     only: oracle_polar_cont
use mlxf_oracle_polar_objfun,   only: oracle_polar_pair
use mlxf_polar_judged_fixture,  only: judged_set, judged_measure
use mlxf_polar_cont_fixture,    only: polar_cont_small_fixture, polar_cont_middle_fixture, polar_cont_oracle_particle, &
                                      polar_cont_host_calcs, polar_cont_device_calcs, polar_cont_measure_sections, &
                                      polar_cont_measure_terms, polar_cont_compare_terms, polar_cont_round_terms
use mlxf_test_reduce,           only: nan_max, nan_maxval
use mlxf_test_utils,            only: assert_true, assert_int, bits_equal, family_seeds, digest_bits, test_devices, &
                                      device_name
use mlxf_test_fftw,             only: fftw_available
implicit none
private
public :: run_all_pftc_shsrch_grad_tests, run_all_pftc_shsrch_grad_n64_tests, run_all_pftc_shsrch_grad_device_tests, &
       run_all_pftc_shsrch_grad_n64_device_tests, run_all_pftc_shsrch_grad_fused_tests, &
       run_all_pftc_shsrch_grad_judged_tests

! the displacement of a start from the planted pose (shift x, shift y, rotation index, tilt x, tilt y), and the lower
! shift bound's distance above the planted shift in the start on a bound
real(real64),     parameter :: DISPLACE(5)    = [0.6_real64, -0.45_real64, 0.7_real64, 0.03_real64, -0.025_real64]
real(real64),     parameter :: BOUND_ABOVE    = 0.5_real64
! per solve (POLAR_CONT_SOLVES) its variables, and the names of the solves and of the recovery's measures
integer,          parameter :: NVARS(3)       = [2, 3, 5]
character(len=*), parameter :: SOLVE_NAMES(3) = [character(len=5) :: 'shift', 'joint', 'view']
character(len=*), parameter :: REC_NAMES(3)   = [character(len=8) :: 'shift', 'rotation', 'tilts']
character(len=*), parameter :: TERM_NAMES(3)  = [character(len=9) :: 'objective', 'gradient', 'matrix']
! the starts of the recovery: the planted shift displaced by START_SHIFT, the planted grid rotation, zero tilts;
! the repeatability's batch: every particle from NSTART starts about it, the shift displaced on a circle
real(real64),     parameter :: START_SHIFT(2) = [0.6_real64, -0.45_real64]
integer,          parameter :: NSTART         = 8
! the device's solves of a batch also run alone: every ALONE_STRIDE-th (a batch of one costs a tile of its own)
integer,          parameter :: ALONE_STRIDE   = 4
real(real64),     parameter :: START_RADIUS   = 0.6_real64
! the transaction's cases: the prior's variance (so heavy that no gain is material), the margin of a shift bound
! inside the planted shift, the disk inside the planted shift, the seed's distance in cells from the planted rotation
real(real32),     parameter :: HEAVY_SIGMA2   = 1.e-8_real32
real(real64),     parameter :: BOUND_INSIDE   = 0.3_real64
real(real32),     parameter :: SMALL_DISK     = 0.25_real32
integer,          parameter :: FAR_CELLS      = 3
! the cell's refinement: a cell's offset from the planted shift (near enough that the cell's scan takes the planted
! rotation on the small fixture) and the map's step; the cell of a particle planted at the origin and its step (the
! box about it excludes the origin); the disk's radius as a share of the planted shift's length
real(real64),     parameter :: CELL_OFFSET(2) = [0.15_real64, -0.1_real64]
real(real32),     parameter :: CELL_STEP      = 0.5_real32
real(real32),     parameter :: ORIGIN_CELL(2) = [0.6_real32, 0.5_real32]
real(real32),     parameter :: ORIGIN_STEP    = 0.4_real32
real(real64),     parameter :: DISK_SHARE     = 0.5_real64

contains

    subroutine run_all_pftc_shsrch_grad_tests
        integer, allocatable :: seeds(:)
        integer              :: is
        write(*,'(a)') '**** running all pftc_shsrch_grad tests ****'
        call test_engine_fed_oracle(POLAR_CONT_SOLVES%shift)
        call test_engine_fed_oracle(POLAR_CONT_SOLVES%joint)
        call test_engine_fed_oracle(POLAR_CONT_SOLVES%view)
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous recovery fixtures need FFTW'
            return
        endif
        seeds = family_seeds()
        do is = 1, size(seeds)
            call test_recovery(POLAR_CONT_SOLVES%shift, seeds(is), .false.)
            call test_recovery(POLAR_CONT_SOLVES%joint, seeds(is), .false.)
            call test_recovery(POLAR_CONT_SOLVES%view, seeds(is), .false.)
        end do
        call test_transaction
        do is = 1, size(seeds)
            call test_cell(seeds(is))
            call test_cell_forms(seeds(is))
        end do
        call test_repeatability(POLAR_CONT_SOLVES%shift)
        call test_repeatability(POLAR_CONT_SOLVES%joint)
        call test_repeatability(POLAR_CONT_SOLVES%view)
    end subroutine run_all_pftc_shsrch_grad_tests

    ! the judged set (named only: an oracle of the cell a search, 24,000 searches): on each seed, with the fixture's
    ! noise and without, every search's forms (the control, the origin from the row, the patch on the device) and oracle
    ! printed; held per search and form: the oracle no worse than the form (its box holds the form's), the form's
    ! score its loss in double precision at its pose; on the noisy set every form within the frozen bars of decision
    ! 19 (JUDGED_BARS). The control's bars printed again from the noisy seeds
    subroutine run_all_pftc_shsrch_grad_judged_tests
        type(judged_search), allocatable :: s(:)
        type(judged_measures)            :: m(JUDGED_NSEEDS, 2, 2, JUDGED_NFORMS)
        type(judged_profile)             :: prof
        character(len=:),    allocatable :: msg
        character(len=*),    parameter   :: NOISE(2) = [character(len=10) :: 'noisy', 'noise-free']
        character(len=*),    parameter   :: CASES(2) = [character(len=5) :: 'dense', 'neigh']
        real(real64)                     :: excess, sc_err
        integer                          :: seed, inz, ic, k, nbad, f
        write(*,'(a)') '**** running all pftc_shsrch_grad_judged tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the judged set needs FFTW'
            return
        endif
        do seed = 1, JUDGED_NSEEDS
            do inz = 1, 2
                call judged_set(seed, inz == 1, s, prof, msg)
                call assert_int(0, len(msg), 'the judged set of seed '//itoa(seed)//' ('//trim(NOISE(inz))//') is made: '// &
                    &msg)
                if( len(msg) > 0 ) return
                excess = 0._real64
                sc_err = 0._real64
                nbad   = 0
                do k = 1, size(s)
                    if( .not. s(k)%valid )then
                        nbad = nbad + 1
                        cycle
                    endif
                    do f = 1, JUDGED_NFORMS
                        excess = nan_max(excess, (s(k)%d_o - s(k)%d_s(f)) / max(1._real64, abs(s(k)%d_s(f))))
                        sc_err = nan_max(sc_err, abs(exp(-max(0._real64, s(k)%d_s(f))) - real(s(k)%score_s(f), real64)))
                        write(*,'(a,i0,1x,a,1x,a,1x,a,1x,i0,1x,i0,1x,i0,3(1x,i0),3(1x,es23.16),4(1x,es12.5),4(1x,l1))') &
                            &'    judged ', seed, trim(NOISE(inz)), trim(CASES(s(k)%icase)), trim(CELL_FORM_NAMES(f)), k, &
                            &s(k)%pid, s(k)%iref, s(k)%irot_cell, s(k)%irot_s(f), s(k)%irot_o, s(k)%d_s(f), s(k)%d_o, &
                            &s(k)%d_origin, s(k)%temp, s(k)%temp * (s(k)%d_s(f) - s(k)%d_o), &
                            &norm2(s(k)%u_s(:, f) - s(k)%u_o), real(s(k)%stored, real64), s(k)%l_s(f), s(k)%l_o, &
                            &s(k)%upd_s(f), s(k)%upd_o
                    end do
                end do
                call assert_int(0, nbad, 'every search of seed '//itoa(seed)//' ('//trim(NOISE(inz))//') and its '// &
                    &'oracle answered')
                call assert_true(excess <= 1.e-6_real64, 'the oracle of the cell is no worse than every form (its '// &
                    &'largest excess '//es(excess)//')')
                call assert_true(sc_err <= 1.e-5_real64, 'every form''s score is its loss at its pose (largest '// &
                    &'difference '//es(sc_err)//')')
                do f = 1, JUDGED_NFORMS
                    write(*,'(a,i0,a,es12.5,a,i0,a,i0,a)') '    seed ', seed, ' '//trim(NOISE(inz))//' '// &
                        &trim(CELL_FORM_NAMES(f))//': thread-seconds ', prof%secs(f), ', scans ', prof%scans(1, f), ' (', &
                        &prof%scans(2, f), ' in the solver)'
                end do
                do ic = 1, 2
                    do f = 1, JUDGED_NFORMS
                        m(seed, inz, ic, f) = judged_measure(s, merge(JUDGED_DENSE, JUDGED_NEIGH, ic == 1), f)
                        associate( q => m(seed, inz, ic, f) )
                            write(*,'(a,i0,a,i0,a,i0,a,f8.5,a,es12.5,a,es12.5,a,es12.5,a,i0,a,f8.5,a,i0,a,f8.5,a)') &
                                &'    measures seed ', seed, ' '//trim(NOISE(inz))//' '//trim(CASES(ic))//' '// &
                                &trim(CELL_FORM_NAMES(f))//': n ', q%n, ', S1 ', q%s1, ' (', real(q%s1, real64) / &
                                &real(max(1, q%n), real64), '), S2 ', q%s2, ' px (next ', q%s2_next, '), S1 largest ', &
                                &q%s1_max, ', S3 ', q%s3, ' (', real(q%s3, real64) / real(max(1, q%n), real64), '), S4 ', &
                                &q%s4, ' (', real(q%s4, real64) / real(max(1, q%n), real64), ')'
                            if( inz == 1 ) call assert_true(within_bars(q, JUDGED_BARS(:, ic)), 'the form '// &
                                &trim(CELL_FORM_NAMES(f))//' on seed '//itoa(seed)//' '//trim(CASES(ic))//' meets the '// &
                                &'frozen bars')
                        end associate
                    end do
                end do
            end do
        end do
        do ic = 1, 2
            call print_bars(m(:, 1, ic, CELL_FORMS%control), trim(CASES(ic)))
        end do
    end subroutine run_all_pftc_shsrch_grad_judged_tests

    ! whether a set's four quantities meet a case's bars (S1, S2, S3, S4)
    pure logical function within_bars( q, bars )
        type(judged_measures), intent(in) :: q
        real(real64),          intent(in) :: bars(4)
        real(real64) :: n
        n           = real(max(1, q%n), real64)
        within_bars = real(q%s1, real64) / n <= bars(1) .and. q%s2 <= bars(2) .and. real(q%s3, real64) / n <= bars(3) &
            &.and. real(q%s4, real64) / n <= bars(4)
    end function within_bars

    ! decision 19's bars of a case from the noisy seeds' measures: each quantity's mean over the seeds plus twice its
    ! largest difference between seeds, and never below the mean plus one search (the set's resolution: one search
    ! of n for a share, the next search's distance for S2)
    subroutine print_bars( m, label )
        type(judged_measures), intent(in) :: m(:)
        character(len=*),      intent(in) :: label
        character(len=*), parameter :: QNAMES(3) = [character(len=2) :: 'S1', 'S3', 'S4']
        real(real64)                :: q(size(m), 3), mean, spread, nmean, s2next
        integer                     :: j
        do j = 1, size(m)
            q(j, 1) = real(m(j)%s1, real64) / real(max(1, m(j)%n), real64)
            q(j, 2) = real(m(j)%s3, real64) / real(max(1, m(j)%n), real64)
            q(j, 3) = real(m(j)%s4, real64) / real(max(1, m(j)%n), real64)
        end do
        nmean = sum(real(m%n, real64)) / real(size(m), real64)
        do j = 1, 3
            mean   = sum(q(:, j)) / real(size(m), real64)
            spread = maxval(q(:, j)) - minval(q(:, j))
            write(*,'(a,es12.5,a,es12.5,a,es12.5)') '    bar '//label//' '//QNAMES(j)//': mean ', mean, ', largest '// &
                &'difference ', spread, ', bar ', max(mean + 2._real64 * spread, mean + 1._real64 / nmean)
        end do
        mean   = sum(m%s2) / real(size(m), real64)
        spread = maxval(m%s2) - minval(m%s2)
        s2next = sum(m%s2_next) / real(size(m), real64)
        write(*,'(a,es12.5,a,es12.5,a,es12.5)') '    bar '//label//' S2 (px): mean ', mean, ', largest difference ', &
            &spread, ', bar ', max(mean + 2._real64 * spread, s2next)
    end subroutine print_bars

    ! the middle fixture (box 64, 72 samples a half ring, shells 2 to 25): its sections, the three solves' terms and
    ! their recovery, each held to its frozen measure; named only (a fixture's oracle transforms a 128-cube)
    subroutine run_all_pftc_shsrch_grad_n64_tests
        integer, allocatable :: seeds(:)
        integer              :: is
        write(*,'(a)') '**** running all pftc_shsrch_grad_n64 tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous n64 fixtures need FFTW'
            return
        endif
        seeds = family_seeds()
        do is = 1, size(seeds)
            call test_middle(POLAR_CONT_SOLVES%shift, seeds(is))
            call test_middle(POLAR_CONT_SOLVES%joint, seeds(is))
            call test_middle(POLAR_CONT_SOLVES%view, seeds(is))
        end do
    end subroutine run_all_pftc_shsrch_grad_n64_tests

    ! the device route's searches on every device: the recovery of planted poses by the lockstep batch (as the host's,
    ! against the oracle's reference solve), the transaction's branches on a batch of one, and every solve's bits alone,
    ! in a batch of 64 and on teams of one and four
    subroutine run_all_pftc_shsrch_grad_device_tests
        integer, allocatable :: devs(:), seeds(:)
        integer              :: id, is, original
        write(*,'(a)') '**** running all pftc_shsrch_grad_device tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous device recovery fixtures need FFTW'
            return
        endif
        call test_devices(devs)
        if( size(devs) == 0 ) return
        seeds    = family_seeds()
        original = mlx_default_device()
        do id = 1, size(devs)
            call mlx_set_default_device(devs(id))
            write(*,'(a)') '  on the '//device_name(devs(id))
            do is = 1, size(seeds)
                call test_recovery(POLAR_CONT_SOLVES%shift, seeds(is), .false., .true.)
                call test_recovery(POLAR_CONT_SOLVES%joint, seeds(is), .false., .true.)
                call test_recovery(POLAR_CONT_SOLVES%view, seeds(is), .false., .true.)
            end do
            call test_device_transaction
            call test_device_cell_refusal
            call test_device_cell_patch
            call test_device_repeatability(POLAR_CONT_SOLVES%shift)
            call test_device_repeatability(POLAR_CONT_SOLVES%joint)
            call test_device_repeatability(POLAR_CONT_SOLVES%view)
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_pftc_shsrch_grad_device_tests

    ! the fused forms on the GPU: the recovery of planted poses by the shift and view solves (the cut and the shift
    ! evaluation fused), every solve's bits alone, in a batch and on teams, and the fallback of a refused source to the
    ! graph form's bits
    subroutine run_all_pftc_shsrch_grad_fused_tests
        integer, allocatable :: devs(:), seeds(:)
        integer              :: is, original
        write(*,'(a)') '**** running all pftc_shsrch_grad_fused tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous fused recovery fixtures need FFTW'
            return
        endif
        call test_devices(devs)
        if( .not. any(devs == MLX_DEVICES%gpu) ) return
        seeds    = family_seeds()
        original = mlx_default_device()
        call mlx_set_default_device(MLX_DEVICES%gpu)
        write(*,'(a)') '  on the GPU'
        do is = 1, size(seeds)
            call test_recovery(POLAR_CONT_SOLVES%shift, seeds(is), .false., .true., .true.)
            call test_recovery(POLAR_CONT_SOLVES%view, seeds(is), .false., .true., .true.)
        end do
        call test_device_repeatability(POLAR_CONT_SOLVES%shift, .true.)
        call test_device_repeatability(POLAR_CONT_SOLVES%view, .true.)
        call test_fused_search_fallback(POLAR_CONT_SOLVES%shift)
        call test_fused_search_fallback(POLAR_CONT_SOLVES%view)
        call mlx_set_default_device(original)
    end subroutine run_all_pftc_shsrch_grad_fused_tests

    ! the batch of a solve with a kernel source MLX refuses gives the graph form's bits, entry by entry
    subroutine test_fused_search_fallback( solve )
        integer, intent(in) :: solve
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc),    target  :: cont
        type(pftc_shsrch_grad)              :: obj
        type(polar_cont_solve_batch)        :: graph, forced
        integer                             :: e, nbad
        write(*,'(a,a)') 'test_fused_search_fallback ', trim(SOLVE_NAMES(solve))
        fx = polar_cont_small_fixture(prob, solve, ELEM_SEED_CALIBRATION)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        call new_search(fx, pftc, cont, obj)
        call make_batch(fx, NSTART, graph)
        forced = graph
        call run_batch(obj, graph, 1, solve)
        call obj%set_eval_form(.true., refuse=.true.)
        call run_batch(obj, forced, 1, solve)
        nbad = 0
        do e = 1, size(graph%iptcl)
            if( .not. same_result(graph, forced, e) ) nbad = nbad + 1
        end do
        call assert_int(0, nbad, 'every '//trim(SOLVE_NAMES(solve))//' solve with a refused kernel source gives the '// &
            &'graph form''s bits')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_fused_search_fallback

    ! the middle fixture on every device: its sections (the view fixture), the three solves' terms and their recovery
    ! by the lockstep batch, each held to its frozen measure; named only
    subroutine run_all_pftc_shsrch_grad_n64_device_tests
        integer, allocatable :: devs(:), seeds(:)
        integer              :: id, is, original
        write(*,'(a)') '**** running all pftc_shsrch_grad_n64_device tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous device n64 fixtures need FFTW'
            return
        endif
        call test_devices(devs)
        if( size(devs) == 0 ) return
        seeds    = family_seeds()
        original = mlx_default_device()
        do id = 1, size(devs)
            call mlx_set_default_device(devs(id))
            write(*,'(a)') '  on the '//device_name(devs(id))
            do is = 1, size(seeds)
                call test_middle_device(POLAR_CONT_SOLVES%shift, seeds(is))
                call test_middle_device(POLAR_CONT_SOLVES%joint, seeds(is))
                call test_middle_device(POLAR_CONT_SOLVES%view, seeds(is))
            end do
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_pftc_shsrch_grad_n64_device_tests

    ! the middle fixture of solve and seed on the device: its sections, the solve's terms and its recovery
    subroutine test_middle_device( solve, seed )
        integer, intent(in) :: solve, seed
        type(oracle_polar_cont)              :: prob
        type(polar_cont_fixture)             :: fx
        type(polarft_calc),      target      :: pftc
        type(cartft_calc),       target      :: cftc
        type(polarft_cont_calc), target      :: cont
        type(polar_cont_round)               :: rnd
        type(polar_cont_terms),  allocatable :: td(:)
        real(real64)                         :: err(3)
        integer                              :: q
        write(*,'(a,a,a,i0)') 'test_middle_device ', trim(SOLVE_NAMES(solve)), ' seed ', seed
        fx = polar_cont_middle_fixture(prob, solve, seed)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        if( solve == POLAR_CONT_SOLVES%view )then
            call polar_cont_measure_sections(fx, prob, cont, err(1:2), rnd)
            call judge('device middle section', err(1), [POLAR_CONT_DEV_N64_SECT_ERR(1), POLAR_CONT_DEV_FACTOR], &
                &POLAR_CONT_CEIL_SIZES, seed)
            call judge('device middle tilt derivatives', err(2), [POLAR_CONT_DEV_N64_SECT_ERR(2), POLAR_CONT_DEV_FACTOR], &
                &POLAR_CONT_CEIL_SIZES, seed)
        endif
        call polar_cont_round_terms(fx, pftc, cont, rnd, td)
        call polar_cont_compare_terms(fx, prob, td, err)
        do q = 1, 3
            call judge('device middle '//trim(SOLVE_NAMES(solve))//' '//trim(TERM_NAMES(q)), err(q), &
                &[POLAR_CONT_DEV_N64_TERM_ERR(q, solve), POLAR_CONT_DEV_FACTOR], POLAR_CONT_CEIL_SIZES, seed)
        end do
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
        call test_recovery(solve, seed, .true., .true.)
    end subroutine test_middle_device

    ! the transaction's branches of the lockstep batch on a batch of one, as the host's handmade cases: a seed no solve
    ! improves materially, a solution pinned to a shift bound, a minimum beyond the rotation's bound, a non-finite cost
    subroutine test_device_transaction
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc),    target  :: cont
        type(pftc_shsrch_grad)              :: obj
        type(polar_cont_solve_batch)        :: b
        complex(real32), allocatable        :: ring(:,:)
        real(real32)                        :: lims(3, 2), xy(2)
        integer                             :: i, irot_in
        write(*,'(a)') 'test_device_transaction'
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%joint, ELEM_SEED_CALIBRATION)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        i = 1
        lims(1:2, 1) = -real(POLAR_CONT_TRS, real32)
        lims(1:2, 2) =  real(POLAR_CONT_TRS, real32)
        lims(3, :)   = [1._real32, real(2 * fx%pftsz, real32)]
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        call obj%set_shift_prior(HEAVY_SIGMA2, 1._real32)
        xy      = real(fx%planted(1:2, i) + START_SHIFT, real32)
        irot_in = nint(fx%planted(3, i))
        call entry_batch(fx, i, irot_in, xy, b)
        call run_batch(obj, b, 1, POLAR_CONT_SOLVES%joint)
        call assert_true(b%valid(1) .and. .not. b%improved(1) .and. seed_returned(b%cxy(:, 1), xy, &
            &[b%irot_out(1), irot_in], b%rotind_frac(1), b%initial_cost(1)), &
            &'a seed no solve improves materially returns its cell, shift and score on the device')
        lims(1, 2) = real(fx%planted(1, i) - BOUND_INSIDE, real32)
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        xy = real(fx%planted(1:2, i) - [1._real64, 0._real64], real32)
        call entry_batch(fx, i, irot_in, xy, b)
        call run_batch(obj, b, 1, POLAR_CONT_SOLVES%joint)
        call assert_true(b%valid(1) .and. .not. b%improved(1) .and. seed_returned(b%cxy(:, 1), xy, &
            &[b%irot_out(1), irot_in], b%rotind_frac(1), b%initial_cost(1)), &
            &'a solution pinned to a shift bound is refused on the device: the seed returns')
        lims(1, 2) = real(POLAR_CONT_TRS, real32)
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        xy      = real(fx%planted(1:2, i), real32)
        irot_in = 1 + modulo(nint(fx%planted(3, i)) + FAR_CELLS - 1, 2 * fx%pftsz)
        call entry_batch(fx, i, irot_in, xy, b)
        call run_batch(obj, b, 1, POLAR_CONT_SOLVES%joint)
        call assert_true(b%valid(1) .and. .not. b%improved(1) .and. seed_returned(b%cxy(:, 1), xy, &
            &[b%irot_out(1), irot_in], b%rotind_frac(1), b%initial_cost(1)), &
            &'a minimum beyond the rotation''s bound is out of reach on the device: the seed returns')
        irot_in = nint(fx%planted(3, i))
        ring = fx%ptcls(:, :, i)
        ring(1, fx%kfromto(1)) = cmplx(ieee_value(1._real32, ieee_quiet_nan), 0._real32, real32)
        call pftc%set_ptcl_pft(i, ring)
        call pftc%memoize_ptcls()
        xy = real(fx%planted(1:2, i), real32)
        call entry_batch(fx, i, irot_in, xy, b)
        call run_batch(obj, b, 1, POLAR_CONT_SOLVES%joint)
        call assert_true(.not. b%valid(1) .and. .not. b%improved(1) .and. bits_equal(b%cxy(1, 1), 0._real32) .and. &
            &all(bits_equal(b%cxy(2:3, 1), xy)) .and. b%irot_out(1) == irot_in, &
            &'a non-finite cost is invalid on the device: the seed returns with score zero')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_device_transaction

    ! every solve of a batch of 64 alone (a batch of one), in the batch on a team of one and twice on a team of four:
    ! the same bits; the digest of the results printed
    subroutine test_device_repeatability( solve, fused )
        integer, intent(in)           :: solve
        logical, optional, intent(in) :: fused
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc),    target  :: cont
        type(pftc_shsrch_grad)              :: obj
        type(polar_cont_solve_batch)        :: alone, one, four, again, sub
        integer                             :: e, nthr0, nbad
        integer(int64)                      :: digest
        write(*,'(a,a)') 'test_device_repeatability ', trim(SOLVE_NAMES(solve))
        nthr0 = 1
        !$ nthr0 = omp_get_max_threads()
        !$ call omp_set_num_threads(4)
        fx = polar_cont_small_fixture(prob, solve, ELEM_SEED_CALIBRATION)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        call new_search(fx, pftc, cont, obj)
        if( present(fused) ) call obj%set_eval_form(fused)
        call make_batch(fx, NSTART, alone)
        one   = alone
        four  = alone
        again = alone
        do e = 1, size(alone%iptcl), ALONE_STRIDE
            call pick_entry(alone, e, sub)
            call run_batch(obj, sub, 1, solve)
            call store_entry(sub, e, alone)
        end do
        call run_batch(obj, one, 1, solve)
        call run_batch(obj, four, 4, solve)
        call run_batch(obj, again, 4, solve)
        !$ call omp_set_num_threads(nthr0)
        nbad = 0
        do e = 1, size(alone%iptcl)
            if( mod(e - 1, ALONE_STRIDE) == 0 )then
                if( .not. same_result(alone, one, e) ) nbad = nbad + 1
                if( .not. same_result(alone, four, e) ) nbad = nbad + 1
            endif
            if( .not. same_result(one, four, e) ) nbad = nbad + 1
            if( .not. same_result(four, again, e) ) nbad = nbad + 1
        end do
        digest = 88172645463325252_int64
        do e = 1, size(one%iptcl)
            call digest_bits(digest, transfer(one%cxy(:, e), [0_int32]))
            call digest_bits(digest, transfer(one%xsol(:, e), [0_int32]))
            call digest_bits(digest, [int(one%irot_out(e), int32), int(one%nevals(e), int32)])
        end do
        write(*,'(a,a,a,z16.16)') '    digest of the device ', trim(SOLVE_NAMES(solve)), ' solves ', digest
        call assert_int(0, nbad, 'every device '//trim(SOLVE_NAMES(solve))//' solve gives the same bits in a batch of 64 and on teams '// &
            &'of one and four, twice, and every fourth one the same alone')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_device_repeatability

    ! the batch of the one solve of particle i from the seed cell irot_in at xy (the reference and, for the view, the
    ! drawn rotation of the particle's reference)
    subroutine entry_batch( fx, i, irot_in, xy, b )
        type(polar_cont_fixture),     intent(in)    :: fx
        integer,                      intent(in)    :: i, irot_in
        real(real32),                 intent(in)    :: xy(2)
        type(polar_cont_solve_batch), intent(out)   :: b
        allocate(b%iptcl(1), b%iref(1), b%irot(1), b%xy(2, 1), b%rref(3, 3, 1))
        b%iptcl(1)       = i
        b%iref(1)        = fx%iref(i)
        b%irot(1)        = irot_in
        b%xy(:, 1)       = xy
        b%rref(:, :, 1)  = fx%rref(:, :, fx%iref(i))
    end subroutine entry_batch

    ! entry e of a batch as a batch of one, and the results of that batch stored back into entry e
    subroutine pick_entry( batch, e, sub )
        type(polar_cont_solve_batch), intent(in)  :: batch
        integer,                      intent(in)  :: e
        type(polar_cont_solve_batch), intent(out) :: sub
        allocate(sub%iptcl(1), sub%iref(1), sub%irot(1), sub%xy(2, 1))
        sub%iptcl(1) = batch%iptcl(e)
        sub%iref(1)  = batch%iref(e)
        sub%irot(1)  = batch%irot(e)
        sub%xy(:, 1) = batch%xy(:, e)
        sub%sh_rot   = batch%sh_rot
        if( allocated(batch%rref) )then
            allocate(sub%rref(3, 3, 1))
            sub%rref(:, :, 1) = batch%rref(:, :, e)
        endif
    end subroutine pick_entry

    subroutine store_entry( sub, e, batch )
        type(polar_cont_solve_batch), intent(in)    :: sub
        integer,                      intent(in)    :: e
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer :: n
        n = size(batch%iptcl)
        if( .not. allocated(batch%irot_out) )then
            allocate(batch%irot_out(n), batch%cxy(3, n), batch%rotind_frac(n), batch%valid(n), batch%improved(n), &
                &batch%initial_cost(n), batch%xsol(5, n), batch%nevals(n), batch%niter(n), batch%naccepted(n))
            batch%rotind_frac  = 0._real64
            batch%valid        = .false.
            batch%improved     = .false.
            batch%initial_cost = 0._real64
            batch%xsol         = 0._real64
        endif
        batch%irot_out(e)     = sub%irot_out(1)
        batch%cxy(:, e)       = sub%cxy(:, 1)
        batch%rotind_frac(e)  = sub%rotind_frac(1)
        batch%valid(e)        = sub%valid(1)
        batch%improved(e)     = sub%improved(1)
        batch%initial_cost(e) = sub%initial_cost(1)
        batch%xsol(:, e)      = sub%xsol(:, 1)
        batch%nevals(e)       = sub%nevals(1)
        batch%niter(e)        = sub%niter(1)
        batch%naccepted(e)    = sub%naccepted(1)
    end subroutine store_entry

    ! per particle of the small fixture of seed 1, from the displaced start and from a start on the lower shift bound
    ! (the bound above the planted shift, so the gradient points outward): the engine's solution within
    ! POLAR_CONT_SOLVE_TOL of the oracle's, the same accepted steps, and the bound's coordinate kept on the bound
    subroutine test_engine_fed_oracle( solve )
        integer, intent(in) :: solve
        type(oracle_polar_cont)         :: prob
        type(polar_cont_fixture)        :: fx
        type(oracle_polar_cont_spec)    :: spec
        type(oracle_polar_cont_outcome) :: out
        type(bounded_problem)           :: problem
        real(real64)                    :: x0(5), xo(5), worst, moved
        integer                         :: i, start, n, nsteps(2), nmiss, ntotal
        logical                         :: frozen
        write(*,'(a,i0)') 'test_engine_fed_oracle solve ', solve
        fx = polar_cont_small_fixture(prob, solve, 1)
        n  = NVARS(solve)
        worst  = 0._real64
        moved  = 0._real64
        nmiss  = 0
        ntotal = 0
        frozen = .true.
        do i = 1, fx%nptcls
            call polar_cont_oracle_particle(fx, prob, i)
            spec%mode   = solve
            spec%irot   = nint(fx%planted(3, i))
            spec%lower  = [-POLAR_CONT_TRS, -POLAR_CONT_TRS, real(spec%irot - 2, real64), -POLAR_CONT_TILT_BOUND, &
                          &-POLAR_CONT_TILT_BOUND]
            spec%upper  = [POLAR_CONT_TRS, POLAR_CONT_TRS, real(spec%irot + 2, real64), POLAR_CONT_TILT_BOUND, &
                          &POLAR_CONT_TILT_BOUND]
            spec%maxits = POLAR_CONT_MAXITS
            spec%factr  = POLAR_CONT_FACTR
            spec%pgtol  = POLAR_CONT_PGTOL
            do start = 1, 2
                x0 = fx%planted(:, i) + DISPLACE
                if( start == 2 )then
                    spec%lower(1) = fx%planted(1, i) + BOUND_ABOVE
                    x0(1)         = spec%lower(1)
                endif
                xo = x0
                call prob%solve(spec, xo, out)
                call engine_solve(prob, spec, x0(1:n), problem, nsteps(1))
                nsteps(2) = out%naccepted
                ntotal    = ntotal + nsteps(1)
                moved     = nan_max(moved, nan_maxval(abs(problem%x - x0(1:n))))
                worst = nan_max(worst, nan_maxval(abs(problem%x - xo(1:n))))
                if( nsteps(1) /= nsteps(2) ) nmiss = nmiss + 1
                if( start == 2 ) frozen = frozen .and. bits_equal(problem%x(1), spec%lower(1)) .and. &
                    &bits_equal(xo(1), spec%lower(1))
            end do
        end do
        write(*,'(a,es10.3,a,i0,a,i0,a,es10.3)') '    largest distance from the oracle''s solution ', worst, &
            &', solves with other accepted steps ', nmiss, ', accepted steps ', ntotal, ', largest move ', moved
        call assert_true(worst <= POLAR_CONT_SOLVE_TOL, 'the engine fed the oracle''s terms ends within 1e-10 of the '// &
            &'oracle''s solve')
        call assert_int(0, nmiss, 'the engine fed the oracle''s terms takes the oracle''s accepted steps')
        call assert_true(ntotal > 2 * fx%nptcls .and. moved > 0.1_real64, 'the solves move from their starts')
        call assert_true(frozen, 'a start on a bound whose gradient points outward stays on it')
        call prob%kill()
    end subroutine test_engine_fed_oracle

    ! the engine's solve from x0 within spec's box, every requested point's terms the oracle's; the solution in
    ! problem%x and the accepted steps in naccepted
    subroutine engine_solve( prob, spec, x0, problem, naccepted )
        type(oracle_polar_cont),      intent(in)    :: prob
        type(oracle_polar_cont_spec), intent(in)    :: spec
        real(real64),                 intent(in)    :: x0(:)
        type(bounded_problem),        intent(inout) :: problem
        integer,                      intent(out)   :: naccepted
        type(lm_state) :: st
        real(real64)   :: f, gc(size(x0), size(x0) + 1)
        integer        :: n, req
        logical        :: ok
        n = size(x0)
        call problem%start(x0, spec%lower(1:n), spec%upper(1:n))
        call oracle_terms(prob, spec, problem%x, f, gc)
        ok = lm_begin(st, bounded_lm_options(n, spec%maxits, spec%factr, spec%pgtol), f, gc(:, 1), gc(:, 2:))
        call assert_true(ok, 'the engine begins from the oracle''s terms at the start')
        do
            call lm_advance(st, problem, req)
            if( req == LM_REQUEST_NONE ) exit
            if( req == LM_REQUEST_TRIAL )then
                call oracle_terms(prob, spec, problem%trial, f, gc)
            else
                call oracle_terms(prob, spec, problem%x, f, gc)
            endif
            call lm_answer(st, problem, f, gc(:, 1), gc(:, 2:))
        end do
        naccepted = st%outcome%naccepted
    end subroutine engine_solve

    ! the oracle's objective f, gradient gc(:, 1) and matrix gc(:, 2:) of spec's solve at x
    subroutine oracle_terms( prob, spec, x, f, gc )
        type(oracle_polar_cont),      intent(in)  :: prob
        type(oracle_polar_cont_spec), intent(in)  :: spec
        real(real64),                 intent(in)  :: x(:)
        real(real64),                 intent(out) :: f, gc(:,:)
        real(real64) :: g(size(x)), c(size(x), size(x))
        select case( spec%mode )
            case( POLAR_CONT_SOLVES%shift )
                call prob%shift_eval(spec%irot, x, f, g)
                call prob%shift_matrix(spec%irot, c)
            case( POLAR_CONT_SOLVES%joint )
                call prob%joint_eval(x, f, g)
                call prob%joint_matrix(x, c)
            case default
                call prob%view_eval(x, f, g)
                call prob%view_matrix(x, c)
        end select
        gc(:, 1)  = g
        gc(:, 2:) = c
    end subroutine oracle_terms

    ! ---- the optimizer -----------------------------------------------------------------------------------------------

    ! every particle of the solve's fixture of seed from a displaced start (the planted shift displaced, the planted grid
    ! rotation, zero tilts) in one batch of the host route: the solution against the oracle's tight solve of the same
    ! objective in the same box from the planted pose (shift in pixels, rotation in cells, tilts in rad) within the
    ! ceilings on seed 1, and the oracle's objective at the solution within POLAR_CONT_REC_OBJ_TOL of its minimum, on
    ! every seed. The judged seeds' distances are printed, not held: where a minimum is flat the solve's relative and
    ! stationary stops end it wherever a step's gain falls below them, and the last bits of a sum (another backend's
    ! order of summation) move that point by up to fifty times while the objective stays within 1e-8 of the minimum.
    ! Printed, gated by nothing: seed 1's frozen values beside the measures, the oracle's minimiser's distance from the
    ! planted pose with the objective at both (the bias of the definition), and the evaluations a solve takes
    subroutine test_recovery( solve, seed, middle, device, fused )
        integer, intent(in)           :: solve, seed
        logical, intent(in)           :: middle
        logical, optional, intent(in) :: device, fused
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc),    target  :: cont
        type(pftc_shsrch_grad)              :: obj
        type(polar_cont_solve_batch)        :: batch
        type(oracle_polar_cont_spec)        :: spec
        type(oracle_polar_cont_outcome)     :: out
        real(real64)                        :: err(3), frozen(3), bias(3), fbias(2), x(5), xt(5), ft, gt(5), excess
        integer                             :: i, q, nbad
        logical                             :: l_dev
        character(len=:), allocatable       :: label
        l_dev = .false.
        if( present(device) ) l_dev = device
        label = trim(SOLVE_NAMES(solve))
        if( middle ) label = 'middle '//label
        if( l_dev ) label = 'device '//label
        if( present(fused) )then
            if( fused ) label = 'fused '//label
        endif
        write(*,'(a,a,a,i0)') 'test_recovery ', label, ' seed ', seed
        if( middle )then
            fx = polar_cont_middle_fixture(prob, solve, seed)
        else
            fx = polar_cont_small_fixture(prob, solve, seed)
        endif
        call make_calcs(fx, merge(0, 1, l_dev), pftc, cftc, cont)
        call new_search(fx, pftc, cont, obj)
        if( present(fused) ) call obj%set_eval_form(fused)
        call make_batch(fx, 1, batch)
        call run_batch(obj, batch, 1, solve)
        err   = 0._real64
        bias  = 0._real64
        fbias  = 0._real64
        excess = 0._real64
        nbad   = 0
        do i = 1, fx%nptcls
            ! the oracle's minimiser of the same objective in the toy's box, from the planted pose
            call polar_cont_oracle_particle(fx, prob, i)
            spec%mode   = solve
            spec%irot   = batch%irot(i)
            spec%lower  = [-POLAR_CONT_TRS, -POLAR_CONT_TRS, real(batch%irot(i) - 2, real64), -POLAR_CONT_TILT_BOUND, &
                          &-POLAR_CONT_TILT_BOUND]
            spec%upper  = [POLAR_CONT_TRS, POLAR_CONT_TRS, real(batch%irot(i) + 2, real64), POLAR_CONT_TILT_BOUND, &
                          &POLAR_CONT_TILT_BOUND]
            spec%maxits = POLAR_CONT_REF_MAXITS
            spec%factr  = POLAR_CONT_REF_FACTR
            spec%pgtol  = 0._real64
            x = fx%planted(:, i)
            call prob%solve(spec, x, out)
            bias(1)  = nan_max(bias(1), nan_maxval(abs(x(1:2) - fx%planted(1:2, i))))
            fbias(1) = nan_max(fbias(1), out%f0)
            fbias(2) = nan_max(fbias(2), out%f)
            err(1)   = nan_max(err(1), nan_maxval(abs(real(batch%cxy(2:3, i), real64) - x(1:2))))
            ! the oracle's objective at the route's solution above its minimum
            xt      = x
            xt(1:2) = real(batch%cxy(2:3, i), real64)
            select case( solve )
                case( POLAR_CONT_SOLVES%shift )
                    call prob%shift_eval(batch%irot(i), xt(1:2), ft, gt(1:2))
                case( POLAR_CONT_SOLVES%joint )
                    xt(3) = batch%rotind_frac(i)
                    call prob%joint_eval(xt(1:3), ft, gt(1:3))
                case default
                    xt(3)   = batch%rotind_frac(i)
                    xt(4:5) = batch%xsol(4:5, i)
                    call prob%view_eval(xt, ft, gt)
            end select
            excess = nan_max(excess, ft - out%f)
            if( solve == POLAR_CONT_SOLVES%shift )then
                if( batch%irot_out(i) /= batch%irot(i) ) nbad = nbad + 1
            else
                if( .not. batch%improved(i) ) nbad = nbad + 1
                bias(2) = nan_max(bias(2), abs(x(3) - fx%planted(3, i)))
                err(2)  = nan_max(err(2), abs(batch%rotind_frac(i) - x(3)))
                if( solve == POLAR_CONT_SOLVES%view )then
                    bias(3) = nan_max(bias(3), nan_maxval(abs(x(4:5) - fx%planted(4:5, i))))
                    err(3)  = nan_max(err(3), nan_maxval(abs(batch%xsol(4:5, i) - x(4:5))))
                endif
            endif
        end do
        write(*,'(a,a,a,i0,a,3es10.2,a,2es10.2)') '    bias of the definition, ', label, ' seed ', seed, &
            &': the oracle''s minimiser from the planted pose (px, cells, rad)', bias, &
            &', the largest objective at the planted pose and at the minimiser', fbias
        write(*,'(a,a,a,i0,a,f6.2,a,i0)') '    evaluations a solve, ', label, ' seed ', seed, ': mean ', &
            &real(sum(batch%nevals), real64) / real(fx%nptcls, real64), ', largest ', maxval(batch%nevals)
        call assert_int(0, nbad, 'every '//label//' solve of a planted pose improves on its start')
        frozen = POLAR_CONT_REC_ERR(:, solve)
        if( middle ) frozen = POLAR_CONT_N64_REC_ERR(:, solve)
        do q = 1, merge(1, merge(2, 3, solve == POLAR_CONT_SOLVES%joint), solve == POLAR_CONT_SOLVES%shift)
            write(*,'(a,a,a,i0,a,es16.9,a,es10.3,a,f6.3,a,es10.3)') '    recovery ', label//' '//trim(REC_NAMES(q)), &
                &' seed ', seed, ': error ', err(q), ' ceiling ', POLAR_CONT_REC_CEIL(q), ' (', &
                &err(q) / POLAR_CONT_REC_CEIL(q), ' of it), seed 1''s frozen ', frozen(q)
            if( seed == ELEM_SEED_CALIBRATION ) call assert_true(err(q) <= POLAR_CONT_REC_CEIL(q), &
                &'pftc_shsrch_grad recovery '//label//' '//trim(REC_NAMES(q))//' within its ceiling')
        end do
        write(*,'(a,a,a,i0,a,es10.3,a,es10.3)') '    recovery ', label, ' seed ', seed, &
            &': the largest objective above the oracle''s minimum ', excess, ' bound ', POLAR_CONT_REC_OBJ_TOL
        call assert_true(excess <= POLAR_CONT_REC_OBJ_TOL, 'pftc_shsrch_grad recovery '//label//': the oracle''s '// &
            &'objective at the solution within its bound of the minimum')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_recovery

    ! the transaction's branches on handmade cases of seed 1's joint fixture, each returning the seed's cell, shift and
    ! score bit for bit: a seed no solve improves materially (a prior so heavy that any gain is below the material
    ! one), a solution pinned to a shift bound, a minimum beyond the rotation's bound two cells from the seed, a
    ! non-finite cost (a particle with a NaN sample), a solution at or beyond the disk's rim (valid, not improved); and
    ! a collapsed angular domain, which keeps the seed's rotation
    subroutine test_transaction
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc),    target  :: cont
        type(pftc_shsrch_grad)              :: obj
        complex(real32), allocatable        :: ring(:,:)
        real(real32)                        :: lims(3, 2), cxy(3), xy(2)
        real(real64)                        :: rotind_frac, cost0
        integer                             :: i, irot, irot_in
        logical                             :: valid, improved
        write(*,'(a)') 'test_transaction'
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%joint, ELEM_SEED_CALIBRATION)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        i = 1
        lims(1:2, 1) = -real(POLAR_CONT_TRS, real32)
        lims(1:2, 2) =  real(POLAR_CONT_TRS, real32)
        lims(3, :)   = [1._real32, real(2 * fx%pftsz, real32)]
        ! a heavy prior centred at a displaced seed: no gain is material
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        call obj%set_shift_prior(HEAVY_SIGMA2, 1._real32)
        call obj%set_indices(fx%iref(i), i)
        xy      = real(fx%planted(1:2, i) + START_SHIFT, real32)
        irot_in = nint(fx%planted(3, i))
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &initial_cost_out=cost0, irot_in=irot_in)
        call assert_true(valid .and. .not. improved .and. seed_returned(cxy, xy, [irot, irot_in], rotind_frac, cost0), &
            &'a seed no solve improves materially returns its cell, shift and score')
        ! a shift bound inside the planted shift: the solution pinned to it is refused
        lims(1, 2) = real(fx%planted(1, i) - BOUND_INSIDE, real32)
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        call obj%set_indices(fx%iref(i), i)
        xy = real(fx%planted(1:2, i) - [1._real64, 0._real64], real32)
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &initial_cost_out=cost0, irot_in=irot_in)
        call assert_true(valid .and. .not. improved .and. seed_returned(cxy, xy, [irot, irot_in], rotind_frac, cost0), &
            &'a solution pinned to a shift bound is refused: the seed returns')
        lims(1, 2) = real(POLAR_CONT_TRS, real32)
        ! the minimum FAR_CELLS cells below the seed lies beyond the rotation's bound: the solution on it is refused
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        call obj%set_indices(fx%iref(i), i)
        xy      = real(fx%planted(1:2, i), real32)
        irot_in = 1 + modulo(nint(fx%planted(3, i)) + FAR_CELLS - 1, 2 * fx%pftsz)
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &initial_cost_out=cost0, irot_in=irot_in)
        call assert_true(valid .and. .not. improved .and. seed_returned(cxy, xy, [irot, irot_in], rotind_frac, cost0), &
            &'a minimum beyond the rotation''s bound two cells from the seed is out of reach: the seed returns')
        ! a solution at or beyond the disk's rim is valid and not an improvement: the seed returns. Without the disk
        ! the same solve improves, so that the rim is what returns the seed
        irot_in = nint(fx%planted(3, i))
        xy      = [0._real32, 0._real32]
        call assert_true(norm2(fx%planted(1:2, i)) > 2._real64 * real(SMALL_DISK, real64), &
            &'the disk''s case plants a shift outside the disk')
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &initial_cost_out=cost0, irot_in=irot_in)
        call assert_true(valid .and. improved, 'the disk''s case improves without the disk')
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &initial_cost_out=cost0, irot_in=irot_in, disk_radius=SMALL_DISK)
        call assert_true(valid .and. .not. improved .and. seed_returned(cxy, xy, [irot, irot_in], &
            &rotind_frac, cost0), 'a solution at or beyond the disk''s rim is valid and not improved: the seed returns')
        ! a collapsed angular domain asks for the shifts alone: from a seed one cell off the planted rotation the solve
        ! keeps the seed's rotation; over the whole domain the same start moves it
        irot_in = 1 + modulo(nint(fx%planted(3, i)), 2 * fx%pftsz)
        xy      = real(fx%planted(1:2, i) + START_SHIFT, real32)
        lims(3, :) = [1._real32, real(2 * fx%pftsz, real32)]
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        call obj%set_indices(fx%iref(i), i)
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &irot_in=irot_in)
        call assert_true(valid .and. improved .and. abs(rotind_frac - real(irot_in, real64)) > 0._real64, &
            &'over the whole angular domain the joint solve from a seed one cell off moves the rotation')
        lims(3, :) = [1._real32, 1._real32]
        call obj%new_joint(pftc, lims, POLAR_CONT_MAXITS)
        call obj%set_indices(fx%iref(i), i)
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &irot_in=irot_in)
        call assert_true(valid .and. irot == irot_in .and. bits_equal(rotind_frac, real(irot_in, real64)), &
            &'a collapsed angular domain keeps the seed''s rotation: the shifts alone are refined')
        lims(3, :) = [1._real32, real(2 * fx%pftsz, real32)]
        ! a particle with a NaN sample: the costs are not finite, the solve is invalid, the seed's score is zero
        ring = fx%ptcls(:, :, i)
        ring(1, fx%kfromto(1)) = cmplx(ieee_value(1._real32, ieee_quiet_nan), 0._real32, real32)
        call pftc%set_ptcl_pft(i, ring)
        call pftc%memoize_ptcls()
        xy = real(fx%planted(1:2, i), real32)
        cxy = obj%minimize_joint(irot, xy, .false., rotind_frac, evaluation_valid=valid, improved=improved, &
            &initial_cost_out=cost0, irot_in=irot_in)
        call assert_true(.not. valid .and. .not. improved .and. bits_equal(cxy(1), 0._real32) .and. &
            &all(bits_equal(cxy(2:3), xy)) .and. irot == irot_in, 'a non-finite cost is invalid: the seed returns '// &
            &'with score zero')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_transaction

    ! the cell's refinement (minimize_in_cell) of the alternating search on seed's small shift fixture, its particles
    ! planted again by the objective's oracle: odd ones at their planted shift and grid rotation, even ones at the origin
    ! and that rotation. From a cell near a planted shift it finds the shift at the planted rotation, in at most
    ! SHSRCH_MAX_EVALS alternations, and beats the stored shift; from a cell whose box excludes the origin of a particle
    ! planted there it does not; a result outside the disk, and a box that allows no gain, return the cell at its best
    ! rotation (the cell's own scan); the scans' profile counts the solver's apart
    subroutine test_cell( seed )
        integer, intent(in) :: seed
        type(oracle_polar_cont)          :: prob
        type(polar_cont_fixture)         :: fx
        type(polarft_calc),      target  :: pftc
        type(cartft_calc),       target  :: cftc
        type(polarft_cont_calc), target  :: cont
        type(pftc_shsrch_grad)           :: obj
        real(real32),        allocatable :: vals(:)
        real(real32)                     :: lims(2, 2), cxy(3), cell(2), disk
        real(real64)                     :: s0(2), u0(2), err, secs(3)
        integer(int64)                   :: scans(2)
        integer                          :: i, j, irot, irot0, irot_cell, nevals, niter, nacc, nalt
        logical                          :: refined
        character(len=16)                :: label
        write(label,'(a,i0)') 'seed ', seed
        write(*,'(a)') 'test_cell '//trim(label)
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%shift, seed)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        call plant_particles(fx, pftc)
        ! the odd particle of the longest planted shift, the first even one
        i = 1
        do j = 3, fx%nptcls, 2
            if( norm2(fx%planted(1:2, j)) > norm2(fx%planted(1:2, i)) ) i = j
        end do
        j  = 2
        s0 = fx%planted(1:2, i)
        call assert_true(norm2(s0) > 4._real64 * norm2(CELL_OFFSET), 'cell '//trim(label)//': the planted shift is '// &
            &'well off the origin, beyond the cell''s offset')
        lims(:, 1) = -real(POLAR_CONT_TRS, real32)
        lims(:, 2) =  real(POLAR_CONT_TRS, real32)
        call obj%new_alternating(pftc, lims, maxits=POLAR_CONT_MAXITS)
        call assert_true(len(obj%message()) == 0, 'cell '//trim(label)//': the alternating search is made: '// &
            &obj%message())
        allocate(vals(2 * fx%pftsz))
        ! from a cell near the planted shift (its scan's best rotation the planted one, the alternation being a local
        ! search): the planted shift and rotation, beyond the stored shift
        irot0 = nint(fx%planted(3, i))
        u0    = stored_shift(s0, irot0, 2 * fx%pftsz)
        cell  = real(s0 + CELL_OFFSET, real32)
        call pftc%gen_objfun_vals(fx%iref(i), i, cell, vals)
        irot_cell = maxloc(vals, dim=1)
        call assert_int(irot0, irot_cell, 'cell '//trim(label)//': the cell''s scan takes the planted rotation')
        call obj%set_indices(fx%iref(i), i)
        call obj%reset_profile()
        irot = irot0
        call obj%minimize_in_cell(irot, cell, CELL_STEP, cxy, refined)
        call obj%get_solve_counts(nevals, niter, nacc, nalternations=nalt)
        call obj%get_scan_profile(scans, secs)
        err = nan_maxval(abs(real(cxy(2:3), real64) - u0))
        write(*,'(a,es10.3,a,i0,a,i0,a,i0,a)') '    cell '//trim(label)//': shift error ', err, ', ', nalt, &
            &' alternations, ', scans(1), ' scans (', scans(2), ' the solver''s)'
        call assert_true(irot == irot0 .and. refined .and. err <= POLAR_CONT_REC_CEIL(1), 'cell '//trim(label)// &
            &': from a cell near a planted shift the refinement finds it at the planted rotation and beats the '// &
            &'stored shift')
        call assert_true(nalt >= 1 .and. nalt <= SHSRCH_MAX_EVALS, 'cell '//trim(label)//': the alternation ends '// &
            &'in at most max_evals rounds')
        call assert_true(scans(2) <= scans(1) .and. scans(1) - scans(2) >= 2_int64 .and. scans(1) - scans(2) <= &
            &int(nalt + 2, int64) .and. secs(3) >= secs(2), 'cell '//trim(label)//': the profile counts the start''s, '// &
            &'the solves'' and the origin''s scans and the solver''s apart')
        ! the alternating search from the stored shift over the whole box: it ends at the best rotation of the scan at its
        ! solution, whose score it returns, in at most max_evals alternations
        call obj%reset_profile()
        irot = 0
        cxy  = obj%minimize(irot, sh_rot=.false.)
        call obj%get_solve_counts(nevals, niter, nacc, nalternations=nalt)
        call obj%get_scan_profile(scans, secs)
        write(*,'(a,i0,a,i0,a,i0,a,i0,a,i0,a)') '    alternating '//trim(label)//': rotation ', irot, ' (planted ', &
            &irot0, '), ', nalt, ' alternations, ', scans(1), ' scans (', scans(2), ' the solver''s)'
        call assert_true(irot > 0 .and. nalt >= 1 .and. nalt <= SHSRCH_MAX_EVALS, 'cell '//trim(label)//': the '// &
            &'alternating search from the stored shift improves on it in at most max_evals alternations')
        if( irot > 0 )then
            call pftc%gen_objfun_vals(fx%iref(i), i, cxy(2:3), vals)
            call assert_true(maxloc(vals, dim=1) == irot .and. bits_equal(cxy(1), vals(irot)), 'cell '//trim(label)// &
                &': the alternating search ends at the best rotation of the scan at its solution, with its score')
        endif
        ! a particle planted at the origin, from a cell whose box excludes it: not refined beyond the stored shift
        irot = nint(fx%planted(3, j))
        call obj%set_indices(fx%iref(j), j)
        call obj%minimize_in_cell(irot, ORIGIN_CELL, ORIGIN_STEP, cxy, refined)
        call assert_true(irot > 0 .and. .not. refined, 'cell '//trim(label)//': for a particle planted at the '// &
            &'origin the refinement in a cell off it does not beat the stored shift')
        ! a disk inside the planted shift: the refinement's result is rejected and the cell stands at its best rotation;
        ! without the disk the same refinement is kept
        call obj%set_indices(fx%iref(i), i)
        call pftc%gen_objfun_vals(fx%iref(i), i, cell, vals)
        disk      = real(DISK_SHARE * norm2(s0), real32)
        irot      = irot0
        call obj%minimize_in_cell(irot, cell, CELL_STEP, cxy, refined)
        call assert_true(irot == irot0 .and. nan_maxval(abs(real(cxy(2:3), real64) - u0)) <= POLAR_CONT_REC_CEIL(1), &
            &'cell '//trim(label)//': without the disk the refinement reaches the planted shift')
        irot = irot0
        call obj%minimize_in_cell(irot, cell, CELL_STEP, cxy, refined, disk_radius=disk)
        call assert_true(cell_returned(cxy, irot, cell, vals, irot_cell), 'cell '//trim(label)//': a result outside '// &
            &'the disk is rejected: the cell stands at its best rotation with its own score')
        ! a box of no width allows no gain: the cell at its best rotation
        irot = irot0
        call obj%minimize_in_cell(irot, cell, 0._real32, cxy, refined)
        call assert_true(cell_returned(cxy, irot, cell, vals, irot_cell), 'cell '//trim(label)//': a refinement '// &
            &'that gains nothing returns the cell at its best rotation with its own score')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_cell

    ! the forms of the cell's refinement on seed's small shift fixture, from a cell near the odd particle's planted
    ! shift: minimize_in_cell with origin_corr at its scan's best (SIMPLE's form, the row's best) gives the scan's
    ! answer bit for bit with one scan fewer, and a row's best above every score leaves the cell unrefined
    subroutine test_cell_forms( seed )
        integer, intent(in) :: seed
        type(oracle_polar_cont)          :: prob
        type(polar_cont_fixture)         :: fx
        type(polarft_calc),      target  :: pftc
        type(cartft_calc),       target  :: cftc
        type(polarft_cont_calc), target  :: cont
        type(pftc_shsrch_grad)           :: obj
        real(real32),        allocatable :: vals(:)
        real(real32)                     :: lims(2, 2), cxy(3), cxy_f(3), cell(2)
        real(real64)                     :: s0(2), u0(2), secs(3)
        integer(int64)                   :: scans(2), scans_f(2)
        integer                          :: i, j, irot, irot0, irot_f
        logical                          :: refined, refined_f
        character(len=16)                :: label
        write(label,'(a,i0)') 'seed ', seed
        write(*,'(a)') 'test_cell_forms '//trim(label)
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%shift, seed)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        call plant_particles(fx, pftc)
        i = 1
        do j = 3, fx%nptcls, 2
            if( norm2(fx%planted(1:2, j)) > norm2(fx%planted(1:2, i)) ) i = j
        end do
        s0         = fx%planted(1:2, i)
        irot0      = nint(fx%planted(3, i))
        u0         = stored_shift(s0, irot0, 2 * fx%pftsz)
        cell       = real(s0 + CELL_OFFSET, real32)
        lims(:, 1) = -real(POLAR_CONT_TRS, real32)
        lims(:, 2) =  real(POLAR_CONT_TRS, real32)
        call obj%new_alternating(pftc, lims, maxits=POLAR_CONT_MAXITS)
        allocate(vals(2 * fx%pftsz))
        ! the control: minimize_in_cell scanning the origin
        call obj%set_indices(fx%iref(i), i)
        call obj%reset_profile()
        irot = irot0
        call obj%minimize_in_cell(irot, cell, CELL_STEP, cxy, refined)
        call obj%get_scan_profile(scans, secs)
        ! the origin from the row: its best in place of its scan
        call pftc%gen_objfun_vals(fx%iref(i), i, [0._real32, 0._real32], vals)
        call obj%reset_profile()
        irot_f = irot0
        call obj%minimize_in_cell(irot_f, cell, CELL_STEP, cxy_f, refined_f, origin_corr=maxval(vals))
        call obj%get_scan_profile(scans_f, secs)
        call assert_true(irot_f == irot .and. all(bits_equal(cxy_f, cxy)) .and. (refined_f .eqv. refined) &
            &.and. scans_f(1) == scans(1) - 1_int64, 'forms '//trim(label)//': the origin read from the row gives '// &
            &'the control''s answer with one scan fewer')
        irot_f = irot0
        call obj%minimize_in_cell(irot_f, cell, CELL_STEP, cxy_f, refined_f, origin_corr=2._real32)
        call assert_true(.not. refined_f, 'forms '//trim(label)//': a row''s best above every score leaves '// &
            &'the cell unrefined')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_cell_forms

    ! the device backend refuses the cell's refinement, naming the host route, and returns no result
    subroutine test_device_cell_refusal
        type(oracle_polar_cont)          :: prob
        type(polar_cont_fixture)         :: fx
        type(polarft_calc),      target  :: pftc
        type(cartft_calc),       target  :: cftc
        type(polarft_cont_calc), target  :: cont
        type(pftc_shsrch_grad)           :: obj
        real(real32)                     :: lims(2, 2), cxy(3)
        integer                          :: irot
        logical                          :: refined
        write(*,'(a)') 'test_device_cell_refusal'
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%shift, ELEM_SEED_CALIBRATION)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        lims(:, 1) = -real(POLAR_CONT_TRS, real32)
        lims(:, 2) =  real(POLAR_CONT_TRS, real32)
        call obj%new_alternating(pftc, lims, maxits=POLAR_CONT_MAXITS)
        call obj%set_indices(fx%iref(1), 1)
        irot = nint(fx%planted(3, 1))
        call obj%minimize_in_cell(irot, ORIGIN_CELL, ORIGIN_STEP, cxy, refined)
        call assert_true(index(obj%message(), 'host route only') > 0 .and. irot == 0 .and. .not. refined .and. &
            &all(ieee_is_nan(cxy)), 'the device backend refuses the cell''s refinement, naming the host route: '// &
            &obj%message())
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_device_cell_refusal

    ! the cells' refinement by a patch of shifted references on the default device, on the small shift fixture planted
    ! again (odd particles at their planted shift, from a cell near it; even ones at the origin, from a cell off it):
    ! every node's row against the host calculator's scan at that node's shift within the dense rows' gate, the
    ! device's best node, rotation and losses those of its rows; the batch's fit a plain least-squares solve of the
    ! same nine losses, its answer the host's scan at the returned shift, the planted shift found at its rotation; a
    ! fitted point outside the disk refused, the node standing; the host route refused
    subroutine test_device_cell_patch
        type(oracle_polar_cont)          :: prob
        type(polar_cont_fixture)         :: fx
        type(polarft_calc),      target  :: pd, ph
        type(cartft_calc),       target  :: cd, ch
        type(polarft_cont_calc), target  :: contd, conth
        type(pftc_shsrch_grad)           :: obj, objh
        type(polar_cell_rows)            :: cr
        type(polar_cell_batch)           :: cb, one
        real(real32),        allocatable :: vals(:)
        real(real32)                     :: lims(2, 2), xy(2), score
        real(real64)                     :: gate, err, ferr, serr, perr, spacing, d(2), u(2), rn, rf
        integer                          :: n, e, k, kb, irot, nrots, side, nbad(4), nkept, edisk, ia, ib
        write(*,'(a)') 'test_device_cell_patch'
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%shift, ELEM_SEED_CALIBRATION)
        call polar_cont_device_calcs(fx, pd, cd, contd)
        call polar_cont_host_calcs(fx, 1, ph, ch, conth)
        call plant_particles(fx, pd)
        call plant_particles(fx, ph)
        n       = fx%nptcls
        nrots   = 2 * fx%pftsz
        side    = 2 * CELL_PATCH_HALF + 1
        spacing = real(CELL_STEP, real64) / real(CELL_PATCH_HALF, real64)
        gate    = POLAR_ROW_FACTOR * POLAR_FIXTURE_ERR_CPU
        lims(:, 1) = -real(POLAR_CONT_TRS, real32)
        lims(:, 2) =  real(POLAR_CONT_TRS, real32)
        allocate(vals(nrots), cb%iptcl(n), cb%iref(n), cb%xy(2, n), cb%origin_corr(n))
        do e = 1, n
            cb%iptcl(e) = e
            cb%iref(e)  = fx%iref(e)
            cb%xy(:, e) = ORIGIN_CELL
            if( mod(e, 2) == 1 ) cb%xy(:, e) = real(fx%planted(1:2, e) + CELL_OFFSET, real32)
            call ph%gen_objfun_vals(fx%iref(e), e, [0._real32, 0._real32], vals)
            cb%origin_corr(e) = maxval(vals)
        end do
        cb%step = CELL_STEP
        ! the rows of every node of every cell, kept, against the host's scans
        cr%iptcl  = cb%iptcl
        cr%iref   = cb%iref
        cr%centre = cb%xy
        cr%keep   = .true.
        allocate(cr%offset(2, CELL_PATCH_NODES), cr%allowed(CELL_PATCH_NODES, n))
        do k = 1, CELL_PATCH_NODES
            cr%offset(:, k) = real(real([mod(k - 1, side), (k - 1) / side] - CELL_PATCH_HALF, real64) * spacing, real32)
        end do
        cr%allowed = .true.
        call pd%eval_cell_rows(cr)
        call assert_true(len(pd%message()) == 0 .and. all(cr%irot >= 1), 'cell patch: the device makes the cells'' '// &
            &'rows: '//pd%message())
        if( len(pd%message()) > 0 .or. any(cr%irot < 1) ) return
        err  = 0._real64
        nbad = 0
        do e = 1, n
            do k = 1, CELL_PATCH_NODES
                call ph%gen_objfun_vals(fx%iref(e), e, cb%xy(:, e) + cr%offset(:, k), vals)
                err = nan_max(err, row_error(cr%rows(:, k, e), vals))
            end do
            kb   = minloc(minval(cr%rows(:, :, e), dim=1), dim=1)
            irot = minloc(cr%rows(:, kb, e), dim=1)
            if( kb /= cr%node(e) .or. irot /= cr%irot(e) ) nbad(1) = nbad(1) + 1
            if( .not. all(bits_equal(cr%loss(:, e), cr%rows(cr%irot(e), :, e))) ) nbad(2) = nbad(2) + 1
        end do
        write(*,'(a,es10.3,a,es10.3,a)') '    cell patch on the '//device_name(mlx_default_device())//': the nodes'' '// &
            &'rows against the host''s scans ', err, ' (gate ', gate, ')'
        call assert_true(err <= gate, 'cell patch: every node''s row is the host calculator''s scan at that node''s '// &
            &'shift within the dense rows'' gate')
        call assert_int(0, nbad(1), 'cell patch: the device''s best node and rotation are those of its rows')
        call assert_int(0, nbad(2), 'cell patch: the nodes'' losses are their rows'' at the best node''s rotation')
        ! the batch: the fit, the answers
        call obj%new_alternating(pd, lims, maxits=POLAR_CONT_MAXITS)
        call obj%minimize_in_cell_batch(cb)
        call assert_true(len(obj%message()) == 0 .and. all(cb%irot_out >= 1), 'cell patch: the batch is refined: '// &
            &obj%message())
        if( len(obj%message()) > 0 .or. any(cb%irot_out < 1) ) return
        nbad  = 0
        ferr  = 0._real64
        serr  = 0._real64
        perr  = 0._real64
        nkept = 0
        edisk = 0
        do e = 1, n
            kb = cr%node(e)
            if( .not. all(bits_equal(cb%node_xy(:, e), cb%xy(:, e) + cr%offset(:, kb))) ) nbad(1) = nbad(1) + 1
            xy = cb%node_xy(:, e)
            if( cb%fit(e) /= CELL_FITS%edge )then
                ! the stencil is the rows', and a step that was taken is the plain solve's
                do ib = -1, 1
                    do ia = -1, 1
                        if( .not. bits_equal(real(cb%stencil(3 * (ib + 1) + ia + 2, e), real32), cr%loss(kb + ia + ib * &
                            &side, e)) ) nbad(2) = nbad(2) + 1
                    end do
                end do
                if( cb%fit(e) >= CELL_FITS%outside )then
                    call plain_step(reshape(cb%stencil(:, e), [3, 3]), d)
                    ferr = nan_max(ferr, nan_maxval(abs((cb%fit_xy(:, e) - real(cb%node_xy(:, e), real64)) / spacing - d)))
                endif
            endif
            if( cb%fit(e) == CELL_FITS%kept )then
                nkept = nkept + 1
                xy    = real(cb%fit_xy(:, e), real32)
                rn    = norm2(real(cb%node_xy(:, e), real64))
                rf    = norm2(cb%fit_xy(:, e))
                if( edisk == 0 .and. rf > rn + 1.e-3_real64 ) edisk = e
            endif
            ! the answer: the host's scan at the returned shift takes its rotation with its score
            call ph%gen_objfun_vals(fx%iref(e), e, xy, vals)
            if( maxloc(vals, dim=1) /= cb%irot_out(e) ) nbad(3) = nbad(3) + 1
            serr = nan_max(serr, row_error(spread(-log(cb%cxy(1, e)), 1, nrots), spread(vals(cb%irot_out(e)), 1, nrots)) * &
                &real(-log(vals(cb%irot_out(e))), real64) / real(-log(minval(vals, mask=vals > 0._real32)), real64))
            u    = stored_shift(real(xy, real64), cb%irot_out(e), nrots)
            if( nan_maxval(abs(real(cb%cxy(2:3, e), real64) - u)) > 1.e-5_real64 .or. (cb%refined(e) .neqv. &
                &(cb%cxy(1, e) > cb%origin_corr(e))) ) nbad(4) = nbad(4) + 1
            if( mod(e, 2) == 1 )then
                if( cb%irot_out(e) /= nint(fx%planted(3, e)) .or. .not. cb%refined(e) ) nbad(4) = nbad(4) + 1
                perr = nan_max(perr, norm2(real(xy, real64) - fx%planted(1:2, e)))
            else
                if( cb%refined(e) ) nbad(4) = nbad(4) + 1
            endif
        end do
        write(*,'(a,i0,a,i0,a,3(es10.3,a))') '    cell patch: ', nkept, ' fits kept of ', n, '; the fit against a '// &
            &'plain solve ', ferr, ' spacings, the scores'' losses against the host''s scans ', serr, ', the planted shifts '// &
            &'within ', perr, ' pixels'
        call assert_int(0, nbad(1), 'cell patch: the batch''s best node is the rows''')
        call assert_int(0, nbad(2), 'cell patch: the stencil is the nine losses of the best node''s neighbourhood')
        call assert_true(ferr <= 1.e-9_real64, 'cell patch: the fit equals a plain least-squares solve of the same '// &
            &'nine values')
        call assert_int(0, nbad(3), 'cell patch: the host''s scan at the returned shift takes the returned rotation')
        call assert_true(serr <= gate, 'cell patch: the returned score''s loss is the host''s scan''s within the '// &
            &'rows'' gate')
        call assert_int(0, nbad(4), 'cell patch: the shift is the stored one, an odd particle''s planted shift is '// &
            &'found at its rotation and beats the origin, an even one''s cell off the origin does not')
        call assert_true(nkept > 0 .and. perr <= spacing, 'cell patch: fits are kept, and the planted shifts are '// &
            &'found within a node''s spacing')
        ! a disk between the best node and its fitted point: the fit is refused and the node stands
        call assert_true(edisk > 0, 'cell patch: a kept fit lies farther from the origin than its node')
        if( edisk > 0 )then
            e  = edisk
            rn = norm2(real(cb%node_xy(:, e), real64))
            rf = norm2(cb%fit_xy(:, e))
            one%iptcl       = [cb%iptcl(e)]
            one%iref        = [cb%iref(e)]
            one%xy          = cb%xy(:, e:e)
            one%origin_corr = [cb%origin_corr(e)]
            one%step        = CELL_STEP
            one%disk        = real(0.5_real64 * (rn + rf), real32)
            call obj%minimize_in_cell_batch(one)
            score = exp(-max(0._real32, cb%node_loss(e)))
            call assert_true(len(obj%message()) == 0 .and. one%fit(1) == CELL_FITS%outside .and. &
                &all(bits_equal(one%node_xy(:, 1), cb%node_xy(:, e))) .and. bits_equal(one%cxy(1, 1), score) .and. &
                &abs(norm2(real(one%cxy(2:3, 1), real64)) - rn) <= 1.e-5_real64, 'cell patch: a fitted point '// &
                &'outside the disk is refused and the node stands with its own score')
        endif
        ! a batch that brings no origin's best: the entry makes it on the device, the host's scan at the stored shift
        ! within the rows' gate (in the loss), and the answers are the same
        one%iptcl = cb%iptcl
        one%iref  = cb%iref
        one%xy    = cb%xy
        one%step  = CELL_STEP
        one%disk  = 0._real32
        deallocate(one%origin_corr)
        call obj%minimize_in_cell_batch(one)
        err = 0._real64
        do e = 1, n
            err = nan_max(err, abs(log(real(one%origin_corr(e), real64)) - log(real(cb%origin_corr(e), real64))) / &
                &max(1._real64, abs(log(real(cb%origin_corr(e), real64)))))
        end do
        call assert_true(len(obj%message()) == 0 .and. err <= gate .and. all(one%irot_out == cb%irot_out) .and. &
            &all(bits_equal(one%cxy, cb%cxy)), 'cell patch: a batch without the origin''s best makes it on the '// &
            &'device, the host''s scan at the stored shift within the rows'' gate, and answers the same: '//obj%message())
        ! the host route has no patch
        call objh%new_alternating(ph, lims, maxits=POLAR_CONT_MAXITS)
        call objh%minimize_in_cell_batch(cb)
        call assert_true(index(objh%message(), 'device route only') > 0 .and. all(cb%irot_out == 0), 'cell patch: '// &
            &'the host route refuses the patch, naming the device route: '//objh%message())
        call obj%kill()
        call objh%kill()
        call contd%kill()
        call conth%kill()
        call pd%kill()
        call ph%kill()
        call cd%kill()
        call ch%kill()
        call prob%kill()
    end subroutine test_device_cell_patch

    ! the dense rows' measure of a device row of losses against the host's scan vals of the same shift (scores, the
    ! exponential of the loss negated and floored at zero): the largest difference of the losses over the scan's
    ! largest loss, on the rotations the scan holds valid
    pure function row_error( loss, vals ) result(err)
        real(real32), intent(in) :: loss(:), vals(:)
        real(real64) :: err, d, dmax
        integer      :: r
        err  = 0._real64
        dmax = 0._real64
        do r = 1, size(vals)
            if( .not. vals(r) > 0._real32 ) cycle
            d    = -log(real(vals(r), real64))
            dmax = max(dmax, d)
            err  = nan_max(err, abs(real(loss(r), real64) - d))
        end do
        if( dmax > 0._real64 ) err = err / dmax
    end function row_error

    ! the step to the stationary point of the least-squares quadratic c1 + c2 a + c3 b + c4 a**2 + c5 a b + c6 b**2
    ! over the nine values v at a, b in -1..1: the normal equations solved by elimination with pivoting
    subroutine plain_step( v, d )
        real(real64), intent(in)  :: v(-1:1, -1:1)
        real(real64), intent(out) :: d(2)
        real(real64) :: m(6, 7), row(6), piv(7), det
        integer      :: ia, ib, i, j, p
        m = 0._real64
        do ib = -1, 1
            do ia = -1, 1
                row = real([1, ia, ib, ia * ia, ia * ib, ib * ib], real64)
                do i = 1, 6
                    m(i, 1:6) = m(i, 1:6) + row(i) * row
                    m(i, 7)   = m(i, 7) + row(i) * v(ia, ib)
                end do
            end do
        end do
        do i = 1, 6
            p         = i - 1 + maxloc(abs(m(i:6, i)), dim=1)
            piv       = m(p, :)
            m(p, :)   = m(i, :)
            m(i, :)   = piv / piv(i)
            do j = 1, 6
                if( j /= i ) m(j, :) = m(j, :) - m(j, i) * m(i, :)
            end do
        end do
        det  = 4._real64 * m(4, 7) * m(6, 7) - m(5, 7)**2
        d(1) = -(2._real64 * m(6, 7) * m(2, 7) - m(5, 7) * m(3, 7)) / det
        d(2) = -(2._real64 * m(4, 7) * m(3, 7) - m(5, 7) * m(2, 7)) / det
    end subroutine plain_step

    ! every solve of a batch of 64 (each particle of the solve's small fixture of seed 1 from NSTART starts) alone on one
    ! thread, in the batch on a team of one, twice on a team of four: the same bits; the digest of the results printed
    ! (equal over invocations). The team is set before the calculators are made and restored after
    subroutine test_repeatability( solve )
        integer, intent(in) :: solve
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc),    target  :: cont
        type(pftc_shsrch_grad)              :: obj
        type(polar_cont_solve_batch)        :: alone, one, four, again
        integer                             :: e, nthr0, nbad
        integer(int64)                      :: digest
        write(*,'(a,a)') 'test_repeatability ', trim(SOLVE_NAMES(solve))
        nthr0 = 1
        !$ nthr0 = omp_get_max_threads()
        !$ call omp_set_num_threads(4)
        fx = polar_cont_small_fixture(prob, solve, ELEM_SEED_CALIBRATION)
        call polar_cont_host_calcs(fx, 4, pftc, cftc, cont)
        call new_search(fx, pftc, cont, obj)
        call make_batch(fx, NSTART, alone)
        one   = alone
        four  = alone
        again = alone
        ! each solve alone: a batch of one
        call solve_alone(obj, cont, fx, alone)
        call run_batch(obj, one, 1, solve)
        call run_batch(obj, four, 4, solve)
        call run_batch(obj, again, 4, solve)
        !$ call omp_set_num_threads(nthr0)
        nbad = 0
        do e = 1, size(alone%iptcl)
            if( .not. same_result(alone, one, e) ) nbad = nbad + 1
            if( .not. same_result(alone, four, e) ) nbad = nbad + 1
            if( .not. same_result(four, again, e) ) nbad = nbad + 1
        end do
        digest = 88172645463325252_int64
        do e = 1, size(alone%iptcl)
            call digest_bits(digest, transfer(alone%cxy(:, e), [0_int32]))
            call digest_bits(digest, transfer(alone%xsol(:, e), [0_int32]))
            call digest_bits(digest, [int(alone%irot_out(e), int32), int(alone%nevals(e), int32)])
        end do
        write(*,'(a,a,a,z16.16)') '    digest of the ', trim(SOLVE_NAMES(solve)), ' solves ', digest
        call assert_int(0, nbad, 'every '//trim(SOLVE_NAMES(solve))//' solve gives the same bits alone, in a batch of 64 '// &
            &'and on teams of one and four, twice')
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_repeatability

    ! the middle fixture of solve and seed: its sections (the view fixture), the solve's terms and its recovery
    subroutine test_middle( solve, seed )
        integer, intent(in) :: solve, seed
        type(oracle_polar_cont)          :: prob
        type(polar_cont_fixture)         :: fx
        type(polarft_calc),      target  :: pftc
        type(cartft_calc),       target  :: cftc
        type(polarft_cont_calc), target  :: cont
        real(real64)                     :: err(3)
        integer                          :: q
        write(*,'(a,a,a,i0)') 'test_middle ', trim(SOLVE_NAMES(solve)), ' seed ', seed
        fx = polar_cont_middle_fixture(prob, solve, seed)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        if( solve == POLAR_CONT_SOLVES%view )then
            call polar_cont_measure_sections(fx, prob, cont, err(1:2))
            call judge('middle section', err(1), [POLAR_CONT_N64_SECT_ERR(1), POLAR_ROW_FACTOR], POLAR_CONT_CEIL_SIZES, &
                &seed)
            call judge('middle tilt derivatives', err(2), [POLAR_CONT_N64_SECT_ERR(2), POLAR_ROW_FACTOR], &
                &POLAR_CONT_CEIL_SIZES, seed)
        endif
        call polar_cont_measure_terms(fx, prob, pftc, cont, err)
        do q = 1, 3
            call judge('middle '//trim(SOLVE_NAMES(solve))//' '//trim(TERM_NAMES(q)), err(q), &
                &[POLAR_CONT_N64_TERM_ERR(q, solve), POLAR_ROW_FACTOR], POLAR_CONT_CEIL_SIZES, seed)
        end do
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
        call test_recovery(solve, seed, .true.)
    end subroutine test_middle

    ! ---- helpers ---------------------------------------------------------------------------------------------------

    ! fx's particles planted again by the objective's oracle, in double precision and rounded once: the CTF times the
    ! reference's ring shifted and rotated to the planted grid rotation; odd particles at their planted shift, even ones
    ! at the origin; each CTF set again before its section (a section staged alone takes a unit CTF); memoized
    subroutine plant_particles( fx, pftc )
        type(polar_cont_fixture), intent(in)    :: fx
        type(polarft_calc),       intent(inout) :: pftc
        type(oracle_polar_pair)      :: pair
        complex(real64), allocatable :: a(:,:)
        real(real64)                 :: sh(2)
        integer                      :: i, nbad
        nbad = 0
        do i = 1, fx%nptcls
            call pair%new(fx%box, fx%kfromto(1), cmplx(fx%rings(:, :, fx%iref(i)), kind=real64), &
                &cmplx(fx%ptcls(:, :, i), kind=real64))
            sh = 0._real64
            if( mod(i, 2) == 1 ) sh = fx%planted(1:2, i)
            a = pair%rotated(nint(fx%planted(3, i)), sh)
            call pftc%set_ptcl_ctfmat(i, fx%ctf(:, :, i))
            nbad = nbad + len(pftc%message())
            call pftc%set_ptcl_pft(i, cmplx(real(fx%ctf(:, :, i), real64) * a, kind=real32))
            nbad = nbad + len(pftc%message())
        end do
        call pftc%memoize_ptcls()
        nbad = nbad + len(pftc%message())
        call assert_int(0, nbad, 'the particles are planted again, each CTF before its section')
        call pair%kill()
    end subroutine plant_particles

    ! the stored shift (the particle's axes) of the shift s of the reference at grid rotation irot of nrots, R^T s
    pure function stored_shift( s, irot, nrots ) result(u)
        real(real64), intent(in) :: s(2)
        integer,      intent(in) :: irot, nrots
        real(real64) :: u(2), a
        a    = 2._real64 * acos(-1._real64) * real(irot - 1, real64) / real(nrots, real64)
        u(1) = s(1) * cos(a) - s(2) * sin(a)
        u(2) = s(1) * sin(a) + s(2) * cos(a)
    end function stored_shift

    ! whether a refinement returned the cell: the cell's best rotation of its scan vals and that score, bit for bit,
    ! and the cell's shift in the particle's axes (a rotation of it: its length)
    pure logical function cell_returned( cxy, irot, cell, vals, irot_cell ) result(ok)
        real(real32), intent(in) :: cxy(3), cell(2), vals(:)
        integer,      intent(in) :: irot, irot_cell
        ok = irot == irot_cell
        if( ok ) ok = bits_equal(cxy(1), vals(irot_cell))
        if( ok ) ok = abs(norm2(real(cxy(2:3), real64)) - norm2(real(cell, real64))) <= 1.e-5_real64
    end function cell_returned

    ! the calculators of fx on the host backend with a team of nthr, or on the default device when nthr is zero
    subroutine make_calcs( fx, nthr, pftc, cftc, cont )
        type(polar_cont_fixture),   intent(in)            :: fx
        integer,                    intent(in)            :: nthr
        type(polarft_calc),         target, intent(inout) :: pftc
        type(cartft_calc),          target, intent(inout) :: cftc
        type(polarft_cont_calc),    intent(inout)         :: cont
        if( nthr < 1 )then
            call polar_cont_device_calcs(fx, pftc, cftc, cont)
        else
            call polar_cont_host_calcs(fx, nthr, pftc, cftc, cont)
        endif
    end subroutine make_calcs

    ! the search object of fx's solve on the calculators: shifts within POLAR_CONT_TRS, the rotation's bound set by
    ! each solve from its seed, tilts within POLAR_CONT_TILT_BOUND
    subroutine new_search( fx, pftc, cont, obj )
        type(polar_cont_fixture), intent(in)            :: fx
        type(polarft_calc),       target, intent(in)    :: pftc
        type(polarft_cont_calc),  target, intent(in)    :: cont
        type(pftc_shsrch_grad),   intent(inout)         :: obj
        real(real32) :: lims(5, 2)
        lims(1:2, 1) = -real(POLAR_CONT_TRS, real32)
        lims(1:2, 2) =  real(POLAR_CONT_TRS, real32)
        lims(3, :)   = [1._real32, real(2 * fx%pftsz, real32)]
        lims(4:5, 1) = -real(POLAR_CONT_TILT_BOUND, real32)
        lims(4:5, 2) =  real(POLAR_CONT_TILT_BOUND, real32)
        select case( fx%solve )
            case( POLAR_CONT_SOLVES%shift )
                call obj%new_fixed(pftc, lims(1:2, :), maxits=POLAR_CONT_MAXITS)
            case( POLAR_CONT_SOLVES%joint )
                call obj%new_joint(pftc, lims(1:3, :), POLAR_CONT_MAXITS)
            case default
                call obj%new_joint_view(pftc, cont, lims, POLAR_CONT_MAXITS)
        end select
        call assert_true(len(obj%message()) == 0, 'the '//trim(SOLVE_NAMES(fx%solve))//' search is made: '//obj%message())
    end subroutine new_search

    ! the batch of fx: every particle from nstart starts, the first the planted shift displaced by START_SHIFT, the others
    ! displaced by START_RADIUS on a circle; the planted grid rotation; the drawn references
    subroutine make_batch( fx, nstart, batch )
        type(polar_cont_fixture),     intent(in)  :: fx
        integer,                      intent(in)  :: nstart
        type(polar_cont_solve_batch), intent(out) :: batch
        real(real64) :: phi, d(2)
        integer      :: n, i, k, e
        n = fx%nptcls * nstart
        allocate(batch%iptcl(n), batch%iref(n), batch%irot(n), batch%xy(2, n), batch%rref(3, 3, n))
        do i = 1, fx%nptcls
            do k = 1, nstart
                e   = (i - 1) * nstart + k
                phi = 2._real64 * acos(-1._real64) * real(k - 1, real64) / real(nstart, real64)
                d   = START_SHIFT
                if( k > 1 ) d = START_RADIUS * [cos(phi), sin(phi)]
                batch%iptcl(e)     = i
                batch%iref(e)      = fx%iref(i)
                batch%irot(e)      = nint(fx%planted(3, i))
                batch%xy(:, e)     = real(fx%planted(1:2, i) + d, real32)
                batch%rref(:, :, e) = fx%rref(:, :, fx%iref(i))
            end do
        end do
    end subroutine make_batch

    ! the batch's solves of solve by the search's batch entry on a team of nthr
    subroutine run_batch( obj, batch, nthr, solve )
        type(pftc_shsrch_grad),       intent(inout) :: obj
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer,                      intent(in)    :: nthr, solve
        character(len=:), allocatable :: msg
        if( solve == POLAR_CONT_SOLVES%shift )then
            call obj%minimize_batch(batch, nthr)
        else
            call obj%minimize_joint_batch(batch, nthr)
        endif
        msg = obj%message()
        call assert_true(len(msg) == 0, 'the batch is carried out: '//msg)
    end subroutine run_batch

    ! each solve of the batch alone, by the mirrored minimize or minimize_joint on the calling thread (the view solve's
    ! drawn reference set first), with the outputs of the batch entries
    subroutine solve_alone( obj, cont, fx, batch )
        type(pftc_shsrch_grad),       intent(inout) :: obj
        type(polarft_cont_calc),      intent(inout) :: cont
        type(polar_cont_fixture),     intent(in)    :: fx
        type(polar_cont_solve_batch), intent(inout) :: batch
        integer :: n, e, irot
        n = size(batch%iptcl)
        allocate(batch%irot_out(n), batch%cxy(3, n), batch%rotind_frac(n), batch%valid(n), batch%improved(n), &
            &batch%initial_cost(n), batch%xsol(5, n), batch%nevals(n), batch%niter(n), batch%naccepted(n))
        batch%rotind_frac  = 0._real64
        batch%valid        = .false.
        batch%improved     = .false.
        batch%initial_cost = 0._real64
        batch%xsol         = 0._real64
        do e = 1, n
            call obj%set_indices(batch%iref(e), batch%iptcl(e))
            if( fx%solve == POLAR_CONT_SOLVES%shift )then
                irot = batch%irot(e)
                batch%cxy(:, e) = obj%minimize(irot, sh_rot=batch%sh_rot, xy_in=batch%xy(:, e))
            else
                if( fx%solve == POLAR_CONT_SOLVES%view ) call cont%set_view_ref(1, fx%half(batch%iptcl(e)) == 1, &
                    &batch%rref(:, :, e))
                batch%cxy(:, e) = obj%minimize_joint(irot, batch%xy(:, e), batch%sh_rot, batch%rotind_frac(e), &
                    &evaluation_valid=batch%valid(e), improved=batch%improved(e), &
                    &initial_cost_out=batch%initial_cost(e), irot_in=batch%irot(e), &
                    &xsol=batch%xsol(1:NVARS(fx%solve), e))
            endif
            batch%irot_out(e) = irot
            call obj%get_solve_counts(batch%nevals(e), batch%niter(e), batch%naccepted(e))
        end do
    end subroutine solve_alone

    ! whether entry e of two batches holds the same results, bit for bit
    pure logical function same_result( a, b, e ) result(same)
        type(polar_cont_solve_batch), intent(in) :: a, b
        integer,                      intent(in) :: e
        same = a%irot_out(e) == b%irot_out(e) .and. all(bits_equal(a%cxy(:, e), b%cxy(:, e))) .and. &
            &bits_equal(a%rotind_frac(e), b%rotind_frac(e)) .and. all(bits_equal(a%xsol(:, e), b%xsol(:, e))) .and. &
            &(a%valid(e) .eqv. b%valid(e)) .and. (a%improved(e) .eqv. b%improved(e)) .and. a%nevals(e) == b%nevals(e)
    end function same_result

    ! whether a transaction returned its seed: the seed's cell (irots = [returned, seed]) and continuous index, its
    ! shift, and the score of its cost, bit for bit
    pure logical function seed_returned( cxy, xy, irots, rotind_frac, cost0 ) result(ok)
        real(real32), intent(in) :: cxy(3), xy(2)
        integer,      intent(in) :: irots(2)
        real(real64), intent(in) :: rotind_frac, cost0
        ok = irots(1) == irots(2) .and. bits_equal(rotind_frac, real(real(irots(2), real32), real64)) .and. &
            &all(bits_equal(cxy(2:3), xy)) .and. bits_equal(cxy(1), real(exp(-max(0._real64, cost0)), real32))
    end function seed_returned

    ! a measure printed; on seed 1 held to its ceiling, on the judged seeds to limit(2) times its frozen value limit(1)
    ! (none before it is frozen)
    subroutine judge( label, err, limit, ceiling, seed )
        character(len=*), intent(in) :: label
        real(real64),     intent(in) :: err, limit(2), ceiling
        integer,          intent(in) :: seed
        character(len=200) :: line
        write(line,'(a,i0,a,es16.9)') '    calibrate pftc_shsrch_grad '//label//' seed ', seed, ': error ', err
        write(*,'(a)') trim(line)
        if( seed == ELEM_SEED_CALIBRATION ) call assert_true(err <= ceiling, 'pftc_shsrch_grad '//label// &
            &' on seed 1 below its ceiling')
        write(line,'(a,f0.1,a)') 'pftc_shsrch_grad '//label//' within ', limit(2), ' times its frozen value'
        if( limit(1) > 0._real64 ) call assert_true(err <= limit(2) * limit(1), trim(line))
    end subroutine judge

    ! an integer as text
    pure function itoa( i ) result(str)
        integer, intent(in) :: i
        character(len=:), allocatable :: str
        character(len=16)             :: b
        write(b, '(i0)') i
        str = trim(b)
    end function itoa

    ! a real as text
    pure function es( x ) result(str)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: str
        character(len=16)             :: b
        write(b, '(es12.5)') x
        str = trim(adjustl(b))
    end function es

end module mlxf_toy_pftc_shsrch_grad_tester
