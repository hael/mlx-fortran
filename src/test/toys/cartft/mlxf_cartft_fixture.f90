!@descr: seeded fixtures of the Cartesian calculator (test only), built through the pose oracle's public interface, and the judging its testers share
! A fixture is a seeded volume of five Gaussian blobs, a seeded CTF that is the same at a pixel and its Friedel
! mate, seeded noise variances by shell and half, and particles that are a multiple of the oracle's model at seeded
! planted poses (values in double precision, rounded once), with evaluation poses around each planted one. The
! oracle problem the fixture was built with is returned for judging: it is given the fixture's single-precision
! values widened, so the toy and the oracle see the same inputs.
module mlxf_cartft_fixture
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf_test_defs,                only: OBJFUN_CC, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, LM_ACCEPTED, &
                                         LM_NO_IMPROVEMENT, LM_REQUEST_NONE, CARTFT_DEFAULT_MAXITS, &
                                         CARTFT_DEFAULT_ROTATION_SCALE, CARTFT_DEFAULT_SHIFT_STEP_NATIVE, CARTFT_TRS, &
                                         CARTFT_ROTATION_BOUND, CARTFT_START_TOL, CARTFT_START_MAX_DRAWS, &
                                         CARTFT_PRED_CUT, CARTFT_LM_RELATIVE_TOL, cartft_fixture, lm_options, &
                                         cartft_pose_batch, cartft_pose_terms, cartft_term_errors
use mlxf_toy_cartft_calc,          only: cartft_calc
use mlxf_toy_lm_solver,            only: lm_state, lm_begin, lm_advance, lm_answer
use mlxf_toy_cartft_pose_opt,      only: cartft_pose_problem
use mlxf_oracle_pose,              only: oracle_pose_problem, oracle_pose_euler, oracle_pose_rotate, &
                                         oracle_pose_reference, oracle_pose_gather
use mlxf_test_reduce,              only: nan_max, nan_maxval
use mlxf_test_utils,               only: assert_true, bits_equal
use mlxf_test_random,              only: set_fixed_seed, seeded_random
implicit none

public :: cartft_terms_fixture, cartft_middle_fixture, cartft_bench_fixture, cartft_recovery_fixture, &
          cartft_noisy_fixture, cartft_oracle_particle, cartft_fixture_load, cartft_band_sums, cartft_judge, &
          cartft_rotation_error, cartft_measure_terms, cartft_measure_shift_terms, cartft_measure_predict, &
          cartft_batch_of
private

real(real64), parameter :: PI                    = acos(-1._real64)
! the draws of seed s start from this base plus 1,000 s
integer,      parameter :: SEED_BASE             = 5101
! the small fixtures: box 16, shells 1 to 7 for the Euclidean objective and 0 to 7 for the correlation; the four
! multiples of the Euclidean particles (the clamp's three branches at the planted pose) and the correlation's one
integer,      parameter :: SMALL_BOX             = 16
integer,      parameter :: SMALL_KTO             = 7
real(real64), parameter :: SMALL_MULTS_EUCLID(4) = [1._real64, 2.5_real64, 0.02_real64, 40._real64]
real(real64), parameter :: SMALL_MULT_CC         = 2.5_real64
integer,      parameter :: SMALL_NPOSE           = 3
! the recovery fixtures: eight noise-free particles, and four with noise of this share of the model's power; their
! draws are offset from the terms fixture's of the same seed
integer,      parameter :: RECOVERY_NPTCLS       = 8
integer,      parameter :: NOISY_NPTCLS          = 4
real(real64), parameter :: NOISE_SHARE           = 0.1_real64
integer,      parameter :: RECOVERY_SEED_OFFSET  = 100
integer,      parameter :: NOISY_SEED_OFFSET     = 200
! the bench's accuracy fixture: box 160, shells 2 to 62 (SIMPLE's polar matching case cropped), eight particles of
! alternating multiples, two poses each; its draws offset from the terms fixture's of the same seed
integer,      parameter :: BENCH_BOX             = 160
integer,      parameter :: BENCH_KFROMTO(2)      = [2, 62]
integer,      parameter :: BENCH_SEED_OFFSET     = 300
! the fixture's last step (spec(6) of build): none, the recovery fixture's starts, the noisy fixture's noise
integer,      parameter :: FINISH_NONE = 0, FINISH_STARTS = 1, FINISH_NOISE = 2
! the middle fixture: box 64, shells 2 to 25, eight particles of alternating multiples, two poses each
integer,      parameter :: MIDDLE_BOX        = 64
integer,      parameter :: MIDDLE_KFROMTO(2) = [2, 25]
integer,      parameter :: MIDDLE_NPTCLS     = 8
integer,      parameter :: MIDDLE_NPOSE      = 2
real(real64), parameter :: MIDDLE_MULTS(2)   = [1._real64, 2.5_real64]
! an evaluation pose is displaced from the planted one by a rotation vector of this length range (radians) and a
! shift of this length range (pixels); planted shifts lie in [-PLANT_SHIFT, PLANT_SHIFT] per axis
real(real64), parameter :: DISPLACE_ROT(2)   = [0.05_real64, 0.15_real64]
real(real64), parameter :: DISPLACE_SHIFT(2) = [0.5_real64, 2._real64]
real(real64), parameter :: PLANT_SHIFT       = 2._real64
integer,      parameter :: NBLOBS            = 5
! the blobs' widths (voxels): a narrow blob keeps every frequency of the band well above the transform's rounding
real(real64), parameter :: BLOB_WIDTH(2)     = [0.6_real64, 1.2_real64]

contains

    ! the small fixture of the normal terms for objfun, seed seed: four particles, three poses each
    function cartft_terms_fixture( prob, objfun, seed ) result(fx)
        type(oracle_pose_problem), intent(inout) :: prob
        integer,                   intent(in)    :: objfun, seed
        type(cartft_fixture) :: fx
        real(real64)         :: mults(size(SMALL_MULTS_EUCLID))
        mults = SMALL_MULTS_EUCLID
        if( objfun == OBJFUN_CC ) mults = SMALL_MULT_CC
        call build(fx, prob, [merge(0, 1, objfun == OBJFUN_CC), SMALL_KTO, objfun, SMALL_BOX, seed, FINISH_NONE], mults, &
            &SMALL_NPOSE)
    end function cartft_terms_fixture

    ! the middle fixture for objfun, seed seed: box 64, eight particles, two poses each
    function cartft_middle_fixture( prob, objfun, seed ) result(fx)
        type(oracle_pose_problem), intent(inout) :: prob
        integer,                   intent(in)    :: objfun, seed
        type(cartft_fixture) :: fx
        real(real64)         :: mults(MIDDLE_NPTCLS)
        integer              :: i
        do i = 1, MIDDLE_NPTCLS
            mults(i) = MIDDLE_MULTS(1 + modulo(i - 1, size(MIDDLE_MULTS)))
        end do
        call build(fx, prob, [MIDDLE_KFROMTO(1), MIDDLE_KFROMTO(2), objfun, MIDDLE_BOX, seed, FINISH_NONE], mults, &
            &MIDDLE_NPOSE)
    end function cartft_middle_fixture

    ! the bench's accuracy fixture for objfun, seed seed: box 160, shells 2 to 62, eight particles, two poses each (the
    ! oracle's reference of the padded box costs about half a minute)
    function cartft_bench_fixture( prob, objfun, seed ) result(fx)
        type(oracle_pose_problem), intent(inout) :: prob
        integer,                   intent(in)    :: objfun, seed
        type(cartft_fixture) :: fx
        real(real64)         :: mults(MIDDLE_NPTCLS)
        integer              :: i
        do i = 1, MIDDLE_NPTCLS
            mults(i) = MIDDLE_MULTS(1 + modulo(i - 1, size(MIDDLE_MULTS)))
        end do
        call build(fx, prob, [BENCH_KFROMTO(1), BENCH_KFROMTO(2), objfun, BENCH_BOX, seed + BENCH_SEED_OFFSET, &
            &FINISH_NONE], mults, MIDDLE_NPOSE)
    end function cartft_bench_fixture

    ! the small recovery fixture for objfun, seed seed: eight noise-free particles (the model, times 2.5 for the
    ! correlation), each with its start displaced from the planted pose (pose 2), drawn until the reference solve
    ! from it recovers the planted pose
    function cartft_recovery_fixture( prob, objfun, seed ) result(fx)
        type(oracle_pose_problem), intent(inout) :: prob
        integer,                   intent(in)    :: objfun, seed
        type(cartft_fixture) :: fx
        real(real64)         :: mults(RECOVERY_NPTCLS)
        mults = 1._real64
        if( objfun == OBJFUN_CC ) mults = SMALL_MULT_CC
        call build(fx, prob, [merge(0, 1, objfun == OBJFUN_CC), SMALL_KTO, objfun, SMALL_BOX, seed + RECOVERY_SEED_OFFSET, &
            &FINISH_STARTS], mults, 2)
    end function cartft_recovery_fixture

    ! the small noisy fixture for objfun, seed seed: four particles as the recovery fixture's plus seeded noise of
    ! NOISE_SHARE times the model's power over the band
    function cartft_noisy_fixture( prob, objfun, seed ) result(fx)
        type(oracle_pose_problem), intent(inout) :: prob
        integer,                   intent(in)    :: objfun, seed
        type(cartft_fixture) :: fx
        real(real64)         :: mults(NOISY_NPTCLS)
        mults = 1._real64
        if( objfun == OBJFUN_CC ) mults = SMALL_MULT_CC
        call build(fx, prob, [merge(0, 1, objfun == OBJFUN_CC), SMALL_KTO, objfun, SMALL_BOX, seed + NOISY_SEED_OFFSET, &
            &FINISH_NOISE], mults, 2)
    end function cartft_noisy_fixture

    ! seeded complex Gaussian noise of NOISE_SHARE times each particle's power over the band, drawn on the half plane
    ! (h > 0, or h = 0 and k >= 0), its Friedel mate the conjugate, the centre real
    subroutine add_noise( fx )
        type(cartft_fixture), intent(inout) :: fx
        real(real64)    :: u(2), sigma, pw
        complex(real64) :: nz
        integer         :: i, h, k, b2, n
        b2 = fx%box / 2
        do i = 1, fx%nptcls
            pw = 0._real64
            n  = 0
            do k = -b2, b2
                do h = -b2, b2
                    if( .not. in_band(fx, h, k) ) cycle
                    pw = pw + abs(cmplx(fx%obs(h + b2 + 1, k + b2 + 1, i), kind=real64))**2
                    n  = n + 1
                end do
            end do
            sigma = sqrt(NOISE_SHARE * pw / real(n, real64) / 2._real64)
            do k = -b2, b2
                do h = 0, b2
                    if( h == 0 .and. k < 0 ) cycle
                    call seeded_random(u)
                    u(1) = max(u(1), tiny(1._real64))
                    nz = sigma * sqrt(-2._real64 * log(u(1))) * cmplx(cos(2._real64 * PI * u(2)), sin(2._real64 * PI * u(2)), &
                         &real64)
                    if( h == 0 .and. k == 0 ) nz = cmplx(real(nz), 0._real64, real64)
                    fx%obs(h + b2 + 1, k + b2 + 1, i) = cmplx(cmplx(fx%obs(h + b2 + 1, k + b2 + 1, i), kind=real64) + nz, &
                                                        &kind=real32)
                    fx%obs(-h + b2 + 1, -k + b2 + 1, i) = conjg(fx%obs(h + b2 + 1, k + b2 + 1, i))
                end do
            end do
        end do
    end subroutine add_noise

    pure logical function in_band( fx, h, k )
        type(cartft_fixture), intent(in) :: fx
        integer,              intent(in) :: h, k
        integer :: sh
        in_band = .false.
        if( h * h + k * k > (fx%box / 2)**2 ) return
        sh      = nint(sqrt(real(h * h + k * k, real64)))
        in_band = sh >= fx%kfromto(1) .and. sh <= fx%kfromto(2)
    end function in_band

    ! the fixture of kfromto(1:2), the objective, the box, the seed and the last step (FINISH_*) in spec(6), one
    ! particle per multiple, npose poses per particle; prob is the oracle problem of its volume and band
    subroutine build( fx, prob, spec, mults, npose )
        type(cartft_fixture),      intent(inout) :: fx
        type(oracle_pose_problem), intent(inout) :: prob
        integer,                   intent(in)    :: spec(6)
        real(real64),              intent(in)    :: mults(:)
        integer,                   intent(in)    :: npose
        real(real64),    allocatable :: vol(:,:,:), ctf(:,:)
        complex(real64), allocatable :: m64(:,:)
        real(real64) :: u(4), blob(5, NBLOBS), x(3)
        integer      :: n, b2, i1, i2, i3, b, h, k, i, p, sh
        n             = spec(4)
        b2            = n / 2
        fx%box        = n
        fx%kfromto    = spec(1:2)
        fx%objfun     = spec(3)
        fx%seed       = spec(5)
        fx%nptcls     = size(mults)
        fx%npose      = npose
        call set_fixed_seed(SEED_BASE + 1000 * fx%seed)
        ! five blobs: signed amplitude, centre within a quarter box of the origin, width 0.6 to 1.2 voxels, so that the
        ! spectrum stays within a few orders of its largest value up to the band's edge
        do b = 1, NBLOBS
            call seeded_random(u)
            blob(1, b)   = merge(1._real64, -0.6_real64, b <= 3) * (0.5_real64 + u(1))
            call seeded_random(blob(2:4, b))
            blob(2:4, b) = (blob(2:4, b) - 0.5_real64) * 0.5_real64 * real(n, real64)
            blob(5, b)   = BLOB_WIDTH(1) + (BLOB_WIDTH(2) - BLOB_WIDTH(1)) * u(2)
        end do
        allocate(vol(n, n, n))
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    x = real([i1, i2, i3] - 1 - b2, real64)
                    vol(i1, i2, i3) = 0._real64
                    do b = 1, NBLOBS
                        vol(i1, i2, i3) = vol(i1, i2, i3) + blob(1, b) * exp(-sum((x - blob(2:4, b))**2) / &
                            &(2._real64 * blob(5, b)**2))
                    end do
                end do
            end do
        end do
        fx%vol = real(vol, real32)
        ! a CTF even in (h, k): -sin(a + b r**2 + c (h**2 - k**2)), r in units of the half box
        call seeded_random(u)
        allocate(ctf(n + 1, n + 1))
        do k = -b2, b2
            do h = -b2, b2
                ctf(h + b2 + 1, k + b2 + 1) = -sin(0.3_real64 + u(1) + (4._real64 + 4._real64 * u(2)) * &
                    &real(h * h + k * k, real64) / real(b2 * b2, real64) + 0.5_real64 * u(3) * real(h * h - k * k, &
                    &real64) / real(b2 * b2, real64))
            end do
        end do
        fx%ctf = real(ctf, real32)
        ! the noise variances: (1 + shell / 4) times a factor in [0.8, 1.2] per shell and half
        allocate(fx%sigma2(0:b2, 2))
        do i = 1, 2
            do sh = 0, b2
                call seeded_random(u(1))
                fx%sigma2(sh, i) = real((1._real64 + 0.25_real64 * real(sh, real64)) * (0.8_real64 + 0.4_real64 * u(1)), &
                    &real32)
            end do
        end do
        call prob%new(real(fx%vol, real64), fx%kfromto(1), fx%kfromto(2), merge('cc    ', 'euclid', fx%objfun == OBJFUN_CC))
        allocate(fx%half(fx%nptcls), fx%mult(fx%nptcls), fx%rot0(3, 3, fx%nptcls), fx%shift0(2, fx%nptcls))
        allocate(fx%obs(n + 1, n + 1, fx%nptcls), fx%rot(3, 3, npose, fx%nptcls), fx%shift(2, npose, fx%nptcls))
        allocate(m64(n + 1, n + 1))
        do i = 1, fx%nptcls
            fx%half(i) = 1 + modulo(i - 1, 2)
            fx%mult(i) = mults(i)
            call seeded_random(u)
            fx%rot0(:, :, i) = oracle_pose_euler(2._real64 * PI * u(1), acos(2._real64 * u(2) - 1._real64), &
                                                 2._real64 * PI * u(3))
            call seeded_random(fx%shift0(:, i))
            fx%shift0(:, i) = PLANT_SHIFT * (2._real64 * fx%shift0(:, i) - 1._real64)
            m64 = prob%model(real(fx%ctf, real64), fx%rot0(:, :, i), fx%shift0(:, i))
            fx%obs(:, :, i) = cmplx(mults(i) * m64, kind=real32)
            fx%rot(:, :, 1, i) = fx%rot0(:, :, i)
            fx%shift(:, 1, i)  = fx%shift0(:, i)
            do p = 2, npose
                call draw_pose(fx, i, p)
            end do
        end do
        if( spec(6) == FINISH_STARTS ) call select_starts(fx, prob)
        if( spec(6) == FINISH_NOISE ) call add_noise(fx)
    end subroutine build

    ! evaluation pose p of particle i drawn about its planted pose: a rotation vector of seeded direction and a
    ! length in DISPLACE_ROT, and a shift of seeded direction and a length in DISPLACE_SHIFT
    subroutine draw_pose( fx, i, p )
        type(cartft_fixture), intent(inout) :: fx
        integer,              intent(in)    :: i, p
        real(real64) :: u(4), axis(3), ang, len
        call seeded_random(u)
        axis = 2._real64 * u(1:3) - 1._real64
        axis = axis / norm2(axis)
        ang  = DISPLACE_ROT(1) + (DISPLACE_ROT(2) - DISPLACE_ROT(1)) * u(4)
        fx%rot(:, :, p, i) = oracle_pose_rotate(fx%rot0(:, :, i), ang * axis)
        call seeded_random(u)
        len  = DISPLACE_SHIFT(1) + (DISPLACE_SHIFT(2) - DISPLACE_SHIFT(1)) * u(1)
        fx%shift(:, p, i) = fx%shift0(:, i) + len * [cos(2._real64 * PI * u(2)), sin(2._real64 * PI * u(2))]
    end subroutine draw_pose

    ! each particle's start (pose 2) drawn again, in the seeded sequence, until the reference solve from it (SIMPLE's
    ! rules and the transaction's guard fed the oracle's double-precision terms) ends within CARTFT_START_TOL of the
    ! planted pose; the trapped draws are counted with the distance their solve ended at
    subroutine select_starts( fx, prob )
        type(cartft_fixture),      intent(inout) :: fx
        type(oracle_pose_problem), intent(inout) :: prob
        real(real64) :: r(3, 3), s(2)
        integer      :: i, d
        logical      :: found
        fx%ntrapped = 0
        allocate(fx%trapped_err(0))
        do i = 1, fx%nptcls
            call cartft_oracle_particle(fx, prob, i)
            found = .false.
            do d = 1, CARTFT_START_MAX_DRAWS
                call reference_solve(prob, fx%rot(:, :, 2, i), fx%shift(:, 2, i), r, s)
                found = cartft_rotation_error(r, fx%rot0(:, :, i)) <= CARTFT_START_TOL .and. &
                        &norm2(s - fx%shift0(:, i)) <= CARTFT_START_TOL
                if( found ) exit
                fx%ntrapped    = fx%ntrapped + 1
                fx%trapped_err = [fx%trapped_err, cartft_rotation_error(r, fx%rot0(:, :, i))]
                call draw_pose(fx, i, 2)
            end do
            call assert_true(found, 'a recovery start the reference solve recovers is drawn within the limit')
        end do
    end subroutine select_starts

    ! the reference solve of a transaction from (r0, s0): SIMPLE's rules and default policy, the guard of
    ! CARTFT_ROTATION_BOUND and CARTFT_TRS about the start, the oracle's terms; (r, s) the committed pose
    subroutine reference_solve( prob, r0, s0, r, s )
        type(oracle_pose_problem), intent(inout) :: prob
        real(real64),              intent(in)    :: r0(3, 3), s0(2)
        real(real64),              intent(out)   :: r(3, 3), s(2)
        type(cartft_pose_problem) :: lp
        type(lm_state)            :: st
        type(lm_options)          :: options
        real(real64)              :: f0, f, g(5), h(5, 5)
        integer                   :: req
        lp%rotmat             = r0
        lp%shift              = s0
        lp%trial_rotmat       = r0
        lp%trial_shift        = s0
        lp%anchor_rotmat      = r0
        lp%anchor_shift       = s0
        lp%rotation_scale     = CARTFT_DEFAULT_ROTATION_SCALE
        lp%shift_step_bound   = CARTFT_DEFAULT_SHIFT_STEP_NATIVE
        lp%max_total_rotation = real(CARTFT_ROTATION_BOUND, real64) * PI / 180._real64
        lp%max_total_shift    = real(CARTFT_TRS, real64)
        options%maxits = CARTFT_DEFAULT_MAXITS
        options%scale  = [CARTFT_DEFAULT_ROTATION_SCALE, CARTFT_DEFAULT_ROTATION_SCALE, CARTFT_DEFAULT_ROTATION_SCALE, &
                         &1._real64, 1._real64]
        options%active = [.true., .true., .true., .true., .true.]
        options%predicted_tol = CARTFT_LM_RELATIVE_TOL
        options%accepted_tol  = CARTFT_LM_RELATIVE_TOL
        f0 = prob%objective(r0, s0)
        call prob%derivatives(r0, s0, g, h)
        r = r0
        s = s0
        if( .not. lm_begin(st, options, f0, g, h) ) return
        do
            call lm_advance(st, lp, req)
            if( req == LM_REQUEST_NONE ) exit
            f = prob%objective(lp%trial_rotmat, lp%trial_shift)
            call prob%derivatives(lp%trial_rotmat, lp%trial_shift, g, h)
            call lm_answer(st, lp, f, g, h)
        end do
        if( (st%outcome%status == LM_ACCEPTED .or. st%outcome%status == LM_NO_IMPROVEMENT) .and. st%outcome%f < f0 )then
            r = lp%rotmat
            s = lp%shift
        endif
    end subroutine reference_solve

    ! the angle between two rotations, 2 asin(|R - S|_F / (2 sqrt 2))
    pure real(real64) function cartft_rotation_error( r, s )
        real(real64), intent(in) :: r(3, 3), s(3, 3)
        cartft_rotation_error = 2._real64 * asin(min(1._real64, sqrt(sum((r - s)**2)) / (2._real64 * sqrt(2._real64))))
    end function cartft_rotation_error

    ! the oracle problem given particle i of the fixture: its observation, the CTF and its half's variances, widened
    subroutine cartft_oracle_particle( fx, prob, i )
        type(cartft_fixture),      intent(in)    :: fx
        type(oracle_pose_problem), intent(inout) :: prob
        integer,                   intent(in)    :: i
        call prob%set_particle(cmplx(fx%obs(:, :, i), kind=real64), real(fx%ctf, real64), &
                               real(fx%sigma2(:, fx%half(i)), real64))
    end subroutine cartft_oracle_particle

    ! the fixture's volume as both halves of state 1, its variances, and its particles in slots 1 .. nptcls of a
    ! calculator made by new(1, box, nptcls)
    subroutine cartft_fixture_load( fx, calc )
        type(cartft_fixture), intent(in)    :: fx
        class(cartft_calc),   intent(inout) :: calc
        integer :: i
        call calc%set_ref(1, .true., fx%vol)
        call calc%set_ref(1, .false., fx%vol)
        if( fx%objfun == OBJFUN_EUCLID ) call calc%set_sigma2(0, fx%sigma2)
        do i = 1, fx%nptcls
            if( fx%objfun == OBJFUN_EUCLID )then
                call calc%set_ptcl(i, fx%obs(:, :, i), fx%ctf, fx%half(i), fx%kfromto)
            else
                call calc%set_ptcl(i, fx%obs(:, :, i), fx%ctf, fx%kfromto)
            endif
        end do
    end subroutine cartft_fixture_load

    ! from the oracle's model of particle ip(1) at pose ip(2), in double precision on the half plane doubled and the centre
    ! once: f0 (the weighted powers' sum over the particle's) and the residual's power by shell of the band
    subroutine cartft_band_sums( fx, prob, ip, f0, shells )
        type(cartft_fixture),      intent(in)  :: fx
        type(oracle_pose_problem), intent(in)  :: prob
        integer,                   intent(in)  :: ip(2)
        real(real64),              intent(out) :: f0
        real(real64), allocatable, intent(out) :: shells(:)
        complex(real64), allocatable :: m(:,:)
        complex(real64) :: mw, xw
        real(real64)    :: w, mm, mult
        integer         :: h, k, b2, sh, i, p
        i  = ip(1)
        p  = ip(2)
        b2 = fx%box / 2
        allocate(m(fx%box + 1, fx%box + 1))
        m  = prob%model(real(fx%ctf, real64), fx%rot(:, :, p, i), fx%shift(:, p, i))
        allocate(shells(fx%kfromto(1):fx%kfromto(2)), source=0._real64)
        mm = 0._real64
        do k = -b2, b2
            do h = 0, b2
                if( h == 0 .and. k < 0 ) cycle
                if( h * h + k * k > b2 * b2 ) cycle
                sh = nint(sqrt(real(h * h + k * k, real64)))
                if( sh < fx%kfromto(1) .or. sh > fx%kfromto(2) ) cycle
                mult = 2._real64
                if( h == 0 .and. k == 0 ) mult = 1._real64
                w = 1._real64
                if( fx%objfun == OBJFUN_EUCLID ) w = 1._real64 / sqrt(real(fx%sigma2(sh, fx%half(i)), real64))
                mw = m(h + b2 + 1, k + b2 + 1) * w
                xw = cmplx(fx%obs(h + b2 + 1, k + b2 + 1, i), kind=real64) * w
                mm = mm + mult * abs(mw)**2
                shells(sh) = shells(sh) + mult * abs(mw - xw)**2
            end do
        end do
        f0 = (mm + prob%power()) / prob%power()
    end subroutine cartft_band_sums

    ! seed 1 below the ceiling, printed for the calibration; every seed within the factor times the frozen number,
    ! both in limit = [frozen, factor], once it is frozen (POLAR_ROW_FACTOR for most numbers)
    subroutine cartft_judge( label, err, limit, ceiling, seed )
        character(len=*), intent(in) :: label
        real(real64),     intent(in) :: err, limit(2), ceiling
        integer,          intent(in) :: seed
        character(len=200) :: line
        write(line,'(a,i0,a,es16.9)') '    calibrate cartft '//label//' seed ', seed, ': error ', err
        write(*,'(a)') trim(line)
        if( seed == ELEM_SEED_CALIBRATION ) call assert_true(err <= ceiling, 'cartft '//label//' on seed 1 below its ceiling')
        write(line,'(a,f0.1,a)') 'cartft '//label//' within ', limit(2), ' times its frozen tolerance'
        if( limit(1) > 0._real64 ) call assert_true(err <= limit(2) * limit(1), trim(line))
    end subroutine cartft_judge

    ! ---- the measures against the oracle ---------------------------------------------------------------------

    ! every particle and pose in one batch against the oracle: objective, gradient, matrix, scale; the first entry
    ! by pose_normal_terms too, which must give the batch's bits
    subroutine cartft_measure_terms( fx, prob, calc, err )
        type(cartft_fixture),      intent(in)    :: fx
        type(oracle_pose_problem), intent(inout) :: prob
        type(cartft_calc),         intent(inout) :: calc
        type(cartft_term_errors),  intent(inout) :: err
        type(cartft_pose_batch) :: batch
        type(cartft_pose_terms) :: terms
        real(real64)            :: r(3, 3), s(2), fo, go(5), ho(5, 5), sc, gm(5, 5), f0, f, g(5), h(5, 5)
        integer                 :: e, i, p, a, b
        call cartft_batch_of(fx, [(e, e = 1, fx%nptcls * fx%npose)], batch)
        call calc%pose_normal_terms_batch(batch, terms)
        call assert_true(len(calc%message()) == 0, 'the batch is evaluated: '//calc%message())
        do e = 1, size(batch%iptcl)
            i = batch%iptcl(e)
            p = 1 + (e - 1) / fx%nptcls
            r = batch%rotmat(:, :, e)
            s = batch%shift(:, e)
            call cartft_oracle_particle(fx, prob, i)
            fo = prob%objective(r, s)
            call prob%derivatives(r, s, go, ho)
            sc = prob%scale(r, s)
            gm = ho / sc
            f0 = objective_scale(fx, prob, i, p)
            err%obj   = nan_max(err%obj, abs(terms%objective(e) - fo) / f0)
            err%scale = nan_max(err%scale, abs(terms%scale(e) - sc) / sc)
            do a = 1, 5
                err%grad = nan_max(err%grad, abs(terms%gradient(a, e) - go(a)) / sqrt(2._real64 * gm(a, a) * f0))
                do b = 1, 5
                    err%mat = nan_max(err%mat, abs(terms%hessian(a, b, e) - ho(a, b)) / sqrt(ho(a, a) * ho(b, b)))
                end do
            end do
        end do
        call calc%pose_normal_terms(1, batch%iseven(1), batch%iptcl(1), batch%rotmat(:, :, 1), batch%shift(:, 1), &
            &f, g, h)
        call assert_true(bits_equal(f, terms%objective(1)) .and. all(bits_equal(g, terms%gradient(:, 1))) .and. &
            &all(bits_equal(h, terms%hessian(:, :, 1))), 'pose_normal_terms gives the batch''s bits for its entry')
    end subroutine cartft_measure_terms

    ! shift_normal_terms of every particle and pose against the oracle's shift derivatives
    subroutine cartft_measure_shift_terms( fx, prob, calc, err )
        type(cartft_fixture),      intent(in)    :: fx
        type(oracle_pose_problem), intent(inout) :: prob
        type(cartft_calc),         intent(inout) :: calc
        type(cartft_term_errors),  intent(inout) :: err
        real(real64) :: r(3, 3), s(2), f, g(2), h(2, 2), go(2), ho(2, 2), gf(5), hf(5, 5), sc, f0
        integer      :: i, p, a, b
        do i = 1, fx%nptcls
            do p = 1, fx%npose
                r = fx%rot(:, :, p, i)
                s = fx%shift(:, p, i)
                call calc%shift_normal_terms(1, fx%half(i) == 1, i, r, s, f, g, h)
                call cartft_oracle_particle(fx, prob, i)
                call prob%shift_derivatives(r, s, go, ho)
                call prob%derivatives(r, s, gf, hf)
                sc = prob%scale(r, s)
                f0 = objective_scale(fx, prob, i, p)
                err%obj = nan_max(err%obj, abs(f - prob%objective(r, s)) / f0)
                do a = 1, 2
                    err%grad = nan_max(err%grad, abs(g(a) - go(a)) / sqrt(2._real64 * hf(3 + a, 3 + a) / sc * f0))
                    do b = 1, 2
                        err%mat = nan_max(err%mat, abs(h(a, b) - ho(a, b)) / sqrt(ho(a, a) * ho(b, b)))
                    end do
                end do
            end do
        end do
    end subroutine cartft_measure_shift_terms

    ! predict at every particle's planted pose against the oracle's gather times the phase, on the full disk: the
    ! local measure, a pixel's error over the gather of |f| (the sum of |w f| of its 27 terms, the weights being
    ! non-negative) on the pixels whose gather is at least CARTFT_PRED_CUT of max |f|; the global measure, the
    ! largest error over the largest gather of the disk
    subroutine cartft_measure_predict( fx, calc, err )
        type(cartft_fixture),     intent(in)    :: fx
        type(cartft_calc),        intent(inout) :: calc
        type(cartft_term_errors), intent(inout) :: err
        complex(real64), allocatable :: f(:,:,:), fa(:,:,:)
        complex(real32), allocatable :: pred(:,:)
        complex(real64) :: v, dv(3), va, ph
        real(real64)    :: loc(3), r(3, 3), arg, fmax, e, emax, vmax
        integer         :: i, h, k, b2
        b2 = fx%box / 2
        allocate(f(2 * fx%box, 2 * fx%box, 2 * fx%box), fa(2 * fx%box, 2 * fx%box, 2 * fx%box))
        f    = oracle_pose_reference(real(fx%vol, real64))
        fa   = cmplx(abs(f), 0._real64, real64)
        fmax = nan_maxval(abs(reshape(f, [size(f)])))
        allocate(pred(-b2:b2, -b2:b2))
        do i = 1, fx%nptcls
            r = fx%rot0(:, :, i)
            call calc%predict(1, fx%half(i) == 1, r, fx%shift0(:, i), pred)
            emax = 0._real64
            vmax = 0._real64
            do k = -b2, b2
                do h = -b2, b2
                    if( h * h + k * k > b2 * b2 ) cycle
                    loc = 2._real64 * (real(h, real64) * r(1, :) + real(k, real64) * r(2, :))
                    call oracle_pose_gather(f, loc, v, dv)
                    call oracle_pose_gather(fa, loc, va, dv)
                    arg = 2._real64 * PI * (real(h, real64) * fx%shift0(1, i) + real(k, real64) * fx%shift0(2, i)) / &
                          &real(fx%box, real64)
                    ph   = cmplx(cos(arg), sin(arg), real64)
                    e    = abs(cmplx(pred(h, k), kind=real64) - ph * v)
                    emax = nan_max(emax, e)
                    vmax = max(vmax, real(va, real64))
                    if( real(va, real64) >= CARTFT_PRED_CUT * fmax ) err%pred = nan_max(err%pred, e / real(va, real64))
                end do
            end do
            err%predg = nan_max(err%predg, emax / vmax)
        end do
    end subroutine cartft_measure_predict

    ! f0 of particle i at pose p: the model's and the particle's weighted powers over the particle's (Euclidean),
    ! 1 for the correlation
    function objective_scale( fx, prob, i, p ) result(f0)
        type(cartft_fixture),      intent(in) :: fx
        type(oracle_pose_problem), intent(in) :: prob
        integer,                   intent(in) :: i, p
        real(real64) :: f0
        real(real64), allocatable :: sums(:)
        f0 = 1._real64
        if( fx%objfun == OBJFUN_CC ) return
        call cartft_band_sums(fx, prob, [i, p], f0, sums)
    end function objective_scale

    ! a batch of the fixture's entries es: entry e is particle 1 + mod(e - 1, nptcls) at pose 1 + (e - 1) / nptcls
    subroutine cartft_batch_of( fx, es, batch )
        type(cartft_fixture),    intent(in)  :: fx
        integer,                 intent(in)  :: es(:)
        type(cartft_pose_batch), intent(out) :: batch
        integer :: j, i, p
        allocate(batch%iptcl(size(es)), batch%state(size(es)), batch%iseven(size(es)), batch%rotmat(3, 3, size(es)), &
            &batch%shift(2, size(es)))
        do j = 1, size(es)
            i = 1 + modulo(es(j) - 1, fx%nptcls)
            p = 1 + (es(j) - 1) / fx%nptcls
            batch%iptcl(j)        = i
            batch%state(j)        = 1
            batch%iseven(j)       = fx%half(i) == 1
            batch%rotmat(:, :, j) = fx%rot(:, :, p, i)
            batch%shift(:, j)     = fx%shift(:, p, i)
        end do
    end subroutine cartft_batch_of

end module mlxf_cartft_fixture
