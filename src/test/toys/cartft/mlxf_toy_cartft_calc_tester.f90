!@descr: tests of the toy Cartesian calculator: prediction and normal terms against the pose oracle, the clamp, a near tie, repeatability
! Measures (f0 is the model's and the particle's weighted powers over the particle's, 1 for the correlation; G the
! oracle's matrix over its scale): predict, a pixel's error over the gather of |f| where that is not small, and the
! largest error over the largest gather; the objective,
! its error over f0; the gradient, the largest of |g - go| / sqrt(2 G(a,a) f0); the matrix, the largest of
! |H - Ho| / sqrt(Ho(a,a) Ho(b,b)); the scale, its relative error; the shift terms as the gradient and the matrix.
! Seed 1 is held to the ceiling and calibrates; seeds 2 and 3 are judged at POLAR_ROW_FACTOR times the frozen number.
! The host backend is judged by the same measures: on seed 1 within the frozen numbers themselves.
module mlxf_toy_cartft_calc_tester
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_nan
use omp_lib,                   only: omp_get_max_threads, omp_set_num_threads
use mlxf,                      only: mlx_set_default_device, mlx_default_device, mlx_live_count, MLX_DEVICES
use mlxf_test_defs,            only: OBJFUN_CC, OBJFUN_EUCLID, CARTFT_FORMS, CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, &
                                     CARTFT_FUSED_COMPENSATED, CARTFT_PARTIALS_FUSED, CARTFT_POSE_FLOOR_FACTOR, &
                                     CARTFT_PRED_ERR, CARTFT_OBJ_ERR, CARTFT_GRAD_ERR, CARTFT_MAT_ERR, &
                                     CARTFT_SCALE_ERR, CARTFT_N64_ERR, CARTFT_PRED_GLOBAL_ERR, CARTFT_N64_GLOBAL_ERR, &
                                     CARTFT_CEIL_SMALL, CARTFT_CEIL_SIZES, CARTFT_PARTIALS_GRID, CARTFT_TILE_DEFAULT, &
                                     CARTFT_PARTIALS, POLAR_ROW_FACTOR, ELEM_SEED_CALIBRATION, ELEM_SEEDS_JUDGED, &
                                     parameters, cartft_fixture, cartft_term_errors, cartft_pose_batch, &
                                     cartft_pose_terms, FFTW_MISSING
use mlxf_test_fftw,            only: fftw_available
use mlxf_toy_cartft_calc,      only: cartft_calc
use mlxf_toy_cartft_workspace, only: cartft_kernel_source_available
use mlxf_cartft_fixture,       only: cartft_terms_fixture, cartft_middle_fixture, cartft_oracle_particle, &
                                     cartft_fixture_load, cartft_band_sums, cartft_judge, cartft_measure_terms, &
                                     cartft_measure_shift_terms, cartft_measure_predict, cartft_batch_of
use mlxf_oracle_pose,          only: oracle_pose_problem, oracle_pose_euler
use mlxf_test_reduce,          only: nan_max, nan_maxval
use mlxf_test_utils,           only: assert_true, device_name, test_devices, bits_equal, digest_bits
implicit none
private
public :: run_all_cartft_calc_tests, run_all_cartft_calc_n64_tests

! the near tie: pixel (3, 0) under a rotation about z whose cosine is 3/4 plus this, so that its first padded
! coordinate 6 cos lies this much times 6 above 4.5
real(real64), parameter :: TIE_OFFSET = 1.e-7_real64
real(real64), parameter :: TIE_MARGIN = 1.e-6_real64
! the clamp's bounds as SIMPLE states them
real(real64), parameter :: CLAMP_LOW  = 0.05_real64
real(real64), parameter :: CLAMP_HIGH = 20._real64
! the host backend among the evaluation's forms (CARTFT_FORMS holds the device's), and the team of its check
integer,      parameter :: FORM_HOST  = 0
integer,      parameter :: NTEAM      = 4

contains

    subroutine run_all_cartft_calc_tests
        integer, allocatable :: devs(:)
        integer              :: i, original, j
        logical              :: l_fused
        write(*,'(a)') '**** running all cartft_calc tests ****'
        call test_host_lifecycle()
        if( fftw_available() )then
            write(*,'(a)') '  on the host backend'
            call test_host_small_residual_terms()
            call test_terms(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, FORM_HOST)
            call test_terms(OBJFUN_CC, ELEM_SEED_CALIBRATION, FORM_HOST)
            do j = 1, size(ELEM_SEEDS_JUDGED)
                call test_terms(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), FORM_HOST)
                call test_terms(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), FORM_HOST)
            end do
            call test_near_tie(FORM_HOST)
            call test_shell_residual(FORM_HOST)
            call test_host_teams(OBJFUN_EUCLID)
            call test_host_teams(OBJFUN_CC)
        else
            write(*,'(a)') 'SKIP: built without FFTW: the host backend of the Cartesian calculator'
        endif
        call test_devices(devs)
        original = mlx_default_device()
        l_fused  = cartft_kernel_source_available()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            call test_refusals()
            call test_terms(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, CARTFT_FORMS%graph)
            call test_terms(OBJFUN_CC, ELEM_SEED_CALIBRATION, CARTFT_FORMS%graph)
            do j = 1, size(ELEM_SEEDS_JUDGED)
                call test_terms(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), CARTFT_FORMS%graph)
                call test_terms(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), CARTFT_FORMS%graph)
            end do
            call test_near_tie(CARTFT_FORMS%graph)
            call test_shell_residual(CARTFT_FORMS%graph)
            if( devs(i) == MLX_DEVICES%gpu )then
                call test_repeatability(OBJFUN_EUCLID, CARTFT_FORMS%graph)
                call test_repeatability(OBJFUN_CC, CARTFT_FORMS%graph)
                call test_fused_refusal()
            endif
            ! the fused form where MLX builds its kernel, judged with the graph form's frozen numbers
            if( devs(i) == MLX_DEVICES%gpu .and. .not. l_fused ) write(*,'(a)') 'SKIP: MLX refuses the fused '//&
                &'form''s kernel here: the fused pose evaluation'
            if( devs(i) == MLX_DEVICES%gpu .and. l_fused )then
                call test_fused_flat_reference()
                call test_terms(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, CARTFT_FORMS%fused)
                call test_terms(OBJFUN_CC, ELEM_SEED_CALIBRATION, CARTFT_FORMS%fused)
                do j = 1, size(ELEM_SEEDS_JUDGED)
                    call test_terms(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), CARTFT_FORMS%fused)
                    call test_terms(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), CARTFT_FORMS%fused)
                end do
                call test_near_tie(CARTFT_FORMS%fused)
                call test_repeatability(OBJFUN_EUCLID, CARTFT_FORMS%fused)
                call test_repeatability(OBJFUN_CC, CARTFT_FORMS%fused)
            endif
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_cartft_calc_tests

    ! An impulse at the FFT origin makes every padded Fourier coefficient the same.
    ! A matching image has zero residual, and no rotation can change its score.
    subroutine test_fused_flat_reference()
        use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
        use mlxf_test_defs,            only: cartft_eval_entries
        use mlxf_toy_cartft_workspace, only: cartft_workspace
        integer,      parameter   :: BOX = 16, NPIX = 64
        real(real32), parameter   :: LEVELS(4) = [1._real32, 8192._real32, 0._real32, 8192._real32]
        type(cartft_workspace)    :: work
        type(cartft_eval_entries) :: entries
        real(real32)              :: padded(2*BOX, 2*BOX, 2*BOX), table(4, NPIX), transfer(NPIX, 1)
        complex(real32)           :: observed(NPIX, 1)
        real(real32), allocatable :: partials(:,:,:), curvature(:,:)
        integer                   :: i, j, status
        entries%slot = [1]
        entries%ref  = [1]
        ! Padded first two rows of the 60-degree rotation about (1,1,1).
        entries%rows = reshape([4., -2., 4., 4., 4., -2., 0., 0., 3.]/3., [9, 1])
        do i = 1, NPIX
            table(:, i) = [real(mod(i-1, 8)), real((i-1)/8-3), 2., 1.]
        end do
        transfer = 1.
        do j = 1, size(LEVELS)
            call work%new_refs(BOX, 1)
            padded = 0.
            padded(1, 1, 1) = LEVELS(j)*BOX**3
            ! A second impulse one half-period along y gives Fourier coefficients
            ! with exactly representable differences on top of the background.
            if( j >= 3 ) padded(1, 1+BOX, 1) = real(BOX**3, real32)
            call work%set_ref(1, padded, status)
            call assert_true(status == 0, 'Fourier reference prepared')
            if( status /= 0 ) return
            observed = cmplx(merge(LEVELS(j), 1._real32, j <= 2), 0._real32, real32)
            call work%upload(observed, transfer, table, status)
            call assert_true(status == 0, 'observations uploaded')
            if( status /= 0 ) return
            call work%set_form(CARTFT_FORMS%fused)
            call work%evaluate(entries, partials, status)
            call assert_true(status == 0 .and. work%get_form() == CARTFT_FORMS%fused, 'reference used the fused evaluator')
            if( status /= 0 ) return
            ! Six rotation entries of the packed upper triangle after the cost and five gradients.
            select case(j)
                case(1, 2)
                    call assert_true(all(bits_equal(abs(partials(1:4, :,:)), 0._real32)), &
                        &'flat reference has zero residual power and rotation gradient')
                    call assert_true(all(bits_equal(abs(partials([7, 12, 16], :,:)), 0._real32)), &
                        &'flat reference has zero rotation curvature')
                case(3)
                    curvature = partials([7, 8, 9, 12, 13, 16], :, 1)
                    call assert_true(all(ieee_is_finite(curvature)) .and. any(abs(curvature) > 1.), &
                        &'structured reference has measurable rotation curvature')
                case(4)
                    write(*,'(a,2es14.5)') '    offset change in rotation curvature and unshifted peak: ', &
                        nan_maxval(abs(partials([7, 8, 9, 12, 13, 16], :, 1)-curvature)), nan_maxval(abs(curvature))
                    call assert_true(all(bits_equal(partials([7, 8, 9, 12, 13, 16], :, 1), curvature)), &
                        &'adding a real constant preserves structured rotation curvature')
            end select
            call work%kill()
        end do
    end subroutine test_fused_flat_reference

    ! the middle fixture (box 64, shells 2 to 25) on seeds 1 to 3, and the accumulation table: the errors of the
    ! objective, the gradient and the matrix for each partials-per-sum count of the grid, on seed 1
    subroutine run_all_cartft_calc_n64_tests
        integer, allocatable :: devs(:)
        integer              :: i, original, j, k, form
        logical              :: l_fused
        write(*,'(a)') '**** running all cartft_calc_n64 tests ****'
        if( fftw_available() )then
            write(*,'(a)') '  on the host backend'
            call test_middle(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, .false., FORM_HOST)
            call test_middle(OBJFUN_CC, ELEM_SEED_CALIBRATION, .false., FORM_HOST)
            do j = 1, size(ELEM_SEEDS_JUDGED)
                call test_middle(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), .false., FORM_HOST)
                call test_middle(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), .false., FORM_HOST)
            end do
        else
            write(*,'(a)') 'SKIP: built without FFTW: the host backend of the Cartesian calculator'
        endif
        call test_devices(devs)
        original = mlx_default_device()
        l_fused  = cartft_kernel_source_available()
        do i = 1, size(devs)
            call mlx_set_default_device(devs(i))
            write(*,'(a)') '  on the '//device_name(devs(i))
            if( devs(i) == MLX_DEVICES%gpu .and. .not. l_fused ) write(*,'(a)') 'SKIP: MLX refuses the fused '//&
                &'form''s kernel here: the fused pose evaluation'
            do k = 1, merge(2, 1, devs(i) == MLX_DEVICES%gpu .and. l_fused)
                form = merge(CARTFT_FORMS%graph, CARTFT_FORMS%fused, k == 1)
                call test_middle(OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, .true., form)
                call test_middle(OBJFUN_CC, ELEM_SEED_CALIBRATION, .true., form)
                do j = 1, size(ELEM_SEEDS_JUDGED)
                    call test_middle(OBJFUN_EUCLID, ELEM_SEEDS_JUDGED(j), .false., form)
                    call test_middle(OBJFUN_CC, ELEM_SEEDS_JUDGED(j), .false., form)
                end do
            end do
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_cartft_calc_n64_tests

    ! ---- the small fixtures --------------------------------------------------------------------------------------

    ! the refusals of the calculator, each with its message, and the release of every handle at kill
    subroutine test_refusals
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        type(cartft_pose_terms)   :: terms
        integer                   :: live0
        write(*,'(a)') 'test_refusals'
        live0 = mlx_live_count()
        call calc%new(1, 15, 2)
        call assert_true(index(calc%message(), 'refused') > 0, 'cartft_calc refuses an odd box')
        fx = cartft_terms_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        call calc%new(1, fx%box, fx%nptcls)
        call cartft_batch_of(fx, [1], batch)
        call calc%pose_normal_terms_batch(batch, terms)
        call assert_true(index(calc%message(), 'reference is not set') > 0 .and. ieee_is_nan(terms%objective(1)), &
            &'an evaluation before set_ref is refused with NaN terms')
        call cartft_fixture_load(fx, calc)
        call calc%set_ptcl(2, fx%obs(:, :, 2), fx%ctf, fx%half(2), [2, fx%kfromto(2)])
        call calc%pose_normal_terms_batch(batch, terms)
        call assert_true(index(calc%message(), 'differs') > 0 .and. .not. calc%ptcl_is_valid(2), &
            &'a slot whose band differs from the batch''s first is refused at the upload')
        call assert_true(.not. ieee_is_nan(terms%objective(1)), 'the batch''s other slots are still evaluated')
        call calc%set_ptcl(fx%nptcls + 1, fx%obs(:, :, 1), fx%ctf, 1, fx%kfromto)
        call assert_true(index(calc%message(), 'out of range') > 0, 'a slot out of range is refused')
        call calc%set_eval_tile(0, 1)
        call assert_true(index(calc%message(), 'refused') > 0, 'a tile of no entry is refused')
        call calc%set_eval_tile(8, 3)
        call assert_true(index(calc%message(), 'refused') > 0, 'partials that do not divide the quantum are refused')
        call calc%set_eval_form(CARTFT_FORMS%fused)
        if( mlx_default_device() == MLX_DEVICES%gpu )then
            call assert_true(len(calc%message()) == 0, 'the fused form is taken on the GPU')
        else
            call assert_true(index(calc%message(), 'GPU only') > 0, 'the fused form is refused off the GPU')
        endif
        call calc%kill()
        call assert_true(mlx_live_count() == live0, 'kill releases every handle of the calculator')
    end subroutine test_refusals

    ! the host backend's life: made, loaded and evaluated without an MLX array, its refusals with their messages,
    ! nothing left after kill; without FFTW its new is refused with the line that names the install
    subroutine test_host_lifecycle
        type(cartft_calc)         :: calc
        type(parameters)          :: params
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        type(cartft_pose_terms)   :: terms
        real(real64)              :: f, g(5), h(5, 5)
        integer                   :: live0
        write(*,'(a)') 'test_host_lifecycle'
        live0        = mlx_live_count()
        params%l_mlx = .false.
        call calc%new(1, 16, 2, params)
        if( .not. fftw_available() )then
            call assert_true(index(calc%message(), FFTW_MISSING) > 0, 'without FFTW the host calculator is refused '// &
                &'with the line that names the install')
            return
        endif
        call assert_true(len(calc%message()) == 0, 'the host calculator is made: '//calc%message())
        params%nthr = 0
        call calc%new(1, 16, 2, params)
        call assert_true(index(calc%message(), 'at least one thread') > 0, 'a host team of no thread is refused')
        params%nthr = 1
        fx = cartft_terms_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        call calc%new(1, fx%box, fx%nptcls, params)
        call cartft_batch_of(fx, [1], batch)
        call calc%pose_normal_terms_batch(batch, terms)
        call assert_true(index(calc%message(), 'reference is not set') > 0 .and. ieee_is_nan(terms%objective(1)), &
            &'a host evaluation before set_ref is refused with NaN terms')
        call cartft_fixture_load(fx, calc)
        call assert_true(len(calc%message()) == 0, 'the host calculator is loaded: '//calc%message())
        call calc%pose_normal_terms(1, .true., fx%nptcls + 1, fx%rot(:, :, 1, 1), fx%shift(:, 1, 1), f, g, h)
        call assert_true(index(calc%message(), 'out of range') > 0 .and. ieee_is_nan(f), &
            &'a host evaluation of a slot out of range is refused with NaN terms')
        call calc%pose_normal_terms(1, .true., 1, fx%rot(:, :, 1, 1), fx%shift(:, 1, 1), f, g, h)
        call assert_true(len(calc%message()) == 0 .and. .not. ieee_is_nan(f), 'the next host evaluation clears the message')
        ! a slot of another band is evaluated on its own band: the batch's common band is the device's need
        call calc%set_ptcl(2, fx%obs(:, :, 2), fx%ctf, fx%half(2), [2, fx%kfromto(2)])
        call cartft_batch_of(fx, [1, 2], batch)
        call calc%pose_normal_terms_batch(batch, terms)
        call assert_true(len(calc%message()) == 0 .and. calc%ptcl_is_valid(2) .and. .not. ieee_is_nan(terms%objective(2)), &
            &'the host evaluates each slot on its own band')
        call calc%set_eval_form(CARTFT_FORMS%graph)
        call assert_true(index(calc%message(), 'refused') > 0, 'the host calculator has no evaluation form to set')
        call assert_true(mlx_live_count() == live0, 'the host calculator makes no MLX array')
        call calc%kill()
        call assert_true(.not. calc%ref_exists(1, .true.), 'kill leaves no host calculator')
        call prob%kill()
    end subroutine test_host_lifecycle

    ! With a zero model the residual and observation powers agree: the objective is one. Unit powers following
    ! a power of 2**24 vanish in an uncompensated float32 block, although their combined contribution is resolvable.
    subroutine test_host_small_residual_terms
        type(cartft_calc) :: calc
        complex(real32)   :: obs(-8:8, -8:8)
        real(real32)      :: vol(16, 16, 16), ctf(-8:8, -8:8), sigma2(0:7, 2)
        real(real64)      :: rot(3, 3), f, g(5), h(5, 5)
        write(*,'(a)') 'test_host_small_residual_terms'
        vol    = 0._real32
        ctf    = 1._real32
        sigma2 = 1._real32
        obs    = (1._real32, 0._real32)
        obs(1, -7) = (4096._real32, 0._real32)
        obs(-1, 7) = obs(1, -7)
        rot = oracle_pose_euler(0._real64, 0._real64, 0._real64)
        call calc%new(1, 16, 1, params=parameters(l_mlx=.false.))
        call calc%set_ref(1, .true., vol)
        call calc%set_sigma2(0, sigma2)
        call calc%set_ptcl(1, obs, ctf, 1, [1, 7])
        call assert_true(len(calc%message()) == 0 .and. calc%ptcl_is_valid(1), &
            &'the host small-residual-terms fixture is valid')
        call calc%pose_normal_terms(1, .true., 1, rot, [0._real64, 0._real64], f, g, h)
        call assert_true(abs(f - 1._real64) <= CARTFT_OBJ_ERR, &
            &'the host retains small residual powers after a large term within the frozen objective bound')
        call assert_true(all(bits_equal(g, 0._real64)) .and. all(bits_equal(h, 0._real64)), &
            &'a zero model has zero gradient and normal matrix')
        call calc%kill()
    end subroutine test_host_small_residual_terms

    ! the host's terms of the small fixture's batch do not depend on the team: NTEAM threads against one, bit for bit
    subroutine test_host_teams( objfun )
        integer, intent(in) :: objfun
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        type(cartft_pose_terms)   :: t1, tn
        integer                   :: i, nthr0
        write(*,'(a)') 'test_host_teams'
        fx = cartft_terms_fixture(prob, objfun, ELEM_SEED_CALIBRATION)
        call new_calc(fx, FORM_HOST, calc)
        call cartft_batch_of(fx, [(i, i = 1, fx%nptcls * fx%npose)], batch)
        nthr0 = omp_get_max_threads()
        call omp_set_num_threads(1)
        call calc%pose_normal_terms_batch(batch, t1, shells=.true.)
        call omp_set_num_threads(NTEAM)
        call calc%pose_normal_terms_batch(batch, tn, shells=.true.)
        call omp_set_num_threads(nthr0)
        call assert_true(all(bits_equal(t1%objective, tn%objective)) .and. all(bits_equal(t1%gradient, tn%gradient)) &
            &.and. all(bits_equal(t1%hessian, tn%hessian)) .and. all(bits_equal(t1%shell_residual, tn%shell_residual)), &
            &'the host''s terms of a team of four are one thread''s, bit for bit')
        call calc%kill()
        call prob%kill()
    end subroutine test_host_teams

    ! a new calculator of the fixture on form's backend (the host for FORM_HOST), loaded, its form set
    subroutine new_calc( fx, form, calc )
        type(cartft_fixture), intent(in)    :: fx
        integer,              intent(in)    :: form
        type(cartft_calc),    intent(inout) :: calc
        if( form == FORM_HOST )then
            call calc%new(1, fx%box, fx%nptcls, params=parameters(l_mlx=.false.))
            call cartft_fixture_load(fx, calc)
        else
            call calc%new(1, fx%box, fx%nptcls)
            call cartft_fixture_load(fx, calc)
            call calc%set_eval_form(form)
        endif
        call assert_true(len(calc%message()) == 0, 'the calculator is made and loaded: '//calc%message())
    end subroutine new_calc

    ! the normal terms of every particle and pose of the small fixture of objfun on seed seed, in one batch and
    ! entry by entry, with predict at the planted poses and, for the Euclidean particles, the clamp
    subroutine test_terms( objfun, seed, form )
        integer, intent(in) :: objfun, seed, form
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_term_errors)  :: err
        real(real64)              :: fac, kernels(2)
        character(len=16)         :: label
        label = merge('cc    ', 'euclid', objfun == OBJFUN_CC)
        if( form == CARTFT_FORMS%fused ) label = trim(label)//' fused'
        if( form == FORM_HOST ) label = trim(label)//' host'
        write(*,'(a,i0)') 'test_terms '//trim(label)//' seed ', seed
        fx = cartft_terms_fixture(prob, objfun, seed)
        call new_calc(fx, form, calc)
        call cartft_measure_terms(fx, prob, calc, err)
        call cartft_measure_shift_terms(fx, prob, calc, err)
        call cartft_measure_predict(fx, calc, err)
        if( form == CARTFT_FORMS%fused )then
            kernels = calc%eval_kernels()
            call assert_true(kernels(1) >= 1._real64 .and. calc%eval_form() == CARTFT_FORMS%fused, &
                &trim(label)//': the fused kernel really evaluated without falling back')
        endif
        if( objfun == OBJFUN_EUCLID ) call check_clamp(fx, prob, calc)
        if( objfun == OBJFUN_CC ) call report_branches(fx, calc)
        ! the fused form's terms are judged at CARTFT_POSE_FLOOR_FACTOR times the graph form's frozen numbers
        fac = merge(CARTFT_POSE_FLOOR_FACTOR, POLAR_ROW_FACTOR, form == CARTFT_FORMS%fused)
        call cartft_judge('predict', err%pred, [CARTFT_PRED_ERR, POLAR_ROW_FACTOR], CARTFT_CEIL_SMALL, seed)
        call cartft_judge('predict global', err%predg, [CARTFT_PRED_GLOBAL_ERR, POLAR_ROW_FACTOR], CARTFT_CEIL_SMALL, seed)
        call cartft_judge(trim(label)//' objective', err%obj, [CARTFT_OBJ_ERR, fac], CARTFT_CEIL_SMALL, seed)
        call cartft_judge(trim(label)//' gradient', err%grad, [CARTFT_GRAD_ERR, fac], CARTFT_CEIL_SMALL, seed)
        call cartft_judge(trim(label)//' matrix', err%mat, [CARTFT_MAT_ERR, fac], CARTFT_CEIL_SMALL, seed)
        call cartft_judge(trim(label)//' scale', err%scale, [CARTFT_SCALE_ERR, fac], CARTFT_CEIL_SMALL, seed)
        ! the host route on the calibration seed: within the frozen numbers themselves
        if( form == FORM_HOST .and. seed == ELEM_SEED_CALIBRATION )then
            call assert_true(err%obj <= CARTFT_OBJ_ERR, 'the host''s objective within its frozen bound ('//trim(label)//')')
            call assert_true(err%grad <= CARTFT_GRAD_ERR, 'the host''s gradient within its frozen bound ('//trim(label)//')')
            call assert_true(err%mat <= CARTFT_MAT_ERR, 'the host''s matrix within its frozen bound ('//trim(label)//')')
        endif
        call calc%kill()
        call prob%kill()
    end subroutine test_terms

    ! the clamp: at the planted pose the Euclidean slope is the particle's multiple, so the 0.02 particle's scale
    ! is the lower bound and the 40 particle's the upper bound, by the oracle and by the toy
    subroutine check_clamp( fx, prob, calc )
        type(cartft_fixture),      intent(in)    :: fx
        type(oracle_pose_problem), intent(inout) :: prob
        type(cartft_calc),         intent(inout) :: calc
        type(cartft_pose_batch) :: batch
        type(cartft_pose_terms) :: terms
        real(real64)            :: tol, want
        integer                 :: i
        tol = CARTFT_CEIL_SMALL
        if( CARTFT_SCALE_ERR > 0._real64 ) tol = CARTFT_SCALE_ERR
        call cartft_batch_of(fx, [(i, i = 1, fx%nptcls)], batch)
        call calc%pose_normal_terms_batch(batch, terms)
        do i = 1, fx%nptcls
            if( fx%mult(i) < CLAMP_LOW )then
                want = CLAMP_LOW
            else if( fx%mult(i) > CLAMP_HIGH )then
                want = CLAMP_HIGH
            else
                cycle
            endif
            call cartft_oracle_particle(fx, prob, i)
            call assert_true(abs(prob%scale(fx%rot0(:, :, i), fx%shift0(:, i)) - want) <= tol * want, &
                &'the oracle''s scale is clamped at the planted pose of an extreme multiple')
            call assert_true(abs(terms%scale(i) - want) <= tol * want, &
                &'the toy''s scale is clamped at the planted pose of an extreme multiple')
        end do
    end subroutine check_clamp

    ! which branch of the clamp each correlation entry reached (reported, not gated)
    subroutine report_branches( fx, calc )
        type(cartft_fixture), intent(in)    :: fx
        type(cartft_calc),    intent(inout) :: calc
        type(cartft_pose_batch) :: batch
        type(cartft_pose_terms) :: terms
        integer                 :: n(3), i
        call cartft_batch_of(fx, [(i, i = 1, fx%nptcls * fx%npose)], batch)
        call calc%pose_normal_terms_batch(batch, terms)
        n = 0
        do i = 1, size(terms%scale)
            if( terms%scale(i) <= CLAMP_LOW )then
                n(1) = n(1) + 1
            else if( terms%scale(i) >= CLAMP_HIGH )then
                n(3) = n(3) + 1
            else
                n(2) = n(2) + 1
            endif
        end do
        write(*,'(a,3(1x,i0))') '    cc clamp branches reached (low, inside, high):', n
    end subroutine report_branches

    ! a pose whose padded coordinate of pixel (3, 0) lies within TIE_MARGIN of a half-integer: the terms against the
    ! oracle within the frozen numbers (the B-spline and its slope are continuous where the nearest point changes)
    subroutine test_near_tie( form )
        integer, intent(in) :: form
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_term_errors)  :: err
        real(real64)              :: fac
        real(real64)              :: r(3, 3), loc
        write(*,'(a)') 'test_near_tie'
        fx = cartft_terms_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        r   = oracle_pose_euler(acos(0.75_real64 + TIE_OFFSET), 0._real64, 0._real64)
        loc = 2._real64 * 3._real64 * real(real(2._real64 * r(1, 1), real32), real64) / 2._real64
        call assert_true(abs(loc - 4.5_real64) < TIE_MARGIN, 'the tie pose puts a coordinate within 1e-6 of 4.5')
        fx%rot(:, :, 2, 1) = r
        fx%shift(:, 2, 1)  = 0._real64
        call new_calc(fx, form, calc)
        call cartft_measure_terms(fx, prob, calc, err)
        ! the fused form's terms are judged at CARTFT_POSE_FLOOR_FACTOR times the graph form's frozen numbers
        fac = merge(CARTFT_POSE_FLOOR_FACTOR, POLAR_ROW_FACTOR, form == CARTFT_FORMS%fused)
        call cartft_judge('tie objective', err%obj, [CARTFT_OBJ_ERR, fac], CARTFT_CEIL_SMALL, ELEM_SEED_CALIBRATION)
        call cartft_judge('tie gradient', err%grad, [CARTFT_GRAD_ERR, fac], CARTFT_CEIL_SMALL, ELEM_SEED_CALIBRATION)
        call cartft_judge('tie matrix', err%mat, [CARTFT_MAT_ERR, fac], CARTFT_CEIL_SMALL, ELEM_SEED_CALIBRATION)
        call calc%kill()
        call prob%kill()
    end subroutine test_near_tie

    ! the residual's power by shell against shell sums formed in double precision from the oracle's model
    subroutine test_shell_residual( form )
        integer, intent(in) :: form
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        real(real64), allocatable :: sr(:), want(:)
        real(real64)              :: f, g(5), h(5, 5), worst, tol, f0
        integer                   :: i, p
        write(*,'(a)') 'test_shell_residual'
        fx = cartft_terms_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        call new_calc(fx, form, calc)
        allocate(sr(fx%kfromto(1):fx%kfromto(2)))
        worst = 0._real64
        do i = 1, fx%nptcls
            do p = 1, fx%npose
                call calc%pose_normal_terms(1, fx%half(i) == 1, i, fx%rot(:, :, p, i), fx%shift(:, p, i), f, g, h, &
                    &shell_residual=sr)
                call cartft_oracle_particle(fx, prob, i)
                call cartft_band_sums(fx, prob, [i, p], f0, want)
                worst = nan_max(worst, nan_maxval(abs(sr - want)) / (prob%power() * f0))
            end do
        end do
        tol = CARTFT_CEIL_SMALL
        if( CARTFT_OBJ_ERR > 0._real64 ) tol = POLAR_ROW_FACTOR * CARTFT_OBJ_ERR
        write(*,'(a,es10.3)') '    shell residual: largest error over the particle''s power times f0 ', worst
        call assert_true(worst <= tol, 'the residual''s power by shell matches the oracle''s model within the objective''s tolerance')
        call calc%kill()
        call prob%kill()
    end subroutine test_shell_residual

    ! two evaluations of the small fixture's batch give the same bits; the digest is printed for the comparison of
    ! two invocations
    subroutine test_repeatability( objfun, form )
        integer, intent(in) :: objfun, form
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        type(cartft_pose_terms)   :: t1, t2
        integer(int64)            :: dig
        integer                   :: i
        character(len=16)         :: hex
        write(*,'(a)') 'test_repeatability'
        fx = cartft_terms_fixture(prob, objfun, ELEM_SEED_CALIBRATION)
        call calc%new(1, fx%box, fx%nptcls)
        call cartft_fixture_load(fx, calc)
        call calc%set_eval_form(form)
        call cartft_batch_of(fx, [(i, i = 1, fx%nptcls * fx%npose)], batch)
        call calc%pose_normal_terms_batch(batch, t1)
        call calc%pose_normal_terms_batch(batch, t2)
        call assert_true(all(bits_equal(t1%objective, t2%objective)) .and. all(bits_equal(t1%gradient, t2%gradient)) &
            &.and. all(bits_equal(t1%hessian, t2%hessian)), 'two evaluations give the same bits ('//trim(form_name(form))//' form)')
        dig = 0_int64
        call digest_bits(dig, transfer(t1%objective, 1_int32, 2 * size(t1%objective)))
        call digest_bits(dig, transfer(t1%gradient, 1_int32, 2 * size(t1%gradient)))
        call digest_bits(dig, transfer(t1%hessian, 1_int32, 2 * size(t1%hessian)))
        write(hex, '(z16.16)') dig
        write(*,'(a)') '    digest cartft_calc '//trim(form_name(form))//' '//merge('cc    ', 'euclid', objfun == OBJFUN_CC)//' '//hex
        call calc%kill()
        call prob%kill()
    end subroutine test_repeatability

    ! a kernel refused at lazy compilation falls back to the graph, bit for bit, without counting a successful
    ! fused evaluation; the fallback persists, and an explicit return to valid fused source recovers
    subroutine test_fused_refusal
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_pose_batch)   :: batch
        type(cartft_pose_terms)   :: tg, tr
        real(real64)              :: kernels(2)
        integer                   :: i
        write(*,'(a)') 'test_fused_refusal'
        fx = cartft_terms_fixture(prob, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION)
        call calc%new(1, fx%box, fx%nptcls)
        call cartft_fixture_load(fx, calc)
        call cartft_batch_of(fx, [(i, i = 1, fx%nptcls * fx%npose)], batch)
        call calc%set_eval_form(CARTFT_FORMS%graph)
        call calc%pose_normal_terms_batch(batch, tg)
        call calc%set_eval_form(CARTFT_FORMS%fused, refuse=.true.)
        call calc%pose_normal_terms_batch(batch, tr)
        call assert_true(len(calc%message()) == 0, 'the fused form whose kernel MLX refuses evaluates: '//calc%message())
        call assert_true(all(bits_equal(tr%objective, tg%objective)) .and. all(bits_equal(tr%gradient, tg%gradient)) &
            &.and. all(bits_equal(tr%hessian, tg%hessian)), 'a refused fused kernel falls back to the graph form: '//&
            &'the terms bit for bit')
        kernels = calc%eval_kernels()
        call assert_true(nint(kernels(1)) == 0 .and. calc%eval_form() == CARTFT_FORMS%graph, &
            &'a lazily refused kernel reports the graph route and is not counted as a successful fused kernel')
        call calc%pose_normal_terms_batch(batch, tr)
        call assert_true(len(calc%message()) == 0 .and. all(bits_equal(tr%gradient, tg%gradient)), &
            &'the next evaluation stays on the graph after a lazy refusal')
        call calc%set_eval_form(CARTFT_FORMS%fused, refuse=.false.)
        call calc%pose_normal_terms_batch(batch, tr)
        kernels = calc%eval_kernels()
        call assert_true(len(calc%message()) == 0 .and. nint(kernels(1)) == 1 .and. calc%eval_form() == CARTFT_FORMS%fused, &
            &'valid fused source evaluates after the failed kernel cache is released')
        call calc%kill()
        call prob%kill()
    end subroutine test_fused_refusal

    function form_name( form ) result(name)
        integer, intent(in) :: form
        character(len=:), allocatable :: name
        name = 'graph'
        if( form == CARTFT_FORMS%fused ) name = 'fused'
    end function form_name

    ! ---- the middle fixture --------------------------------------------------------------------------------------

    ! the middle fixture's terms and predictions, every measure folded into one largest error; with table, the
    ! accumulation table on the same fixture
    subroutine test_middle( objfun, seed, table, form )
        integer, intent(in) :: objfun, seed, form
        logical, intent(in) :: table
        type(cartft_calc)         :: calc
        type(cartft_fixture)      :: fx
        type(oracle_pose_problem) :: prob
        type(cartft_term_errors)  :: err
        character(len=16)         :: label
        real(real64)              :: kernels(2)
        integer                   :: j
        label = merge('cc    ', 'euclid', objfun == OBJFUN_CC)
        if( form == CARTFT_FORMS%fused ) label = trim(label)//' fused'
        if( form == FORM_HOST ) label = trim(label)//' host'
        write(*,'(a,i0)') 'test_middle '//trim(label)//' seed ', seed
        fx = cartft_middle_fixture(prob, objfun, seed)
        call new_calc(fx, form, calc)
        call cartft_measure_terms(fx, prob, calc, err)
        call cartft_measure_shift_terms(fx, prob, calc, err)
        call cartft_measure_predict(fx, calc, err)
        if( form == CARTFT_FORMS%fused )then
            kernels = calc%eval_kernels()
            call assert_true(kernels(1) >= 1._real64 .and. calc%eval_form() == CARTFT_FORMS%fused, &
                &'n64 '//trim(label)//': the fused kernel really evaluated without falling back')
        endif
        call cartft_judge('n64 '//trim(label), nan_maxval([err%pred, err%obj, err%grad, err%mat, err%scale]), [CARTFT_N64_ERR, POLAR_ROW_FACTOR], &
            &CARTFT_CEIL_SIZES, seed)
        call cartft_judge('n64 '//trim(label)//' predict global', err%predg, [CARTFT_N64_GLOBAL_ERR, POLAR_ROW_FACTOR], CARTFT_CEIL_SIZES, seed)
        if( table .and. form == CARTFT_FORMS%fused )then
            ! the fused form's partials: one thread's sum of the SIMD groups (1), or one per SIMD group (0)
            do j = 1, 0, -1
                call calc%set_eval_kernel(CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, j, CARTFT_FUSED_COMPENSATED)
                err = cartft_term_errors()
                call cartft_measure_terms(fx, prob, calc, err)
                write(*,'(a,i0,3(a,es10.3))') '    accumulation '//trim(label)//' P=', merge(1, CARTFT_FUSED_TG / 32, j == 1), &
                    &' objective ', err%obj, ' gradient ', err%grad, ' matrix ', err%mat
            end do
            call calc%set_eval_kernel(CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, CARTFT_PARTIALS_FUSED, CARTFT_FUSED_COMPENSATED)
        else if( table )then
            do j = 1, size(CARTFT_PARTIALS_GRID)
                call calc%set_eval_tile(CARTFT_TILE_DEFAULT, CARTFT_PARTIALS_GRID(j))
                err = cartft_term_errors()
                call cartft_measure_terms(fx, prob, calc, err)
                write(*,'(a,i0,3(a,es10.3))') '    accumulation '//trim(label)//' P=', CARTFT_PARTIALS_GRID(j), &
                    &' objective ', err%obj, ' gradient ', err%grad, ' matrix ', err%mat
            end do
            call calc%set_eval_tile(CARTFT_TILE_DEFAULT, CARTFT_PARTIALS)
        endif
        call calc%kill()
        call prob%kill()
    end subroutine test_middle

end module mlxf_toy_cartft_calc_tester
