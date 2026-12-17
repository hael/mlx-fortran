!@descr: the toy greedy strategy (test only): a miniature of SIMPLE's strategy3D_greedy, the best pair of a particle over every reference
! SIMPLE's type and procedures under SIMPLE's names. srch visits every reference in the search object's order,
! takes each one's in-plane best and stores it; oris_assign extracts the best pair. Zero shift only: SIMPLE's
! shift search before and after the loop is not modelled. The toy's object serves a thread's particles: the
! particle comes from spec at srch, its previous reference from os, where the solution is written. Imports no MLX
! name.
module mlxf_toy_strategy3D_greedy
use, intrinsic :: iso_fortran_env, only: real32
use mlxf_test_defs,                only: parameters, strategy3D_spec, oris
use mlxf_toy_polarft_calc,         only: polarft_calc
use mlxf_toy_strategy3D_srch,      only: strategy3D_srch
use mlxf_toy_strategy3D_utils,     only: extract_peak_ori
implicit none

public :: strategy3D_greedy
private

! SIMPLE's strategy3D_pftc's search object s and strategy3D's spec, held directly (the toy has no abstract parents)
type :: strategy3D_greedy
    type(strategy3D_srch) :: s
    type(strategy3D_spec) :: spec
  contains
    procedure :: new
    procedure :: srch
    procedure :: oris_assign
    procedure :: kill
end type strategy3D_greedy

contains

    subroutine new( self, params, spec, build )
        class(strategy3D_greedy),   intent(inout) :: self
        type(parameters),           intent(in)    :: params
        type(strategy3D_spec),      intent(in)    :: spec
        type(polarft_calc), target, intent(inout) :: build
        call self%s%new(params, spec, build)
        self%spec = spec
    end subroutine new

    ! the search of particle spec%iptcl, its previous reference os%ref(iptcl); the solution goes to os
    subroutine srch( self, os, ithr )
        class(strategy3D_greedy), intent(inout) :: self
        type(oris),               intent(inout) :: os
        integer,                  intent(in)    :: ithr
        real(real32) :: corr
        integer      :: isample, iref, irot, iptcl
        iptcl           = self%spec%iptcl
        self%s%iptcl    = iptcl
        self%s%iptcl_map = self%spec%iptcl_map
        self%s%ithr     = ithr
        self%s%prev_ref = os%ref(iptcl)
        call self%s%prep4srch()
        do isample = 1, self%s%nrefs
            iref = self%s%srch_order(isample)
            call self%s%ref_inpl_best(iref, irot, corr)
            if( irot > 0 ) call self%s%store_solution(iref, irot, corr)
        end do
        self%s%nrefs_eval = self%s%nrefs
        call oris_assign(self)
        os%ref(iptcl)    = self%s%sol_ref
        os%inpl(iptcl)   = self%s%sol_inpl
        os%corr(iptcl)   = self%s%sol_corr
        os%nevals(iptcl) = self%s%nrefs_eval
    end subroutine srch

    subroutine oris_assign( self )
        class(strategy3D_greedy), intent(inout) :: self
        call extract_peak_ori(self%s)
    end subroutine oris_assign

    subroutine kill( self )
        class(strategy3D_greedy), intent(inout) :: self
        call self%s%kill
    end subroutine kill

end module mlxf_toy_strategy3D_greedy
