!@descr: the toy strategies' peak extraction (test only): miniatures of SIMPLE's extract_peak_ori and extract_peak_oris over a search object's stored solution
! SIMPLE's procedures under SIMPLE's names. The best pair is the first maximum of the stored scores (the lowest
! reference among equals); the best npeaks are taken in rounds of the first maximum among those not yet taken, so
! that the boundary keeps the lower index as SIMPLE's maxnloc does and equals come in ascending index. A reference
! without a stored solution (no finite rotation) is never chosen: with none the solution is reference 0. Under the
! correlation a negative score is reported as 0 after the choice, as SIMPLE does. Imports no MLX name.
module mlxf_toy_strategy3D_utils
use, intrinsic :: iso_fortran_env, only: real32
use mlxf_test_defs,                only: POLAR_SCORE_INVALID, OBJFUN_CC
use mlxf_toy_strategy3D_srch,      only: strategy3D_srch
implicit none

public :: extract_peak_ori, extract_peak_oris
private

contains

    ! the search's solution: the stored reference of the largest score, the lowest among equals, its rotation and
    ! score, left in s (sol_ref, sol_inpl, sol_corr)
    subroutine extract_peak_ori( s )
        type(strategy3D_srch), intent(inout) :: s
        integer :: iref
        iref       = first_stored_max(s)
        s%sol_ref  = iref
        s%sol_inpl = 0
        s%sol_corr = POLAR_SCORE_INVALID
        if( iref == 0 ) return
        s%sol_inpl = s%proj_space_inplinds(iref)
        s%sol_corr = reported(s, s%proj_space_corrs(iref))
    end subroutine extract_peak_ori

    ! the search's npeaks best stored references in descending score, the lower index first among equals, their
    ! rotations and scores, left in s (peak_refs, peak_inpls, peak_corrs), reference 0 beyond the stored ones
    subroutine extract_peak_oris( s, npeaks )
        type(strategy3D_srch), intent(inout) :: s
        integer,               intent(in)    :: npeaks
        integer :: j, iref
        s%peak_refs  = 0
        s%peak_inpls = 0
        s%peak_corrs = POLAR_SCORE_INVALID
        s%peak_taken = .false.
        do j = 1, min(npeaks, size(s%peak_refs))
            iref = first_stored_max(s)
            if( iref == 0 ) exit
            s%peak_taken(iref) = .true.
            s%peak_refs(j)     = iref
            s%peak_inpls(j)    = s%proj_space_inplinds(iref)
            s%peak_corrs(j)    = reported(s, s%proj_space_corrs(iref))
        end do
        s%peak_taken = .false.
    end subroutine extract_peak_oris

    ! the first stored reference of the largest score among those not taken; 0 when none is stored
    pure integer function first_stored_max( s ) result(best)
        type(strategy3D_srch), intent(in) :: s
        integer :: r
        best = 0
        do r = 1, s%nrefs
            if( s%proj_space_inplinds(r) == 0 .or. s%peak_taken(r) ) cycle
            if( best == 0 )then
                best = r
            else if( s%proj_space_corrs(r) > s%proj_space_corrs(best) )then
                best = r
            endif
        end do
    end function first_stored_max

    ! a chosen score as the strategies report it: a negative correlation becomes 0
    pure real(real32) function reported( s, corr )
        type(strategy3D_srch), intent(in) :: s
        real(real32),          intent(in) :: corr
        reported = corr
        if( s%params%cc_objfun == OBJFUN_CC ) reported = max(0._real32, corr)
    end function reported

end module mlxf_toy_strategy3D_utils
