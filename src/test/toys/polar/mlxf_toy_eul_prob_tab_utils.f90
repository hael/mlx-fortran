!@descr: the toy's table utilities (test only): SIMPLE's rules of the dense table's map path (the screen's pool, the disk, the running width cutoff, the pose's loss, the distance of a score, the temperature) and the view distance of its cone test
! The map path's rules are SIMPLE's, with its names, dummy lists and arithmetic: the pool's size by the quantile of
! the origin's posterior, the disk for a particle not yet centred or wide, the disk's radius, the running set of the
! best screen losses that bounds the widths computed, the insertion's loss with the map's prior, the distance of a
! score and the posterior temperature. The view distance is SIMPLE's cone_view_dist in c1 without the mirror view.
module mlxf_toy_eul_prob_tab_utils
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
use mlxf_test_defs,                only: SCREEN_QUANTILE, PROB_SCORE_TINY, OBJFUN_CC, OBJFUN_EUCLID
implicit none

public :: cone_view_dist, screen_pool_size, shift_needs_disk, disk_radius_px, insert_pose_loss, update_screen_best, &
          eulprob_dist_switch, posterior_temperature
private

contains

    ! the view distance (degrees) of direction v from the seed direction v_seed, both unit vectors
    pure real(real64) function cone_view_dist( v_seed, v ) result(dist)
        real(real64), intent(in) :: v_seed(3), v(3)
        dist = acos(max(-1._real64, min(1._real64, dot_product(v_seed, v)))) * 180._real64 / acos(-1._real64)
    end function cone_view_dist

    ! the size of a particle's screen pool: the smallest leading set of the ascending origin distances holding
    ! SCREEN_QUANTILE of the posterior at temperature temp (weights exp(-temp (d - d_min))); n when none does
    pure integer function screen_pool_size( dists_sorted, n, temp )
        real(real32), intent(in) :: dists_sorted(:)
        integer,      intent(in) :: n
        real(real64), intent(in) :: temp
        real(real64) :: w(n), tot, acc
        integer      :: k
        screen_pool_size = n
        if( n < 1 ) return
        do k = 1, n
            w(k) = exp(-max(0._real64, temp) * real(dists_sorted(k) - dists_sorted(1), real64))
        end do
        tot = sum(w)
        if( .not. (tot > 0._real64) ) return
        acc = 0._real64
        do k = 1, n
            acc = acc + w(k)
            if( acc >= real(SCREEN_QUANTILE, real64) * tot )then
                screen_pool_size = k
                return
            endif
        end do
    end function screen_pool_size

    ! the dynamic centring's rule: a particle searches the disk when it has no history (a negative width) or when
    ! three of its prior widths exceed the window
    pure logical function shift_needs_disk( shsig, trs )
        real(real32), intent(in) :: shsig, trs
        shift_needs_disk = shsig < 0._real32 .or. 3._real32 * shsig > trs
    end function shift_needs_disk

    ! the disk's radius: three sigma of the map's prior in pixels, bounded by the box
    pure real(real32) function disk_radius_px( shift_sigma, smpd, box )
        real(real32), intent(in) :: shift_sigma, smpd
        integer,      intent(in) :: box
        disk_radius_px = min(3._real32 * shift_sigma / smpd, 0.5_real32 * real(box, real32) - 1._real32)
    end function disk_radius_px

    ! a pose's loss for the weighted insertion: the data term dist with the map's prior (weight prior_w) on the
    ! pose's increment du from the stored shift at the particle's physical temperature temp
    pure real(real32) function insert_pose_loss( dist, du, prior_w, temp )
        real(real32), intent(in) :: dist, temp
        real(real64), intent(in) :: du(2), prior_w
        insert_pose_loss = dist
        if( temp > 0._real32 ) insert_pose_loss = dist + real(prior_w * sum(du**2) / real(temp, real64), real32)
    end function insert_pose_loss

    ! the running set of the best screen losses, which bounds the widths computed: a finite loss below the worst of
    ! the set replaces it
    pure subroutine update_screen_best( loss, best_losses )
        real(real32), intent(in)    :: loss
        real(real32), intent(inout) :: best_losses(:)
        integer :: worst
        if( size(best_losses) < 1 ) return
        if( .not. ieee_is_finite(loss) ) return
        worst = maxloc(best_losses, dim=1)
        if( loss < best_losses(worst) ) best_losses(worst) = loss
    end subroutine update_screen_best

    ! the table's distance of a score under the objective: 1 - max(0, cc), or -log(score), huge below TINY
    elemental real(real32) function eulprob_dist_switch( corr, cc_objfun ) result(dist)
        real(real32), intent(in) :: corr
        integer,      intent(in) :: cc_objfun
        dist = corr
        select case( cc_objfun )
            case( OBJFUN_CC )
                if( corr < 0._real32 )then
                    dist = 0._real32
                else
                    dist = corr
                endif
                dist = 1._real32 - dist
            case( OBJFUN_EUCLID )
                if( corr < PROB_SCORE_TINY )then
                    dist = huge(dist)
                else
                    dist = -log(corr)
                endif
        end select
    end function eulprob_dist_switch

    ! the Gaussian noise model's temperature of a particle's weighted square sum: pi wsqsum / (2 pftsz)
    pure real(real32) function posterior_temperature( wsqsum, pftsz ) result(temp)
        real(real64), intent(in) :: wsqsum
        integer,      intent(in) :: pftsz
        temp = real(acos(-1._real64) * wsqsum / (2._real64 * real(pftsz, real64)), real32)
    end function posterior_temperature

end module mlxf_toy_eul_prob_tab_utils
