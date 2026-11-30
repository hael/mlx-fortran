!@descr: benchmark of the toy Cartesian pose refinement at SIMPLE's sizes: one part's share of a pass of continuous refinement, timed
! mlxf_test_exec test=bench_cartft suite=<time|sweep|stages|accuracy> [key=value ...]. The case is SIMPLE's after
! cropping: box 160 padded to 320, shells 2 to 62, one state; the particles are the toy's prediction of a seeded
! volume at seeded poses times the CTF's modulus plus seeded noise, made once before the window. suite=time runs
! the canonical driver (per batch: the slots staged by the team, the lockstep to every status) for nbatch batches of
! batch particles; suite=sweep times one batch per graph tile and partials count; suite=stages splits a pass into
! staging, upload, evaluation, copy and host solve; all append rows to ./bench_cartft.tsv (the columns
! scripts/run_parts.sh reads: evaluations per second 20, evaluations 21, MLX peak 26, cache 27, median pass 30) after
! a go file (go=). suite=accuracy holds the calculator to the oracle at box 160 and asserts. A key the suite does not
! read stops the program.
module mlxf_bench_cartft
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
use, intrinsic :: iso_c_binding,   only: c_int, c_double
use omp_lib,                   only: omp_set_num_threads
use mlxf,                      only: mlx_set_default_device, mlx_default_device, mlx_peak_memory, &
                                     mlx_reset_peak_memory, mlx_synchronize, mlx_active_memory, mlx_cache_memory, &
                                     MLX_DEVICES
use mlxf_test_defs,            only: OBJFUN_CC, OBJFUN_EUCLID, CARTFT_FORMS, CARTFT_TILE_DEFAULT, CARTFT_PARTIALS, &
                                     CARTFT_PIX_QUANTUM, CARTFT_FUSED_TG, CARTFT_FUSED_QUANTUM, &
                                     CARTFT_FUSED_COMPENSATED, CARTFT_PARTIALS_FUSED, CARTFT_FUSED_TG_GRID, &
                                     CARTFT_FUSED_QUANTA, CARTFT_TRS, CARTFT_ROTATION_BOUND, CARTFT_ACCEPTED, &
                                     CARTFT_BENCH_ERR, CARTFT_BENCH_GLOBAL_ERR, CARTFT_CEIL_SIZES, CARTFT_BENCH_POOL, &
                                     CARTFT_BENCH_NOISE, CARTFT_BENCH_START_DEG, CARTFT_BENCH_START_PX, &
                                     CARTFT_BENCH_NBATCH, CARTFT_BUDGET_B, CARTFT_SWEEP_TILES, CARTFT_PARTIALS_GRID, &
                                     POLAR_ROW_FACTOR, cartft_fixture, cartft_pose_batch, cartft_term_errors
use mlxf_toy_cartft_calc,      only: cartft_calc
use mlxf_toy_cartft_pose_opt,  only: cartft_pose_opt, right_increment_rotation
use mlxf_toy_cartft_workspace, only: cartft_kernel_source_available
use mlxf_cartft_fixture,       only: cartft_bench_fixture, cartft_fixture_load, cartft_measure_terms, &
                                     cartft_measure_shift_terms, cartft_measure_predict, cartft_judge
use mlxf_oracle_pose,          only: oracle_pose_problem
use mlxf_test_utils,           only: assert_true, digest_bits, wait_for_go_file
use mlxf_test_random,          only: set_fixed_seed, seeded_random
use mlxf_test_reduce,          only: nan_maxval
implicit none
private

public :: run_bench_cartft

! the case: the cropped box, its padding, the band, the sampling of the CTF's argument
integer,          parameter :: BOX_CROP         = 160
integer,          parameter :: BOX_PD           = 2 * BOX_CROP
integer,          parameter :: KFROM            = 2
integer,          parameter :: KTO              = 62
! the half plane's pixels on shells 2 to 62 of box 160 (6,136), padded to a multiple of the pixel quantum
integer,          parameter :: NPIX_TABLE       = 6144
! the volume: blobs inside this radius (voxels), their number, widths and amplitudes
real(real64),     parameter :: BLOB_RADIUS      = 58._real64
integer,          parameter :: NBLOBS           = 48
real(real64),     parameter :: BLOB_SIG(2)      = [1._real64, 4._real64]
real(real64),     parameter :: BLOB_AMP(2)      = [0.3_real64, 1._real64]
! the planted shifts lie in [-PLANT_SHIFT, PLANT_SHIFT] pixels per axis
real(real64),     parameter :: PLANT_SHIFT      = 3._real64
! the particles per batch of one thread (SIMPLE's BATCHTHRSZ)
integer,          parameter :: BATCHTHRSZ       = 50
real(real64),     parameter :: PI               = acos(-1._real64)
! a graph tile's live bytes per entry and pixel (27 gathered values, weights, slopes, positions; the products), and
! the transform's working memory while a reference is prepared, guessed
real(real64),     parameter :: TILE_B_PER_PIXEL = 1000._real64
real(real64),     parameter :: FFT_WORK_B       = 2.e9_real64
! the digest's starting state
integer(int64),   parameter :: DIGEST_START     = 88172645463325252_int64

! the keys each suite reads, blank separated; test and suite belong to the executable
character(len=*), parameter :: SUITE_KEYS(4) = [character(len=112) :: &
    &'time form tile blocks tg quantum plain batch nbatch objfun nthr nparts part go seed passes', &
    &'sweep form batch objfun nthr nparts part go seed passes', &
    &'stages form tile blocks tg quantum plain batch objfun nthr nparts part go seed', &
    &'accuracy objfun device seed']

! one configuration: the evaluation's form, the graph's entries per tile and partials per sum, the fused kernel's
! threads per group, entry quantum and compensation, particles per batch, batches per
! pass, the objective, the host team, the seed, the timed passes, the derived device bytes and the seconds of
! set_ref (outside the window)
type :: bench_config
    integer      :: form   = CARTFT_FORMS%graph
    integer      :: tile   = CARTFT_TILE_DEFAULT
    integer      :: blocks = CARTFT_PARTIALS
    integer      :: tg     = CARTFT_FUSED_TG
    integer      :: quantum = CARTFT_FUSED_QUANTUM
    logical      :: comp   = CARTFT_FUSED_COMPENSATED
    integer      :: batch  = 0
    integer      :: nbatch = CARTFT_BENCH_NBATCH
    integer      :: objfun = OBJFUN_EUCLID
    integer      :: nthr   = 1
    integer      :: seed   = 1
    integer      :: passes = 5
    real(real64) :: est    = 0._real64
    real(real64) :: set_ref_s = 0._real64
end type bench_config

! the particles made once: the CTF on the pixels, the noise variances, per particle its half, its observation, its
! planted pose and its start
type :: bench_data
    real(real32),    allocatable :: ctf(:,:)
    real(real32),    allocatable :: sigma2(:,:)
    integer,         allocatable :: half(:)
    complex(real32), allocatable :: obs(:,:,:)
    real(real64),    allocatable :: rot0(:,:,:), shift0(:,:), rot(:,:,:), shift(:,:)
end type bench_data

! the case of a run: the calculator with its references and slots, its optimizer, the particles
type :: bench_case
    type(cartft_calc)     :: calc
    type(cartft_pose_opt) :: opt
    type(bench_data)      :: dat
end type bench_case

! one timed pass: its seconds, the staging's, the transactions, their passes summed, the accepted, the rounds summed
! over the batches, the pixels of a slot's band in the full disk; the stages (upload, evaluation, copy); the fused
! kernel objects built so far and the seconds of their first evaluations
type :: pass_result
    real(real64)   :: wall      = 0._real64
    real(real64)   :: staging   = 0._real64
    real(real64)   :: stages(3) = 0._real64
    integer(int64) :: ntrans    = 0_int64
    integer(int64) :: npasses   = 0_int64
    integer(int64) :: naccepted = 0_int64
    integer(int64) :: nrounds   = 0_int64
    integer        :: npix      = 0
    integer        :: nbad      = 0
    real(real64)   :: kern(2)   = 0._real64
end type pass_result

interface
    integer(c_int) function getloadavg( loadavg, nelem ) bind(c, name='getloadavg')
        import :: c_int, c_double
        real(c_double) :: loadavg(*)
        integer(c_int), value :: nelem
    end function getloadavg
end interface

contains

    subroutine run_bench_cartft( suite, found )
        character(len=*), intent(in)  :: suite
        logical,          intent(out) :: found
        found = .true.
        call check_keys(suite)
        select case( trim(suite) )
            case( 'time' )
                call bench_time
            case( 'sweep' )
                call bench_sweep
            case( 'stages' )
                call bench_stages
            case( 'accuracy' )
                call bench_accuracy
            case default
                found = .false.
        end select
    end subroutine run_bench_cartft

    ! ---- arguments ---------------------------------------------------------------------------------------------

    function arg_str( key, dflt ) result(val)
        character(len=*), intent(in) :: key, dflt
        character(len=:), allocatable :: val
        character(len=512)            :: arg
        integer                       :: i
        val = dflt
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            if( index(arg, key//'=') == 1 ) val = trim(arg(len(key)+2:))
        end do
    end function arg_str

    logical function arg_given( key )
        character(len=*), intent(in) :: key
        character(len=512) :: arg
        integer            :: i
        arg_given = .false.
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            if( index(arg, key//'=') == 1 ) arg_given = .true.
        end do
    end function arg_given

    ! every key=value of the command line is one the suite reads; another stops the program with the key's name
    subroutine check_keys( suite )
        character(len=*), intent(in) :: suite
        character(len=512) :: arg
        character(len=112) :: keys
        integer            :: i, ieq
        keys = ''
        do i = 1, size(SUITE_KEYS)
            if( index(SUITE_KEYS(i), trim(suite)//' ') == 1 ) keys = SUITE_KEYS(i)(len_trim(suite) + 1:)
        end do
        if( len_trim(keys) == 0 ) return
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            ieq = index(arg, '=')
            if( ieq > 1 )then
                if( arg(1:ieq-1) == 'test' .or. arg(1:ieq-1) == 'suite' ) cycle
                if( index(' '//trim(keys)//' ', ' '//arg(1:ieq-1)//' ') > 0 ) cycle
            endif
            write(*,'(a)') 'bench_cartft: suite='//trim(suite)//' does not read '//trim(arg)//' (its keys:'//trim(keys)//')'
            error stop 2
        end do
    end subroutine check_keys

    integer function arg_int( key, dflt )
        character(len=*), intent(in) :: key
        integer,          intent(in) :: dflt
        character(len=:), allocatable :: s
        integer                       :: ios
        arg_int = dflt
        if( .not. arg_given(key) ) return
        s   = arg_str(key, '')
        ios = 1
        if( verify(s, '+-0123456789') == 0 ) read(s, *, iostat=ios) arg_int
        if( ios /= 0 )then
            write(*,'(a)') 'bench_cartft: '//key//'='//s//' is not an integer'
            error stop 2
        endif
    end function arg_int

    ! the configuration of the command line; the batch defaults to SIMPLE's 50 nthr particles
    function arg_config() result(cfg)
        type(bench_config) :: cfg
        select case( arg_str('form', 'graph') )
            case( 'graph' )
                cfg%form = CARTFT_FORMS%graph
            case( 'fused' )
                cfg%form = CARTFT_FORMS%fused
                ! Source availability is checked here; the route after lazy evaluation is checked in one_pass.
                if( .not. cartft_kernel_source_available() )then
                    write(*,'(a)') 'bench_cartft: refused: form=fused: MLX refuses the fused kernel here (no source of '//&
                        &'its backend)'
                    error stop 2
                endif
            case default
                write(*,'(a)') 'bench_cartft: form= is graph or fused'
                error stop 2
        end select
        select case( arg_str('objfun', 'euclid') )
            case( 'euclid' )
                cfg%objfun = OBJFUN_EUCLID
            case( 'cc' )
                cfg%objfun = OBJFUN_CC
            case default
                write(*,'(a)') 'bench_cartft: objfun= is euclid or cc'
                error stop 2
        end select
        cfg%nthr   = arg_int('nthr', 1)
        cfg%tile   = arg_int('tile', CARTFT_TILE_DEFAULT)
        cfg%blocks = arg_int('blocks', CARTFT_PARTIALS)
        cfg%tg      = arg_int('tg', CARTFT_FUSED_TG)
        cfg%quantum = arg_int('quantum', CARTFT_FUSED_QUANTUM)
        cfg%comp    = arg_int('plain', 0) == 0
        cfg%batch  = arg_int('batch', BATCHTHRSZ * cfg%nthr)
        cfg%nbatch = arg_int('nbatch', CARTFT_BENCH_NBATCH)
        cfg%seed   = arg_int('seed', 1)
        cfg%passes = arg_int('passes', 5)
        if( cfg%nthr < 1 .or. cfg%tile < 1 .or. cfg%batch < 1 .or. cfg%nbatch < 1 .or. cfg%passes < 1 .or. &
            &cfg%blocks < 1 .or. modulo(CARTFT_PIX_QUANTUM, max(1, cfg%blocks)) /= 0 )then
            write(*,'(a)') 'bench_cartft: nthr=, tile=, batch=, nbatch=, passes= are at least 1; blocks= divides the quantum'
            error stop 2
        endif
        call omp_set_num_threads(cfg%nthr)
    end function arg_config

    ! ---- the case ----------------------------------------------------------------------------------------------

    ! the volume: NBLOBS Gaussian blobs inside BLOB_RADIUS from seed, double precision, rounded once
    function make_volume( seed ) result(v)
        integer, intent(in) :: seed
        real(real32), allocatable :: v(:,:,:)
        real(real64), allocatable :: w(:,:,:)
        real(real64)              :: c(3, NBLOBS), sig(NBLOBS), amp(NBLOBS), u(5), x(3)
        integer                   :: b, i, j, k, lo(3), hi(3)
        call set_fixed_seed(6271 * seed)
        do b = 1, NBLOBS
            do
                call seeded_random(u)
                c(:, b) = (2._real64 * u(1:3) - 1._real64) * BLOB_RADIUS
                sig(b)  = BLOB_SIG(1) + (BLOB_SIG(2) - BLOB_SIG(1)) * u(4)
                amp(b)  = BLOB_AMP(1) + (BLOB_AMP(2) - BLOB_AMP(1)) * u(5)
                if( norm2(c(:, b)) + 2._real64 * sig(b) <= BLOB_RADIUS ) exit
            end do
        end do
        allocate(w(BOX_CROP, BOX_CROP, BOX_CROP), source=0._real64)
        do b = 1, NBLOBS
            lo = max(1, floor(c(:, b) - 4._real64 * sig(b)) + 1 + BOX_CROP / 2)
            hi = min(BOX_CROP, ceiling(c(:, b) + 4._real64 * sig(b)) + 1 + BOX_CROP / 2)
            do k = lo(3), hi(3)
                do j = lo(2), hi(2)
                    do i = lo(1), hi(1)
                        x = real([i, j, k] - 1 - BOX_CROP / 2, real64)
                        w(i, j, k) = w(i, j, k) + amp(b) * exp(-sum((x - c(:, b))**2) / (2._real64 * sig(b)**2))
                    end do
                end do
            end do
        end do
        v = real(w, real32)
    end function make_volume

    ! the references set (both halves of state 1, the seconds recorded) and the particles made: per particle a
    ! uniform planted rotation and shift, the prediction there times the CTF's modulus (the observation
    ! phase-flipped), seeded complex Gaussian noise of CARTFT_BENCH_NOISE times the band's mean model power per
    ! pixel, and the start displaced by up to CARTFT_BENCH_START_DEG degrees and CARTFT_BENCH_START_PX pixels
    subroutine make_data( calc, cfg, dat )
        type(cartft_calc),  intent(inout) :: calc
        type(bench_config), intent(inout) :: cfg
        type(bench_data),   intent(inout) :: dat
        complex(real32), allocatable :: pred(:,:)
        real(real32),    allocatable :: vol(:,:,:)
        real(real64)                 :: u(4), q(4), axis(3), ang, pw, sigma, t0
        integer                      :: i, h, k, b2, n
        b2  = BOX_CROP / 2
        vol = make_volume(cfg%seed)
        t0  = clock_s()
        call calc%set_ref(1, .true., vol)
        call calc%set_ref(1, .false., vol)
        cfg%set_ref_s = clock_s() - t0
        call set_fixed_seed(15485863 * cfg%seed)
        allocate(dat%ctf(-b2:b2, -b2:b2), dat%sigma2(KFROM:KTO, 2), source=1._real32)
        call seeded_random(u)
        do k = -b2, b2
            do h = -b2, b2
                dat%ctf(h, k) = real(-sin(0.3_real64 + u(1) + (20._real64 + 10._real64 * u(2)) * real(h * h + k * k, &
                    &real64) / real(b2 * b2, real64)), real32)
            end do
        end do
        allocate(dat%half(CARTFT_BENCH_POOL), dat%obs(-b2:b2, -b2:b2, CARTFT_BENCH_POOL))
        allocate(dat%rot0(3, 3, CARTFT_BENCH_POOL), dat%shift0(2, CARTFT_BENCH_POOL))
        allocate(dat%rot(3, 3, CARTFT_BENCH_POOL), dat%shift(2, CARTFT_BENCH_POOL), pred(-b2:b2, -b2:b2))
        do i = 1, CARTFT_BENCH_POOL
            dat%half(i) = 1 + modulo(i - 1, 2)
            call seeded_random(u)
            q = [sqrt(1._real64 - u(1)) * sin(2._real64 * PI * u(2)), sqrt(1._real64 - u(1)) * cos(2._real64 * PI * u(2)), &
                &sqrt(u(1)) * sin(2._real64 * PI * u(3)), sqrt(u(1)) * cos(2._real64 * PI * u(3))]
            dat%rot0(:, :, i) = quaternion_matrix(q)
            call seeded_random(u)
            dat%shift0(:, i) = PLANT_SHIFT * (2._real64 * u(1:2) - 1._real64)
            call calc%predict(1, dat%half(i) == 1, dat%rot0(:, :, i), dat%shift0(:, i), pred)
            pw = 0._real64
            n  = 0
            do k = -b2, b2
                do h = -b2, b2
                    pred(h, k) = pred(h, k) * abs(dat%ctf(h, k))
                    if( h * h + k * k < KFROM**2 .or. h * h + k * k > KTO**2 ) cycle
                    pw = pw + abs(cmplx(pred(h, k), kind=real64))**2
                    n  = n + 1
                end do
            end do
            sigma = sqrt(CARTFT_BENCH_NOISE * pw / real(max(n, 1), real64) / 2._real64)
            call add_noise(pred, sigma)
            dat%obs(:, :, i) = pred
            call seeded_random(u)
            axis = 2._real64 * u(1:3) - 1._real64
            axis = axis / norm2(axis)
            ang  = CARTFT_BENCH_START_DEG * PI / 180._real64 * u(4)
            dat%rot(:, :, i) = right_increment_rotation(dat%rot0(:, :, i), ang * axis)
            call seeded_random(u)
            dat%shift(:, i) = dat%shift0(:, i) + CARTFT_BENCH_START_PX * u(1) * [cos(2._real64 * PI * u(2)), &
                              &sin(2._real64 * PI * u(2))]
        end do
    end subroutine make_data

    ! seeded complex Gaussian noise of variance 2 sigma**2 per pixel, drawn on the half plane, the mate conjugate
    subroutine add_noise( x, sigma )
        complex(real32), intent(inout) :: x(-BOX_CROP/2:, -BOX_CROP/2:)
        real(real64),    intent(in)    :: sigma
        real(real64)    :: u(2)
        complex(real64) :: nz
        integer         :: h, k, b2
        b2 = BOX_CROP / 2
        do k = -b2, b2
            do h = 0, b2
                if( h == 0 .and. k < 0 ) cycle
                call seeded_random(u)
                u(1) = max(u(1), tiny(1._real64))
                nz   = sigma * sqrt(-2._real64 * log(u(1))) * cmplx(cos(2._real64 * PI * u(2)), sin(2._real64 * PI * u(2)), &
                       &real64)
                if( h == 0 .and. k == 0 ) nz = cmplx(real(nz), 0._real64, real64)
                x(h, k) = cmplx(cmplx(x(h, k), kind=real64) + nz, kind=real32)
                if( h > 0 .or. k > 0 ) x(-h, -k) = conjg(x(h, k))
            end do
        end do
    end subroutine add_noise

    pure function quaternion_matrix( q ) result(r)
        real(real64), intent(in) :: q(4)
        real(real64) :: r(3, 3)
        r(1, :) = [1._real64 - 2._real64 * (q(2)**2 + q(3)**2), 2._real64 * (q(1) * q(2) - q(3) * q(4)), &
                   &2._real64 * (q(1) * q(3) + q(2) * q(4))]
        r(2, :) = [2._real64 * (q(1) * q(2) + q(3) * q(4)), 1._real64 - 2._real64 * (q(1)**2 + q(3)**2), &
                   &2._real64 * (q(2) * q(3) - q(1) * q(4))]
        r(3, :) = [2._real64 * (q(1) * q(3) - q(2) * q(4)), 2._real64 * (q(2) * q(3) + q(1) * q(4)), &
                   &1._real64 - 2._real64 * (q(1)**2 + q(2)**2)]
    end function quaternion_matrix

    ! the device bytes a process plans for (derived): the bank of both halves, the batch's slots on the pixel table,
    ! a graph tile in flight (the fused form holds none), the transform's working memory while a reference is prepared
    real(real64) function estimate_bytes( cfg )
        type(bench_config), intent(in) :: cfg
        real(real64) :: npix, e
        npix = real(NPIX_TABLE, real64)
        e    = real(BOX_PD + 3, real64)
        estimate_bytes = 2._real64 * 8._real64 * e**3 + 12._real64 * npix * real(cfg%batch, real64) + &
                         &FFT_WORK_B
        if( cfg%form == CARTFT_FORMS%graph ) estimate_bytes = estimate_bytes + TILE_B_PER_PIXEL * npix * &
                                                               &real(min(cfg%tile, cfg%batch), real64)
    end function estimate_bytes

    ! a calculator of the case with cfg's batch of slots and its evaluation settings, and its optimizer
    subroutine new_case( calc, opt, cfg )
        type(cartft_calc),     intent(inout) :: calc
        type(cartft_pose_opt), intent(inout) :: opt
        type(bench_config),    intent(in)    :: cfg
        call calc%new(1, BOX_CROP, cfg%batch)
        call apply_settings(calc, cfg)
        call opt%new(BOX_CROP, BOX_CROP, CARTFT_TRS, CARTFT_ROTATION_BOUND)
    end subroutine new_case

    ! the configuration's evaluation settings: the form, the graph's tile and partials, the fused kernel's launch
    subroutine apply_settings( calc, cfg )
        type(cartft_calc),  intent(inout) :: calc
        type(bench_config), intent(in)    :: cfg
        call calc%set_eval_form(cfg%form)
        call calc%set_eval_tile(cfg%tile, cfg%blocks)
        call calc%set_eval_kernel(cfg%tg, cfg%quantum, CARTFT_PARTIALS_FUSED, cfg%comp)
        call assert_true(len(calc%message()) == 0, 'bench_cartft: the evaluation settings are taken: '//calc%message())
    end subroutine apply_settings

    ! ---- the driver --------------------------------------------------------------------------------------------

    ! one part's share of a pass: per batch, the slots staged by the team and the lockstep to every status; the
    ! batch's particles taken in order from the pool; statuses and passes kept for the digest
    subroutine one_pass( bc, cfg, res, keep )
        type(bench_case),        intent(inout) :: bc
        type(bench_config),      intent(in)    :: cfg
        type(pass_result),       intent(inout) :: res
        type(cartft_pose_batch), intent(inout) :: keep(:)
        type(cartft_pose_batch) :: batch
        real(real64)            :: t0, ts, sec0(3)
        integer                 :: b, i, p
        sec0 = bc%calc%eval_seconds()
        t0   = clock_s()
        do b = 1, cfg%nbatch
            ts = clock_s()
            if( cfg%objfun == OBJFUN_EUCLID )then
                !$omp parallel do default(shared) private(i, p) schedule(static) proc_bind(close)
                do i = 1, cfg%batch
                    p = 1 + modulo((b - 1) * cfg%batch + i - 1, CARTFT_BENCH_POOL)
                    call bc%calc%set_ptcl(i, bc%dat%obs(:, :, p), bc%dat%ctf, bc%dat%half(p), [KFROM, KTO])
                end do
                !$omp end parallel do
            else
                !$omp parallel do default(shared) private(i, p) schedule(static) proc_bind(close)
                do i = 1, cfg%batch
                    p = 1 + modulo((b - 1) * cfg%batch + i - 1, CARTFT_BENCH_POOL)
                    call bc%calc%set_ptcl(i, bc%dat%obs(:, :, p), bc%dat%ctf, [KFROM, KTO])
                end do
                !$omp end parallel do
            endif
            res%staging = res%staging + clock_s() - ts
            call batch_of(cfg, bc%dat, b, batch)
            call bc%opt%refine_pose_batch(bc%calc, batch)
            if( len(bc%opt%message()) > 0 ) res%nbad = res%nbad + 1
            if( bc%calc%eval_form() /= cfg%form )then
                call assert_true(.false., 'bench_cartft: the requested evaluation form fell back; its timing is invalid')
                res%nbad = res%nbad + 1
            endif
            res%ntrans    = res%ntrans + int(cfg%batch, int64)
            res%npasses   = res%npasses + int(sum(batch%passes), int64)
            res%naccepted = res%naccepted + int(count(batch%status == CARTFT_ACCEPTED), int64)
            res%nrounds   = res%nrounds + int(maxval(batch%passes), int64)
            keep(b)       = batch
        end do
        res%wall   = clock_s() - t0
        res%stages = bc%calc%eval_seconds() - sec0
        res%npix   = bc%calc%get_ptcl_npix(1)
        res%kern   = bc%calc%eval_kernels()
    end subroutine one_pass

    ! the batch b of the pass: slot i holds pool particle 1 + mod((b - 1) batch + i - 1, pool) at its start
    subroutine batch_of( cfg, dat, b, batch )
        type(bench_config),      intent(in)  :: cfg
        type(bench_data),        intent(in)  :: dat
        integer,                 intent(in)  :: b
        type(cartft_pose_batch), intent(out) :: batch
        integer :: i, p
        allocate(batch%iptcl(cfg%batch), batch%state(cfg%batch), batch%iseven(cfg%batch))
        allocate(batch%rotmat(3, 3, cfg%batch), batch%shift(2, cfg%batch))
        do i = 1, cfg%batch
            p = 1 + modulo((b - 1) * cfg%batch + i - 1, CARTFT_BENCH_POOL)
            batch%iptcl(i)        = i
            batch%state(i)        = 1
            batch%iseven(i)       = dat%half(p) == 1
            batch%rotmat(:, :, i) = dat%rot(:, :, p)
            batch%shift(:, i)     = dat%shift(:, p)
        end do
    end subroutine batch_of

    ! the digest of a pass's committed poses, statuses and passes
    integer(int64) function pass_digest( keep )
        type(cartft_pose_batch), intent(in) :: keep(:)
        integer :: b
        pass_digest = DIGEST_START
        do b = 1, size(keep)
            call digest_bits(pass_digest, transfer(keep(b)%rotmat, [0_int32]))
            call digest_bits(pass_digest, transfer(keep(b)%shift, [0_int32]))
            call digest_bits(pass_digest, keep(b)%status)
            call digest_bits(pass_digest, keep(b)%passes)
        end do
    end function pass_digest

    ! the case made before the window: the configuration checked against the budget, the calculator, the references,
    ! the particles; false when the configuration is over the budget (a row says so)
    logical function prepare( bc, cfg, suite ) result(ok)
        type(bench_case),   intent(inout) :: bc
        type(bench_config), intent(inout) :: cfg
        character(len=*),   intent(in)    :: suite
        type(pass_result) :: res(0:0)
        call mlx_set_default_device(MLX_DEVICES%gpu)
        cfg%est = estimate_bytes(cfg)
        write(*,'(a,es11.4,a,es11.4,a)') '    estimated device bytes ', cfg%est, ' (budget ', CARTFT_BUDGET_B, ')'
        ok = cfg%est <= CARTFT_BUDGET_B
        if( .not. ok )then
            write(*,'(a)') 'bench_cartft: the configuration is above CARTFT_BUDGET_B: not run'
            call write_row(suite, cfg, res, [0, 0], 'over_budget')
            return
        endif
        call new_case(bc%calc, bc%opt, cfg)
        call make_data(bc%calc, cfg, bc%dat)
        call bc%calc%set_sigma2(KFROM, bc%dat%sigma2)
        ok = len(bc%calc%message()) == 0
        call assert_true(ok, 'bench_cartft: the case is made: '//bc%calc%message())
    end function prepare

    ! suite=time: the canonical driver; a warm-up pass, then the timed passes; digests after the last pass; one row
    subroutine bench_time
        type(bench_config)                   :: cfg
        type(bench_case)                     :: bc
        type(pass_result),       allocatable :: res(:)
        type(cartft_pose_batch), allocatable :: keep(:)
        integer(int64)                       :: dig
        real(real64)                         :: t0, tdig
        integer                              :: ip, ibest
        write(*,'(a)') '**** bench_cartft suite=time ****'
        cfg = arg_config()
        if( .not. prepare(bc, cfg, 'time') ) error stop 3
        write(*,'(a,f9.3,a)') '    set_ref of both halves (outside the window) ', cfg%set_ref_s, ' s'
        allocate(keep(cfg%nbatch), res(0:cfg%passes))
        call wait_for_go
        call mlx_reset_peak_memory()
        do ip = 0, cfg%passes
            call one_pass(bc, cfg, res(ip), keep)
            call print_pass(ip, res(ip))
        end do
        t0   = clock_s()
        dig  = pass_digest(keep)
        tdig = clock_s() - t0
        call mlx_synchronize()
        call assert_true(sum(res%nbad) == 0, 'bench_cartft: every batch was refined')
        ibest = minloc(res(1:)%wall, 1)
        call write_row('time', cfg, res, [ibest, 0], merge('ok    ', 'failed', sum(res%nbad) == 0))
        write(*,'(a,z16.16,a,f9.6,a)') '    digest time ', dig, ' (', tdig, ' s)'
        call bc%opt%kill()
        call bc%calc%kill()
    end subroutine bench_time

    ! suite=sweep: one batch per graph tile of CARTFT_SWEEP_TILES (at most the batch) at the default partials, then
    ! per partials count of CARTFT_PARTIALS_GRID at the fastest tile; with form=fused one batch per threadgroup of
    ! CARTFT_FUSED_TG_GRID and quantum of CARTFT_FUSED_QUANTA; a warm-up and the timed passes each; one row each
    subroutine bench_sweep
        type(bench_config)                   :: cfg, c1
        type(bench_case)                     :: bc
        type(pass_result),       allocatable :: res(:)
        type(cartft_pose_batch), allocatable :: keep(:)
        real(real64)                         :: best, med
        integer                              :: it, iq, tbest, tile_prev
        write(*,'(a)') '**** bench_cartft suite=sweep ****'
        cfg        = arg_config()
        cfg%nbatch = 1
        cfg%tile   = min(CARTFT_SWEEP_TILES(1), cfg%batch)
        if( .not. prepare(bc, cfg, 'sweep') ) error stop 3
        allocate(keep(1), res(0:cfg%passes))
        call wait_for_go
        if( cfg%form == CARTFT_FORMS%fused )then
            ! the fused form: every threadgroup with every entry quantum
            do it = 1, size(CARTFT_FUSED_TG_GRID)
                do iq = 1, size(CARTFT_FUSED_QUANTA)
                    c1         = cfg
                    c1%tg      = CARTFT_FUSED_TG_GRID(it)
                    c1%quantum = CARTFT_FUSED_QUANTA(iq)
                    call sweep_one(bc, c1, res, keep, med)
                end do
            end do
            call bc%opt%kill()
            call bc%calc%kill()
            return
        endif
        best      = huge(1._real64)
        tbest     = CARTFT_TILE_DEFAULT
        tile_prev = 0
        do it = 1, size(CARTFT_SWEEP_TILES)
            c1        = cfg
            c1%tile   = min(CARTFT_SWEEP_TILES(it), cfg%batch)
            c1%blocks = CARTFT_PARTIALS
            if( c1%tile == tile_prev ) cycle
            tile_prev = c1%tile
            call sweep_one(bc, c1, res, keep, med)
            if( med < best )then
                best  = med
                tbest = c1%tile
            endif
        end do
        write(*,'(a,i0)') '    fastest tile (median pass) ', tbest
        do it = 1, size(CARTFT_PARTIALS_GRID)
            c1        = cfg
            c1%tile   = tbest
            c1%blocks = CARTFT_PARTIALS_GRID(it)
            call sweep_one(bc, c1, res, keep, med)
        end do
        call bc%opt%kill()
        call bc%calc%kill()
    end subroutine bench_sweep

    ! one configuration of the sweep: a warm-up and the timed passes of one batch, a row; med the median pass (huge
    ! when the configuration's derived bytes are above the budget, which runs nothing)
    subroutine sweep_one( bc, c1, res, keep, med )
        type(bench_case),        intent(inout) :: bc
        type(bench_config),      intent(in)    :: c1
        type(pass_result),       intent(inout) :: res(0:)
        type(cartft_pose_batch), intent(inout) :: keep(:)
        real(real64),            intent(out)   :: med
        type(bench_config) :: c2
        integer            :: ip, ibest
        c2     = c1
        c2%est = estimate_bytes(c2)
        med    = huge(1._real64)
        if( c2%est > CARTFT_BUDGET_B )then
            write(*,'(a,i0,a,es11.4,a)') '    tile ', c2%tile, ': estimated ', c2%est, ' B, above CARTFT_BUDGET_B: not run'
            call write_row('sweep', c2, res(0:0), [0, 0], 'over_budget')
            return
        endif
        call apply_settings(bc%calc, c1)
        call mlx_reset_peak_memory()
        do ip = 0, c1%passes
            res(ip) = pass_result()
            call one_pass(bc, c1, res(ip), keep)
        end do
        ibest = minloc(res(1:)%wall, 1)
        med   = median(res(1:)%wall)
        write(*,'(a,a,4(a,i0),a,f9.4,a,f9.4,a)') '    ', form_name(c1%form), ' tile ', c1%tile, ' blocks ', c1%blocks, &
            &' tg ', c1%tg, ' quantum ', c1%quantum, ': median ', med, ' s, best ', res(ibest)%wall, ' s'
        call write_row('sweep', c2, res, [ibest, 0], 'ok')
    end subroutine sweep_one

    ! suite=stages: one warm-up pass and one pass split into staging, upload, evaluation, copy and host solve
    subroutine bench_stages
        type(bench_config)                   :: cfg
        type(bench_case)                     :: bc
        type(pass_result)                    :: res(0:1)
        type(cartft_pose_batch), allocatable :: keep(:)
        real(real64)                         :: host
        write(*,'(a)') '**** bench_cartft suite=stages ****'
        cfg        = arg_config()
        cfg%passes = 1
        if( .not. prepare(bc, cfg, 'stages') ) error stop 3
        allocate(keep(cfg%nbatch))
        call wait_for_go
        call one_pass(bc, cfg, res(0), keep)
        call one_pass(bc, cfg, res(1), keep)
        host = res(1)%wall - res(1)%staging - sum(res(1)%stages)
        write(*,'(a,f8.3,a,4(f8.3,a))') '    stages of a pass of ', res(1)%wall, ' s: staging ', res(1)%staging, &
            &' s, upload ', res(1)%stages(1), ' s, evaluation ', res(1)%stages(2), ' s, copy ', res(1)%stages(3), ' s'
        write(*,'(a,f8.3,a,f8.3,a)') '    host solve and the rest ', host, ' s; set_ref (outside) ', cfg%set_ref_s, ' s'
        call write_row('stages', cfg, res, [1, 0], 'ok')
        call bc%opt%kill()
        call bc%calc%kill()
    end subroutine bench_stages

    subroutine print_pass( ip, res )
        integer,           intent(in) :: ip
        type(pass_result), intent(in) :: res
        write(*,'(a,i0,a,f9.3,a,f8.3,a,i0,a,i0,a,i0,a,f6.2)') '    pass ', ip, ': ', res%wall, ' s (staging ', &
            &res%staging, ' s); transactions ', res%ntrans, ', passes ', res%npasses, ', accepted ', res%naccepted, &
            &', passes per solve ', real(res%npasses, real64) / real(max(res%ntrans, 1_int64), real64)
        flush(6)
    end subroutine print_pass

    ! one row of bench_cartft.tsv and its summary line: the best pass's rates in SIMPLE's units, the median pass
    subroutine write_row( suite, cfg, res, ibest, status )
        character(len=*),   intent(in) :: suite, status
        type(bench_config), intent(in) :: cfg
        type(pass_result),  intent(in) :: res(0:)
        integer,            intent(in) :: ibest(2)
        character(len=*), parameter   :: TSV = 'bench_cartft.tsv'
        character(len=1), parameter   :: T = achar(9)
        real(real64)                  :: wbest, wmed, rep(3), evals, rate, tps, pps, nspe, commit, waste
        integer                       :: u, np, i, ip
        logical                       :: l_new
        np    = ubound(res, 1)
        ip    = max(0, min(ibest(1), np))
        rep   = -1._real64
        wbest = -1._real64
        wmed  = -1._real64
        if( np >= 1 .and. ibest(1) >= 1 )then
            do i = 1, min(3, np)
                rep(i) = res(i)%wall
            end do
            wbest = res(ip)%wall
            wmed  = median(res(1:)%wall)
        endif
        evals  = real(res(ip)%npasses, real64)
        rate   = merge(evals / wbest, -1._real64, wbest > 0._real64)
        tps    = merge(real(res(ip)%ntrans, real64) / wbest, -1._real64, wbest > 0._real64)
        pps    = real(res(ip)%npasses, real64) / real(max(res(ip)%ntrans, 1_int64), real64)
        nspe   = merge(1.e9_real64 * wbest / (evals * real(max(res(ip)%npix, 1), real64)), -1._real64, evals > 0._real64)
        commit = real(res(ip)%naccepted, real64) / real(max(res(ip)%ntrans, 1_int64), real64)
        waste  = 1._real64 - evals / max(1._real64, real(cfg%batch, real64) * real(res(ip)%nrounds, real64))
        inquire(file=TSV, exist=l_new)
        l_new = .not. l_new
        open(newunit=u, file=TSV, position='append', action='write', status='unknown')
        if( l_new ) write(u,'(a)') 'suite'//T//'batch'//T//'nbatch'//T//'npix'//T//'box'//T//'boxpd'//T//'form'//T// &
            &'tile'//T//'blocks'//T//'objfun'//T//'device'//T//'precision'//T//'nthr'//T//'nparts'//T//'part'//T// &
            &'load1'//T//'wall_s'//T//'wall_rep1'//T//'wall_rep2'//T//'evals_per_s'//T//'evals'//T//'transactions'//T// &
            &'passes_per_solve'//T//'ns_per_pixel_eval'//T//'est_bytes'//T//'mlx_peak_bytes'//T//'mlx_cache_bytes'//T// &
            &'status'//T//'passes'//T//'wall_median_s'//T//'transactions_per_s'//T//'commit_share'//T//'waste_share'// &
            &T//'staging_s'//T//'upload_s'//T//'eval_s'//T//'copy_s'//T//'set_ref_s'//T//'mlx_active_bytes'//T//'tg'//T// &
            &'quantum'//T//'compensated'//T//'kernels_built'//T//'kernel_first_s'
        write(u,'(a,4(a,i0),a,i0,a,a,2(a,i0),a,a,a,a,a,a,3(a,i0),a,f6.2,3(a,f10.4),a,es12.5,a,es12.5,a,i0,a,f8.3,'// &
            &'a,es12.5,3(a,es12.5),a,a,a,i0,a,f10.4,a,es12.5,2(a,f8.5),5(a,f10.4),a,es12.5,4(a,i0),a,f10.4)') &
            &suite, T, cfg%batch, T, cfg%nbatch, T, res(ip)%npix, T, BOX_CROP, T, BOX_PD, T, form_name(cfg%form), T, cfg%tile, T, &
            &cfg%blocks, T, merge('cc    ', 'euclid', cfg%objfun == OBJFUN_CC), T, 'gpu', T, precision_mode(), T, &
            &cfg%nthr, T, arg_int('nparts', 1), T, arg_int('part', 1), T, load_average(), T, wbest, T, rep(1), T, &
            &rep(2), T, rate, T, evals, T, res(ip)%ntrans, T, pps, T, nspe, T, cfg%est, T, &
            &real(mlx_peak_memory(), real64), T, real(mlx_cache_memory(), real64), T, trim(status), T, cfg%passes, T, &
            &wmed, T, tps, T, commit, T, waste, T, res(ip)%staging, T, res(ip)%stages(1), T, res(ip)%stages(2), T, &
            &res(ip)%stages(3), T, cfg%set_ref_s, T, real(mlx_active_memory(), real64), T, cfg%tg, T, cfg%quantum, T, &
            &merge(1, 0, cfg%comp), T, nint(res(ip)%kern(1)), T, res(ip)%kern(2)
        close(u)
        write(*,'(a,es12.5,a,f9.4,a,f9.4,a,es11.4,a,f8.3,a,f8.3,a,f8.4,a,f7.4,2(a,es10.3))') '    evaluations per s ', &
            &rate, ', best pass ', wbest, ' s, median ', wmed, ' s; transactions per s ', tps, ', passes per solve ', &
            &pps, ', ns per pixel-evaluation ', nspe, ', committed ', commit, ', waste ', waste, '; peak ', &
            &real(mlx_peak_memory(), real64), ' B, cache ', real(mlx_cache_memory(), real64)
    end subroutine write_row

    ! ---- accuracy ----------------------------------------------------------------------------------------------

    ! the calculator against the oracle at box 160 on device= for seed=, both objectives (or objfun=): the terms,
    ! the shift terms and the prediction's local measure folded into one number, and the prediction's global measure
    subroutine bench_accuracy
        type(cartft_calc)             :: calc
        type(cartft_fixture)          :: fx
        type(oracle_pose_problem)     :: prob
        type(cartft_term_errors)      :: err
        character(len=:), allocatable :: which
        character(len=8)              :: label
        integer                       :: seed, io, objfun
        write(*,'(a)') '**** bench_cartft suite=accuracy ****'
        seed  = arg_int('seed', 1)
        which = arg_str('objfun', 'both')
        if( arg_str('device', 'gpu') == 'cpu' )then
            call mlx_set_default_device(MLX_DEVICES%cpu)
        else
            call mlx_set_default_device(MLX_DEVICES%gpu)
        endif
        do io = 1, 2
            objfun = merge(OBJFUN_EUCLID, OBJFUN_CC, io == 1)
            label  = merge('euclid', 'cc    ', io == 1)
            if( which /= 'both' .and. which /= trim(label) ) cycle
            fx = cartft_bench_fixture(prob, objfun, seed)
            call calc%new(1, fx%box, fx%nptcls)
            call cartft_fixture_load(fx, calc)
            err = cartft_term_errors()
            call cartft_measure_terms(fx, prob, calc, err)
            call cartft_measure_shift_terms(fx, prob, calc, err)
            call cartft_measure_predict(fx, calc, err)
            write(*,'(a,6es11.3)') '    accuracy '//trim(label)//' on the '//merge('cpu', 'gpu', &
                &mlx_default_device() == MLX_DEVICES%cpu)//' (predict, global, objective, gradient, matrix, scale):', &
                &err%pred, err%predg, err%obj, err%grad, err%mat, err%scale
            call cartft_judge('bench '//trim(label), nan_maxval([err%pred, err%obj, err%grad, err%mat, err%scale]), &
                &[CARTFT_BENCH_ERR, POLAR_ROW_FACTOR], CARTFT_CEIL_SIZES, seed)
            call cartft_judge('bench '//trim(label)//' predict global', err%predg, [CARTFT_BENCH_GLOBAL_ERR, &
                &POLAR_ROW_FACTOR], CARTFT_CEIL_SIZES, seed)
            call calc%kill()
            call prob%kill()
        end do
    end subroutine bench_accuracy

    ! ---- helpers -----------------------------------------------------------------------------------------------

    ! with go=<file>: the data are ready, so <file>.ready.<part> is written, and the process waits until <file>
    ! exists; without the key it returns at once
    subroutine wait_for_go
        if( .not. arg_given('go') ) return
        call wait_for_go_file(arg_str('go', ''), arg_int('part', 1), 'bench_cartft')
    end subroutine wait_for_go

    ! the median of a few values
    real(real64) function median( x )
        real(real64), intent(in) :: x(:)
        real(real64) :: y(size(x)), v
        integer      :: i, j, n
        y = x
        n = size(y)
        do i = 2, n
            v = y(i)
            j = i - 1
            do while( j >= 1 )
                if( .not. (y(j) > v) ) exit
                y(j + 1) = y(j)
                j = j - 1
            end do
            y(j + 1) = v
        end do
        if( mod(n, 2) == 1 )then
            median = y((n + 1) / 2)
        else
            median = 0.5_real64 * (y(n / 2) + y(n / 2 + 1))
        endif
    end function median

    function form_name( form ) result(name)
        integer, intent(in) :: form
        character(len=:), allocatable :: name
        name = 'graph'
        if( form == CARTFT_FORMS%fused ) name = 'fused'
    end function form_name

    real(real64) function clock_s()
        integer(int64) :: count, rate
        call system_clock(count, rate)
        clock_s = real(count, real64) / real(rate, real64)
    end function clock_s

    real function load_average()
        real(c_double) :: l(3)
        load_average = -1.
        if( getloadavg(l, 3_c_int) >= 1 ) load_average = real(l(1))
    end function load_average

    function precision_mode() result(mode)
        character(len=:), allocatable :: mode
        character(len=32)             :: v
        integer                       :: n, st
        call get_environment_variable('MLX_ENABLE_TF32', v, n, st)
        mode = 'full'
        if( st == 0 .and. n > 0 .and. trim(v) /= '0' ) mode = 'tf32'
    end function precision_mode

end module mlxf_bench_cartft
