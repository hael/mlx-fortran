!@descr: tests of the toy polarft_cont_calc and the continuous evaluators on the host: sections and tilt derivatives, the shift, joint and view terms against the oracle, the section cache's rule and counters, the frame, a team against one thread, the refusals
! The calculators are the host backends of polarft_calc and cartft_calc on the small fixtures of the polar continuous
! solve; the oracle cuts the same sections and evaluates the same objectives in double precision from the same
! inputs. The measures are the largest absolute error over the fixture's entries divided by the largest magnitude of
! the quantity, frozen on seed 1 and judged on seeds 2 and 3 at POLAR_ROW_FACTOR times their frozen values. Host only.
module mlxf_toy_polarft_cont_calc_tester
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_nan
!$ use omp_lib,                 only: omp_get_max_threads, omp_set_num_threads, omp_get_thread_num
use mlxf,                       only: mlx_set_default_device, mlx_default_device, MLX_DEVICES
use mlxf_test_defs,             only: POLAR_CONT_DEV_SECT_ERR, POLAR_CONT_DEV_FACTOR, POLAR_CONT_DEV_TERM_ERR, &
                                      polar_cont_round, OBJFUN_EUCLID, ELEM_SEED_CALIBRATION, POLAR_ROW_FACTOR, &
                                      POLAR_CONT_SOLVES, POLAR_CONT_CEIL_SMALL, POLAR_CONT_SECT_ERR, &
                                      POLAR_CONT_TERM_ERR, POLAR_CONT_NPOINT, parameters, polar_cont_fixture, &
                                      polar_cont_terms, POLAR_CONT_TILE_GRAPH, POLAR_CONT_TILE_FUSED
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_cartft_calc,       only: cartft_calc
use mlxf_toy_polarft_cont_calc, only: polarft_cont_calc
use mlxf_oracle_polar_cont,     only: oracle_polar_cont, oracle_polar_cont_frame
use mlxf_polar_cont_fixture,    only: polar_cont_small_fixture, polar_cont_host_calcs, polar_cont_toy_terms, &
                                      polar_cont_measure_sections, polar_cont_measure_terms, polar_cont_device_calcs, &
                                      polar_cont_round_terms, polar_cont_single_entry, polar_cont_compare_terms, &
                                      polar_cont_recycled_round
use mlxf_test_reduce,           only: nan_max, nan_maxval
use mlxf_test_utils,            only: assert_true, assert_int, family_seeds, bits_equal, test_devices, device_name
use mlxf_test_fftw,             only: fftw_available
implicit none
private
public :: run_all_polarft_cont_calc_tests, run_all_polarft_cont_device_tests, run_all_polarft_cont_fused_tests

! the names of the solves and of the three measures
character(len=*), parameter :: SOLVE_NAMES(3) = [character(len=5) :: 'shift', 'joint', 'view']
character(len=*), parameter :: TERM_NAMES(3)  = [character(len=9) :: 'objective', 'gradient', 'matrix']
! the frame's closed forms against the oracle's series (double precision, a few roundings of order one)
real(real64),     parameter :: FRAME_TOL      = 1.e-13_real64

contains

    subroutine run_all_polarft_cont_calc_tests
        integer, allocatable :: seeds(:)
        integer              :: is
        write(*,'(a)') '**** running all polarft_cont_calc tests ****'
        call test_view_frame
        if( .not. fftw_available() )then
            call test_without_fftw
            write(*,'(a)') 'SKIP: the polar continuous fixtures need FFTW'
            return
        endif
        seeds = family_seeds()
        do is = 1, size(seeds)
            call test_sections(seeds(is))
        end do
        do is = 1, size(seeds)
            call test_terms(POLAR_CONT_SOLVES%shift, seeds(is))
            call test_terms(POLAR_CONT_SOLVES%joint, seeds(is))
            call test_terms(POLAR_CONT_SOLVES%view, seeds(is))
        end do
        call test_team
        call test_cache_rule
        call test_refusals
    end subroutine run_all_polarft_cont_calc_tests

    ! without FFTW the calculator still exists, but its continuous evaluators refuse their work buffers
    subroutine test_without_fftw
        type(polarft_calc)            :: pftc
        character(len=:), allocatable :: msg
        write(*,'(a)') 'test_without_fftw'
        call pftc%new(parameters(pftsz=4, box=8, l_mlx=.false.), 1, [1, 1], [1, 2])
        msg = pftc%message()
        call assert_true(len(msg) == 0, 'the host calculator is made without FFTW: '//msg)
        call pftc%new_grad_work()
        msg = pftc%message()
        call assert_true(index(msg, 'need FFTW') > 0, 'continuous evaluators without FFTW are refused: '//msg)
        call pftc%kill()
    end subroutine test_without_fftw

    ! every reference of the small fixture at zero tilt, at the tilts its particles were planted with and at an extra
    ! tilt of 0.1 rad: the section and its two tilt derivatives against the oracle's
    subroutine test_sections( seed )
        integer, intent(in) :: seed
        type(oracle_polar_cont)           :: prob
        type(polar_cont_fixture)          :: fx
        type(polarft_calc),       target  :: pftc
        type(cartft_calc),        target  :: cftc
        type(polarft_cont_calc)           :: cont
        real(real64)                      :: err(2)
        write(*,'(a,i0)') 'test_sections seed ', seed
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%view, seed)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        call polar_cont_measure_sections(fx, prob, cont, err)
        call judge('section', err(1), POLAR_CONT_SECT_ERR(1), seed)
        call judge('tilt derivatives', err(2), POLAR_CONT_SECT_ERR(2), seed)
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_sections

    ! every particle of the solve's small fixture at its evaluation points: the toy's objective, gradient and matrix
    ! against the oracle's
    subroutine test_terms( solve, seed )
        integer, intent(in) :: solve, seed
        type(oracle_polar_cont)           :: prob
        type(polar_cont_fixture)          :: fx
        type(polarft_calc),       target  :: pftc
        type(cartft_calc),        target  :: cftc
        type(polarft_cont_calc)           :: cont
        real(real64)                      :: err(3)
        integer                           :: q
        write(*,'(a,a,a,i0)') 'test_terms ', trim(SOLVE_NAMES(solve)), ' seed ', seed
        fx = polar_cont_small_fixture(prob, solve, seed)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        call polar_cont_measure_terms(fx, prob, pftc, cont, err)
        do q = 1, 3
            call judge(trim(SOLVE_NAMES(solve))//' '//trim(TERM_NAMES(q)), err(q), POLAR_CONT_TERM_ERR(q, solve), seed)
        end do
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_terms

    ! every evaluation of the three solves on seed 1's fixtures by a team of four threads (each with its own work and
    ! section cache) against the same evaluations on one thread, bit for bit. The team is set before the calculators
    ! are made, as SIMPLE's programs set theirs (the section caches are one per thread of the team at new), and the
    ! caller's team is restored after
    subroutine test_team
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc)             :: cont
        type(polar_cont_terms), allocatable :: one(:), team(:)
        integer                             :: solve, e, nbad, nthr0, ithr
        logical                             :: used(4)
        write(*,'(a)') 'test_team'
        nthr0 = 1
        !$ nthr0 = omp_get_max_threads()
        !$ call omp_set_num_threads(4)
        nbad = 0
        used = .false.
        do solve = POLAR_CONT_SOLVES%shift, POLAR_CONT_SOLVES%view
            fx = polar_cont_small_fixture(prob, solve, ELEM_SEED_CALIBRATION)
            call polar_cont_host_calcs(fx, 4, pftc, cftc, cont)
            allocate(one(fx%nptcls * POLAR_CONT_NPOINT), team(fx%nptcls * POLAR_CONT_NPOINT))
            do e = 1, size(one)
                call polar_cont_toy_terms(fx, e, pftc, cont, one(e))
            end do
            !$omp parallel do num_threads(4) default(shared) private(e, ithr) schedule(static, 1) proc_bind(close)
            do e = 1, size(team)
                ithr = 1
                !$ ithr = omp_get_thread_num() + 1
                used(min(ithr, 4)) = .true.
                call polar_cont_toy_terms(fx, e, pftc, cont, team(e))
            end do
            !$omp end parallel do
            do e = 1, size(one)
                if( .not. (bits_equal(one(e)%f, team(e)%f) .and. all(bits_equal(one(e)%g, team(e)%g)) .and. &
                    &all(bits_equal(one(e)%c, team(e)%c))) ) nbad = nbad + 1
            end do
            deallocate(one, team)
            call cont%kill()
            call pftc%kill()
            call cftc%kill()
            call prob%kill()
        end do
        !$ call omp_set_num_threads(nthr0)
        call assert_int(0, nbad, 'a team of four evaluates every solve''s terms as one thread does, bit for bit')
        !$ call assert_true(all(used), 'the team of the bit-for-bit comparison had four threads')
    end subroutine test_team

    ! a section is cut once per drawn reference and tilts: the same tilts again reuse it, a change of either tilt cuts
    ! it again (and reads the new tilts), a new drawn reference empties the cache; the counters say so
    subroutine test_cache_rule
        type(oracle_polar_cont)           :: prob
        type(polar_cont_fixture)          :: fx
        type(polarft_calc),       target  :: pftc
        type(cartft_calc),        target  :: cftc
        type(polarft_cont_calc)           :: cont
        complex(real32), allocatable      :: sect(:,:), dsect(:,:,:)
        complex(real64), allocatable      :: s(:,:), ds(:,:,:)
        real(real64)                      :: w0(2), w1(2)
        integer(int64)                    :: nsolves, nsections, nevals
        write(*,'(a)') 'test_cache_rule'
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%view, ELEM_SEED_CALIBRATION)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        allocate(sect(fx%pftsz, fx%kfromto(2) - fx%kfromto(1) + 1), dsect(fx%pftsz, fx%kfromto(2) - fx%kfromto(1) + 1, 2))
        allocate(s, mold=cmplx(sect, kind=real64))
        allocate(ds, mold=cmplx(dsect, kind=real64))
        w0 = [0.04_real64, -0.06_real64]
        w1 = [w0(1), w0(2) + 0.05_real64]
        call cont%set_view_ref(1, fx%half(1) == 1, fx%rref(:, :, fx%iref(1)))
        call prob%set_view(fx%rref(:, :, fx%iref(1)))
        call cont%cut_section(1, w0, sect, dsect)
        call cont%cut_section(1, w0, sect, dsect)
        call cont%get_counts(nsolves, nsections, nevals)
        call assert_true(nsolves == 1_int64 .and. nsections == 1_int64 .and. nevals == 0_int64, &
            &'the same tilts twice cut one section for one drawn reference')
        call cont%cut_section(1, w1, sect, dsect)
        call cont%get_counts(nsolves, nsections, nevals)
        call assert_true(nsections == 2_int64, 'a change of a tilt cuts the section again')
        call prob%section(w1, s, ds)
        call assert_true(nan_maxval(abs(cmplx(sect, kind=real64) - s)) <= 10._real64 * POLAR_CONT_CEIL_SMALL * &
            &nan_maxval(abs(s)), 'the section after a change of tilt is the section at the new tilts')
        call cont%cut_section(1, w0, sect, dsect)
        call cont%get_counts(nsolves, nsections, nevals)
        call assert_true(nsections == 3_int64, 'a return to the earlier tilts cuts the section again')
        call cont%set_view_ref(1, fx%half(1) == 1, fx%rref(:, :, fx%iref(1)))
        call cont%cut_section(1, w0, sect, dsect)
        call cont%get_counts(nsolves, nsections, nevals)
        call assert_true(nsolves == 2_int64 .and. nsections == 4_int64, &
            &'a drawn reference set again empties the cache: the same tilts are cut again')
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_cache_rule

    ! the frame by the closed forms (and their Taylor forms below 1e-4 rad) against the oracle's power series
    subroutine test_view_frame
        real(real64), parameter :: OMEGAS(2, 5) = reshape([0._real64, 0._real64, 3.e-5_real64, -6.e-5_real64, &
            0.06_real64, 0.02_real64, -0.12_real64, 0.09_real64, 0.7_real64, -0.4_real64], [2, 5])
        type(polarft_cont_calc) :: cont
        real(real64)            :: r(3, 3), f(3, 3), v(3, 2), worst
        integer                 :: j
        write(*,'(a)') 'test_view_frame'
        r = reshape([0.36_real64, 0.48_real64, -0.8_real64, -0.8_real64, 0.6_real64, 0._real64, 0.48_real64, &
            &0.64_real64, 0.6_real64], [3, 3])
        worst = 0._real64
        do j = 1, size(OMEGAS, 2)
            call oracle_polar_cont_frame(r, OMEGAS(:, j), f, v)
            worst = nan_max(worst, nan_maxval(abs(cont%view_frame(r, OMEGAS(:, j)) - f)))
        end do
        write(*,'(a,es10.3)') '    largest frame difference from the series ', worst
        call assert_true(worst <= FRAME_TOL, 'view_frame is exp([w]x) R_ref by the closed forms, the Taylor forms '// &
            &'included')
    end subroutine test_view_frame

    ! a query before a drawn reference, one of the other half and one of an absent reference are refused with NaN and a
    ! message; new is refused when the shells pass the Cartesian references' Nyquist shell
    subroutine test_refusals
        type(oracle_polar_cont)           :: prob
        type(polar_cont_fixture)          :: fx
        type(polarft_calc),       target  :: pftc, wide
        type(cartft_calc),        target  :: cftc, empty
        type(polarft_cont_calc)           :: cont
        type(parameters)                  :: params
        complex(real32), allocatable      :: sect(:,:), dsect(:,:,:)
        character(len=:), allocatable     :: msg
        write(*,'(a)') 'test_refusals'
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%view, ELEM_SEED_CALIBRATION)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        allocate(sect(fx%pftsz, fx%kfromto(2) - fx%kfromto(1) + 1), dsect(fx%pftsz, fx%kfromto(2) - fx%kfromto(1) + 1, 2))
        call cont%cut_section(1, [0._real64, 0._real64], sect, dsect)
        msg = cont%message()
        call assert_true(any(ieee_is_nan(real(sect))) .and. index(msg, 'no drawn reference') > 0, &
            &'a query before set_view_ref is refused: '//msg)
        call cont%set_view_ref(1, fx%half(1) /= 1, fx%rref(:, :, 1))
        call cont%cut_section(1, [0._real64, 0._real64], sect, dsect)
        msg = cont%message()
        call assert_true(any(ieee_is_nan(real(sect))) .and. index(msg, 'different halves') > 0, &
            &'a query of the other half is refused: '//msg)
        call cont%set_view_ref(2, fx%half(1) == 1, fx%rref(:, :, 1))
        call cont%cut_section(1, [0._real64, 0._real64], sect, dsect)
        msg = cont%message()
        call assert_true(any(ieee_is_nan(real(sect))) .and. index(msg, 'reference is absent') > 0, &
            &'a query of an absent reference is refused: '//msg)
        call cont%set_view_ref(1, fx%half(1) == 1, fx%rref(:, :, 1))
        call cont%cut_section(1, [0._real64, 0._real64], sect, dsect)
        msg = cont%message()
        call assert_true(.not. any(ieee_is_nan(real(sect))) .and. len(msg) == 0, &
            &'a valid query after the refusals is answered')
        params = host_params(fx)
        call wide%new(params, 1, [1, 1], [fx%kfromto(1), fx%box / 2 + 1])
        call cont%new(wide, cftc)
        msg = cont%message()
        call assert_true(index(msg, 'beyond the Cartesian references') > 0, &
            &'new is refused for shells beyond the references: '//msg)
        call empty%new(1, fx%box, 1, params)
        call cont%new(pftc, empty)
        call cont%set_view_ref(1, fx%half(1) == 1, fx%rref(:, :, 1))
        call cont%cut_section(1, [0._real64, 0._real64], sect, dsect)
        msg = cont%message()
        call assert_true(any(ieee_is_nan(real(sect))) .and. index(msg, 'reference is absent') > 0, &
            &'a calculator without references is refused: '//msg)
        call cont%kill()
        call wide%kill()
        call empty%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_refusals

    ! the device route of the continuous evaluations on every device: the sections and their tilt derivatives and the
    ! three solves' terms of the small fixtures against the oracle (the measures frozen on seed 1, judged on seeds 2
    ! and 3 at twice them), a round's entries alone against the same entries in the round and twice, and the refusals
    subroutine run_all_polarft_cont_device_tests
        integer, allocatable :: devs(:), seeds(:)
        integer              :: id, is, original, solve
        write(*,'(a)') '**** running all polarft_cont_device tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous device fixtures need FFTW'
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
                call test_device_sections(seeds(is))
            end do
            do is = 1, size(seeds)
                call test_device_terms(POLAR_CONT_SOLVES%shift, seeds(is))
                call test_device_terms(POLAR_CONT_SOLVES%joint, seeds(is))
                call test_device_terms(POLAR_CONT_SOLVES%view, seeds(is))
            end do
            call test_device_batches
            do solve = POLAR_CONT_SOLVES%shift, POLAR_CONT_SOLVES%view
                call test_device_edge(solve, .false.)
            end do
            call test_device_refusals
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_polarft_cont_device_tests

    ! the section and its tilt derivatives cut on the device for the small fixture's references at its tilts
    subroutine test_device_sections( seed, fused )
        integer, intent(in)           :: seed
        logical, optional, intent(in) :: fused
        type(oracle_polar_cont)           :: prob
        type(polar_cont_fixture)          :: fx
        type(polarft_calc),       target  :: pftc
        type(cartft_calc),        target  :: cftc
        type(polarft_cont_calc)           :: cont
        type(polar_cont_round)            :: rnd
        real(real64)                      :: err(2)
        character(len=:), allocatable     :: tag
        tag = 'device '
        if( present(fused) )then
            rnd%fused = fused
            if( fused ) tag = 'fused '
        endif
        write(*,'(a,i0)') 'test_device_sections seed ', seed
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%view, seed)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        call polar_cont_measure_sections(fx, prob, cont, err, rnd)
        call judge(tag//'section', err(1), POLAR_CONT_DEV_SECT_ERR(1), seed, POLAR_CONT_DEV_FACTOR)
        call judge(tag//'tilt derivatives', err(2), POLAR_CONT_DEV_SECT_ERR(2), seed, POLAR_CONT_DEV_FACTOR)
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_device_sections

    ! the solve's objective, gradient and matrix at every evaluation point as one device round
    subroutine test_device_terms( solve, seed, fused )
        integer, intent(in)           :: solve, seed
        logical, optional, intent(in) :: fused
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc)             :: cont
        type(polar_cont_round)              :: rnd
        type(polar_cont_terms), allocatable :: td(:)
        real(real64)                        :: err(3)
        integer                             :: q
        character(len=:), allocatable       :: tag
        tag = 'device '
        if( present(fused) )then
            rnd%fused = fused
            if( fused ) tag = 'fused '
        endif
        write(*,'(a,a,a,i0)') 'test_device_terms ', trim(SOLVE_NAMES(solve)), ' seed ', seed
        fx = polar_cont_small_fixture(prob, solve, seed)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        call polar_cont_round_terms(fx, pftc, cont, rnd, td)
        call polar_cont_compare_terms(fx, prob, td, err)
        if( rnd%fused .and. solve /= POLAR_CONT_SOLVES%joint ) call assert_true(rnd%used, 'the fused form ran')
        do q = 1, 3
            call judge(tag//trim(SOLVE_NAMES(solve))//' '//trim(TERM_NAMES(q)), err(q), &
                &POLAR_CONT_DEV_TERM_ERR(q, solve), seed, POLAR_CONT_DEV_FACTOR)
        end do
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_device_terms

    ! a round twice gives the same bits; each entry alone in a round gives the bits it has among the others; a round
    ! without the matrix gives the objective and gradient of the round with it
    subroutine test_device_batches( fused )
        logical, optional, intent(in) :: fused
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc)             :: cont
        type(polar_cont_round)              :: rnd, one, nomat
        type(polar_cont_terms), allocatable :: all1(:), all2(:), alone(:)
        integer                             :: solve, e, n, nbad(3)
        write(*,'(a)') 'test_device_batches'
        nbad = 0
        if( present(fused) ) rnd%fused = fused
        do solve = POLAR_CONT_SOLVES%shift, POLAR_CONT_SOLVES%view
            fx = polar_cont_small_fixture(prob, solve, ELEM_SEED_CALIBRATION)
            call polar_cont_device_calcs(fx, pftc, cftc, cont)
            call polar_cont_round_terms(fx, pftc, cont, rnd, all1)
            call polar_cont_round_terms(fx, pftc, cont, rnd, all2)
            n = size(all1)
            do e = 1, n
                if( .not. same_terms(all1(e), all2(e)) ) nbad(1) = nbad(1) + 1
            end do
            allocate(alone(n))
            do e = 1, n
                call polar_cont_single_entry(rnd, e, one)
                if( solve == POLAR_CONT_SOLVES%view )then
                    call cont%eval_batch(one)
                else
                    call pftc%eval_round(one)
                endif
                alone(e)%f = one%f(1)
                alone(e)%g = one%g(:, 1)
                alone(e)%c = one%c(:, :, 1)
                if( .not. same_terms(all1(e), alone(e)) ) nbad(2) = nbad(2) + 1
            end do
            deallocate(alone)
            call polar_cont_single_entry(rnd, 1, nomat)
            nomat%want_curv = .false.
            if( solve == POLAR_CONT_SOLVES%view )then
                call cont%eval_batch(nomat)
            else
                call pftc%eval_round(nomat)
            endif
            if( .not. (bits_equal(nomat%f(1), all1(1)%f) .and. all(bits_equal(nomat%g(:, 1), all1(1)%g))) ) nbad(3) = nbad(3) + 1
            call cont%kill()
            call pftc%kill()
            call cftc%kill()
            call prob%kill()
        end do
        call assert_int(0, nbad(1), 'a device round twice gives the same bits')
        call assert_int(0, nbad(2), 'an entry alone in a round gives the bits it has in the round')
        call assert_int(0, nbad(3), 'a round without the matrix gives the objective and gradient of the round with it')
    end subroutine test_device_batches

    ! a round of twice the form's tile and three entries (the fixture's particles taken again) crosses the edge of a
    ! tile twice and ends in a padded one: each entry gives the bits it has alone in a round
    subroutine test_device_edge( solve, fused )
        integer, intent(in) :: solve
        logical, intent(in) :: fused
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc)             :: cont
        type(polar_cont_round)              :: rnd, one
        type(polar_cont_terms)              :: alone, inround
        integer                             :: e, n, nbad
        n = 3 + 2 * merge(POLAR_CONT_TILE_FUSED(solve), POLAR_CONT_TILE_GRAPH(solve), fused)
        write(*,'(a,i0)') 'test_device_edge solve=', solve
        fx = polar_cont_small_fixture(prob, solve, ELEM_SEED_CALIBRATION)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        rnd%fused = fused
        call polar_cont_recycled_round(fx, n, rnd)
        call eval_any(pftc, cont, rnd)
        nbad = 0
        do e = 1, n
            call polar_cont_single_entry(rnd, e, one)
            call eval_any(pftc, cont, one)
            alone%f = one%f(1)
            alone%g = one%g(:, 1)
            alone%c = one%c(:, :, 1)
            inround%f = rnd%f(e)
            inround%g = rnd%g(:, e)
            inround%c = rnd%c(:, :, e)
            if( .not. same_terms(inround, alone) ) nbad = nbad + 1
        end do
        call assert_int(0, nbad, 'a round of twice a tile and three entries gives each entry the bits it has alone')
        if( fused ) call assert_true(rnd%used, 'the round of the edge check ran the fused form')
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine test_device_edge

    ! one round on the device by the evaluation its solve has
    subroutine eval_any( pftc, cont, rnd )
        type(polarft_calc),      intent(inout) :: pftc
        type(polarft_cont_calc), intent(inout) :: cont
        type(polar_cont_round),  intent(inout) :: rnd
        if( rnd%solve == POLAR_CONT_SOLVES%view )then
            call cont%eval_batch(rnd)
        else
            call pftc%eval_round(rnd)
        endif
    end subroutine eval_any

    ! the fused forms (the view's cut, the shift's evaluation) on the GPU: the sections and the terms of the small
    ! fixtures against the oracle at the device's frozen values, a round twice, alone and in the round bit for bit, and the
    ! fallback to the graph (a kernel source MLX refuses, and the CPU device) with the graph's bits
    subroutine run_all_polarft_cont_fused_tests
        integer, allocatable :: devs(:), seeds(:)
        integer              :: is, original
        write(*,'(a)') '**** running all polarft_cont_fused tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') 'SKIP: the polar continuous fused fixtures need FFTW'
            return
        endif
        call test_devices(devs)
        if( .not. any(devs == MLX_DEVICES%gpu) ) return
        seeds    = family_seeds()
        original = mlx_default_device()
        call mlx_set_default_device(MLX_DEVICES%gpu)
        write(*,'(a)') '  on the GPU'
        do is = 1, size(seeds)
            call test_device_sections(seeds(is), .true.)
            call test_device_terms(POLAR_CONT_SOLVES%shift, seeds(is), .true.)
            call test_device_terms(POLAR_CONT_SOLVES%view, seeds(is), .true.)
        end do
        call test_device_batches(.true.)
        call test_device_edge(POLAR_CONT_SOLVES%shift, .true.)
        call test_device_edge(POLAR_CONT_SOLVES%view, .true.)
        call test_fused_fallback
        call mlx_set_default_device(original)
    end subroutine run_all_polarft_cont_fused_tests

    ! a fused round with a source MLX refuses, and on the CPU device, runs the graph form and gives its bits
    subroutine test_fused_fallback
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc
        type(cartft_calc),          target  :: cftc
        type(polarft_cont_calc)             :: cont
        type(polar_cont_round)              :: graph, forced
        type(polar_cont_terms), allocatable :: tg(:), tf(:)
        integer                             :: solve, e, nbad, nused, original
        write(*,'(a)') 'test_fused_fallback'
        nbad     = 0
        nused    = 0
        original = mlx_default_device()
        do solve = POLAR_CONT_SOLVES%shift, POLAR_CONT_SOLVES%view, POLAR_CONT_SOLVES%view - POLAR_CONT_SOLVES%shift
            fx = polar_cont_small_fixture(prob, solve, ELEM_SEED_CALIBRATION)
            call polar_cont_device_calcs(fx, pftc, cftc, cont)
            call polar_cont_round_terms(fx, pftc, cont, graph, tg)
            forced%fused  = .true.
            forced%refuse = .true.
            call polar_cont_round_terms(fx, pftc, cont, forced, tf)
            if( forced%used ) nused = nused + 1
            do e = 1, size(tg)
                if( .not. same_terms(tg(e), tf(e)) ) nbad = nbad + 1
            end do
            call mlx_set_default_device(MLX_DEVICES%cpu)
            forced%refuse = .false.
            call polar_cont_round_terms(fx, pftc, cont, forced, tf)
            if( forced%used ) nused = nused + 1
            call mlx_set_default_device(original)
            call cont%kill()
            call pftc%kill()
            call cftc%kill()
            call prob%kill()
        end do
        call assert_int(0, nused, 'a refused source and the CPU device leave the fused form unused')
        call assert_int(0, nbad, 'a refused source gives the graph form''s bits')
    end subroutine test_fused_fallback

    ! a round on the host backend, on a calculator without the evaluations' work, and a view round on a Cartesian
    ! calculator whose references are on the host are refused with a message and NaN
    subroutine test_device_refusals
        type(oracle_polar_cont)             :: prob
        type(polar_cont_fixture)            :: fx
        type(polarft_calc),         target  :: pftc, hostc, bare
        type(cartft_calc),          target  :: cftc, hcftc
        type(polarft_cont_calc)             :: cont, hcont
        type(polar_cont_round)              :: rnd
        type(polar_cont_terms), allocatable :: t(:)
        type(parameters)                    :: params
        character(len=:), allocatable       :: msg
        write(*,'(a)') 'test_device_refusals'
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%joint, ELEM_SEED_CALIBRATION)
        call polar_cont_host_calcs(fx, 1, hostc, hcftc, hcont)
        call polar_cont_round_terms(fx, hostc, hcont, rnd, t)
        msg = hostc%message()
        call assert_true(all(ieee_is_nan(t(:)%f)) .and. index(msg, 'host backend') > 0, &
            &'a round on the host backend is refused: '//msg)
        call hcont%kill()
        call hostc%kill()
        params%pftsz     = fx%pftsz
        params%box       = fx%box
        params%nthr      = 1
        params%l_mlx     = .true.
        params%l_fft     = .true.
        params%cc_objfun = OBJFUN_EUCLID
        call bare%new(params, fx%nrefs, [1, fx%nptcls], fx%kfromto)
        call polar_cont_round_terms(fx, bare, hcont, rnd, t)
        msg = bare%message()
        call assert_true(all(ieee_is_nan(t(:)%f)) .and. len(msg) > 0, &
            &'a round on a calculator without the evaluations'' work is refused: '//msg)
        call bare%kill()
        call prob%kill()
        fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%view, ELEM_SEED_CALIBRATION)
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        call polar_cont_round_terms(fx, pftc, cont, rnd, t)
        msg = cont%message()
        call assert_true(all(ieee_is_nan(t(:)%f)) .and. index(msg, 'not on the device') > 0, &
            &'a view round on references on the host is refused: '//msg)
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call hcftc%kill()
        call prob%kill()
    end subroutine test_device_refusals

    ! ---- helpers ---------------------------------------------------------------------------------------------------

    ! the host backend's parameters of fx, one thread
    function host_params( fx ) result(params)
        type(polar_cont_fixture), intent(in) :: fx
        type(parameters) :: params
        params%pftsz     = fx%pftsz
        params%box       = fx%box
        params%nthr      = 1
        params%l_mlx     = .false.
        params%cc_objfun = OBJFUN_EUCLID
    end function host_params

    ! two evaluations' terms bit for bit
    function same_terms( a, b ) result(same)
        type(polar_cont_terms), intent(in) :: a, b
        logical :: same
        same = bits_equal(a%f, b%f) .and. all(bits_equal(a%g, b%g)) .and. all(bits_equal(a%c, b%c))
    end function same_terms

    ! a measure printed; on seed 1 held to the small fixture's ceiling, on the judged seeds to POLAR_ROW_FACTOR times
    ! its frozen value (none before it is frozen)
    subroutine judge( label, err, frozen, seed, factor )
        character(len=*), intent(in)           :: label
        real(real64),     intent(in)           :: err, frozen
        integer,          intent(in)           :: seed
        real(real64),     optional, intent(in) :: factor
        character(len=200) :: line
        real(real64)       :: f
        f = POLAR_ROW_FACTOR
        if( present(factor) ) f = factor
        write(line,'(a,i0,a,es16.9)') '    calibrate polarft_cont_calc '//label//' seed ', seed, ': error ', err
        write(*,'(a)') trim(line)
        if( seed == ELEM_SEED_CALIBRATION ) call assert_true(err <= POLAR_CONT_CEIL_SMALL, &
            &'polarft_cont_calc '//label//' on seed 1 below its ceiling')
        write(line,'(a,f0.1,a)') 'polarft_cont_calc '//label//' within ', f, ' times its frozen tolerance'
        if( frozen > 0._real64 ) call assert_true(err <= f * frozen, trim(line))
    end subroutine judge

end module mlxf_toy_polarft_cont_calc_tester
