!@descr: a probe by hand: the padded cube's FFTW transform pair, planned with the estimate or measured, timed against FFTW alone
! fftw_plan_bench: the padded cube's 3D transform pair as the toys plan it (mlxf_test_fftw: single precision, out
! of place, r2c (n1,n2,n3) -> (n1/2+1,n2,n3) and c2r back, dimensions reversed for FFTW, the team's threads when
! a dimension reaches 100, plain Fortran arrays), planned with FFTW_ESTIMATE or FFTW_MEASURE. Against FFTW alone.
!   fftw_plan_bench <n> <nthr> <estimate|measure> <nfresh>
! Prints the planning's seconds, then the median of nine timed executions after one warm execution of each
! transform; with nfresh > 1 the wisdom is forgotten and the plans made again nfresh times, each measured alike.
program fftw_plan_bench
use, intrinsic :: iso_c_binding
use, intrinsic :: iso_fortran_env, only: real32, real64, int64
implicit none
integer(c_int), parameter :: FFTW_ESTIMATE = 64, FFTW_MEASURE = 0
interface
    integer(c_int) function fftwf_init_threads() bind(c, name='fftwf_init_threads')
        import :: c_int
    end function
    subroutine fftwf_plan_with_nthreads(n) bind(c, name='fftwf_plan_with_nthreads')
        import :: c_int
        integer(c_int), value :: n
    end subroutine
    type(c_ptr) function fftwf_plan_dft_r2c_3d(n0, n1, n2, in, out, flags) bind(c, name='fftwf_plan_dft_r2c_3d')
        import :: c_int, c_ptr
        integer(c_int), value :: n0, n1, n2, flags
        type(c_ptr),    value :: in, out
    end function
    type(c_ptr) function fftwf_plan_dft_c2r_3d(n0, n1, n2, in, out, flags) bind(c, name='fftwf_plan_dft_c2r_3d')
        import :: c_int, c_ptr
        integer(c_int), value :: n0, n1, n2, flags
        type(c_ptr),    value :: in, out
    end function
    subroutine fftwf_execute_dft_r2c(p, in, out) bind(c, name='fftwf_execute_dft_r2c')
        import :: c_ptr, c_float, c_float_complex
        type(c_ptr), value :: p
        real(c_float)             :: in(*)
        complex(c_float_complex)  :: out(*)
    end subroutine
    subroutine fftwf_execute_dft_c2r(p, in, out) bind(c, name='fftwf_execute_dft_c2r')
        import :: c_ptr, c_float, c_float_complex
        type(c_ptr), value :: p
        complex(c_float_complex)  :: in(*)
        real(c_float)             :: out(*)
    end subroutine
    subroutine fftwf_destroy_plan(p) bind(c, name='fftwf_destroy_plan')
        import :: c_ptr
        type(c_ptr), value :: p
    end subroutine
    subroutine fftwf_forget_wisdom() bind(c, name='fftwf_forget_wisdom')
    end subroutine
end interface
real(real32),    allocatable, target :: r(:,:,:)
complex(real32), allocatable, target :: c(:,:,:)
character(len=32) :: a
integer           :: n, nthr, nfresh, ifr, i
integer(c_int)    :: flag
type(c_ptr)       :: pf, pb
real(real64)      :: tf(9), tb(9), t0, tplan_f, tplan_b
call get_command_argument(1, a); read(a, *) n
call get_command_argument(2, a); read(a, *) nthr
call get_command_argument(3, a)
flag = FFTW_ESTIMATE
if( trim(a) == 'measure' ) flag = FFTW_MEASURE
call get_command_argument(4, a); read(a, *) nfresh
allocate(r(n, n, n), c(n/2 + 1, n, n))
if( fftwf_init_threads() == 0 ) stop 'fftwf_init_threads failed'
write(*,'(a,i0,a,i0,a,a,a,i0)') 'n=', n, ' nthr=', nthr, ' plan=', merge('measure ', 'estimate', flag == FFTW_MEASURE), &
    &' fresh=', nfresh
do ifr = 1, nfresh
    call fftwf_forget_wisdom()
    if( n >= 100 )then
        call fftwf_plan_with_nthreads(int(nthr, c_int))
    else
        call fftwf_plan_with_nthreads(1_c_int)
    endif
    t0 = clock()
    pf = fftwf_plan_dft_r2c_3d(int(n, c_int), int(n, c_int), int(n, c_int), c_loc(r), c_loc(c), flag)
    tplan_f = clock() - t0
    t0 = clock()
    pb = fftwf_plan_dft_c2r_3d(int(n, c_int), int(n, c_int), int(n, c_int), c_loc(c), c_loc(r), flag)
    tplan_b = clock() - t0
    call fftwf_plan_with_nthreads(1_c_int)
    call fill(r)
    call fftwf_execute_dft_r2c(pf, r, c)
    call fftwf_execute_dft_c2r(pb, c, r)
    do i = 1, 9
        call fill(r)
        t0 = clock()
        call fftwf_execute_dft_r2c(pf, r, c)
        tf(i) = clock() - t0
        t0 = clock()
        call fftwf_execute_dft_c2r(pb, c, r)
        tb(i) = clock() - t0
    end do
    write(*,'(a,i0,a,es11.4,a,es11.4,a,es11.4,a,es11.4,a,es11.4)') 'planning ', ifr, ': plan_r2c_s ', tplan_f, &
        &' plan_c2r_s ', tplan_b, ' r2c_median_s ', median(tf), ' c2r_median_s ', median(tb), ' pair_median_s ', &
        &median(tf + tb)
    write(*,'(a,9es11.4)') '  r2c_s', tf
    write(*,'(a,9es11.4)') '  c2r_s', tb
    call fftwf_destroy_plan(pf)
    call fftwf_destroy_plan(pb)
    ! the same plans made again in the process, with the wisdom the first planning left
    if( n >= 100 )then
        call fftwf_plan_with_nthreads(int(nthr, c_int))
    else
        call fftwf_plan_with_nthreads(1_c_int)
    endif
    t0 = clock()
    pf = fftwf_plan_dft_r2c_3d(int(n, c_int), int(n, c_int), int(n, c_int), c_loc(r), c_loc(c), flag)
    pb = fftwf_plan_dft_c2r_3d(int(n, c_int), int(n, c_int), int(n, c_int), c_loc(c), c_loc(r), flag)
    write(*,'(a,es11.4)') '  replan_with_wisdom_pair_s', clock() - t0
    call fftwf_plan_with_nthreads(1_c_int)
    call fftwf_destroy_plan(pf)
    call fftwf_destroy_plan(pb)
end do
contains
    real(real64) function clock()
        integer(int64) :: cnt, rate
        call system_clock(cnt, rate)
        clock = real(cnt, real64) / real(rate, real64)
    end function clock
    subroutine fill( x )
        real(real32), intent(out) :: x(:,:,:)
        integer :: i3
        do i3 = 1, size(x, 3)
            x(:, :, i3) = real(modulo(i3 * 7919, 1000), real32) * 1.e-3_real32
        end do
    end subroutine fill
    real(real64) function median( x )
        real(real64), intent(in) :: x(:)
        real(real64) :: y(size(x)), t
        integer      :: i, j
        y = x
        do i = 2, size(y)
            t = y(i)
            j = i - 1
            do while( j >= 1 )
                if( y(j) <= t ) exit
                y(j + 1) = y(j)
                j = j - 1
            end do
            y(j + 1) = t
        end do
        median = y((size(y) + 1) / 2)
    end function median
end program fftw_plan_bench
