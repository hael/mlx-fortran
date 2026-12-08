!@descr: tests of the toy reconstructor: the operator, preconditioner, kernel and right-hand side against the host oracle
! SIMPLE's assembly (new, set_window_sphere, set_lambda_relative, set_raw_accum, end_accum) on the full-coverage
! fixture of mlxf_oracle_recon_fixture, held to mlxf_oracle_recon_pcg in double precision, which is given the
! accumulators the toy receives (rounded once to float32) widened. The small fixture (n = 8, 4 n planes) runs on
! both devices against explicit matrices; the named-only one (n = 32) against the oracle's matrix-free products.
! Each inexact gate has a tolerance in RECON_PCG_TOLERANCES: while it is not frozen, only seed 1 runs, against the
! ceiling, and the errors printed are its calibration. The host backend (a fixture with l_host set) is held to the
! same gates at the same tolerances, where the build has FFTW; without it, its refusal at new is the test. The host
! backend's accumulation of the fixture's planes: a serial reference after SIMPLE's accumulate_fullrow held to the
! oracle's lattice, the batch walk to its bytes word for word at every team and range layout, and an accumulated half
! to the oracle's solve; through the entry, the gridding oracle's fixture planes take the full disc of the padded
! lattice's plane, and (named-only) the walk hands over the reference's bytes at the connected chain's teams.
module mlxf_toy_reconstructor_tester
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use omp_lib,                   only: omp_get_max_threads, omp_set_num_threads
use mlxf,                      only: mlx_array, mlx_from, mlx_to, mlx_eval, mlx_set_default_device, mlx_live_count, &
                                     mlx_active_memory, mlx_synchronize, mlx_default_device
use mlxf_test_defs,            only: RECON_PCG_N_SMALL, RECON_PCG_N_NAMED, RECON_PCG_MSKRAD_SMALL, &
                                     RECON_PCG_MSKRAD_NAMED, RECON_PCG_PLANES_PER_N, RECON_PCG_LAMBDA_REL, &
                                     RECON_PCG_TOLERANCES, FFTW_MISSING, KBWINSZ, PCG_KB_FAST_COEFFS, parameters, &
                                     fplane_type, ori, sym, recon_fixture_plane
use mlxf_test_fftw,            only: fftw_available
use mlxf_toy_device_work,      only: device_work
use mlxf_toy_reconstructor,    only: reconstructor
use mlxf_oracle_recon_fixture, only: oracle_recon_fixture_accum, oracle_recon_fixture_plane, &
                                     oracle_recon_fixture_nplanes
use mlxf_oracle_recon_pcg,     only: oracle_recon_problem, oracle_recon_dense_matrices, &
                                     oracle_recon_reference_spectrum, oracle_recon_lattice
use mlxf_oracle_gridding,      only: oracle_grid_envelope, oracle_grid_reciprocal, oracle_grid_plane
use mlxf_test_utils,           only: assert_true, device_name, test_devices, family_seeds, seeded_uniform, bits_equal
use mlxf_test_reduce,          only: nan_maxval, nan_max
implicit none
private
public :: run_all_reconstructor_tests, run_all_reconstructor_n32_tests, run_all_reconstructor_teams_tests

! the unit vectors of the explicit operator built before one evaluation; the lifecycle's cycles; the fixed vectors
! of the named-only fixture
integer, parameter :: NCOLS          = 64
integer, parameter :: NCYCLES        = 100
integer, parameter :: NVEC_N32       = 8
! the gates of the operator, and those of the solve, in RECON_PCG_TOLERANCES
integer, parameter :: NOP_GATES      = 9
integer, parameter :: SOLVE_FIRST    = 10
integer, parameter :: SOLVE_LAST     = 16
! the second and third teams of the host backend's comparison of teams
integer, parameter :: NTEAM          = 4
integer, parameter :: NTEAM_WIDE     = 10
! the accumulation: the gate's index in RECON_PCG_TOLERANCES, the boxes held to the oracle (the first the
! calibration's), the box of the walk's checks, the teams of the walk's checks, the particle the batch is cut after
integer, parameter :: ACC_GATE       = 17
integer, parameter :: ACC_BOXES(3)   = [8, 16, 32]
integer, parameter :: ACC_WALK_BOX   = 16
integer, parameter :: ACC_TEAMS(4)   = [1, 2, 4, 16]
integer, parameter :: ACC_CUT        = 7
! the boxes of the entry's pixel count, and the connected chain's teams (one process of 30 threads and of 8)
integer, parameter :: PIX_BOXES(2)   = [8, 16]
integer, parameter :: CHAIN_TEAMS(2) = [30, 8]

! the serial reference's accumulators on the padded lattice's full range (the bounds lims3)
type :: full_accum
    complex(real32), allocatable :: b(:,:,:)
    real(real32),    allocatable :: d(:,:,:)
end type full_accum

! one fixture of a box and seed: the toy's accumulators (float32) and the oracle's (the same values widened), and
! the variates of its planes; l_host: the reconstructors of this fixture are made on the host backend; l_accum: they
! accumulate the planes themselves (host backend), and the oracle's accumulators are its own in double precision
type :: recon_fixture
    integer                      :: n    = 0
    integer                      :: seed = 0
    logical                      :: l_host = .false.
    logical                      :: l_accum = .false.
    real(real64)                 :: mskrad = 0._real64
    real(real64),    allocatable :: u(:)
    complex(real32), allocatable :: b32(:,:,:)
    real(real32),    allocatable :: d32(:,:,:)
    complex(real64), allocatable :: b64(:,:,:)
    real(real64),    allocatable :: d64(:,:,:)
end type recon_fixture

interface
    ! the solve's gates on the small fixture (one device, one seed) and on the named-only one, the
    ! repeatability of the assembly under rule E (one device) and the history comparator's negative controls
    module subroutine test_solve_small( fx )
        type(recon_fixture), intent(in) :: fx
    end subroutine test_solve_small

    module subroutine test_solve_n32( fx )
        type(recon_fixture), intent(in) :: fx
    end subroutine test_solve_n32

    module subroutine test_repeatability( fx )
        type(recon_fixture), intent(in) :: fx
    end subroutine test_repeatability

    module subroutine test_history_controls( fx )
        type(recon_fixture), intent(in) :: fx
    end subroutine test_history_controls

    module function tol( name ) result(t)
        character(len=*), intent(in) :: name
        real(real64) :: t
    end function tol

    module subroutine make_fixture( n, mskrad, seed, fx )
        integer,             intent(in)    :: n, seed
        real(real64),        intent(in)    :: mskrad
        type(recon_fixture), intent(inout) :: fx
    end subroutine make_fixture

    module subroutine assemble( fx, rec )
        type(recon_fixture), intent(in)    :: fx
        type(reconstructor), intent(inout) :: rec
    end subroutine assemble

    ! the toy's inputs of the fixture's planes: their orientations (rotation, weight) and prepared planes (the
    ! transfer times the sample, t exp(-i phi) y, and the squared transfer t**2, on the half k <= 0 of the disc)
    module subroutine accum_inputs( fx, os, planes )
        type(recon_fixture),            intent(in)  :: fx
        type(ori),         allocatable, intent(out) :: os(:)
        type(fplane_type), allocatable, intent(out) :: planes(:)
    end subroutine accum_inputs

    module function fixed_volume( n, k ) result(v)
        integer, intent(in) :: n, k
        real(real32) :: v(n, n, n)
    end function fixed_volume

    module function rel2( a, ref ) result(e)
        real(real64), intent(in) :: a(:), ref(:)
        real(real64) :: e
    end function rel2

    module subroutine report( label, fx, err, limit )
        character(len=*),    intent(in) :: label
        type(recon_fixture), intent(in) :: fx
        real(real64),        intent(in) :: err, limit
    end subroutine report

    module function device_name_now() result(name)
        character(len=:), allocatable :: name
    end function device_name_now

    ! the route of a fixture's reconstructors: 'host', or the default device's name
    module function route_name( fx ) result(name)
        type(recon_fixture), intent(in) :: fx
        character(len=:), allocatable :: name
    end function route_name

    ! the device forms of the operator, by the operator the reconstructor hands out (get_pcg_operator): the
    ! product H x (P H P with a support), the preconditioner's product and the device half of the inner product
    ! (the partial sums of the lines), each on device vectors and unevaluated
    module function device_apply( rec, x ) result(y)
        type(reconstructor), target, intent(inout) :: rec
        type(mlx_array),     intent(in)            :: x
        type(mlx_array) :: y
    end function device_apply

    module function device_precond( rec, r ) result(z)
        type(reconstructor), target, intent(inout) :: rec
        type(mlx_array),     intent(in)            :: r
        type(mlx_array) :: z
    end function device_precond

    module function device_dot( rec, a, b ) result(d)
        type(reconstructor), target, intent(inout) :: rec
        type(mlx_array),     intent(in)            :: a, b
        type(mlx_array) :: d
    end function device_dot
end interface

contains

    subroutine run_all_reconstructor_tests
        integer, allocatable :: devs(:), seeds(:)
        type(recon_fixture)  :: fx
        integer              :: is, id, ib, original
        write(*,'(a)') '**** running all reconstructor tests ****'
        call test_devices(devs)
        original = mlx_default_device()
        seeds    = family_seeds()
        do is = 1, size(seeds)
            call make_fixture(RECON_PCG_N_SMALL, RECON_PCG_MSKRAD_SMALL, seeds(is), fx)
            do id = 1, size(devs)
                call mlx_set_default_device(devs(id))
                if( any(judged_seeds(1, NOP_GATES) == seeds(is)) ) call test_operator_small(fx)
                if( any(judged_seeds(SOLVE_FIRST, SOLVE_LAST) == seeds(is)) ) call test_solve_small(fx)
            end do
        end do
        do id = 1, size(devs)
            call mlx_set_default_device(devs(id))
            call test_lifecycle(fx)
            call test_repeatability(fx)
            call test_history_controls(fx)
            call test_host_forms(fx)
            call test_accum_refused
        end do
        if( .not. fftw_available() )then
            call test_host_refused(fx)
            call mlx_set_default_device(original)
            return
        endif
        do is = 1, size(seeds)
            call make_fixture(RECON_PCG_N_SMALL, RECON_PCG_MSKRAD_SMALL, seeds(is), fx)
            fx%l_host = .true.
            if( any(judged_seeds(1, NOP_GATES) == seeds(is)) ) call test_operator_small(fx)
            if( any(judged_seeds(SOLVE_FIRST, SOLVE_LAST) == seeds(is)) ) call test_solve_small(fx)
        end do
        call test_repeatability(fx)
        call test_history_controls(fx)
        call test_host_backend(fx)
        ! the accumulation: the oracle at the calibration's box and seed until the gate is frozen, then every box and
        ! seed; the walk against the loop; an accumulated half through the solve
        do ib = 1, size(ACC_BOXES)
            do is = 1, size(seeds)
                if( any(judged_seeds(ACC_GATE, ACC_GATE) == seeds(is)) .and. (ib == 1 .or. &
                    &RECON_PCG_TOLERANCES(ACC_GATE)%frozen > 0._real64) ) call test_accum_oracle(ACC_BOXES(ib), seeds(is))
            end do
        end do
        call test_accum_walk(ACC_WALK_BOX)
        do ib = 1, size(PIX_BOXES)
            call test_accum_pixels(PIX_BOXES(ib))
        end do
        do is = 1, size(seeds)
            call make_fixture(RECON_PCG_N_SMALL, RECON_PCG_MSKRAD_SMALL, seeds(is), fx)
            call accum_fixture(fx)
            if( any(judged_seeds(SOLVE_FIRST, SOLVE_LAST) == seeds(is)) ) call test_solve_small(fx)
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_reconstructor_tests

    ! the named-only fixture: n = 32 against the oracle's matrix-free products, on every device
    subroutine run_all_reconstructor_n32_tests
        integer, allocatable :: devs(:), seeds(:)
        type(recon_fixture)  :: fx
        integer              :: is, id, original
        write(*,'(a)') '**** running all reconstructor_n32 tests ****'
        call test_devices(devs)
        original = mlx_default_device()
        seeds    = family_seeds()
        do is = 1, size(seeds)
            call make_fixture(RECON_PCG_N_NAMED, RECON_PCG_MSKRAD_NAMED, seeds(is), fx)
            do id = 1, size(devs)
                call mlx_set_default_device(devs(id))
                if( any(judged_seeds(1, NOP_GATES) == seeds(is)) ) call test_operator_n32(fx)
                if( any(judged_seeds(SOLVE_FIRST, SOLVE_LAST) == seeds(is)) ) call test_solve_n32(fx)
            end do
            if( .not. fftw_available() ) cycle
            fx%l_host = .true.
            if( any(judged_seeds(1, NOP_GATES) == seeds(is)) ) call test_operator_n32(fx)
            if( any(judged_seeds(SOLVE_FIRST, SOLVE_LAST) == seeds(is)) ) call test_solve_n32(fx)
            fx%l_host = .false.
        end do
        call mlx_set_default_device(original)
    end subroutine run_all_reconstructor_n32_tests

    ! the named-only team checks: the loop and the walk of the entry at the connected chain's teams
    subroutine run_all_reconstructor_teams_tests
        write(*,'(a)') '**** running all reconstructor_teams tests ****'
        if( .not. fftw_available() )then
            write(*,'(a)') '    the host backend needs FFTW: '//FFTW_MISSING
            return
        endif
        call test_accum_teams(ACC_WALK_BOX)
    end subroutine run_all_reconstructor_teams_tests

    ! ---- fixtures and helpers ------------------------------------------------------------------------------

    ! the seeds a group of gates judges: all three once their tolerances are frozen, else the calibration seed
    function judged_seeds( first, last ) result(seeds)
        integer, intent(in) :: first, last
        integer, allocatable :: seeds(:)
        seeds = family_seeds()
        if( any(.not. (RECON_PCG_TOLERANCES(first:last)%frozen > 0._real64)) ) seeds = seeds(1:1)
    end function judged_seeds

    ! the fixture of box n and seed: 4 n planes from the seed's variates, the accumulators rounded once
    module subroutine make_fixture( n, mskrad, seed, fx )
        integer,             intent(in)    :: n, seed
        real(real64),        intent(in)    :: mskrad
        type(recon_fixture), intent(inout) :: fx
        real(real64), allocatable :: u(:)
        if( allocated(fx%b32) ) deallocate(fx%b32, fx%d32, fx%b64, fx%d64)
        fx%n      = n
        fx%seed   = seed
        fx%mskrad = mskrad
        allocate(fx%b64(n+1, 2*n, 2*n), fx%d64(n+1, 2*n, 2*n))
        u = seeded_uniform(3 * RECON_PCG_PLANES_PER_N * n + 3, seed)
        fx%u       = u
        fx%l_accum = .false.
        call oracle_recon_fixture_accum(n, u, fx%b64, fx%d64)
        fx%b32 = cmplx(real(fx%b64, real32), real(aimag(fx%b64), real32), real32)
        fx%d32 = real(fx%d64, real32)
        fx%b64 = cmplx(real(real(fx%b32), real64), real(aimag(fx%b32), real64), real64)
        fx%d64 = real(fx%d32, real64)
    end subroutine make_fixture

    ! the columns of a device operator on the n-cube, one unit vector each, NCOLS built before one evaluation
    subroutine device_columns( rec, n, which, cols )
        type(reconstructor), intent(inout) :: rec
        integer,             intent(in)    :: n
        character(len=*),    intent(in)    :: which
        real(real64),        intent(out)   :: cols(:,:)
        type(mlx_array)           :: e, outs(NCOLS)
        real(real32)              :: v(n, n, n), y(n**3)
        integer                   :: j0, j, nb
        do j0 = 1, n**3, NCOLS
            nb = min(NCOLS, n**3 - j0 + 1)
            do j = 1, nb
                v = 0._real32
                v(modulo(j0 + j - 2, n) + 1, modulo((j0 + j - 2) / n, n) + 1, (j0 + j - 2) / n**2 + 1) = 1._real32
                e = mlx_from(v)
                if( which == 'operator' )then
                    outs(j) = device_apply(rec, e)
                else
                    outs(j) = device_precond(rec, e)
                endif
            end do
            call mlx_eval(outs(1:nb))
            do j = 1, nb
                call mlx_to(y, outs(j))
                cols(:, j0 + j - 1) = real(y, real64)
            end do
        end do
    end subroutine device_columns

    ! the product of a host volume by the fixture's route, on the host: the operator's (P H P with a support) or
    ! the preconditioner's; a volume of not-a-number where the route makes none
    subroutine route_product( fx, rec, which, v, y )
        type(recon_fixture), intent(in)            :: fx
        type(reconstructor), target, intent(inout) :: rec
        character(len=*),    intent(in)            :: which
        real(real32),        intent(in)            :: v(:,:,:)
        real(real32),        intent(out)           :: y(:,:,:)
        type(mlx_array)           :: vd, yd
        real(real32), allocatable :: yh(:,:,:)
        if( fx%l_host )then
            if( which == 'operator' )then
                yh = rec%apply_normal(v)
            else
                yh = rec%apply_precond(v)
            endif
            y = huge(1._real32)
            if( size(yh) == size(y) ) y = yh
        else
            vd = mlx_from(v)
            if( which == 'operator' )then
                yd = device_apply(rec, vd)
            else
                yd = device_precond(rec, vd)
            endif
            call mlx_to(y, yd)
        endif
    end subroutine route_product

    ! the columns of an operator on the n-cube by the fixture's route, one unit vector each
    subroutine operator_columns( fx, rec, which, cols )
        type(recon_fixture), intent(in)    :: fx
        type(reconstructor), intent(inout) :: rec
        character(len=*),    intent(in)    :: which
        real(real64),        intent(out)   :: cols(:,:)
        real(real32) :: v(fx%n, fx%n, fx%n), y(fx%n, fx%n, fx%n)
        integer      :: j, n
        n = fx%n
        if( .not. fx%l_host )then
            call device_columns(rec, n, which, cols)
            return
        endif
        do j = 1, n**3
            v = 0._real32
            v(modulo(j - 1, n) + 1, modulo((j - 1) / n, n) + 1, (j - 1) / n**2 + 1) = 1._real32
            call route_product(fx, rec, which, v, y)
            cols(:, j) = real(reshape(y, [n**3]), real64)
        end do
    end subroutine operator_columns

    ! ---- the small fixture ---------------------------------------------------------------------------------

    ! O1 to O8 on one device: the mask, window and envelopes; the kernel, the spectrum and its zeros, the ridge, the
    ! right-hand side; the operator and the preconditioner against their explicit matrices with the zeros outside
    ! the mask; symmetry on fixed vectors
    subroutine test_operator_small( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor)        :: rec
        type(oracle_recon_problem) :: prob
        real(real32), allocatable  :: supp(:,:,:), khat(:,:,:), pre(:,:,:), b(:,:,:), env(:,:,:), invenv(:,:,:)
        real(real64), allocatable  :: hd(:,:), pd(:,:), hc(:,:), pc(:,:), kref(:,:,:), pref(:,:,:), eref(:,:,:), &
                                      pmask(:), bref(:)
        real(real64)               :: err, sym, e1(fx%n)
        integer                    :: n, m, i, i1, i2, i3, nbad
        logical,      allocatable  :: inside(:)
        n = fx%n
        m = 2 * n
        write(*,'(a,i0,a,a)') 'test_operator_small seed=', fx%seed, ' ', route_name(fx)
        call prob%new(fx%d64, fx%mskrad, real(RECON_PCG_LAMBDA_REL, real64), .true.)
        call assemble(fx, rec)
        call assert_true(len(rec%message()) == 0, 'reconstructor: the small fixture assembles: '//rec%message())
        ! O1: the mask exactly, the window, the envelope and its reciprocal
        call rec%get_solve_support(supp)
        call assert_true(all(bits_equal(real(supp, real64), prob%support())), &
            'O1: the support equals the oracle''s (window > 0) voxel for voxel')
        err = nan_maxval(abs(real(rec%window, real64) - prob%window()))
        call report('window', fx, err, tol('window'))
        call assert_true(err <= tol('window'), 'O1: the soft window matches the oracle''s')
        allocate(khat(n+1, m, m), pre(n+1, m, m), b(n, n, n), env(n, n, n), invenv(n, n, n), eref(n, n, n))
        call rec%copy_spectra(khat, pre)
        call rec%copy_volumes(b, env, invenv)
        e1 = oracle_grid_envelope([(i - 1 - n / 2, i=1, n)], m)
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    eref(i1, i2, i3) = e1(i1) * e1(i2) * e1(i3)
                end do
            end do
        end do
        err = nan_max(nan_maxval(abs(real(env, real64) - eref)), nan_maxval(abs(real(invenv, real64) - &
                  oracle_grid_reciprocal(eref))))
        call report('envelope', fx, err, tol('envelope'))
        call assert_true(err <= tol('envelope'), 'O1: the envelope and its reciprocal match the oracle''s')
        ! O2: the kernel spectrum, relative to its largest value
        kref = prob%kernel()
        err  = nan_maxval(abs(real(khat, real64) - kref(1:n+1, :, :))) / nan_maxval(abs(kref(1:n+1, :, :)))
        call report('kernel', fx, err, tol('kernel'))
        call assert_true(err <= tol('kernel'), 'O2: the kernel spectrum matches the oracle''s')
        ! O3: the preconditioner's spectrum, its zeros exactly, its other entries relative
        pref = prob%spectrum()
        call assert_true(all((abs(pre) > 0._real32) .eqv. (abs(pref(1:n+1, :, :)) > 0._real64)), &
            'O3: the preconditioner''s spectrum is zero exactly where the oracle''s is')
        err = nan_maxval(merge(abs(real(pre, real64) - pref(1:n+1, :, :)) / max(abs(pref(1:n+1, :, :)), tiny(1._real64)), &
                               0._real64, abs(pref(1:n+1, :, :)) > 0._real64))
        call report('spectrum', fx, err, tol('spectrum'))
        call assert_true(err <= tol('spectrum'), 'O3: the preconditioner''s spectrum matches the oracle''s')
        ! O4: the relative ridge
        err = abs(real(rec%get_effective_lambda(), real64) - prob%ridge()) / prob%ridge()
        call report('ridge', fx, err, tol('ridge'))
        call assert_true(err <= tol('ridge'), 'O4: the relative ridge matches the oracle''s')
        ! O5: the right-hand side
        bref = prob%rhs(fx%b64)
        err  = rel2(real(reshape(b, [n**3]), real64), bref)
        call report('rhs', fx, err, tol('rhs'))
        call assert_true(err <= tol('rhs'), 'O5: the right-hand side matches the oracle''s')
        ! O6 and O8: the explicit matrices, columns of unit vectors
        allocate(hd(n**3, n**3), pd(n**3, n**3), hc(n**3, n**3), pc(n**3, n**3))
        call oracle_recon_dense_matrices(kref, oracle_recon_reference_spectrum(fx%d64, n), prob%ridge(), hd, pd)
        call operator_columns(fx, rec, 'operator', hc)
        call operator_columns(fx, rec, 'precond', pc)
        err = rel2(reshape(hc, [n**6]), reshape(hd, [n**6]))
        call report('operator', fx, err, tol('operator'))
        call assert_true(err <= tol('operator'), 'O6: the operator matches the explicit matrix P (K + lambda I) P')
        pmask  = reshape(prob%support(), [n**3])
        inside = pmask > 0._real64
        nbad   = 0
        do i = 1, n**3
            if( .not. inside(i) )then
                if( any(abs(hc(i, :)) > 0._real64) ) nbad = nbad + 1
                if( any(abs(hc(:, i)) > 0._real64) ) nbad = nbad + 1
            endif
        end do
        call assert_true(nbad == 0, 'O6: the operator''s rows and columns outside the mask are zero exactly')
        err = rel2(reshape(pc, [n**6]), reshape(pd, [n**6]))
        call report('precond', fx, err, tol('precond'))
        call assert_true(err <= tol('precond'), 'O8: the preconditioner matches its explicit matrix')
        sym = support_asymmetry(pc, inside)
        call report('precond symmetry', fx, sym, tol('symmetry'))
        call assert_true(sym <= tol('symmetry'), 'O8: the preconditioner is symmetric on the support')
        ! O7: <u, H v> = <H u, v> on fixed vectors
        err = symmetry_defect(fx, rec)
        call report('symmetry', fx, err, tol('symmetry'))
        call assert_true(err <= tol('symmetry'), 'O7: the operator is symmetric on fixed vectors')
        call rec%kill()
        call prob%kill()
    end subroutine test_operator_small

    ! |Z_s - Z_s^T| / |Z_s| of a matrix's support block, Frobenius
    real(real64) function support_asymmetry( z, inside ) result(e)
        real(real64), intent(in) :: z(:,:)
        logical,      intent(in) :: inside(:)
        real(real64) :: num, den
        integer      :: i, j
        num = 0._real64
        den = 0._real64
        do j = 1, size(z, 2)
            if( .not. inside(j) ) cycle
            do i = 1, size(z, 1)
                if( .not. inside(i) ) cycle
                num = num + (z(i, j) - z(j, i))**2
                den = den + z(i, j)**2
            end do
        end do
        e = sqrt(num / den)
    end function support_asymmetry

    ! the defect of <u, H v> = <H u, v> on two fixed vectors over |u| |H v| + |H u| |v|, in double from the
    ! route's products
    real(real64) function symmetry_defect( fx, rec ) result(e)
        type(recon_fixture), intent(in)    :: fx
        type(reconstructor), intent(inout) :: rec
        real(real32) :: u(fx%n, fx%n, fx%n), v(fx%n, fx%n, fx%n), hu_h(fx%n, fx%n, fx%n), hv_h(fx%n, fx%n, fx%n)
        real(real64) :: a, b
        u = fixed_volume(fx%n, 1)
        v = fixed_volume(fx%n, 2)
        call route_product(fx, rec, 'operator', u, hu_h)
        call route_product(fx, rec, 'operator', v, hv_h)
        a = sum(real(u, real64) * real(hv_h, real64))
        b = sum(real(hu_h, real64) * real(v, real64))
        e = abs(a - b) / (norm2(real(u, real64)) * norm2(real(hv_h, real64)) + norm2(real(hu_h, real64)) * &
                          norm2(real(v, real64)))
    end function symmetry_defect

    ! 100 cycles of new, end_accum, one application and kill leave the live handles and the active memory as they
    ! were. The device releases a buffer when the work that used it completes: each sample waits for the stream.
    subroutine test_lifecycle( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor) :: rec
        type(mlx_array)     :: v, hv
        real(real32)        :: y(fx%n, fx%n, fx%n)
        integer(int64)      :: mem0, mem1
        integer             :: live0, live1, k
        write(*,'(a,a)') 'test_lifecycle ', device_name_now()
        call assemble(fx, rec)
        v  = mlx_from(fixed_volume(fx%n, 3))
        hv = device_apply(rec, v)
        call mlx_to(y, hv)
        call rec%kill()
        call hv%kill()
        call mlx_synchronize()
        live0 = mlx_live_count()
        mem0  = mlx_active_memory()
        do k = 1, NCYCLES
            call assemble(fx, rec)
            hv = device_apply(rec, v)
            call mlx_to(y, hv)
            call rec%kill()
            call hv%kill()
        end do
        call mlx_synchronize()
        live1 = mlx_live_count()
        mem1  = mlx_active_memory()
        call assert_true(live1 == live0, 'reconstructor: 100 cycles of new, end_accum, apply and kill leave '//&
            'the live handles as they were')
        call assert_true(mem1 == mem0, 'reconstructor: 100 cycles of new, end_accum, apply and kill leave '//&
            'the active memory as it was')
    end subroutine test_lifecycle

    ! the five procedures of the operator on host volumes (SIMPLE's dummy lists) against the device forms the engine
    ! solves with, brought to the host: byte for byte, since a host form is its device form between two copies.
    ! apply_normal_kernel, taken with the support set, is held to the operator once the support is cleared, where
    ! the operator is the kernel's product alone, and differs from the masked operator's; mask_mul is held to the
    ! preconditioner's product before end_accum, which is P r
    subroutine test_host_forms( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor)           :: rec
        type(mlx_array)               :: ud, vd, yd
        real(real32)                  :: u(fx%n, fx%n, fx%n), v(fx%n, fx%n, fx%n), ref(fx%n, fx%n, fx%n)
        real(real32)                  :: part(fx%n * fx%n)
        real(real32),     allocatable :: y(:,:,:), hk(:,:,:)
        real(real64)                  :: d, dref
        character(len=:), allocatable :: dev
        dev = ' ('//device_name_now()//')'
        write(*,'(a,a)') 'test_host_forms ', device_name_now()
        u  = fixed_volume(fx%n, 7)
        v  = fixed_volume(fx%n, 8)
        ud = mlx_from(u)
        vd = mlx_from(v)
        call assemble(fx, rec)
        y  = rec%apply_normal(u)
        yd = device_apply(rec, ud)
        call mlx_to(ref, yd)
        call assert_true(same_volume(y, ref) .and. .not. same_volume(y, u), 'reconstructor%apply_normal of a host '//&
            'volume is the device form''s product brought to the host, byte for byte'//dev)
        hk  = rec%apply_normal_kernel(u)
        ref = kernel_reference(rec, ud)
        call assert_true(same_volume(hk, ref) .and. .not. same_volume(hk, y), &
            'reconstructor%apply_normal_kernel of a host volume is the device form''s product (the operator '//&
            'once the support is cleared), byte for byte, and not the masked operator''s'//dev)
        call rec%kill()
        call assemble(fx, rec)
        y  = rec%apply_precond(u)
        yd = device_precond(rec, ud)
        call mlx_to(ref, yd)
        call assert_true(same_volume(y, ref) .and. .not. same_volume(y, u), 'reconstructor%apply_precond of a '//&
            'host volume is the device form''s product brought to the host, byte for byte'//dev)
        d  = rec%dot_real_volume(u, v)
        yd = device_dot(rec, ud, vd)
        call mlx_to(part, yd)
        dref = sum(real(part, real64))
        call assert_true(bits_equal(d, dref) .and. abs(dref) > 0._real64, 'reconstructor%dot_real_volume of host '//&
            'volumes is the device form''s line sums added in double, byte for byte'//dev)
        call rec%kill()
        call rec%new(fx%n)
        call rec%set_window_sphere(real(fx%mskrad, real32))
        y  = u
        call rec%mask_mul(y)
        yd = device_precond(rec, ud)
        call mlx_to(ref, yd)
        call assert_true(same_volume(y, ref) .and. .not. same_volume(y, u), 'reconstructor%mask_mul of a host '//&
            'volume is the device form''s P v (the preconditioner before end_accum), byte for byte'//dev)
        call rec%kill()
    end subroutine test_host_forms

    ! without FFTW the host backend is refused at new with the missing library's message, and makes no reconstructor
    subroutine test_host_refused( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor)       :: rec
        real(real32), allocatable :: y(:,:,:)
        write(*,'(a)') 'test_host_refused'
        call rec%new(fx%n, params=parameters(l_mlx=.false.))
        call assert_true(index(rec%message(), 'reconstructor%new: refused: '//FFTW_MISSING) > 0, &
            'without FFTW reconstructor%new on the host backend is refused: '//rec%message())
        y = rec%apply_normal_kernel(fixed_volume(0, 1))
        call assert_true(size(y) == 0 .and. rec%box == 0, 'without FFTW the refused host backend leaves no reconstructor')
        call rec%kill()
    end subroutine test_host_refused

    ! the host backend's own states: the refusal of a team of no thread; before end_accum the kernel's product
    ! refused, mask_mul and the preconditioner's product P v exactly; no operator on device vectors; the shipped
    ! map of five iterations bit for bit under teams of one, NTEAM and NTEAM_WIDE threads
    subroutine test_host_backend( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor) :: rec
        class(device_work), allocatable :: op
        real(real32)        :: u(fx%n, fx%n, fx%n), pu(fx%n, fx%n, fx%n)
        real(real32)        :: v(fx%n, fx%n, fx%n)
        real(real32),       allocatable :: y(:,:,:), supp(:,:,:), x1(:,:,:), x2(:,:,:), x3(:,:,:)
        real(real64)        :: d1, d4, dref
        integer             :: nthr0
        write(*,'(a)') 'test_host_backend'
        u = fixed_volume(fx%n, 7)
        call rec%new(fx%n, params=parameters(l_mlx=.false., nthr=0))
        call assert_true(index(rec%message(), 'new: refused: the host backend''s team has at least one thread') > 0 &
            .and. rec%box == 0, 'reconstructor%new on the host backend refuses a team of no thread: '//rec%message())
        call rec%new(fx%n, params=parameters(l_mlx=.false.))
        call assert_true(rec%box == fx%n, 'reconstructor%new makes a reconstructor on the host backend: '// &
            rec%message())
        call rec%set_window_sphere(real(fx%mskrad, real32))
        call rec%get_solve_support(supp)
        pu = u * supp
        y  = rec%apply_normal_kernel(u)
        call assert_true(size(y) == 0 .and. index(rec%message(), 'apply_normal_kernel: refused: no kernel has been '// &
            'built') > 0, 'the host backend refuses the kernel''s product before end_accum: '//rec%message())
        y = u
        call rec%mask_mul(y)
        call assert_true(same_volume(y, pu) .and. .not. same_volume(y, u), 'reconstructor%mask_mul on the host '// &
            'backend is P v, bit for bit')
        y = rec%apply_precond(u)
        call assert_true(same_volume(y, pu), 'reconstructor%apply_precond on the host backend is P r before '// &
            'end_accum, bit for bit')
        call rec%get_pcg_operator(op)
        call assert_true(.not. allocated(op) .and. index(rec%message(), 'get_pcg_operator: refused: the host backend '// &
            'has no operator on device vectors') > 0, 'the host backend hands out no operator on device vectors: '// &
            rec%message())
        v     = fixed_volume(fx%n, 8)
        nthr0 = omp_get_max_threads()
        call omp_set_num_threads(1)
        d1 = rec%dot_real_volume(u, v)
        call omp_set_num_threads(NTEAM)
        d4 = rec%dot_real_volume(u, v)
        call omp_set_num_threads(nthr0)
        dref = line_dot(u, v)
        call assert_true(bits_equal(d1, dref) .and. bits_equal(d4, dref) .and. abs(dref) > 0._real64, &
            'reconstructor%dot_real_volume on the host backend is SIMPLE''s line sums (float32 along the first '// &
            'dimension, added in double in line order), bit for bit, under a team of one and of four threads')
        call rec%kill()
        call omp_set_num_threads(1)
        call team_map(fx, x1)
        call omp_set_num_threads(NTEAM)
        call team_map(fx, x2)
        call omp_set_num_threads(NTEAM_WIDE)
        call team_map(fx, x3)
        call omp_set_num_threads(nthr0)
        call assert_true(same_volume(x1, x2) .and. same_volume(x1, x3) .and. nan_maxval(abs(x1)) > 0._real32, &
            &'the host backend''s map of five iterations (its density''s shell sums layer by layer) is the same bit '// &
            &'for bit under a team of one, of four and of ten threads')
    end subroutine test_host_backend

    ! a . b as SIMPLE's dot_real_volume sums it: each line of the first dimension in float32 in index order, the
    ! line sums added in double in line order
    pure real(real64) function line_dot( a, b ) result(d)
        real(real32), intent(in) :: a(:,:,:), b(:,:,:)
        real(real32) :: s
        integer      :: i, j, k
        d = 0._real64
        do k = 1, size(a, 3)
            do j = 1, size(a, 2)
                s = 0._real32
                do i = 1, size(a, 1)
                    s = s + a(i, j, k) * b(i, j, k)
                end do
                d = d + real(s, real64)
            end do
        end do
    end function line_dot

    ! the shipped map of five fixed iterations from zero, the reconstructor made, assembled and killed under the
    ! team in force, with as many threads asked of its transforms
    subroutine team_map( fx, x )
        type(recon_fixture),       intent(in)  :: fx
        real(real32), allocatable, intent(out) :: x(:,:,:)
        type(reconstructor) :: rec
        call rec%new(fx%n, params=parameters(l_mlx=.false., nthr=omp_get_max_threads()))
        call rec%set_window_sphere(real(fx%mskrad, real32))
        call rec%set_lambda_relative(RECON_PCG_LAMBDA_REL)
        call rec%set_raw_accum(fx%b32, fx%d32)
        call rec%end_accum(.true.)
        allocate(x(fx%n, fx%n, fx%n), source=0._real32)
        call rec%solve_accum(x, maxits=5, rtol=0._real32)
        call rec%kill()
    end subroutine team_map

    ! the kernel's product H u of a finalised reconstructor by the device form the engine solves with: the support
    ! is cleared (a non-positive radius), which leaves the operator as the kernel's product alone
    function kernel_reference( rec, ud ) result(ref)
        type(reconstructor), intent(inout) :: rec
        type(mlx_array),     intent(in)    :: ud
        real(real32)    :: ref(rec%box, rec%box, rec%box)
        type(mlx_array) :: yd
        call rec%set_window_sphere(0._real32)
        yd = device_apply(rec, ud)
        call mlx_to(ref, yd)
    end function kernel_reference

    ! whether a host volume has the shape and the bytes of another
    pure logical function same_volume( y, ref )
        real(real32), intent(in) :: y(:,:,:), ref(:,:,:)
        same_volume = .false.
        if( any(shape(y) /= shape(ref)) ) return
        same_volume = all(bits_equal(y, ref))
    end function same_volume

    ! ---- the accumulation on the host backend -------------------------------------------------------------

    ! the fixture made to accumulate its planes on the host backend, the oracle given its own double accumulators
    subroutine accum_fixture( fx )
        type(recon_fixture), intent(inout) :: fx
        fx%l_host  = .true.
        fx%l_accum = .true.
        call oracle_recon_fixture_accum(fx%n, fx%u, fx%b64, fx%d64)
    end subroutine accum_fixture

    ! the fixture's planes (box n, seed): the serial reference against the reconstruction oracle's lattice fed the same
    ! planes (the packed numerator's and density's largest difference over the reference's largest magnitude, within
    ! the accumulators' gate), then the batch walk against the oracle and against the reference's bytes
    subroutine test_accum_oracle( n, seed )
        integer, intent(in) :: n, seed
        type(recon_fixture)            :: fx
        type(reconstructor)            :: rec
        type(oracle_recon_lattice)     :: lat
        type(oracle_grid_plane)        :: plane
        type(recon_fixture_plane)      :: pl
        type(full_accum)               :: ref
        type(sym)                      :: se
        type(ori),         allocatable :: os(:)
        type(fplane_type), allocatable :: planes(:)
        complex(real32),   allocatable :: b(:,:,:)
        real(real32),      allocatable :: d(:,:,:)
        complex(real64),   allocatable :: bp(:,:,:), bo(:,:,:)
        real(real64),      allocatable :: dp(:,:,:), dor(:,:,:), s2(:,:)
        real(real64)                   :: e
        integer                        :: j, hl
        logical                        :: same
        write(*,'(a,i0,a,i0)') 'test_accum_oracle n=', n, ' seed=', seed
        call make_fixture(n, RECON_PCG_MSKRAD_SMALL, seed, fx)
        call accum_fixture(fx)
        call accum_inputs(fx, os, planes)
        se = point_group(1)
        call accum_run(fx, os, se, rec)
        call accumulate_fullrow(rec, os, se, planes, ref)
        call rec%accumulate_batch(planes, size(planes), 1)
        call rec%get_raw_accum(b, d)
        call assert_true(len(rec%message()) == 0, 'reconstructor accumulates the fixture''s planes: '//rec%message())
        hl = rec%hlims(1)
        call rec%kill()
        same = same_half(b, d, ref, hl)
        allocate(s2(n + 1, n + 1), source=1._real64)
        call lat%new(n)
        call plane%new(1, n)
        do j = 1, oracle_recon_fixture_nplanes(fx%u)
            call oracle_recon_fixture_plane(n, fx%u, j, pl)
            call plane%set_data(pl%y, pl%t, s2)
            call plane%set_pose(pl%rot, pl%omega, pl%sh)
            call lat%insert(plane)
        end do
        bo  = lat%packed_numerator()
        dor = lat%packed_density()
        call plane%kill()
        call lat%kill()
        call pack_half(ref%b, ref%d, n, bp, dp)
        e = huge(1._real64)
        if( all(shape(bp) == shape(bo)) ) e = nan_max(nan_maxval(abs(bp - bo)) / nan_maxval(abs(bo)), &
            &nan_maxval(abs(dp - dor)) / nan_maxval(abs(dor)))
        call report('accumulators (reference)', fx, e, tol('accumulators'))
        call assert_true(e <= tol('accumulators'), 'the serial reference''s packed accumulators agree with the '// &
            &'reconstruction oracle''s lattice fed the same planes')
        call pack_half(b, d, n, bp, dp)
        e = huge(1._real64)
        if( all(shape(bp) == shape(bo)) ) e = nan_max(nan_maxval(abs(bp - bo)) / nan_maxval(abs(bo)), &
            &nan_maxval(abs(dp - dor)) / nan_maxval(abs(dor)))
        call report('accumulators', fx, e, tol('accumulators'))
        call assert_true(e <= tol('accumulators'), 'the batch walk''s packed accumulators agree with the '// &
            &'reconstruction oracle''s lattice fed the same planes')
        call assert_true(same, 'the batch walk has the serial reference''s bytes on the rows it stores')
    end subroutine test_accum_oracle

    ! the full-range accumulators b, d (bounds -n .. n, -n .. n - 1, -n .. n - 1 of the padded lattice of 2 n) packed
    ! as the oracle packs: h = 0 .. n first, the Nyquist mate h = n read at -n, k and m by 1 + modulo(k, 2 n)
    subroutine pack_half( b, d, n, bp, dp )
        integer,                      intent(in)  :: n
        complex(real32),              intent(in)  :: b(-n:, -n:, -n:)
        real(real32),                 intent(in)  :: d(-n:, -n:, -n:)
        complex(real64), allocatable, intent(out) :: bp(:,:,:)
        real(real64),    allocatable, intent(out) :: dp(:,:,:)
        integer :: h, k, m, hh
        allocate(bp(n + 1, 2 * n, 2 * n), dp(n + 1, 2 * n, 2 * n))
        do m = -n, n - 1
            do k = -n, n - 1
                do h = 0, n
                    hh = h
                    if( h == n ) hh = -n
                    bp(h + 1, 1 + modulo(k, 2 * n), 1 + modulo(m, 2 * n)) = cmplx(b(hh, k, m), kind=real64)
                    dp(h + 1, 1 + modulo(k, 2 * n), 1 + modulo(m, 2 * n)) = real(d(hh, k, m), real64)
                end do
            end do
        end do
    end subroutine pack_half

    ! SIMPLE's cases of the batch walk on the fixture's planes at box n (seed 1), the point groups c1 and d2: every
    ! case gives the serial reference's bytes on the rows the accumulators store, at the teams of ACC_TEAMS: the walk
    ! by its rule; forced ranges along both indices (one range, three equal ones, one-layer ranges, two unequal
    ! layouts, two-layer ranges at the ends, where windows wrap) with chunks of 1, 3, 7 and all particles; the batch
    ! given in two calls. The batch in reverse order differs; the walk's refusals
    subroutine test_accum_walk( n )
        integer, intent(in) :: n
        type(recon_fixture)            :: fx
        type(reconstructor)            :: rec
        type(full_accum)               :: ref
        type(sym)                      :: se
        type(ori),         allocatable :: os(:)
        type(fplane_type), allocatable :: planes(:)
        complex(real32),   allocatable :: b(:,:,:)
        real(real32),      allocatable :: d(:,:,:)
        integer,           allocatable :: bounds(:)
        character(len=96)              :: label
        integer                        :: ipg, it, idx, il, np, nl, lo, hl, nru, idxu, nthr0, chunks(4)
        write(*,'(a,i0)') 'test_accum_walk n=', n
        nthr0 = omp_get_max_threads()
        call make_fixture(n, RECON_PCG_MSKRAD_SMALL, 1, fx)
        call accum_fixture(fx)
        call accum_inputs(fx, os, planes)
        np     = size(planes)
        chunks = [1, 3, ACC_CUT, np]
        do ipg = 1, 2
            se = point_group(ipg)
            call accum_run(fx, os, se, rec)
            call accumulate_fullrow(rec, os, se, planes, ref)
            nl = rec%wlims(2) - rec%wlims(1) + 1
            lo = rec%wlims(1)
            hl = rec%hlims(1)
            call rec%kill()
            do it = 1, size(ACC_TEAMS)
                call omp_set_num_threads(ACC_TEAMS(it))
                write(label,'(a,i0,a,i0)') 'point group ', ipg, ', team ', ACC_TEAMS(it)
                call accum_run(fx, os, se, rec)
                call rec%accumulate_batch(planes, np, 1, ranges_used=nru, index_used=idxu)
                call rec%get_raw_accum(b, d)
                call rec%kill()
                call assert_true(same_half(b, d, ref, hl) .and. nru >= 1 .and. (idxu == 2 .or. idxu == 3), &
                    &'the walk by its rule has the serial reference''s bytes ('//trim(label)//', '//int_str(nru)// &
                    &' ranges on index '//int_str(idxu)//')')
                do idx = 2, 3
                    do il = 1, 6
                        select case( il )
                            case( 1 )
                                bounds = [lo, lo + nl]
                            case( 2 )
                                bounds = equal_ranges(lo, nl, 3)
                            case( 3 )
                                bounds = equal_ranges(lo, nl, nl)
                            case( 4 )
                                bounds = [lo, lo + 1, lo + nl - 1, lo + nl]
                            case( 5 )
                                bounds = [lo, lo + nl / 2 - 1, lo + nl / 2, lo + nl / 2 + 1, lo + nl]
                            case default
                                bounds = [lo, lo + 2, lo + 4, lo + nl - 4, lo + nl - 2, lo + nl]
                        end select
                        call accum_run(fx, os, se, rec)
                        call rec%accumulate_walk(planes, np, 1, idx_force=idx, bounds_force=bounds, &
                            &chunk_max=chunks(1 + modulo(il - 1, 4)))
                        call rec%get_raw_accum(b, d)
                        call assert_true(same_half(b, d, ref, hl) .and. len(rec%message()) == 0, 'the walk over '// &
                            &'forced ranges has the serial reference''s bytes ('//trim(label)//', index '// &
                            &int_str(idx)//', layout '//int_str(il)//'): '//rec%message())
                        call rec%kill()
                    end do
                end do
                call accum_run(fx, os, se, rec)
                call rec%accumulate_batch(planes(1:ACC_CUT), ACC_CUT, 1)
                call rec%accumulate_batch(planes(ACC_CUT + 1:), np - ACC_CUT, ACC_CUT + 1)
                call rec%get_raw_accum(b, d)
                call rec%kill()
                call assert_true(same_half(b, d, ref, hl), 'the batch given in two calls has the serial '// &
                    &'reference''s bytes ('//trim(label)//')')
            end do
            ! the planted control: the batch in reverse order
            call omp_set_num_threads(NTEAM)
            call accum_run(fx, os, se, rec)
            call rec%accumulate_walk(planes(np:1:-1), np, 1, idx_force=3, bounds_force=equal_ranges(lo, nl, 4))
            call rec%get_raw_accum(b, d)
            call rec%kill()
            call assert_true(.not. same_half(b, d, ref, hl), 'the walk of the batch in reverse order does not have '// &
                &'the serial reference''s bytes (the check sees the order; point group '//int_str(ipg)//')')
        end do
        call omp_set_num_threads(nthr0)
        ! the refusals
        call rec%new(n, params=parameters(l_mlx=.false.))
        call rec%accumulate_batch(planes, np, 1)
        call assert_true(index(rec%message(), 'begin_accum has not been called') > 0, 'the host backend accumulates '// &
            &'nothing before begin_accum: '//rec%message())
        call rec%get_raw_accum(b, d)
        call assert_true(size(b) == 0 .and. index(rec%message(), 'no accumulators are open') > 0, 'get_raw_accum '// &
            &'refuses without open accumulators: '//rec%message())
        call rec%prep_particles(os, weights=os(:)%w)
        call rec%begin_accum()
        call rec%accumulate_batch(planes, np, 2)
        call assert_true(index(rec%message(), 'outside the particles') > 0, 'the batch must lie inside the '// &
            &'particles of prep_particles: '//rec%message())
        call rec%accumulate_walk(planes, np, 1, idx_force=3, bounds_force=[lo + 1, lo + nl])
        call assert_true(index(rec%message(), 'do not cover the lattice') > 0, 'forced ranges cover the lattice: '// &
            &rec%message())
        call rec%accumulate_walk(planes, np, 1, idx_force=1, bounds_force=[lo, lo + nl])
        call assert_true(index(rec%message(), 'the second or the third') > 0, 'the range index is the second or the '// &
            &'third: '//rec%message())
        call rec%get_raw_accum(b, d)
        call assert_true(size(b) > 0 .and. all(abs(b) <= 0._real32) .and. all(abs(d) <= 0._real32), 'refused '// &
            &'batches add nothing')
        call rec%kill()
    end subroutine test_accum_walk

    ! a host reconstructor of the fixture's box with its particles and point group, its accumulators open
    subroutine accum_run( fx, os, se, rec )
        type(recon_fixture), intent(in)    :: fx
        type(ori),           intent(in)    :: os(:)
        type(sym),           intent(in)    :: se
        type(reconstructor), intent(inout) :: rec
        call rec%new(fx%n, params=parameters(l_mlx=.false.))
        call rec%set_sym(se)
        call rec%prep_particles(os, weights=os(:)%w)
        call rec%begin_accum()
    end subroutine accum_run

    ! the point groups of the walk's checks: c1 (1) and d2 (2)
    function point_group( ipg ) result(se)
        integer, intent(in) :: ipg
        type(sym) :: se
        integer   :: g
        se%nsym = merge(1, 4, ipg == 1)
        allocate(se%rmats(3, 3, se%nsym), source=0._real32)
        do g = 1, 3
            se%rmats(g, g, 1) = 1._real32
        end do
        if( se%nsym == 1 ) return
        se%rmats(:, :, 2) = reshape([1._real32, 0._real32, 0._real32, 0._real32, -1._real32, 0._real32, 0._real32, &
            &0._real32, -1._real32], [3, 3])
        se%rmats(:, :, 3) = reshape([-1._real32, 0._real32, 0._real32, 0._real32, 1._real32, 0._real32, 0._real32, &
            &0._real32, -1._real32], [3, 3])
        se%rmats(:, :, 4) = reshape([-1._real32, 0._real32, 0._real32, 0._real32, -1._real32, 0._real32, 0._real32, &
            &0._real32, 1._real32], [3, 3])
    end function point_group

    ! nr ranges of equal thickness over the n layers from lo
    pure function equal_ranges( lo, n, nr ) result(bounds)
        integer, intent(in) :: lo, n, nr
        integer :: bounds(nr + 1), i
        do i = 1, nr + 1
            bounds(i) = lo + ((i - 1) * n) / nr
        end do
    end function equal_ranges

    ! whether the accumulators b, d of get_raw_accum (bounds lims3) have the reference's bytes on the rows the half
    ! stores: hl (hlims(1)) to the last row but one, and the mate at the lowest row (SIMPLE's differing_words)
    pure logical function same_half( b, d, ref, hl )
        complex(real32),  intent(in) :: b(:,:,:)
        real(real32),     intent(in) :: d(:,:,:)
        type(full_accum), intent(in) :: ref
        integer,          intent(in) :: hl
        integer :: i0, ilo, ihi
        same_half = all(shape(b) == shape(ref%b)) .and. all(shape(d) == shape(ref%d))
        if( .not. same_half ) return
        ! b and d are 1-based here; ref keeps the lattice's bounds
        i0  = 1 - lbound(ref%b, 1)
        ilo = hl + i0
        ihi = ubound(ref%b, 1) - 1 + i0
        same_half = all(bits_equal(real(b(ilo:ihi, :, :)), real(ref%b(hl:ihi - i0, :, :)))) .and. &
            &all(bits_equal(aimag(b(ilo:ihi, :, :)), aimag(ref%b(hl:ihi - i0, :, :)))) .and. &
            &all(bits_equal(d(ilo:ihi, :, :), ref%d(hl:ihi - i0, :, :)))
        if( same_half ) same_half = all(bits_equal(real(b(1, :, :)), real(ref%b(lbound(ref%b, 1), :, :)))) .and. &
            &all(bits_equal(aimag(b(1, :, :)), aimag(ref%b(lbound(ref%b, 1), :, :)))) .and. &
            &all(bits_equal(d(1, :, :), ref%d(lbound(ref%d, 1), :, :)))
    end function same_half

    ! SIMPLE's accumulate_fullrow: the planes of particles 1 .. size(planes), each value times its particle's weight
    ! as the toy prepares it, accumulated serially on the full lattice lims3 of rec's geometry in the walk's order
    ! (particle, symmetry copy, rows ascending in h, samples ascending in k, a wrapping window in its place)
    subroutine accumulate_fullrow( rec, os, se, planes, ref )
        type(reconstructor), intent(in)  :: rec
        type(ori),           intent(in)  :: os(:)
        type(sym),           intent(in)  :: se
        type(fplane_type),   intent(in)  :: planes(:)
        type(full_accum),    intent(out) :: ref
        complex(real32) :: c, wv, bval
        real(real32)    :: q, dval, loc(3), rot(3, 3), wx(3), wy(3), wz(3), wyz, w
        integer         :: ib, g, h, k, i0(3), di, dj, dk, hh, kk, mm
        allocate(ref%b(rec%lims3(1, 1):rec%lims3(1, 2), rec%lims3(2, 1):rec%lims3(2, 2), &
            &rec%lims3(3, 1):rec%lims3(3, 2)), source=(0._real32, 0._real32))
        allocate(ref%d(rec%lims3(1, 1):rec%lims3(1, 2), rec%lims3(2, 1):rec%lims3(2, 2), &
            &rec%lims3(3, 1):rec%lims3(3, 2)), source=0._real32)
        do ib = 1, size(planes)
            do g = 1, se%nsym
                rot = matmul(os(ib)%rmat, se%rmats(:, :, g))
                do h = rec%lims2(1, 1), rec%lims2(1, 2)
                    do k = rec%lims2(2, 1), rec%lims2(2, 2)
                        if( h * h + k * k > rec%sqlp ) cycle
                        if( k <= 0 )then
                            c = planes(ib)%cmplx_plane(h, k)
                            q = planes(ib)%ctfsq_plane(h, k)
                        else
                            c = conjg(planes(ib)%cmplx_plane(-h, -k))
                            q = planes(ib)%ctfsq_plane(-h, -k)
                        endif
                        wv   = os(ib)%w * c
                        dval = os(ib)%w * q
                        if( .not. (abs(dval) > 0._real32 .or. abs(real(wv)) > 0._real32 .or. &
                            &abs(aimag(wv)) > 0._real32) ) cycle
                        loc = real(rec%padf, real32) * matmul(real([h, k, 0], real32), rot)
                        i0  = nint(loc) - rec%iwinsz
                        ! a window wholly below the fold, clear of the wrapped Nyquist mate
                        if( i0(1) + rec%wdim - 1 < 0 .and. i0(1) > rec%wlims(1) ) cycle
                        call window_factors(loc, i0 - nint(loc), wx, wy, wz)
                        bval = rec%padsc * cmplx(real(wv), aimag(wv), kind=real32)
                        do dk = 1, rec%wdim
                            mm = rec%wrap(i0(3) + dk - 1)
                            do dj = 1, rec%wdim
                                kk  = rec%wrap(i0(2) + dj - 1)
                                wyz = wy(dj) * wz(dk)
                                do di = 1, rec%wdim
                                    hh = rec%wrap(i0(1) + di - 1)
                                    w  = wx(di) * wyz
                                    ref%b(hh, kk, mm) = ref%b(hh, kk, mm) + w * bval
                                    ref%d(hh, kk, mm) = ref%d(hh, kk, mm) + w * dval
                                end do
                            end do
                        end do
                    end do
                end do
            end do
        end do
    end subroutine accumulate_fullrow

    ! SIMPLE's separable window factors of a location (kbinterpol's apod_vecs_3d_fast): the fast polynomial of each of
    ! the three taps per axis from nint(loc) + off (off = -1), each axis normalised by the reciprocal of its sum
    pure subroutine window_factors( loc, off, wx, wy, wz )
        real(real32), intent(in)  :: loc(3)
        integer,      intent(in)  :: off(3)
        real(real32), intent(out) :: wx(3), wy(3), wz(3)
        real(real32) :: base(3), x(3), p(3), qq(3), u(3)
        integer      :: i, j
        base = real(nint(loc) + off, real32) - loc
        do i = 1, 3
            x = base + real(i - 1, real32)
            qq = (2._real32 / (2._real32 * KBWINSZ)) * x
            u  = max(0._real32, 1._real32 - qq * qq)
            p  = PCG_KB_FAST_COEFFS(14)
            do j = 13, 0, -1
                p = p * u + PCG_KB_FAST_COEFFS(j)
            end do
            p = (1._real32 / (2._real32 * KBWINSZ)) * p
            where( abs(x) > KBWINSZ ) p = 0._real32
            wx(i) = p(1)
            wy(i) = p(2)
            wz(i) = p(3)
        end do
        wx = wx * (1._real32 / sum(wx))
        wy = wy * (1._real32 / sum(wy))
        wz = wz * (1._real32 / sum(wz))
    end subroutine window_factors

    ! through the entry (accumulate_batch), the pixels of the gridding oracle's fixture planes 1 and 2 at box n, the
    ! first in the even half's reconstructor, the second in the odd half's: each stored pixel (h, k < 0) is
    ! accumulated alone, with its Friedel mate, a pixel of its own on the full plane; a pixel (h, 0) with its mate (-h,
    ! 0), stored apart (the accumulators keep the half h >= 0, so one of a pair may deposit for both). A probe is taken
    ! when the accumulators change. Taken: the full disc h**2 + k**2 <= (n/2)**2, each pixel of it, none beyond
    subroutine test_accum_pixels( n )
        integer, intent(in) :: n
        type(reconstructor)          :: rec
        type(oracle_grid_plane)      :: plane
        type(ori)                    :: os(1)
        type(fplane_type)            :: pl(1)
        complex(real64), allocatable :: c(:,:)
        real(real64),    allocatable :: q(:,:)
        complex(real32), allocatable :: b(:,:,:)
        real(real32),    allocatable :: d(:,:,:)
        integer                      :: ip, h, k, r, ntaken, nbeyond, ndisc, nempty
        write(*,'(a,i0)') 'test_accum_pixels n=', n
        r = n / 2
        allocate(c(n + 1, n + 1), q(n + 1, n + 1), pl(1)%cmplx_plane(-r:r, -r:0), pl(1)%ctfsq_plane(-r:r, -r:0))
        pl(1)%nyq = r
        ndisc     = 0
        do k = -r, r
            do h = -r, r
                if( h * h + k * k <= r * r ) ndisc = ndisc + 1
            end do
        end do
        do ip = 1, 2
            call plane%new(ip, n)
            call plane%samples(c, q)
            os(1)%rmat = real(plane%rotation(), real32)
            call rec%new(n, params=parameters(l_mlx=.false.))
            call rec%prep_particles(os)
            ntaken  = 0
            nbeyond = 0
            nempty  = 0
            do k = -r, 0
                do h = -r, r
                    if( k == 0 .and. h < 0 ) cycle
                    pl(1)%cmplx_plane = (0._real32, 0._real32)
                    pl(1)%ctfsq_plane = 0._real32
                    pl(1)%cmplx_plane(h, k) = cmplx(c(h + r + 1, k + r + 1), kind=real32)
                    pl(1)%ctfsq_plane(h, k) = real(q(h + r + 1, k + r + 1), real32)
                    if( k == 0 )then
                        pl(1)%cmplx_plane(-h, k) = cmplx(c(-h + r + 1, k + r + 1), kind=real32)
                        pl(1)%ctfsq_plane(-h, k) = real(q(-h + r + 1, k + r + 1), real32)
                    endif
                    if( q(h + r + 1, k + r + 1) <= 0._real64 )then
                        if( h * h + k * k <= r * r ) nempty = nempty + merge(1, 2, k == 0 .and. h == 0)
                        cycle
                    endif
                    call rec%begin_accum()
                    call rec%accumulate_batch(pl, 1, 1)
                    call rec%get_raw_accum(b, d)
                    if( .not. (any(abs(b) > 0._real32) .or. any(d > 0._real32)) ) cycle
                    if( h * h + k * k > r * r )then
                        nbeyond = nbeyond + 1
                    else
                        ntaken = ntaken + merge(1, 2, k == 0 .and. h == 0)
                    endif
                end do
            end do
            call assert_true(len(rec%message()) == 0, 'the entry accumulates the plane''s pixels: '//rec%message())
            call rec%kill()
            call plane%kill()
            write(*,'(a,i0,a,a,a,i0,a,i0,a,i0,a,i0)') '    plane ', ip, ' (', trim(merge('even', 'odd ', ip == 1)), &
                &' half): pixels taken ', ntaken, ' of the disc''s ', ndisc, ', beyond it ', nbeyond, &
                &', empty samples in it ', nempty
            call assert_true(ntaken == ndisc .and. nbeyond == 0 .and. nempty == 0, 'the entry takes every pixel of '// &
                &'the full disc h**2 + k**2 <= (n/2)**2 of the plane, each Friedel mate its own, and none beyond it')
        end do
    end subroutine test_accum_pixels

    ! the fixture's planes at box n (seed 1, point group c1): at each of the chain's teams the batch walk by its rule,
    ! and a particle at a time, give the serial reference's bytes
    subroutine test_accum_teams( n )
        integer, intent(in) :: n
        type(recon_fixture)            :: fx
        type(reconstructor)            :: rec
        type(full_accum)               :: ref
        type(sym)                      :: se
        type(ori),         allocatable :: os(:)
        type(fplane_type), allocatable :: planes(:)
        complex(real32),   allocatable :: b(:,:,:)
        real(real32),      allocatable :: d(:,:,:)
        integer                        :: it, np, nthr0, nru, hl, i
        character(len=8)               :: t
        write(*,'(a,i0)') 'test_accum_teams n=', n
        nthr0 = omp_get_max_threads()
        call make_fixture(n, RECON_PCG_MSKRAD_SMALL, 1, fx)
        call accum_fixture(fx)
        call accum_inputs(fx, os, planes)
        np = size(planes)
        se = point_group(1)
        call accum_run(fx, os, se, rec)
        call accumulate_fullrow(rec, os, se, planes, ref)
        hl = rec%hlims(1)
        call rec%kill()
        do it = 1, size(CHAIN_TEAMS)
            call omp_set_num_threads(CHAIN_TEAMS(it))
            write(t, '(i0)') CHAIN_TEAMS(it)
            call accum_run(fx, os, se, rec)
            do i = 1, np
                call rec%accumulate_batch(planes(i:i), 1, i)
            end do
            call rec%get_raw_accum(b, d)
            call rec%kill()
            call assert_true(same_half(b, d, ref, hl), 'the walk a particle at a time at a team of '//trim(t)// &
                &' has the serial reference''s bytes')
            call accum_run(fx, os, se, rec)
            call rec%accumulate_batch(planes, np, 1, ranges_used=nru)
            call rec%get_raw_accum(b, d)
            call rec%kill()
            write(*,'(a,a,a,i0,a)') '    team ', trim(t), ': the walk took ', nru, ' ranges'
            call assert_true(same_half(b, d, ref, hl), 'the batch walk at a team of '//trim(t)// &
                &' has the serial reference''s bytes')
        end do
        call omp_set_num_threads(nthr0)
    end subroutine test_accum_teams

    ! the MLX backend refuses the accumulation with its reason
    subroutine test_accum_refused
        type(reconstructor) :: rec
        type(ori)           :: os(1)
        write(*,'(a,a)') 'test_accum_refused ', device_name_now()
        os(1)%rmat = reshape([1._real32, 0._real32, 0._real32, 0._real32, 1._real32, 0._real32, 0._real32, 0._real32, &
            &1._real32], [3, 3])
        call rec%new(RECON_PCG_N_SMALL)
        call rec%prep_particles(os)
        call rec%begin_accum()
        call assert_true(index(rec%message(), 'begin_accum: refused: the accumulation is the host backend''s') > 0, &
            &'the MLX backend refuses begin_accum with its reason: '//rec%message())
        call rec%kill()
    end subroutine test_accum_refused

    ! a whole number as text
    function int_str( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: buf
        write(buf, '(i0)') i
        s = trim(buf)
    end function int_str

    ! ---- the named-only fixture ----------------------------------------------------------------------------

    ! O10 at n = 32: O2 to O5 against the oracle; the operator and the preconditioner on fixed vectors against the
    ! oracle's apply and precond; O7
    subroutine test_operator_n32( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor)        :: rec
        type(oracle_recon_problem) :: prob
        real(real32), allocatable  :: khat(:,:,:), pre(:,:,:), b(:,:,:), env(:,:,:), invenv(:,:,:), y(:,:,:)
        real(real64), allocatable  :: kref(:,:,:), pref(:,:,:), ref(:)
        real(real64)               :: err, eop, epc
        integer                    :: n, m, k
        n = fx%n
        m = 2 * n
        write(*,'(a,i0,a,a)') 'test_operator_n32 seed=', fx%seed, ' ', route_name(fx)
        call prob%new(fx%d64, fx%mskrad, real(RECON_PCG_LAMBDA_REL, real64), .true.)
        call assemble(fx, rec)
        call assert_true(len(rec%message()) == 0, 'reconstructor_n32: the fixture assembles: '//rec%message())
        allocate(khat(n+1, m, m), pre(n+1, m, m), b(n, n, n), env(n, n, n), invenv(n, n, n), y(n, n, n), ref(n**3))
        call rec%copy_spectra(khat, pre)
        call rec%copy_volumes(b, env, invenv)
        kref = prob%kernel()
        err  = nan_maxval(abs(real(khat, real64) - kref(1:n+1, :, :))) / nan_maxval(abs(kref(1:n+1, :, :)))
        call report('kernel', fx, err, tol('kernel'))
        call assert_true(err <= tol('kernel'), 'O10: the kernel spectrum matches the oracle''s at n = 32')
        pref = prob%spectrum()
        call assert_true(all((abs(pre) > 0._real32) .eqv. (abs(pref(1:n+1, :, :)) > 0._real64)), &
            'O10: the preconditioner''s spectrum is zero exactly where the oracle''s is, at n = 32')
        err = nan_maxval(merge(abs(real(pre, real64) - pref(1:n+1, :, :)) / max(abs(pref(1:n+1, :, :)), tiny(1._real64)), &
                               0._real64, abs(pref(1:n+1, :, :)) > 0._real64))
        call report('spectrum', fx, err, tol('spectrum'))
        call assert_true(err <= tol('spectrum'), 'O10: the preconditioner''s spectrum matches the oracle''s at n = 32')
        err = abs(real(rec%get_effective_lambda(), real64) - prob%ridge()) / prob%ridge()
        call report('ridge', fx, err, tol('ridge'))
        call assert_true(err <= tol('ridge'), 'O10: the relative ridge matches the oracle''s at n = 32')
        err = rel2(real(reshape(b, [n**3]), real64), prob%rhs(fx%b64))
        call report('rhs', fx, err, tol('rhs'))
        call assert_true(err <= tol('rhs'), 'O10: the right-hand side matches the oracle''s at n = 32')
        eop = 0._real64
        epc = 0._real64
        do k = 1, NVEC_N32
            call route_product(fx, rec, 'operator', fixed_volume(n, k), y)
            call prob%apply(real(reshape(fixed_volume(n, k), [n**3]), real64), ref)
            eop = max(eop, rel2(real(reshape(y, [n**3]), real64), ref))
            call route_product(fx, rec, 'precond', fixed_volume(n, k), y)
            call prob%precond(real(reshape(fixed_volume(n, k), [n**3]), real64), ref)
            epc = max(epc, rel2(real(reshape(y, [n**3]), real64), ref))
        end do
        call report('operator', fx, eop, tol('operator'))
        call assert_true(eop <= tol('operator'), 'O10: the operator matches the oracle''s apply on fixed vectors')
        call report('precond', fx, epc, tol('precond'))
        call assert_true(epc <= tol('precond'), 'O10: the preconditioner matches the oracle''s on fixed vectors')
        err = symmetry_defect(fx, rec)
        call report('symmetry', fx, err, tol('symmetry'))
        call assert_true(err <= tol('symmetry'), 'O7: the operator is symmetric on fixed vectors at n = 32')
        call rec%kill()
        call prob%kill()
    end subroutine test_operator_n32

end module mlxf_toy_reconstructor_tester
