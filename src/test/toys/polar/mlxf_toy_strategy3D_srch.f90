!@descr: the toy search object of the classic strategies (test only): a miniature of SIMPLE's strategy3D_srch, one particle's search over the references
! SIMPLE's type and procedures under SIMPLE's names for what the toy has: the particle, its previous reference and
! score, the order the references are visited in, the solution stored per reference (SIMPLE's per-thread
! proj_space arrays, here members) and the counts. One object serves the particles of one thread: it is made
! before a team's region and holds every array a search writes. The order is keyed by a seed, the particle and
! each reference's full index, the previous reference moved last as put_last does. Imports no MLX name.
module mlxf_toy_strategy3D_srch
use, intrinsic :: iso_fortran_env, only: real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_nan
use mlxf_test_defs,        only: POLAR_SCORE_INVALID, parameters, strategy3D_spec
use mlxf_toy_polarft_calc, only: polarft_calc, keyed_variate
implicit none

public :: strategy3D_srch, inpl_best
private

! SIMPLE's members under SIMPLE's names, for the members the toy has (iptcl_map: the particle's place in its
! batch); the parameters are a copy (SIMPLE: p_ptr) and the calculator stands for the builder (b_ptr). proj_space_corrs and proj_space_inplinds hold the stored
! solution per reference (inplind 0: none stored); inpl_corrs a pair's scores at every rotation. The toy's own: the
! keys of the order (rnd_seed, ref_full) and its sort keys; a column of in-plane bests given instead of scored
! (l_column: col_corrs, col_inpls, inplind 0 for a pair without a finite rotation); the solution oris_assign leaves
! (sol_ref, sol_inpl, sol_corr) and the peaks extract_peak_oris leaves (peak_*, reference 0 beyond the valid ones)
type :: strategy3D_srch
    type(parameters)                :: params
    type(polarft_calc), pointer     :: b_ptr       => null()
    integer                         :: iptcl       = 0
    integer                         :: iptcl_map   = 0
    integer                         :: ithr        = 0
    integer                         :: nrefs       = 0
    integer                         :: npeaks      = 0
    integer                         :: npeaks_inpl = 0
    integer                         :: nrots       = 0
    integer                         :: nbetter     = 0
    integer                         :: nrefs_eval  = 0
    integer                         :: nsolns      = 0
    integer                         :: prev_ref    = 0
    real(real32)                    :: prev_corr   = 1._real32
    integer,            allocatable :: srch_order(:)
    real(real32),       allocatable :: proj_space_corrs(:)
    integer,            allocatable :: proj_space_inplinds(:)
    real(real32),       allocatable :: inpl_corrs(:)
    integer                         :: rnd_seed    = 0
    integer,            allocatable :: ref_full(:)
    real(real64),       allocatable :: order_keys(:)
    integer,            allocatable :: order_work(:)
    logical                         :: l_column    = .false.
    real(real32),       allocatable :: col_corrs(:)
    integer,            allocatable :: col_inpls(:)
    integer                         :: sol_ref     = 0
    integer                         :: sol_inpl    = 0
    real(real32)                    :: sol_corr    = POLAR_SCORE_INVALID
    integer,            allocatable :: peak_refs(:)
    integer,            allocatable :: peak_inpls(:)
    real(real32),       allocatable :: peak_corrs(:)
    logical,            allocatable :: peak_taken(:)
    logical                         :: exists      = .false.
  contains
    procedure :: new
    procedure :: prep4srch
    procedure :: store_solution
    procedure :: kill
    procedure :: set_order_keys
    procedure :: set_column
    procedure :: ref_inpl_best
    procedure :: make_order
    procedure :: take_solution
end type strategy3D_srch

contains

    ! the search object of a thread for the particle of spec, on the references of build (the calculator); every
    ! array a search writes is allocated here
    subroutine new( self, params, spec, build )
        class(strategy3D_srch),     intent(inout) :: self
        type(parameters),           intent(in)    :: params
        type(strategy3D_spec),      intent(in)    :: spec
        type(polarft_calc), target, intent(inout) :: build
        integer :: r
        call self%kill
        self%params      = params
        self%b_ptr       => build
        self%iptcl       = spec%iptcl
        self%iptcl_map   = spec%iptcl_map
        self%nrefs       = build%get_nrefs()
        self%nrots       = 2 * build%get_pftsz()
        self%npeaks      = max(1, params%npeaks)
        self%npeaks_inpl = params%npeaks_inpl
        allocate(self%srch_order(self%nrefs), self%proj_space_corrs(self%nrefs), &
            &self%proj_space_inplinds(self%nrefs), self%inpl_corrs(self%nrots), self%order_keys(self%nrefs), &
            &self%order_work(self%nrefs), &
            &self%col_corrs(self%nrefs), self%col_inpls(self%nrefs), self%peak_refs(self%npeaks), &
            &self%peak_inpls(self%npeaks), self%peak_corrs(self%npeaks), self%peak_taken(self%nrefs))
        self%peak_taken = .false.
        self%ref_full   = [(r, r = 1, self%nrefs)]
        self%exists     = .true.
    end subroutine new

    ! the stored solution emptied, the visiting order made, and the previous score max(0, the previous reference's
    ! in-plane best)
    subroutine prep4srch( self )
        class(strategy3D_srch), intent(inout) :: self
        real(real32) :: corr
        integer      :: irot, ir
        call make_order(self)
        self%proj_space_corrs    = POLAR_SCORE_INVALID
        self%proj_space_inplinds = 0
        self%nsolns              = 0
        self%nbetter             = 0
        self%nrefs_eval          = 0
        self%prev_corr           = 0._real32
        ir                       = self%prev_ref
        if( ir >= 1 .and. ir <= self%nrefs )then
            call ref_inpl_best(self, ir, irot, corr)
            self%prev_corr = max(0._real32, corr)
        endif
    end subroutine prep4srch

    ! the visiting order of the particle: its references by ascending keyed variate, the lower index first among
    ! equal variates (a stable merge sort, no allocation), the previous reference then exchanged with the last
    subroutine make_order( self )
        class(strategy3D_srch), intent(inout) :: self
        integer :: r, w, lo, mid, hi, i, j, k, n
        n = self%nrefs
        do r = 1, n
            self%order_keys(r) = keyed_variate(self%rnd_seed, self%iptcl, self%ref_full(r))
            self%srch_order(r) = r
        end do
        w = 1
        do
            if( w >= n ) exit
            do lo = 1, n, 2 * w
                mid = min(lo + w - 1, n)
                hi  = min(lo + 2 * w - 1, n)
                if( mid >= hi ) cycle
                i = lo
                j = mid + 1
                do k = lo, hi
                    if( j > hi )then
                        self%order_work(k) = self%srch_order(i)
                        i = i + 1
                    else if( i > mid )then
                        self%order_work(k) = self%srch_order(j)
                        j = j + 1
                    else if( self%order_keys(self%srch_order(j)) < self%order_keys(self%srch_order(i)) )then
                        self%order_work(k) = self%srch_order(j)
                        j = j + 1
                    else
                        self%order_work(k) = self%srch_order(i)
                        i = i + 1
                    endif
                end do
                self%srch_order(lo:hi) = self%order_work(lo:hi)
            end do
            w = 2 * w
        end do
        call put_last(self%prev_ref, self%srch_order)
    end subroutine make_order

    ! a solution found elsewhere (the device's reduction of the particle) stored as the search's own: the
    ! references picked (0 for none) with their rotations and scores, and the references evaluated
    subroutine take_solution( self, refs, inpls, corrs, nevals )
        class(strategy3D_srch), intent(inout) :: self
        integer,                intent(in)    :: refs(:), inpls(:)
        real(real32),           intent(in)    :: corrs(:)
        integer,                intent(in)    :: nevals
        integer :: j
        self%proj_space_corrs    = POLAR_SCORE_INVALID
        self%proj_space_inplinds = 0
        self%nsolns              = 0
        do j = 1, size(refs)
            if( refs(j) < 1 .or. refs(j) > self%nrefs ) cycle
            call store_solution(self, refs(j), inpls(j), corrs(j))
        end do
        self%nrefs_eval = nevals
    end subroutine take_solution

    ! reference ref keeps the larger of its stored score and corr, with its rotation: an equal score does not
    ! replace the stored one; the first one stored counts a solution
    subroutine store_solution( self, ref, inpl_ind, corr )
        class(strategy3D_srch), intent(inout) :: self
        integer,                intent(in)    :: ref, inpl_ind
        real(real32),           intent(in)    :: corr
        if( self%proj_space_inplinds(ref) == 0 )then
            self%nsolns = self%nsolns + 1
        else if( corr <= self%proj_space_corrs(ref) )then
            return
        endif
        self%proj_space_corrs(ref)    = corr
        self%proj_space_inplinds(ref) = inpl_ind
    end subroutine store_solution

    ! idempotent: the arrays released, the calculator forgotten
    subroutine kill( self )
        class(strategy3D_srch), intent(inout) :: self
        if( .not. self%exists ) return
        deallocate(self%srch_order, self%proj_space_corrs, self%proj_space_inplinds, self%inpl_corrs, &
            &self%order_keys, self%order_work, self%col_corrs, self%col_inpls, self%peak_refs, self%peak_inpls, self%peak_corrs, &
            &self%peak_taken)
        if( allocated(self%ref_full) ) deallocate(self%ref_full)
        self%b_ptr    => null()
        self%iptcl    = 0
        self%iptcl_map = 0
        self%nrefs    = 0
        self%prev_ref = 0
        self%l_column = .false.
        self%sol_ref  = 0
        self%sol_inpl = 0
        self%exists   = .false.
    end subroutine kill

    ! the keys of the visiting order: the seed and each reference's full index (made before a team's region)
    subroutine set_order_keys( self, seed, ref_full )
        class(strategy3D_srch), intent(inout) :: self
        integer,                intent(in)    :: seed
        integer,                intent(in)    :: ref_full(:)
        self%rnd_seed = seed
        self%ref_full = ref_full
    end subroutine set_order_keys

    ! the in-plane bests of the particle's references given instead of scored (per reference the score and the
    ! rotation, rotation 0 for a pair without a finite rotation); no allocation
    subroutine set_column( self, corrs, inpls )
        class(strategy3D_srch), intent(inout) :: self
        real(real32),           intent(in)    :: corrs(:)
        integer,                intent(in)    :: inpls(:)
        self%col_corrs = corrs(1:self%nrefs)
        self%col_inpls = inpls(1:self%nrefs)
        self%l_column  = .true.
    end subroutine set_column

    ! the in-plane best of reference iref for the particle: its rotation (0 when no rotation is finite) and score,
    ! from the calculator's gen_objfun_vals at zero shift or from the column given
    subroutine ref_inpl_best( self, iref, irot, corr )
        class(strategy3D_srch), intent(inout) :: self
        integer,                intent(in)    :: iref
        integer,                intent(out)   :: irot
        real(real32),           intent(out)   :: corr
        if( self%l_column )then
            irot = self%col_inpls(iref)
            corr = POLAR_SCORE_INVALID
            if( irot > 0 ) corr = self%col_corrs(iref)
            return
        endif
        call self%b_ptr%gen_objfun_vals(iref, self%iptcl, [0._real32, 0._real32], self%inpl_corrs)
        call inpl_best(self%inpl_corrs, irot, corr)
    end subroutine ref_inpl_best

    ! a row's in-plane best: the first maximum over its rotations that are not NaN (SIMPLE's maxloc of a row
    ! without NaN); rotation 0 and POLAR_SCORE_INVALID when none is
    pure subroutine inpl_best( vals, irot, corr )
        real(real32), intent(in)  :: vals(:)
        integer,      intent(out) :: irot
        real(real32), intent(out) :: corr
        integer :: r
        irot = 0
        corr = POLAR_SCORE_INVALID
        do r = 1, size(vals)
            if( ieee_is_nan(vals(r)) ) cycle
            if( irot == 0 )then
                irot = r
                corr = vals(r)
            else if( vals(r) > corr )then
                irot = r
                corr = vals(r)
            endif
        end do
    end subroutine inpl_best

    ! SIMPLE's put_last: the last occurrence of which exchanged with the last element; nothing when absent or last
    pure subroutine put_last( which, arr )
        integer, intent(in)    :: which
        integer, intent(inout) :: arr(:)
        integer :: i, pos, n
        n   = size(arr)
        pos = 0
        do i = n, 1, -1
            if( arr(i) == which )then
                pos = i
                exit
            endif
        end do
        if( pos == 0 .or. pos == n ) return
        arr(pos) = arr(n)
        arr(n)   = which
    end subroutine put_last

end module mlxf_toy_strategy3D_srch
