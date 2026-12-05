!@descr: tests of the host transform (mlxf_test_fftw): FFTW's batched inverse real transforms of rows and of planes, its forward rows and its 3D real transforms against direct sums in double, a team's bytes, the refusals
! The direct sums are the transforms' definitions evaluated in double precision on inputs rounded once to single:
! the rows' Hermitian sums at the polar rings' length, the cube's separable sums (one axis at a time, each the full
! sum over that axis) at 64 per axis. A plan made once and executed by a team of four on its own arrays gives the
! bytes one thread gives, also on buffers FFTW allocated per thread. A cube planned by measurement transforms as the
! estimated plan does, and its planning leaves the caller's arrays as they were. Built without FFTW, every plan and
! buffer is refused with FFTW_MISSING.
module mlxf_test_fftw_tester
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use mlxf_test_defs,   only: FFTW_MISSING, FFTW_DIRECT_TOL, fftw_rows_spec
use mlxf_test_fftw,   only: fftw_plan, fftw_available, fftw_threads_library, fftw_version_text, fftw_status_text, &
                            fftw_alloc_cbuf, fftw_alloc_rbuf, fftw_free_cbuf, fftw_free_rbuf, fftw_forget_wisdom
use mlxf_test_reduce, only: nan_maxval
use mlxf_test_utils,  only: assert_true, bits_equal
use mlxf_test_random, only: set_fixed_seed, seeded_random
implicit none
private
public :: run_all_test_fftw_tests

real(real64), parameter :: PI     = acos(-1._real64)
! the polar rings' length (twice pftsz) and the rows of a batch
integer,      parameter :: NROW   = 364
integer,      parameter :: NBATCH = 6
! the cube's side, the team and the batches or cubes it shares out
integer,      parameter :: NCUBE  = 64
integer,      parameter :: NTEAM  = 4
integer,      parameter :: NWORK  = 8

! one thread's buffers of a batch of rows, which FFTW allocated (z: the complex rows of a forward transform in place)
type :: fftw_bufs
    complex(real32), pointer, contiguous :: c(:,:) => null()
    real(real32),    pointer, contiguous :: r(:,:) => null()
    complex(real32), pointer, contiguous :: z(:,:) => null()
end type fftw_bufs

contains

    subroutine run_all_test_fftw_tests
        write(*,'(a)') '**** running all test_fftw tests ****'
        if( .not. fftw_available() )then
            call test_missing()
            return
        endif
        write(*,'(a)') '    FFTW '//fftw_version_text()//', threads '//fftw_threads_library()
        call test_rows_direct()
        call test_rows_team()
        call test_rows_buffers()
        call test_fwd_buffers()
        call test_planes_direct(35)
        call test_planes_direct(14)
        call test_cube_direct()
        call test_cube_team()
        call test_cube_measure()
        call test_refusals()
    end subroutine run_all_test_fftw_tests

    ! without FFTW: every plan is refused, with the message that names the install
    subroutine test_missing
        type(fftw_plan)                      :: plan
        character(len=:), allocatable        :: msg
        complex(real32), pointer, contiguous :: cb(:,:)
        integer                              :: st
        write(*,'(a)') 'test_missing'
        call plan%new_rows(fftw_rows_spec(n=NROW), msg)
        call assert_true(msg == FFTW_MISSING .and. .not. plan%exists(), 'without FFTW a plan of rows is refused')
        call plan%new_r2c_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        call assert_true(msg == FFTW_MISSING .and. .not. plan%exists(), 'without FFTW a 3D plan is refused')
        call plan%new_fwd_c2c([NROW, NBATCH], msg)
        call assert_true(msg == FFTW_MISSING .and. .not. plan%exists(), 'without FFTW a plan of forward complex rows '// &
            &'is refused')
        call plan%new_fwd_r2c([NROW, NBATCH], msg)
        call assert_true(msg == FFTW_MISSING .and. .not. plan%exists(), 'without FFTW a plan of forward real rows is '// &
            &'refused')
        call fftw_alloc_cbuf(cb, NROW, 1, st)
        call assert_true(st /= 0 .and. .not. associated(cb), 'without FFTW no buffer is allocated')
    end subroutine test_missing

    ! seeded bins of nb rows of length n, rounded once to single, the imaginary parts of bins 0 and n/2 zero (an
    ! inverse real transform reads only their real parts)
    function seeded_bins( n, nb, seed ) result(c)
        integer, intent(in) :: n, nb, seed
        complex(real32) :: c(n / 2 + 1, nb)
        real(real64)    :: re(n / 2 + 1, nb), im(n / 2 + 1, nb)
        call set_fixed_seed(seed)
        call seeded_random(re)
        call seeded_random(im)
        im(1, :)         = 0._real64
        im(n / 2 + 1, :) = 0._real64
        c = cmplx(2._real64 * re - 1._real64, 2._real64 * im - 1._real64, real32)
    end function seeded_bins

    ! the unscaled inverse real transform of one row's bins c (n even), in double: c_0 + c_{n/2} (-1)^j +
    ! 2 Re sum_{k=1}^{n/2-1} c_k e^{2 pi i j k / n}
    function direct_row( c, n ) result(r)
        complex(real32), intent(in) :: c(:)
        integer,         intent(in) :: n
        real(real64)    :: r(n)
        complex(real64) :: s
        integer         :: j, k
        do j = 0, n - 1
            s = (0._real64, 0._real64)
            do k = 1, n / 2 - 1
                s = s + cmplx(c(k + 1), kind=real64) * exp(cmplx(0._real64, 2._real64 * PI * real(mod(j * k, n), real64) &
                    &/ real(n, real64), real64))
            end do
            r(j + 1) = real(c(1), real64) + real(c(n / 2 + 1), real64) * real(1 - 2 * mod(j, 2), real64) + &
                &2._real64 * real(s, real64)
        end do
    end function direct_row

    ! a batch of rows, contiguous and in the interleaved layout (bin k of row j at j + k*NBATCH), against the direct
    ! sums
    subroutine test_rows_direct
        type(fftw_plan)               :: plan
        complex(real32)               :: c(NROW / 2 + 1, NBATCH), ci(NBATCH, NROW / 2 + 1)
        real(real32)                  :: r(NROW, NBATCH)
        real(real64)                  :: ref(NROW, NBATCH)
        character(len=:), allocatable :: msg
        integer                       :: j, st
        real(real64)                  :: err
        write(*,'(a)') 'test_rows_direct'
        c = seeded_bins(NROW, NBATCH, 11)
        do j = 1, NBATCH
            ref(:, j) = direct_row(c(:, j), NROW)
        end do
        call plan%new_rows(fftw_rows_spec(n=NROW, howmany=NBATCH), msg)
        call assert_true(len(msg) == 0 .and. plan%exists(), 'a plan of '//itoa(NBATCH)//' contiguous rows of '// &
            &itoa(NROW)//' is made: '//msg)
        if( len(msg) > 0 ) return
        call plan%rows(c, r, st)
        call assert_true(st == 0, 'the contiguous rows run: '//fftw_status_text(st))
        err = nan_maxval(abs(real(r, real64) - ref)) / nan_maxval(abs(ref))
        write(*,'(a,es10.3)') '    contiguous rows: largest error relative to the largest value ', err
        call assert_true(err <= FFTW_DIRECT_TOL, 'the contiguous rows equal their direct sums in double to '// &
            &'FFTW_DIRECT_TOL of the largest value')
        ci = transpose(c)
        call plan%new_rows(fftw_rows_spec(n=NROW, howmany=NBATCH, istride=NBATCH, idist=1), msg)
        call assert_true(len(msg) == 0, 'a plan of interleaved rows is made: '//msg)
        if( len(msg) > 0 ) return
        r = 0._real32
        call plan%rows(ci, r, st)
        call assert_true(st == 0, 'the interleaved rows run: '//fftw_status_text(st))
        err = nan_maxval(abs(real(r, real64) - ref)) / nan_maxval(abs(ref))
        write(*,'(a,es10.3)') '    interleaved rows: largest error relative to the largest value ', err
        call assert_true(err <= FFTW_DIRECT_TOL, 'the interleaved rows equal their direct sums in double to '// &
            &'FFTW_DIRECT_TOL of the largest value')
        call plan%kill()
        call assert_true(.not. plan%exists(), 'a killed plan does not exist')
    end subroutine test_rows_direct

    ! one plan of rows, executed by a team of NTEAM threads on NWORK batches of their own, gives one thread's bytes
    subroutine test_rows_team
        type(fftw_plan)               :: plan
        complex(real32), allocatable  :: c(:,:)
        real(real32),    allocatable  :: one(:,:), team(:,:)
        integer                       :: st(NWORK), i
        character(len=:), allocatable :: msg
        write(*,'(a)') 'test_rows_team'
        allocate(c((NROW / 2 + 1) * NBATCH, NWORK), one(NROW * NBATCH, NWORK), team(NROW * NBATCH, NWORK))
        c = reshape(seeded_bins(NROW, NBATCH * NWORK, 12), shape(c))
        call plan%new_rows(fftw_rows_spec(n=NROW, howmany=NBATCH), msg)
        call assert_true(len(msg) == 0, 'the team''s plan of rows is made: '//msg)
        if( len(msg) > 0 ) return
        do i = 1, NWORK
            call plan%rows(c(:, i:i), one(:, i:i), st(i))
        end do
        call assert_true(all(st == 0), 'one thread runs every batch')
        st = -1
        !$omp parallel do num_threads(NTEAM) default(shared) private(i) schedule(static, 1) proc_bind(close)
        do i = 1, NWORK
            call plan%rows(c(:, i:i), team(:, i:i), st(i))
        end do
        !$omp end parallel do
        call assert_true(all(st == 0), 'a team of four runs every batch')
        call assert_true(all(bits_equal(one, team)), 'a team of four gives the bytes one thread gives (rows)')
    end subroutine test_rows_team

    ! a team's own buffers, which FFTW allocated: one plan made on the first thread's buffers and executed by each
    ! thread on its own gives the direct sums and one thread's bytes
    subroutine test_rows_buffers
        type(fftw_bufs)               :: b(NTEAM)
        type(fftw_plan)               :: plan
        complex(real32)               :: c(NROW / 2 + 1, NBATCH, NTEAM)
        real(real32)                  :: one(NROW, NBATCH, NTEAM)
        real(real64)                  :: ref(NROW, NBATCH), err
        character(len=:), allocatable :: msg
        integer                       :: st(NTEAM), i, j
        logical                       :: same(NTEAM)
        write(*,'(a)') 'test_rows_buffers'
        do i = 1, NTEAM
            c(:, :, i) = seeded_bins(NROW, NBATCH, 20 + i)
            call fftw_alloc_cbuf(b(i)%c, NROW / 2 + 1, NBATCH, st(i))
            call fftw_alloc_rbuf(b(i)%r, NROW, NBATCH, j)
            st(i) = st(i) + j
        end do
        call assert_true(all(st == 0), 'FFTW allocates every thread''s buffers')
        if( any(st /= 0) ) return
        call plan%new_rows(fftw_rows_spec(n=NROW, howmany=NBATCH), msg, cin=b(1)%c, rout=b(1)%r)
        call assert_true(len(msg) == 0, 'a plan is made on the first thread''s buffers: '//msg)
        if( len(msg) == 0 )then
            do i = 1, NTEAM
                b(i)%c = c(:, :, i)
                call plan%rows(b(i)%c, b(i)%r, st(i))
                one(:, :, i) = b(i)%r
            end do
            call assert_true(all(st == 0), 'one thread runs the plan on every thread''s buffers')
            do j = 1, NBATCH
                ref(:, j) = direct_row(c(:, j, NTEAM), NROW)
            end do
            err = nan_maxval(abs(real(one(:, :, NTEAM), real64) - ref)) / nan_maxval(abs(ref))
            call assert_true(err <= FFTW_DIRECT_TOL, 'the rows on FFTW''s buffers equal their direct sums in double to '// &
                &'FFTW_DIRECT_TOL of the largest value')
            st = -1
            !$omp parallel do num_threads(NTEAM) default(shared) private(i) schedule(static, 1) proc_bind(close)
            do i = 1, NTEAM
                b(i)%r = 0._real32
                call plan%rows(b(i)%c, b(i)%r, st(i))
            end do
            !$omp end parallel do
            call assert_true(all(st == 0), 'a team of four runs the plan on its own buffers')
            do i = 1, NTEAM
                same(i) = all(bits_equal(b(i)%r, one(:, :, i)))
            end do
            call assert_true(all(same), 'a team of four on FFTW''s buffers gives the bytes one thread gives')
        endif
        call plan%kill()
        do i = 1, NTEAM
            call fftw_free_cbuf(b(i)%c)
            call fftw_free_rbuf(b(i)%r)
        end do
        call assert_true(.not. associated(b(1)%c) .and. .not. associated(b(NTEAM)%r), 'a freed buffer is no longer '// &
            &'associated')
    end subroutine test_rows_buffers

    ! the forward rows on a team's own buffers: the complex transform in place and the real one, each from one plan
    ! made on the first thread's buffers, give the direct sums and, under a team of four, one thread's bytes; a
    ! plan of one kind refuses the other's execution
    subroutine test_fwd_buffers
        type(fftw_bufs)               :: b(NTEAM)
        type(fftw_plan)               :: pc, pr
        complex(real32)               :: z(NROW, NBATCH, NTEAM), zone(NROW, NBATCH, NTEAM), cone(NROW / 2 + 1, NBATCH, NTEAM)
        real(real32)                  :: x(NROW, NBATCH, NTEAM)
        real(real64)                  :: re(NROW, NBATCH), im(NROW, NBATCH), err(2)
        complex(real64)               :: ref(NROW, NBATCH)
        character(len=:), allocatable :: msg, msg2
        integer                       :: st(NTEAM), sr(NTEAM), i, j, s3(3)
        logical                       :: same(NTEAM)
        write(*,'(a)') 'test_fwd_buffers'
        do i = 1, NTEAM
            call set_fixed_seed(40 + i)
            call seeded_random(re)
            call seeded_random(im)
            z(:, :, i) = cmplx(re - 0.5_real64, im - 0.5_real64, real32)
            x(:, :, i) = real(im - 0.5_real64, real32)
            call fftw_alloc_cbuf(b(i)%z, NROW, NBATCH, s3(1))
            call fftw_alloc_rbuf(b(i)%r, NROW, NBATCH, s3(2))
            call fftw_alloc_cbuf(b(i)%c, NROW / 2 + 1, NBATCH, s3(3))
            st(i) = sum(abs(s3))
        end do
        call assert_true(all(st == 0), 'FFTW allocates every thread''s buffers of the forward rows')
        if( any(st /= 0) ) return
        call pc%new_fwd_c2c([NROW, NBATCH], msg, c=b(1)%z)
        call pr%new_fwd_r2c([NROW, NBATCH], msg2, rin=b(1)%r, cout=b(1)%c)
        call assert_true(len(msg) == 0 .and. len(msg2) == 0, 'the forward plans are made on the first thread''s '// &
            &'buffers: '//msg//msg2)
        if( len(msg) == 0 .and. len(msg2) == 0 )then
            do i = 1, NTEAM
                b(i)%z = z(:, :, i)
                b(i)%r = x(:, :, i)
                call pc%fwd_c2c(b(i)%z, st(i))
                call pr%fwd_r2c(b(i)%r, b(i)%c, sr(i))
                zone(:, :, i) = b(i)%z
                cone(:, :, i) = b(i)%c
            end do
            call assert_true(all(st == 0) .and. all(sr == 0), 'one thread runs the forward plans on every thread''s '// &
                &'buffers')
            do j = 1, NBATCH
                ref(:, j) = direct_fwd_row(cmplx(z(:, j, NTEAM), kind=real64))
            end do
            err(1) = nan_maxval(abs(cmplx(zone(:, :, NTEAM), kind=real64) - ref)) / nan_maxval(abs(ref))
            do j = 1, NBATCH
                ref(:, j) = direct_fwd_row(cmplx(real(x(:, j, NTEAM), real64), 0._real64, real64))
            end do
            err(2) = nan_maxval(abs(cmplx(cone(:, :, NTEAM), kind=real64) - ref(1:NROW/2+1, :))) / nan_maxval(abs(ref))
            write(*,'(a,2es10.3)') '    forward rows against their direct sums (complex, real): ', err
            call assert_true(err(1) <= FFTW_DIRECT_TOL, 'the forward complex rows equal their direct sums in double to '// &
                &'FFTW_DIRECT_TOL of the largest value')
            call assert_true(err(2) <= FFTW_DIRECT_TOL, 'the forward real rows equal their direct sums in double to '// &
                &'FFTW_DIRECT_TOL of the largest value')
            call assert_true(all(bits_equal(b(NTEAM)%r, x(:, :, NTEAM))), 'the forward real transform keeps its input')
            st = -1
            sr = -1
            !$omp parallel do num_threads(NTEAM) default(shared) private(i) schedule(static, 1) proc_bind(close)
            do i = 1, NTEAM
                b(i)%z = z(:, :, i)
                b(i)%c = cmplx(0._real32, 0._real32, real32)
                call pc%fwd_c2c(b(i)%z, st(i))
                call pr%fwd_r2c(b(i)%r, b(i)%c, sr(i))
            end do
            !$omp end parallel do
            call assert_true(all(st == 0) .and. all(sr == 0), 'a team of four runs the forward plans on its own buffers')
            do i = 1, NTEAM
                same(i) = all(bits_equal(b(i)%z, zone(:, :, i))) .and. all(bits_equal(b(i)%c, cone(:, :, i)))
            end do
            call assert_true(all(same), 'a team of four gives the forward rows'' bytes one thread gives')
            call pr%fwd_c2c(b(1)%z, st(1))
            call pc%fwd_r2c(b(1)%r, b(1)%c, sr(1))
            call assert_true(st(1) /= 0 .and. sr(1) /= 0, 'a forward plan of one kind refuses the other''s execution')
            call pc%fwd_c2c(b(1)%z(:, 1:NBATCH-1), st(1))
            call assert_true(st(1) /= 0, 'a forward plan refuses an array smaller than its layout')
        endif
        call pc%new_fwd_r2c([NROW + 1, NBATCH], msg)
        call assert_true(len(msg) > 0 .and. .not. pc%exists(), 'forward real rows of odd length are refused')
        call pc%kill()
        call pr%kill()
        do i = 1, NTEAM
            call fftw_free_cbuf(b(i)%z)
            call fftw_free_cbuf(b(i)%c)
            call fftw_free_rbuf(b(i)%r)
        end do
    end subroutine test_fwd_buffers

    ! a row's forward transform by its definition in double: X(k) = sum_j x(j) exp(-2 pi i j k / n), unscaled
    pure function direct_fwd_row( x ) result(y)
        complex(real64), intent(in) :: x(:)
        complex(real64) :: y(size(x))
        real(real64)    :: a
        integer         :: j, k, n
        n = size(x)
        do k = 0, n - 1
            y(k + 1) = cmplx(0._real64, 0._real64, real64)
            do j = 0, n - 1
                a        = -2._real64 * PI * real(mod(j * k, n), real64) / real(n, real64)
                y(k + 1) = y(k + 1) + x(j + 1) * cmplx(cos(a), sin(a), real64)
            end do
        end do
    end function direct_fwd_row

    ! the cube's forward transform against the separable direct sums in double, and its inverse of the direct half
    ! spectrum (rounded to single) against the inverse direct sums of that spectrum
    ! a batch of planes (n1 by NPLANE2, NPLANES of them; n1 odd or even, the halved axis): the half spectra of real
    ! planes by their direct sums in double, rounded once, through the batched inverse real 2D transform, give the
    ! planes times their size to FFTW_DIRECT_TOL of the largest value
    subroutine test_planes_direct( n1 )
        integer, intent(in) :: n1
        integer,          parameter           :: NPLANE2 = 24, NPLANES = 3
        type(fftw_plan)                       :: plan
        complex(real32),  pointer, contiguous :: c(:,:)
        real(real32),     pointer, contiguous :: r(:,:)
        real(real64),     allocatable         :: xd(:,:,:)
        complex(real64)                       :: acc
        character(len=:), allocatable         :: msg
        real(real64)                          :: err, ph
        integer                               :: k1, k2, j1, j2, ip, st(2)
        write(*,'(a)') 'test_planes_direct n1='//itoa(n1)
        allocate(xd(n1, NPLANE2, NPLANES))
        call set_fixed_seed(17)
        call seeded_random(xd)
        xd = real(real(2._real64 * xd - 1._real64, real32), real64)
        call fftw_alloc_cbuf(c, n1 / 2 + 1, NPLANE2 * NPLANES, st(1))
        call fftw_alloc_rbuf(r, n1, NPLANE2 * NPLANES, st(2))
        call assert_true(all(st == 0), 'FFTW allocates the planes'' buffers')
        if( any(st /= 0) ) return
        do ip = 1, NPLANES
            do k2 = 0, NPLANE2 - 1
                do k1 = 0, n1 / 2
                    acc = cmplx(0._real64, 0._real64, real64)
                    do j2 = 0, NPLANE2 - 1
                        do j1 = 0, n1 - 1
                            ph  = -2._real64 * PI * (real(k1 * j1, real64) / real(n1, real64) + &
                                &real(k2 * j2, real64) / real(NPLANE2, real64))
                            acc = acc + xd(j1 + 1, j2 + 1, ip) * cmplx(cos(ph), sin(ph), real64)
                        end do
                    end do
                    c(k1 + 1, (ip - 1) * NPLANE2 + k2 + 1) = cmplx(acc, kind=real32)
                end do
            end do
        end do
        call plan%new_c2r_2d([n1, NPLANE2, NPLANES], msg, cin=c, rout=r)
        call assert_true(len(msg) == 0, 'a plan of a batch of inverse real 2D transforms is made: '//msg)
        if( len(msg) == 0 )then
            call plan%c2r_2d(c, r, st(1))
            call assert_true(st(1) == 0, 'the batch of inverse real 2D transforms runs: '//fftw_status_text(st(1)))
            err = nan_maxval(abs(real(reshape(r, [n1, NPLANE2, NPLANES]), real64) / real(n1 * NPLANE2, real64) - xd)) / &
                &nan_maxval(abs(xd))
            write(*,'(a,es10.3)') '    planes: largest error relative to the largest value ', err
            call assert_true(err <= FFTW_DIRECT_TOL, 'the inverse real 2D transforms of the direct half spectra give '// &
                &'the planes times their size (unscaled)')
        endif
        call plan%kill()
        call fftw_free_cbuf(c)
        call fftw_free_rbuf(r)
    end subroutine test_planes_direct

    subroutine test_cube_direct
        type(fftw_plan)                     :: fwd, inv
        real(real32),           allocatable :: x(:,:,:), y(:,:,:)
        complex(real32),        allocatable :: c(:,:,:), h(:,:,:)
        complex(real64),        allocatable :: spec(:,:,:)
        real(real64),           allocatable :: back(:,:,:), xd(:,:,:)
        character(len=:),       allocatable :: msg
        integer                             :: st
        real(real64)                        :: err
        write(*,'(a)') 'test_cube_direct'
        allocate(xd(NCUBE, NCUBE, NCUBE), x(NCUBE, NCUBE, NCUBE), y(NCUBE, NCUBE, NCUBE), &
            &c(NCUBE / 2 + 1, NCUBE, NCUBE), h(NCUBE / 2 + 1, NCUBE, NCUBE), spec(NCUBE / 2 + 1, NCUBE, NCUBE), &
            &back(NCUBE, NCUBE, NCUBE))
        call set_fixed_seed(13)
        call seeded_random(xd)
        x  = real(2._real64 * xd - 1._real64, real32)
        xd = real(x, real64)
        spec = direct_forward(xd)
        call fwd%new_r2c_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        call assert_true(len(msg) == 0, 'a forward 3D plan of '//itoa(NCUBE)//'^3 is made: '//msg)
        if( len(msg) > 0 ) return
        call fwd%r2c_3d(x, c, st)
        call assert_true(st == 0, 'the forward 3D transform runs: '//fftw_status_text(st))
        err = nan_maxval(abs(cmplx(c, kind=real64) - spec)) / nan_maxval(abs(spec))
        write(*,'(a,es10.3)') '    forward cube: largest error relative to the largest value ', err
        call assert_true(err <= FFTW_DIRECT_TOL, 'the forward 3D transform equals its separable direct sums in '// &
            &'double to FFTW_DIRECT_TOL of the largest value')
        h    = cmplx(spec, kind=real32)
        back = direct_inverse(cmplx(h, kind=real64))
        call inv%new_c2r_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        call assert_true(len(msg) == 0, 'an inverse 3D plan is made: '//msg)
        if( len(msg) > 0 ) return
        call inv%c2r_3d(h, y, st)
        call assert_true(st == 0, 'the inverse 3D transform runs: '//fftw_status_text(st))
        err = nan_maxval(abs(real(y, real64) - back)) / nan_maxval(abs(back))
        write(*,'(a,es10.3)') '    inverse cube: largest error relative to the largest value ', err
        call assert_true(err <= FFTW_DIRECT_TOL, 'the inverse 3D transform equals its separable direct sums in '// &
            &'double to FFTW_DIRECT_TOL of the largest value')
        err = nan_maxval(abs(back / real(NCUBE, real64)**3 - xd)) / nan_maxval(abs(xd))
        call assert_true(err <= FFTW_DIRECT_TOL, 'the inverse direct sums of the spectrum give the cube times its '// &
            &'size (the transforms are unscaled)')
    end subroutine test_cube_direct

    ! a cube's two plans made by measurement, after the caller's arrays hold their data: the planning leaves those
    ! arrays as they were (it runs on the planner's own), and the measured forward and inverse transforms are the
    ! estimated plans' (made first, before any wisdom) within FFTW_DIRECT_TOL of the largest value; the process's
    ! wisdom is dropped after, so that the estimated plans made later are every process's
    subroutine test_cube_measure
        type(fftw_plan)               :: fe, fm, ie, im
        real(real32),    allocatable  :: x(:,:,:), x0(:,:,:), ye(:,:,:), ym(:,:,:)
        real(real64),    allocatable  :: xd(:,:,:)
        complex(real32), allocatable  :: ce(:,:,:), cm(:,:,:), h(:,:,:), h0(:,:,:)
        character(len=:), allocatable :: msg
        integer(int64)                :: c0, c1, rate
        integer                       :: st
        real(real64)                  :: err
        write(*,'(a)') 'test_cube_measure'
        allocate(xd(NCUBE, NCUBE, NCUBE), x(NCUBE, NCUBE, NCUBE), ye(NCUBE, NCUBE, NCUBE), ym(NCUBE, NCUBE, NCUBE), &
            &ce(NCUBE / 2 + 1, NCUBE, NCUBE), cm(NCUBE / 2 + 1, NCUBE, NCUBE), h(NCUBE / 2 + 1, NCUBE, NCUBE))
        call set_fixed_seed(15)
        call seeded_random(xd)
        x  = real(2._real64 * xd - 1._real64, real32)
        x0 = x
        call fe%new_r2c_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        call assert_true(len(msg) == 0, 'the estimated forward plan is made: '//msg)
        if( len(msg) > 0 ) return
        call ie%new_c2r_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        call assert_true(len(msg) == 0, 'the estimated inverse plan is made: '//msg)
        if( len(msg) > 0 ) return
        call fe%r2c_3d(x, ce, st)
        call assert_true(st == 0, 'the estimated forward transform runs: '//fftw_status_text(st))
        h  = ce
        h0 = h
        call system_clock(c0, rate)
        call fm%new_r2c_3d([NCUBE, NCUBE, NCUBE], 1, msg, measure=.true.)
        call assert_true(len(msg) == 0, 'a forward plan of '//itoa(NCUBE)//'^3 is made by measurement: '//msg)
        if( len(msg) > 0 ) return
        call im%new_c2r_3d([NCUBE, NCUBE, NCUBE], 1, msg, measure=.true.)
        call assert_true(len(msg) == 0, 'an inverse plan is made by measurement: '//msg)
        if( len(msg) > 0 ) return
        call system_clock(c1)
        write(*,'(a,f0.3,a)') '    the measured planning of the pair took ', real(c1 - c0, real64) / real(rate, real64), ' s'
        call assert_true(all(bits_equal(x, x0)) .and. all(bits_equal(h, h0)), 'the measured planning leaves the '// &
            &'caller''s arrays, filled before it, as they were')
        call fm%r2c_3d(x, cm, st)
        call assert_true(st == 0, 'the measured forward transform runs: '//fftw_status_text(st))
        err = nan_maxval(abs(cmplx(cm, kind=real64) - cmplx(ce, kind=real64))) / nan_maxval(abs(cmplx(ce, kind=real64)))
        write(*,'(a,es10.3)') '    measured against estimated forward cube: largest difference over the largest value ', err
        call assert_true(err <= FFTW_DIRECT_TOL, 'the measured forward plan gives the estimated plan''s transform '// &
            &'to FFTW_DIRECT_TOL of the largest value')
        call ie%c2r_3d(h, ye, st)
        call assert_true(st == 0, 'the estimated inverse transform runs: '//fftw_status_text(st))
        h = h0
        call im%c2r_3d(h, ym, st)
        call assert_true(st == 0, 'the measured inverse transform runs: '//fftw_status_text(st))
        err = nan_maxval(abs(real(ym, real64) - real(ye, real64))) / nan_maxval(abs(real(ye, real64)))
        write(*,'(a,es10.3)') '    measured against estimated inverse cube: largest difference over the largest value ', err
        call assert_true(err <= FFTW_DIRECT_TOL, 'the measured inverse plan gives the estimated plan''s transform '// &
            &'to FFTW_DIRECT_TOL of the largest value')
        call fftw_forget_wisdom()
    end subroutine test_cube_measure

    ! one forward 3D plan, executed by a team of NTEAM threads on NWORK cubes of their own, gives one thread's bytes
    subroutine test_cube_team
        type(fftw_plan)               :: plan
        real(real32),    allocatable  :: x(:,:,:,:)
        real(real64),    allocatable  :: xd(:,:,:,:)
        complex(real32), allocatable  :: one(:,:,:,:), team(:,:,:,:)
        integer                       :: st(NWORK), i
        character(len=:), allocatable :: msg
        write(*,'(a)') 'test_cube_team'
        allocate(xd(NCUBE, NCUBE, NCUBE, NWORK), one(NCUBE / 2 + 1, NCUBE, NCUBE, NWORK), &
            &team(NCUBE / 2 + 1, NCUBE, NCUBE, NWORK), x(NCUBE, NCUBE, NCUBE, NWORK))
        call set_fixed_seed(14)
        call seeded_random(xd)
        x = real(xd, real32)
        call plan%new_r2c_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        call assert_true(len(msg) == 0, 'the team''s 3D plan is made: '//msg)
        if( len(msg) > 0 ) return
        do i = 1, NWORK
            call plan%r2c_3d(x(:,:,:, i), one(:,:,:, i), st(i))
        end do
        call assert_true(all(st == 0), 'one thread transforms every cube')
        st = -1
        !$omp parallel do num_threads(NTEAM) default(shared) private(i) schedule(static, 1) proc_bind(close)
        do i = 1, NWORK
            call plan%r2c_3d(x(:,:,:, i), team(:,:,:, i), st(i))
        end do
        !$omp end parallel do
        call assert_true(all(st == 0), 'a team of four transforms every cube')
        call assert_true(all(bits_equal(one, team)), 'a team of four gives the bytes one thread gives (3D)')
    end subroutine test_cube_team

    ! a plan run as another transform, arrays shorter than its layout, a cube misaligned against its plan, and a
    ! plan asked for in a parallel region are refused
    subroutine test_refusals
        type(fftw_plan)               :: rows_plan, cube_plan
        complex(real32)               :: c(NROW / 2 + 1, 1)
        real(real32)                  :: r(NROW, 1)
        real(real32),     allocatable, target :: flat(:)
        real(real32),     pointer     :: shifted(:,:,:)
        complex(real32),  allocatable :: cc(:,:,:), ca(:,:,:)
        character(len=:), allocatable :: msg
        integer                       :: st
        logical                       :: l_refused
        write(*,'(a)') 'test_refusals'
        c = (0._real32, 0._real32)
        call rows_plan%new_rows(fftw_rows_spec(n=NROW, howmany=2), msg)
        call assert_true(len(msg) == 0, 'a plan of two rows is made: '//msg)
        call rows_plan%rows(c, r, st)
        call assert_true(st /= 0 .and. len(fftw_status_text(st)) > 0, 'one row is refused by a plan of two: '// &
            &fftw_status_text(st))
        call cube_plan%new_r2c_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        call assert_true(len(msg) == 0, 'a 3D plan is made: '//msg)
        allocate(flat(NCUBE**3 + 1), cc(NCUBE / 2 + 1, NCUBE, NCUBE), ca(NCUBE / 2 + 1, NCUBE, NCUBE))
        flat = 0._real32
        call rows_plan%r2c_3d(reshape(flat(1:NCUBE**3), [NCUBE, NCUBE, NCUBE]), cc, st)
        call assert_true(st /= 0, 'a plan of rows is refused as a 3D transform: '//fftw_status_text(st))
        ! FFTW built without SIMD codelets has no alignment to keep: there the shifted cube is transformed, to the
        ! bytes of its aligned copy
        call set_fixed_seed(15)
        call seeded_random(flat)
        shifted(1:NCUBE, 1:NCUBE, 1:NCUBE) => flat(2:)
        call cube_plan%r2c_3d(shifted, cc, st)
        if( st == 0 )then
            call cube_plan%r2c_3d(reshape(flat(2:), [NCUBE, NCUBE, NCUBE]), ca, st)
            call assert_true(st == 0 .and. all(bits_equal(cc, ca)), 'a cube one element off the plan''s alignment '// &
                &'is transformed to its aligned copy''s bytes (FFTW without an alignment requirement)')
        else
            call assert_true(index(fftw_status_text(st), 'aligned') > 0, 'a cube one element off the plan''s alignment is refused: '//fftw_status_text(st))
        endif
        flat = 0._real32
        call cube_plan%r2c_3d(reshape(flat(1:NCUBE**3), [NCUBE, NCUBE, NCUBE]), cc(:, :, 1:NCUBE / 2), st)
        call assert_true(st /= 0, 'a half spectrum of another shape is refused: '//fftw_status_text(st))
        l_refused = .false.
        ! the refusal itself is the guarantee here: its message is built inside the region, by one thread
        !$omp parallel num_threads(2) default(shared) proc_bind(close)
        !$omp single
        call cube_plan%new_r2c_3d([NCUBE, NCUBE, NCUBE], 1, msg)
        l_refused = len(msg) > 0 .and. .not. cube_plan%exists()
        !$omp end single
        !$omp end parallel
        call assert_true(l_refused, 'a plan asked for inside a parallel region is refused')
    end subroutine test_refusals

    ! the half spectrum (k1 = 0..n/2) of a real cube, by the direct sum along each axis in turn, in double
    function direct_forward( x ) result(s)
        real(real64), intent(in) :: x(:,:,:)
        complex(real64), allocatable :: s(:,:,:)
        complex(real64), allocatable :: w(:,:), a(:,:,:)
        integer                      :: n, m, i3
        n = size(x, 1)
        m = n / 2 + 1
        allocate(w(n, n), a(m, n, n), s(m, n, n))
        w = twiddles(n, -1._real64)
        do i3 = 1, n
            a(:,:, i3) = matmul(w(1:m, :), cmplx(x(:,:, i3), kind=real64))
            a(:,:, i3) = matmul(a(:,:, i3), w)
        end do
        s = reshape(matmul(reshape(a, [m * n, n]), w), [m, n, n])
    end function direct_forward

    ! the unscaled inverse real transform of a half spectrum, by the direct sums along the third and second axes and
    ! the Hermitian sum along the first, in double
    function direct_inverse( s ) result(x)
        complex(real64), intent(in) :: s(:,:,:)
        real(real64),    allocatable :: x(:,:,:)
        complex(real64), allocatable :: w(:,:), a(:,:,:)
        integer                      :: n, m, i3, i1, k1
        m = size(s, 1)
        n = size(s, 2)
        allocate(w(n, n), a(m, n, n))
        w = twiddles(n, 1._real64)
        a = reshape(matmul(reshape(s, [m * n, n]), w), [m, n, n])
        do i3 = 1, n
            a(:,:, i3) = matmul(a(:,:, i3), w)
        end do
        allocate(x(n, n, n))
        do i3 = 1, n
            do i1 = 1, n
                x(i1, :, i3) = real(a(1, :, i3), real64) + real(a(m, :, i3), real64) * real(1 - 2 * mod(i1 - 1, 2), real64)
                do k1 = 2, m - 1
                    x(i1, :, i3) = x(i1, :, i3) + 2._real64 * real(a(k1, :, i3) * w(k1, i1), real64)
                end do
            end do
        end do
    end function direct_inverse

    ! w(j+1, k+1) = exp(sgn 2 pi i j k / n), in double
    function twiddles( n, sgn ) result(w)
        integer,      intent(in) :: n
        real(real64), intent(in) :: sgn
        complex(real64) :: w(n, n)
        integer         :: j, k
        do k = 0, n - 1
            do j = 0, n - 1
                w(j + 1, k + 1) = exp(cmplx(0._real64, sgn * 2._real64 * PI * real(mod(j * k, n), real64) / &
                    &real(n, real64), real64))
            end do
        end do
    end function twiddles

    function itoa( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa

end module mlxf_test_fftw_tester
