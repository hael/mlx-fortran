!@descr: tests of the polar toy's objectives: gen_objfun_vals and its in-plane table against the double-precision oracle, its kinds, its refusals
! The fixture is the strategy fixture (the polar host fixture with a duplicated reference, a particle of zero power
! and noise-free copies). Gate S: every finite table entry (a pair's first maximum over its finite rotations) is
! within the frozen tolerance of the oracle's score at the same rotation, for the correlation and the Euclidean
! score; NaN rotations and pairs without a finite rotation agree with the oracle's in kind; the rotation is the
! oracle's unless the oracle's scores at the two differ by at most twice the tolerance. The host route is judged on
! its rows, and the MLX backend's graph pair stage on every device on the table a classic block keeps under the
! rows option, each at its own tolerances, measured on seed 1 and frozen before seeds 2 and 3 ran. The host route
! with FFTW's transform (l_fft) is held to the host route's bounds: gate S, and the block kernel's rows.
module mlxf_toy_polarft_objfun_tester
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_nan
use mlxf,                      only: mlx_set_default_device, mlx_default_device
use mlxf_test_defs,            only: PH_PFTSZ, PH_NROTS, PH_NREFS, PH_NPTCLS, PH_KFROM, PH_NK, PFTC_BLOCK_NB, &
                                     OBJFUN_CC, OBJFUN_EUCLID, POLAR_CC_TOL, POLAR_SCORE_TOL, POLAR_CC_TOL_DEV, &
                                     POLAR_SCORE_TOL_DEV, POLAR_ROW_FACTOR, POLAR_DIST_VALID, STRATEGY3D_DUP_REFS, &
                                     STRATEGY3D_ZERO_PTCL, STRATEGY3D_REDUCE, POLAR_FIXTURE_ERR_CPU, &
                                     POLAR_FIXTURE_ROT_CPU, POLAR_FIXTURE_ROT_Q, FFTW_MISSING, parameters, &
                                     strategy3D_fixture, polar_block_peaks, polarft_host_table, polar_table_entries, &
                                     polar_row_check
use mlxf_toy_polarft_calc,     only: polarft_calc
use mlxf_polarft_host_fixture, only: make_strategy3D_fixture, polarft_host_half, polarft_host_calc, &
                                     fill_polarft_host_table
use mlxf_oracle_polar,         only: polar_compare_rows, polar_draws_off, polar_keyed_u
use mlxf_strategy3D_tables,    only: route_rows, oracle_rows, table_of_rows
use mlxf_oracle_polar_objfun,  only: oracle_polar_pair, oracle_polar_score
use mlxf_test_reduce,          only: nan_max
use mlxf_test_fftw,            only: fftw_available
use mlxf_test_utils,           only: assert_true, assert_int, bits_equal, test_devices, device_name
implicit none
private
public :: run_all_polarft_objfun_tests

! the fixture's seeds: the calibration's, then the judged ones
integer, parameter :: SEEDS(3) = [1, 2, 3]

! the shifts of the scan's gate (pixels of the box, in the reference's frame): two directions at each of four radii
real(real32), parameter :: SCAN_SHIFTS(2, 8) = reshape([0.25_real32, 0._real32, 0._real32, -0.25_real32, &
    0.53_real32, 0.53_real32, -0.53_real32, 0.53_real32, 1.06_real32, -1.06_real32, -1.5_real32, 0._real32, &
    2.12_real32, 2.12_real32, -3._real32, 0._real32], [2, 8])

! the ceiling of a score tolerance
real(real64), parameter :: SCORE_CEILING = 1.e-5_real64

contains

    subroutine run_all_polarft_objfun_tests
        type(strategy3D_fixture) :: fx
        integer                  :: is
        write(*,'(a)') '**** running all polarft_objfun tests ****'
        call assert_true(POLAR_CC_TOL <= SCORE_CEILING .and. POLAR_SCORE_TOL <= SCORE_CEILING, 'polarft_objfun: '// &
            &'the frozen score tolerances are within their ceiling 1e-5')
        call assert_true(POLAR_CC_TOL_DEV <= SCORE_CEILING .and. POLAR_SCORE_TOL_DEV <= SCORE_CEILING, 'polarft_objfun: '// &
            &'the frozen device score tolerances are within their ceiling 1e-5')
        do is = 1, size(SEEDS)
            fx = make_strategy3D_fixture(SEEDS(is))
            call test_gate_s(fx, OBJFUN_CC, .false.)
            call test_gate_s(fx, OBJFUN_EUCLID, .false.)
            if( fftw_available() )then
                call test_gate_s(fx, OBJFUN_CC, .true.)
                call test_gate_s(fx, OBJFUN_EUCLID, .true.)
            endif
            call test_block_fft(fx)
            call test_shifted_scan(fx, OBJFUN_CC)
            call test_shifted_scan(fx, OBJFUN_EUCLID)
        end do
        fx = make_strategy3D_fixture(SEEDS(1))
        call test_block_rows(fx)
        call test_refusals(fx)
    end subroutine run_all_polarft_objfun_tests

    ! gate S on one seed and objective, with the kinds of NaN rotations and invalid pairs, the duplicate's bits and
    ! the zero particle's NaN rows; with l_fft the host route's inverse transform is FFTW's, judged at the same
    ! tolerances, and the MLX backend is not run again
    subroutine test_gate_s( fx, objfun, l_fft )
        type(strategy3D_fixture), intent(in) :: fx
        integer,                  intent(in) :: objfun
        logical,                  intent(in) :: l_fft
        real(real32),     allocatable :: rr(:,:,:)
        real(real64),     allocatable :: orow(:,:,:), rs(:,:), os(:,:)
        integer,          allocatable :: ri(:,:), oi(:,:)
        character(len=:), allocatable :: msg
        character(len=24)             :: label
        real(real64)                  :: tol, err, row_err
        integer                       :: i, r, m, nkind, nnan, nrot, ndup, id, original
        integer,          allocatable :: devs(:)
        real(real32)                  :: ds(PH_NREFS, PH_NPTCLS)
        integer                       :: di(PH_NREFS, PH_NPTCLS)
        character(len=48)             :: dlabel
        write(label,'(a,a,i0,a)') trim(merge('cc     ', 'euclid ', objfun == OBJFUN_CC)), ' seed=', fx%seed, &
            &trim(merge(' fft', '    ', l_fft))
        write(*,'(a)') 'test_gate_s '//trim(label)
        tol = merge(POLAR_CC_TOL, POLAR_SCORE_TOL, objfun == OBJFUN_CC)
        allocate(rr(PH_NROTS, PH_NREFS, PH_NPTCLS), orow(PH_NROTS, PH_NREFS, PH_NPTCLS))
        call route_rows(fx, objfun, rr, msg, l_fft=l_fft)
        call assert_int(0, len(msg), 'polarft_objfun '//trim(label)//': the host route scores every pair: '//msg)
        if( len(msg) > 0 ) return
        call oracle_rows(fx, objfun, orow)
        allocate(rs(PH_NREFS, PH_NPTCLS), os(PH_NREFS, PH_NPTCLS), ri(PH_NREFS, PH_NPTCLS), oi(PH_NREFS, PH_NPTCLS))
        call table_of_rows(real(rr, real64), rs, ri)
        call table_of_rows(orow, os, oi)
        err     = 0._real64
        row_err = 0._real64
        nkind   = 0
        nnan    = 0
        nrot    = 0
        do i = 1, PH_NPTCLS
            do r = 1, PH_NREFS
                do m = 1, PH_NROTS
                    if( ieee_is_nan(rr(m, r, i)) .neqv. ieee_is_nan(orow(m, r, i)) )then
                        nnan = nnan + 1
                    else if( .not. ieee_is_nan(rr(m, r, i)) )then
                        row_err = nan_max(row_err, abs(real(rr(m, r, i), real64) - orow(m, r, i)))
                    endif
                end do
                if( (ri(r, i) == 0) .neqv. (oi(r, i) == 0) )then
                    nkind = nkind + 1
                    cycle
                endif
                if( ri(r, i) == 0 ) cycle
                err = nan_max(err, abs(rs(r, i) - orow(ri(r, i), r, i)))
                if( ri(r, i) /= oi(r, i) )then
                    if( abs(orow(ri(r, i), r, i) - orow(oi(r, i), r, i)) > POLAR_ROW_FACTOR * tol ) nrot = nrot + 1
                endif
            end do
        end do
        write(*,'(a,es15.8,a,es10.3,a,es10.3)') '    '//trim(label)//': measured table error ', err, &
            &', row error ', row_err, ', tolerance ', tol
        call assert_int(0, nnan, 'polarft_objfun '//trim(label)//': a rotation is NaN exactly where the oracle''s is')
        call assert_int(0, nkind, 'polarft_objfun '//trim(label)//': a pair has no finite rotation exactly where the '// &
            &'oracle''s has none')
        call assert_true(err <= tol, 'polarft_objfun '//trim(label)//': every finite table entry is within the frozen '// &
            &'tolerance of the oracle''s score at its rotation')
        call assert_int(0, nrot, 'polarft_objfun '//trim(label)//': the rotation is the oracle''s first maximum unless '// &
            &'the oracle''s scores at the two differ by at most twice the tolerance')
        call assert_true(all(ri(:, STRATEGY3D_ZERO_PTCL) == 0), 'polarft_objfun '//trim(label)//': the particle of '// &
            &'zero power has no finite rotation against any reference')
        ndup = 0
        do i = 1, PH_NPTCLS
            if( .not. all(bits_equal(rr(:, STRATEGY3D_DUP_REFS(1), i), rr(:, STRATEGY3D_DUP_REFS(2), i))) ) ndup = ndup + 1
        end do
        call assert_int(0, ndup, 'polarft_objfun '//trim(label)//': two identical references give every particle the '// &
            &'same bits on the host route')
        if( l_fft ) return
        call test_devices(devs)
        original = mlx_default_device()
        do id = 1, size(devs)
            call mlx_set_default_device(devs(id))
            dlabel = trim(label)//' '//device_name(devs(id))
            call device_table(fx, objfun, ds, di, msg)
            call assert_int(0, len(msg), 'polarft_objfun '//trim(dlabel)//': the MLX backend keeps every block''s '// &
                &'table: '//msg)
            if( len(msg) > 0 ) cycle
            call judge_device(dlabel, objfun, ds, di, orow)
        end do
        call mlx_set_default_device(original)
    end subroutine test_gate_s

    ! gate S at a shift: at each of SCAN_SHIFTS every pair's row of the host route (its reference shifted on the fly,
    ! which needs the continuous evaluators and FFTW) against the oracle's at the same shift, held to the frozen
    ! constants that judge the zero shift: NaN where the oracle's is, the table entries within the tolerance, the
    ! rotation the oracle's unless their scores differ by at most POLAR_ROW_FACTOR times it
    subroutine test_shifted_scan( fx, objfun )
        type(strategy3D_fixture), intent(in) :: fx
        integer,                  intent(in) :: objfun
        type(polarft_calc)            :: pftc
        type(oracle_polar_pair)       :: pair
        character(len=:), allocatable :: msg
        character(len=24)             :: label
        real(real32),     allocatable :: rr(:,:,:)
        real(real64),     allocatable :: orow(:,:,:), rs(:,:), os(:,:)
        integer,          allocatable :: ri(:,:), oi(:,:)
        real(real64)                  :: tol, err, row_err, sigma2(PH_NK), sh(2)
        integer                       :: is, i, r, m, h, k, nkind, nnan, nrot
        write(label,'(a,a,i0)') trim(merge('cc     ', 'euclid ', objfun == OBJFUN_CC)), ' seed=', fx%seed
        write(*,'(a)') 'test_shifted_scan '//trim(label)
        call polarft_host_calc(fx%polarft_host_fixture, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, &
            &l_mlx=.false., cc_objfun=objfun), pftc, msg, grad=.true.)
        if( .not. fftw_available() )then
            call assert_true(index(msg, 'FFTW') > 0, 'polarft_objfun shifted '//trim(label)//': without FFTW the '// &
                &'continuous evaluators are refused: '//msg)
            return
        endif
        call assert_int(0, len(msg), 'polarft_objfun shifted '//trim(label)//': the calculator with the continuous '// &
            &'evaluators is made: '//msg)
        if( len(msg) > 0 ) return
        tol = merge(POLAR_CC_TOL, POLAR_SCORE_TOL, objfun == OBJFUN_CC)
        allocate(rr(PH_NROTS, PH_NREFS, PH_NPTCLS), orow(PH_NROTS, PH_NREFS, PH_NPTCLS), rs(PH_NREFS, PH_NPTCLS), &
            &os(PH_NREFS, PH_NPTCLS), ri(PH_NREFS, PH_NPTCLS), oi(PH_NREFS, PH_NPTCLS))
        err     = 0._real64
        row_err = 0._real64
        nkind   = 0
        nnan    = 0
        nrot    = 0
        do is = 1, size(SCAN_SHIFTS, 2)
            sh = real(SCAN_SHIFTS(:, is), real64)
            do i = 1, PH_NPTCLS
                h = polarft_host_half(i)
                do k = 1, PH_NK
                    sigma2(k) = real(PH_KFROM + k - 1, real64) / fx%w(k, h)
                end do
                do r = 1, PH_NREFS
                    call pftc%gen_objfun_vals(r, i, SCAN_SHIFTS(:, is), rr(:, r, i))
                    if( len(pftc%message()) > 0 ) nkind = nkind + 1
                    call pair%new(2 * PH_PFTSZ, PH_KFROM, fx%rref(:, :, r, h), cmplx(fx%x(:, :, i), kind=real64))
                    call pair%set_weights(real(fx%ctf(:, :, i), real64), sigma2)
                    do m = 1, PH_NROTS
                        if( objfun == OBJFUN_CC )then
                            orow(m, r, i) = pair%cc(m, sh)
                        else
                            orow(m, r, i) = oracle_polar_score(pair%dist(m, sh))
                        endif
                    end do
                end do
            end do
            call table_of_rows(real(rr, real64), rs, ri)
            call table_of_rows(orow, os, oi)
            do i = 1, PH_NPTCLS
                do r = 1, PH_NREFS
                    do m = 1, PH_NROTS
                        if( ieee_is_nan(rr(m, r, i)) .neqv. ieee_is_nan(orow(m, r, i)) )then
                            nnan = nnan + 1
                        else if( .not. ieee_is_nan(rr(m, r, i)) )then
                            row_err = nan_max(row_err, abs(real(rr(m, r, i), real64) - orow(m, r, i)))
                        endif
                    end do
                    if( (ri(r, i) == 0) .neqv. (oi(r, i) == 0) )then
                        nkind = nkind + 1
                        cycle
                    endif
                    if( ri(r, i) == 0 ) cycle
                    err = nan_max(err, abs(rs(r, i) - orow(ri(r, i), r, i)))
                    if( ri(r, i) /= oi(r, i) )then
                        if( abs(orow(ri(r, i), r, i) - orow(oi(r, i), r, i)) > POLAR_ROW_FACTOR * tol ) nrot = nrot + 1
                    endif
                end do
            end do
        end do
        write(*,'(a,es15.8,a,es10.3,a,es10.3)') '    shifted '//trim(label)//': measured table error ', err, &
            &', row error ', row_err, ', tolerance ', tol
        call assert_int(0, nnan, 'polarft_objfun shifted '//trim(label)//': at every shift a rotation is NaN exactly '// &
            &'where the oracle''s is')
        call assert_int(0, nkind, 'polarft_objfun shifted '//trim(label)//': at every shift every pair is scored and '// &
            &'has no finite rotation exactly where the oracle''s has none')
        call assert_true(err <= tol, 'polarft_objfun shifted '//trim(label)//': at every shift every finite table '// &
            &'entry is within the frozen tolerance of the oracle''s score at its rotation')
        call assert_int(0, nrot, 'polarft_objfun shifted '//trim(label)//': at every shift the rotation is the '// &
            &'oracle''s first maximum unless the oracle''s scores at the two differ by at most twice the tolerance')
        call pair%kill()
        call pftc%kill()
    end subroutine test_shifted_scan

    ! the host block kernel with FFTW's inverse transform of a particle's tile (l_fft): its rows against the oracle's
    ! distances within the host route's frozen bounds (POLAR_ROW_FACTOR e_cpu, and the minimising rotation off in at
    ! most max(2 n_cpu, 1) pairs), every entry valid or invalid as the oracle's, its draws on its own rows, and a
    ! team of four's bytes those of one thread; without FFTW the refusal that names the install
    subroutine test_block_fft( fx )
        type(strategy3D_fixture), intent(in) :: fx
        type(polarft_host_table)  :: one, team
        type(polar_table_entries) :: ent
        type(polar_row_check)     :: chk
        real(real64), allocatable :: orow(:,:,:), dor(:,:,:)
        real(real32), allocatable :: u(:,:)
        character(len=24)         :: label
        integer                   :: j, r
        logical                   :: same
        write(label,'(a,i0)') 'block fft seed=', fx%seed
        write(*,'(a)') 'test_block_fft '//trim(label)
        one%l_mlx  = .false.
        one%nthr   = 1
        one%l_rows = .true.
        one%l_fft  = .true.
        call fill_polarft_host_table(fx%polarft_host_fixture, one)
        if( .not. fftw_available() )then
            call assert_true(index(one%msg, FFTW_MISSING) > 0, 'polarft_objfun '//trim(label)//': without FFTW the '// &
                &'calculator refuses l_fft with the install''s message: '//one%msg)
            return
        endif
        call assert_int(0, len(one%msg), 'polarft_objfun '//trim(label)//': the block kernel fills the table with '// &
            &'FFTW''s transform: '//one%msg)
        if( len(one%msg) > 0 ) return
        allocate(orow(PH_NROTS, PH_NREFS, PH_NPTCLS), dor(PH_NROTS, PH_NREFS, size(one%order)), &
            &u(PH_NREFS, size(one%order)))
        call oracle_rows(fx, OBJFUN_EUCLID, orow, dists=.true.)
        do j = 1, size(one%order)
            dor(:, :, j) = orow(:, :, one%order(j))
            do r = 1, PH_NREFS
                u(r, j) = real(polar_keyed_u(fx%seed, one%order(j), fx%ref_full(r)), real32)
            end do
        end do
        ent%dists = one%dists
        ent%irots = one%irots
        ent%rows  = one%rows
        chk           = polar_compare_rows(dor, ent)
        chk%draws_bad = polar_draws_off(ent, fx%temps(one%order), u)
        write(*,'(a,es10.3,a,i0,a,i0,a)') '    '//trim(label)//': row error ', chk%err, ', minimising rotation '// &
            &'differs in ', chk%argmin_off, ' of ', chk%npairs, ' pairs'
        call assert_int(0, chk%valid_off, 'polarft_objfun '//trim(label)//': every entry is valid or invalid as the '// &
            &'oracle''s')
        call assert_true(chk%err <= POLAR_ROW_FACTOR * POLAR_FIXTURE_ERR_CPU, 'polarft_objfun '//trim(label)// &
            &': the rows are within twice the CPU calibration''s e_cpu of the oracle''s distances')
        call assert_true(chk%argmin_off <= max(nint(POLAR_ROW_FACTOR) * POLAR_FIXTURE_ROT_CPU, POLAR_FIXTURE_ROT_Q), &
            &'polarft_objfun '//trim(label)//': the minimising rotation differs from the oracle''s in at most '// &
            &'max(2 n_cpu, 1) pairs')
        call assert_int(0, chk%draws_bad, 'polarft_objfun '//trim(label)//': every draw holds on the kernel''s own rows')
        team      = one
        team%nthr = 4
        call fill_polarft_host_table(fx%polarft_host_fixture, team)
        same = len(team%msg) == 0
        if( same ) same = all(team%order == one%order)
        if( same ) same = all(bits_equal(team%dists, one%dists)) .and. all(team%irots == one%irots) .and. &
            &all(bits_equal(team%rows, one%rows))
        call assert_true(same, 'polarft_objfun '//trim(label)//': a team of four fills the table of one thread, '// &
            &'byte for byte: '//team%msg)
    end subroutine test_block_fft

    ! the MLX backend's table of the fixture on the current device: each half one classic block of the best pair,
    ! its table kept (references, particles)
    subroutine device_table( fx, objfun, ds, di, msg )
        type(strategy3D_fixture),      intent(in)  :: fx
        integer,                       intent(in)  :: objfun
        real(real32),                  intent(out) :: ds(PH_NREFS, PH_NPTCLS)
        integer,                       intent(out) :: di(PH_NREFS, PH_NPTCLS)
        character(len=:), allocatable, intent(out) :: msg
        type(polarft_calc)        :: pftc
        type(polar_block_peaks)   :: peaks
        real(real32), allocatable :: temps(:)
        integer,      allocatable :: iptcls(:)
        integer                   :: h, b
        ds = 0._real32
        di = 0
        call polarft_host_calc(fx%polarft_host_fixture, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, &
            &l_mlx=.true., cc_objfun=objfun), pftc, msg)
        if( len(msg) > 0 ) return
        call pftc%set_block_reduction(STRATEGY3D_REDUCE%greedy, 1)
        call pftc%set_block_options(.true., .false.)
        do h = 1, 2
            iptcls = pack([(b, b = 1, PH_NPTCLS)], [(polarft_host_half(b) == h, b = 1, PH_NPTCLS)])
            temps  = [(0._real32, b = 1, size(iptcls))]
            call pftc%submit_block(1, size(iptcls), iptcls, temps)
            msg = pftc%message()
            if( len(msg) > 0 ) return
            call pftc%collect_block_peaks(1, peaks)
            msg = pftc%message()
            if( len(msg) > 0 ) return
            ds(:, iptcls) = peaks%table_scores
            di(:, iptcls) = peaks%table_irots
        end do
        call pftc%kill()
    end subroutine device_table

    ! gate S of a device's table against the oracle's rows at the device's tolerances; the duplicate references'
    ! bits reported
    subroutine judge_device( label, objfun, ds, di, orow )
        character(len=*), intent(in) :: label
        integer,          intent(in) :: objfun
        real(real32),     intent(in) :: ds(:,:)
        integer,          intent(in) :: di(:,:)
        real(real64),     intent(in) :: orow(:,:,:)
        real(real64) :: os(PH_NREFS, PH_NPTCLS)
        integer      :: oi(PH_NREFS, PH_NPTCLS)
        real(real64) :: tol, err
        integer      :: i, r, nkind, nrot, ndup, iw, rw
        call table_of_rows(orow, os, oi)
        iw    = 0
        rw    = 0
        tol   = merge(POLAR_CC_TOL_DEV, POLAR_SCORE_TOL_DEV, objfun == OBJFUN_CC)
        err   = 0._real64
        nkind = 0
        nrot  = 0
        do i = 1, PH_NPTCLS
            do r = 1, PH_NREFS
                if( (di(r, i) == 0) .neqv. (oi(r, i) == 0) )then
                    nkind = nkind + 1
                    cycle
                endif
                if( di(r, i) == 0 ) cycle
                if( abs(real(ds(r, i), real64) - orow(di(r, i), r, i)) > err )then
                    iw = i
                    rw = r
                endif
                err = nan_max(err, abs(real(ds(r, i), real64) - orow(di(r, i), r, i)))
                if( di(r, i) /= oi(r, i) )then
                    if( abs(orow(di(r, i), r, i) - orow(oi(r, i), r, i)) > POLAR_ROW_FACTOR * tol ) nrot = nrot + 1
                endif
            end do
        end do
        ndup = 0
        do i = 1, PH_NPTCLS
            if( .not. bits_equal(ds(STRATEGY3D_DUP_REFS(1), i), ds(STRATEGY3D_DUP_REFS(2), i)) ) ndup = ndup + 1
        end do
        write(*,'(a,es15.8,a,es10.3,a,i0,a,i0,a,i0,a)') '    '//trim(label)//': measured table error ', err, &
            &', tolerance ', tol, ', identical references with other bits for ', ndup, ' particles (largest at '// &
            &'particle ', iw, ', reference ', rw, ')'
        call assert_int(0, nkind, 'polarft_objfun '//trim(label)//': a pair has no finite rotation exactly where the '// &
            &'oracle''s has none')
        call assert_true(err <= tol, 'polarft_objfun '//trim(label)//': every finite table entry is within the frozen '// &
            &'device tolerance of the oracle''s score at its rotation')
        call assert_int(0, nrot, 'polarft_objfun '//trim(label)//': the rotation is the oracle''s first maximum unless '// &
            &'the oracle''s scores at the two differ by at most twice the tolerance')
        call assert_true(all(di(:, STRATEGY3D_ZERO_PTCL) == 0), 'polarft_objfun '//trim(label)//': the particle of '// &
            &'zero power is invalid against every reference')
    end subroutine judge_device

    ! the Euclidean scores are exp(-max(0, d)) of the host block kernel's own rows, bit for bit, and the block
    ! posterior refuses the correlation
    subroutine test_block_rows( fx )
        type(strategy3D_fixture), intent(in) :: fx
        type(polarft_calc)            :: pftc
        character(len=:), allocatable :: msg
        real(real32),     allocatable :: rows(:,:,:), dists(:,:)
        real(real32)                  :: vals(PH_NROTS), expect(PH_NROTS)
        integer,          allocatable :: irots(:,:), iptcls(:)
        integer                       :: b, r, m, nbad
        write(*,'(a)') 'test_block_rows'
        call polarft_host_calc(fx%polarft_host_fixture, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, &
            &l_mlx=.false.), pftc, msg)
        call assert_int(0, len(msg), 'polarft_objfun: the Euclidean calculator is made: '//msg)
        if( len(msg) > 0 ) return
        iptcls = pack([(b, b = 1, PH_NPTCLS)], [(polarft_host_half(b) == 1, b = 1, PH_NPTCLS)])
        iptcls = iptcls(1:min(PFTC_BLOCK_NB, size(iptcls)))
        allocate(dists(PH_NREFS, size(iptcls)), irots(PH_NREFS, size(iptcls)))
        call pftc%set_draw_keys(fx%seed, fx%ref_full)
        call pftc%set_block_options(.true., .false.)
        call pftc%score_block_posterior(size(iptcls), iptcls, PH_NREFS, [(r, r = 1, PH_NREFS)], &
            &fx%temps(iptcls), dists, irots)
        call pftc%block_rows(rows)
        call assert_true(allocated(rows), 'polarft_objfun: the block kernel keeps its rows')
        if( .not. allocated(rows) ) return
        nbad = 0
        do b = 1, size(iptcls)
            do r = 1, PH_NREFS
                call pftc%gen_objfun_vals(r, iptcls(b), [0._real32, 0._real32], vals)
                ! a particle without power has NaN scores where the kernel marks its distances invalid
                if( iptcls(b) == STRATEGY3D_ZERO_PTCL )then
                    if( .not. all(ieee_is_nan(vals)) ) nbad = nbad + 1
                    cycle
                endif
                do m = 1, PH_NROTS
                    expect(m) = 0._real32
                    if( rows(m, r, b) < POLAR_DIST_VALID ) expect(m) = exp(-max(0._real32, rows(m, r, b)))
                end do
                if( .not. all(bits_equal(vals, expect)) ) nbad = nbad + 1
            end do
        end do
        call assert_int(0, nbad, 'polarft_objfun: every Euclidean score row is exp(-max(0, d)) of the block kernel''s '// &
            &'row, bit for bit, and NaN for the particle without power')
        call pftc%kill()
        call polarft_host_calc(fx%polarft_host_fixture, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, &
            &l_mlx=.false., cc_objfun=OBJFUN_CC), pftc, msg)
        call pftc%set_draw_keys(fx%seed, fx%ref_full)
        call pftc%score_block_posterior(size(iptcls), iptcls, PH_NREFS, [(r, r = 1, PH_NREFS)], &
            &fx%temps(iptcls), dists, irots)
        call assert_true(index(pftc%message(), 'requires the Euclidean objective') > 0, 'polarft_objfun: the block '// &
            &'posterior refuses the correlation, as SIMPLE''s does: '//pftc%message())
        call pftc%kill()
    end subroutine test_block_rows

    ! gen_objfun_vals refuses a shift without the continuous evaluators, a reference or a particle it does not hold, a row of another length, an
    ! unknown objective at new and a calculator not ready; a refusal leaves NaN
    subroutine test_refusals( fx )
        type(strategy3D_fixture), intent(in) :: fx
        type(polarft_calc)            :: pftc
        character(len=:), allocatable :: msg
        real(real32)                  :: vals(PH_NROTS), short(PH_NROTS - 1)
        write(*,'(a)') 'test_refusals'
        call polarft_host_calc(fx%polarft_host_fixture, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, &
            &l_mlx=.false., cc_objfun=OBJFUN_CC), pftc, msg)
        call assert_int(0, len(msg), 'polarft_objfun: the correlation''s calculator is made: '//msg)
        if( len(msg) > 0 ) return
        call pftc%gen_objfun_vals(1, 1, [0.5_real32, 0._real32], vals)
        call assert_true(index(pftc%message(), 'needs the continuous evaluators') > 0 .and. all(ieee_is_nan(vals)), &
            &'polarft_objfun: a shift without the continuous evaluators is refused and leaves NaN: '//pftc%message())
        call pftc%gen_objfun_vals(PH_NREFS + 1, 1, [0._real32, 0._real32], vals)
        call assert_true(index(pftc%message(), 'outside 1..nrefs') > 0, 'polarft_objfun: a reference outside the '// &
            &'calculator is refused: '//pftc%message())
        call pftc%gen_objfun_vals(1, PH_NPTCLS + 1, [0._real32, 0._real32], vals)
        call assert_true(index(pftc%message(), 'not in the batch') > 0, 'polarft_objfun: a particle outside the '// &
            &'batch is refused: '//pftc%message())
        call pftc%gen_objfun_vals(1, 1, [0._real32, 0._real32], short)
        call assert_true(index(pftc%message(), 'vals holds nrots') > 0, 'polarft_objfun: a row of another length is '// &
            &'refused: '//pftc%message())
        call pftc%gen_objfun_vals(1, 1, [0._real32, 0._real32], vals)
        call assert_int(0, len(pftc%message()), 'polarft_objfun: an unshifted pair is scored: '//pftc%message())
        call pftc%kill()
        call pftc%gen_objfun_vals(1, 1, [0._real32, 0._real32], vals)
        call assert_true(index(pftc%message(), 'no calculator') > 0, 'polarft_objfun: a killed calculator is '// &
            &'refused: '//pftc%message())
        call pftc%new(parameters(pftsz=PH_PFTSZ, l_mlx=.false., cc_objfun=0), 2, [1, 2], [1, 2])
        call assert_true(index(pftc%message(), 'cc_objfun is OBJFUN_CC or OBJFUN_EUCLID') > 0, 'polarft_objfun: an '// &
            &'unknown objective is refused at new: '//pftc%message())
        call pftc%new(parameters(pftsz=PH_PFTSZ, l_mlx=.false., cc_objfun=OBJFUN_CC), 2, [1, 2], [1, 2])
        call pftc%gen_objfun_vals(1, 1, [0._real32, 0._real32], vals)
        call assert_true(index(pftc%message(), 'not memoized') > 0, 'polarft_objfun: a calculator without memoized '// &
            &'references is refused: '//pftc%message())
        call pftc%kill()
    end subroutine test_refusals

end module mlxf_toy_polarft_objfun_tester
