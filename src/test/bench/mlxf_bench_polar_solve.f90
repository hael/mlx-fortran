!@descr: benchmark of the polar continuous solve's host route at the bench fixture: solves a second, evaluations and sections a solve, each evaluation with and without its matrix, the shares of a view evaluation
! mlxf_test_exec test=bench_polar_solve suite=<time|stages> [key=value ...]. The fixture is the polar continuous solve's
! bench fixture (box 160, 182 samples a half ring, shells 2 to 62, 1,000 references, 64 particles), made before any
! clock starts. suite=time runs nsolve solves of solve (shift, joint or view) from displaced starts in one host batch
! on a team of nthr. suite=stages times on one thread, reps times each, every evaluation with and without its matrix,
! the view's cut, and the transforms of a view evaluation by FFTW's plans of its shapes. A key the suite does not read
! stops the program. Times are printed, never judged.
module mlxf_bench_polar_solve
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
!$ use omp_lib,                 only: omp_get_max_threads, omp_set_num_threads
use mlxf_test_defs,             only: POLAR_CONT_SOLVES, POLAR_CONT_TRS, POLAR_CONT_TILT_BOUND, POLAR_CONT_MAXITS, &
                                      polar_cont_fixture, polar_cont_solve_batch
use mlxf_test_fftw,             only: fftw_plan, fftw_alloc_cbuf, fftw_alloc_rbuf, fftw_free_cbuf, fftw_free_rbuf
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_cartft_calc,       only: cartft_calc
use mlxf_toy_polarft_cont_calc, only: polarft_cont_calc
use mlxf_toy_pftc_shsrch_grad,  only: pftc_shsrch_grad
use mlxf_oracle_polar_cont,     only: oracle_polar_cont
use mlxf_polar_cont_fixture,    only: polar_cont_bench_fixture, polar_cont_host_calcs
implicit none
private
public :: run_bench_polar_solve

! the keys each suite reads, blank separated; test and suite belong to the executable
character(len=*), parameter :: SUITE_KEYS(2)  = [character(len=48) :: 'time solve nthr nsolve seed', 'stages reps seed']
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
                call bench_stages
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
        real(real64)                         :: t0, t1, phi
        integer                              :: solve, nthr, nsolve, seed, e, i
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
        call polar_cont_host_calcs(fx, nthr, pftc, cftc, cont)
        call new_search(fx, pftc, cont, obj)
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
        write(*,'(a,a,a,i0,a,i0,a,f10.4,a,f12.2,a,f8.3,a,i0,a,f8.3)') 'polar_solve time solve=', &
            &trim(SOLVE_NAMES(solve)), ' nthr=', nthr, ' nsolve=', nsolve, ' seconds=', t1 - t0, ' solves_per_s=', &
            &real(nsolve, real64) / (t1 - t0), ' evals_per_solve=', real(sum(batch%nevals), real64) / real(nsolve, real64), &
            &' evals_max=', maxval(batch%nevals), ' sections_per_solve=', real(nsections, real64) / real(max(1_int64, &
            &nsolves), real64)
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
        character(len=48)  :: keys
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
