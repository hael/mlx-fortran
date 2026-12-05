!@descr: the toy table driver (test only): a miniature of SIMPLE's eul_prob_tab that fills the dense table through the polar calculator, with SIMPLE's map path for one state
! SIMPLE's fill_tab_range: the range cut into blocks of one half, each scored against every reference (on the host
! backend by the team inside a parallel region; on the MLX backend queued by one thread, one or two in flight), then
! a fixture's candidates read on a shift map, or SIMPLE's map path: the screen of each particle's pool on the disk
! or the window, the best refined in their cells on a host calculator's searches, the row and the refined entries
! updated by SIMPLE's rule. It holds no MLX state: every device call goes through the calculator.
module mlxf_toy_eul_prob_tab
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
!$ use omp_lib,                  only: omp_get_thread_num
use mlxf_test_defs,              only: SHIFTMAP_WINDOW, SHIFTMAP_SCREEN, NSHIFTMAPS, PFTC_BLOCK_NB, POLAR_CONT_MAXITS, &
                                       CELL_FORMS, parameters, polar_map_results, prob_dense_entry, prob_refined_entry, &
                                       prob_screen, cell_inputs, cell_outputs
use mlxf_toy_polarft_calc,       only: polarft_calc, keyed_variate
use mlxf_toy_pftc_shsrch_grad,   only: pftc_shsrch_grad
use mlxf_toy_eul_prob_tab_utils, only: screen_pool_size, shift_needs_disk, disk_radius_px, insert_pose_loss, &
                                       update_screen_best, eulprob_dist_switch, posterior_temperature
implicit none

public :: eul_prob_tab
private

! SIMPLE's members under SIMPLE's names, for the members the toy has: the particles (pinds), their inverse
! temperatures (temps), the batch's rows (batch_dists, batch_irots; batch_rows the full rows when kept), the refined
! entries (batch_refined, batch_nrefined), the iteration model (projs_ns_model, sigma2_prior_model, l_model_set).
! The calculator and the parameters stand for SIMPLE's builder and parameters pointers. The rest serves the
! additions: the keys of the draws, the candidates of the maps and their width cutoffs, the fixture's map, the
! fill's options and stages, the order of the batch (porder: the even half's particles, then the odd half's), the
! maps' results, the map path (on or off, each particle's prior width shsig, the host calculator of its searches,
! each column's screen, the searches' scans and seconds, the screens and searches counted), the fill's seconds, the
! last refusal. The components are open to the extensions; the fill's callers use the bindings.
type :: eul_prob_tab
    type(polarft_calc),       pointer :: pftc => null()
    type(parameters)        :: params
    integer,                  allocatable :: pinds(:)
    real(real32),             allocatable :: temps(:)
    integer                 :: nptcls     = 0
    integer                 :: nrefs      = 0
    real(real32),             allocatable :: batch_dists(:,:)
    integer,                  allocatable :: batch_irots(:,:)
    real(real32),             allocatable :: batch_rows(:,:,:)
    integer                 :: rnd_seed   = 0
    integer,                  allocatable :: ref_full(:)
    integer,                  allocatable :: cands(:,:)
    real(real32),             allocatable :: width_cutoff(:,:)
    integer                 :: imap       = 0
    real(real64)            :: prior_w    = 0._real64
    integer                 :: block_nb   = PFTC_BLOCK_NB
    integer                 :: nslots     = 1
    logical                 :: l_rows     = .false.
    logical                 :: l_profile  = .false.
    logical                 :: l_dense    = .true.
    logical                 :: l_maps     = .false.
    logical                 :: l_keys     = .false.
    integer,                  allocatable :: porder(:)
    type(polar_map_results) :: batch_maps
    real(real64)            :: fill_s(4)  = 0._real64
    integer                 :: projs_ns_model     = 0
    real(real32)            :: sigma2_prior_model = 0._real32
    logical                 :: l_model_set        = .false.
    type(prob_refined_entry), allocatable :: batch_refined(:,:)
    integer,                  allocatable :: batch_nrefined(:)
    logical                 :: l_map      = .false.
    real(real32),             allocatable :: shsig(:)
    type(polarft_calc),       pointer :: pftc_srch  => null()
    type(polarft_calc),       pointer :: pftc_maps  => null()
    logical                 :: l_map_deferred = .false.
    logical                 :: l_map_open     = .false.
    type(pftc_shsrch_grad),   allocatable :: srch_win(:), srch_disk(:)
    real(real32)            :: step_map(NSHIFTMAPS) = 0._real32
    real(real32)            :: radius_disk  = 0._real32
    real(real64)            :: path_prior_w = 0._real64
    integer                 :: path_kscreen = 0
    type(prob_screen),        allocatable :: batch_screens(:)
    integer(int64)          :: map_scans(2) = 0_int64
    real(real64)            :: map_secs(3)  = 0._real64
    integer(int64)          :: map_counts(2) = 0_int64
    integer                 :: cell_form     = CELL_FORMS%control
    real(real32),             allocatable :: batch_dmin(:,:)
    character(len=:),         allocatable :: msg
    logical                 :: existence  = .false.
  contains
    procedure :: new_pipeline
    procedure :: fill_tab_range
    procedure :: kill
    procedure :: set_draw_keys
    procedure :: set_temps
    procedure :: set_candidates
    procedure :: set_width_cutoffs
    procedure :: use_shiftmap
    procedure :: set_fill_options
    procedure :: set_fill_stages
    procedure :: set_iteration_model
    procedure :: set_map_path
    procedure :: get_row
    procedure :: batch_screen
    procedure :: screen_batch
    procedure :: refine_batch
    procedure :: map_path_profile
    procedure :: set_cell_form
    procedure :: batch_row_minima
    procedure :: batch_entries
    procedure :: batch_full_rows
    procedure :: batch_map_results
    procedure :: fill_seconds
    procedure :: message
end type eul_prob_tab

contains

    ! the driver of the particles pinds (project indices, all held by the calculator) against every reference of
    ! the calculator, whose reference tiles memoize_refs made under the calculator's tile plan and tail; a refusal
    ! (message) leaves the driver not existing
    subroutine new_pipeline( self, params, pftc, pinds )
        class(eul_prob_tab),        intent(inout) :: self
        type(parameters),           intent(in)    :: params
        type(polarft_calc), target, intent(inout) :: pftc
        integer,                    intent(in)    :: pinds(:)
        integer :: r
        call self%kill
        if( size(pinds) < 1 )then
            self%msg = 'eul_prob_tab%new_pipeline: refused: no particles'
            return
        endif
        if( params%nthr < 1 )then
            self%msg = 'eul_prob_tab%new_pipeline: refused: the team has at least one thread'
            return
        endif
        if( .not. pftc%ref_tiles_current() )then
            self%msg = 'eul_prob_tab%new_pipeline: refused: the calculator''s reference tiles are not those of its '// &
                &'memoized references, tile plan and tail (memoize_refs)'
            return
        endif
        self%pftc      => pftc
        self%params    = params
        self%pinds     = pinds
        self%nptcls    = size(pinds)
        self%nrefs     = pftc%get_nrefs()
        self%ref_full  = [(r, r = 1, self%nrefs)]
        self%existence = .true.
    end subroutine new_pipeline

    ! idempotent: the driver forgets its calculator and releases its arrays
    subroutine kill( self )
        class(eul_prob_tab), intent(inout) :: self
        self%pftc => null()
        if( allocated(self%pinds) ) deallocate(self%pinds)
        if( allocated(self%temps) ) deallocate(self%temps)
        if( allocated(self%batch_dists) ) deallocate(self%batch_dists)
        if( allocated(self%batch_irots) ) deallocate(self%batch_irots)
        if( allocated(self%batch_rows) ) deallocate(self%batch_rows)
        if( allocated(self%ref_full) ) deallocate(self%ref_full)
        if( allocated(self%cands) ) deallocate(self%cands)
        if( allocated(self%width_cutoff) ) deallocate(self%width_cutoff)
        if( allocated(self%porder) ) deallocate(self%porder)
        if( allocated(self%batch_refined) ) deallocate(self%batch_refined)
        if( allocated(self%batch_nrefined) ) deallocate(self%batch_nrefined)
        if( allocated(self%shsig) ) deallocate(self%shsig)
        if( allocated(self%batch_screens) ) deallocate(self%batch_screens)
        if( allocated(self%batch_dmin) ) deallocate(self%batch_dmin)
        if( self%l_map_open ) call map_close(self)
        self%cell_form          = CELL_FORMS%control
        self%pftc_srch          => null()
        self%pftc_maps          => null()
        self%l_map_deferred     = .false.
        self%projs_ns_model     = 0
        self%sigma2_prior_model = 0._real32
        self%l_model_set        = .false.
        self%l_map              = .false.
        self%map_scans          = 0_int64
        self%map_secs           = 0._real64
        self%map_counts         = 0_int64
        call drop_maps(self%batch_maps)
        self%nptcls    = 0
        self%nrefs     = 0
        self%rnd_seed  = 0
        self%imap      = 0
        self%prior_w   = 0._real64
        self%block_nb  = PFTC_BLOCK_NB
        self%nslots    = 1
        self%l_rows    = .false.
        self%l_profile = .false.
        self%l_dense   = .true.
        self%l_maps    = .false.
        self%l_keys    = .false.
        self%fill_s    = 0._real64
        self%msg       = ''
        self%existence = .false.
    end subroutine kill

    subroutine drop_maps( res )
        type(polar_map_results), intent(inout) :: res
        if( allocated(res%loss) ) deallocate(res%loss)
        if( allocated(res%sdev) ) deallocate(res%sdev)
        if( allocated(res%logz) ) deallocate(res%logz)
        if( allocated(res%irot) ) deallocate(res%irot)
        if( allocated(res%irho) ) deallocate(res%irho)
        if( allocated(res%ialpha) ) deallocate(res%ialpha)
        if( allocated(res%shifts) ) deallocate(res%shifts)
        if( allocated(res%maps) ) deallocate(res%maps)
    end subroutine drop_maps

    ! the keys of the draws: a pair's variate is keyed by seed, the particle's project index and the reference's
    ! full index ref_full(iref), never by its place in a block
    subroutine set_draw_keys( self, seed, ref_full )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: seed
        integer,             intent(in)    :: ref_full(:)
        if( .not. self%existence )then
            self%msg = 'eul_prob_tab%set_draw_keys: refused: no driver (new_pipeline)'
            return
        endif
        if( size(ref_full) /= self%nrefs )then
            self%msg = 'eul_prob_tab%set_draw_keys: refused: one full index per reference'
            return
        endif
        self%msg      = ''
        self%rnd_seed = seed
        self%ref_full = ref_full
        self%l_keys   = .true.
        ! the host backend's kernel draws inside the calculator, as SIMPLE's does from its scope
        if( .not. self%params%l_mlx )then
            call self%pftc%set_draw_keys(seed, ref_full)
            self%msg = self%pftc%message()
        endif
    end subroutine set_draw_keys

    ! each particle's inverse temperature of the dense draw, in the order of pinds
    subroutine set_temps( self, temps )
        class(eul_prob_tab), intent(inout) :: self
        real(real32),        intent(in)    :: temps(:)
        if( .not. self%existence .or. size(temps) /= self%nptcls )then
            self%msg = 'eul_prob_tab%set_temps: refused: one temperature per particle of an existing driver'
            return
        endif
        self%msg   = ''
        self%temps = temps
    end subroutine set_temps

    ! each particle's candidate references for the shift maps (candidates, particles in the order of pinds), the
    ! same number for each; the fill reads their maps from then on
    subroutine set_candidates( self, cands )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: cands(:,:)
        if( .not. self%existence )then
            self%msg = 'eul_prob_tab%set_candidates: refused: no driver (new_pipeline)'
            return
        endif
        if( size(cands, 1) < 1 .or. size(cands, 2) /= self%nptcls )then
            self%msg = 'eul_prob_tab%set_candidates: refused: a candidate at least for every particle'
            return
        endif
        self%msg    = ''
        self%cands  = cands
        self%l_maps = .true.
        if( allocated(self%width_cutoff) ) deallocate(self%width_cutoff)
    end subroutine set_candidates

    ! per candidate pair the loss above which its width is skipped (candidates, particles in the order of pinds)
    subroutine set_width_cutoffs( self, width_cutoff )
        class(eul_prob_tab), intent(inout) :: self
        real(real32),        intent(in)    :: width_cutoff(:,:)
        if( .not. allocated(self%cands) )then
            self%msg = 'eul_prob_tab%set_width_cutoffs: refused: no candidates (set_candidates)'
            return
        endif
        if( any(shape(width_cutoff) /= shape(self%cands)) )then
            self%msg = 'eul_prob_tab%set_width_cutoffs: refused: one cutoff per candidate pair'
            return
        endif
        self%msg          = ''
        self%width_cutoff = width_cutoff
    end subroutine set_width_cutoffs

    ! the fill reads every particle's candidates on the calculator's map imap, made beforehand, under a prior of
    ! weight prior_w; imap 0 returns to the two coarse maps the fill sets up itself
    subroutine use_shiftmap( self, imap, prior_w )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: imap
        real(real64),        intent(in)    :: prior_w
        self%msg     = ''
        self%imap    = imap
        self%prior_w = prior_w
    end subroutine use_shiftmap

    ! how the fill runs: the particles of a block (one call of the scorer), one block or two in flight, the
    ! full rows kept, the calculator's stages profiled
    subroutine set_fill_options( self, block_nb, nslots, rows, profile )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: block_nb, nslots
        logical,             intent(in)    :: rows, profile
        if( block_nb < 1 .or. nslots < 1 .or. nslots > 2 )then
            self%msg = 'eul_prob_tab%set_fill_options: refused: a block has a particle at least, and one or two are in flight'
            return
        endif
        self%msg       = ''
        self%block_nb  = block_nb
        self%nslots    = nslots
        self%l_rows    = rows
        self%l_profile = profile
    end subroutine set_fill_options

    ! which stages the fill runs: the dense score of each block, the shift maps of its candidates (which need
    ! set_candidates)
    subroutine set_fill_stages( self, dense, maps )
        class(eul_prob_tab), intent(inout) :: self
        logical,             intent(in)    :: dense, maps
        if( maps .and. .not. allocated(self%cands) )then
            self%msg = 'eul_prob_tab%set_fill_stages: refused: no candidates (set_candidates)'
            return
        endif
        self%msg     = ''
        self%l_dense = dense
        self%l_maps  = maps
    end subroutine set_fill_stages

    ! SIMPLE's iteration model of the fill: the references refined a particle (projs_ns) and the shift prior's
    ! variance of the window search (kept; the map path's searches have no prior)
    subroutine set_iteration_model( self, projs_ns, sigma2_prior )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: projs_ns
        real(real32),        intent(in)    :: sigma2_prior
        if( .not. self%existence .or. projs_ns < 1 )then
            self%msg = 'eul_prob_tab%set_iteration_model: refused: a driver and one reference refined at least'
            return
        endif
        self%msg                = ''
        self%projs_ns_model     = projs_ns
        self%sigma2_prior_model = sigma2_prior
        self%l_model_set        = .true.
    end subroutine set_iteration_model

    ! SIMPLE's map path for the fills from here on: each particle's prior width shsig (pixels, in the order of pinds;
    ! below zero not yet centred), and the host calculator of the same references and particles on which the cells
    ! are refined (pftc_srch, with its continuous evaluators: the toy's all-rotation scans run on the host route
    ! only). The maps are read on the fill's calculator, or on pftc_srch when host_maps (always when the fill is on the
    ! host backend). With deferred the fill scores the rows only, and screen_batch and refine_batch run the rest
    subroutine set_map_path( self, shsig, pftc_srch, host_maps, deferred )
        class(eul_prob_tab),        intent(inout) :: self
        real(real32),               intent(in)    :: shsig(:)
        type(polarft_calc), target, intent(inout) :: pftc_srch
        logical, optional,          intent(in)    :: host_maps, deferred
        if( .not. self%existence .or. size(shsig) /= self%nptcls )then
            self%msg = 'eul_prob_tab%set_map_path: refused: one prior width per particle of an existing driver'
            return
        endif
        if( pftc_srch%uses_device() .or. pftc_srch%get_nrefs() /= self%nrefs )then
            self%msg = 'eul_prob_tab%set_map_path: refused: the searches need a host calculator of the same references'
            return
        endif
        self%msg       =  ''
        self%shsig     =  shsig
        self%pftc_srch => pftc_srch
        self%pftc_maps => self%pftc
        if( .not. self%params%l_mlx ) self%pftc_maps => pftc_srch
        if( present(host_maps) )then
            if( host_maps ) self%pftc_maps => pftc_srch
        endif
        self%l_map_deferred = .false.
        if( present(deferred) ) self%l_map_deferred = deferred
        self%l_map     =  .true.
    end subroutine set_map_path

    ! the form of the map path's cell refinement from the next fill on: the control (SIMPLE's minimize_in_cell), or the
    ! origin's best read from the dense row in place of its scan, on the host backend's fill
    subroutine set_cell_form( self, form )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: form
        if( .not. self%existence .or. form < CELL_FORMS%control .or. form > CELL_FORMS%origin )then
            self%msg = 'eul_prob_tab%set_cell_form: refused: a driver and one of the cell''s forms (CELL_FORMS)'
            return
        endif
        self%msg       = ''
        self%cell_form = form
    end subroutine set_cell_form

    ! each pair's least distance over the rotations of the last fill under the origin's form (references, particles
    ! in the batch's order), copied; empty under the other forms
    subroutine batch_row_minima( self, dmin )
        class(eul_prob_tab),       intent(in)  :: self
        real(real32), allocatable, intent(out) :: dmin(:,:)
        if( allocated(self%batch_dmin) )then
            dmin = self%batch_dmin
        else
            allocate(dmin(0, 0))
        endif
    end subroutine batch_row_minima

    ! the screens of every particle of the last fill whose map path was deferred (set_map_path): SIMPLE's pool and
    ! screen on the maps' calculator, one particle after another (a map batch is the maps' calculator's own work)
    subroutine screen_batch( self )
        class(eul_prob_tab), intent(inout) :: self
        integer :: j
        if( .not. self%l_map_open )then
            self%msg = 'eul_prob_tab%screen_batch: refused: no deferred map path of a fill (set_map_path, fill_tab_range)'
            return
        endif
        if( .not. allocated(self%batch_dists) )then
            self%msg = 'eul_prob_tab%screen_batch: refused: the fill''s rows were handed over (batch_entries)'
            return
        endif
        self%msg = ''
        do j = 1, size(self%porder)
            call map_screen(self, j)
            if( len(self%msg) > 0 ) return
        end do
    end subroutine screen_batch

    ! the refinements of every particle of the last fill, screened by screen_batch, on the host team, a particle a
    ! thread with that thread's searches; the map path is closed (its searches' profile kept)
    subroutine refine_batch( self )
        class(eul_prob_tab), intent(inout) :: self
        integer :: j
        if( .not. self%l_map_open )then
            self%msg = 'eul_prob_tab%refine_batch: refused: no deferred map path of a fill (set_map_path, fill_tab_range)'
            return
        endif
        ! the refinements update the rows, which batch_entries hands over
        if( .not. allocated(self%batch_dists) )then
            self%msg = 'eul_prob_tab%refine_batch: refused: the fill''s rows were handed over (batch_entries)'
            return
        endif
        self%msg = ''
        !$omp parallel do num_threads(self%params%nthr) default(shared) private(j) schedule(dynamic) proc_bind(close)
        do j = 1, size(self%porder)
            call map_refine(self, j)
        end do
        !$omp end parallel do
        call map_close(self)
    end subroutine refine_batch

    ! SIMPLE's get_row: particle i's (the place in pinds) row of the last fill and its refined entries
    subroutine get_row( self, i, row, refined, nrefined )
        class(eul_prob_tab),      intent(in)    :: self
        integer,                  intent(in)    :: i
        type(prob_dense_entry),   intent(inout) :: row(:)
        type(prob_refined_entry), intent(inout) :: refined(:)
        integer,                  intent(out)   :: nrefined
        integer :: j, r
        nrefined = 0
        j        = column_of(self, i)
        if( j < 1 .or. .not. allocated(self%batch_dists) ) return
        do r = 1, self%nrefs
            row(r) = prob_dense_entry(self%batch_dists(r, j), self%batch_irots(r, j))
        end do
        if( .not. allocated(self%batch_nrefined) ) return
        nrefined = self%batch_nrefined(j)
        refined(1:nrefined) = self%batch_refined(1:nrefined, j)
    end subroutine get_row

    ! particle i's (the place in pinds) screen of the last fill's map path
    subroutine batch_screen( self, i, scr )
        class(eul_prob_tab), intent(in)  :: self
        integer,             intent(in)  :: i
        type(prob_screen),   intent(out) :: scr
        integer :: j
        j = column_of(self, i)
        if( j < 1 .or. .not. allocated(self%batch_screens) ) return
        scr = self%batch_screens(j)
    end subroutine batch_screen

    ! the map path's work since the driver was made: the screens (the maps of the pools' pairs) and the searches, the
    ! searches' all-rotation scans (all, the solver's) and seconds (the scans, the solver's, the solver with them)
    subroutine map_path_profile( self, nscreens, nsearches, scans, secs )
        class(eul_prob_tab), intent(in)  :: self
        integer(int64),      intent(out) :: nscreens, nsearches, scans(2)
        real(real64),        intent(out) :: secs(3)
        nscreens  = self%map_counts(1)
        nsearches = self%map_counts(2)
        scans     = self%map_scans
        secs      = self%map_secs
    end subroutine map_path_profile

    ! the column of the last fill holding particle i (its place in pinds), 0 when none does
    pure integer function column_of( self, i ) result(j)
        class(eul_prob_tab), intent(in) :: self
        integer,             intent(in) :: i
        integer :: jj
        j = 0
        if( .not. allocated(self%porder) ) return
        do jj = 1, size(self%porder)
            if( self%porder(jj) == i )then
                j = jj
                return
            endif
        end do
    end function column_of

    ! the places of values in ascending order, the lower place first among equals (a merge sort, bottom up)
    pure function stable_order( v ) result(order)
        real(real32), intent(in) :: v(:)
        integer :: order(size(v)), buf(size(v)), n, w, lo, mid, hi, a, b, k
        n     = size(v)
        order = [(k, k = 1, n)]
        w     = 1
        do while( w < n )
            do lo = 1, n, 2 * w
                mid = min(lo + w - 1, n)
                hi  = min(lo + 2 * w - 1, n)
                a   = lo
                b   = mid + 1
                do k = lo, hi
                    if( a <= mid .and. b <= hi )then
                        if( v(order(b)) < v(order(a)) )then
                            buf(k) = order(b)
                            b      = b + 1
                        else
                            buf(k) = order(a)
                            a      = a + 1
                        endif
                    else if( a <= mid )then
                        buf(k) = order(a)
                        a      = a + 1
                    else
                        buf(k) = order(b)
                        b      = b + 1
                    endif
                end do
            end do
            order = buf
            w     = 2 * w
        end do
    end function stable_order

    ! SIMPLE's set-up of the map path for a fill of n particles: the two coarse maps on the maps' calculator (the
    ! disk under the prior, the window), each map's radial step (the refinement's box about a cell), the searches of
    ! each thread on the host calculator (the window's within trs, the disk's within its radius), the batch's
    ! refined entries and screens; a refusal in msg
    subroutine map_setup( self, n )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: n
        real(real64) :: sigma_px
        real(real32) :: probe(2 * self%pftc_srch%get_pftsz()), lims(2, 2)
        integer      :: nt, ithr
        if( self%l_map_open ) call map_close(self)
        sigma_px         = real(self%params%shift_sigma, real64) / real(self%params%smpd, real64)
        self%radius_disk = disk_radius_px(self%params%shift_sigma, self%params%smpd, self%params%box)
        call self%pftc_maps%setup_shiftmaps(sigma_px, real(self%radius_disk, real64), real(self%params%trs, real64), &
            &self%path_prior_w, self%path_kscreen)
        if( len(self%pftc_maps%message()) > 0 .or. self%path_kscreen == 0 )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: no shift maps: '//self%pftc_maps%message()
            return
        endif
        self%step_map(SHIFTMAP_SCREEN) = real(norm2(self%pftc_maps%shiftmap_shift(SHIFTMAP_SCREEN, 2, 1) - &
            &self%pftc_maps%shiftmap_shift(SHIFTMAP_SCREEN, 1, 1)), real32)
        self%step_map(SHIFTMAP_WINDOW) = real(norm2(self%pftc_maps%shiftmap_shift(SHIFTMAP_WINDOW, 2, 1) - &
            &self%pftc_maps%shiftmap_shift(SHIFTMAP_WINDOW, 1, 1)), real32)
        ! the host calculator scans at a shift with every thread of the team, or the searches would score NaN where
        ! SIMPLE stops: its work sized for the team, its continuous evaluators made
        if( self%pftc_srch%get_nthr() < self%params%nthr )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: the searches'' host calculator is sized for a smaller '// &
                &'team than the fill''s'
            return
        endif
        call self%pftc_srch%gen_objfun_vals(1, self%pinds(self%porder(1)), [1._real32, 0._real32], probe)
        if( len(self%pftc_srch%message()) > 0 )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: the searches'' host calculator: '//self%pftc_srch%message()
            return
        endif
        nt = self%params%nthr
        allocate(self%srch_win(nt), self%srch_disk(nt))
        do ithr = 1, nt
            lims(:, 1) = -self%params%trs
            lims(:, 2) =  self%params%trs
            call self%srch_win(ithr)%new_alternating(self%pftc_srch, lims, maxits=POLAR_CONT_MAXITS)
            lims(:, 1) = -self%radius_disk
            lims(:, 2) =  self%radius_disk
            call self%srch_disk(ithr)%new_alternating(self%pftc_srch, lims, maxits=POLAR_CONT_MAXITS)
            if( len(self%srch_win(ithr)%message()) > 0 .or. len(self%srch_disk(ithr)%message()) > 0 )then
                self%msg = 'eul_prob_tab%fill_tab_range: refused: the searches: '//self%srch_win(ithr)%message()// &
                    &self%srch_disk(ithr)%message()
                ! the searches made so far released, so that the next fill starts clean
                call map_close(self)
                return
            endif
        end do
        allocate(self%batch_refined(self%projs_ns_model, n), self%batch_nrefined(n), self%batch_screens(n))
        self%batch_nrefined = 0
        self%l_map_open     = .true.
    end subroutine map_setup

    ! the searches' scans and seconds added to the driver's, the searches released
    subroutine map_close( self )
        class(eul_prob_tab), intent(inout) :: self
        integer(int64) :: scans(2)
        real(real64)   :: secs(3)
        integer        :: ithr
        if( allocated(self%srch_win) )then
            do ithr = 1, size(self%srch_win)
                call self%srch_win(ithr)%get_scan_profile(scans, secs)
                self%map_scans = self%map_scans + scans
                self%map_secs  = self%map_secs + secs
                call self%srch_disk(ithr)%get_scan_profile(scans, secs)
                self%map_scans = self%map_scans + scans
                self%map_secs  = self%map_secs + secs
                call self%srch_win(ithr)%kill()
                call self%srch_disk(ithr)%kill()
            end do
            deallocate(self%srch_win, self%srch_disk)
        endif
        self%l_map_open = .false.
    end subroutine map_close

    ! SIMPLE's map path on the particles of columns j0..j1: each particle's screen on the maps' calculator, then the
    ! refinements of its best on the host team, a particle a thread with that thread's searches
    subroutine map_columns( self, j0, j1 )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j0, j1
        real(real64) :: t0
        integer      :: j
        t0 = clock_s()
        do j = j0, j1
            call map_screen(self, j)
            if( len(self%msg) > 0 ) return
        end do
        self%fill_s(4) = self%fill_s(4) + (clock_s() - t0)
        !$omp parallel do num_threads(self%params%nthr) default(shared) private(j) schedule(dynamic) proc_bind(close)
        do j = j0, j1
            call map_refine(self, j)
        end do
        !$omp end parallel do
    end subroutine map_columns

    ! SIMPLE's screen of the particle of column j: the disk (under the map's prior at its first centring) or the
    ! window; the references by their distance at the origin (the lower index first among equals), the pool the
    ! leading SCREEN_QUANTILE of the posterior there and twice projs_ns at least; every pooled reference's map
    ! mode; the widths kept only where the loss is at most the worst of the projs_ns best losses so far (SIMPLE's
    ! running cutoff, applied in the pool's order after the pool's modes); the projs_ns best losses refined
    subroutine map_screen( self, j )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j
        real(real64), allocatable :: temp(:), temp_phys(:)
        real(real32), allocatable :: loss(:), sdev(:), pdist(:), width_best(:)
        integer,      allocatable :: order(:), irot(:), irho(:), ialpha(:), iptcl(:)
        real(real64)              :: temp_i, temp_s, prior_w_map
        integer                   :: i, k, ri, npool, nbest, im
        i      = self%porder(j)
        temp_i = real(self%temps(i), real64)
        temp_s = self%params%prob_beta * real(posterior_temperature(self%pftc_maps%wsqsum_ptcl_band(self%pinds(i), &
            &self%path_kscreen), self%pftc_maps%get_pftsz()), real64)
        associate( scr => self%batch_screens(j) )
            scr%l_disk  = shift_needs_disk(self%shsig(i), self%params%trs)
            im          = SHIFTMAP_WINDOW
            prior_w_map = 0._real64
            if( scr%l_disk )then
                im = SHIFTMAP_SCREEN
                if( self%shsig(i) < 0._real32 ) prior_w_map = self%path_prior_w
            endif
            allocate(order(self%nrefs), pdist(self%nrefs))
            order = stable_order(self%batch_dists(:, j))
            pdist = self%batch_dists(order, j)
            npool = min(self%nrefs, max(2 * self%projs_ns_model, screen_pool_size(pdist, self%nrefs, temp_i)))
            allocate(temp(npool), temp_phys(npool), loss(npool), sdev(npool), irot(npool), irho(npool), &
                &ialpha(npool), iptcl(npool))
            temp      = temp_s
            temp_phys = temp_s / self%params%prob_beta
            iptcl     = self%pinds(i)
            call self%pftc_maps%gen_shiftmap(im, order(1:npool), iptcl)
            if( len(self%pftc_maps%message()) == 0 ) call self%pftc_maps%shiftmap_mode(im, temp, prior_w_map, irot, irho, &
                &ialpha, loss, temp_phys=temp_phys, sdev=sdev)
            self%msg = self%pftc_maps%message()
            if( len(self%msg) > 0 ) return
            scr%npool = npool
            scr%pool  = order(1:npool)
            ! a screen made again (screen_batch twice on one fill) replaces the last one
            if( allocated(scr%loss) ) deallocate(scr%loss, scr%sdev, scr%irot, scr%xy)
            allocate(scr%loss(self%nrefs), scr%sdev(self%nrefs), scr%irot(self%nrefs), scr%xy(2, self%nrefs), &
                &width_best(self%projs_ns_model))
            scr%loss   = huge(1._real32)
            scr%sdev   = -1._real32
            scr%irot   = 0
            scr%xy     = 0._real32
            width_best = huge(1._real32)
            do k = 1, npool
                ri = order(k)
                if( loss(k) > maxval(width_best) ) sdev(k) = -1._real32
                call update_screen_best(loss(k), width_best)
                scr%loss(ri)  = loss(k)
                scr%sdev(ri)  = sdev(k)
                scr%irot(ri)  = irot(k)
                scr%xy(:, ri) = real(self%pftc_maps%shiftmap_shift(im, irho(k), ialpha(k)), real32)
            end do
            nbest     = min(self%projs_ns_model, npool)
            scr%nbest = nbest
            order     = stable_order(scr%loss)
            scr%best  = order(1:nbest)
        end associate
        self%map_counts(1) = self%map_counts(1) + int(npool, int64)
    end subroutine map_screen

    ! SIMPLE's refinement of the particle of column j on the calling thread's searches: each of the screen's best
    ! from its cell (minimize_in_cell, the disk's radius on the disk), its row's entry replaced when the refinement
    ! beat the stored shift or the cell beats the entry, each replacement a refined entry with the pose's loss
    ! for the insertion (the map's prior on the increment, at the physical temperature)
    subroutine map_refine( self, j )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j
        type(cell_inputs)  :: ci
        type(cell_outputs) :: co
        real(real32)       :: cxy(3), dist, disk, step, temp_phys
        integer            :: i, jb, ri, irot, it, nref
        logical            :: l_refined
        it = 1
        !$ it = omp_get_thread_num() + 1
        i         = self%porder(j)
        temp_phys = real(real(self%temps(i), real64) / self%params%prob_beta, real32)
        associate( scr => self%batch_screens(j) )
            disk = 0._real32
            step = self%step_map(SHIFTMAP_WINDOW)
            if( scr%l_disk )then
                disk = self%radius_disk
                step = self%step_map(SHIFTMAP_SCREEN)
            endif
            nref = 0
            do jb = 1, scr%nbest
                ri = scr%best(jb)
                if( scr%loss(ri) >= huge(1._real32) / 2._real32 ) cycle
                irot = scr%irot(ri)
                if( self%cell_form == CELL_FORMS%control )then
                    if( scr%l_disk )then
                        call self%srch_disk(it)%set_indices(ri, self%pinds(i))
                        call self%srch_disk(it)%minimize_in_cell(irot, scr%xy(:, ri), step, cxy, l_refined, &
                            &disk_radius=disk)
                    else
                        call self%srch_win(it)%set_indices(ri, self%pinds(i))
                        call self%srch_win(it)%minimize_in_cell(irot, scr%xy(:, ri), step, cxy, l_refined)
                    endif
                else
                    ! the origin's form: the origin's best read from the row
                    ci = cell_inputs(irot=irot, xy_cell=scr%xy(:, ri), step=step, disk=disk, &
                        &origin_best=exp(-max(0._real32, self%batch_dmin(ri, j))))
                    if( scr%l_disk )then
                        call self%srch_disk(it)%set_indices(ri, self%pinds(i))
                        call self%srch_disk(it)%refine_cell(ci, co)
                    else
                        call self%srch_win(it)%set_indices(ri, self%pinds(i))
                        call self%srch_win(it)%refine_cell(ci, co)
                    endif
                    irot      = co%irot
                    cxy       = co%cxy
                    l_refined = co%l_cont_refined
                endif
                dist = eulprob_dist_switch(cxy(1), self%params%cc_objfun)
                if( .not. l_refined .and. .not. dist < self%batch_dists(ri, j) ) cycle
                self%batch_dists(ri, j) = dist
                self%batch_irots(ri, j) = irot
                nref = nref + 1
                self%batch_refined(nref, j) = prob_refined_entry(i, ri, cxy(2), cxy(3), &
                    &insert_pose_loss(dist, real(cxy(2:3), real64), self%path_prior_w, temp_phys), scr%sdev(ri))
            end do
            self%batch_nrefined(j) = nref
            !$omp atomic
            self%map_counts(2) = self%map_counts(2) + int(scr%nbest, int64)
        end associate
    end subroutine map_refine

    ! seconds of a monotonic clock
    real(real64) function clock_s()
        integer(int64) :: count, rate
        call system_clock(count, rate)
        clock_s = real(count, real64) / real(rate, real64)
    end function clock_s

    ! the particles i_first..i_last of pinds: cut into blocks of one half, each block scored against every
    ! reference (its rows kept for the batch), then its particles' candidates read on the shift map, or the map path
    ! run on them. On the host backend the team scores the blocks in a parallel region; on the MLX backend one thread
    ! queues them and, with two blocks in flight, queues a block before the one before it is collected; the map path
    ! screens on the device and refines on the host team. A refusal (message) ends the fill.
    subroutine fill_tab_range( self, i_first, i_last )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: i_first, i_last
        integer, allocatable :: blocks(:,:)
        real(real64)         :: prior_w, prior_map
        integer              :: nblocks, ib, n, ncand, imap, kscreen
        if( .not. self%existence )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: no driver (new_pipeline)'
            return
        endif
        if( i_first < 1 .or. i_last > self%nptcls .or. i_last < i_first )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: the range is not in the driver''s particles'
        else if( self%l_dense .and. .not. allocated(self%temps) )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: no temperatures (set_temps)'
        else if( self%l_dense .and. .not. self%l_keys )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: no keys of the draws (set_draw_keys)'
        else if( .not. (self%l_dense .or. self%l_maps) )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: no stage to run (set_fill_stages)'
        else if( self%l_map .and. (self%l_maps .or. .not. self%l_dense) )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: the map path follows the dense score and replaces the '// &
                &'candidates'' maps'
        else if( self%l_map .and. .not. self%l_model_set )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: no iteration model (set_iteration_model)'
        else if( self%l_map .and. .not. (self%params%shift_sigma > 0._real32 .and. self%params%trs > 0._real32 .and. &
            &self%params%prob_beta > 0._real64) )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: the map path needs a positive shift_sigma, trs and prob_beta'
        else if( self%l_map .and. self%cell_form == CELL_FORMS%origin .and. self%params%l_mlx )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: the origin''s form reads the rows'' minima, which the host '// &
                &'backend''s fill keeps'
        else
            self%msg = ''
        endif
        if( len(self%msg) > 0 ) return
        n = i_last - i_first + 1
        ! the last fill's batch goes first, so that a refusal below leaves none of it to read
        if( allocated(self%porder) ) deallocate(self%porder)
        if( allocated(self%batch_refined) ) deallocate(self%batch_refined)
        if( allocated(self%batch_nrefined) ) deallocate(self%batch_nrefined)
        if( allocated(self%batch_screens) ) deallocate(self%batch_screens)
        if( allocated(self%batch_dists) ) deallocate(self%batch_dists)
        if( allocated(self%batch_irots) ) deallocate(self%batch_irots)
        if( allocated(self%batch_rows) ) deallocate(self%batch_rows)
        if( allocated(self%batch_dmin) ) deallocate(self%batch_dmin)
        call drop_maps(self%batch_maps)
        if( self%l_dense )then
            allocate(self%batch_dists(self%nrefs, n), self%batch_irots(self%nrefs, n))
            ! the origin's form reads each pair's least distance, kept beside its draw
            if( self%l_map .and. self%cell_form == CELL_FORMS%origin ) allocate(self%batch_dmin(self%nrefs, n))
            if( .not. self%params%l_mlx ) call self%pftc%set_block_minima(allocated(self%batch_dmin))
            if( self%l_rows ) allocate(self%batch_rows(2 * self%pftc%get_pftsz(), self%nrefs, n))
            call self%pftc%set_block_options(self%l_rows, self%l_profile)
        endif
        ! the map of the fill: the fixture's, or the window of the two coarse maps set up as SIMPLE sets them up
        imap      = self%imap
        prior_map = self%prior_w
        kscreen   = 0
        if( self%l_maps )then
            if( imap == 0 )then
                call self%pftc%setup_shiftmaps(real(self%params%shift_sigma, real64) / real(self%params%smpd, real64), &
                    &real(min(3. * self%params%shift_sigma / self%params%smpd, 0.5 * real(self%params%box) - 1.), real64), &
                    &real(self%params%trs, real64), prior_w, kscreen)
                imap      = SHIFTMAP_WINDOW
                prior_map = 0._real64
            else
                kscreen = self%pftc%shiftmap_kstop(imap)
            endif
            if( len(self%pftc%message()) > 0 .or. kscreen == 0 )then
                self%msg = 'eul_prob_tab%fill_tab_range: refused: no shift map: '//self%pftc%message()
                return
            endif
            ncand = size(self%cands, 1)
            allocate(self%batch_maps%loss(ncand, n), self%batch_maps%sdev(ncand, n), self%batch_maps%irot(ncand, n), &
                &self%batch_maps%irho(ncand, n), self%batch_maps%ialpha(ncand, n), self%batch_maps%shifts(2, ncand, n))
        endif
        call cut_blocks
        if( self%l_map )then
            call map_setup(self, n)
            if( len(self%msg) > 0 ) return
        endif
        ! the backend is selected once
        if( .not. self%params%l_mlx )then
            call fill_host
            if( len(self%msg) > 0 .or. .not. self%l_map .or. self%l_map_deferred ) return
            call map_columns(self, 1, n)
            if( len(self%msg) == 0 ) call map_close(self)
            return
        endif
        do ib = 1, nblocks
            if( self%l_dense ) call process_block(blocks(1, ib), blocks(2, ib), slot_of(ib))
            if( len(self%msg) > 0 ) return
            if( self%nslots == 2 .and. ib > 1 ) call finish_block(ib - 1)
            if( self%nslots == 1 ) call finish_block(ib)
            if( len(self%msg) > 0 ) return
        end do
        if( self%nslots == 2 ) call finish_block(nblocks)
        if( self%l_map .and. .not. self%l_map_deferred .and. len(self%msg) == 0 ) call map_close(self)

      contains

        ! the range's particles in the batch's order, the even half first, and the blocks of at most block_nb
        ! particles of one half
        subroutine cut_blocks
            integer :: i, j, half, j0, nhalf(2)
            allocate(self%porder(n), blocks(2, n))
            j       = 0
            nblocks = 0
            do half = 1, 2
                j0 = j
                do i = i_first, i_last
                    if( self%pftc%ptcl_iseven(self%pinds(i)) .neqv. (half == 1) ) cycle
                    j              = j + 1
                    self%porder(j) = i
                end do
                nhalf(half) = j - j0
                do i = 1, nhalf(half), self%block_nb
                    nblocks            = nblocks + 1
                    blocks(:, nblocks) = [j0 + i, j0 + min(i + self%block_nb - 1, nhalf(half))]
                end do
            end do
        end subroutine cut_blocks

        ! the host backend's fill, SIMPLE's: every block is scored whole by one thread of the team, with that
        ! thread's work, writing only its particles' columns; every draw is keyed on the particle and the
        ! reference, so the thread and the block a pair meets change nothing
        subroutine fill_host
            integer, allocatable :: irefs_tab(:)
            real(real64)         :: t0
            integer              :: r, kb
            if( .not. self%l_dense ) return
            if( self%block_nb > PFTC_BLOCK_NB )then
                self%msg = 'eul_prob_tab%fill_tab_range: refused: on the host backend a block holds at most '// &
                    &'PFTC_BLOCK_NB particles (set_fill_options)'
                return
            endif
            ! what a block could not say from inside the region is asked before it
            call self%pftc%check_block_work(self%params%nthr)
            self%msg = self%pftc%message()
            if( len(self%msg) > 0 ) return
            irefs_tab = [(r, r = 1, self%nrefs)]
            t0        = clock_s()
            !$omp parallel do num_threads(self%params%nthr) default(shared) private(kb) schedule(dynamic) proc_bind(close)
            do kb = 1, nblocks
                call process_block_host(blocks(1, kb), blocks(2, kb), irefs_tab)
            end do
            !$omp end parallel do
            self%fill_s(2) = self%fill_s(2) + (clock_s() - t0)
        end subroutine fill_host

        ! one block on the calling thread: its particles and temperatures, the kernel, its rows when kept; no
        ! allocation
        subroutine process_block_host( j0, j1, irefs_tab )
            integer, intent(in) :: j0, j1
            integer, intent(in) :: irefs_tab(:)
            real(real32) :: temps_b(PFTC_BLOCK_NB)
            integer      :: iptcls_b(PFTC_BLOCK_NB), nb, b
            nb = j1 - j0 + 1
            do b = 1, nb
                iptcls_b(b) = self%pinds(self%porder(j0 + b - 1))
                temps_b(b)  = self%temps(self%porder(j0 + b - 1))
            end do
            call self%pftc%score_block_posterior(nb, iptcls_b(1:nb), self%nrefs, irefs_tab, temps_b(1:nb), &
                &self%batch_dists(:, j0:j1), self%batch_irots(:, j0:j1))
            if( self%l_rows ) call self%pftc%copy_block_rows(self%batch_rows(:, :, j0:j1))
            if( allocated(self%batch_dmin) ) call self%pftc%copy_block_minima(self%batch_dmin(:, j0:j1))
        end subroutine process_block_host

        ! the slot of block kb: with two in flight they alternate
        pure integer function slot_of( kb )
            integer, intent(in) :: kb
            slot_of = 1
            if( self%nslots == 2 ) slot_of = mod(kb - 1, 2) + 1
        end function slot_of

        ! a block's dense score queued: its particles, their temperatures, and each pair's keyed variate, made
        ! by the host team
        subroutine process_block( j0, j1, slot )
            integer, intent(in) :: j0, j1, slot
            real(real32), allocatable :: u(:,:), temps_b(:)
            integer,      allocatable :: iptcls_b(:)
            real(real64)              :: t0
            integer                   :: b, r, nb
            nb       = j1 - j0 + 1
            iptcls_b = self%pinds(self%porder(j0:j1))
            temps_b  = self%temps(self%porder(j0:j1))
            t0       = clock_s()
            allocate(u(self%nrefs, nb))
            !$omp parallel do num_threads(self%params%nthr) default(shared) private(b, r) schedule(static) proc_bind(close)
            do b = 1, nb
                do r = 1, self%nrefs
                    u(r, b) = real(keyed_variate(self%rnd_seed, iptcls_b(b), self%ref_full(r)), real32)
                end do
            end do
            !$omp end parallel do
            self%fill_s(1) = self%fill_s(1) + (clock_s() - t0)
            t0 = clock_s()
            call self%pftc%set_block_variates(u)
            call self%pftc%submit_block(slot, nb, iptcls_b, temps_b)
            self%fill_s(2) = self%fill_s(2) + (clock_s() - t0)
            self%msg = self%pftc%message()
        end subroutine process_block

        ! block kb finished: its dense entries collected into the batch's rows, then its particles' maps read
        subroutine finish_block( kb )
            integer, intent(in) :: kb
            real(real32), allocatable :: rows(:,:,:)
            real(real64)              :: t0
            integer                   :: j0, j1
            j0 = blocks(1, kb)
            j1 = blocks(2, kb)
            if( self%l_dense )then
                t0 = clock_s()
                call self%pftc%collect_block(slot_of(kb), self%batch_dists(:, j0:j1), self%batch_irots(:, j0:j1))
                self%fill_s(3) = self%fill_s(3) + (clock_s() - t0)
                self%msg = self%pftc%message()
                if( len(self%msg) > 0 ) return
                if( self%l_rows )then
                    call self%pftc%block_rows(rows)
                    if( allocated(rows) ) self%batch_rows(:, :, j0:j1) = rows
                endif
            endif
            if( self%l_maps ) call finish_particle_map(j0, j1)
            if( self%l_map .and. .not. self%l_map_deferred ) call map_columns(self, j0, j1)
        end subroutine finish_block

        ! the shift maps of a block's particles: every particle's candidates in turn, at the tempered temperature
        ! prob_beta times the particle's physical one over the map's band, the widths at the physical one
        subroutine finish_particle_map( j0, j1 )
            integer, intent(in) :: j0, j1
            real(real64), allocatable :: temp(:), temp_phys(:)
            real(real32), allocatable :: loss(:), sdev(:), logz(:), cut(:)
            real(real64), allocatable :: xy(:,:)
            integer,      allocatable :: iref(:), iptcl(:), irot(:), irho(:), ialpha(:)
            real(real64)              :: t0, temp_s
            real(real32)              :: tphys
            integer                   :: nb, np, b, c, p, i
            t0 = clock_s()
            nb = j1 - j0 + 1
            np = nb * ncand
            allocate(iref(np), iptcl(np), temp(np), temp_phys(np), irot(np), irho(np), ialpha(np), loss(np), sdev(np))
            if( allocated(self%width_cutoff) ) allocate(cut(np))
            do b = 1, nb
                i      = self%porder(j0 + b - 1)
                tphys  = real(acos(-1._real64) * self%pftc%wsqsum_ptcl_band(self%pinds(i), kscreen) / &
                    &(2._real64 * real(self%pftc%get_pftsz(), real64)), real32)
                temp_s = self%params%prob_beta * real(tphys, real64)
                do c = 1, ncand
                    p            = (b - 1) * ncand + c
                    iref(p)      = self%cands(c, i)
                    iptcl(p)     = self%pinds(i)
                    temp(p)      = temp_s
                    temp_phys(p) = temp_s / self%params%prob_beta
                    if( allocated(cut) ) cut(p) = self%width_cutoff(c, i)
                end do
            end do
            call self%pftc%gen_shiftmap(imap, iref, iptcl)
            self%msg = self%pftc%message()
            if( len(self%msg) > 0 ) return
            if( allocated(cut) )then
                call self%pftc%shiftmap_mode(imap, temp, prior_map, irot, irho, ialpha, loss, temp_phys=temp_phys, &
                    &sdev=sdev, width_cutoff=cut)
            else
                call self%pftc%shiftmap_mode(imap, temp, prior_map, irot, irho, ialpha, loss, temp_phys=temp_phys, &
                    &sdev=sdev)
            endif
            self%msg = self%pftc%message()
            if( len(self%msg) > 0 ) return
            self%batch_maps%loss(:, j0:j1)   = reshape(loss, [ncand, nb])
            self%batch_maps%sdev(:, j0:j1)   = reshape(sdev, [ncand, nb])
            self%batch_maps%irot(:, j0:j1)   = reshape(irot, [ncand, nb])
            self%batch_maps%irho(:, j0:j1)   = reshape(irho, [ncand, nb])
            self%batch_maps%ialpha(:, j0:j1) = reshape(ialpha, [ncand, nb])
            call self%pftc%shiftmap_shifts(xy)
            if( allocated(xy) ) self%batch_maps%shifts(:, :, j0:j1) = reshape(xy, [2, ncand, nb])
            call self%pftc%shiftmap_evidence(logz)
            if( allocated(logz) )then
                if( .not. allocated(self%batch_maps%logz) ) allocate(self%batch_maps%logz(ncand, n))
                self%batch_maps%logz(:, j0:j1) = reshape(logz, [ncand, nb])
            endif
            self%fill_s(4) = self%fill_s(4) + (clock_s() - t0)
        end subroutine finish_particle_map

    end subroutine fill_tab_range

    ! hands over the last fill's dense entries (references, particles in the batch's order) and that order:
    ! order(j) is the place in pinds of the particle of column j, the even half's particles first; a deferred map
    ! path's screen and refinement are refused from here on
    subroutine batch_entries( self, dists, irots, order )
        class(eul_prob_tab),       intent(inout) :: self
        real(real32), allocatable, intent(out)   :: dists(:,:)
        integer,      allocatable, intent(out)   :: irots(:,:)
        integer,      allocatable, intent(out)   :: order(:)
        self%msg = ''
        if( allocated(self%batch_dists) ) call move_alloc(self%batch_dists, dists)
        if( allocated(self%batch_irots) ) call move_alloc(self%batch_irots, irots)
        if( allocated(self%porder) ) order = self%porder
    end subroutine batch_entries

    ! hands over the last fill's full rows (rotations, references, particles in the batch's order), when kept
    subroutine batch_full_rows( self, rows )
        class(eul_prob_tab),       intent(inout) :: self
        real(real32), allocatable, intent(out)   :: rows(:,:,:)
        self%msg = ''
        if( allocated(self%batch_rows) ) call move_alloc(self%batch_rows, rows)
    end subroutine batch_full_rows

    ! hands over the last fill's map results per (candidate, particle in the batch's order)
    subroutine batch_map_results( self, res )
        class(eul_prob_tab),     intent(inout) :: self
        type(polar_map_results), intent(out)   :: res
        self%msg = ''
        if( allocated(self%batch_maps%loss) ) call move_alloc(self%batch_maps%loss, res%loss)
        if( allocated(self%batch_maps%sdev) ) call move_alloc(self%batch_maps%sdev, res%sdev)
        if( allocated(self%batch_maps%logz) ) call move_alloc(self%batch_maps%logz, res%logz)
        if( allocated(self%batch_maps%irot) ) call move_alloc(self%batch_maps%irot, res%irot)
        if( allocated(self%batch_maps%irho) ) call move_alloc(self%batch_maps%irho, res%irho)
        if( allocated(self%batch_maps%ialpha) ) call move_alloc(self%batch_maps%ialpha, res%ialpha)
        if( allocated(self%batch_maps%shifts) ) call move_alloc(self%batch_maps%shifts, res%shifts)
    end subroutine batch_map_results

    ! the fills' accumulated host seconds: the variates, the submissions, the collections (with their waits),
    ! the maps
    pure function fill_seconds( self ) result(t)
        class(eul_prob_tab), intent(in) :: self
        real(real64) :: t(4)
        t = self%fill_s
    end function fill_seconds

    ! the reason the last call was refused, or an empty string when it was carried out
    pure function message( self ) result(msg)
        class(eul_prob_tab), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

end module mlxf_toy_eul_prob_tab
