!@descr: tests of the toy pose optimizer: the resumable solve against the oracle's, recovery of planted poses, noisy agreement, independence
! The solve alone is fed the oracle's double-precision terms and held to the oracle's own solve on its fixture. The
! lockstep runs on the calculator: noise-free, each transaction recovers its planted pose; noisy, it ends where the
! oracle's solve from the same start ends. Rotation errors are 2 asin(|R - R_true|_F / (2 sqrt 2)) radians, shift
! errors Euclidean pixels. Seed 1 is held to the ceiling and calibrates; seeds 2 and 3 are judged at
! CARTFT_POSE_FLOOR_FACTOR times the frozen number; the correlation's noise-free recovery has a fixed ceiling instead. A
! particle's result depends neither on its batch nor on the team. On the host backend one thread carries each
! particle's solve to its end, judged by the same numbers.
module mlxf_toy_cartft_pose_opt_tester
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use omp_lib,                   only: omp_get_max_threads, omp_set_num_threads
use mlxf,                      only: mlx_set_default_device, mlx_default_device, MLX_DEVICES
use mlxf_test_defs,            only: OBJFUN_CC, OBJFUN_EUCLID, CARTFT_FORMS, CARTFT_ACCEPTED, &
                                     CARTFT_INVALID_PREPARATION, CARTFT_REC_ROT, CARTFT_REC_SHIFT, CARTFT_NOISY_ROT, &
                                     CARTFT_NOISY_SHIFT, CARTFT_CEIL_REC, CARTFT_CEIL_NOISY, CARTFT_CEIL_REC_CC, &
                                     CARTFT_POSE_FLOOR_FACTOR, CARTFT_TRS, CARTFT_ROTATION_BOUND, CARTFT_SOLVE_TOL, &
                                     CARTFT_OBJ_ERR, POLAR_ROW_FACTOR, LM_REQUEST_NONE, ELEM_SEED_CALIBRATION, &
                                     ELEM_SEEDS_JUDGED, parameters, cartft_fixture, cartft_pose_batch, lm_options
use mlxf_test_fftw,            only: fftw_available
use mlxf_toy_lm_solver,        only: lm_problem, lm_state, lm_begin, lm_advance, lm_answer, spd_solve_rel
use mlxf_toy_cartft_calc,      only: cartft_calc
use mlxf_toy_cartft_pose_opt,  only: cartft_pose_opt, right_increment_rotation
use mlxf_toy_cartft_workspace, only: cartft_kernel_source_available
use mlxf_cartft_fixture,       only: cartft_recovery_fixture, cartft_noisy_fixture, cartft_oracle_particle, &
                                     cartft_fixture_load, cartft_band_sums, cartft_judge, cartft_rotation_error
use mlxf_oracle_pose,          only: oracle_pose_problem, oracle_pose_fixture, oracle_pose_fixture_pose
use mlxf_test_reduce,          only: nan_max, nan_maxval
use mlxf_test_utils,           only: assert_true, assert_int, device_name, test_devices, bits_equal, digest_bits
implicit none
private
public :: run_all_cartft_pose_opt_tests

! the team of the independence check
integer,      parameter :: NTEAM            = 4
! the host backend among the calculator's evaluation forms (CARTFT_FORMS holds the device's)
integer,      parameter :: FORM_HOST        = 0
! the oracle's solve: its parameter scaling, its step caps and its two short-step stops
real(real64), parameter :: ORACLE_SCALE(5)  = [0.1_real64, 0.1_real64, 0.1_real64, 1._real64, 1._real64]
real(real64), parameter :: ORACLE_ROT_CAP   = 0.1_real64
real(real64), parameter :: ORACLE_SHIFT_CAP = 1._real64
real(real64), parameter :: ORACLE_STEP_STOP = 1.e-8_real64

! the solve alone on the oracle's problem: the current and the trial pose, the oracle's step caps, no cumulative
! bound (the oracle's solve has none)
type, extends(lm_problem) :: oracle_lm_problem
    real(real64) :: rotmat(3, 3)       = 0._real64
    real(real64) :: shift(2)           = 0._real64
    real(real64) :: trial_rotmat(3, 3) = 0._real64
    real(real64) :: trial_shift(2)     = 0._real64
  contains
    procedure :: limit_step      => oracle_limit_step
    procedure :: propose         => oracle_propose
    procedure :: accept          => oracle_accept
    procedure :: observable      => oracle_observable
    procedure :: negligible_step => oracle_negligible_step
end type oracle_lm_problem

! a lockstep run's shift bound (pixels) and the calculator's evaluation form
type :: run_setup
    real(real32) :: trs  = 0._real32
    integer      :: form = 1
end type run_setup

contains

    subroutine run_all_cartft_pose_opt_tests
        integer, allocatable :: devs(:)
        integer              :: i, original, j, k, form
        logical              :: l_fused
        write(*,'(a)') '**** running all cartft_pose_opt tests ****'
        call test_solve_alone('euclid')
        call test_solve_alone('cc')
        if( fftw_available() )then
            write(*,'(a)') '  on the host backend'
            call test_recovery(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, FORM_HOST)
            call test_recovery(OBJFUN_CC, ELEM_SEED_CALIBRATION, FORM_HOST)
            call test_noisy(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, FORM_HOST)
            call test_noisy(OBJFUN_CC, ELEM_SEED_CALIBRATION, FORM_HOST)
            do j = 1, size(ELEM_SEEDS_JUDGED)
                call test_recovery(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), FORM_HOST)
                call test_recovery(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), FORM_HOST)
                call test_noisy(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), FORM_HOST)
                call test_noisy(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), FORM_HOST)
            end do
            call test_independence(OBJFUN_EUCLID, FORM_HOST)
            call test_independence(OBJFUN_CC, FORM_HOST)
            call test_shell_residual(FORM_HOST)
        else
            write(*,'(a)') 'SKIP: built without FFTW: the pose optimizer on the host backend'
        endif
        call test_devices(devs)
        original = mlx_default_device()
        l_fused  = cartft_kernel_source_available()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            call test_refusals()
            ! the graph form on every device, the fused form on the GPU where its source is available, with the same
            ! frozen numbers
            if( devs(i) == MLX_DEVICES%gpu .and. .not. l_fused ) write(*,'(a)') 'SKIP: MLX refuses the fused '//&
                &'form''s kernel here: the fused pose evaluation'
            do k = 1, merge(2, 1, devs(i) == MLX_DEVICES%gpu .and. l_fused)
                form = merge(CARTFT_FORMS%graph, CARTFT_FORMS%fused, k == 1)
                call test_recovery(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, form)
                call test_recovery(OBJFUN_CC, ELEM_SEED_CALIBRATION, form)
                call test_noisy(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, form)
                call test_noisy(OBJFUN_CC, ELEM_SEED_CALIBRATION, form)
                do j = 1, size(ELEM_SEEDS_JUDGED)
                    call test_recovery(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), form)
                    call test_recovery(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), form)
                    call test_noisy(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), form)
                    call test_noisy(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), form)
                end do
                call test_independence(OBJFUN_EUCLID, form)
                call test_independence(OBJFUN_CC, form)
                if( devs(i) == MLX_DEVICES%gpu ) call test_repeatability(form)
            end do
            call test_rotation_only()
            call test_shell_residual(CARTFT_FORMS%graph)
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_cartft_pose_opt_tests

    ! ---- the solve alone -----------------------------------------------------------------------------------------

    ! the resumable solve fed the oracle's terms from the oracle fixture's displaced start: the oracle's accepted
    ! steps, and its final pose within CARTFT_SOLVE_TOL
    subroutine test_solve_alone( objective )
        character(len=*), intent(in) :: objective
        type(oracle_pose_problem) :: prob
        type(oracle_lm_problem)   :: lp
        type(lm_state)            :: st
        type(lm_options)          :: options
        real(real64), allocatable :: trace(:,:)
        real(real64)              :: r0(3, 3), s0(2), r(3, 3), s(2), f0, f, g(5), h(5, 5), rt(3, 3), stt(2)
        integer                   :: ostatus, req
        logical                   :: ok
        write(*,'(a)') 'test_solve_alone '//objective
        call oracle_pose_fixture(objective, prob)
        call oracle_pose_fixture_pose(.true., r0, s0)
        r = r0
        s = s0
        call prob%solve(r, s, trace, ostatus)
        options%scale  = ORACLE_SCALE
        options%active = [.true., .true., .true., .true., .true.]
        lp%rotmat      = r0
        lp%shift       = s0
        f0 = prob%objective(r0, s0)
        call prob%derivatives(r0, s0, g, h)
        ok = lm_begin(st, options, f0, g, h)
        call assert_true(ok, 'the resumable solve begins from the oracle''s seed terms')
        do
            call lm_advance(st, lp, req)
            if( req == LM_REQUEST_NONE ) exit
            f = prob%objective(lp%trial_rotmat, lp%trial_shift)
            call prob%derivatives(lp%trial_rotmat, lp%trial_shift, g, h)
            call lm_answer(st, lp, f, g, h)
        end do
        rt  = r0
        stt = s0
        if( st%outcome%f < f0 )then
            rt  = lp%rotmat
            stt = lp%shift
        endif
        write(*,'(a,2(1x,i0),2es11.3)') '    accepted steps (oracle, toy) and final rotation and shift differences:', &
            &count(trace(3, :) > 0.5_real64), st%outcome%naccepted, cartft_rotation_error(rt, r), norm2(stt - s)
        call assert_int(count(trace(3, :) > 0.5_real64), st%outcome%naccepted, &
            &'the resumable solve takes the oracle''s accepted steps ('//objective//')')
        call assert_true(cartft_rotation_error(rt, r) <= CARTFT_SOLVE_TOL .and. norm2(stt - s) <= CARTFT_SOLVE_TOL, &
            &'the resumable solve ends at the oracle''s pose within 1e-10 ('//objective//')')
        call prob%kill()
    end subroutine test_solve_alone

    ! ---- the lockstep --------------------------------------------------------------------------------------------

    ! the optimizer's refusals, and an invalid slot that gets its status without an evaluation
    subroutine test_refusals
        type(cartft_pose_opt)     :: opt
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        write(*,'(a)') 'test_refusals'
        call opt%new(15, 16, CARTFT_TRS, CARTFT_ROTATION_BOUND)
        call assert_true(index(opt%message(), 'refused') > 0, 'cartft_pose_opt refuses an odd box')
        fx = cartft_recovery_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        call calc%new(1, fx%box, fx%nptcls + 1)
        call cartft_fixture_load(fx, calc)
        call batch_of(fx, batch)
        call opt%refine_pose_batch(calc, batch)
        call assert_true(index(opt%message(), 'no optimizer') > 0, 'a batch before new is refused')
        call opt%new(fx%box, fx%box, CARTFT_TRS, CARTFT_ROTATION_BOUND)
        batch%iptcl(1) = fx%nptcls + 1
        call opt%refine_pose_batch(calc, batch)
        call assert_true(batch%status(1) == CARTFT_INVALID_PREPARATION .and. batch%passes(1) == 0, &
            &'an unprepared slot gets CARTFT_INVALID_PREPARATION without an evaluation')
        call assert_true(all(batch%status(2:) == CARTFT_ACCEPTED), 'the batch''s other transactions commit')
        call calc%kill()
        call prob%kill()
    end subroutine test_refusals

    ! noise-free recovery of the planted poses by the lockstep from displaced starts (trs 5 pixels, 10 degrees)
    subroutine test_recovery( objfun, seed, form )
        integer, intent(in) :: objfun, seed, form
        type(cartft_pose_opt)     :: opt
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        real(real64)              :: erot, eshift
        integer                   :: i
        character(len=16)         :: label
        label = merge('cc    ', 'euclid', objfun == OBJFUN_CC)
        if( form == CARTFT_FORMS%fused ) label = trim(label)//' fused'
        if( form == FORM_HOST ) label = trim(label)//' host'
        write(*,'(a,i0)') 'test_recovery '//trim(label)//' seed ', seed
        fx = cartft_recovery_fixture(prob, objfun, seed)
        call run_batch(fx, calc, opt, run_setup(CARTFT_TRS, form), batch)
        erot   = 0._real64
        eshift = 0._real64
        do i = 1, fx%nptcls
            erot   = nan_max(erot, cartft_rotation_error(batch%rotmat(:, :, i), fx%rot0(:, :, i)))
            eshift = nan_max(eshift, norm2(batch%shift(:, i) - fx%shift0(:, i)))
        end do
        write(*,'(a,8(1x,i0),a,8(1x,i0))') '    statuses', batch%status, '; passes', batch%passes
        write(*,'(a,i0,a)') '    starts the reference solve''s guard trapped and drew again: ', fx%ntrapped, &
            &trim(trapped_line(fx))
        call assert_true(all(batch%status == CARTFT_ACCEPTED), 'every noise-free transaction commits ('//trim(label)//')')
        if( objfun == OBJFUN_EUCLID )then
            call cartft_judge('recovery '//trim(label)//' rotation', erot, [CARTFT_REC_ROT, CARTFT_POSE_FLOOR_FACTOR], CARTFT_CEIL_REC, seed)
            call cartft_judge('recovery '//trim(label)//' shift', eshift, [CARTFT_REC_SHIFT, CARTFT_POSE_FLOOR_FACTOR], CARTFT_CEIL_REC, seed)
        else
            ! the correlation's float32 floor is held to a fixed ceiling; the noisy agreement does the fine judging
            write(*,'(a,i0,2(a,es16.9))') '    cartft recovery cc seed ', seed, ': rotation ', erot, ' shift ', eshift
            call assert_true(erot <= CARTFT_CEIL_REC_CC .and. eshift <= CARTFT_CEIL_REC_CC, &
                &'cartft recovery cc within its fixed ceiling 1e-3')
        endif
        call calc%kill()
        call prob%kill()
    end subroutine test_recovery

    ! with trs = 0 only the rotation is refined: a start at the planted shift recovers the rotation, and the shift
    ! returns bit for bit
    subroutine test_rotation_only
        type(cartft_pose_opt)     :: opt
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        real(real64)              :: erot
        integer                   :: i
        write(*,'(a)') 'test_rotation_only'
        fx = cartft_recovery_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        fx%shift(:, 2, :) = fx%shift0
        call run_batch(fx, calc, opt, run_setup(0._real32, CARTFT_FORMS%graph), batch)
        erot = 0._real64
        do i = 1, fx%nptcls
            erot = nan_max(erot, cartft_rotation_error(batch%rotmat(:, :, i), fx%rot0(:, :, i)))
        end do
        call assert_true(all(bits_equal(batch%shift, fx%shift0)), 'with trs = 0 the shifts return bit for bit')
        call cartft_judge('rotation-only rotation', erot, [CARTFT_REC_ROT, CARTFT_POSE_FLOOR_FACTOR], CARTFT_CEIL_REC, ELEM_SEED_CALIBRATION)
        call calc%kill()
        call prob%kill()
    end subroutine test_rotation_only

    ! noisy particles: the lockstep's committed pose against the oracle's solve from the same start
    subroutine test_noisy( objfun, seed, form )
        integer, intent(in) :: objfun, seed, form
        type(cartft_pose_opt)     :: opt
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        real(real64), allocatable :: trace(:,:)
        real(real64)              :: erot, eshift, r(3, 3), s(2)
        integer                   :: i, ostatus
        character(len=16)         :: label
        label = merge('cc    ', 'euclid', objfun == OBJFUN_CC)
        if( form == CARTFT_FORMS%fused ) label = trim(label)//' fused'
        if( form == FORM_HOST ) label = trim(label)//' host'
        write(*,'(a,i0)') 'test_noisy '//trim(label)//' seed ', seed
        fx = cartft_noisy_fixture(prob, objfun, seed)
        call run_batch(fx, calc, opt, run_setup(CARTFT_TRS, form), batch)
        erot   = 0._real64
        eshift = 0._real64
        do i = 1, fx%nptcls
            call cartft_oracle_particle(fx, prob, i)
            r = fx%rot(:, :, 2, i)
            s = fx%shift(:, 2, i)
            call prob%solve(r, s, trace, ostatus)
            erot   = nan_max(erot, cartft_rotation_error(batch%rotmat(:, :, i), r))
            eshift = nan_max(eshift, norm2(batch%shift(:, i) - s))
        end do
        write(*,'(a,4(1x,i0),a,4(1x,i0))') '    statuses', batch%status, '; passes', batch%passes
        call assert_true(all(batch%status == CARTFT_ACCEPTED), 'every noisy transaction commits ('//trim(label)//')')
        call cartft_judge('noisy '//trim(label)//' rotation', erot, [CARTFT_NOISY_ROT, CARTFT_POSE_FLOOR_FACTOR], CARTFT_CEIL_NOISY, seed)
        call cartft_judge('noisy '//trim(label)//' shift', eshift, [CARTFT_NOISY_SHIFT, CARTFT_POSE_FLOOR_FACTOR], CARTFT_CEIL_NOISY, seed)
        call calc%kill()
        call prob%kill()
    end subroutine test_noisy

    ! a particle's pose, status and passes do not depend on its batch (alone by refine_pose against the batch of
    ! all) nor on the host team (one thread against NTEAM), bit for bit
    subroutine test_independence( objfun, form )
        integer, intent(in) :: objfun, form
        type(cartft_pose_opt)     :: opt
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: one, team
        real(real64)              :: r(3, 3), s(2)
        integer                   :: i, nthr0
        logical                   :: same
        write(*,'(a)') 'test_independence'
        fx    = cartft_recovery_fixture(prob, objfun, ELEM_SEED_CALIBRATION)
        nthr0 = omp_get_max_threads()
        call omp_set_num_threads(1)
        call run_batch(fx, calc, opt, run_setup(CARTFT_TRS, form), one)
        call omp_set_num_threads(NTEAM)
        call batch_of(fx, team)
        call opt%refine_pose_batch(calc, team)
        call omp_set_num_threads(nthr0)
        call assert_true(same_results(one, team), 'a team of four gives one thread''s poses, statuses and passes, bit '// &
            &'for bit')
        same = .true.
        do i = 1, fx%nptcls
            r = fx%rot(:, :, 2, i)
            s = fx%shift(:, 2, i)
            call opt%refine_pose(calc, 1, fx%half(i) == 1, i, r, s)
            same = same .and. all(bits_equal(r, one%rotmat(:, :, i))) .and. all(bits_equal(s, one%shift(:, i))) .and. &
                   &opt%get_status() == one%status(i)
        end do
        call assert_true(same, 'a particle alone ends as in its batch, bit for bit')
        call calc%kill()
        call prob%kill()
    end subroutine test_independence

    ! the residual's power by shell at each committed pose against shell sums formed in double precision from the
    ! oracle's model there
    subroutine test_shell_residual( form )
        integer, intent(in) :: form
        type(cartft_pose_opt)     :: opt
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        real(real64), allocatable :: want(:)
        real(real64)              :: worst, f0
        integer                   :: i
        write(*,'(a)') 'test_shell_residual'
        fx = cartft_recovery_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        call run_batch(fx, calc, opt, run_setup(CARTFT_TRS, form), batch)
        call assert_true(allocated(batch%shell_residual), 'the batch returns the residual''s power by shell')
        if( .not. allocated(batch%shell_residual) ) return
        worst = 0._real64
        do i = 1, fx%nptcls
            fx%rot(:, :, 2, i) = batch%rotmat(:, :, i)
            fx%shift(:, 2, i)  = batch%shift(:, i)
            call cartft_oracle_particle(fx, prob, i)
            call cartft_band_sums(fx, prob, [i, 2], f0, want)
            worst = nan_max(worst, nan_maxval(abs(batch%shell_residual(:, i) - want)) / (prob%power() * f0))
        end do
        write(*,'(a,es10.3)') '    shell residual at the committed poses: largest error over the power times f0 ', worst
        call assert_true(worst <= POLAR_ROW_FACTOR * CARTFT_OBJ_ERR, 'the shell residual at the committed poses '// &
            &'matches the oracle''s model within the objective''s tolerance')
        call calc%kill()
        call prob%kill()
    end subroutine test_shell_residual

    ! two runs of the recovery batch give the same bits; the digest is printed for two invocations
    subroutine test_repeatability( form )
        integer, intent(in) :: form
        type(cartft_pose_opt)     :: opt
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: b1, b2
        integer(int64)            :: dig
        character(len=16)         :: hex
        write(*,'(a)') 'test_repeatability'
        fx = cartft_recovery_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        call run_batch(fx, calc, opt, run_setup(CARTFT_TRS, form), b1)
        call batch_of(fx, b2)
        call opt%refine_pose_batch(calc, b2)
        call assert_true(same_results(b1, b2), 'two runs of the lockstep give the same poses, statuses and passes')
        dig = 0_int64
        call digest_bits(dig, transfer(b1%rotmat, 1_int32, 2 * size(b1%rotmat)))
        call digest_bits(dig, transfer(b1%shift, 1_int32, 2 * size(b1%shift)))
        call digest_bits(dig, b1%status)
        call digest_bits(dig, b1%passes)
        write(hex, '(z16.16)') dig
        write(*,'(a)') '    digest cartft_pose_opt '//merge('fused', 'graph', form == CARTFT_FORMS%fused)//' '//hex
        call calc%kill()
        call prob%kill()
    end subroutine test_repeatability

    ! ---- helpers -------------------------------------------------------------------------------------------------

    ! the fixture loaded into a new calculator of setup's form, an optimizer of its shift bound, and the batch of its
    ! starts refined
    subroutine run_batch( fx, calc, opt, setup, batch )
        type(cartft_fixture),    intent(in)    :: fx
        type(cartft_calc),       intent(inout) :: calc
        type(cartft_pose_opt),   intent(inout) :: opt
        type(run_setup),         intent(in)    :: setup
        type(cartft_pose_batch), intent(out)   :: batch
        real(real64) :: kernels(2)
        if( setup%form == FORM_HOST )then
            call calc%new(1, fx%box, fx%nptcls, params=parameters(l_mlx=.false.))
            call cartft_fixture_load(fx, calc)
        else
            call calc%new(1, fx%box, fx%nptcls)
            call cartft_fixture_load(fx, calc)
            call calc%set_eval_form(setup%form)
        endif
        call opt%new(fx%box, fx%box, setup%trs, CARTFT_ROTATION_BOUND)
        call batch_of(fx, batch)
        call opt%refine_pose_batch(calc, batch)
        call assert_true(len(opt%message()) == 0, 'the lockstep runs: '//opt%message())
        if( setup%form == CARTFT_FORMS%fused )then
            kernels = calc%eval_kernels()
            call assert_true(kernels(1) >= 1._real64 .and. calc%eval_form() == CARTFT_FORMS%fused, &
                &'the fused lockstep really evaluated a fused kernel without falling back')
        endif
    end subroutine run_batch

    ! the batch of the fixture's particles at their starts (pose 2)
    subroutine batch_of( fx, batch )
        type(cartft_fixture),    intent(in)  :: fx
        type(cartft_pose_batch), intent(out) :: batch
        integer :: i
        allocate(batch%iptcl(fx%nptcls), batch%state(fx%nptcls), batch%iseven(fx%nptcls))
        allocate(batch%rotmat(3, 3, fx%nptcls), batch%shift(2, fx%nptcls))
        do i = 1, fx%nptcls
            batch%iptcl(i)        = i
            batch%state(i)        = 1
            batch%iseven(i)       = fx%half(i) == 1
            batch%rotmat(:, :, i) = fx%rot(:, :, 2, i)
            batch%shift(:, i)     = fx%shift(:, 2, i)
        end do
    end subroutine batch_of

    ! the distances (radians) at which the trapped draws' reference solves ended, as one line
    function trapped_line( fx ) result(line)
        type(cartft_fixture), intent(in) :: fx
        character(len=:), allocatable :: line
        character(len=16)             :: buf
        integer                       :: k
        line = ''
        if( fx%ntrapped == 0 ) return
        line = ', ending at (rad)'
        do k = 1, size(fx%trapped_err)
            write(buf, '(es10.3)') fx%trapped_err(k)
            line = line//' '//trim(adjustl(buf))
        end do
    end function trapped_line

    logical function same_results( a, b )
        type(cartft_pose_batch), intent(in) :: a, b
        same_results = all(bits_equal(a%rotmat, b%rotmat)) .and. all(bits_equal(a%shift, b%shift)) .and. &
                       &all(a%status == b%status) .and. all(a%passes == b%passes)
    end function same_results

    ! ---- the solve alone's problem -------------------------------------------------------------------------------

    subroutine oracle_limit_step( self, step, bounded )
        class(oracle_lm_problem), intent(inout) :: self
        real(real64),             intent(inout) :: step(:)
        logical,                  intent(out)   :: bounded
        real(real64) :: nrm
        bounded = .false.
        nrm     = norm2(step(1:3))
        if( nrm > ORACLE_ROT_CAP )then
            step(1:3) = step(1:3) * ORACLE_ROT_CAP / nrm
            bounded   = .true.
        endif
        nrm = norm2(step(4:5))
        if( nrm > ORACLE_SHIFT_CAP )then
            step(4:5) = step(4:5) * ORACLE_SHIFT_CAP / nrm
            bounded   = .true.
        endif
    end subroutine oracle_limit_step

    logical function oracle_propose( self, step ) result(feasible)
        class(oracle_lm_problem), intent(inout) :: self
        real(real64),             intent(in)    :: step(:)
        self%trial_rotmat = right_increment_rotation(self%rotmat, step(1:3))
        self%trial_shift  = self%shift + step(4:5)
        feasible          = .true.
    end function oracle_propose

    logical function oracle_accept( self, ratio ) result(changed)
        class(oracle_lm_problem), intent(inout) :: self
        real(real64),             intent(in)    :: ratio
        self%rotmat = self%trial_rotmat
        self%shift  = self%trial_shift
        changed     = .false.
    end function oracle_accept

    logical function oracle_observable( self, scaled_g, scaled_curv ) result(observable)
        class(oracle_lm_problem), intent(inout) :: self
        real(real64),             intent(in)    :: scaled_g(:), scaled_curv(:,:)
        real(real64) :: ignored(size(scaled_g))
        call spd_solve_rel(scaled_curv, -scaled_g, ignored, observable)
    end function oracle_observable

    logical function oracle_negligible_step( self, step ) result(negligible)
        class(oracle_lm_problem), intent(inout) :: self
        real(real64),             intent(in)    :: step(:)
        negligible = norm2(step(1:3)) < ORACLE_STEP_STOP .and. norm2(step(4:5)) < ORACLE_STEP_STOP
    end function oracle_negligible_step

end module mlxf_toy_cartft_pose_opt_tester
