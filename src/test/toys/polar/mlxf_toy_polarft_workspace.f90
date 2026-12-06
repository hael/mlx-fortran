!@descr: the polar calculator's GPU workspace (test only): one parity's resident reference tiles, the entries' graph, the shift maps
! Every MLX handle and compiled function of the toy calculator lives here: the references of one parity as
! resident tiles, and the blocks queued against them, each scored into one entry (distance, rotation) per pair
! with the rotation drawn from the pair's posterior on the device. The calculator owns the host memos and hands
! them in; a block that does not match the tiles is refused before anything is queued. A block may name a list
! of the references, gathered from the resident tiles into list tiles of the same plan. Written against mlxf as
! a user writes; lifecycle, scoring, the list tiles, the fused tail and the shift maps are submodules.
module mlxf_toy_polarft_workspace
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use mlxf,                 only: mlx_array, mlx_function, mlx_custom_kernel, mlx_custom_kernel_spec
use mlxf_test_defs,       only: NSHIFTMAPS, POLARFT_TAILS, POLARFT_MAP_FORMS, OBJFUN_EUCLID, polarft_tile_spec, &
                                polarft_block_spec, polarft_map_spec, polarft_map_block, polar_map_results, &
                                polar_block_peaks, polar_cont_resident, polar_cont_round, polar_cell_rows
use mlxf_toy_device_work, only: device_work
implicit none

public :: polarft_workspace, tail_spec, pair_spec, tail_kernel_builds, pair_kernel_builds
private

! the largest index a fused kernel computes in 32-bit unsigned arithmetic: the tail's pair index times nrots, the
! pair-list kernel's offsets into the particles' terms and the resident tiles
integer(int64), parameter :: TAIL_INDEX_MAX = 4294967295_int64

! the slots a caller may have in flight: one scored synchronously, or two overlapped
integer, parameter :: POLARFT_NSLOTS = 2

! a classic block's table of in-plane bests (rpad, bpad): the score (float32, POLAR_SCORE_INVALID for a pair without
! a finite rotation and for padding) and the rotation (int32, 0 there); nrefs and nptcls the block's real ones
type :: classic_table
    integer         :: nrefs  = 0
    integer         :: nptcls = 0
    type(mlx_array) :: scores
    type(mlx_array) :: irots
end type classic_table

! a classic block's reduction (npeaks, bpad): the references picked (int32, 1-based, 0 for none), their rotations
! and scores, and the references evaluated (1, bpad)
type :: classic_peaks
    type(mlx_array) :: refs
    type(mlx_array) :: inpls
    type(mlx_array) :: corrs
    type(mlx_array) :: nevals
end type classic_peaks

! the graph of one submitted block, until it is collected: its entries padded to (rpad, bpad); a classic block
! (reduce /= 0) holds its table and its reduction instead
type :: polarft_workspace_slot
    logical             :: busy   = .false.
    logical             :: l_rows = .false.
    integer             :: nrefs  = 0
    integer             :: nptcls = 0
    integer             :: nrots  = 0
    integer             :: rpad   = 0
    integer             :: bpad   = 0
    integer             :: reduce = 0
    type(mlx_array)     :: dists
    type(mlx_array)     :: irots
    type(mlx_array)     :: rows
    type(classic_table) :: tab
    type(classic_peaks) :: pk
end type polarft_workspace_slot

! one shift map's grid and resident data: the references' full-ring spectra over the band in rfull (nkb, nrots,
! nrefs) and their squared-modulus memos (pftsz+1, nkb, nrefs), the real Bessel weights of every order in wfold
! (nkb, 1, norder+1, nrho, 1, 1), the phase of each order's shift per rotation in ffold (1, norder+1, 1, nrots,
! 1), the band's weights (1, nkb, 1), the cells' shift components and squared radius, the radii and the area of
! one cell per radius, and the compiled selection (mode, loss) and separate reductions (width, evidence) of a
! tile's maps. Under the rows form (form, POLARFT_MAP_FORMS) the map holds instead: the distinct shifts nud (a first
! radius of zero is one shift), the references a band tile rtm and the band tiles ntm of the byte budget, the
! weighted conjugated ring memos of the band as packed tiles ringt (2nkb, 2rtm, pftsz+1, ntm) and the squared
! modulus's alike in powt, the phase of every distinct shift at every ring position and shell (nrots, nkb, nud),
! each cell's row (nalpha nrho), and per row its radius, its direction, and the cells that share it
type :: polarft_workspace_map
    logical                   :: ready  = .false.
    integer                   :: form   = POLARFT_MAP_FORMS%fb
    integer                   :: nud    = 0
    integer                   :: rtm    = 0
    integer                   :: ntm    = 0
    integer(int64)            :: tile_bytes = 0_int64
    integer,      allocatable :: rowrho(:)
    integer,      allocatable :: rowalpha(:)
    integer,      allocatable :: rowmult(:)
    type(mlx_array)           :: ringt
    type(mlx_array)           :: powt
    type(mlx_array)           :: phase
    type(mlx_array)           :: cellrow
    integer                   :: pftsz  = 0
    integer                   :: nrots  = 0
    integer                   :: nrefs  = 0
    integer                   :: nkb    = 0
    integer                   :: nrho   = 0
    integer                   :: nalpha = 0
    integer                   :: norder = 0
    real(real64), allocatable :: rho(:)
    real(real64), allocatable :: area(:)
    integer,      allocatable :: nharm(:)
    type(mlx_array)           :: rfull
    type(mlx_array)           :: ref2b
    type(mlx_array)           :: wfold
    type(mlx_array)           :: ffold
    type(mlx_array)           :: wband
    type(mlx_array)           :: cellx
    type(mlx_array)           :: celly
    type(mlx_array)           :: cellr2
    type(mlx_function)        :: map_select
    type(mlx_function)        :: map_reduce
    type(mlx_function)        :: map_evidence
end type polarft_workspace_map

! the device arrays every tile of a block of maps shares: the particles' full-ring spectra, real parts then
! imaginary parts along the shells (nrots, 2 nkb, nptcls), the band CTF memos (pftsz+1, nkb, nptcls), the
! rotations' cosines and sines (nrots, 1), the particle's ring index shifted by each order, (m' + n) modulo nrots
! (nrots, 1, 1, norder+1), the cells' prior with the log area of one cell per radius (1, 1, nrho, 1); and the
! prior's log normaliser over every cell
type :: map_shared
    type(mlx_array) :: ydev
    type(mlx_array) :: c2dev
    type(mlx_array) :: cosr
    type(mlx_array) :: sinr
    type(mlx_array) :: shiftidx
    type(mlx_array) :: cellprior
    real(real64)    :: lse_prior = 0._real64
end type map_shared

! one tile of particles with every candidate of each: the particles' places in the block and their candidate
! references (ncand, particles), and per pair (candidate fastest) its reference and particle (inputs); the
! tile's maps lp (nalpha, nrots, nrho, pairs) on the device and their parts before rounding, the cross terms gout
! (nalpha, nrots, nrho, pairs), the reference's power rp (1, nrots, 1, pairs) and the particle's pp (1, 1, 1, pairs),
! which the construction makes and the reductions read; the flat mode index, loss, width and log evidence per pair,
! and the maps when asked (outputs)
type :: map_tile
    integer,      allocatable :: ptcls(:)
    integer,      allocatable :: cands(:,:)
    integer,      allocatable :: pref(:)
    integer,      allocatable :: pptcl(:)
    integer,      allocatable :: idx(:)
    real(real32), allocatable :: loss(:)
    real(real32), allocatable :: sdev(:)
    real(real32), allocatable :: logz(:)
    real(real32), allocatable :: maps(:,:,:,:)
    type(mlx_array)           :: lp
    type(mlx_array)           :: gout
    type(mlx_array)           :: rp
    type(mlx_array)           :: pp
end type map_tile

! the inputs of a tile's tail: the inverse transform's rows (nrots, rt, bt), 1/(2 wsq) and inverse
! temperatures (1, 1, bt), variates (rt, bt)
type :: tail_inputs
    type(mlx_array) :: raw
    type(mlx_array) :: iw
    type(mlx_array) :: temps
    type(mlx_array) :: u
end type tail_inputs

! a tile's distances (nrots, rt, bt) and its entries (rt, bt)
type :: tail_outputs
    type(mlx_array) :: rows
    type(mlx_array) :: dists
    type(mlx_array) :: irots
end type tail_outputs

! the continuous evaluations' resident data (set_cont_data, set_cont_cut): the references' rings of both parities
! (pftsz, nk, 2 nrefs), the particles' rings and CTF and its square (pftsz, nk, nptcls), the memos of the CTF and its
! square and the weighted terms (pftsz+1, nk, nptcls), the references' power memos (pftsz+1, nk, 2 nrefs), the argument
! transfer constants (pftsz, nk), the shell weights (nk, 2), the polar sample positions of the section cut (pftsz nk),
! the ring derivative's frequencies (nrots, 1, 1) and the constants of the phase's derivative
type :: polarft_cont_device
    logical                 :: ready = .false.
    logical                 :: l_cut = .false.
    integer                 :: np    = 0
    integer                 :: nk    = 0
    integer                 :: nr    = 0
    integer                 :: nrefs = 0
    real(real32)            :: rx    = 0._real32
    real(real32)            :: ry    = 0._real32
    type(mlx_array)         :: refs
    type(mlx_array)         :: ptcl
    type(mlx_array)         :: ctf
    type(mlx_array)         :: ctf2
    type(mlx_array)         :: pc
    type(mlx_array)         :: c2
    type(mlx_array)         :: pw
    type(mlx_array)         :: rt
    type(mlx_array)         :: ax
    type(mlx_array)         :: ay
    type(mlx_array)         :: wk
    type(mlx_array)         :: qx
    type(mlx_array)         :: qy
    type(mlx_array)         :: freq
end type polarft_cont_device

! the device route of one parity's references: sections the projected banks (pftsz nk, nrefs) until memoize_refs,
! memo_terms their memos (2nk, pftsz+1, nrefs), the host memos' layout, until the tiles are made from them; their
! flags and the sections' shape. The workspace of one parity: refs holds the reference tiles (4nk, 2rt, pftsz+1,
! ntiles) real: a tile G of every bin, the conjugated memos of rt references, packed as [[Re G, Im G], [-Im G,
! Re G]], so that a tile's complex sums of every bin are one real product; tail_form the form of the tail (POLARFT_TAILS): tail the
! compiled distances and draw, or tail_kernel the fused one, tail_kernel_rows its rows variant (built on the
! first block that asks for rows, l_tail_rows) and tail_par the constants they read; stage_s the
! profiled stages' seconds: particle terms, products, inverse transform, distances and draw, concatenation;
! rows_host the full rows of the last block collected with them; list_tiles the tiles (4nk, 2rt, pftsz+1, list
! tiles) of the reference list list_refs, gathered from refs and kept while blocks name the same list; pair_kernel
! and pair_tail the pair-list kernel and the fused tail of pair_cap pairs (the kernels are made again when a pair
! list outgrows the capacity, counted in pair_grown); maps the shift maps, and mstage_s their
! profiled seconds: construction, mode, width, copy-out, and rstage_s the two parts of the rows form's construction,
! the particles' copies and the rows; l_prep_prof and prep_s the profile of the references'
! preparation (set_prep_profile). It extends device_work, the opaque type a calculator holds
! it as. Under the correlation (objfun) the tiles are two of (2nk, 2rt, pftsz+1, ntiles) in place of refs: refs_pow
! packs the memos' rows 1..nk (the squared modulus) and refs_cross their rows nk+1..2nk (the ring), conjugated
! and packed alike; pair_fn is the compiled pair stage of the classic blocks (scores and in-plane bests), made at
! the first classic block (l_pair), so that a workspace without one holds what it held before; refuse_kernels
! builds its kernels from specs without a source, which MLX refuses (the fallback's test)
type, extends(device_work) :: polarft_workspace
    private
    logical                      :: prepared   = .false.
    integer                      :: pftsz      = 0
    integer                      :: nk         = 0
    integer                      :: nrots      = 0
    integer                      :: rt         = 0
    integer                      :: bt         = 0
    integer                      :: nrefs      = 0
    integer                      :: ntiles     = 0
    integer                      :: tail_form  = POLARFT_TAILS%graph
    integer                      :: objfun     = OBJFUN_EUCLID
    logical                      :: l_tail_rows = .false.
    logical                      :: refuse_kernels = .false.
    real(real64)                 :: stage_s(5) = 0._real64
    real(real64)                 :: mstage_s(4) = 0._real64
    real(real64)                 :: rstage_s(2) = 0._real64
    logical                      :: l_prep_prof = .false.
    real(real64)                 :: prep_s(6)   = 0._real64
    type(polarft_workspace_map)  :: maps(NSHIFTMAPS)
    real(real32), allocatable    :: rows_host(:,:,:)
    type(mlx_array)              :: refs
    type(mlx_array)              :: refs_pow
    type(mlx_array)              :: refs_cross
    type(mlx_function)           :: pair_fn
    logical                      :: l_pair     = .false.
    integer,      allocatable    :: list_refs(:)
    type(mlx_array)              :: list_tiles
    integer                      :: pair_cap   = 0
    integer                      :: pair_grown = 0
    type(mlx_custom_kernel)      :: pair_kernel
    type(mlx_custom_kernel)      :: pair_tail
    type(mlx_function)           :: tail
    type(mlx_custom_kernel)      :: tail_kernel
    type(mlx_custom_kernel)      :: tail_kernel_rows
    type(mlx_array)              :: tail_par
    type(polarft_workspace_slot) :: slots(POLARFT_NSLOTS)
    logical                      :: l_sections = .false.
    logical                      :: l_memos    = .false.
    integer                      :: sec_npts   = 0
    integer                      :: sec_nrefs  = 0
    type(mlx_array)              :: sections
    type(mlx_array)              :: memo_terms
    type(polarft_cont_device)    :: cont
    ! the fused shift evaluation's kernels (without and with curvature), the shape each was built for, whether they
    ! are built from a source MLX refuses (the fallback's test) and whether each failed to run
    type(mlx_custom_kernel), allocatable :: shift_kern(:)
    integer :: shift_conf(3, 2) = 0
    logical :: shift_refuse = .false.
    logical :: shift_failed(2) = .false.
    character(len=:),        allocatable :: msg
  contains
    procedure :: new           => polarft_workspace_new
    procedure :: set_sections
    procedure :: memoize_sections
    procedure :: new_from_memos
    procedure :: get_section
    procedure :: has_sections
    procedure :: has_memos
    procedure :: kill          => polarft_workspace_kill
    procedure :: submit        => polarft_workspace_submit
    procedure :: collect       => polarft_workspace_collect
    procedure :: take_rows
    procedure :: collect_peaks => polarft_workspace_collect_peaks
    procedure :: reduce_table  => polarft_workspace_reduce_table
    procedure :: message
    procedure :: stage_seconds
    procedure :: set_prep_profile
    procedure :: prep_seconds
    procedure :: prepare_maps  => polarft_workspace_prepare_maps
    procedure :: score_maps    => polarft_workspace_score_maps
    procedure :: kill_map      => polarft_workspace_drop_map
    procedure :: kill_maps
    procedure :: map_order
    procedure :: map_term_counts
    procedure :: map_seconds
    procedure :: map_rows_seconds
    procedure :: set_cont_data
    procedure :: set_cont_cut
    procedure :: cont_locations
    procedure :: eval_shift
    procedure :: eval_joint
    procedure :: eval_view
    procedure :: eval_view_sd
    procedure :: cont_cut_inputs
    procedure :: eval_shift_fused
    procedure :: cell_rows
    final     :: polarft_workspace_final
end type polarft_workspace

interface
    ! the resident tiles of one parity's reference memos (2nk, pftsz+1, references) under the tile plan of spec
    ! (validated first; a failure leaves the workspace unprepared): one upload, packed on the device
    module subroutine polarft_workspace_new( self, spec, ft_ref_terms, status, refuse )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_tile_spec),  intent(in)    :: spec
        complex(real32),          intent(in)    :: ft_ref_terms(:,:,:)
        integer,                  intent(out)   :: status
        logical,        optional, intent(in)    :: refuse
    end subroutine polarft_workspace_new

    ! the device route: the bank of projected sections (pftsz nk, nspace) of the references iref_from .. of a parity
    ! of nrefs references, kept on the device until memoize_sections; earlier memos are dropped
    module subroutine set_sections( self, bank, iref_from, nrefs, status )
        class(polarft_workspace), intent(inout) :: self
        type(mlx_array),          intent(in)    :: bank
        integer,                  intent(in)    :: iref_from, nrefs
        integer,                  intent(out)   :: status
    end subroutine set_sections

    ! the device route's memos of the sections, as memoize_refs makes them on the host: per shell the first
    ! pftsz+1 bins of the transform of the squared modulus, then of the full ring [z; conj z]; evaluated, and the
    ! sections released
    module subroutine memoize_sections( self, pftsz, nk, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: pftsz, nk
        integer,                  intent(out)   :: status
    end subroutine memoize_sections

    ! the resident tiles of the device memos under the tile plan of spec, made on the device as new makes them on
    ! the host, with the tail of spec's form; the memos are released
    module subroutine new_from_memos( self, spec, status, refuse )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_tile_spec),  intent(in)    :: spec
        integer,                  intent(out)   :: status
        logical,        optional, intent(in)    :: refuse
    end subroutine new_from_memos

    ! the device route: the projected section of reference iref, copied to the host (pftsz, nk)
    module subroutine get_section( self, iref, pft, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: iref
        complex(real32),          intent(out)   :: pft(:,:)
        integer,                  intent(out)   :: status
    end subroutine get_section

    pure module logical function has_sections( self )
        class(polarft_workspace), intent(in) :: self
    end function has_sections

    pure module logical function has_memos( self )
        class(polarft_workspace), intent(in) :: self
    end function has_memos

    ! idempotent teardown: tiles, pending slots and the record of the preparation
    module subroutine polarft_workspace_kill( self )
        class(polarft_workspace), intent(inout) :: self
    end subroutine polarft_workspace_kill

    module subroutine polarft_workspace_final( self )
        type(polarft_workspace), intent(inout) :: self
    end subroutine polarft_workspace_final

    ! the reason of the last refusal or failure
    pure module function message( self ) result(msg)
        class(polarft_workspace), intent(in) :: self
        character(len=:), allocatable :: msg
    end function message

    ! the compiled tail's callback: (raw rows, 1/(2 wsq), inverse temperatures, variates) to (rows, distances,
    ! rotations); a separate module procedure, since the preparation compiles what the scoring defines
    module subroutine polar_tail_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
    end subroutine polar_tail_callback

    ! the fused tail's kernel of a tile (nrots, rt, bt) of the tile plan spec_t: one thread per pair, grid
    ! [rt bt, 1, 1]; with rows the third output holds every distance as (nrots, rt bt)
    module function tail_spec( spec_t, rows ) result(spec)
        type(polarft_tile_spec), intent(in) :: spec_t
        logical,                 intent(in) :: rows
        type(mlx_custom_kernel_spec) :: spec
    end function tail_spec

    ! whether the fused tail's kernel is built on this MLX (it has the source of MLX's backend)
    module logical function tail_kernel_builds()
    end function tail_kernel_builds

    ! the fused tail of the tile plan spec: its constants and its kernel, on the GPU only (a refusal sets msg);
    ! the form becomes metal, or stays graph when MLX refuses the kernel (the compiled tail then runs)
    module subroutine polarft_workspace_new_tail( self, spec, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_tile_spec),  intent(in)    :: spec
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_new_tail

    ! a tile's tail through the fused kernel; with rows through its rows variant, which also returns every distance
    module subroutine polarft_workspace_metal_tail( self, tin, rows, tout, status )
        class(polarft_workspace), intent(inout) :: self
        type(tail_inputs),        intent(in)    :: tin
        logical,                  intent(in)    :: rows
        type(tail_outputs),       intent(out)   :: tout
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_metal_tail

    ! the compiled pair stage's callback: under the correlation (reference power rows, cross rows (nrots, rt, bt),
    ! twice the particles' powers (1, 1, bt), the references' mask (1, rt, 1)), or the Euclidean objective (raw
    ! rows, 1/(2 wsq) (1, 1, bt), the mask), to the tile's in-plane best scores and rotations (rt, bt)
    module subroutine polar_pair_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
    end subroutine polar_pair_callback

    ! a classic block (blk%reduce /= 0) queued in its slot: the pair stage of its objective on every tile, the
    ! block's table, and its reduction; terms are the particles' terms of the objective (2nk, pftsz+1, batch)
    module subroutine polarft_workspace_submit_classic( self, blk, terms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_block_spec), intent(in)    :: blk
        complex(real32),          intent(in)    :: terms(:,:,:)
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_submit_classic

    ! the graph of a classic block's reduction from its table: the best pair, the best npeaks or the hill climb
    ! (blk%reduce, blk%npeaks, blk%ranks, blk%prev_refs), padded to the table's columns
    module subroutine reduce_graph( blk, tab, pk, status )
        type(polarft_block_spec), intent(in)  :: blk
        type(classic_table),      intent(in)  :: tab
        type(classic_peaks),      intent(out) :: pk
        integer,                  intent(out) :: status
    end subroutine reduce_graph

    ! the reason blk's reduction cannot run on a table of nr references and nb particles, or an empty string
    pure module function classic_refusal( blk, nr, nb ) result(msg)
        type(polarft_block_spec), intent(in) :: blk
        integer,                  intent(in) :: nr, nb
        character(len=:), allocatable :: msg
    end function classic_refusal

    ! the rows of a classic block's reduction: npeaks for the best k, one for the best pair and the hill climb
    pure module integer function classic_rows( blk )
        type(polarft_block_spec), intent(in) :: blk
    end function classic_rows

    ! waits for slot's classic block and copies its reduction (and its table with rows) into peaks; the slot is
    ! free afterwards
    module subroutine polarft_workspace_collect_peaks( self, slot, peaks, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: slot
        type(polar_block_peaks),  intent(inout) :: peaks
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_collect_peaks

    ! the reduction of blk's kind applied on the device to a host table (references, particles: scores, rotations
    ! with 0 for an invalid pair), as a classic block's table is reduced; for the tests' handmade tables
    module subroutine polarft_workspace_reduce_table( self, blk, scores, irots, peaks )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_block_spec), intent(in)    :: blk
        real(real32),             intent(in)    :: scores(:,:)
        integer,                  intent(in)    :: irots(:,:)
        type(polar_block_peaks),  intent(inout) :: peaks
    end subroutine polarft_workspace_reduce_table

    ! the profiled stages' accumulated seconds (see stage_s)
    pure module function stage_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(5)
    end function stage_seconds

    ! the profile of the references' preparation on (its seconds zeroed) or off, and its parts' seconds: the
    ! sections' wait (evaluated apart under the profile only), the ring transforms' graph and wait, the tiles'
    ! graph, the tail's construction and the tiles' wait
    module subroutine set_prep_profile( self, l_on )
        class(polarft_workspace), intent(inout) :: self
        logical,                  intent(in)    :: l_on
    end subroutine set_prep_profile

    pure module function prep_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(6)
    end function prep_seconds

    ! validates a block against the tiles and queues its graph in the block's slot (1 or 2); the particles'
    ! terms (2nk, pftsz+1, particles of the batch) are read at the block's batch slots; nothing is queued on a
    ! refusal (status /= 0)
    module subroutine polarft_workspace_submit( self, blk, ft_ptcl_wterms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_block_spec), intent(in)    :: blk
        complex(real32),          intent(in)    :: ft_ptcl_wterms(:,:,:)
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_submit

    ! the list tiles of the references irefs (of 1..nrefs, checked by the caller): every reference's packed
    ! columns gathered from the resident tiles in place, the last tile padded with the list's first reference;
    ! kept, and not gathered again, while the list is the same
    module subroutine polarft_workspace_list_tiles( self, irefs, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: irefs(:)
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_list_tiles

    ! a block of pair_ptr's pair list (blk%irefs the references of particle b at pair_ptr(b)..pair_ptr(b+1)-1)
    ! queued in its slot, GPU only: the pair-list kernel's packed sums of every listed pair and bin from the resident
    ! tiles and the block's particle terms, the inverse transform and the tail on the listed rows only; the entries
    ! and variates are (1, pairs); nothing is queued on a refusal (status /= 0)
    module subroutine polarft_workspace_submit_pairs( self, blk, ft_ptcl_wterms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_block_spec), intent(in)    :: blk
        complex(real32),          intent(in)    :: ft_ptcl_wterms(:,:,:)
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_submit_pairs

    ! the list tiles and their list released, and the pair-list kernels
    module subroutine polarft_workspace_drop_list( self )
        class(polarft_workspace), intent(inout) :: self
    end subroutine polarft_workspace_drop_list

    ! the pair-list kernel of cap pairs of a plan of pftsz: a SIMD group per (pair, bin), the output (2, pftsz+1, cap)
    ! zero past the pairs it is given
    module function pair_spec( pftsz, cap ) result(spec)
        integer, intent(in) :: pftsz, cap
        type(mlx_custom_kernel_spec) :: spec
    end function pair_spec

    ! whether the pair-list kernel is built on this MLX (it has the source of MLX's backend); with refuse its spec
    ! holds no source, as the workspaces of a calculator that refuses its kernels build it
    module logical function pair_kernel_builds( refuse )
        logical, optional, intent(in) :: refuse
    end function pair_kernel_builds

    ! waits for slot's block and copies its entries into dists and irots (references, particles of the block),
    ! which a refusal leaves as they are; the slot is free afterwards
    module subroutine polarft_workspace_collect( self, slot, dists, irots, status )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: slot
        real(real32),             intent(inout) :: dists(:,:)
        integer,                  intent(inout) :: irots(:,:)
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_collect

    ! hands over the full rows (rotations, references, particles) of the last block collected with rows; rows is
    ! left unallocated when there are none
    module subroutine take_rows( self, rows )
        class(polarft_workspace),  intent(inout) :: self
        real(real32), allocatable, intent(out)   :: rows(:,:,:)
    end subroutine take_rows

    ! map spec%imap's grid and resident data from one parity's reference memos (2nk, pftsz+1, references); the
    ! map's earlier state is dropped first, so a refusal or failure leaves no such map, the others and the scoring
    ! intact
    module subroutine polarft_workspace_prepare_maps( self, spec, ft_ref_terms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_spec),   intent(in)    :: spec
        complex(real32),          intent(in)    :: ft_ref_terms(:,:,:)
        integer,                  intent(out)   :: status
    end subroutine polarft_workspace_prepare_maps

    ! drops one map's resident data and grid; the preparation, a failed one and the teardown call it
    module subroutine polarft_workspace_drop_map( self, imap )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: imap
    end subroutine polarft_workspace_drop_map

    ! drops every map
    module subroutine kill_maps( self )
        class(polarft_workspace), intent(inout) :: self
    end subroutine kill_maps

    ! the shift maps of a block's candidate pairs, reduced on the device to their modes, widths and optional
    ! evidence; the particles' memos are read at the block's batch slots; a refusal or failure leaves its
    ! reason in message(), which is empty otherwise
    module subroutine polarft_workspace_score_maps( self, mblk, ft_ctf2, ft_ptcl_ctf, res )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        complex(real32),          intent(in)    :: ft_ctf2(:,:,:), ft_ptcl_ctf(:,:,:)
        type(polar_map_results),  intent(out)   :: res
    end subroutine polarft_workspace_score_maps

    ! the Bessel orders 0..map_order(imap) the map keeps
    pure module integer function map_order( self, imap )
        class(polarft_workspace), intent(in) :: self
        integer,                  intent(in) :: imap
    end function map_order

    ! the radius-order terms of a map's contraction: those the truncation keeps, and those executed (every
    ! radius padded to the largest order)
    pure module function map_term_counts( self, imap ) result(counts)
        class(polarft_workspace), intent(in) :: self
        integer,                  intent(in) :: imap
        integer(int64) :: counts(2)
    end function map_term_counts

    ! the profiled map stages' accumulated seconds (see mstage_s)
    pure module function map_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(4)
    end function map_seconds

    ! the rows form's two parts of the profiled construction, accumulated: the particles' copies, and the rows (the
    ! products and the inverse transforms)
    pure module function map_rows_seconds( self ) result(t)
        class(polarft_workspace), intent(in) :: self
        real(real64) :: t(2)
    end function map_rows_seconds

    ! the rows form's resident data of map spec%imap, whose grid prepare_maps has set: the band tiles of the
    ! references under the byte budget, the shifts' phases and the cells' rows; status /= 0 on a refusal (message)
    module subroutine prepare_rows( self, spec, ft_ref_terms, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_spec),   intent(in)    :: spec
        complex(real32),          intent(in)    :: ft_ref_terms(:,:,:)
        integer,                  intent(out)   :: status
    end subroutine prepare_rows

    ! the rows form's resident data of map imap released
    module subroutine drop_rows( self, imap )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: imap
    end subroutine drop_rows

    ! a checked block's maps under the rows form: every particle's copies at the distinct shifts against every
    ! resident reference, a row over the rotations each, reduced on the device to each pair's mode and width; the
    ! block's candidates are read from the reductions; a refusal or failure leaves its reason in message()
    module subroutine score_rows( self, mblk, ft_ctf2, ft_ptcl_ctf, res )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        complex(real32),          intent(in)    :: ft_ctf2(:,:,:), ft_ptcl_ctf(:,:,:)
        type(polar_map_results),  intent(out)   :: res
    end subroutine score_rows

    ! the band tiles of listed references, a list a particle: map imap's two band tiles gathered at irefs (references
    ! of a list, particles), each (2 nkb, 2 references of a list, pftsz+1, particles) in the packed layout
    module subroutine band_list_tiles( self, imap, irefs, g )
        class(polarft_workspace), intent(in)  :: self
        integer,                  intent(in)  :: imap, irefs(:,:)
        type(mlx_array),          intent(out) :: g(2)
    end subroutine band_list_tiles

    ! a tile's reductions of its maps tl%lp: the mode and its loss, the widths of the pairs under their cutoffs,
    ! the evidence when asked, copied into tl; status /= 0 on a failure (message)
    module subroutine reduce_map_tile( self, mblk, sh, tl, status )
        class(polarft_workspace), intent(inout) :: self
        type(polarft_map_block),  intent(in)    :: mblk
        type(map_shared),         intent(in)    :: sh
        type(map_tile),           intent(inout) :: tl
        integer,                  intent(out)   :: status
    end subroutine reduce_map_tile

    ! the compiled reductions' callbacks: the selection (maps, tempered inverse temperatures, prior to the mode's
    ! flat index and loss), the width and the evidence; separate module procedures, since the preparation compiles
    ! what the reduction defines
    module subroutine map_select_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
    end subroutine map_select_callback

    module subroutine map_reduce_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
    end subroutine map_reduce_callback

    module subroutine map_evidence_callback( inputs, outputs, status )
        type(mlx_array),              intent(in)  :: inputs(:)
        type(mlx_array), allocatable, intent(out) :: outputs(:)
        integer,                      intent(out) :: status
    end subroutine map_evidence_callback

    ! the continuous evaluations' resident data from the host calculator's arrays, evaluated
    module subroutine set_cont_data( self, res, status )
        class(polarft_workspace),  intent(inout) :: self
        type(polar_cont_resident), intent(in)    :: res
        integer,                   intent(out)   :: status
    end subroutine set_cont_data

    ! the polar sample positions (2, pftsz, nk) in the section frame, kept for the cut
    module subroutine set_cont_cut( self, q, status )
        class(polarft_workspace), intent(inout) :: self
        real(real32),             intent(in)    :: q(:,:,:)
        integer,                  intent(out)   :: status
    end subroutine set_cont_cut

    ! the positions (3, pftsz nk, tile) of the samples of the tile of entries from t0 (padded to the tile's size): q1
    ! F(1, :) + q2 F(2, :) of each frame
    module subroutine cont_locations( self, rnd, t0, loc )
        class(polarft_workspace), intent(in)  :: self
        type(polar_cont_round),   intent(in)  :: rnd
        integer,                  intent(in)  :: t0
        type(mlx_array),          intent(out) :: loc
    end subroutine cont_locations

    ! the series' coefficients and sums of the shift solve's tile of entries from t0 into rnd, evaluated
    module subroutine eval_shift( self, rnd, t0, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        integer,                  intent(out)   :: status
    end subroutine eval_shift

    ! the same for the joint solve's entries
    module subroutine eval_joint( self, rnd, t0, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        integer,                  intent(out)   :: status
    end subroutine eval_joint

    ! the same for the view solve's entries, from the gathered sections gv (the values then the three derivatives
    ! of the Cartesian reference at the entries' positions, (pftsz nk, tn))
    module subroutine eval_view( self, rnd, t0, gv, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        type(mlx_array),          intent(in)    :: gv(4)
        integer,                  intent(out)   :: status
    end subroutine eval_view

    ! the entries of the tile that starts at t0, padded to the tile's size with the last entry
    module function tile_index( rnd, t0, tn ) result(idx)
        type(polar_cont_round), intent(in) :: rnd
        integer,                intent(in) :: t0, tn
        integer :: idx(tn)
    end function tile_index

    ! the view solve's entries from their sections and tilt derivatives sd (pftsz nk, tile), however they were cut
    module subroutine eval_view_sd( self, rnd, t0, sd, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        type(mlx_array),          intent(in)    :: sd(3)
        integer,                  intent(out)   :: status
    end subroutine eval_view_sd

    ! the inputs of the fused cut for a tile: the frames' rows (15, tile) and the samples' two coordinates
    module subroutine cont_cut_inputs( self, rnd, t0, inp )
        class(polarft_workspace), intent(in)  :: self
        type(polar_cont_round),   intent(in)  :: rnd
        integer,                  intent(in)  :: t0
        type(mlx_array),          intent(out) :: inp(3)
    end subroutine cont_cut_inputs

    ! the shift solve's tile by the fused kernel (one launch, one threadgroup an entry); a refusal leaves status
    ! nonzero and the tile to the graph form
    module subroutine eval_shift_fused( self, rnd, t0, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        integer,                  intent(in)    :: t0
        integer,                  intent(out)   :: status
    end subroutine eval_shift_fused

    ! the rows of shifted references of the cells t0 .. t0 + tn - 1 of cr (the last repeated as padding): every
    ! rotation's loss at each node, each cell's best allowed node, its best rotation and the nodes' losses at it
    module subroutine cell_rows( self, cr, t0, tn, status )
        class(polarft_workspace), intent(inout) :: self
        type(polar_cell_rows),    intent(inout) :: cr
        integer,                  intent(in)    :: t0, tn
        integer,                  intent(out)   :: status
    end subroutine cell_rows

    ! the clock of the profiled map stages, in seconds
    module function map_clock() result(t)
        real(real64) :: t
    end function map_clock

    ! a profiled map stage: its arrays evaluated (a barrier), its seconds since t0 added to mstage_s(i)
    module subroutine map_stage_done( self, i, t0, arrays )
        class(polarft_workspace), intent(inout) :: self
        integer,                  intent(in)    :: i
        real(real64),             intent(in)    :: t0
        type(mlx_array),          intent(in)    :: arrays(:)
    end subroutine map_stage_done
end interface

end module mlxf_toy_polarft_workspace
