!@descr: seeded fixtures of the polar continuous solve (test only), built through the oracles' public interfaces
! A fixture is the pose fixture's volume of the same seed, references drawn uniformly on the sphere with their bank
! rings (the sections at zero tilt), noise variances by shell and half, and noise-free particles: a seeded CTF modulus
! even in (h, k) times the in-frame model at a planted pose (shifts within half the shift bound, a grid rotation plus
! a quarter cell for the joint and view solves, tilts within half the tilt bound for the view solve). Values are
! computed in double precision and rounded once; the oracle problem is returned for judging. The host calculators of a
! fixture, its evaluation points and the measures of the host's sections and terms against the oracle are here too.
module mlxf_polar_cont_fixture
use, intrinsic :: iso_fortran_env, only: real32, real64
use mlxf_test_defs,             only: OBJFUN_EUCLID, POLAR_CONT_SOLVES, POLAR_CONT_TRS, POLAR_CONT_TILT_BOUND, &
                                      POLAR_CONT_SEED_BASE, POLAR_CONT_NPOINT, polar_cont_fixture, cartft_fixture, &
                                      parameters, polar_cont_terms, polar_cont_round
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_cartft_calc,       only: cartft_calc
use mlxf_toy_polarft_cont_calc, only: polarft_cont_calc
use mlxf_cartft_fixture,        only: cartft_terms_fixture, cartft_middle_fixture, cartft_bench_fixture
use mlxf_oracle_pose,           only: oracle_pose_problem, oracle_pose_euler
use mlxf_oracle_polar_cont,     only: oracle_polar_cont
use mlxf_test_reduce,           only: nan_max, nan_maxval
use mlxf_test_utils,            only: assert_true
use mlxf_test_random,           only: set_fixed_seed, seeded_random
implicit none

public :: polar_cont_small_fixture, polar_cont_middle_fixture, polar_cont_bench_fixture, polar_cont_oracle_particle, &
          polar_cont_host_calcs, polar_cont_device_calcs, polar_cont_point, polar_cont_toy_terms, &
          polar_cont_oracle_terms, polar_cont_round_terms, polar_cont_single_entry, polar_cont_recycled_round, polar_cont_compare_terms, &
          polar_cont_measure_sections, polar_cont_measure_terms
private

real(real64), parameter :: PI             = acos(-1._real64)
! the sizes: box, half ring, first and last shell, references, particles
integer,      parameter :: SMALL(6)       = [16, 16, 2, 6, 8, 8]
integer,      parameter :: MIDDLE(6)      = [64, 72, 2, 25, 64, 16]
integer,      parameter :: BENCH(6)       = [160, 182, 2, 62, 1000, 64]
! the planted rotation's offset from its grid rotation in the joint and view solves (cells)
real(real64), parameter :: PLANT_FRACTION = 0.25_real64
! the tilt (rad) of each particle's extra section, in a direction that turns with the particle
real(real64), parameter :: EXTRA_TILT     = 0.1_real64

! the evaluation points about a planted pose (shift x, shift y, rotation index, tilt x, tilt y): the pose and two
! displacements; the shift solve takes the grid rotation of the pose and the next ones instead
real(real64), parameter :: DISPLACE(5, POLAR_CONT_NPOINT) = reshape([0._real64, 0._real64, 0._real64, 0._real64, &
    0._real64, 0.6_real64, -0.45_real64, 0.7_real64, 0.03_real64, -0.025_real64, -0.8_real64, 0.5_real64, &
    -1.3_real64, -0.04_real64, 0.05_real64], [5, POLAR_CONT_NPOINT])

! per solve (POLAR_CONT_SOLVES) its variables
integer, parameter :: NVARS(3) = [2, 3, 5]

contains

    ! the small fixture of solve (POLAR_CONT_SOLVES), seed seed: box 16, 16 samples a half ring, shells 2 to 6, eight
    ! references and eight particles
    function polar_cont_small_fixture( prob, solve, seed ) result(fx)
        type(oracle_polar_cont), intent(inout) :: prob
        integer,                 intent(in)    :: solve, seed
        type(polar_cont_fixture)  :: fx
        type(oracle_pose_problem) :: pose
        type(cartft_fixture)      :: pf
        pf = cartft_terms_fixture(pose, OBJFUN_EUCLID, seed)
        call pose%kill()
        call build(fx, prob, SMALL, [solve, seed], pf%vol)
    end function polar_cont_small_fixture

    ! the middle fixture of solve, seed seed: box 64, 72 samples a half ring, shells 2 to 25, 64 references and 16
    ! particles
    function polar_cont_middle_fixture( prob, solve, seed ) result(fx)
        type(oracle_polar_cont), intent(inout) :: prob
        integer,                 intent(in)    :: solve, seed
        type(polar_cont_fixture)  :: fx
        type(oracle_pose_problem) :: pose
        type(cartft_fixture)      :: pf
        pf = cartft_middle_fixture(pose, OBJFUN_EUCLID, seed)
        call pose%kill()
        call build(fx, prob, MIDDLE, [solve, seed], pf%vol)
    end function polar_cont_middle_fixture

    ! the bench fixture of solve, seed seed: box 160, 182 samples a half ring, shells 2 to 62, 1,000 references and 64
    ! particles (the timings' fixture; its oracle transforms a 320-cube)
    function polar_cont_bench_fixture( prob, solve, seed ) result(fx)
        type(oracle_polar_cont), intent(inout) :: prob
        integer,                 intent(in)    :: solve, seed
        type(polar_cont_fixture)  :: fx
        type(oracle_pose_problem) :: pose
        type(cartft_fixture)      :: pf
        pf = cartft_bench_fixture(pose, OBJFUN_EUCLID, seed)
        call pose%kill()
        call build(fx, prob, BENCH, [solve, seed], pf%vol)
    end function polar_cont_bench_fixture

    ! the oracle problem on particle i of fx: its reference's rotation and bank ring, its half ring, CTF modulus and
    ! the noise variances of its half, all widened from the fixture's single precision
    subroutine polar_cont_oracle_particle( fx, prob, i )
        type(polar_cont_fixture), intent(in)    :: fx
        type(oracle_polar_cont),  intent(inout) :: prob
        integer,                  intent(in)    :: i
        call prob%set_view(fx%rref(:, :, fx%iref(i)))
        call prob%set_ring(cmplx(fx%rings(:, :, fx%iref(i)), kind=real64))
        call prob%set_particle(cmplx(fx%ptcls(:, :, i), kind=real64), real(fx%ctf(:, :, i), real64), &
            &real(fx%sigma2(:, fx%half(i)), real64))
    end subroutine polar_cont_oracle_particle

    ! the host backends of fx for the evaluators with a team of nthr: polarft_calc with its evaluators' work, FFTW's
    ! memoization, the weights, the references (both halves the bank ring), the particles and their memos; cartft_calc
    ! with the volume as both halves of state 1; polarft_cont_calc on the two (its caches the team at the call)
    subroutine polar_cont_host_calcs( fx, nthr, pftc, cftc, cont )
        type(polar_cont_fixture), intent(in)            :: fx
        integer,                  intent(in)            :: nthr
        type(polarft_calc),       target, intent(inout) :: pftc
        type(cartft_calc),        target, intent(inout) :: cftc
        type(polarft_cont_calc),  intent(inout)         :: cont
        type(parameters) :: params
        params%nthr  = nthr
        params%l_mlx = .false.
        call make_calcs(fx, params, pftc, cftc, cont)
    end subroutine polar_cont_host_calcs

    ! the same on the default device: polarft_calc and cartft_calc on the MLX backend (their references and the
    ! evaluations' resident data on the device), polarft_cont_calc on the two
    subroutine polar_cont_device_calcs( fx, pftc, cftc, cont )
        type(polar_cont_fixture), intent(in)            :: fx
        type(polarft_calc),       target, intent(inout) :: pftc
        type(cartft_calc),        target, intent(inout) :: cftc
        type(polarft_cont_calc),  intent(inout)         :: cont
        type(parameters) :: params
        params%nthr  = 1
        params%l_mlx = .true.
        call make_calcs(fx, params, pftc, cftc, cont)
    end subroutine polar_cont_device_calcs

    ! the calculators of fx on the backend of params
    subroutine make_calcs( fx, params, pftc, cftc, cont )
        type(polar_cont_fixture), intent(in)            :: fx
        type(parameters),         intent(inout)         :: params
        type(polarft_calc),       target, intent(inout) :: pftc
        type(cartft_calc),        target, intent(inout) :: cftc
        type(polarft_cont_calc),  intent(inout)         :: cont
        character(len=:), allocatable :: msg
        real(real64)                  :: wk8(fx%kfromto(2) - fx%kfromto(1) + 1, 2)
        integer                       :: i, r, k, h
        params%pftsz     = fx%pftsz
        params%box       = fx%box
        params%l_fft     = .true.
        params%cc_objfun = OBJFUN_EUCLID
        call pftc%new(params, fx%nrefs, [1, fx%nptcls], fx%kfromto)
        call pftc%new_grad_work()
        msg = pftc%message()
        do h = 1, 2
            do k = fx%kfromto(1), fx%kfromto(2)
                wk8(k - fx%kfromto(1) + 1, h) = real(k, real64) / real(fx%sigma2(k, h), real64)
            end do
        end do
        call pftc%set_sigma2_weights(wk8)
        do h = 1, 2
            do r = 1, fx%nrefs
                call pftc%set_ref_pft(r, cmplx(fx%rings(:, :, r), kind=real64), h == 1)
            end do
        end do
        do i = 1, fx%nptcls
            call pftc%set_eo(i, fx%half(i) == 1)
            call pftc%set_ptcl_ctfmat(i, fx%ctf(:, :, i))
            call pftc%set_ptcl_pft(i, fx%ptcls(:, :, i))
        end do
        call pftc%memoize_refs()
        call pftc%memoize_ptcls()
        msg = msg//pftc%message()
        call cftc%new(1, fx%box, 1, params)
        call cftc%set_ref(1, .true., fx%vol)
        call cftc%set_ref(1, .false., fx%vol)
        call cont%new(pftc, cftc)
        msg = msg//cftc%message()
        msg = msg//cont%message()
        call assert_true(len(msg) == 0, 'the calculators of the polar continuous fixture are made: '//msg)
    end subroutine make_calcs

    ! evaluation entry e of fx (particle (e - 1) / POLAR_CONT_NPOINT + 1, point j): the planted pose displaced; the shift
    ! solve's rotation is the planted grid rotation and the next ones, its tilts zero
    function polar_cont_point( fx, e ) result(x)
        type(polar_cont_fixture), intent(in) :: fx
        integer,                  intent(in) :: e
        real(real64) :: x(5)
        integer      :: i, j
        i = (e - 1) / POLAR_CONT_NPOINT + 1
        j = mod(e - 1, POLAR_CONT_NPOINT) + 1
        x = fx%planted(:, i) + DISPLACE(:, j)
        if( fx%solve == POLAR_CONT_SOLVES%shift ) x(3) = real(1 + modulo(nint(fx%planted(3, i)) + j - 2, &
            &2 * fx%pftsz), real64)
    end function polar_cont_point

    ! the toy's terms of fx's solve at entry e: the shift search on its reference at the grid rotation, the joint
    ! evaluation and its matrix on its reference, or the view evaluation through the sections
    subroutine polar_cont_toy_terms( fx, e, pftc, cont, t )
        type(polar_cont_fixture), intent(in)    :: fx
        integer,                  intent(in)    :: e
        type(polarft_calc),       intent(inout) :: pftc
        type(polarft_cont_calc),  intent(inout) :: cont
        type(polar_cont_terms),   intent(out)   :: t
        real(real64) :: x(5)
        integer      :: i
        i = (e - 1) / POLAR_CONT_NPOINT + 1
        x = polar_cont_point(fx, e)
        select case( fx%solve )
            case( POLAR_CONT_SOLVES%shift )
                call pftc%load_ref_aln_8(fx%iref(i), i)
                call pftc%gen_shift_curv_for_rot_8_aln(fx%iref(i), i, x(1:2), nint(x(3)), t%f, t%g(1:2), t%c(1:2, 1:2))
            case( POLAR_CONT_SOLVES%joint )
                call pftc%load_ref_joint_curv_8(fx%iref(i), i)
                call pftc%gen_raw_euclid_grad_at_angle(fx%iref(i), i, x(1:2), x(3), t%f, t%g(1:3))
                call pftc%gen_joint_curv_at_angle(fx%iref(i), i, x(1:2), x(3), t%c(1:3, 1:3))
            case default
                call cont%set_view_ref(1, fx%half(i) == 1, fx%rref(:, :, fx%iref(i)))
                call cont%eval(i, x, t%f, t%g, t%c)
        end select
    end subroutine polar_cont_toy_terms

    ! every evaluation point of fx's solve (entry e as polar_cont_point) as one round on the device: the toy's terms
    ! per entry, the view's sections kept in rnd when asked (rnd%keep_sect)
    subroutine polar_cont_round_terms( fx, pftc, cont, rnd, t )
        type(polar_cont_fixture), intent(in)               :: fx
        type(polarft_calc),       intent(inout)            :: pftc
        type(polarft_cont_calc),  intent(inout)            :: cont
        type(polar_cont_round),   intent(inout)            :: rnd
        type(polar_cont_terms),   allocatable, intent(out) :: t(:)
        integer :: e, n, i
        n = fx%nptcls * POLAR_CONT_NPOINT
        rnd%solve = fx%solve
        if( allocated(rnd%iptcl) ) deallocate(rnd%iptcl, rnd%iref, rnd%irot, rnd%x)
        allocate(rnd%iptcl(n), rnd%iref(n), rnd%irot(n), rnd%x(5, n))
        if( fx%solve == POLAR_CONT_SOLVES%view )then
            if( allocated(rnd%rref) ) deallocate(rnd%rref)
            allocate(rnd%rref(3, 3, n))
        endif
        do e = 1, n
            i = (e - 1) / POLAR_CONT_NPOINT + 1
            rnd%x(:, e)  = polar_cont_point(fx, e)
            rnd%iptcl(e) = i
            rnd%iref(e)  = fx%iref(i)
            rnd%irot(e)  = nint(rnd%x(3, e))
            if( fx%solve == POLAR_CONT_SOLVES%view ) rnd%rref(:, :, e) = fx%rref(:, :, fx%iref(i))
        end do
        if( fx%solve == POLAR_CONT_SOLVES%view )then
            call cont%eval_batch(rnd)
        else
            call pftc%eval_round(rnd)
        endif
        allocate(t(n))
        do e = 1, n
            t(e)%f = rnd%f(e)
            t(e)%g = rnd%g(:, e)
            t(e)%c = rnd%c(:, :, e)
        end do
    end subroutine polar_cont_round_terms

    ! a round of n entries of fx's solve (not evaluated): the evaluation points of fx in order, taken again from the
    ! first when n is more than they are, so a round can be longer than the fixture's particles
    subroutine polar_cont_recycled_round( fx, n, rnd )
        type(polar_cont_fixture), intent(in)    :: fx
        integer,                  intent(in)    :: n
        type(polar_cont_round),   intent(inout) :: rnd
        integer :: e, f, i
        rnd%solve = fx%solve
        if( allocated(rnd%iptcl) ) deallocate(rnd%iptcl, rnd%iref, rnd%irot, rnd%x)
        allocate(rnd%iptcl(n), rnd%iref(n), rnd%irot(n), rnd%x(5, n))
        if( allocated(rnd%rref) ) deallocate(rnd%rref)
        if( fx%solve == POLAR_CONT_SOLVES%view ) allocate(rnd%rref(3, 3, n))
        do e = 1, n
            f = mod(e - 1, fx%nptcls * POLAR_CONT_NPOINT) + 1
            i = (f - 1) / POLAR_CONT_NPOINT + 1
            rnd%x(:, e)  = polar_cont_point(fx, f)
            rnd%iptcl(e) = i
            rnd%iref(e)  = fx%iref(i)
            rnd%irot(e)  = nint(rnd%x(3, e))
            if( fx%solve == POLAR_CONT_SOLVES%view ) rnd%rref(:, :, e) = fx%rref(:, :, fx%iref(i))
        end do
    end subroutine polar_cont_recycled_round

    ! entry e of round rnd as a round of one entry
    subroutine polar_cont_single_entry( rnd, e, one )
        type(polar_cont_round), intent(in)    :: rnd
        integer,                intent(in)    :: e
        type(polar_cont_round), intent(inout) :: one
        one%solve     = rnd%solve
        one%want_curv = rnd%want_curv
        one%fused     = rnd%fused
        one%refuse    = rnd%refuse
        if( allocated(one%iptcl) ) deallocate(one%iptcl, one%iref, one%irot, one%x)
        if( allocated(one%rref) ) deallocate(one%rref)
        allocate(one%iptcl(1), one%iref(1), one%irot(1), one%x(5, 1))
        one%iptcl(1) = rnd%iptcl(e)
        one%iref(1)  = rnd%iref(e)
        one%irot(1)  = rnd%irot(e)
        one%x(:, 1)  = rnd%x(:, e)
        if( allocated(rnd%rref) )then
            allocate(one%rref(3, 3, 1))
            one%rref(:, :, 1) = rnd%rref(:, :, e)
        endif
    end subroutine polar_cont_single_entry

    ! the oracle's terms of fx's solve at entry e, its particle set
    subroutine polar_cont_oracle_terms( fx, prob, e, o )
        type(polar_cont_fixture), intent(in)  :: fx
        type(oracle_polar_cont),  intent(in)  :: prob
        integer,                  intent(in)  :: e
        type(polar_cont_terms),   intent(out) :: o
        real(real64) :: x(5)
        x = polar_cont_point(fx, e)
        select case( fx%solve )
            case( POLAR_CONT_SOLVES%shift )
                call prob%shift_eval(nint(x(3)), x(1:2), o%f, o%g(1:2))
                call prob%shift_matrix(nint(x(3)), o%c(1:2, 1:2))
            case( POLAR_CONT_SOLVES%joint )
                call prob%joint_eval(x(1:3), o%f, o%g(1:3))
                call prob%joint_matrix(x(1:3), o%c(1:3, 1:3))
            case default
                call prob%view_eval(x, o%f, o%g)
                call prob%view_matrix(x, o%c)
        end select
    end subroutine polar_cont_oracle_terms

    ! every particle's drawn reference at zero tilt, at the particle's planted tilts and at EXTRA_TILT: the section and
    ! its two tilt derivatives against the oracle's, err the largest absolute errors over the largest magnitudes
    subroutine polar_cont_measure_sections( fx, prob, cont, err, rnd )
        type(polar_cont_fixture), intent(in)              :: fx
        type(oracle_polar_cont),  intent(inout)           :: prob
        type(polarft_cont_calc),  intent(inout)           :: cont
        real(real64),             intent(out)             :: err(2)
        type(polar_cont_round),   optional, intent(in)    :: rnd
        type(polar_cont_round)       :: one
        complex(real32), allocatable :: sect(:,:), dsect(:,:,:)
        complex(real64), allocatable :: s(:,:), ds(:,:,:)
        real(real64)                 :: omegas(2, 3), worst(2), scale(2), phi
        integer                      :: i, j, nk
        nk = fx%kfromto(2) - fx%kfromto(1) + 1
        allocate(sect(fx%pftsz, nk), dsect(fx%pftsz, nk, 2), s(fx%pftsz, nk), ds(fx%pftsz, nk, 2))
        worst = 0._real64
        scale = 0._real64
        do i = 1, fx%nptcls
            phi = 2._real64 * PI * real(i, real64) / real(fx%nptcls, real64)
            omegas(:, 1) = 0._real64
            omegas(:, 2) = fx%planted(4:5, i)
            omegas(:, 3) = EXTRA_TILT * [cos(phi), sin(phi)]
            call cont%set_view_ref(1, fx%half(i) == 1, fx%rref(:, :, fx%iref(i)))
            call prob%set_view(fx%rref(:, :, fx%iref(i)))
            do j = 1, size(omegas, 2)
                if( present(rnd) )then
                    allocate(one%iptcl(1), one%iref(1), one%irot(1), one%x(5, 1), one%rref(3, 3, 1))
                    one%iptcl(1)      = i
                    one%iref(1)       = fx%iref(i)
                    one%irot(1)       = 1
                    one%x(:, 1)       = [0._real64, 0._real64, 1._real64, omegas(:, j)]
                    one%rref(:, :, 1) = fx%rref(:, :, fx%iref(i))
                    one%fused         = rnd%fused
                    one%refuse        = rnd%refuse
                    one%keep_sect     = .true.
                    one%want_curv     = .false.
                    call cont%eval_batch(one)
                    sect  = one%sect(:, :, 1)
                    dsect = one%dsect(:, :, 1, :)
                    deallocate(one%iptcl, one%iref, one%irot, one%x, one%rref)
                else
                    call cont%cut_section(i, omegas(:, j), sect, dsect)
                endif
                call prob%section(omegas(:, j), s, ds)
                worst(1) = nan_max(worst(1), nan_maxval(abs(cmplx(sect, kind=real64) - s)))
                worst(2) = nan_max(worst(2), nan_maxval(abs(cmplx(dsect, kind=real64) - ds)))
                scale(1) = nan_max(scale(1), nan_maxval(abs(s)))
                scale(2) = nan_max(scale(2), nan_maxval(abs(ds)))
            end do
        end do
        err = worst / scale
    end subroutine polar_cont_measure_sections

    ! every entry of fx's solve: the toy's objective, gradient and matrix against the oracle's, err the largest absolute
    ! errors over the largest magnitudes
    subroutine polar_cont_measure_terms( fx, prob, pftc, cont, err )
        type(polar_cont_fixture), intent(in)    :: fx
        type(oracle_polar_cont),  intent(inout) :: prob
        type(polarft_calc),       intent(inout) :: pftc
        type(polarft_cont_calc),  intent(inout) :: cont
        real(real64),             intent(out)   :: err(3)
        type(polar_cont_terms), allocatable :: td(:)
        integer                             :: e
        allocate(td(fx%nptcls * POLAR_CONT_NPOINT))
        do e = 1, size(td)
            call polar_cont_toy_terms(fx, e, pftc, cont, td(e))
        end do
        call polar_cont_compare_terms(fx, prob, td, err)
    end subroutine polar_cont_measure_terms

    ! the toy's terms td at every evaluation point of fx's solve against the oracle's: err the largest absolute errors
    ! over the largest magnitudes
    subroutine polar_cont_compare_terms( fx, prob, td, err )
        type(polar_cont_fixture), intent(in)    :: fx
        type(oracle_polar_cont),  intent(inout) :: prob
        type(polar_cont_terms),   intent(in)    :: td(:)
        real(real64),             intent(out)   :: err(3)
        type(polar_cont_terms) :: o
        real(real64)           :: worst(3), scale(3)
        integer                :: e, n
        n     = NVARS(fx%solve)
        worst = 0._real64
        scale = 0._real64
        do e = 1, fx%nptcls * POLAR_CONT_NPOINT
            if( mod(e - 1, POLAR_CONT_NPOINT) == 0 ) call polar_cont_oracle_particle(fx, prob, (e - 1) / POLAR_CONT_NPOINT + 1)
            call polar_cont_oracle_terms(fx, prob, e, o)
            worst(1) = nan_max(worst(1), abs(td(e)%f - o%f))
            worst(2) = nan_max(worst(2), nan_maxval(abs(td(e)%g(1:n) - o%g(1:n))))
            worst(3) = nan_max(worst(3), nan_maxval(abs(td(e)%c(1:n, 1:n) - o%c(1:n, 1:n))))
            scale(1) = nan_max(scale(1), abs(o%f))
            scale(2) = nan_max(scale(2), nan_maxval(abs(o%g(1:n))))
            scale(3) = nan_max(scale(3), nan_maxval(abs(o%c(1:n, 1:n))))
        end do
        err = worst / scale
    end subroutine polar_cont_compare_terms

    ! the fixture of size sz (box, pftsz, kfrom, kto, nrefs, nptcls) for what = (solve, seed) on the volume vol
    subroutine build( fx, prob, sz, what, vol )
        type(polar_cont_fixture), intent(inout) :: fx
        type(oracle_polar_cont),  intent(inout) :: prob
        integer,                  intent(in)    :: sz(6), what(2)
        real(real32),             intent(in)    :: vol(:,:,:)
        complex(real64), allocatable :: z(:,:)
        real(real64),    allocatable :: ctf(:,:)
        real(real64)                 :: u(5), b2, h, k2, theta
        integer                      :: r, i, p, k, nrots
        fx%box     = sz(1)
        fx%pftsz   = sz(2)
        fx%kfromto = sz(3:4)
        fx%nrefs   = sz(5)
        fx%nptcls  = sz(6)
        fx%solve   = what(1)
        fx%seed    = what(2)
        fx%vol     = vol
        nrots      = 2 * fx%pftsz
        b2         = real(fx%box / 2, real64)
        call prob%new(real(fx%vol, real64), fx%kfromto, fx%pftsz)
        ! the draws do not depend on the solve: the three solves of a seed share references, particles and starts
        call set_fixed_seed(POLAR_CONT_SEED_BASE + 1000 * fx%seed)
        allocate(fx%rref(3, 3, fx%nrefs), fx%rings(fx%pftsz, fx%kfromto(1):fx%kfromto(2), fx%nrefs))
        do r = 1, fx%nrefs
            call seeded_random(u)
            fx%rref(:, :, r) = oracle_pose_euler(2._real64 * PI * u(1), acos(2._real64 * u(2) - 1._real64), &
                                                 2._real64 * PI * u(3))
            call prob%set_view(fx%rref(:, :, r))
            fx%rings(:, :, r) = cmplx(prob%get_ring(), kind=real32)
        end do
        ! the noise variances: (1 + shell / 4) times a factor in [0.8, 1.2] per shell and half
        allocate(fx%sigma2(fx%kfromto(1):fx%kfromto(2), 2))
        do i = 1, 2
            do k = fx%kfromto(1), fx%kfromto(2)
                call seeded_random(u(1))
                fx%sigma2(k, i) = real((1._real64 + 0.25_real64 * real(k, real64)) * (0.8_real64 + 0.4_real64 * u(1)), &
                    &real32)
            end do
        end do
        allocate(fx%iref(fx%nptcls), fx%half(fx%nptcls), fx%planted(5, fx%nptcls))
        allocate(fx%ptcls(fx%pftsz, fx%kfromto(1):fx%kfromto(2), fx%nptcls))
        allocate(fx%ctf(fx%pftsz, fx%kfromto(1):fx%kfromto(2), fx%nptcls))
        allocate(z(fx%pftsz, fx%kfromto(2) - fx%kfromto(1) + 1), ctf(fx%pftsz, fx%kfromto(2) - fx%kfromto(1) + 1))
        do i = 1, fx%nptcls
            fx%iref(i) = 1 + modulo(i - 1, fx%nrefs)
            fx%half(i) = 1 + modulo(i - 1, 2)
            ! a CTF even in (h, k): -sin(a + b r**2 + c (h**2 - k**2)), r in units of the half box
            call seeded_random(u)
            do k = fx%kfromto(1), fx%kfromto(2)
                do p = 1, fx%pftsz
                    theta = 2._real64 * PI * real(p - 1, real64) / real(nrots, real64)
                    h     = real(k, real64) * sin(theta)
                    k2    = -real(k, real64) * cos(theta)
                    ctf(p, k - fx%kfromto(1) + 1) = -sin(0.3_real64 + u(1) + (4._real64 + 4._real64 * u(2)) * &
                        &real(k * k, real64) / b2**2 + 0.5_real64 * u(3) * (h * h - k2 * k2) / b2**2)
                end do
            end do
            fx%ctf(:, :, i) = real(ctf, real32)
            ! the planted pose: a shift within half the bound, a grid rotation, tilts within half their bound
            call seeded_random(u)
            fx%planted(1:2, i) = 0.5_real64 * POLAR_CONT_TRS * u(1) * [cos(2._real64 * PI * u(2)), &
                                                                       sin(2._real64 * PI * u(2))]
            fx%planted(3, i)   = real(1 + min(int(u(3) * real(nrots, real64)), nrots - 1), real64)
            fx%planted(4:5, i) = 0.5_real64 * POLAR_CONT_TILT_BOUND * u(4) * [cos(2._real64 * PI * u(5)), &
                                                                              sin(2._real64 * PI * u(5))]
            if( fx%solve /= POLAR_CONT_SOLVES%shift ) fx%planted(3, i) = fx%planted(3, i) + PLANT_FRACTION
            if( fx%solve /= POLAR_CONT_SOLVES%view ) fx%planted(4:5, i) = 0._real64
            call prob%set_view(fx%rref(:, :, fx%iref(i)))
            call prob%model(fx%planted(:, i), z)
            fx%ptcls(:, :, i) = cmplx(ctf * z, kind=real32)
        end do
    end subroutine build

end module mlxf_polar_cont_fixture
