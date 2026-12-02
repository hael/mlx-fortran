!@descr: the toy reconstructor_pcg's solve gates: iterates against the oracle under rules E, F2, F5 and T, start and ship, repeatability
! The iterate after k iterations is the oracle's solve under fixed k iterations; the step quantity of iteration k
! is |x_k - x_(k-1)| / max(|x_k|, epsilon) from two of them. System R (relative ridge) runs SIMPLE's engine rules
! (E) and rule T past them; system P (SIMPLE's absolute ridge) runs SIMPLE's production, two and five iterations.
! Rule T and the residual floor reach the engine through the operator the toy hands out (get_pcg_operator), the
! opaque device state this tester resolves to the engine's pcg_operator; the same operator gives the testers the
! device forms of the product, the preconditioner and the inner product (device_apply, device_precond, device_dot).
! On the host backend the operator is the reconstructor's five host procedures, which host_operator hands to the
! host engine.
submodule (mlxf_toy_reconstructor_pcg_tester) mlxf_toy_reconstructor_pcg_tester_solve
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_positive_inf, ieee_quiet_nan, ieee_is_finite
use mlxf_test_defs,          only: PCG_LAMBDA, RECON_PCG_RTOL_T, pcg_solver_options
use mlxf_toy_pcg_solver,     only: pcg_solver_outcome, pcg_host_operator => pcg_operator, pcg_host_solve => pcg_solve
use mlxf_toy_pcg_solver_mlx, only: pcg_operator, pcg_solve
use mlxf_oracle_recon_pcg,   only: oracle_recon_support_index, oracle_recon_symmetric_eigenvalues
use mlxf_oracle_pcg,         only: oracle_pcg_cholesky
implicit none

real(real64), parameter :: TWOPI              = 2._real64 * acos(-1._real64)
! SIMPLE's engine rules (E) and production's iterations (F2, F5); rule T's iterations; the residual floor's samples
real(real64), parameter :: RTOL_E             = 1.e-4_real64
real(real64), parameter :: XTOL_E             = 1.5e-2_real64
integer,      parameter :: MAXITS_E           = 50
integer,      parameter :: MAXITS_F           = 5
integer,      parameter :: MAXITS_T           = 200
! the oracle's reasons of the rules judged here: rtol, xtol
integer,      parameter :: REASON_RTOL        = 1
integer,      parameter :: REASON_XTOL        = 2
! the calibration seed: its stop under rule E is reported and not gated (its margin under 5 %)
integer,      parameter :: SEED_STOP_REPORTED = 1

! a reconstructor of the host backend as the host engine's operator, through its public host procedures
type, extends(pcg_host_operator) :: host_operator
    type(reconstructor_pcg), pointer :: client => null()
  contains
    procedure :: size    => host_operator_size
    procedure :: apply   => host_operator_apply
    procedure :: precond => host_operator_precond
    procedure :: dot     => host_operator_dot
end type host_operator

contains

    integer function host_operator_size( self ) result(n)
        class(host_operator), intent(in) :: self
        n = self%client%box**3
    end function host_operator_size

    subroutine host_operator_apply( self, x, y )
        class(host_operator),             intent(inout) :: self
        real(real32), contiguous, target, intent(in)    :: x(:)
        real(real32), contiguous, target, intent(out)   :: y(:)
        real(real32), pointer :: x3(:,:,:), y3(:,:,:)
        x3(1:self%client%box, 1:self%client%box, 1:self%client%box) => x
        y3(1:self%client%box, 1:self%client%box, 1:self%client%box) => y
        y3 = self%client%apply_normal(x3)
    end subroutine host_operator_apply

    subroutine host_operator_precond( self, r, z )
        class(host_operator),             intent(inout) :: self
        real(real32), contiguous, target, intent(in)    :: r(:)
        real(real32), contiguous, target, intent(out)   :: z(:)
        real(real32), pointer :: r3(:,:,:), z3(:,:,:)
        r3(1:self%client%box, 1:self%client%box, 1:self%client%box) => r
        z3(1:self%client%box, 1:self%client%box, 1:self%client%box) => z
        z3 = self%client%apply_precond(r3)
    end subroutine host_operator_precond

    real(real64) function host_operator_dot( self, a, b ) result(value)
        class(host_operator),             intent(in) :: self
        real(real32), contiguous, target, intent(in) :: a(:), b(:)
        real(real32), pointer :: a3(:,:,:), b3(:,:,:)
        a3(1:self%client%box, 1:self%client%box, 1:self%client%box) => a
        b3(1:self%client%box, 1:self%client%box, 1:self%client%box) => b
        value = self%client%dot_real_volume(a3, b3)
    end function host_operator_dot

    ! the helpers the module shares with this submodule have their bodies here: gfortran 15 on Linux gives a
    ! private procedure whose body is in the module internal linkage, which a submodule cannot link to
    ! the tolerance of a named gate: frozen, or its ceiling while it is not
    module function tol( name ) result(t)
        character(len=*), intent(in) :: name
        real(real64) :: t
        integer      :: k
        t = -1._real64
        do k = 1, size(RECON_PCG_TOLERANCES)
            if( trim(RECON_PCG_TOLERANCES(k)%name) /= name ) cycle
            t = RECON_PCG_TOLERANCES(k)%ceiling
            if( RECON_PCG_TOLERANCES(k)%frozen > 0._real64 ) t = RECON_PCG_TOLERANCES(k)%frozen
        end do
    end function tol

    ! the toy's assembly of a fixture under system R (relative ridge) up to end_accum, on the fixture's backend: the
    ! summed accumulators handed over, or the fixture's planes accumulated (one batch, the walk by its rule)
    module subroutine assemble( fx, rec )
        type(recon_fixture),     intent(in)    :: fx
        type(reconstructor_pcg), intent(inout) :: rec
        call rec%new(fx%n, params=parameters(l_mlx=.not. fx%l_host))
        call rec%set_window_sphere(real(fx%mskrad, real32))
        call rec%set_lambda_relative(RECON_PCG_LAMBDA_REL)
        call fill_accum(fx, rec)
        call rec%end_accum(.true.)
    end subroutine assemble

    ! the fixture's accumulators into a new reconstructor: handed over summed, or its planes accumulated in one
    ! batch (the walk by its rule)
    subroutine fill_accum( fx, rec )
        type(recon_fixture),     intent(in)    :: fx
        type(reconstructor_pcg), intent(inout) :: rec
        type(ori),         allocatable :: os(:)
        type(fplane_type), allocatable :: planes(:)
        if( fx%l_accum )then
            call accum_inputs(fx, os, planes)
            call rec%prep_particles(os, weights=os(:)%w)
            call rec%begin_accum()
            call rec%accumulate_batch(planes, size(planes), 1)
        else
            call rec%set_raw_accum(fx%b32, fx%d32)
        endif
    end subroutine fill_accum

    module subroutine accum_inputs( fx, os, planes )
        type(recon_fixture),            intent(in)  :: fx
        type(ori),         allocatable, intent(out) :: os(:)
        type(fplane_type), allocatable, intent(out) :: planes(:)
        type(recon_fixture_plane) :: pl
        complex(real64)           :: y(-fx%n/2:fx%n/2, -fx%n/2:fx%n/2)
        real(real64)              :: t(-fx%n/2:fx%n/2, -fx%n/2:fx%n/2), phi
        integer                   :: j, h, k, r, np
        r  = fx%n / 2
        np = oracle_recon_fixture_nplanes(fx%u)
        allocate(os(np), planes(np), pl%y(-r:r, -r:r), pl%t(-r:r, -r:r))
        do j = 1, np
            call oracle_recon_fixture_plane(fx%n, fx%u, j, pl)
            y = pl%y
            t = pl%t
            os(j)%rmat = real(pl%rot, real32)
            os(j)%w    = real(pl%omega, real32)
            allocate(planes(j)%cmplx_plane(-r:r, -r:0), planes(j)%ctfsq_plane(-r:r, -r:0))
            planes(j)%nyq         = r
            planes(j)%cmplx_plane = (0._real32, 0._real32)
            planes(j)%ctfsq_plane = 0._real32
            do k = -r, 0
                do h = -r, r
                    if( h * h + k * k > r * r ) cycle
                    phi = TWOPI * (real(h, real64) * pl%sh(1) + real(k, real64) * pl%sh(2)) / real(fx%n, real64)
                    planes(j)%cmplx_plane(h, k) = cmplx(t(h, k) * exp(cmplx(0._real64, -phi, real64)) * y(h, k), kind=real32)
                    planes(j)%ctfsq_plane(h, k) = real(t(h, k)**2, real32)
                end do
            end do
        end do
    end subroutine accum_inputs

    ! a fixed vector of the n-cube from integers
    module function fixed_volume( n, k ) result(v)
        integer, intent(in) :: n, k
        real(real32) :: v(n, n, n)
        real(real64) :: w(n**3)
        integer      :: i
        do i = 1, n**3
            w(i) = real(modulo(5 * i + 11 * k, 17) - 8, real64) / 8._real64 + real(modulo(i * k, 7), real64) / 14._real64
        end do
        v = real(reshape(w, [n, n, n]), real32)
    end function fixed_volume

    ! a relative error in the 2-norm, +Inf when the result is not finite
    module function rel2( a, ref ) result(e)
        real(real64), intent(in) :: a(:), ref(:)
        real(real64) :: e
        e = huge(1._real64)
        if( nan_maxval(abs(a)) < huge(1._real64) ) e = norm2(a - ref) / norm2(ref)
    end function rel2

    module subroutine report( label, fx, err, limit )
        character(len=*),    intent(in) :: label
        type(recon_fixture), intent(in) :: fx
        real(real64),        intent(in) :: err, limit
        write(*,'(a,a,a,i0,a,i0,a,a,a,es12.5,a,es10.3)') '    error ', label, ' n=', fx%n, ' seed=', fx%seed, ' ', &
            route_name(fx), ': ', err, ' tol ', limit
    end subroutine report

    module function device_name_now() result(name)
        use mlxf, only: mlx_default_device
        character(len=:), allocatable :: name
        name = device_name(mlx_default_device())
    end function device_name_now

    module function route_name( fx ) result(name)
        type(recon_fixture), intent(in) :: fx
        character(len=:), allocatable :: name
        if( fx%l_accum )then
            name = 'host accumulated'
        else if( fx%l_host )then
            name = 'host'
        else
            name = device_name_now()
        endif
    end function route_name

    ! H x by the reconstructor's operator on the device (P H P with a support), unevaluated
    module function device_apply( rec, x ) result(y)
        type(reconstructor_pcg), target, intent(inout) :: rec
        type(mlx_array),                 intent(in)    :: x
        type(mlx_array)                 :: y
        class(device_work), allocatable :: op
        call rec%get_pcg_operator(op)
        if( .not. allocated(op) ) return
        select type( op )
            class is( pcg_operator )
                call op%apply(x, y)
        end select
        call op%kill()
        deallocate(op)
    end function device_apply

    ! the preconditioner's product by the reconstructor's operator on the device, unevaluated
    module function device_precond( rec, r ) result(z)
        type(reconstructor_pcg), target, intent(inout) :: rec
        type(mlx_array),                 intent(in)    :: r
        type(mlx_array)                 :: z
        class(device_work), allocatable :: op
        call rec%get_pcg_operator(op)
        if( .not. allocated(op) ) return
        select type( op )
            class is( pcg_operator )
                call op%precond(r, z)
        end select
        call op%kill()
        deallocate(op)
    end function device_precond

    ! the device half of a . b by the reconstructor's operator: the partial sums of the lines, unevaluated
    module function device_dot( rec, a, b ) result(d)
        type(reconstructor_pcg), target, intent(inout) :: rec
        type(mlx_array),                 intent(in)    :: a, b
        type(mlx_array)                 :: d
        class(device_work), allocatable :: op
        call rec%get_pcg_operator(op)
        if( .not. allocated(op) ) return
        select type( op )
            class is( pcg_operator )
                d = op%dot(a, b)
        end select
        call op%kill()
        deallocate(op)
    end function device_dot

    ! the oracle's iterates u(:, k), k = 0 .. kmax, of fixed solves from zero, and their step quantities
    subroutine oracle_iterates( prob, b, kmax, u, step )
        type(oracle_recon_problem), intent(inout) :: prob
        real(real64),               intent(in)    :: b(:)
        integer,                    intent(in)    :: kmax
        real(real64), allocatable,  intent(out)   :: u(:,:), step(:)
        real(real64), allocatable :: h(:)
        integer                   :: k, info(2)
        allocate(u(size(b), 0:kmax), step(kmax))
        u = 0._real64
        do k = 1, kmax
            call prob%set_rules(0._real64, 0._real64, k)
            call prob%solve(b, u(:, k), h, info)
            step(k) = norm2(u(:, k) - u(:, k-1)) / max(norm2(u(:, k)), epsilon(1._real64))
        end do
    end subroutine oracle_iterates

    ! the toy's shipped map after k fixed iterations from x0 (a shipped map)
    subroutine toy_iterate( rec, x0, k, x, outcome )
        type(reconstructor_pcg),  intent(inout) :: rec
        real(real32),             intent(in)    :: x0(:,:,:)
        integer,                  intent(in)    :: k
        real(real32),             intent(out)   :: x(:,:,:)
        type(pcg_solver_outcome), intent(out)   :: outcome
        x = x0
        call rec%solve_accum(x, maxits=k, rtol=0._real32, outcome=outcome)
    end subroutine toy_iterate

    ! the system P of a fixture: SIMPLE's absolute ridge, the same support and accumulators (or planes)
    subroutine assemble_production( fx, rec )
        type(recon_fixture),     intent(in)    :: fx
        type(reconstructor_pcg), intent(inout) :: rec
        call rec%new(fx%n, lambda=PCG_LAMBDA, params=parameters(l_mlx=.not. fx%l_host))
        call rec%set_window_sphere(real(fx%mskrad, real32))
        call fill_accum(fx, rec)
        call rec%end_accum(.true.)
    end subroutine assemble_production

    ! the iterates of k = 1 .. kmax against the oracle's shipped ones, the largest relative error
    real(real64) function iterate_error( rec, prob, u, kmax, n ) result(e)
        type(reconstructor_pcg),    intent(inout) :: rec
        type(oracle_recon_problem), intent(in)    :: prob
        real(real64),               intent(in)    :: u(:, 0:)
        integer,                    intent(in)    :: kmax, n
        type(pcg_solver_outcome) :: oc
        real(real32)             :: x(n, n, n), z(n, n, n)
        integer                  :: k
        z = 0._real32
        e = 0._real64
        do k = 1, kmax
            call toy_iterate(rec, z, k, x, oc)
            e = max(e, rel2(real(reshape(x, [n**3]), real64), prob%ship(u(:, k))))
        end do
    end function iterate_error

    ! the residual and step histories of a toy outcome against the oracle's, the largest absolute differences
    ! (residual, step); +infinity for both when a history is missing, shorter than kmax or holds a value that is
    ! not finite, so that no tolerance accepts a corrupt history
    function history_errors( oc, hist, step, kmax ) result(e)
        type(pcg_solver_outcome), intent(in) :: oc
        real(real64),             intent(in) :: hist(0:), step(:)
        integer,                  intent(in) :: kmax
        real(real64) :: e(2)
        e = ieee_value(1._real64, ieee_positive_inf)
        if( .not. allocated(oc%rel_residual_history) ) return
        if( .not. allocated(oc%rel_update_history) ) return
        if( size(oc%rel_residual_history) < kmax .or. size(oc%rel_update_history) < kmax ) return
        if( ubound(hist, 1) < kmax .or. size(step) < kmax ) return
        if( .not. all(ieee_is_finite(oc%rel_residual_history(1:kmax))) ) return
        if( .not. all(ieee_is_finite(oc%rel_update_history(1:kmax))) ) return
        e = 0._real64
        if( kmax < 1 ) return
        e(1) = nan_maxval(abs(real(oc%rel_residual_history(1:kmax), real64) - hist(1:kmax)))
        e(2) = nan_maxval(abs(real(oc%rel_update_history(1:kmax), real64) - step(1:kmax)))
    end function history_errors

    ! the comparator's negative controls: on copies of a real outcome (system P, five iterations) with one NaN
    ! planted at the first, a middle and the last entry of each history, history_errors gives +infinity; a
    ! missing and a short history give it too; the outcome as it is compares finite against itself
    module subroutine test_history_controls( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor_pcg)   :: rec
        type(pcg_solver_outcome)  :: oc, bad
        real(real32), allocatable :: x(:,:,:), z(:,:,:)
        real(real64)              :: hist(0:MAXITS_F), step(MAXITS_F), e(2)
        real(real32)              :: nan32
        integer                   :: pos(3), ih, ip
        character(len=8)          :: where_(3)
        write(*,'(a,a)') 'test_history_controls ', route_name(fx)
        allocate(x(fx%n, fx%n, fx%n), z(fx%n, fx%n, fx%n))
        z = 0._real32
        call assemble_production(fx, rec)
        call toy_iterate(rec, z, MAXITS_F, x, oc)
        call rec%kill()
        call assert_true(oc%iteration_count == MAXITS_F, 'history controls: the outcome holds five iterations')
        if( oc%iteration_count /= MAXITS_F ) return
        hist(0)  = 1._real64
        hist(1:) = real(oc%rel_residual_history(1:MAXITS_F), real64)
        step     = real(oc%rel_update_history(1:MAXITS_F), real64)
        e = history_errors(oc, hist, step, MAXITS_F)
        call assert_true(all(e <= 0._real64), 'history controls: a sound outcome compares finite, at zero from itself')
        nan32  = ieee_value(1._real32, ieee_quiet_nan)
        pos    = [1, (MAXITS_F + 1) / 2, MAXITS_F]
        where_ = [character(len=8) :: 'first', 'middle', 'last']
        do ih = 1, 2
            do ip = 1, 3
                bad = oc
                if( ih == 1 ) bad%rel_residual_history(pos(ip)) = nan32
                if( ih == 2 ) bad%rel_update_history(pos(ip)) = nan32
                e = history_errors(bad, hist, step, MAXITS_F)
                call assert_true(all(e > huge(1._real64)), 'history controls: a NaN at the '//trim(where_(ip))//&
                    ' entry of the '//trim(merge('residual', 'update  ', ih == 1))//' history gives +infinity')
            end do
        end do
        bad = oc
        deallocate(bad%rel_update_history)
        e = history_errors(bad, hist, step, MAXITS_F)
        call assert_true(all(e > huge(1._real64)), 'history controls: a missing update history gives +infinity')
        bad = oc
        bad%rel_residual_history = oc%rel_residual_history(1:MAXITS_F-1)
        e = history_errors(bad, hist, step, MAXITS_F)
        call assert_true(all(e > huge(1._real64)), 'history controls: a short residual history gives +infinity')
    end subroutine test_history_controls

    ! the small fixture on one device: O9; gate (a) under rule E on system R (the stop iteration and reason, every
    ! iterate, residual and step); gate (a') under F2 and F5 on system P; start and ship; gate (b) under rule T, or
    ! while rule T's tolerance is unmeasured, the lowest true residual of 200 iterations
    module subroutine test_solve_small( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor_pcg), target :: rec
        type(oracle_recon_problem)      :: probr, probp
        type(pcg_solver_outcome)        :: oc
        real(real64), allocatable       :: b(:), u(:,:), step(:), hist(:), hist_e(:), x0(:)
        real(real32), allocatable       :: x(:,:,:), z(:,:,:), xs(:,:,:), bt(:,:,:), env(:,:,:), invenv(:,:,:)
        real(real64)                    :: e, eres, estep, eh(2)
        integer                         :: n, info(2), kstop
        n = fx%n
        write(*,'(a,i0,a,a)') 'test_solve_small seed=', fx%seed, ' ', route_name(fx)
        allocate(x(n, n, n), z(n, n, n), xs(n, n, n), bt(n, n, n), env(n, n, n), invenv(n, n, n))
        z = 0._real32
        call probr%new(fx%d64, fx%mskrad, real(RECON_PCG_LAMBDA_REL, real64), .true.)
        call probp%new(fx%d64, fx%mskrad, real(PCG_LAMBDA, real64), .false.)
        b = probr%rhs(fx%b64)
        ! gate (a): rule E on system R
        x0 = 0._real64 * b
        call probr%set_rules(RTOL_E, XTOL_E, MAXITS_E)
        call probr%solve(b, x0, hist_e, info)
        kstop = info(1)
        call oracle_iterates(probr, b, kstop, u, step)
        call assemble(fx, rec)
        x = 0._real32
        call rec%solve_accum(x, maxits=MAXITS_E, rtol=real(RTOL_E, real32), outcome=oc)
        write(*,'(a,i0,a,a,a,i0,a,i0)') '    rule E seed=', fx%seed, ': toy ', trim(oc%stop_reason), ' at ', &
            oc%iteration_count, ', oracle reason ', info(2)
        if( fx%seed /= SEED_STOP_REPORTED )then
            call assert_true(oc%iteration_count == kstop, '(a): the device stops at the oracle''s iteration under rule E')
            call assert_true((trim(oc%stop_reason) == 'xtol' .and. info(2) == REASON_XTOL) .or. &
                (trim(oc%stop_reason) == 'rtol' .and. info(2) == REASON_RTOL), '(a): the device stops by the oracle''s test')
        endif
        eh    = history_errors(oc, hist_e, step, min(kstop, oc%iteration_count))
        eres  = eh(1)
        estep = eh(2)
        call report('residual history E', fx, eres, tol('residual history'))
        call assert_true(eres <= tol('residual history'), '(a): the residual history agrees with the oracle''s (rule E)')
        call report('step E', fx, estep, tol('step'))
        call assert_true(estep <= tol('step'), '(a): the step quantities agree with the oracle''s (rule E)')
        e = iterate_error(rec, probr, u, kstop, n)
        call report('iterate E', fx, e, tol('iterate'))
        call assert_true(e <= tol('iterate'), '(a): every iterate up to the stop agrees with the oracle''s (rule E)')
        ! O9: the device half of the inner product finished in double
        e = dot_error(fx, rec)
        call report('dot', fx, e, tol('dot'))
        call assert_true(e <= tol('dot'), 'O9: dot_real_volume finished in double matches the host''s double sum')
        ! start and ship: a shipped map as the start, two iterations, the map shipped
        call rec%copy_volumes(bt, env, invenv)
        xs = fixed_volume(n, 4) * rec%window
        call toy_iterate(rec, xs, 2, x, oc)
        x0 = probr%start(real(reshape(xs, [n**3]), real64))
        call probr%set_rules(0._real64, 0._real64, 2)
        call probr%solve(b, x0, hist, info)
        e = rel2(real(reshape(x, [n**3]), real64), probr%ship(x0))
        call report('start and ship', fx, e, tol('iterate'))
        call assert_true(e <= tol('iterate'), 'start and ship: a shipped start is divided by the window and the map '//&
            'shipped with the window once, as the oracle''s')
        call rule_t(fx, rec, probr, bt)
        call rec%kill()
        ! gate (a'): system P under F2 and F5, iterates k = 1 .. 5
        call oracle_iterates(probp, b, MAXITS_F, u, step)
        x0 = 0._real64 * b
        call probp%set_rules(0._real64, 0._real64, MAXITS_F)
        call probp%solve(b, x0, hist, info)
        call assemble_production(fx, rec)
        call toy_iterate(rec, z, MAXITS_F, x, oc)
        call assert_true(trim(oc%stop_reason) == 'fixed_iterations' .and. oc%iteration_count == MAXITS_F, &
            '(a''): F5 runs exactly five iterations')
        eh   = history_errors(oc, hist, step, MAXITS_F)
        eres = eh(1)
        call report('residual history F5', fx, eres, tol('residual history'))
        call assert_true(eres <= tol('residual history'), '(a''): the residual history agrees with the oracle''s (F5)')
        e = iterate_error(rec, probp, u, MAXITS_F, n)
        call report('iterate F5', fx, e, tol('iterate'))
        call assert_true(e <= tol('iterate'), '(a''): iterates 1 to 5 agree with the oracle''s on system P')
        call toy_iterate(rec, z, 2, x, oc)
        call assert_true(trim(oc%stop_reason) == 'fixed_iterations' .and. oc%iteration_count == 2, &
            '(a''): F2 runs exactly two iterations')
        call rec%kill()
        call probr%kill()
        call probp%kill()
    end subroutine test_solve_small

    ! O9: the operator's inner product of two fixed vectors on the device, its partial sums added in double, against
    ! the host's double sum
    real(real64) function dot_error( fx, rec ) result(e)
        type(recon_fixture),             intent(in)    :: fx
        type(reconstructor_pcg), target, intent(inout) :: rec
        type(mlx_array) :: ud, vd, d
        real(real32)    :: u(fx%n, fx%n, fx%n), v(fx%n, fx%n, fx%n), part(fx%n * fx%n)
        real(real64)    :: ref, val
        u = fixed_volume(fx%n, 5)
        v = fixed_volume(fx%n, 6)
        if( fx%l_host )then
            val = rec%dot_real_volume(u, v)
        else
            ud  = mlx_from(u)
            vd  = mlx_from(v)
            d   = device_dot(rec, ud, vd)
            call mlx_to(part, d)
            val = sum(real(part, real64))
        endif
        ref = sum(real(u, real64) * real(v, real64))
        e   = abs(val - ref) / abs(ref)
    end function dot_error

    ! the device's iterate u (not shipped) after a solve of the toy's operator from zero under the given rules
    subroutine engine_solve( rec, bt, opts, u, outcome )
        type(reconstructor_pcg), target, intent(inout) :: rec
        real(real32),                    intent(in)    :: bt(:,:,:)
        type(pcg_solver_options),        intent(in)    :: opts
        real(real64),                    intent(out)   :: u(:)
        type(pcg_solver_outcome),        intent(out)   :: outcome
        class(device_work), allocatable :: op
        type(mlx_array)                 :: bd, xd
        real(real32)                    :: y(size(u))
        bd = mlx_from(bt)
        xd = mlx_from(0._real32 * bt)
        call rec%get_pcg_operator(op)
        if( allocated(op) )then
            select type( op )
                class is( pcg_operator )
                    call pcg_solve(op, bd, xd, opts, outcome)
            end select
            call op%kill()
            deallocate(op)
        endif
        call mlx_to(y, xd)
        u = real(y, real64)
    end subroutine engine_solve

    ! the host backend's iterate u (not shipped) after a solve by the host engine from zero under the given rules
    subroutine engine_solve_host( rec, bt, opts, u, outcome )
        type(reconstructor_pcg), target, intent(inout) :: rec
        real(real32),                    intent(in)    :: bt(:,:,:)
        type(pcg_solver_options),        intent(in)    :: opts
        real(real64),                    intent(out)   :: u(:)
        type(pcg_solver_outcome),        intent(out)   :: outcome
        type(host_operator) :: op
        real(real32)        :: bv(size(u)), y(size(u))
        op%client => rec
        bv = reshape(bt, [size(u)])
        y  = 0._real32
        call pcg_host_solve(op, bv, y, opts, outcome)
        u = real(y, real64)
    end subroutine engine_solve_host

    ! the true residual of the device's u against the device's own right-hand side, by the explicit matrix
    real(real64) function true_residual( hd, bv, u ) result(r)
        real(real64), intent(in) :: hd(:,:), bv(:), u(:)
        r = norm2(bv - matmul(hd, u)) / norm2(bv)
    end function true_residual

    ! the explicit operator of system R with the oracle's dense matrices
    subroutine dense_operator( prob, fx, hd )
        type(oracle_recon_problem), intent(in)  :: prob
        type(recon_fixture),        intent(in)  :: fx
        real(real64), allocatable,  intent(out) :: hd(:,:)
        real(real64), allocatable :: pd(:,:)
        integer                   :: n
        n = fx%n
        allocate(hd(n**3, n**3), pd(n**3, n**3))
        call oracle_recon_dense_matrices(prob%kernel(), oracle_recon_reference_spectrum(fx%d64, n), prob%ridge(), hd, pd)
    end subroutine dense_operator

    ! gate (b): rule T on system R (no step test, at most 200 iterations; with rtol_t unfrozen exactly 200): the true
    ! residual by the explicit matrix against the device's own right-hand side, the reported residual's distance from
    ! it, the solution's from Cholesky on the support block; gated only once rtol_t is frozen, reported until then
    subroutine rule_t( fx, rec, prob, bt )
        type(recon_fixture),        intent(in)    :: fx
        type(reconstructor_pcg),    intent(inout) :: rec
        type(oracle_recon_problem), intent(in)    :: prob
        real(real32),               intent(in)    :: bt(:,:,:)
        type(pcg_solver_options)  :: opts
        type(pcg_solver_outcome)  :: oc
        real(real64), allocatable :: hd(:,:), u(:), bv(:), hs(:,:), xs(:), ev(:)
        integer,      allocatable :: idx(:)
        real(real64)              :: r, minpivot, erep, esol, cond
        call dense_operator(prob, fx, hd)
        bv = real(reshape(bt, [size(bt)]), real64)
        allocate(u(size(bv)))
        opts%maxits = MAXITS_T
        opts%rtol   = real(RECON_PCG_RTOL_T, real32)
        opts%xtol   = 0._real32
        if( fx%l_host )then
            call engine_solve_host(rec, bt, opts, u, oc)
        else
            call engine_solve(rec, bt, opts, u, oc)
        endif
        r    = true_residual(hd, bv, u)
        erep = abs(real(oc%final_rel_residual, real64) - r)
        idx  = oracle_recon_support_index(fx%n)
        hs   = hd(idx, idx)
        allocate(xs(size(idx)))
        call oracle_pcg_cholesky(hs, bv(idx), xs, minpivot)
        ev   = oracle_recon_symmetric_eigenvalues(hs)
        cond = maxval(ev) / minval(ev)
        esol = norm2(u(idx) - xs) / norm2(xs)
        write(*,'(a,i0,a,a,a,a,a,i0,a,es12.5,a,es12.5,a,es12.5,a,es10.3)') '    rule T seed=', fx%seed, ' ', &
            route_name(fx), ': ', trim(oc%stop_reason), ' at ', oc%iteration_count, ', true residual ', r, &
            ', |reported - true| ', erep, ', solution against Cholesky ', esol, ', cond ', cond
        if( .not. (RECON_PCG_RTOL_T > 0._real64) ) return
        call assert_true(trim(oc%stop_reason) == 'rtol' .and. r <= RECON_PCG_RTOL_T, &
            '(b): rule T stops on rtol with a true residual of at most rtol_t')
        call assert_true(erep <= 0.1_real64 * RECON_PCG_RTOL_T, '(b): the reported residual agrees with the true one')
        call assert_true(esol <= min(1.e-3_real64, 10._real64 * RECON_PCG_RTOL_T * cond), &
            '(b): the solution agrees with Cholesky on the support block')
    end subroutine rule_t

    ! decision 17's fast form: the assembly under rule E three times from new to kill on one device, the map and
    ! both histories bit for bit, the count and the reason equal
    module subroutine test_repeatability( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor_pcg)   :: rec
        type(pcg_solver_outcome)  :: oc, oc1
        real(real32), allocatable :: x(:,:,:), x1(:,:,:)
        integer                   :: rep
        logical                   :: same
        write(*,'(a,a)') 'test_repeatability ', route_name(fx)
        allocate(x(fx%n, fx%n, fx%n))
        same = .true.
        do rep = 1, 3
            call assemble(fx, rec)
            x = 0._real32
            call rec%solve_accum(x, maxits=MAXITS_E, rtol=real(RTOL_E, real32), outcome=oc)
            call rec%kill()
            if( rep == 1 )then
                x1  = x
                oc1 = oc
                cycle
            endif
            same = same .and. all(bits_equal(x, x1)) .and. oc%iteration_count == oc1%iteration_count .and. &
                   trim(oc%stop_reason) == trim(oc1%stop_reason)
            if( same ) same = all(bits_equal(oc%rel_residual_history, oc1%rel_residual_history)) .and. &
                              all(bits_equal(oc%rel_update_history, oc1%rel_update_history))
        end do
        call assert_true(same, 'decision 17: three assemblies under rule E give the map, the residual and update '//&
            'histories bit for bit, the same count and reason')
    end subroutine test_repeatability

    ! the named-only fixture: gate (a) under rule E at k = 1, 2, 5 and the stop, the final true residual by the
    ! oracle's apply; gate (a') on system P, k = 1 .. 5
    module subroutine test_solve_n32( fx )
        type(recon_fixture), intent(in) :: fx
        type(reconstructor_pcg), target :: rec
        type(oracle_recon_problem)      :: probr, probp
        type(pcg_solver_outcome)        :: oc
        type(pcg_solver_options)        :: opts
        real(real64), allocatable       :: b(:), xo(:), hist_e(:), hist(:), u(:), hu(:), up(:,:), step(:)
        real(real32), allocatable       :: x(:,:,:), z(:,:,:), bt(:,:,:), env(:,:,:), invenv(:,:,:)
        real(real64)                    :: e, ek, eres, eh(2), r
        integer                         :: n, info(2), kstop, ks(4), i
        n = fx%n
        write(*,'(a,i0,a,a)') 'test_solve_n32 seed=', fx%seed, ' ', route_name(fx)
        allocate(x(n, n, n), z(n, n, n), bt(n, n, n), env(n, n, n), invenv(n, n, n), hu(n**3))
        z = 0._real32
        call probr%new(fx%d64, fx%mskrad, real(RECON_PCG_LAMBDA_REL, real64), .true.)
        b  = probr%rhs(fx%b64)
        xo = 0._real64 * b
        call probr%set_rules(RTOL_E, XTOL_E, MAXITS_E)
        call probr%solve(b, xo, hist_e, info)
        kstop = info(1)
        call assemble(fx, rec)
        x = 0._real32
        call rec%solve_accum(x, maxits=MAXITS_E, rtol=real(RTOL_E, real32), outcome=oc)
        write(*,'(a,i0,a,a,a,i0,a,i0,a,i0)') '    rule E n=32 seed=', fx%seed, ': toy ', trim(oc%stop_reason), ' at ', &
            oc%iteration_count, ', oracle reason ', info(2), ' at ', kstop
        call assert_true(oc%iteration_count == kstop, '(a): at n = 32 the device stops at the oracle''s iteration')
        call assert_true((trim(oc%stop_reason) == 'xtol' .and. info(2) == REASON_XTOL) .or. &
            (trim(oc%stop_reason) == 'rtol' .and. info(2) == REASON_RTOL), '(a): at n = 32 the device stops by the '//&
            'oracle''s test')
        e = ieee_value(1._real64, ieee_positive_inf)
        if( allocated(oc%rel_residual_history) )then
            if( size(oc%rel_residual_history) >= min(oc%iteration_count, kstop) )then
                e = 0._real64
                do i = 1, min(oc%iteration_count, kstop)
                    e = nan_max(e, abs(real(oc%rel_residual_history(i), real64) - hist_e(i+1)))
                end do
            endif
        endif
        call report('residual history E', fx, e, tol('residual history'))
        call assert_true(e <= tol('residual history'), '(a): at n = 32 the residual history agrees with the oracle''s')
        ks = [1, 2, 5, kstop]
        e  = 0._real64
        do i = 1, 4
            call toy_iterate(rec, z, ks(i), x, oc)
            xo = 0._real64 * b
            call probr%set_rules(0._real64, 0._real64, ks(i))
            call probr%solve(b, xo, hist, info)
            ek = rel2(real(reshape(x, [n**3]), real64), probr%ship(xo))
            if( i < 4 ) e = max(e, ek)
        end do
        call report('iterate E k=1,2,5', fx, e, tol('iterate'))
        call assert_true(e <= tol('iterate'), '(a): at n = 32 the iterates 1, 2 and 5 agree with the oracle''s')
        call report('iterate E at the stop (reported)', fx, ek, tol('iterate'))
        ! the final true residual by the oracle's apply, against the device's own right-hand side
        call rec%copy_volumes(bt, env, invenv)
        allocate(u(n**3))
        opts%maxits = kstop
        opts%rtol   = 0._real32
        if( fx%l_host )then
            call engine_solve_host(rec, bt, opts, u, oc)
        else
            call engine_solve(rec, bt, opts, u, oc)
        endif
        call probr%apply(u, hu)
        r = norm2(real(reshape(bt, [n**3]), real64) - hu) / norm2(real(reshape(bt, [n**3]), real64))
        e = abs(real(oc%final_rel_residual, real64) - r)
        write(*,'(a,es12.5,a,es12.5)') '    n=32 final true residual by the oracle''s apply ', r, ', reported ', &
            oc%final_rel_residual
        call assert_true(e <= tol('residual history'), '(a): at n = 32 the reported residual is the true one by the '//&
            'oracle''s apply')
        call rec%kill()
        ! gate (a') on system P
        call probp%new(fx%d64, fx%mskrad, real(PCG_LAMBDA, real64), .false.)
        call oracle_iterates(probp, b, MAXITS_F, up, step)
        xo = 0._real64 * b
        call probp%set_rules(0._real64, 0._real64, MAXITS_F)
        call probp%solve(b, xo, hist, info)
        call assemble_production(fx, rec)
        call toy_iterate(rec, z, MAXITS_F, x, oc)
        eh   = history_errors(oc, hist, step, MAXITS_F)
        eres = eh(1)
        call report('residual history F5', fx, eres, tol('residual history'))
        call assert_true(eres <= tol('residual history'), '(a''): at n = 32 the residual history agrees (F5)')
        e = iterate_error(rec, probp, up, MAXITS_F, n)
        call report('iterate F5', fx, e, tol('iterate'))
        call assert_true(e <= tol('iterate'), '(a''): at n = 32 iterates 1 to 5 agree with the oracle''s on system P')
        call rec%kill()
        call probr%kill()
        call probp%kill()
    end subroutine test_solve_n32

end submodule mlxf_toy_reconstructor_pcg_tester_solve
