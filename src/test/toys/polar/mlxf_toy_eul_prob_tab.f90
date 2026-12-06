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
                                       POLARFT_MAP_FORMS, POLAR_ROWS_SCREEN_NB, parameters, polar_map_results, &
                                       prob_dense_entry, prob_refined_entry, prob_screen, polar_cell_batch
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
! each column's screen, the searches' scans and seconds, the screens and searches counted; rows_window and
! rows_disk, whether the particles on that grid are screened by the device's rows of shifted particles, a block of
! them a call, on the fill's calculator; cells_window and cells_disk, whether the cells of the particles on that grid
! are refined by the patch of shifted references on the fill's calculator, a block's searches a call, by srch_cells,
! the window's and the disk's search), the fill's seconds, the last refusal. The components are open to the extensions; the fill's callers use the bindings.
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
    logical                 :: rows_window    = .false.
    logical                 :: rows_disk      = .false.
    logical                 :: cells_window   = .false.
    logical                 :: cells_disk     = .false.
    type(pftc_shsrch_grad),   allocatable :: srch_win(:), srch_disk(:), srch_cells(:)
    real(real32)            :: step_map(NSHIFTMAPS) = 0._real32
    real(real32)            :: radius_disk  = 0._real32
    real(real64)            :: path_prior_w = 0._real64
    integer                 :: path_kscreen = 0
    type(prob_screen),        allocatable :: batch_screens(:)
    integer(int64)          :: map_scans(2) = 0_int64
    real(real64)            :: map_secs(3)  = 0._real64
    integer(int64)          :: map_counts(2) = 0_int64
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
    procedure :: set_screen_rows
    procedure :: set_search_rows
    procedure :: get_row
    procedure :: batch_screen
    procedure :: screen_batch
    procedure :: refine_batch
    procedure :: map_path_profile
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
        self%pftc_srch          => null()
        self%pftc_maps          => null()
        self%l_map_deferred     = .false.
        self%rows_window        = .false.
        self%rows_disk          = .false.
        self%cells_window       = .false.
        self%cells_disk         = .false.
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

    ! the screens of the map path's fills from here on (after set_map_path): the particles on the window, and those
    ! on the disk, screened by the rows of shifted particles on the fill's calculator (the MLX backend), a block of
    ! particles a call, each with its pool; the particles of the other grid keep SIMPLE's maps, on the searches' host
    ! calculator. Neither: SIMPLE's maps where set_map_path put them
    subroutine set_screen_rows( self, window, disk )
        class(eul_prob_tab), intent(inout) :: self
        logical,             intent(in)    :: window, disk
        if( .not. self%l_map )then
            self%msg = 'eul_prob_tab%set_screen_rows: refused: no map path (set_map_path)'
            return
        endif
        if( (window .or. disk) .and. .not. self%params%l_mlx )then
            self%msg = 'eul_prob_tab%set_screen_rows: refused: the rows of shifted particles are a form of the MLX '// &
                &'backend''s fill'
            return
        endif
        self%msg         = ''
        self%rows_window = window
        self%rows_disk   = disk
        ! beside the rows, SIMPLE's maps are the host's
        if( window .or. disk ) self%pftc_maps => self%pftc_srch
    end subroutine set_screen_rows

    ! the searches of the map path's fills from here on (after set_map_path): the cells of the particles on the
    ! window, and of those on the disk, refined by the patch of shifted references on the fill's calculator (the MLX
    ! backend with its continuous evaluators), a block's searches a call; the particles of the other grid keep the
    ! host's searches. Neither: the host's searches for all
    subroutine set_search_rows( self, window, disk )
        class(eul_prob_tab), intent(inout) :: self
        logical,             intent(in)    :: window, disk
        if( .not. self%l_map )then
            self%msg = 'eul_prob_tab%set_search_rows: refused: no map path (set_map_path)'
            return
        endif
        if( (window .or. disk) .and. .not. self%params%l_mlx )then
            self%msg = 'eul_prob_tab%set_search_rows: refused: the patch of shifted references is a form of the MLX '// &
                &'backend''s fill'
            return
        endif
        self%msg          = ''
        self%cells_window = window
        self%cells_disk   = disk
    end subroutine set_search_rows

    ! each pair's least distance over the rotations of the last fill's map path on the host backend (references,
    ! particles in the batch's order), copied; empty where the fill kept none (no map path, the device's fill)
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
        if( .not. self%l_map_open )then
            self%msg = 'eul_prob_tab%screen_batch: refused: no deferred map path of a fill (set_map_path, fill_tab_range)'
            return
        endif
        if( .not. allocated(self%batch_dists) )then
            self%msg = 'eul_prob_tab%screen_batch: refused: the fill''s rows were handed over (batch_entries)'
            return
        endif
        self%msg = ''
        call screen_columns(self, 1, size(self%porder))
    end subroutine screen_batch

    ! the refinements of every particle of the last fill, screened by screen_batch, on the host team, a particle a
    ! thread with that thread's searches; the map path is closed (its searches' profile kept)
    subroutine refine_batch( self )
        class(eul_prob_tab), intent(inout) :: self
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
        call refine_columns(self, 1, size(self%porder))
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
        real(real64) :: sigma_px, prior_rows
        real(real32) :: probe(2 * self%pftc_srch%get_pftsz()), lims(2, 2)
        integer      :: nt, ithr, kscreen_rows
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
        ! the same two grids as rows of shifted particles on the fill's calculator, whose form goes back to SIMPLE's
        if( self%rows_window .or. self%rows_disk )then
            call self%pftc%set_shiftmap_form(POLARFT_MAP_FORMS%rows)
            if( len(self%pftc%message()) == 0 ) call self%pftc%setup_shiftmaps(sigma_px, real(self%radius_disk, real64), &
                &real(self%params%trs, real64), prior_rows, kscreen_rows)
            if( len(self%pftc%message()) > 0 .or. kscreen_rows /= self%path_kscreen )then
                self%msg = 'eul_prob_tab%fill_tab_range: refused: no rows of shifted particles: '//self%pftc%message()
                return
            endif
            call self%pftc%set_shiftmap_form(POLARFT_MAP_FORMS%fb)
        endif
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
        ! the cells' searches on the fill's calculator: the window's within trs, the disk's within its radius
        if( self%cells_window .or. self%cells_disk )then
            allocate(self%srch_cells(2))
            lims(:, 1) = -self%params%trs
            lims(:, 2) =  self%params%trs
            call self%srch_cells(1)%new_alternating(self%pftc, lims, maxits=POLAR_CONT_MAXITS)
            lims(:, 1) = -self%radius_disk
            lims(:, 2) =  self%radius_disk
            call self%srch_cells(2)%new_alternating(self%pftc, lims, maxits=POLAR_CONT_MAXITS)
            if( len(self%srch_cells(1)%message()) > 0 .or. len(self%srch_cells(2)%message()) > 0 )then
                self%msg = 'eul_prob_tab%fill_tab_range: refused: the cells'' searches: '//self%srch_cells(1)%message()// &
                    &self%srch_cells(2)%message()
                call map_close(self)
                return
            endif
        endif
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
        if( allocated(self%srch_cells) )then
            call self%srch_cells(1)%kill()
            call self%srch_cells(2)%kill()
            deallocate(self%srch_cells)
        endif
        self%l_map_open = .false.
    end subroutine map_close

    ! SIMPLE's map path on the particles of columns j0..j1: each particle's screen on the maps' calculator, then the
    ! refinements of its best on the host team, a particle a thread with that thread's searches
    subroutine map_columns( self, j0, j1 )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j0, j1
        real(real64) :: t0
        t0 = clock_s()
        call screen_columns(self, j0, j1)
        if( len(self%msg) > 0 ) return
        self%fill_s(4) = self%fill_s(4) + (clock_s() - t0)
        call refine_columns(self, j0, j1)
    end subroutine map_columns

    ! the refinements of the particles of columns j0..j1: those on a grid whose cells the device refines in one batch
    ! a grid, the others on the host team, a particle a thread with that thread's searches
    subroutine refine_columns( self, j0, j1 )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j0, j1
        integer :: j
        if( self%cells_window .or. self%cells_disk )then
            call cells_refine(self, j0, j1, .false.)
            if( len(self%msg) == 0 ) call cells_refine(self, j0, j1, .true.)
            if( len(self%msg) > 0 ) return
        endif
        !$omp parallel do num_threads(self%params%nthr) default(shared) private(j) schedule(dynamic) proc_bind(close)
        do j = j0, j1
            if( .not. merge(self%cells_disk, self%cells_window, self%batch_screens(j)%l_disk) ) call map_refine(self, j)
        end do
        !$omp end parallel do
    end subroutine refine_columns

    ! the refinement of the particles of columns j0..j1 on the disk (l_disk) or on the window, where that grid's cells
    ! are the device's: every screened best of every such particle in one batch of the patch of shifted references
    ! (the origin's best from the block's row where the fill kept it, else made with the batch), then SIMPLE's rule
    ! on each answer as map_refine applies it
    subroutine cells_refine( self, j0, j1, l_disk )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j0, j1
        logical,             intent(in)    :: l_disk
        type(polar_cell_batch) :: cb
        real(real32)           :: dist, temp_phys
        integer                :: i, j, jb, ri, n, e, nref, kind
        if( .not. merge(self%cells_disk, self%cells_window, l_disk) ) return
        kind = merge(2, 1, l_disk)
        n    = 0
        do j = j0, j1
            if( self%batch_screens(j)%l_disk .neqv. l_disk ) cycle
            n = n + count(self%batch_screens(j)%loss(self%batch_screens(j)%best(1:self%batch_screens(j)%nbest)) < &
                &huge(1._real32) / 2._real32)
        end do
        if( n < 1 ) return
        allocate(cb%iptcl(n), cb%iref(n), cb%xy(2, n))
        if( allocated(self%batch_dmin) ) allocate(cb%origin_corr(n))
        e = 0
        do j = j0, j1
            if( self%batch_screens(j)%l_disk .neqv. l_disk ) cycle
            associate( scr => self%batch_screens(j) )
                do jb = 1, scr%nbest
                    ri = scr%best(jb)
                    if( scr%loss(ri) >= huge(1._real32) / 2._real32 ) cycle
                    e           = e + 1
                    cb%iptcl(e) = self%pinds(self%porder(j))
                    cb%iref(e)  = ri
                    cb%xy(:, e) = scr%xy(:, ri)
                    if( allocated(self%batch_dmin) ) cb%origin_corr(e) = exp(-max(0._real32, self%batch_dmin(ri, j)))
                end do
            end associate
        end do
        cb%step = self%step_map(merge(SHIFTMAP_SCREEN, SHIFTMAP_WINDOW, l_disk))
        cb%disk = merge(self%radius_disk, 0._real32, l_disk)
        ! the screen's tiles and the patches' share no shape: neither stage keeps the other's cached buffers
        call self%pftc%drop_device_cache()
        call self%srch_cells(kind)%minimize_in_cell_batch(cb)
        call self%pftc%drop_device_cache()
        if( len(self%srch_cells(kind)%message()) > 0 )then
            self%msg = 'eul_prob_tab%fill_tab_range: refused: the cells'' searches: '//self%srch_cells(kind)%message()
            return
        endif
        e = 0
        do j = j0, j1
            if( self%batch_screens(j)%l_disk .neqv. l_disk ) cycle
            i         = self%porder(j)
            temp_phys = real(real(self%temps(i), real64) / self%params%prob_beta, real32)
            nref      = 0
            associate( scr => self%batch_screens(j) )
                do jb = 1, scr%nbest
                    ri = scr%best(jb)
                    if( scr%loss(ri) >= huge(1._real32) / 2._real32 ) cycle
                    e = e + 1
                    if( cb%irot_out(e) < 1 ) cycle
                    dist = eulprob_dist_switch(cb%cxy(1, e), self%params%cc_objfun)
                    if( .not. cb%refined(e) .and. .not. dist < self%batch_dists(ri, j) ) cycle
                    self%batch_dists(ri, j) = dist
                    self%batch_irots(ri, j) = cb%irot_out(e)
                    nref = nref + 1
                    self%batch_refined(nref, j) = prob_refined_entry(i, ri, cb%cxy(2, e), cb%cxy(3, e), &
                        &insert_pose_loss(dist, real(cb%cxy(2:3, e), real64), self%path_prior_w, temp_phys), scr%sdev(ri))
                end do
                self%batch_nrefined(j) = nref
                self%map_counts(2)     = self%map_counts(2) + int(scr%nbest, int64)
            end associate
        end do
    end subroutine cells_refine

    ! the screens of the particles of columns j0..j1: SIMPLE's maps one particle after another, or, for the particles
    ! on a grid the rows of shifted particles screen, a block of one half and one grid a call
    subroutine screen_columns( self, j0, j1 )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j0, j1
        integer, allocatable :: cols(:)
        integer              :: j, half, kind, n
        logical              :: l_disk, l_prior
        if( .not. (self%rows_window .or. self%rows_disk) )then
            do j = j0, j1
                call map_screen(self, j)
                if( len(self%msg) > 0 ) return
            end do
            return
        endif
        allocate(cols(j1 - j0 + 1))
        ! a call of the maps reads one half, one grid and one prior: the window, the disk under the prior (a particle
        ! not yet centred), the disk without it
        do half = 1, 2
            do kind = 1, 3
                n = 0
                do j = j0, j1
                    if( self%pftc%ptcl_iseven(self%pinds(self%porder(j))) .neqv. (half == 1) ) cycle
                    l_disk  = shift_needs_disk(self%shsig(self%porder(j)), self%params%trs)
                    l_prior = l_disk .and. self%shsig(self%porder(j)) < 0._real32
                    if( merge(merge(2, 3, l_prior), 1, l_disk) /= kind ) cycle
                    if( .not. merge(self%rows_disk, self%rows_window, l_disk) )then
                        ! this grid keeps SIMPLE's maps
                        call map_screen(self, j)
                        if( len(self%msg) > 0 ) return
                        cycle
                    endif
                    n       = n + 1
                    cols(n) = j
                end do
                if( n > 0 ) call rows_screen(self, cols(1:n))
                if( len(self%msg) > 0 ) return
            end do
        end do
    end subroutine screen_columns

    ! SIMPLE's pool of the particle of column j: the disk (under the map's prior at its first centring) or the window;
    ! the references by their distance at the origin (the lower index first among equals), the pool the leading
    ! SCREEN_QUANTILE of the posterior there and twice projs_ns at least; order holds every reference
    subroutine screen_pool( self, j, order, npool )
        class(eul_prob_tab),  intent(inout) :: self
        integer,              intent(in)    :: j
        integer, allocatable, intent(out)   :: order(:)
        integer,              intent(out)   :: npool
        real(real32), allocatable :: pdist(:)
        integer                   :: i
        i = self%porder(j)
        self%batch_screens(j)%l_disk = shift_needs_disk(self%shsig(i), self%params%trs)
        allocate(order(self%nrefs), pdist(self%nrefs))
        order = stable_order(self%batch_dists(:, j))
        pdist = self%batch_dists(order, j)
        npool = min(self%nrefs, max(2 * self%projs_ns_model, screen_pool_size(pdist, self%nrefs, real(self%temps(i), &
            &real64))))
    end subroutine screen_pool

    ! the tempered temperature of particle i's screen over the maps' band on calculator calc: prob_beta times SIMPLE's
    ! posterior temperature of its weighted power there
    function screen_temperature( self, calc, i ) result(temp_s)
        class(eul_prob_tab), intent(in) :: self
        type(polarft_calc),  intent(in) :: calc
        integer,             intent(in) :: i
        real(real64) :: temp_s
        temp_s = self%params%prob_beta * real(posterior_temperature(calc%wsqsum_ptcl_band(self%pinds(i), &
            &self%path_kscreen), calc%get_pftsz()), real64)
    end function screen_temperature

    ! the screen of column j from its pool's modes (md, in the pool's order): the widths kept only where the loss is
    ! at most the worst of the projs_ns best losses so far (SIMPLE's running cutoff, applied in the pool's order after
    ! the pool's modes); the projs_ns best losses refined; the pool's maps counted
    subroutine screen_record( self, j, order, md )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j, order(:)
        type(prob_screen),   intent(in)    :: md
        real(real32), allocatable :: width_best(:)
        integer,      allocatable :: by_loss(:)
        integer                   :: k, ri, npool, nbest
        npool = size(order)
        associate( scr => self%batch_screens(j) )
            scr%npool = npool
            scr%pool  = order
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
                ri            = order(k)
                scr%loss(ri)  = md%loss(k)
                scr%sdev(ri)  = md%sdev(k)
                if( md%loss(k) > maxval(width_best) ) scr%sdev(ri) = -1._real32
                call update_screen_best(md%loss(k), width_best)
                scr%irot(ri)  = md%irot(k)
                scr%xy(:, ri) = md%xy(:, k)
            end do
            nbest     = min(self%projs_ns_model, npool)
            scr%nbest = nbest
            by_loss   = stable_order(scr%loss)
            scr%best  = by_loss(1:nbest)
        end associate
        self%map_counts(1) = self%map_counts(1) + int(npool, int64)
    end subroutine screen_record

    ! SIMPLE's screen of the particle of column j: its pool, every pooled reference's map mode on the maps' calculator
    ! (the disk under the map's prior at its first centring, or the window), the mode's shift its cell's
    subroutine map_screen( self, j )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j
        real(real64), allocatable :: temp(:), temp_phys(:)
        integer,      allocatable :: order(:), irho(:), ialpha(:), iptcl(:)
        type(prob_screen)         :: md
        real(real64)              :: temp_s, prior_w_map
        integer                   :: i, k, npool, im
        i = self%porder(j)
        call screen_pool(self, j, order, npool)
        temp_s      = screen_temperature(self, self%pftc_maps, i)
        im          = SHIFTMAP_WINDOW
        prior_w_map = 0._real64
        if( self%batch_screens(j)%l_disk )then
            im = SHIFTMAP_SCREEN
            if( self%shsig(i) < 0._real32 ) prior_w_map = self%path_prior_w
        endif
        allocate(temp(npool), temp_phys(npool), md%loss(npool), md%sdev(npool), md%irot(npool), md%xy(2, npool), &
            &irho(npool), ialpha(npool), iptcl(npool))
        temp      = temp_s
        temp_phys = temp_s / self%params%prob_beta
        iptcl     = self%pinds(i)
        call self%pftc_maps%gen_shiftmap(im, order(1:npool), iptcl)
        if( len(self%pftc_maps%message()) == 0 ) call self%pftc_maps%shiftmap_mode(im, temp, prior_w_map, md%irot, irho, &
            &ialpha, md%loss, temp_phys=temp_phys, sdev=md%sdev)
        self%msg = self%pftc_maps%message()
        if( len(self%msg) > 0 ) return
        do k = 1, npool
            md%xy(:, k) = real(self%pftc_maps%shiftmap_shift(im, irho(k), ialpha(k)), real32)
        end do
        call screen_record(self, j, order(1:npool), md)
    end subroutine map_screen

    ! the screens of the particles of columns cols (one half, one grid, one prior) by the rows of shifted particles
    ! on the fill's calculator: each particle's pool, the particles taken in the order of their pools' sizes (the
    ! lower column first among equals) and POLAR_ROWS_SCREEN_NB of them a call, so that small pools share a call and
    ! its lists are short; a call's lists are filled to its largest pool with each particle's first candidate; the
    ! modes' shifts are read from the calculator, in the reference's axes
    subroutine rows_screen( self, cols )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: cols(:)
        real(real64), allocatable :: temp(:), temp_phys(:), xy(:,:)
        real(real32), allocatable :: loss(:), sdev(:)
        integer,      allocatable :: order(:), orders(:,:), npool(:), by_pool(:), iref(:), iptcl(:), irot(:), irho(:)
        integer,      allocatable :: ialpha(:)
        type(prob_screen)         :: md
        real(real64)              :: temp_s, prior_w_map
        integer                   :: n, nb, b, i, j, ncand, p0, np, im, c0, q
        n = size(cols)
        allocate(orders(self%nrefs, n), npool(n))
        do b = 1, n
            call screen_pool(self, cols(b), order, npool(b))
            orders(:, b) = order
        end do
        by_pool     = stable_order(real(npool, real32))
        j           = cols(1)
        i           = self%porder(j)
        im          = SHIFTMAP_WINDOW
        prior_w_map = 0._real64
        if( self%batch_screens(j)%l_disk )then
            im = SHIFTMAP_SCREEN
            if( self%shsig(i) < 0._real32 ) prior_w_map = self%path_prior_w
        endif
        do c0 = 1, n, POLAR_ROWS_SCREEN_NB
            nb    = min(n, c0 + POLAR_ROWS_SCREEN_NB - 1) - c0 + 1
            ncand = maxval(npool(by_pool(c0:c0 + nb - 1)))
            np    = ncand * nb
            if( allocated(iref) ) deallocate(iref, iptcl, temp, temp_phys, irot, irho, ialpha, loss, sdev)
            allocate(iref(np), iptcl(np), temp(np), temp_phys(np), irot(np), irho(np), ialpha(np), loss(np), sdev(np))
            do b = 1, nb
                q      = by_pool(c0 + b - 1)
                i      = self%porder(cols(q))
                p0     = (b - 1) * ncand
                temp_s = screen_temperature(self, self%pftc, i)
                iref(p0 + 1:p0 + npool(q))         = orders(1:npool(q), q)
                iref(p0 + npool(q) + 1:p0 + ncand) = orders(1, q)
                iptcl(p0 + 1:p0 + ncand)           = self%pinds(i)
                temp(p0 + 1:p0 + ncand)            = temp_s
                temp_phys(p0 + 1:p0 + ncand)       = temp_s / self%params%prob_beta
            end do
            call self%pftc%gen_shiftmap(im, iref, iptcl)
            if( len(self%pftc%message()) == 0 ) call self%pftc%shiftmap_mode(im, temp, prior_w_map, irot, irho, ialpha, &
                &loss, temp_phys=temp_phys, sdev=sdev)
            if( len(self%pftc%message()) == 0 ) call self%pftc%shiftmap_shifts(xy)
            self%msg = self%pftc%message()
            if( len(self%msg) > 0 ) return
            do b = 1, nb
                q       = by_pool(c0 + b - 1)
                p0      = (b - 1) * ncand
                md%loss = loss(p0 + 1:p0 + npool(q))
                md%sdev = sdev(p0 + 1:p0 + npool(q))
                md%irot = irot(p0 + 1:p0 + npool(q))
                md%xy   = real(xy(:, p0 + 1:p0 + npool(q)), real32)
                call screen_record(self, cols(q), orders(1:npool(q), q), md)
            end do
        end do
    end subroutine rows_screen

    ! SIMPLE's refinement of the particle of column j on the calling thread's searches: each of the screen's best
    ! from its cell (minimize_in_cell, the disk's radius on the disk), its row's entry replaced when the refinement
    ! beat the stored shift or the cell beats the entry, each replacement a refined entry with the pose's loss
    ! for the insertion (the map's prior on the increment, at the physical temperature)
    subroutine map_refine( self, j )
        class(eul_prob_tab), intent(inout) :: self
        integer,             intent(in)    :: j
        real(real32)       :: cxy(3), dist, disk, step, temp_phys, origin_corr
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
                if( allocated(self%batch_dmin) )then
                    ! SIMPLE's form: the origin's best from the block's row (exp(-loss) as the scan gives it, a
                    ! negative loss being rounding) in place of minimize_in_cell's scan
                    origin_corr = exp(-max(0._real32, self%batch_dmin(ri, j)))
                    if( scr%l_disk )then
                        call self%srch_disk(it)%set_indices(ri, self%pinds(i))
                        call self%srch_disk(it)%minimize_in_cell(irot, scr%xy(:, ri), step, cxy, l_refined, &
                            &disk_radius=disk, origin_corr=origin_corr)
                    else
                        call self%srch_win(it)%set_indices(ri, self%pinds(i))
                        call self%srch_win(it)%minimize_in_cell(irot, scr%xy(:, ri), step, cxy, l_refined, &
                            &origin_corr=origin_corr)
                    endif
                else
                    ! the device's fill keeps no minima: minimize_in_cell scans the origin
                    if( scr%l_disk )then
                        call self%srch_disk(it)%set_indices(ri, self%pinds(i))
                        call self%srch_disk(it)%minimize_in_cell(irot, scr%xy(:, ri), step, cxy, l_refined, &
                            &disk_radius=disk)
                    else
                        call self%srch_win(it)%set_indices(ri, self%pinds(i))
                        call self%srch_win(it)%minimize_in_cell(irot, scr%xy(:, ri), step, cxy, l_refined)
                    endif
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
            ! the map path's refinements read each pair's least distance, kept beside its draw by the host's kernel
            if( self%l_map .and. .not. self%params%l_mlx ) allocate(self%batch_dmin(self%nrefs, n))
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
            if( allocated(self%batch_dmin) )then
                call self%pftc%score_block_posterior(nb, iptcls_b(1:nb), self%nrefs, irefs_tab, temps_b(1:nb), &
                    &self%batch_dists(:, j0:j1), self%batch_irots(:, j0:j1), dmins=self%batch_dmin(:, j0:j1))
            else
                call self%pftc%score_block_posterior(nb, iptcls_b(1:nb), self%nrefs, irefs_tab, temps_b(1:nb), &
                    &self%batch_dists(:, j0:j1), self%batch_irots(:, j0:j1))
            endif
            if( self%l_rows ) call self%pftc%copy_block_rows(self%batch_rows(:, :, j0:j1))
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
