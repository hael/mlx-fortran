!@descr: test support of the classic strategies: the route's and the oracle's score tables of the strategy fixture, the expected visiting order, the oracle's reductions over valid entries
! Shared by the testers of sub-suites polarft_objfun and strategy3D. The route's rows are the calculator's
! gen_objfun_vals on the host backend, its table the first maximum of each row's finite rotations taken here; the
! oracle's rows are mlxf_oracle_polar_objfun's direct sums in double precision on the fixture's rings, which feed
! oracle_polar_pair as they are. A pair without a finite rotation has rotation 0 and the score POLAR_SCORE_INVALID.
! The expected order restates the keyed order with the oracles' variate; the reductions apply the oracle's to the
! valid entries, reference 0 where none is valid.
module mlxf_strategy3D_tables
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_nan
use mlxf_test_defs,            only: PH_PFTSZ, PH_NROTS, PH_KFROM, PH_NK, PH_NREFS, PH_NPTCLS, OBJFUN_CC, &
                                     POLAR_SCORE_INVALID, POLAR_DIST_MAX, POLAR_DIST_INVALID, parameters, &
                                     strategy3D_fixture
use mlxf_toy_polarft_calc,     only: polarft_calc
use mlxf_polarft_host_fixture, only: polarft_host_half, polarft_host_calc
use mlxf_oracle_polar_objfun,  only: oracle_polar_pair, oracle_polar_score, oracle_polar_greedy, oracle_polar_best_k, &
                                     oracle_polar_shc
use mlxf_oracle_polar,         only: polar_keyed_u
implicit none

public :: route_rows, oracle_rows, table_of_rows, expected_order, valid_greedy, valid_best_k, valid_shc
private

contains

    ! the route's scores of every rotation of every pair (rotations, references of the particle's half, particles)
    ! under the objective, from a host calculator of the fixture; the first refusal in msg
    subroutine route_rows( fx, objfun, rows, msg, l_fft )
        type(strategy3D_fixture),      intent(in)  :: fx
        integer,                       intent(in)  :: objfun
        real(real32),                  intent(out) :: rows(PH_NROTS, PH_NREFS, PH_NPTCLS)
        character(len=:), allocatable, intent(out) :: msg
        logical, optional,             intent(in)  :: l_fft
        type(polarft_calc) :: pftc
        integer            :: i, r
        logical            :: l_f
        rows = 0._real32
        l_f  = .false.
        if( present(l_fft) ) l_f = l_fft
        call polarft_host_calc(fx%polarft_host_fixture, parameters(pftsz=PH_PFTSZ, box=2 * PH_PFTSZ, nthr=1, &
            &l_mlx=.false., cc_objfun=objfun, l_fft=l_f), pftc, msg)
        if( len(msg) > 0 ) return
        do i = 1, PH_NPTCLS
            do r = 1, PH_NREFS
                call pftc%gen_objfun_vals(r, i, [0._real32, 0._real32], rows(:, r, i))
                if( len(pftc%message()) > 0 )then
                    msg = pftc%message()
                    return
                endif
            end do
        end do
        call pftc%kill()
    end subroutine route_rows

    ! the oracle's scores of every rotation of every pair: oracle_polar_pair's correlation, or the score of its
    ! distance, NaN where the oracle's power is not positive; with dists the distances themselves, the invalid
    ! marker where one is above POLAR_DIST_MAX or NaN (the host block kernel's rows)
    subroutine oracle_rows( fx, objfun, rows, dists )
        type(strategy3D_fixture), intent(in)  :: fx
        integer,                  intent(in)  :: objfun
        real(real64),             intent(out) :: rows(PH_NROTS, PH_NREFS, PH_NPTCLS)
        logical, optional,        intent(in)  :: dists
        type(oracle_polar_pair) :: pair
        real(real64)            :: sigma2(PH_NK), d
        integer                 :: i, h, r, k, irot
        logical                 :: l_dists
        l_dists = .false.
        if( present(dists) ) l_dists = dists
        do i = 1, PH_NPTCLS
            h = polarft_host_half(i)
            do k = 1, PH_NK
                sigma2(k) = real(PH_KFROM + k - 1, real64) / fx%w(k, h)
            end do
            do r = 1, PH_NREFS
                call pair%new(2 * PH_PFTSZ, PH_KFROM, fx%rref(:, :, r, h), cmplx(fx%x(:, :, i), kind=real64))
                call pair%set_weights(real(fx%ctf(:, :, i), real64), sigma2)
                do irot = 1, PH_NROTS
                    if( l_dists )then
                        d = pair%dist(irot, [0._real64, 0._real64])
                        if( ieee_is_nan(d) .or. d > POLAR_DIST_MAX ) d = real(POLAR_DIST_INVALID, real64)
                        rows(irot, r, i) = d
                    else if( objfun == OBJFUN_CC )then
                        rows(irot, r, i) = pair%cc(irot, [0._real64, 0._real64])
                    else
                        rows(irot, r, i) = oracle_polar_score(pair%dist(irot, [0._real64, 0._real64]))
                    endif
                end do
            end do
        end do
        call pair%kill()
    end subroutine oracle_rows

    ! per pair the first maximum of a row's finite rotations and its score; rotation 0 and POLAR_SCORE_INVALID
    ! where none is finite
    subroutine table_of_rows( rows, scores, irots )
        real(real64), intent(in)  :: rows(:,:,:)
        real(real64), intent(out) :: scores(size(rows, 2), size(rows, 3))
        integer,      intent(out) :: irots(size(rows, 2), size(rows, 3))
        integer :: i, r, m
        do i = 1, size(rows, 3)
            do r = 1, size(rows, 2)
                irots(r, i)  = 0
                scores(r, i) = real(POLAR_SCORE_INVALID, real64)
                do m = 1, size(rows, 1)
                    if( ieee_is_nan(rows(m, r, i)) ) cycle
                    if( irots(r, i) == 0 )then
                        irots(r, i)  = m
                        scores(r, i) = rows(m, r, i)
                    else if( rows(m, r, i) > scores(r, i) )then
                        irots(r, i)  = m
                        scores(r, i) = rows(m, r, i)
                    endif
                end do
            end do
        end do
    end subroutine table_of_rows

    ! the visiting order of particle iptcl: its references by ascending keyed variate of (seed, iptcl, the full
    ! index), the lower index first among equals, then prev exchanged with the last
    function expected_order( seed, iptcl, ref_full, prev ) result(order)
        integer, intent(in) :: seed, iptcl, ref_full(:), prev
        integer      :: order(size(ref_full)), j, r, best, pos
        real(real64) :: u(size(ref_full))
        logical      :: used(size(ref_full))
        do r = 1, size(ref_full)
            u(r) = polar_keyed_u(seed, iptcl, ref_full(r))
        end do
        used = .false.
        do j = 1, size(ref_full)
            best = 0
            do r = 1, size(ref_full)
                if( used(r) ) cycle
                if( best == 0 )then
                    best = r
                else if( u(r) < u(best) )then
                    best = r
                endif
            end do
            order(j)   = best
            used(best) = .true.
        end do
        pos = findloc(order, prev, dim=1, back=.true.)
        if( pos > 0 .and. pos < size(order) )then
            order(pos)         = order(size(order))
            order(size(order)) = prev
        endif
    end function expected_order

    ! the oracle's best pair over the valid entries (rotation above 0); 0 when none is valid
    integer function valid_greedy( scores, irots ) result(iref)
        real(real64), intent(in) :: scores(:)
        integer,      intent(in) :: irots(:)
        integer, allocatable :: idx(:)
        integer              :: r
        idx  = pack([(r, r = 1, size(scores))], irots > 0)
        iref = 0
        if( size(idx) > 0 ) iref = idx(oracle_polar_greedy(scores(idx)))
    end function valid_greedy

    ! the oracle's k best over the valid entries, zeros beyond them
    function valid_best_k( scores, irots, k ) result(refs)
        real(real64), intent(in) :: scores(:)
        integer,      intent(in) :: irots(:), k
        integer              :: refs(k), j
        integer, allocatable :: idx(:), picks(:)
        integer              :: r
        idx  = pack([(r, r = 1, size(scores))], irots > 0)
        refs = 0
        if( size(idx) == 0 ) return
        picks = oracle_polar_best_k(scores(idx), k)
        do j = 1, k
            if( picks(j) > 0 ) refs(j) = idx(picks(j))
        end do
    end function valid_best_k

    ! the oracle's hill climb in the order given from prev_corr, an invalid entry never improving: its pick (0 when
    ! it is not valid) and the references scored
    function valid_shc( scores, irots, order, prev_corr ) result(pick)
        real(real64), intent(in) :: scores(:)
        integer,      intent(in) :: irots(:), order(:)
        real(real64), intent(in) :: prev_corr
        integer      :: pick(2)
        real(real64) :: s(size(scores))
        s = scores
        where( irots == 0 ) s = real(POLAR_SCORE_INVALID, real64)
        call oracle_polar_shc(s, order, prev_corr, pick(1), pick(2))
        if( pick(1) > 0 )then
            if( irots(pick(1)) == 0 ) pick(1) = 0
        endif
    end function valid_shc

end module mlxf_strategy3D_tables
