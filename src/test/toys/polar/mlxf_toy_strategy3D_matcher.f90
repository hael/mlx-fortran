!@descr: the toy batch owner of the classic strategies (test only): strategy3D_batch, the miniature of the particle loop of SIMPLE's refine3D_exec
! An addition: SIMPLE's loop is part of refine3D_exec, which takes the builder, the command line and the
! iteration's controls the toy does not model. The batch runs one reduction over its particles: the best pair
! (strategy3D_greedy), the best npeaks (its extract_peak_oris after it) or the first improvement (strategy3D_shc).
! On the host backend a team runs the particles under a dynamic schedule, as refine3D_exec does, one strategy
! object per thread made before the region, each scoring its references through the calculator; nothing is
! allocated and nothing is dispatched inside the region. On the MLX backend one thread cuts the particles into
! blocks of one half, queues each with its reduction (one or two in flight), and hands each particle's reduced
! result to a strategy object, which assigns it as on the host. It holds no MLX state and imports no MLX name.
module mlxf_toy_strategy3D_matcher
!$ use omp_lib,                 only: omp_get_thread_num
use, intrinsic :: iso_fortran_env, only: real32
use mlxf_test_defs,             only: STRATEGY3D_REDUCE, PFTC_BLOCK_NB, parameters, strategy3D_spec, oris, &
                                      polar_block_peaks
use mlxf_toy_polarft_calc,      only: polarft_calc
use mlxf_toy_strategy3D_greedy, only: strategy3D_greedy
use mlxf_toy_strategy3D_shc,    only: strategy3D_shc
use mlxf_toy_strategy3D_utils,  only: extract_peak_oris
implicit none

public :: strategy3D_batch
private

! the calculator (SIMPLE's builder), the parameters, the particles (project indices), the reduction, the keys of
! the visiting order (the seed and each reference's full index), the MLX branch's blocks (particles per block,
! blocks in flight, whether the tables are kept), the tables of the last search under l_rows (references,
! particles by index: score and rotation), the last refusal
type :: strategy3D_batch
    type(polarft_calc), pointer   :: pftc      => null()
    type(parameters)              :: params
    integer,          allocatable :: pinds(:)
    integer                       :: reduce    = STRATEGY3D_REDUCE%greedy
    integer                       :: nrefs     = 0
    integer                       :: rnd_seed  = 0
    integer,          allocatable :: ref_full(:)
    logical                       :: l_keys    = .false.
    integer                       :: block_nb  = PFTC_BLOCK_NB
    integer                       :: nslots    = 1
    logical                       :: l_rows    = .false.
    real(real32),     allocatable :: tab_scores(:,:)
    integer,          allocatable :: tab_irots(:,:)
    character(len=:), allocatable :: msg
    logical                       :: existence = .false.
  contains
    procedure :: new
    procedure :: kill
    procedure :: set_draw_keys
    procedure :: srch_batch
    procedure :: set_fill_options
    procedure :: batch_table
    procedure :: message
end type strategy3D_batch

contains

    ! the batch of the particles pinds (project indices the calculator holds) under the reduction reduce
    ! (STRATEGY3D_REDUCE) with params%npeaks peaks; a refusal (message) leaves it not existing
    subroutine new( self, params, pftc, pinds, reduce )
        class(strategy3D_batch),    intent(inout) :: self
        type(parameters),           intent(in)    :: params
        type(polarft_calc), target, intent(inout) :: pftc
        integer,                    intent(in)    :: pinds(:)
        integer,                    intent(in)    :: reduce
        integer :: r
        call self%kill
        if( .not. pftc%ref_tiles_current() )then
            ! a calculator that was refused, or whose references wait: its last reason is quoted
            self%msg = 'strategy3D_batch%new: refused: the calculator''s references are not memoized (memoize_refs): '// &
                &pftc%message()
        else if( size(pinds) < 1 )then
            self%msg = 'strategy3D_batch%new: refused: no particles'
        else if( has_repeat(pinds) )then
            self%msg = 'strategy3D_batch%new: refused: the particles repeat one (two threads would write its orientation)'
        else if( reduce /= STRATEGY3D_REDUCE%greedy .and. reduce /= STRATEGY3D_REDUCE%peaks .and. &
            &reduce /= STRATEGY3D_REDUCE%shc )then
            self%msg = 'strategy3D_batch%new: refused: the reduction is greedy, peaks or shc (STRATEGY3D_REDUCE)'
        else if( params%npeaks < 1 )then
            self%msg = 'strategy3D_batch%new: refused: npeaks is at least 1'
        else if( params%nthr < 1 )then
            self%msg = 'strategy3D_batch%new: refused: the team has at least one thread'
        endif
        if( len(self%msg) > 0 ) return
        self%pftc      => pftc
        self%params    = params
        self%pinds     = pinds
        self%reduce    = reduce
        self%nrefs     = pftc%get_nrefs()
        self%ref_full  = [(r, r = 1, self%nrefs)]
        self%existence = .true.
    end subroutine new

    ! idempotent: the batch forgets its calculator and releases its arrays
    subroutine kill( self )
        class(strategy3D_batch), intent(inout) :: self
        self%pftc => null()
        if( allocated(self%pinds) ) deallocate(self%pinds)
        if( allocated(self%ref_full) ) deallocate(self%ref_full)
        self%reduce    = STRATEGY3D_REDUCE%greedy
        self%nrefs     = 0
        self%rnd_seed  = 0
        self%l_keys    = .false.
        self%block_nb  = PFTC_BLOCK_NB
        self%nslots    = 1
        self%l_rows    = .false.
        if( allocated(self%tab_scores) ) deallocate(self%tab_scores)
        if( allocated(self%tab_irots) ) deallocate(self%tab_irots)
        self%msg       = ''
        self%existence = .false.
    end subroutine kill

    ! the keys of the visiting order: the seed and each reference's full index, given to the calculator as the
    ! keys of its draws too
    subroutine set_draw_keys( self, seed, ref_full )
        class(strategy3D_batch), intent(inout) :: self
        integer,                 intent(in)    :: seed
        integer,                 intent(in)    :: ref_full(:)
        if( .not. self%existence )then
            self%msg = 'strategy3D_batch%set_draw_keys: refused: no batch (new)'
            return
        endif
        if( size(ref_full) /= self%nrefs )then
            self%msg = 'strategy3D_batch%set_draw_keys: refused: one full index per reference'
            return
        endif
        call self%pftc%set_draw_keys(seed, ref_full)
        self%msg = self%pftc%message()
        if( len(self%msg) > 0 ) return
        self%rnd_seed = seed
        self%ref_full = ref_full
        self%l_keys   = .true.
    end subroutine set_draw_keys

    ! the batch's particles searched: os holds each one's previous reference in ref (indexed by particle) and gets
    ! the solutions, with the peaks when the reduction asks for them; a refusal (message) leaves os as it was
    subroutine srch_batch( self, os )
        class(strategy3D_batch), intent(inout) :: self
        type(oris),              intent(inout) :: os
        type(strategy3D_greedy), allocatable :: gs(:)
        type(strategy3D_shc),    allocatable :: hs(:)
        type(strategy3D_spec)                :: spec
        real(real32),            allocatable :: probe(:)
        integer                              :: n, i, ithr, nthr, iptcl, np
        self%msg = ''
        if( .not. self%existence )then
            self%msg = 'strategy3D_batch%srch_batch: refused: no batch (new)'
            return
        endif
        if( .not. self%l_keys )then
            self%msg = 'strategy3D_batch%srch_batch: refused: no keys of the visiting order (set_draw_keys)'
            return
        endif
        if( .not. allocated(os%ref) )then
            self%msg = 'strategy3D_batch%srch_batch: refused: os holds no previous references'
            return
        endif
        if( maxval(self%pinds) > size(os%ref) .or. minval(self%pinds) < 1 )then
            self%msg = 'strategy3D_batch%srch_batch: refused: os does not hold every particle of the batch'
            return
        endif
        if( self%reduce == STRATEGY3D_REDUCE%shc )then
            if( any(os%ref(self%pinds) < 1 .or. os%ref(self%pinds) > self%nrefs) )then
                self%msg = 'strategy3D_batch%srch_batch: refused: the hill climb needs every particle''s previous '// &
                    &'reference (os%ref)'
                return
            endif
        endif
        if( self%params%l_mlx )then
            call srch_mlx(self, os)
            return
        endif
        nthr = self%params%nthr
        ! the team's readiness is asked before its region, where a refusal cannot be told
        call self%pftc%check_block_work(nthr)
        self%msg = self%pftc%message()
        if( len(self%msg) > 0 ) return
        ! every particle is asked once, outside the region, where a refused pair would pass silently as invalid
        allocate(probe(2 * self%pftc%get_pftsz()))
        do i = 1, size(self%pinds)
            call self%pftc%gen_objfun_vals(1, self%pinds(i), [0._real32, 0._real32], probe)
            self%msg = self%pftc%message()
            if( len(self%msg) > 0 ) return
        end do
        n  = size(os%ref)
        np = self%params%npeaks
        call alloc_oris(os, n, np, self%reduce == STRATEGY3D_REDUCE%peaks)
        if( self%reduce == STRATEGY3D_REDUCE%shc )then
            allocate(hs(nthr))
            do ithr = 1, nthr
                call hs(ithr)%new(self%params, spec, self%pftc)
                call hs(ithr)%s%set_order_keys(self%rnd_seed, self%ref_full)
            end do
            !$omp parallel do default(shared) private(i, ithr) schedule(dynamic) proc_bind(close) num_threads(nthr)
            do i = 1, size(self%pinds)
                ithr = 1
                !$ ithr = omp_get_thread_num() + 1
                hs(ithr)%spec%iptcl     = self%pinds(i)
                hs(ithr)%spec%iptcl_map = i
                call hs(ithr)%srch(os, ithr)
            end do
            !$omp end parallel do
            do ithr = 1, nthr
                call hs(ithr)%kill
            end do
        else
            allocate(gs(nthr))
            do ithr = 1, nthr
                call gs(ithr)%new(self%params, spec, self%pftc)
                call gs(ithr)%s%set_order_keys(self%rnd_seed, self%ref_full)
            end do
            !$omp parallel do default(shared) private(i, ithr, iptcl) schedule(dynamic) proc_bind(close) &
            !$omp num_threads(nthr)
            do i = 1, size(self%pinds)
                ithr  = 1
                !$ ithr = omp_get_thread_num() + 1
                iptcl = self%pinds(i)
                gs(ithr)%spec%iptcl     = iptcl
                gs(ithr)%spec%iptcl_map = i
                call gs(ithr)%srch(os, ithr)
                if( self%reduce == STRATEGY3D_REDUCE%peaks )then
                    call extract_peak_oris(gs(ithr)%s, np)
                    os%peak_ref(:, iptcl)  = gs(ithr)%s%peak_refs(1:np)
                    os%peak_inpl(:, iptcl) = gs(ithr)%s%peak_inpls(1:np)
                    os%peak_corr(:, iptcl) = gs(ithr)%s%peak_corrs(1:np)
                endif
            end do
            !$omp end parallel do
            do ithr = 1, nthr
                call gs(ithr)%kill
            end do
        endif
    end subroutine srch_batch

    ! the MLX branch: the particles in blocks of at most block_nb of one half, the even half first, each queued with
    ! the reduction (one or two in flight) and its results handed to a strategy object at collection
    subroutine srch_mlx( self, os )
        class(strategy3D_batch), intent(inout) :: self
        type(oris),              intent(inout) :: os
        type(strategy3D_greedy) :: g
        type(strategy3D_shc)    :: h
        type(strategy3D_spec)   :: spec
        type(polar_block_peaks) :: peaks
        integer, allocatable    :: porder(:), blocks(:,:)
        integer                 :: n, np, nblocks, ib
        np = self%params%npeaks
        call self%pftc%set_block_reduction(self%reduce, np)
        self%msg = self%pftc%message()
        if( len(self%msg) > 0 ) return
        call self%pftc%set_block_options(self%l_rows, .false.)
        n = size(os%ref)
        call alloc_oris(os, n, np, self%reduce == STRATEGY3D_REDUCE%peaks)
        if( allocated(self%tab_scores) ) deallocate(self%tab_scores)
        if( allocated(self%tab_irots) ) deallocate(self%tab_irots)
        if( self%l_rows )then
            allocate(self%tab_scores(self%nrefs, n), self%tab_irots(self%nrefs, n))
            self%tab_scores = 0._real32
            self%tab_irots  = 0
        endif
        call g%new(self%params, spec, self%pftc)
        call h%new(self%params, spec, self%pftc)
        call h%s%set_order_keys(self%rnd_seed, self%ref_full)
        call cut_blocks
        do ib = 1, nblocks
            call queue_block(ib)
            if( len(self%msg) > 0 ) exit
            if( self%nslots == 2 .and. ib > 1 ) call finish_block(ib - 1)
            if( self%nslots == 1 ) call finish_block(ib)
            if( len(self%msg) > 0 ) exit
        end do
        if( len(self%msg) == 0 .and. self%nslots == 2 ) call finish_block(nblocks)
        ! the calculator's later blocks are the posterior draw's again; a refusal above is kept
        if( len(self%msg) == 0 )then
            call self%pftc%set_block_reduction(0, 1)
            self%msg = self%pftc%message()
        endif
        call g%kill
        call h%kill

      contains

        ! the batch's particles, the even half first, in blocks of one half
        subroutine cut_blocks
            integer :: i, j, half, j0, nhalf
            allocate(porder(size(self%pinds)), blocks(2, size(self%pinds)))
            j       = 0
            nblocks = 0
            do half = 1, 2
                j0 = j
                do i = 1, size(self%pinds)
                    if( self%pftc%ptcl_iseven(self%pinds(i)) .neqv. (half == 1) ) cycle
                    j         = j + 1
                    porder(j) = self%pinds(i)
                end do
                nhalf = j - j0
                do i = 1, nhalf, self%block_nb
                    nblocks            = nblocks + 1
                    blocks(:, nblocks) = [j0 + i, j0 + min(i + self%block_nb - 1, nhalf)]
                end do
            end do
        end subroutine cut_blocks

        ! the slot of block kb: with two in flight they alternate
        pure integer function slot_of( kb )
            integer, intent(in) :: kb
            slot_of = 1
            if( self%nslots == 2 ) slot_of = mod(kb - 1, 2) + 1
        end function slot_of

        ! block kb queued with its reduction, the hill climb's previous references and ranks with it
        subroutine queue_block( kb )
            integer, intent(in) :: kb
            integer,      allocatable :: iptcls(:), prev(:), ranks(:,:)
            real(real32), allocatable :: temps(:)
            integer                   :: b, j, nb
            iptcls = porder(blocks(1, kb):blocks(2, kb))
            nb     = size(iptcls)
            allocate(temps(nb))
            temps = 0._real32
            if( self%reduce == STRATEGY3D_REDUCE%shc )then
                allocate(prev(nb), ranks(self%nrefs, nb))
                do b = 1, nb
                    h%s%iptcl    = iptcls(b)
                    h%s%prev_ref = os%ref(iptcls(b))
                    call h%s%make_order()
                    do j = 1, self%nrefs
                        ranks(h%s%srch_order(j), b) = j
                    end do
                    prev(b) = os%ref(iptcls(b))
                end do
                call self%pftc%set_prev_refs(prev, ranks)
            endif
            call self%pftc%submit_block(slot_of(kb), nb, iptcls, temps)
            self%msg = self%pftc%message()
        end subroutine queue_block

        ! block kb's reductions collected and assigned to its particles by a strategy object
        subroutine finish_block( kb )
            integer, intent(in) :: kb
            integer :: b, iptcl, j0
            j0 = blocks(1, kb)
            call self%pftc%collect_block_peaks(slot_of(kb), peaks)
            self%msg = self%pftc%message()
            if( len(self%msg) > 0 ) return
            do b = 1, blocks(2, kb) - j0 + 1
                iptcl = porder(j0 + b - 1)
                if( self%reduce == STRATEGY3D_REDUCE%shc )then
                    call h%s%take_solution(peaks%refs(:, b), peaks%inpls(:, b), peaks%corrs(:, b), peaks%nevals(b))
                    call h%oris_assign()
                    call assign_solution(iptcl, h%s%sol_ref, h%s%sol_inpl, h%s%sol_corr, h%s%nrefs_eval)
                else
                    call g%s%take_solution(peaks%refs(:, b), peaks%inpls(:, b), peaks%corrs(:, b), peaks%nevals(b))
                    call g%oris_assign()
                    call assign_solution(iptcl, g%s%sol_ref, g%s%sol_inpl, g%s%sol_corr, g%s%nrefs_eval)
                    if( self%reduce == STRATEGY3D_REDUCE%peaks )then
                        call extract_peak_oris(g%s, np)
                        os%peak_ref(:, iptcl)  = g%s%peak_refs(1:np)
                        os%peak_inpl(:, iptcl) = g%s%peak_inpls(1:np)
                        os%peak_corr(:, iptcl) = g%s%peak_corrs(1:np)
                    endif
                endif
                if( self%l_rows .and. allocated(peaks%table_scores) )then
                    self%tab_scores(:, iptcl) = peaks%table_scores(:, b)
                    self%tab_irots(:, iptcl)  = peaks%table_irots(:, b)
                endif
            end do
        end subroutine finish_block

        ! particle iptcl's orientation: the solution its strategy object assigned
        subroutine assign_solution( iptcl, ref, inpl, corr, nevals )
            integer,      intent(in) :: iptcl, ref, inpl, nevals
            real(real32), intent(in) :: corr
            os%ref(iptcl)    = ref
            os%inpl(iptcl)   = inpl
            os%corr(iptcl)   = corr
            os%nevals(iptcl) = nevals
        end subroutine assign_solution

    end subroutine srch_mlx

    ! the MLX branch's blocks: at most block_nb particles each, nslots (1 or 2) in flight, the tables kept with rows
    subroutine set_fill_options( self, block_nb, nslots, rows )
        class(strategy3D_batch), intent(inout) :: self
        integer,                 intent(in)    :: block_nb, nslots
        logical,                 intent(in)    :: rows
        if( block_nb < 1 .or. nslots < 1 .or. nslots > 2 )then
            self%msg = 'strategy3D_batch%set_fill_options: refused: a block holds a particle at least, and one or '// &
                &'two blocks are in flight'
            return
        endif
        self%msg      = ''
        self%block_nb = block_nb
        self%nslots   = nslots
        self%l_rows   = rows
    end subroutine set_fill_options

    ! the MLX branch's tables of the last search kept under rows (references, particles by index), handed over
    subroutine batch_table( self, scores, irots )
        class(strategy3D_batch),   intent(inout) :: self
        real(real32), allocatable, intent(out)   :: scores(:,:)
        integer,      allocatable, intent(out)   :: irots(:,:)
        if( allocated(self%tab_scores) ) call move_alloc(self%tab_scores, scores)
        if( allocated(self%tab_irots) ) call move_alloc(self%tab_irots, irots)
    end subroutine batch_table

    ! the solution arrays of n particles beside os%ref, the peaks (np, n) when asked for
    subroutine alloc_oris( os, n, np, l_peaks )
        type(oris), intent(inout) :: os
        integer,    intent(in)    :: n, np
        logical,    intent(in)    :: l_peaks
        if( allocated(os%inpl) ) deallocate(os%inpl)
        if( allocated(os%corr) ) deallocate(os%corr)
        if( allocated(os%nevals) ) deallocate(os%nevals)
        if( allocated(os%peak_ref) ) deallocate(os%peak_ref)
        if( allocated(os%peak_inpl) ) deallocate(os%peak_inpl)
        if( allocated(os%peak_corr) ) deallocate(os%peak_corr)
        allocate(os%inpl(n), os%corr(n), os%nevals(n))
        os%inpl   = 0
        os%corr   = 0._real32
        os%nevals = 0
        if( .not. l_peaks ) return
        allocate(os%peak_ref(np, n), os%peak_inpl(np, n), os%peak_corr(np, n))
        os%peak_ref  = 0
        os%peak_inpl = 0
        os%peak_corr = 0._real32
    end subroutine alloc_oris

    ! whether a list of positive indices holds one twice
    pure logical function has_repeat( pinds )
        integer, intent(in) :: pinds(:)
        integer :: i, j
        has_repeat = .false.
        do i = 2, size(pinds)
            do j = 1, i - 1
                if( pinds(i) == pinds(j) ) has_repeat = .true.
            end do
        end do
    end function has_repeat

    pure function message( self ) result(msg)
        class(strategy3D_batch), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

end module mlxf_toy_strategy3D_matcher
