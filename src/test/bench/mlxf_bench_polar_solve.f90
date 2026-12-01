!@descr: benchmark of the polar continuous solve at the bench fixture on the host route and on a device: solves a second, evaluations and sections a solve, each evaluation with and without its matrix, the shares of a round, the ceilings of the fused forms, the objective's other definition
! mlxf_test_exec test=bench_polar_solve suite=<time|stages> [key=value ...]. The fixture is the polar continuous solve's
! bench fixture (box 160, 182 samples a half ring, shells 2 to 62, 1,000 references, 64 particles), made before any
! clock starts. suite=time runs nsolve solves of solve (shift, joint or view) from displaced starts in one host batch
! on a team of nthr (route=device: the lockstep rounds on the device, with the tiles the batch took). suite=stages on
! route=host times on one thread, reps times each, every evaluation with and without its matrix, the view's cut, and
! the transforms of a view evaluation by FFTW's plans of its shapes; on route=device it runs the pass, then times a tile
! of each solve's round in its parts (the host's, the copy, the transforms, the cut, the rest), with and without the
! matrix, the row of the alternating shift mode and the ceilings of the two fused forms. suite=sweep times rounds of
! growing size; time, stages and sweep take form=graph|fused, the form of the shift and view solves' device stage (the
! tile printed is that form's, and time and stages print the padding: entries evaluated over entries asked). suite=inframe reports, on the oracle, the objective's other definition against SIMPLE's. A key the
! suite does not read stops the program. Times are printed, never judged.
module mlxf_bench_polar_solve
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
!$ use omp_lib,                 only: omp_get_max_threads, omp_set_num_threads
use mlxf,                       only: mlx_array, mlx_from, mlx_to, mlx_eval, mlx_fft, mlx_irfft, mlx_default_device, &
                                      mlx_set_default_device, MLX_DEVICES
use mlxf_test_defs,             only: POLAR_CONT_SOLVES, POLAR_CONT_TRS, POLAR_CONT_TILT_BOUND, POLAR_CONT_MAXITS, &
                                      POLAR_CONT_TILE_GRAPH, POLAR_CONT_TILE_FUSED, POLAR_CONT_NPOINT, &
                                      POLAR_CONT_REF_FACTR, POLAR_CONT_REF_MAXITS, polar_cont_fixture, &
                                      polar_cont_solve_batch, polar_cont_round, oracle_polar_cont_spec, &
                                      oracle_polar_cont_outcome, polar_cont_terms
use mlxf_test_reduce,           only: nan_max, nan_maxval
use mlxf_test_fftw,             only: fftw_plan, fftw_alloc_cbuf, fftw_alloc_rbuf, fftw_free_cbuf, fftw_free_rbuf
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_cartft_calc,       only: cartft_calc
use mlxf_toy_polarft_cont_calc, only: polarft_cont_calc
use mlxf_toy_cartft_workspace,  only: cartft_workspace
use mlxf_toy_pftc_shsrch_grad,  only: pftc_shsrch_grad
use mlxf_oracle_polar_cont,     only: oracle_polar_cont
use mlxf_polar_cont_fixture,    only: polar_cont_bench_fixture, polar_cont_small_fixture, polar_cont_middle_fixture, &
                                      polar_cont_host_calcs, polar_cont_device_calcs, polar_cont_point, &
                                      polar_cont_oracle_particle, polar_cont_round_terms, polar_cont_compare_terms
implicit none
private
public :: run_bench_polar_solve

! the keys each suite reads, blank separated; test and suite belong to the executable
character(len=*), parameter :: SUITE_KEYS(5) = [character(len=72) :: 'time solve nthr nsolve seed route device form', &
    &'stages reps seed route device nthr nsolve form', 'sweep solve reps seed device form', 'inframe fixture seed', 'terms solve seed device']

character(len=*), parameter :: SOLVE_NAMES(3) = [character(len=5) :: 'shift', 'joint', 'view']
! a start is the planted shift displaced by this length in a direction that turns with the solve, at the planted grid
! rotation, with zero tilts
real(real64),     parameter :: START_RADIUS   = 0.6_real64

contains

    subroutine run_bench_polar_solve( suite, found )
        character(len=*), intent(in)  :: suite
        logical,          intent(out) :: found
        found = .true.
        call check_keys(suite)
        select case( trim(suite) )
            case( 'time' )
                call bench_time
            case( 'stages' )
                if( arg_str('route', 'host') == 'device' )then
                    call bench_stages_device
                else
                    call bench_stages
                endif
            case( 'sweep' )
                call bench_sweep
            case( 'inframe' )
                call bench_inframe
            case( 'terms' )
                call bench_terms
            case default
                found = .false.
        end select
    end subroutine run_bench_polar_solve

    ! nsolve solves of one solve in one batch of the host route on a team of nthr (set before the calculators are made):
    ! the wall seconds, solves a second, evaluations a solve (the start's included) and, for the view solve, sections a
    ! solve
    subroutine bench_time
        type(oracle_polar_cont)              :: prob
        type(polar_cont_fixture)             :: fx
        type(polarft_calc),          target  :: pftc
        type(cartft_calc),           target  :: cftc
        type(polarft_cont_calc),     target  :: cont
        type(pftc_shsrch_grad)               :: obj
        type(polar_cont_solve_batch)         :: batch
        integer(int64)                       :: nsolves, nsections, nevals
        real(real64)                         :: t0, t1
        integer                              :: solve, nthr, nsolve, seed, tile, nt
        logical                              :: l_dev
        solve  = solve_code(arg_str('solve', 'view'))
        nthr   = arg_int('nthr', 1)
        nsolve = arg_int('nsolve', 240)
        seed   = arg_int('seed', 1)
        if( nthr < 1 .or. nsolve < 1 )then
            write(*,'(a)') 'bench_polar_solve: nthr and nsolve are positive'
            error stop 2
        endif
        !$ call omp_set_num_threads(nthr)
        t0 = wall()
        fx = polar_cont_bench_fixture(prob, solve, seed)
        call prob%kill()
        l_dev = arg_str('route', 'host') == 'device'
        if( l_dev )then
            call select_device
            call polar_cont_device_calcs(fx, pftc, cftc, cont)
        else
            call polar_cont_host_calcs(fx, nthr, pftc, cftc, cont)
        endif
        call new_search(fx, pftc, cont, obj)
        if( l_dev .and. solve /= POLAR_CONT_SOLVES%joint ) call obj%set_eval_form(arg_str('form', 'graph') == 'fused')
        call make_batch(fx, nsolve, batch)
        t1 = wall()
        write(*,'(a,f8.2,a)') 'bench_polar_solve: the fixture and the calculators in ', t1 - t0, ' s'
        t0 = wall()
        if( solve == POLAR_CONT_SOLVES%shift )then
            call obj%minimize_batch(batch, nthr)
        else
            call obj%minimize_joint_batch(batch, nthr)
        endif
        t1 = wall()
        call cont%get_counts(nsolves, nsections, nevals)
        if( len(obj%message()) > 0 ) write(*,'(a)') 'bench_polar_solve: '//obj%message()
        if( l_dev )then
            tile = eval_tile(solve, arg_str('form', 'graph') == 'fused')
            nt   = tiles_of(batch%nevals, tile)
            write(*,'(a,i0,a,i0,a,i0,a,f8.3,a,f8.3)') 'polar_solve time device tile=', tile, ' rounds=', maxval(batch%nevals), &
                &' tiles=', nt, ' entries_per_tile=', real(sum(batch%nevals), real64) / real(max(1, nt), real64), &
                &' padding=', real(nt, real64) * real(tile, real64) / real(sum(batch%nevals), real64)
        endif
        write(*,'(a,a,a,i0,a,i0,a,f10.4,a,f12.2,a,f8.3,a,i0,a,f8.3)') 'polar_solve time solve=', &
            &trim(SOLVE_NAMES(solve)), ' nthr=', nthr, ' nsolve=', nsolve, ' seconds=', t1 - t0, ' solves_per_s=', &
            &real(nsolve, real64) / (t1 - t0), ' evals_per_solve=', real(sum(batch%nevals), real64) / real(nsolve, real64), &
            &' evals_max=', maxval(batch%nevals), ' sections_per_solve=', real(nsections, real64) / real(nsolve, real64)
        call obj%kill()
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
    end subroutine bench_time

    ! on one thread, reps times each: the shift evaluation, the joint evaluation and the view evaluation without and
    ! with their matrices (the joint matrix's terms loaded once a solve, timed apart), the view's cut, and the transforms
    ! of a view evaluation by FFTW's plans of its shapes; the break-even ratios (an evaluation with the matrix over one
    ! without) and the shares of a view evaluation
    subroutine bench_stages
        type(oracle_polar_cont)              :: prob
        type(polar_cont_fixture)             :: fx
        type(polarft_calc),          target  :: pftc
        type(cartft_calc),           target  :: cftc
        type(polarft_cont_calc),     target  :: cont
        complex(real32), allocatable         :: sect(:,:), dsect(:,:,:)
        real(real64)                         :: x(5), f, g(5), c(5, 5), sink, t(9), t0, w(2)
        integer                              :: reps, seed, r, i, iref, nk
        reps = arg_int('reps', 200)
        seed = arg_int('seed', 1)
        if( reps < 1 )then
            write(*,'(a)') 'bench_polar_solve: reps is positive'
            error stop 2
        endif
        !$ call omp_set_num_threads(1)
        fx = polar_cont_bench_fixture(prob, POLAR_CONT_SOLVES%view, seed)
        call prob%kill()
        call polar_cont_host_calcs(fx, 1, pftc, cftc, cont)
        nk = fx%kfromto(2) - fx%kfromto(1) + 1
        allocate(sect(fx%pftsz, nk), dsect(fx%pftsz, nk, 2))
        i    = 1
        iref = fx%iref(i)
        x    = fx%planted(:, i) + [START_RADIUS, -START_RADIUS, 0.3_real64, 0.01_real64, -0.01_real64]
        sink = 0._real64
        ! the shift evaluation at the planted grid rotation, without and with its matrix
        call pftc%load_ref_aln_8(iref, i)
        t0 = wall()
        do r = 1, reps
            call pftc%gen_shift_curv_for_rot_8_aln(iref, i, x(1:2), nint(fx%planted(3, i)), f, g(1:2))
            sink = sink + f
        end do
        t(1) = (wall() - t0) / real(reps, real64)
        t0 = wall()
        do r = 1, reps
            call pftc%gen_shift_curv_for_rot_8_aln(iref, i, x(1:2), nint(fx%planted(3, i)), f, g(1:2), c(1:2, 1:2))
            sink = sink + f + c(1, 1)
        end do
        t(2) = (wall() - t0) / real(reps, real64)
        ! the joint evaluation without and with its matrix, and the matrix's terms loaded once a solve
        t0 = wall()
        do r = 1, reps
            call pftc%load_ref_joint_curv_8(iref, i)
        end do
        t(3) = (wall() - t0) / real(reps, real64)
        t0 = wall()
        do r = 1, reps
            call pftc%gen_raw_euclid_grad_at_angle(iref, i, x(1:2), x(3), f, g(1:3))
            sink = sink + f
        end do
        t(4) = (wall() - t0) / real(reps, real64)
        t0 = wall()
        do r = 1, reps
            call pftc%gen_raw_euclid_grad_at_angle(iref, i, x(1:2), x(3), f, g(1:3))
            call pftc%gen_joint_curv_at_angle(iref, i, x(1:2), x(3), c(1:3, 1:3))
            sink = sink + f + c(1, 1)
        end do
        t(5) = (wall() - t0) / real(reps, real64)
        ! the view evaluation on the cached section without and with its matrix, and the cut (each call a new tilt)
        call cont%set_view_ref(1, fx%half(i) == 1, fx%rref(:, :, iref))
        call cont%eval(i, x, f, g)
        t0 = wall()
        do r = 1, reps
            call cont%eval(i, x, f, g)
            sink = sink + f
        end do
        t(6) = (wall() - t0) / real(reps, real64)
        t0 = wall()
        do r = 1, reps
            call cont%eval(i, x, f, g, c)
            sink = sink + f + c(1, 1)
        end do
        t(7) = (wall() - t0) / real(reps, real64)
        t0 = wall()
        do r = 1, reps
            w = x(4:5) + real(modulo(r, 2), real64) * 1.e-3_real64
            call cont%cut_section(i, w, sect, dsect)
            sink = sink + real(sect(1, 1), real64)
        end do
        t(8) = (wall() - t0) / real(reps, real64)
        ! the transforms of a view evaluation without its matrix (one batch of 3 nk complex columns, then per tilt one of
        ! nk complex and one of nk real; the section's power one of nk real), by plans of their shapes
        t(9) = transforms_seconds(2 * fx%pftsz, nk, reps)
        write(*,'(a,es12.4)') 'polar_solve stages sink ', sink
        write(*,'(a,2es12.4,a,f8.3)') 'polar_solve stages shift evaluation without, with the matrix (s): ', t(1:2), &
            &'  break-even ', t(2) / t(1)
        write(*,'(a,2es12.4,a,f8.3,a,es12.4)') 'polar_solve stages joint evaluation without, with the matrix (s): ', &
            &t(4:5), '  break-even ', t(5) / t(4), '  matrix terms once a solve (s): ', t(3)
        write(*,'(a,2es12.4,a,f8.3)') 'polar_solve stages view evaluation without, with the matrix (s): ', t(6:7), &
            &'  break-even ', t(7) / t(6)
        write(*,'(a,2es12.4)') 'polar_solve stages view cut, transforms of an evaluation without the matrix (s): ', &
            &t(8), t(9)
        write(*,'(a,3f8.3)') 'polar_solve stages shares of a view evaluation without the matrix: transforms, '// &
            &'products and sums; with the cut, the cut''s share of a first evaluation: ', t(9) / t(6), &
            &(t(6) - t(9)) / t(6), t(8) / (t(8) + t(6))
        write(*,'(a,f8.3)') 'polar_solve stages share of the matrix in a view evaluation with it: ', (t(7) - t(6)) / t(7)
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
    end subroutine bench_stages

    ! the seconds a set of a view evaluation's transforms takes on plans of its shapes (rings of nrots, nk shells),
    ! averaged over reps
    function transforms_seconds( nrots, nk, reps ) result(secs)
        integer, intent(in) :: nrots, nk, reps
        real(real64)                          :: secs, t0
        type(fftw_plan)                       :: c3, c1, r1
        complex(real32),  pointer, contiguous :: b3(:,:), b1(:,:), rc(:,:)
        real(real32),     pointer, contiguous :: rr(:,:)
        character(len=:), allocatable         :: msg
        integer                               :: st(4), r, a
        b3 => null()
        b1 => null()
        rc => null()
        rr => null()
        call fftw_alloc_cbuf(b3, nrots, 3 * nk, st(1))
        call fftw_alloc_cbuf(b1, nrots, nk, st(2))
        call fftw_alloc_rbuf(rr, nrots, nk, st(3))
        call fftw_alloc_cbuf(rc, nrots / 2 + 1, nk, st(4))
        secs = -1._real64
        if( any(st /= 0) ) return
        b3 = (0.5_real32, 0.25_real32)
        b1 = (0.5_real32, 0.25_real32)
        rr = 0.5_real32
        call c3%new_fwd_c2c([nrots, 3 * nk], msg, c=b3)
        if( len(msg) == 0 ) call c1%new_fwd_c2c([nrots, nk], msg, c=b1)
        if( len(msg) == 0 ) call r1%new_fwd_r2c([nrots, nk], msg, rin=rr, cout=rc)
        if( len(msg) == 0 )then
            t0 = wall()
            do r = 1, reps
                call c3%fwd_c2c(b3, st(1))
                call r1%fwd_r2c(rr, rc, st(2))
                do a = 1, 2
                    call c1%fwd_c2c(b1, st(3))
                    call r1%fwd_r2c(rr, rc, st(4))
                end do
            end do
            secs = (wall() - t0) / real(reps, real64)
        endif
        call c3%kill()
        call c1%kill()
        call r1%kill()
        call fftw_free_cbuf(b3)
        call fftw_free_cbuf(b1)
        call fftw_free_rbuf(rr)
        call fftw_free_cbuf(rc)
    end function transforms_seconds

    ! the search object of fx's solve: shifts within POLAR_CONT_TRS, tilts within POLAR_CONT_TILT_BOUND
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
    end subroutine new_search

    ! the code of a solve's name; another name stops the program
    integer function solve_code( name ) result(code)
        character(len=*), intent(in) :: name
        integer :: k
        code = 0
        do k = 1, size(SOLVE_NAMES)
            if( trim(name) == trim(SOLVE_NAMES(k)) ) code = k
        end do
        if( code == 0 )then
            write(*,'(a)') 'bench_polar_solve: solve='//trim(name)//' is not shift, joint or view'
            error stop 2
        endif
    end function solve_code

    ! the wall clock in seconds
    real(real64) function wall()
        integer(int64) :: count, rate
        call system_clock(count, rate)
        wall = real(count, real64) / real(rate, real64)
    end function wall

    ! nsolve solves of fx's solve from displaced starts: every particle from starts spread on a circle about its planted
    ! shift, at the planted grid rotation, with its drawn reference
    subroutine make_batch( fx, nsolve, batch )
        type(polar_cont_fixture),     intent(in)  :: fx
        integer,                      intent(in)  :: nsolve
        type(polar_cont_solve_batch), intent(out) :: batch
        real(real64) :: phi
        integer      :: e, i
        allocate(batch%iptcl(nsolve), batch%iref(nsolve), batch%irot(nsolve), batch%xy(2, nsolve), &
            &batch%rref(3, 3, nsolve))
        do e = 1, nsolve
            i   = 1 + modulo(e - 1, fx%nptcls)
            phi = 2._real64 * acos(-1._real64) * real(e - 1, real64) / real(nsolve, real64)
            batch%iptcl(e)      = i
            batch%iref(e)       = fx%iref(i)
            batch%irot(e)       = nint(fx%planted(3, i))
            batch%xy(:, e)      = real(fx%planted(1:2, i) + START_RADIUS * [cos(phi), sin(phi)], real32)
            batch%rref(:, :, e) = fx%rref(:, :, fx%iref(i))
        end do
    end subroutine make_batch

    ! the device of the run (device=gpu, the default, or cpu)
    subroutine select_device
        character(len=:), allocatable :: d
        d = arg_str('device', 'gpu')
        select case( d )
            case( 'gpu' )
                call mlx_set_default_device(MLX_DEVICES%gpu)
            case( 'cpu' )
                call mlx_set_default_device(MLX_DEVICES%cpu)
            case default
                write(*,'(a)') 'bench_polar_solve: device='//d//' is not gpu or cpu'
                error stop 2
        end select
    end subroutine select_device

    ! the tiles a lockstep batch took: round r holds the solves that made at least r evaluations (the start's is the
    ! first), its tiles are those entries by the tile's size, rounded up
    integer function tiles_of( nevals, tile ) result(nt)
        integer, intent(in) :: nevals(:), tile
        integer :: r
        nt = 0
        do r = 1, maxval(nevals)
            nt = nt + (count(nevals >= r) + tile - 1) / tile
        end do
    end function tiles_of

    ! the tile of a solve's form: the fused form's (the joint solve has none) or the graph's
    integer function eval_tile( solve, fused ) result(tile)
        integer, intent(in) :: solve
        logical, intent(in) :: fused
        tile = POLAR_CONT_TILE_GRAPH(solve)
        if( fused .and. solve /= POLAR_CONT_SOLVES%joint ) tile = POLAR_CONT_TILE_FUSED(solve)
    end function eval_tile

    ! a round of n entries of fx's solve at the evaluation points about the planted poses
    subroutine make_round( fx, n, want_curv, rnd )
        type(polar_cont_fixture), intent(in)    :: fx
        integer,                  intent(in)    :: n
        logical,                  intent(in)    :: want_curv
        type(polar_cont_round),   intent(inout) :: rnd
        integer :: e, i
        rnd%solve     = fx%solve
        rnd%want_curv = want_curv
        if( allocated(rnd%iptcl) ) deallocate(rnd%iptcl, rnd%iref, rnd%irot, rnd%x)
        if( allocated(rnd%rref) ) deallocate(rnd%rref)
        allocate(rnd%iptcl(n), rnd%iref(n), rnd%irot(n), rnd%x(5, n))
        if( fx%solve == POLAR_CONT_SOLVES%view ) allocate(rnd%rref(3, 3, n))
        do e = 1, n
            i = 1 + modulo(e - 1, fx%nptcls)
            rnd%iptcl(e) = i
            rnd%iref(e)  = fx%iref(i)
            rnd%x(:, e)  = polar_cont_point(fx, (i - 1) * POLAR_CONT_NPOINT + 1 + modulo(e - 1, POLAR_CONT_NPOINT))
            rnd%irot(e)  = nint(rnd%x(3, e))
            if( fx%solve == POLAR_CONT_SOLVES%view ) rnd%rref(:, :, e) = fx%rref(:, :, fx%iref(i))
        end do
    end subroutine make_round

    ! the seconds of one device round of rnd (the host's preparation and finishing included), averaged over reps after
    ! one warm-up round
    function round_seconds( pftc, cont, rnd, reps ) result(secs)
        type(polarft_calc),      intent(inout) :: pftc
        type(polarft_cont_calc), intent(inout) :: cont
        type(polar_cont_round),  intent(inout) :: rnd
        integer,                 intent(in)    :: reps
        real(real64) :: secs, t0
        integer      :: r
        call one_round(pftc, cont, rnd)
        t0 = wall()
        do r = 1, reps
            call one_round(pftc, cont, rnd)
        end do
        secs = (wall() - t0) / real(reps, real64)
    end function round_seconds

    subroutine one_round( pftc, cont, rnd )
        type(polarft_calc),      intent(inout) :: pftc
        type(polarft_cont_calc), intent(inout) :: cont
        type(polar_cont_round),  intent(inout) :: rnd
        if( rnd%solve == POLAR_CONT_SOLVES%view )then
            call cont%eval_batch(rnd)
        else
            call pftc%eval_round(rnd)
        endif
    end subroutine one_round

    ! the seconds of the host's part of a round: the inputs prepared and the terms finished (the round evaluated before)
    function host_seconds( pftc, rnd, reps ) result(secs)
        type(polarft_calc),     intent(inout) :: pftc
        type(polar_cont_round), intent(inout) :: rnd
        integer,                intent(in)    :: reps
        real(real64) :: secs, t0
        integer      :: r
        t0 = wall()
        do r = 1, reps
            call pftc%prepare_round(rnd)
        end do
        secs = (wall() - t0) / real(reps, real64)
    end function host_seconds

    ! the seconds of a batched transform along the ring of ncols columns of nrots complex samples for tile entries on the
    ! device, evaluated, averaged over reps
    function fft_seconds( nrots, ncols, tile, reps ) result(secs)
        integer, intent(in) :: nrots, ncols, tile, reps
        real(real64)                 :: secs, t0
        complex(real32), allocatable :: x(:,:,:)
        type(mlx_array)              :: a, r
        integer                      :: k, st
        allocate(x(nrots, ncols, tile))
        x = cmplx(0.5_real32, 0.25_real32, real32)
        a = mlx_from(x)
        call mlx_eval(a)
        r = mlx_fft(a, 1)
        call mlx_eval(r)
        t0 = wall()
        do k = 1, reps
            r = mlx_fft(a, 1)
            call mlx_eval(r, status=st)
        end do
        secs = (wall() - t0) / real(reps, real64)
    end function fft_seconds

    ! the seconds of copying nvals single-precision values of an evaluated device array to the host, averaged over reps
    function copy_seconds( nvals, reps ) result(secs)
        integer, intent(in) :: nvals, reps
        real(real64)              :: secs, t0
        real(real32), allocatable :: x(:), y(:)
        type(mlx_array)           :: a
        integer                   :: k
        allocate(x(nvals), y(nvals))
        x = 0.5_real32
        a = mlx_from(x)
        call mlx_eval(a)
        call mlx_to(y, a)
        t0 = wall()
        do k = 1, reps
            call mlx_to(y, a)
        end do
        secs = (wall() - t0) / real(reps, real64)
    end function copy_seconds

    ! the seconds of the Cartesian references' gather at the samples of a tile (the cut of the view solve): the positions
    ! of the polar grid at the identity frame, the value and three derivatives evaluated, averaged over reps
    function cut_seconds( pftc, cftc, tile, reps ) result(secs)
        type(polarft_calc), intent(inout) :: pftc
        type(cartft_calc),  intent(inout) :: cftc
        integer,            intent(in)    :: tile, reps
        real(real64)                 :: secs, t0
        real(real32), allocatable    :: xy(:,:), loc(:,:,:)
        type(mlx_array)              :: l, gv(4)
        integer                      :: k, np, kf(2), ns, s, p, kk, refs(tile), st
        np = pftc%get_pftsz()
        kf = pftc%get_kfromto()
        ns = np * (kf(2) - kf(1) + 1)
        allocate(xy(kf(1):kf(2), np), loc(3, ns, tile))
        loc = 0._real32
        call pftc%get_polar_coords(1, xy)
        do kk = kf(1), kf(2)
            do p = 1, np
                s = p + (kk - kf(1)) * np
                loc(1, s, :) = xy(kk, p)
            end do
        end do
        call pftc%get_polar_coords(2, xy)
        do kk = kf(1), kf(2)
            do p = 1, np
                s = p + (kk - kf(1)) * np
                loc(2, s, :) = xy(kk, p)
            end do
        end do
        refs = 1
        l = mlx_from(loc)
        call mlx_eval(l)
        secs = -1._real64
        select type( ws => cftc%ws )
            type is( cartft_workspace )
                call ws%gather_batch(l, refs, gv, st)
                call mlx_eval(gv, status=st)
                t0 = wall()
                do k = 1, reps
                    call ws%gather_batch(l, refs, gv, st)
                    call mlx_eval(gv, status=st)
                end do
                secs = (wall() - t0) / real(reps, real64)
        end select
    end function cut_seconds

    ! the seconds of the inverse transform of a tile's first series (pftsz+1 bins each) to its row of nrots rotations,
    ! copied to the host: the shifted row of the alternating shift mode as the device would make it
    function row_seconds( np, tile, reps ) result(secs)
        integer, intent(in) :: np, tile, reps
        real(real64)                 :: secs, t0
        complex(real32), allocatable :: x(:,:)
        real(real32),    allocatable :: y(:,:)
        type(mlx_array)              :: a, r
        integer                      :: k
        allocate(x(np + 1, tile), y(2 * np, tile))
        x = cmplx(0.5_real32, 0._real32, real32)
        a = mlx_from(x)
        call mlx_eval(a)
        r = mlx_irfft(a, 1, n=2 * np)
        call mlx_eval(r)
        call mlx_to(y, r)
        t0 = wall()
        do k = 1, reps
            r = mlx_irfft(a, 1, n=2 * np)
            call mlx_to(y, r)
        end do
        secs = (wall() - t0) / real(reps, real64)
    end function row_seconds

    ! the device route's parts of a round of one tile of each solve, with and without the matrix, at the bench fixture;
    ! the pass of the solve first (for the tiles it takes and its seconds), then per tile: the whole round, the host's
    ! part, the copy, the transforms, the cut (view), the rest; the ceilings of the fused forms (the pass with the stage's
    ! output stored: the pass over the pass less its tiles' share of the stage); the shifted row beside a shift evaluation
    subroutine bench_stages_device
        type(oracle_polar_cont)         :: prob
        type(polar_cont_fixture)        :: fx
        type(polarft_calc),      target :: pftc
        type(cartft_calc),       target :: cftc
        type(polarft_cont_calc), target :: cont
        type(pftc_shsrch_grad)          :: obj
        type(polar_cont_solve_batch)    :: batch
        type(polar_cont_round)          :: rnd
        real(real64)                    :: tpass, t0, tt(2), th, tc, tf(2), tcut, tdev, trow, tsh
        integer                         :: reps, seed, nthr, nsolve, solve, tile, nk, np, nt, m, nser, nsum
        logical                         :: l_fused
        reps   = arg_int('reps', 20)
        seed   = arg_int('seed', 1)
        nthr   = arg_int('nthr', 1)
        nsolve = arg_int('nsolve', 1920)
        l_fused = arg_str('form', 'graph') == 'fused'
        call select_device
        !$ call omp_set_num_threads(nthr)
        tsh = 0._real64
        do solve = POLAR_CONT_SOLVES%shift, POLAR_CONT_SOLVES%view
            fx = polar_cont_bench_fixture(prob, solve, seed)
            call prob%kill()
            call polar_cont_device_calcs(fx, pftc, cftc, cont)
            call new_search(fx, pftc, cont, obj)
            call obj%set_eval_form(l_fused .and. solve /= POLAR_CONT_SOLVES%joint)
            call make_batch(fx, nsolve, batch)
            nk   = fx%kfromto(2) - fx%kfromto(1) + 1
            np   = fx%pftsz
            tile = eval_tile(solve, l_fused)
            ! the pass: one batch of nsolve solves in lockstep (a first pass of the same size warms the kernels)
            t0 = wall()
            if( solve == POLAR_CONT_SOLVES%shift )then
                call obj%minimize_batch(batch, nthr)
            else
                call obj%minimize_joint_batch(batch, nthr)
            endif
            tpass = wall() - t0
            nt = tiles_of(batch%nevals, tile)
            write(*,'(a,a,a,i0,a,f10.4,a,i0,a,i0,a,i0,a,f8.3)') 'polar_solve device pass solve=', trim(SOLVE_NAMES(solve)), &
                &' nsolve=', nsolve, ' seconds=', tpass, ' rounds=', maxval(batch%nevals), ' tiles=', nt, ' tile=', tile, &
                &' padding=', real(nt, real64) * real(tile, real64) / real(sum(batch%nevals), real64)
            ! one tile of the solve, without and with the matrix
            do m = 1, 2
                call make_round(fx, tile, m == 2, rnd)
                rnd%fused = l_fused .and. solve /= POLAR_CONT_SOLVES%joint
                tt(m) = round_seconds(pftc, cont, rnd, reps)
                th    = host_seconds(pftc, rnd, reps)
                nser  = merge(5, merge(3, 0, solve == POLAR_CONT_SOLVES%joint), solve == POLAR_CONT_SOLVES%view)
                nsum  = merge(15, 6, solve == POLAR_CONT_SOLVES%view)
                if( m == 1 ) nsum = merge(0, 3, solve /= POLAR_CONT_SOLVES%shift)
                tc    = copy_seconds(2 * (np + 1) * nser * tile + nsum * tile, reps)
                select case( solve )
                    case( POLAR_CONT_SOLVES%shift )
                        tf(m) = 0._real64
                    case( POLAR_CONT_SOLVES%joint )
                        tf(m) = fft_seconds(2 * np, 3 * nk, tile, reps)
                        if( m == 2 ) tf(m) = tf(m) + 2._real64 * fft_seconds(2 * np, nk, tile, reps)
                    case default
                        tf(m) = fft_seconds(2 * np, 5 * nk, tile, reps) + fft_seconds(2 * np, 3 * nk, tile, reps)
                        if( m == 2 ) tf(m) = tf(m) + 2._real64 * fft_seconds(2 * np, nk, tile, reps)
                end select
                tcut = 0._real64
                if( solve == POLAR_CONT_SOLVES%view ) tcut = cut_seconds(pftc, cftc, tile, reps)
                tdev = tt(m) - th
                write(*,'(a,a,a,l1,a,es11.4,a,es11.4,a,es11.4,a,es11.4,a,es11.4,a,es11.4,a,f7.3,a,f7.3)') &
                    &'polar_solve device tile solve=', trim(SOLVE_NAMES(solve)), ' matrix=', m == 2, ' round_s=', tt(m), &
                    &' host_s=', th, ' copy_s=', tc, ' transforms_s=', tf(m), ' cut_s=', tcut, ' rest_s=', &
                    &tdev - tc - tf(m) - tcut, ' transforms_share_of_round=', tf(m) / tt(m), ' of_device=', tf(m) / tdev
            end do
            write(*,'(a,a,a,f8.3)') 'polar_solve device break-even solve=', trim(SOLVE_NAMES(solve)), ' with over without=', &
                &tt(2) / tt(1)
            if( solve == POLAR_CONT_SOLVES%shift ) tsh = tt(1)
            ! the ceilings: the stage's output stored takes the stage's tiles out of the pass
            if( solve == POLAR_CONT_SOLVES%view )then
                write(*,'(a,f8.3)') 'polar_solve device ceiling F1 (the cut) view pass over pass without the cut: ', &
                    &tpass / max(1.e-9_real64, tpass - real(nt, real64) * tcut)
            else if( solve == POLAR_CONT_SOLVES%shift )then
                write(*,'(a,f8.3)') 'polar_solve device ceiling F2 (the shift evaluation) shift pass over pass without its '// &
                    &'device part: ', tpass / max(1.e-9_real64, tpass - real(nt, real64) * tdev)
            endif
            call obj%kill()
            call cont%kill()
            call pftc%kill()
            call cftc%kill()
        end do
        trow = row_seconds(np, eval_tile(POLAR_CONT_SOLVES%shift, l_fused), reps)
        write(*,'(a,es11.4,a,es11.4,a,f8.3)') 'polar_solve device alternating shift row of a tile (s), a shift evaluation of a '// &
            &'tile without the matrix (s): ', trow, ' ', tsh, '  ratio ', trow / max(1.e-12_real64, tsh)
    end subroutine bench_stages_device

    ! the device's objective, gradient and matrix at the evaluation points about the planted poses of the bench fixture,
    ! in the graph form and in the fused form of the solve's stage, against the oracle's: the largest absolute errors over
    ! the largest magnitudes (reported, held to nothing here)
    subroutine bench_terms
        type(oracle_polar_cont)              :: prob
        type(polar_cont_fixture)             :: fx
        type(polarft_calc),      target      :: pftc
        type(cartft_calc),       target      :: cftc
        type(polarft_cont_calc), target      :: cont
        type(polar_cont_round)               :: rnd
        type(polar_cont_terms),  allocatable :: td(:)
        real(real64)                         :: err(3)
        integer                              :: solve, seed, form
        solve = solve_code(arg_str('solve', 'view'))
        seed  = arg_int('seed', 1)
        call select_device
        fx = polar_cont_bench_fixture(prob, solve, seed)
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        do form = 1, 2
            rnd%fused = form == 2
            call polar_cont_round_terms(fx, pftc, cont, rnd, td)
            call polar_cont_compare_terms(fx, prob, td, err)
            write(*,'(a,a,a,i0,a,l1,a,l1,a,3es11.3)') 'polar_solve terms solve=', trim(SOLVE_NAMES(solve)), ' seed=', seed, &
                &' fused=', rnd%fused, ' ran_fused=', rnd%used, ' objective, gradient, matrix errors: ', err
        end do
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
        call prob%kill()
    end subroutine bench_terms

    ! rounds of growing size of each solve's evaluation without and with the matrix at the bench fixture: the seconds a
    ! round and an entry take (the round is evaluated in tiles of the solve's graph tile, the last padded)
    subroutine bench_sweep
        type(oracle_polar_cont)            :: prob
        type(polar_cont_fixture)           :: fx
        type(polarft_calc),      target    :: pftc
        type(cartft_calc),       target    :: cftc
        type(polarft_cont_calc), target    :: cont
        type(polar_cont_round)             :: rnd
        real(real64)                       :: t
        integer                            :: solve, reps, seed, k, m, n
        integer,                 parameter :: SIZES(6) = [1, 16, 64, 256, 1024, 2048]
        solve = solve_code(arg_str('solve', 'view'))
        reps  = arg_int('reps', 10)
        seed  = arg_int('seed', 1)
        call select_device
        fx = polar_cont_bench_fixture(prob, solve, seed)
        call prob%kill()
        call polar_cont_device_calcs(fx, pftc, cftc, cont)
        do k = 1, size(SIZES)
            n = SIZES(k)
            do m = 1, 2
                call make_round(fx, n, m == 2, rnd)
                rnd%fused = arg_str('form', 'graph') == 'fused' .and. solve /= POLAR_CONT_SOLVES%joint
                t = round_seconds(pftc, cont, rnd, reps)
                write(*,'(a,a,a,i0,a,i0,a,l1,a,es11.4,a,es11.4)') 'polar_solve sweep solve=', trim(SOLVE_NAMES(solve)), &
                    &' tile=', eval_tile(solve, rnd%fused), ' entries=', n, ' matrix=', m == 2, ' round_s=', t, ' per_entry_s=', &
                    &t / real(n, real64)
            end do
        end do
        call cont%kill()
        call pftc%kill()
        call cftc%kill()
    end subroutine bench_sweep

    ! the objective's other definition on the oracle (the section cut at the rotated angles, no series) against SIMPLE's
    ! (the interpolated series), per particle of the small or the middle fixture of the view solve: the minimiser of each
    ! from the planted pose with tight stops, its distance from the planted pose and from the other's, the objectives of
    ! both definitions at the planted pose, at SIMPLE's minimiser and at the evaluation points about the planted pose
    subroutine bench_inframe
        type(oracle_polar_cont)         :: prob
        type(polar_cont_fixture)        :: fx
        type(oracle_polar_cont_spec)    :: spec
        type(oracle_polar_cont_outcome) :: out
        real(real64)                    :: xs(5), xi(5), x(5), fs, fi, gs(5), d(3, 2), dmax(3), atmin, away(2), pose(2)
        integer                         :: i, seed, j
        character(len=:), allocatable   :: which
        which = arg_str('fixture', 'small')
        seed  = arg_int('seed', 1)
        if( which == 'small' )then
            fx = polar_cont_small_fixture(prob, POLAR_CONT_SOLVES%view, seed)
        else if( which == 'middle' )then
            fx = polar_cont_middle_fixture(prob, POLAR_CONT_SOLVES%view, seed)
        else
            write(*,'(a)') 'bench_polar_solve: fixture='//which//' is not small or middle'
            error stop 2
        endif
        d    = 0._real64
        dmax = 0._real64
        pose = 0._real64
        away = 0._real64
        atmin = 0._real64
        do i = 1, fx%nptcls
            call polar_cont_oracle_particle(fx, prob, i)
            spec%irot   = nint(fx%planted(3, i))
            spec%lower  = [-POLAR_CONT_TRS, -POLAR_CONT_TRS, real(spec%irot - 2, real64), -POLAR_CONT_TILT_BOUND, &
                          &-POLAR_CONT_TILT_BOUND]
            spec%upper  = [POLAR_CONT_TRS, POLAR_CONT_TRS, real(spec%irot + 2, real64), POLAR_CONT_TILT_BOUND, &
                          &POLAR_CONT_TILT_BOUND]
            spec%maxits = POLAR_CONT_REF_MAXITS
            spec%factr  = POLAR_CONT_REF_FACTR
            spec%pgtol  = 0._real64
            spec%mode   = POLAR_CONT_SOLVES%view
            xs = fx%planted(:, i)
            call prob%solve(spec, xs, out)
            spec%mode   = POLAR_CONT_SOLVES%inframe
            xi = fx%planted(:, i)
            call prob%solve(spec, xi, out)
            d(1, 1) = nan_max(d(1, 1), nan_maxval(abs(xs(1:2) - fx%planted(1:2, i))))
            d(2, 1) = nan_max(d(2, 1), abs(xs(3) - fx%planted(3, i)))
            d(3, 1) = nan_max(d(3, 1), nan_maxval(abs(xs(4:5) - fx%planted(4:5, i))))
            d(1, 2) = nan_max(d(1, 2), nan_maxval(abs(xi(1:2) - fx%planted(1:2, i))))
            d(2, 2) = nan_max(d(2, 2), abs(xi(3) - fx%planted(3, i)))
            d(3, 2) = nan_max(d(3, 2), nan_maxval(abs(xi(4:5) - fx%planted(4:5, i))))
            dmax(1) = nan_max(dmax(1), nan_maxval(abs(xs(1:2) - xi(1:2))))
            dmax(2) = nan_max(dmax(2), abs(xs(3) - xi(3)))
            dmax(3) = nan_max(dmax(3), nan_maxval(abs(xs(4:5) - xi(4:5))))
            ! the two objectives at the planted pose, at SIMPLE's minimiser and at the points about the planted pose
            call prob%view_eval(fx%planted(:, i), fs, gs)
            call prob%inframe_eval(fx%planted(:, i), fi)
            pose = [nan_max(pose(1), abs(fs - fi)), nan_max(pose(2), abs(fi))]
            call prob%view_eval(xs, fs, gs)
            call prob%inframe_eval(xs, fi)
            atmin = nan_max(atmin, abs(fs - fi))
            do j = 1, POLAR_CONT_NPOINT
                x = polar_cont_point(fx, (i - 1) * POLAR_CONT_NPOINT + j)
                call prob%view_eval(x, fs, gs)
                call prob%inframe_eval(x, fi)
                away(1) = nan_max(away(1), abs(fs - fi))
                away(2) = nan_max(away(2), abs(fs))
            end do
        end do
        write(*,'(a,a,a,i0)') 'polar_solve inframe fixture=', which, ' seed=', seed
        write(*,'(a,3es11.3)') 'polar_solve inframe minimiser of SIMPLE''s definition from the planted pose (px, cells, rad): ', d(:, 1)
        write(*,'(a,3es11.3)') 'polar_solve inframe minimiser of the in-frame definition from the planted pose (px, cells, rad): ', d(:, 2)
        write(*,'(a,3es11.3)') 'polar_solve inframe the two minimisers from each other (px, cells, rad): ', dmax
        write(*,'(a,2es11.3)') 'polar_solve inframe objectives at the planted pose: largest |SIMPLE - in-frame|, largest in-frame: ', pose
        write(*,'(a,2es11.3)') 'polar_solve inframe objectives at the evaluation points about the planted pose: largest |SIMPLE - in-frame|, largest SIMPLE: ', away
        write(*,'(a,es11.3)') 'polar_solve inframe largest |SIMPLE - in-frame| at SIMPLE''s minimiser: ', atmin
        call prob%kill()
    end subroutine bench_inframe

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

    integer function arg_int( key, dflt )
        character(len=*), intent(in) :: key
        integer,          intent(in) :: dflt
        character(len=:), allocatable :: s
        integer                       :: ios
        arg_int = dflt
        s = arg_str(key, '')
        if( len(s) == 0 ) return
        ios = 1
        if( verify(s, '+-0123456789') == 0 ) read(s, *, iostat=ios) arg_int
        if( ios /= 0 )then
            write(*,'(a)') 'bench_polar_solve: '//key//'='//s//' is not an integer'
            error stop 2
        endif
    end function arg_int

    ! every key=value of the command line is one the suite reads; another stops the program with the key's name
    subroutine check_keys( suite )
        character(len=*), intent(in) :: suite
        character(len=512) :: arg
        character(len=72)  :: keys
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
            write(*,'(a)') 'bench_polar_solve: suite='//trim(suite)//' does not read '//trim(arg)//' (its keys:'// &
                &trim(keys)//')'
            error stop 2
        end do
    end subroutine check_keys

end module mlxf_bench_polar_solve
