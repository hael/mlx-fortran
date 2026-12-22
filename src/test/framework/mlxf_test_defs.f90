!@descr: what test modules share: the polar pipeline's constants, tunables, tolerances and behaviourless records
! Polar distances above POLAR_DIST_MAX are invalid. Weights below exp(-80) count as zero.
module mlxf_test_defs
use, intrinsic :: iso_fortran_env, only: int32, int64, real32, real64
implicit none
private :: int32, int64, real32, real64

! Match the exact suite and assertion text. The question number identifies the upstream defect.
type :: expected_failure
    character(len=32) :: suite    = ''
    character(len=96) :: message  = ''
    integer           :: question = 0
end type expected_failure

! the failures a CUDA session expects, one line an assertion. Only a defect of MLX with its versioned record enters, never
! a rounding miss of the library; a listed assertion that passes is a failure, so the list only shrinks
type(expected_failure), parameter :: CUDA_EXPECTED(*) = [expected_failure ::]

! the small user-cost fixtures' float32 rounding allowance, relative to max(1, abs(host reference))
real(real64), parameter :: USER_COST_TOL = real(1.e-5_real32, real64)

! a rotation's distance above this is invalid: -log of single-precision 1e-10, evaluated in double precision
real(real64), parameter :: POLAR_DIST_MAX         = -log(real(1.e-10_real32, real64))
! the distance of an invalid entry, and the bound below which a distance is valid
real(real32), parameter :: POLAR_DIST_INVALID     = huge(1._real32)
real(real32), parameter :: POLAR_DIST_VALID       = 0.1_real32*huge(1._real32)
! a posterior weight exp(-arg) with arg at or above this is zero
real(real32), parameter :: POLAR_ARG_CUTOFF       = 80._real32
! the least cumulative weight a drawn rotation reaches
real(real32), parameter :: POLAR_DRAW_FLOOR       = tiny(1._real32)
! the draw on the device's own rows: u W lies in the drawn rotation's cumulative interval within this share of W
real(real64), parameter :: POLAR_DRAW_TOL         = 1.e-4_real64
! an oracle distance this close to POLAR_DIST_MAX, relative to its row's largest |d|, may be judged valid in
! float64 and invalid in float32 (or the reverse): three orders above single-precision rounding
real(real64), parameter :: POLAR_VALID_MARGIN     = 1.e-4_real64
! the seeds of the polar calibrations and of the runs they judge (the fixture's and the accuracy block's)
integer,      parameter :: POLAR_SEED_CALIBRATION = 1
integer,      parameter :: POLAR_SEED_JUDGED      = 2
! the benchmark's timing sweep: particles and references per tile
integer,      parameter :: POLAR_GRID_B(5)        = [64, 250, 500, 1000, 2000]
integer,      parameter :: POLAR_GRID_R(5)        = [64, 250, 500, 1000, 2500]
! the memory budget of one benchmark configuration, checked before allocation: this share of the machine's
! memory as the GPU reports it (memory_size; unified on Apple silicon)
real(real64), parameter :: POLAR_BUDGET_SHARE     = 0.25_real64
! Particles and references per tile for profiling and overlap.
integer,      parameter :: POLAR_CANON_BT         = 64
integer,      parameter :: POLAR_CANON_RT         = 250
! the accuracy block's tile plan (particles and references per tile)
integer,      parameter :: POLAR_BLOCK_BT         = 16
integer,      parameter :: POLAR_BLOCK_RT         = 250
! production's tempering factor of the shift maps (SIMPLE's PROB_BETA): tempered temperature = POLAR_PROB_BETA
! times the physical
real(real64), parameter :: POLAR_PROB_BETA        = 0.3_real64

! Per half, ft_ref2 stores the conjugated transform of squared ring magnitudes. IDs follow output order and
! every tile is padded to rt references by bt particles.
type :: polar_table_refs
    integer                      :: pftsz      = 0
    integer                      :: nk         = 0
    integer                      :: half       = 0
    integer                      :: rt         = 0
    integer                      :: bt         = 0
    integer(int64)               :: generation = 0_int64
    integer,         allocatable :: ids(:)
    complex(real32), allocatable :: ft_ref(:,:,:)
    complex(real32), allocatable :: ft_ref2(:,:,:)
end type polar_table_refs

! The two memo arrays use (pftsz+1, shells, particles). Shifted seed banks replace the particle cross term
! when requested. Temperatures are inverse, with one caller-supplied draw per pair.
type :: polar_table_block
    integer                      :: half       = 0
    integer(int64)               :: generation = 0_int64
    integer,         allocatable :: ref_ids(:)
    integer,         allocatable :: ptcl_ids(:)
    real(real32),    allocatable :: weights(:)
    complex(real32), allocatable :: ctf2(:,:,:)
    complex(real32), allocatable :: xctf(:,:,:)
    complex(real32), allocatable :: banks(:,:,:)
    logical,         allocatable :: l_bank(:)
    real(real64),    allocatable :: wsq(:)
    real(real32),    allocatable :: temps(:)
    real(real32),    allocatable :: u(:,:)
    logical                      :: rows    = .false.
    logical                      :: profile = .false.
end type polar_table_block

! a block's entries by (reference in prepared order, particle in block order): the drawn rotation's distance
! and the rotation (1..nrots), and the full rows (nrots, nrefs, nptcls) when the block asked for them
type :: polar_table_entries
    real(real32), allocatable :: dists(:,:)
    integer,      allocatable :: irots(:,:)
    real(real32), allocatable :: rows(:,:,:)
end type polar_table_entries

! per (candidate, particle): the mode's loss, rotation, radius and direction (1-based), the physical width
! (pixels), the mode's shift in the reference's axes (2, ncand, nptcls; pixels), the log evidence when asked, and
! the full maps (nalpha, nrots, nrho, ncand, nptcls) when asked
type :: polar_map_results
    real(real32), allocatable :: loss(:,:)
    real(real32), allocatable :: sdev(:,:)
    real(real32), allocatable :: logz(:,:)
    integer,      allocatable :: irot(:,:)
    integer,      allocatable :: irho(:,:)
    integer,      allocatable :: ialpha(:,:)
    real(real64), allocatable :: shifts(:,:,:)
    real(real32), allocatable :: maps(:,:,:,:,:)
end type polar_map_results

! the dense table's map path (simple_eul_prob_tab_utils), restated: the quantile of a particle's posterior at the
! origin its screen pool holds (SCREEN_QUANTILE), and the score below which a distance is invalid (simple_defs: TINY)
real(real32), parameter :: SCREEN_QUANTILE = 0.99_real32
real(real32), parameter :: PROB_SCORE_TINY = 1.e-10_real32

! SIMPLE's entry of the dense table (simple_eul_prob_tab_utils): a pair's distance and in-plane index
type :: prob_dense_entry
    real(real32) :: dist = 0._real32
    integer      :: inpl = 0
end type prob_dense_entry

! SIMPLE's refined entry of the dense table: the particle (the table's local index), the reference, the shift of
! its search (the particle's axes, pixels), the pose's loss for the insertion and the screen's width (below zero:
! none)
type :: prob_refined_entry
    integer      :: i    = 0
    integer      :: ri   = 0
    real(real32) :: x    = 0._real32
    real(real32) :: y    = 0._real32
    real(real32) :: loss = 0._real32
    real(real32) :: sdev = -1._real32
end type prob_refined_entry

! The pool follows origin distance. Outside it, loss is huge, width is -1 and rotation is zero. A negative
! width also marks a skipped width calculation. Shifts use reference axes in pixels.
type :: prob_screen
    logical                   :: l_disk = .false.
    integer                   :: npool  = 0
    integer                   :: nbest  = 0
    integer,      allocatable :: pool(:)
    real(real32), allocatable :: loss(:)
    real(real32), allocatable :: sdev(:)
    integer,      allocatable :: irot(:)
    real(real32), allocatable :: xy(:,:)
    integer,      allocatable :: best(:)
end type prob_screen

! Compare scanning the origin with reading its best entry from the dense row. The device's patch of shifted
! references also takes its origin from the row.
type :: cell_form_codes
    integer :: control = 1
    integer :: origin  = 2
    integer :: patch   = 3
end type cell_form_codes

type(cell_form_codes), parameter :: CELL_FORMS         = cell_form_codes()
character(len=*),      parameter :: CELL_FORM_NAMES(3) = [character(len=7) :: 'control', 'origin', 'patch']

! a cell's refinement asked of the search object: the cell (rotation, shift in the reference's axes at it, the
! map's step, the disk's radius or 0)
type :: cell_inputs
    integer      :: irot       = 0
    real(real32) :: xy_cell(2) = 0._real32
    real(real32) :: step       = 0._real32
    real(real32) :: disk       = 0._real32
end type cell_inputs

! A square patch extends one map step in each direction, with CELL_PATCH_HALF intervals per step. The
! curvature ratio rejects an ill-conditioned fitted quadratic.
integer,      parameter :: CELL_PATCH_HALF     = 4
integer,      parameter :: CELL_PATCH_NODES    = (2 * CELL_PATCH_HALF + 1)**2
integer,      parameter :: CELL_PATCH_SEARCHES = 64
real(real64), parameter :: CELL_FIT_MIN_CURV   = 0.01_real64

! how the fit about a patch's best node ended: no stencil (the node on the patch's edge), a curvature that is not
! positive definite or ill conditioned, a step beyond a node's spacing, a point outside the limits or the disk, a
! fitted row whose best loss is not below the node's, kept
type :: cell_fit_codes
    integer :: edge      = 1
    integer :: curvature = 2
    integer :: step      = 3
    integer :: outside   = 4
    integer :: value     = 5
    integer :: kept      = 6
end type cell_fit_codes

type(cell_fit_codes), parameter :: CELL_FITS = cell_fit_codes()

! Node offsets use reference axes and are shared across cells. Zero rotation denotes an unevaluated node.
! Retained losses run over rotations, then nodes, then cells.
type :: polar_cell_rows
    integer,        allocatable :: iptcl(:)
    integer,        allocatable :: iref(:)
    real(real32),   allocatable :: centre(:,:)
    real(real32),   allocatable :: offset(:,:)
    logical,        allocatable :: allowed(:,:)
    logical                     :: keep = .false.
    integer(int32), allocatable :: ient(:,:)
    real(real32),   allocatable :: scale(:)
    integer,        allocatable :: node(:)
    integer,        allocatable :: irot(:)
    real(real32),   allocatable :: loss(:,:)
    real(real32),   allocatable :: rows(:,:,:)
end type polar_cell_rows

! Input shifts and fitted shifts use reference axes, returned shifts particle axes. Radius zero disables the
! disk constraint. A zero rotation marks refusal. The first stencil offset varies fastest.
type :: polar_cell_batch
    integer,      allocatable :: iptcl(:)
    integer,      allocatable :: iref(:)
    real(real32), allocatable :: xy(:,:)
    real(real32), allocatable :: origin_corr(:)
    real(real32)              :: step = 0._real32
    real(real32)              :: disk = 0._real32
    integer,      allocatable :: irot_out(:)
    real(real32), allocatable :: cxy(:,:)
    logical,      allocatable :: refined(:)
    integer,      allocatable :: fit(:)
    real(real32), allocatable :: node_xy(:,:)
    real(real32), allocatable :: node_loss(:)
    real(real64), allocatable :: stencil(:,:)
    real(real64), allocatable :: fit_xy(:,:)
end type polar_cell_batch

! the references, and the particles, the toy calculator's setters stage before it memoizes them: a staging
! array of every section, once released, would stay in the process's footprint
integer, parameter :: POLARFT_STAGE_N = 64

! SIMPLE's block of the dense scorer: at most PFTC_BLOCK_NB particles of one half, against tiles of PFTC_BLOCK_NR
! references
integer, parameter :: PFTC_BLOCK_NB = 16
integer, parameter :: PFTC_BLOCK_NR = 32

! the shift maps a polar calculator holds, SIMPLE's: the full band's, the screen's over the disk, the window's
integer, parameter :: SHIFTMAP_FULL   = 1
integer, parameter :: SHIFTMAP_SCREEN = 2
integer, parameter :: SHIFTMAP_WINDOW = 3
integer, parameter :: NSHIFTMAPS      = 3

! SIMPLE's objectives (simple_type_defs' OBJFUN_CC and OBJFUN_EUCLID) under SIMPLE's names; the values are the
! test tree's own, 0 meaning a slot without an objective
integer,      parameter :: OBJFUN_CC           = 1
integer,      parameter :: OBJFUN_EUCLID       = 2
! SIMPLE's peaks of the classic strategies (simple_defs: NPEAKS_DEFAULT, NPEAKS_INPL_DEFAULT) and the squared shift
! below which a score is unshifted (simple_polarft_calc: SHERRSQ), restated
integer,      parameter :: NPEAKS_DEFAULT      = 3
integer,      parameter :: NPEAKS_INPL_DEFAULT = 10
real(real32), parameter :: SHERRSQ             = 1.e-5_real32

! Shifts are in box pixels. The backend is fixed at construction. l_fft selects FFTW for polar transforms
! including memoization on either backend. Estimating padded cube plans keeps identity checks reproducible
! across processes.
type :: parameters
    integer      :: pftsz          = 0
    integer      :: box            = 0
    integer      :: nthr           = 1
    real(real64) :: prob_beta      = POLAR_PROB_BETA
    real(real32) :: shift_sigma    = 0._real32
    real(real32) :: smpd           = 1._real32
    real(real32) :: trs            = 0._real32
    integer      :: nspace         = 0
    integer      :: nstates        = 1
    integer      :: box_crop       = 0
    integer      :: cc_objfun      = OBJFUN_EUCLID
    integer      :: npeaks         = NPEAKS_DEFAULT
    integer      :: npeaks_inpl    = NPEAKS_INPL_DEFAULT
    logical      :: l_mlx          = .true.
    logical      :: l_fft          = .false.
    logical      :: l_fftw_measure = .false.
end type parameters

! SIMPLE's Kaiser-Bessel window of the oversampled gather and scatter (simple_defs: the half-width KBWINSZ, the
! oversampling KBALPHA, which is the padding factor OSMPL_PAD_FAC) and its batch of inserted planes
! (MAXIMGBATCHSZ), restated
real(real32), parameter :: KBWINSZ       = 1.5_real32
integer,      parameter :: OSMPL_PAD_FAC = 2
real(real32), parameter :: KBALPHA       = real(OSMPL_PAD_FAC, real32)
integer,      parameter :: MAXIMGBATCHSZ = 500

! The BLAS fixture repeats the conjugate-transpose product over pftsz+1 bins with 2 nk rows, one block of
! particles and one reference tile.
integer, parameter :: BLAS_POLAR_NB  = 16
integer, parameter :: BLAS_POLAR_NR  = 32
integer, parameter :: BLAS_POLAR_N2K = 122
integer, parameter :: BLAS_POLAR_N1  = 183

! The graph is the reference and CPU path. The fused gather requires a GPU.
type :: projector_forms
    integer :: graph = 1
    integer :: fused = 2
end type projector_forms
type(projector_forms), parameter :: PROJ_FORMS            = projector_forms()
! Directions per projection tile and threads per group. The graph and fused forms use different tile sizes.
integer,               parameter :: PROJ_TILE_DEFAULT     = POLAR_CANON_RT
integer,               parameter :: PROJ_TG_DEFAULT       = 64
! a sample is near a tie when a coordinate, in double precision from the single-precision inputs, lies this close
! to a half-integer: the stencil's base may round apart there, and the sample is counted, not judged
real(real64),          parameter :: PROJ_TIE_MARGIN       = 1.e-4_real64
! Scale each sample's error by the sum of |w f| over its 27 taps. Include edge and boundary queries in the
! seed-1 maximum and allow POLAR_ROW_FACTOR times that maximum.
real(real64),          parameter :: PROJ_FIXTURE_ERR      = 1.502975125e-06_real64
! the chain's dense rows against the oracle chain, per route: a pair's largest distance error over the largest |d|
! of its oracle row (family A's measure), calibrated on seed 1 on both devices and both forms and frozen (the GPU's
! graph form on both routes); the gate is POLAR_ROW_FACTOR times it
real(real64),          parameter :: PROJ_CHAIN_ERR_HOST   = 3.750339276e-07_real64
real(real64),          parameter :: PROJ_CHAIN_ERR_DEVICE = 4.168030557e-07_real64
! Compare with the oracle on the device's padded transform, excluding samples near rounding ties. Scale by the
! sum of absolute stencil terms and bound the maximum by POLAR_ROW_FACTOR times the seed-1 value.
real(real64),          parameter :: PROJ_BENCH_ERR        = 1.451613272e-05_real64
! the device bytes one benchmark process may plan for before anything is allocated
real(real64),          parameter :: PROJ_BUDGET_B         = 8.e9_real64

! one projection for a projector's workspace: the polar geometry (pftsz, nk shells up to kto), the directions to
! project and those the caller holds (nspace, noris), the shape of the caller's bank of sections, the padded polar
! points hk (2, pftsz nk; point fastest within a shell) and the directions' rotation rows rot (2, 3, nspace)
type :: fproject_spec
    integer                   :: pftsz         = 0
    integer                   :: nk            = 0
    integer                   :: kto           = 0
    integer                   :: nspace        = 0
    integer                   :: noris         = 0
    integer                   :: refs_shape(3) = 0
    real(real32), allocatable :: hk(:,:)
    real(real32), allocatable :: rot(:,:,:)
end type fproject_spec

! the routes of the projected references into the polar calculator: through the host's sections and memos, the
! reference, or resident on the device from the bank to the tiles
type :: polarft_routes
    integer :: host   = 1
    integer :: device = 2
end type polarft_routes
type(polarft_routes), parameter :: POLARFT_REF_ROUTES = polarft_routes()

! Host Fourier-Bessel maps use reference axes at each rotation. Device rows shift particles in particle axes.
! Rotate the shift back by the in-plane angle to recover reference coordinates.
type :: polarft_map_form_codes
    integer :: fb   = 1
    integer :: rows = 2
end type polarft_map_form_codes
type(polarft_map_form_codes), parameter :: POLARFT_MAP_FORMS            = polarft_map_form_codes()
! the bytes the rows of one tile of the rows form may take (references of the tile, particles, distinct shifts,
! rotations, float32)
integer(int64),               parameter :: POLAR_ROWS_TILE_BYTES        = 1073741824_int64
! the particles the driver screens in one call of the rows form (of one half and one grid): a whole number of the
! window's tiles
integer,                      parameter :: POLAR_ROWS_SCREEN_NB         = 48
! the rows form's gathered tiles: a block whose candidates a particle are at most the references over the first, or
! over the second, of these is scored against that many gathered references (the list filled with the first
! candidate) in place of every resident one; two sizes only, since MLX keeps the buffers of every shape it has met
integer,                      parameter :: POLAR_ROWS_GATHER_PARTS(2)   = [8, 4]
! the share of a tile's byte budget a gathered tile's rows take, one over this: MLX keeps the gathered tiles' buffers
! beside the resident tiles', and a part of the bench must hold both
integer,                      parameter :: POLAR_ROWS_GATHER_BYTES_PART = 8

! Shell numbers are absolute. Radii ascend in box pixels and angles span a full turn. The host uses
! Fourier-Bessel maps and the workspace uses rows of shifted particles.
type :: polarft_map_spec
    integer                   :: imap       = 0
    integer                   :: box        = 0
    integer                   :: kfrom      = 0
    integer                   :: kstop      = 0
    integer                   :: nalpha     = 0
    integer                   :: form       = POLARFT_MAP_FORMS%fb
    integer(int64)            :: tile_bytes = POLAR_ROWS_TILE_BYTES
    real(real64), allocatable :: rho(:)
    real(real64), allocatable :: weights(:)
end type polarft_map_spec

! Candidate lists may repeat references. The cutoff skips widths above a loss threshold. Use physical
! temperature for widths and keep the full maps in (angle, rotation, radius) order only on request.
type :: polarft_map_block
    integer                   :: imap     = 0
    logical                   :: widths   = .false.
    logical                   :: maps     = .false.
    logical                   :: evidence = .false.
    logical                   :: profile  = .false.
    real(real64)              :: prior_w  = 0._real64
    integer,      allocatable :: islots(:)
    integer,      allocatable :: cands(:,:)
    real(real64), allocatable :: ptclpow(:)
    real(real32), allocatable :: temps(:,:)
    real(real32), allocatable :: temps_phys(:,:)
    real(real32), allocatable :: width_cutoff(:,:)
end type polarft_map_block

! The compiled tail gives the reference distances and posterior draw. The fused tail requires a GPU.
type :: polarft_tail_forms
    integer :: graph = 1
    integer :: metal = 2
end type polarft_tail_forms
type(polarft_tail_forms), parameter :: POLARFT_TAILS        = polarft_tail_forms()
! The fused tail assigns one threadgroup per pair.
integer,                  parameter :: POLARFT_TAIL_TG      = 64
! Compare the fused and compiled tails on the same rows. Double the seed-1 relative error and disagreement
! count, with floors of 2^-23 and one pair on the fixture or five on the block.
real(real64),             parameter :: POLARFT_TAIL_ROW_TOL = 2.3816146966584994e-07_real64
integer,                  parameter :: POLARFT_TAIL_ROT_FIX = 1
integer,                  parameter :: POLARFT_TAIL_ROT_BLK = 5
! the kernel-forms benchmark's reductions against the host's double sum, relative to the sum of |terms| of a sum:
! twice the largest error of the four forms on seed 1 on the GPU, above 2^-23, frozen before seeds 2 and 3
real(real64),             parameter :: FORMS_REDUCE_TOL     = 4.7556730237612776e-07_real64

! the fixture of the polar host route (sub-suite polarft_host and the off-state program): shells kfrom .. kfrom +
! nk - 1 on a half ring of pftsz samples, nrefs references per half (more than one tile of PFTC_BLOCK_NR, the
! last one partial), nptcls particles (more than one block of PFTC_BLOCK_NB per half, the last one partial)
integer,      parameter :: PH_PFTSZ     = 16
integer,      parameter :: PH_KFROM     = 2
integer,      parameter :: PH_NK        = 6
integer,      parameter :: PH_NREFS     = 40
integer,      parameter :: PH_NPTCLS    = 44
! the fixture's rotations, twice its half ring
integer,      parameter :: PH_NROTS     = 2 * PH_PFTSZ
! the fixture's references read as states of directions (reference (state - 1) nspace + i has direction i), and
! the largest angle of a particle's previous orientation from its direction (degrees), so that no cone is empty
integer,      parameter :: PH_NSPACE    = 20
real(real64), parameter :: PH_PREV_SPAN = 10._real64

! the neighbourhood fill on the fixture: its cones (degrees), its cells (centres on a spiral of their own), the
! peaks per state of the state fill
real(real64), parameter :: PH_CONES(2) = [30._real64, 60._real64]
integer,      parameter :: PH_NCELLS   = 4
integer,      parameter :: PH_NPEAKS   = 2

! the block orders of the neighbourhood fill: the batch's, or SIMPLE's (by half, then by the cell of the
! particle's previous direction)
type :: neigh_block_orders
    integer :: batch  = 1
    integer :: simple = 2
end type neigh_block_orders
type(neigh_block_orders), parameter :: NEIGH_ORDERS = neigh_block_orders()

! order(j) indexes pinds, even half first. Column j lists references in ascending order at ptr(j):ptr(j+1)-1.
! The state fill also stores representative entries by state and cell.
type :: polar_list_entries
    integer,      allocatable :: order(:)
    integer,      allocatable :: ptr(:)
    integer,      allocatable :: refs(:)
    real(real32), allocatable :: dists(:)
    integer,      allocatable :: irots(:)
    integer,      allocatable :: reps(:)
    real(real32), allocatable :: rep_dists(:,:)
    integer,      allocatable :: rep_irots(:,:)
end type polar_list_entries

! one neighbourhood fill of the fixture: the backend, host team, tail, slots, block size, mode, cone, peaks and
! block order and cover (route: the lists' unions; dense: every reference; pairs: the pair-list kernel) asked for; the listed entries, every
! column's pooled cells, the fill's statistics (eul_prob_tab_neigh%fill_occupancy), and the reason of a refusal
type :: polarft_neigh_table
    logical                       :: l_mlx    = .false.
    integer                       :: nthr     = 1
    integer                       :: tail     = POLARFT_TAILS%graph
    integer                       :: nslots   = 1
    integer                       :: block_nb = 8
    character(len=8)              :: mode     = 'geom'
    real(real64)                  :: cone     = 30._real64
    integer                       :: npeaks   = PH_NPEAKS
    integer                       :: order    = NEIGH_ORDERS%simple
    character(len=8)              :: cover    = 'route'
    type(polar_list_entries)      :: lst
    integer,          allocatable :: pool_ptr(:)
    integer,          allocatable :: pool_cells(:)
    real(real64)                  :: occ(10) = 0._real64
    character(len=:), allocatable :: msg
end type polarft_neigh_table

! Each seed determines both halves. Shell weights are k / sigma2. The reference's full index keys the draws.
! Directions and previous orientations are unit vectors.
type :: polarft_host_fixture
    integer                      :: seed = 0
    real(real64),    allocatable :: w(:,:)
    complex(real64), allocatable :: rref(:,:,:,:)
    complex(real32), allocatable :: x(:,:,:)
    real(real32),    allocatable :: ctf(:,:,:)
    real(real32),    allocatable :: temps(:)
    integer,         allocatable :: ref_full(:)
    real(real64),    allocatable :: dirs(:,:)
    real(real64),    allocatable :: prev(:,:)
end type polarft_host_fixture

! one fill of the fixture's table: the backend and the host team asked for, whether the full rows are kept; the
! dense entries (references, particles in the batch's order), that order, the rows when kept, and the reason of
! a refusal
type :: polarft_host_table
    logical                       :: l_mlx  = .false.
    logical                       :: l_fft  = .false.
    integer                       :: nthr   = 1
    logical                       :: l_rows = .false.
    real(real32),     allocatable :: dists(:,:)
    integer,          allocatable :: irots(:,:)
    integer,          allocatable :: order(:)
    real(real32),     allocatable :: rows(:,:,:)
    character(len=:), allocatable :: msg
end type polarft_host_table

! the score of a pair without a finite rotation: below every score of either objective, chosen by no reduction
real(real32), parameter :: POLAR_SCORE_INVALID = -huge(1._real32)

! the reductions of a block of particles across the references by SIMPLE's classic strategies: the best pair
! (strategy3D_greedy), the best npeaks pairs (extract_peak_oris after it), the first improvement (strategy3D_shc)
type :: strategy3D_reductions
    integer :: greedy = 1
    integer :: peaks  = 2
    integer :: shc    = 3
end type strategy3D_reductions
type(strategy3D_reductions), parameter :: STRATEGY3D_REDUCE = strategy3D_reductions()

! what a strategy is told of its particle (SIMPLE's strategy3D_spec, the members the toy has)
type :: strategy3D_spec
    integer :: iptcl     = 0
    integer :: iptcl_map = 0
end type strategy3D_spec

! the particles' orientations as far as the toy has them (SIMPLE's oris), by particle index: the reference (a
! search reads the previous one there and writes its solution), the in-plane rotation, the score and the references
! evaluated; with peaks, the npeaks best (peaks, particles), reference 0 beyond the valid ones
type :: oris
    integer,      allocatable :: ref(:)
    integer,      allocatable :: inpl(:)
    real(real32), allocatable :: corr(:)
    integer,      allocatable :: nevals(:)
    integer,      allocatable :: peak_ref(:,:)
    integer,      allocatable :: peak_inpl(:,:)
    real(real32), allocatable :: peak_corr(:,:)
end type oris

! Compare in-plane bests with the oracle at the selected rotation. Bound score errors by POLAR_ROW_FACTOR
! times the seed-1 maximum and near-tie counts by those of seed 1.
real(real64), parameter :: POLAR_CC_TOL        = 2._real64 * 2.48906612e-07_real64
real(real64), parameter :: POLAR_SCORE_TOL     = 2._real64 * 2.38418579e-07_real64
integer,      parameter :: POLAR_PEAK_NEAR     = 0
integer,      parameter :: POLAR_SHC_NEAR      = 0
! Apply the same bounds to graph forms using the largest seed-1 error across devices and builds.
real(real64), parameter :: POLAR_CC_TOL_DEV    = 2._real64 * 2.27274758e-07_real64
real(real64), parameter :: POLAR_SCORE_TOL_DEV = 2._real64 * 3.45393007e-07_real64
integer,      parameter :: POLAR_PEAK_NEAR_DEV = 0
integer,      parameter :: POLAR_SHC_NEAR_DEV  = 0

! the fixture of the classic strategies on the polar host fixture's sizes: the second of two references a copy of the
! first in both halves, one particle of zero power, and every STRATEGY3D_FALLBACK_EVERY-th particle a copy of its
! source reference without noise whose previous reference is that source (no other reference beats it)
integer, parameter :: STRATEGY3D_DUP_REFS(2)    = [1, 2]
integer, parameter :: STRATEGY3D_ZERO_PTCL      = 9
integer, parameter :: STRATEGY3D_FALLBACK_EVERY = 4

! the fixture of the classic strategies: the polar host fixture with each particle's previous reference
type, extends(polarft_host_fixture) :: strategy3D_fixture
    integer, allocatable :: prev_refs(:)
end type strategy3D_fixture

! When retained, the device table uses (reference, particle) order and rotation zero for invalid pairs.
type :: strategy3D_table
    logical                       :: l_mlx     = .false.
    integer                       :: nthr      = 1
    integer                       :: cc_objfun = OBJFUN_EUCLID
    integer                       :: reduce    = STRATEGY3D_REDUCE%greedy
    integer                       :: npeaks    = NPEAKS_DEFAULT
    integer                       :: nslots    = 2
    logical                       :: l_rows    = .false.
    type(oris)                    :: os
    real(real32),     allocatable :: tab_scores(:,:)
    integer,          allocatable :: tab_irots(:,:)
    character(len=:), allocatable :: msg
end type strategy3D_table

! the tile plan a workspace's reference tiles are prepared under: the polar geometry (pftsz, nk shells), the
! references and particles per tile, every tile padded to them, the form of the tail, and the objective the tiles
! are laid out for (the correlation's two tiles, or the Euclidean one)
type :: polarft_tile_spec
    integer :: pftsz  = 0
    integer :: nk     = 0
    integer :: rt     = 0
    integer :: bt     = 0
    integer :: tail   = POLARFT_TAILS%graph
    integer :: objfun = OBJFUN_EUCLID
end type polarft_tile_spec

! With pair_ptr, particle b takes irefs(pair_ptr(b):pair_ptr(b+1)-1) and variates have shape (1, pairs).
! Otherwise they follow (reference, particle) order. Seed banks supply shifted cross terms.
type :: polarft_block_spec
    integer                      :: slot    = 1
    logical                      :: rows    = .false.
    logical                      :: profile = .false.
    integer,         allocatable :: islots(:)
    real(real64),    allocatable :: wsq(:)
    real(real32),    allocatable :: temps(:)
    integer,         allocatable :: irefs(:)
    integer,         allocatable :: pair_ptr(:)
    real(real32),    allocatable :: u(:,:)
    complex(real32), allocatable :: banks(:,:,:)
    logical,         allocatable :: l_bank(:)
    integer                      :: objfun = OBJFUN_EUCLID
    integer                      :: reduce = 0
    integer                      :: npeaks = 0
    real(real64),    allocatable :: sqsum(:)
    integer,         allocatable :: ranks(:,:)
    integer,         allocatable :: prev_refs(:)
end type polarft_block_spec

! Each particle gets one pick for best pair or hill climbing. Unused peak slots have reference zero. A
! retained table uses rotation zero for an invalid pair.
type :: polar_block_peaks
    integer,      allocatable :: refs(:,:)
    integer,      allocatable :: inpls(:,:)
    real(real32), allocatable :: corrs(:,:)
    integer,      allocatable :: nevals(:)
    real(real32), allocatable :: table_scores(:,:)
    integer,      allocatable :: table_irots(:,:)
end type polar_block_peaks

! the comparison of a block's device rows and entries with an oracle
type :: polar_row_check
    real(real64) :: err        = 0._real64
    integer      :: argmin_off = 0
    integer      :: valid_off  = 0
    integer      :: npairs     = 0
    integer      :: draws_bad  = 0
    integer      :: mixed      = 0
    integer      :: invalid    = 0
end type polar_row_check

! the shift maps' Fourier-Bessel truncation, SIMPLE's: at each radius the orders from the first one past the
! largest argument z whose |J_n(z)| is below this on are dropped
real(real64), parameter :: POLAR_BESSEL_JTOL = 1.e-8_real64
! a shift map's cells whose log mass lies this far below the largest carry no mass
real(real64), parameter :: POLAR_MAP_LOG_CUT = -40._real64

! the shift maps' caps, confirmed on the CPU device and frozen: a complete map's error in L2 relative to the
! direct residual's; the log evidence's absolute error; the physical width's variance error, relative to
! max(1, the largest radius squared)
real(real64), parameter :: POLAR_MAP_CAP_L2    = 1.e-4_real64
real(real64), parameter :: POLAR_MAP_CAP_LOG   = 1.e-4_real64
real(real64), parameter :: POLAR_MAP_CAP_VAR   = 1.e-4_real64
! the largest difference of a mode's shift (pixels) from its cell's: both are the same host arithmetic
real(real64), parameter :: POLAR_MAP_SHIFT_TOL = 1.e-12_real64

! the polar fixture's calibration on the CPU device, fixture seed 1 (its seed banks the particles translated
! back), frozen: e_cpu, the largest error of a pair's distances relative to the largest |d| of its oracle row,
! and n_cpu, the pairs whose minimising rotation differs from the oracle's
real(real64), parameter :: POLAR_FIXTURE_ERR_CPU     = 2.3972463973750171e-07_real64
integer,      parameter :: POLAR_FIXTURE_ROT_CPU     = 0
! a device's rows are within this factor of e_cpu; its rotation disagreements at most
! max(factor * n_cpu, POLAR_FIXTURE_ROT_Q), q being the count a 1e-5 per-pair rate exceeds with probability
! below 1e-4 over the fixture's 96 pairs
real(real64), parameter :: POLAR_ROW_FACTOR          = 2._real64
integer,      parameter :: POLAR_FIXTURE_ROT_Q       = 1
! the reference lists' calibration on the CPU device, the polar host fixture's seed 1 (every list of the
! sub-suite eul_prob_tab_neigh against the memo oracle), frozen: e_cpu and n_cpu as the fixture's pair above; the
! gates are POLAR_ROW_FACTOR times e_cpu and max(factor * n_cpu, POLAR_FIXTURE_ROT_Q)
real(real64), parameter :: POLAR_NEIGH_ERR_CPU       = 1.9740748624149251e-07_real64
integer,      parameter :: POLAR_NEIGH_ROT_CPU       = 0
! Compare listed pairs with the dense compiled tail using the same relative scale and twice the seed-1 error,
! with floors of 2^-23 and one rotation disagreement.
real(real64), parameter :: POLAR_NEIGH_PAIR_ROW_TOL  = 3.8269356377353838e-07_real64
integer,      parameter :: POLAR_NEIGH_PAIR_ROT      = 1
! For both neighbourhood modes together, calibrate on CPU seed 1. Count disagreements with the oracle's
! draw using the same pair variate. Apply the block floor to the rotation count.
real(real64), parameter :: POLAR_NEIGH_BLOCK_ERR_CPU = 5.8641977255458778e-07_real64
integer,      parameter :: POLAR_NEIGH_BLOCK_ROT_CPU = 2
! the accuracy block's calibration on the CPU device, block seed 1 (64 particles against 1,000 references per
! half at SIMPLE's case geometry), frozen as the fixture's pair is; q = 5 for its 64,000 pairs
real(real64), parameter :: POLAR_BLOCK_ERR_CPU       = 7.2525524223032628e-07_real64
integer,      parameter :: POLAR_BLOCK_ROT_CPU       = 2
integer,      parameter :: POLAR_BLOCK_ROT_Q         = 5

! the samplers' tester: the size of a sample, and the standard errors within which a sample's mean and variance must
! lie of the distribution's (the normal approximation of an estimator's error: a false failure about 6e-7 a check)
integer,      parameter :: RANDOM_NSAMPLES = 2**20
real(real64), parameter :: RANDOM_SIGMAS   = 5._real64

! the elementwise testers: points per function, the calibration seed and the seeds it judges
integer,      parameter :: ELEM_NPOINTS          = 1024
integer,      parameter :: ELEM_SEED_CALIBRATION = 1
integer,      parameter :: ELEM_SEEDS_JUDGED(2)  = [2, 3]
! the ceiling of a float32 tolerance (64 epsilons) and the floors of every tolerance (4 epsilons of the result's
! kind), errors relative to max(1, |reference|)
real(real64), parameter :: ELEM_CEILING          = 64._real64*real(epsilon(1._real32), real64)
real(real64), parameter :: ELEM_FLOOR32          = 4._real64*real(epsilon(1._real32), real64)
real(real64), parameter :: ELEM_FLOOR64          = 4._real64*epsilon(1._real64)
! a function's largest error relative to max(1, |reference|): f32 for float32 results on either device, f64 for
! float64 results on the CPU device
type :: elem_tolerance
    character(len=24) :: name = ''
    real(real64)      :: f32  = 0._real64
    real(real64)      :: f64  = 0._real64
end type elem_tolerance

! Use twice the largest seed-1 error on either device or the arithmetic floor, whichever is larger. The table
! allows float32 rounding for sin and cos. A separate CPU test checks their float64 precision.
type(elem_tolerance), parameter :: ELEM_TOLERANCES(41) = [&
    &elem_tolerance('abs', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('sin', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('cos', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('tan', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('sinh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('cosh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('tanh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('log', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('log10', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('erf', 1.509527616e-06_real64, 7.614142292e-07_real64), &
    &elem_tolerance('asin', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('acos', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('atan', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('asinh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('acosh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('atanh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('floor', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('ceiling', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('aint', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_round', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_sign', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_sigmoid', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('mlx_square', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_reciprocal', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_rsqrt', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_expm1', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_log1p', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_log2', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_erfinv', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('mlx_degrees', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_radians', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_stop_gradient', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_copy', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('operator(+)', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('atan2', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('modulo', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('min', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('operator(**)', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_logaddexp', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('mlx_floor_divide', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_divmod', 4.768371582e-07_real64, 8.881784197e-16_real64)]

! The general GPU sweep allows twice the seed-1 error. A separate accuracy test checks the tighter bound.
real(real64), parameter :: ELEM_GPU_EXPM1 = 4.010555858e-05_real64

! the reduction testers' fixtures per seed: a form with dimensions runs on this many at once, so that a seed's
! largest error is taken over about a thousand reduced values
integer, parameter :: REDUCE_NBATCH = 16

! Scale errors by max(1, |reference|) and calibrate as for ELEM_TOLERANCES. Use float32 bounds for logsumexp,
! logcumsumexp and softmax even with float64 storage.
type(elem_tolerance), parameter :: REDUCE_TOLERANCES(16) = [&
    &elem_tolerance('sum', 1.795589924e-06_real64, ELEM_FLOOR64), &
    &elem_tolerance('product', ELEM_FLOOR32, 2.251676254e-15_real64), &
    &elem_tolerance('mlx_mean', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_median', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_var', 8.436885142e-07_real64, 1.117111451e-15_real64), &
    &elem_tolerance('mlx_std', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_logsumexp', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_cumsum', 3.725346026e-06_real64, ELEM_FLOOR64), &
    &elem_tolerance('mlx_cumprod', 6.648052118e-07_real64, ELEM_FLOOR64), &
    &elem_tolerance('mlx_logcumsumexp', 5.597391568e-07_real64, ELEM_FLOOR32), &
    &elem_tolerance('mlx_softmax', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_linspace', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_bartlett', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_blackman', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_hamming', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_hanning', ELEM_FLOOR32, ELEM_FLOOR64)]

! the transform testers' fixtures per seed, along a fourth dimension: a seed's largest error is taken over about
! a thousand transformed values
integer, parameter :: FFT_NBATCH = 8

! Scale transforms by max(1, peak |reference|) and frequencies by max(1, |reference|) per entry. Use float32
! bounds even for CPU float64 inputs.
type(elem_tolerance), parameter :: FFT_TOLERANCES(8) = [&
    &elem_tolerance('mlx_fftn', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_ifftn', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rfftn', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_irfftn', 4.979893410e-07_real64, 4.979893410e-07_real64), &
    &elem_tolerance('mlx_rfft2', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_irfft2', 4.796738626e-07_real64, 4.796738626e-07_real64), &
    &elem_tolerance('mlx_fftfreq', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rfftfreq', ELEM_FLOOR32, ELEM_FLOOR32)]

! Scale dot-product errors by max(1, (|a| |b|)(i,j)). Only segmented products use the float64 column on CPU.
type(elem_tolerance), parameter :: MM_TOLERANCES(3) = [&
    &elem_tolerance('mlx_gather_mm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_block_masked_mm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_segmented_mm', ELEM_FLOOR32, ELEM_FLOOR64)]

! Scale each error by max(1, the same product of magnitudes). The Hadamard transform uses only the float32
! bound.
type(elem_tolerance), parameter :: PRODUCT_TOLERANCES(9) = [&
    &elem_tolerance('mlx_inner', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_outer', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_kron', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_vecdot', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_cross', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_tensordot', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_einsum', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_addmm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_hadamard_transform', ELEM_FLOOR32, ELEM_FLOOR64)]

! the bound of a backward-stable factorisation or solve: this many times the matrix order times the epsilon of the
! result's kind, for a backward error, a residual and the departure of a factor from orthogonal
real(real64), parameter :: LINALG_RESIDUAL_FACTOR = 10._real64

! Scale determinant and norm errors by max(1, |reference|). Use the result kind's floor.
type(elem_tolerance), parameter :: MATRIX_TOLERANCES(5) = [&
    &elem_tolerance('mlx_det', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_slogdet', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('norm2', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_norm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_norm_matrix', ELEM_FLOOR32, ELEM_FLOOR64)]

! Compare convolutions against the sum of absolute terms with a scale floor of one. Only the float32 bound
! applies.
type(elem_tolerance), parameter :: CONV_TOLERANCES(7) = [&
    &elem_tolerance('mlx_conv1d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv2d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv3d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_general', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_transpose1d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_transpose2d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_transpose3d', ELEM_FLOOR32, ELEM_FLOOR32)]

! Compare with real64 loops at scale max(1, |reference|). Use float32 bounds for float64 storage too. At 64
! features, also check the fused GPU attention kernel.
type(elem_tolerance), parameter :: FAST_TOLERANCES(6) = [&
    &elem_tolerance('mlx_layer_norm', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rms_norm', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rope', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_attention', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_attention_fused', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_cross_entropy', ELEM_FLOOR32, ELEM_FLOOR32)]

! Rotary embedding errors grow with angle and vary across GPUs. Double the largest GPU error from seed 1 and
! keep the CPU bound separate.
real(real64), parameter :: FAST_GPU_ROPE = 4.942484934e-06_real64

! Check transform derivatives against closed forms with error scaled by max(1, the corresponding sum of
! magnitudes).
type(elem_tolerance), parameter :: GRAD_TOLERANCES(3) = [&
    &elem_tolerance('mlx_value_and_grad', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_vjp', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_jvp', ELEM_FLOOR32, ELEM_FLOOR64)]

! Compare the JVP with a central difference of step h and check <c, J t> = <J^T c, t> independently using the
! VJP. Scale both errors by the larger magnitude or one, whichever is greater.
real(real64), parameter :: GRAD_STEP64         = 1.e-5_real64
real(real64), parameter :: GRAD_FORWARD64      = 1.e-7_real64
real(real64), parameter :: GRAD_REVERSE64      = 1.e-12_real64
real(real64), parameter :: GRAD_STEP32         = 1.e-2_real64
real(real64), parameter :: GRAD_FORWARD32      = 1.e-3_real64
real(real64), parameter :: GRAD_REVERSE32      = 1.e-4_real64
! the seeds of the comparison's tangents and cotangents (one more for each input or output) and of the weights
! of the tests' scalar functions
integer,      parameter :: GRAD_TANGENT_SEED   = 7100
integer,      parameter :: GRAD_COTANGENT_SEED = 7200
integer,      parameter :: GRAD_WEIGHT_SEED    = 7300

! the modes of a derivative a comparison checks: both, or the only one MLX has for an operation (forward:
! mlx_jvp; reverse: mlx_vjp, then held against the central difference at the forward floor)
type :: grad_mode_kinds
    integer :: both    = 1
    integer :: forward = 2
    integer :: reverse = 3
end type grad_mode_kinds
type(grad_mode_kinds), parameter :: GRAD_MODES = grad_mode_kinds()

! the reconstruction's PCG benchmark: its native boxes n, each solved on the padded lattice of m = 2 n
integer,      parameter :: RECON_PCG_BENCH_N(2)      = [160, 256]
! the reconstruction's PCG fixtures: the boxes of the fast suite and of the named-only one, the mask radius
! (pixels) of each and of the benchmark's boxes, the planes per unit of n, and the relative ridge of system R
integer,      parameter :: RECON_PCG_N_SMALL         = 8
integer,      parameter :: RECON_PCG_N_NAMED         = 32
real(real64), parameter :: RECON_PCG_MSKRAD_SMALL    = 2.5_real64
real(real64), parameter :: RECON_PCG_MSKRAD_NAMED    = 8._real64
real(real64), parameter :: RECON_PCG_BENCH_MSKRAD(2) = [56._real64, 90._real64]
integer,      parameter :: RECON_PCG_PLANES_PER_N    = 4
real(real32), parameter :: RECON_PCG_LAMBDA_REL      = 0.05_real32

! Express the preconditioner floor and threshold as fractions of the shell's mean density. A negligible
! envelope counts as zero. Production uses an absolute ridge.
real(real32),     parameter :: PCG_XTOL             = 1.5e-2_real32
integer,          parameter :: PCG_RESID_REPLACE    = 25
real(real32),     parameter :: PCG_RHO_FLOOR_FRAC   = 1.e-2_real32
real(real32),     parameter :: PCG_RHO_SAMPLED_FRAC = 0.1_real32
real(real32),     parameter :: PCG_SUPPORT_DIV_MIN  = 0.1_real32
real(real32),     parameter :: PCG_LAMBDA           = 1.e-3_real32
character(len=*), parameter :: PCG_STOP_INDEFINITE  = 'indefinite'
real(real64),     parameter :: PCG_ENVELOPE_FLOOR   = 1.e-8_real64

! SIMPLE's accumulation of the PCG reconstruction, restated (simple_reconstructor, simple_kbinterpol): the most
! bytes of prepared plane values a chunk of the batch walk holds, and the coefficients of the window's polynomial
! in u = 1 - (2 x / W)**2 for the three-tap window (KBWINSZ 1.5, KBALPHA 2), lowest order first
integer(int64), parameter :: PCG_ACC_CHUNK_BYTES = 268435456_int64

real(real32), parameter :: PCG_KB_FAST_COEFFS(0:14) = [1.0000000_real32, 1.0517297e1_real32, &
    &2.7653385e1_real32, 3.2315430e1_real32, 2.1241936e1_real32, 8.9363103_real32, 2.6107175_real32, &
    &5.6036106e-1_real32, 9.2085685e-2_real32, 1.1956698e-2_real32, 1.2575214e-3_real32, 1.0930353e-4_real32, &
    &7.9831782e-6_real32, 4.9681336e-7_real32, 2.6658846e-8_real32]

! SIMPLE's rule for the padded lattice's transforms (rec_fft_measured): planned by measurement only from this padded
! box up, and only for a size with a prime factor above 5; a 5-smooth size plans well by the estimate
integer, parameter :: PCG_FFT_MEASURE_MIN_BOXPD = 200

! the options of a PCG solve, SIMPLE's record for the members the toy engine reads: the iteration limit, the
! residual's and the step's tolerances (rtol <= 0: exactly maxits iterations, no test), the recomputation's
! interval, and the relative residual above which a non-zero start is replaced by zero (negative: never)
type :: pcg_solver_options
    integer      :: maxits                 = 50
    real(real32) :: rtol                   = 1.e-4_real32
    real(real32) :: xtol                   = PCG_XTOL
    integer      :: residual_replace       = PCG_RESID_REPLACE
    real(real32) :: start_max_rel_residual = -1._real32
end type pcg_solver_options

! a gate of the reconstruction's PCG toy: its name, its ceiling and the tolerance frozen from seed 1 on both
! devices (max(2 x the larger error, the float32 floor), at most the ceiling; zero until it is frozen)
type :: recon_pcg_tolerance
    character(len=24) :: name    = ''
    real(real64)      :: ceiling = 0._real64
    real(real64)      :: frozen  = 0._real64
end type recon_pcg_tolerance

! the operator's gates (first nine), the engine's and the stencil's, and the solve's: calibrated on seed 1 and frozen before seeds 2 and 3 ran;
! the accumulation's (the last): the host route's packed accumulators against the lattice oracle, twice seed 1's
! largest error over the boxes 8, 16 and 32 (it grows with the box, as float32 sums of more deposits do)
type(recon_pcg_tolerance), parameter :: RECON_PCG_TOLERANCES(17) = [&
    &recon_pcg_tolerance('window', 4.77e-7_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('envelope', 4.77e-7_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('kernel', 1.e-4_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('spectrum', 4.77e-7_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('ridge', 1.e-6_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('rhs', 1.e-4_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('operator', 1.e-4_real64, 8.07704e-7_real64), &
    &recon_pcg_tolerance('symmetry', 1.e-5_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('precond', 1.e-4_real64, 9.88876e-7_real64), &
    &recon_pcg_tolerance('dot', 1.e-6_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('stencil operator', 1.e-4_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('stencil solution', 1.e-3_real64, 2.56650e-6_real64), &
    &recon_pcg_tolerance('stencil residual', 1.e-4_real64, 2.02348e-6_real64), &
    &recon_pcg_tolerance('iterate', 1.e-3_real64, 1.672904e-5_real64), &
    &recon_pcg_tolerance('residual history', 2.e-6_real64, 4.76837158e-7_real64), &
    &recon_pcg_tolerance('step', 3.e-4_real64, 7.42524e-7_real64), &
    &recon_pcg_tolerance('accumulators', 1.e-5_real64, 3.0134e-6_real64)]

! one plane of the reconstruction's PCG fixture (mlxf_oracle_recon_fixture): its rotation (rows: the plane's two axes, then its normal), shift in pixels and weight,
! and on h, k = -n/2 .. n/2 its sample y and CTF t
type :: recon_fixture_plane
    real(real64)                 :: rot(3, 3) = 0._real64, sh(2) = 0._real64, omega = 0._real64
    complex(real64), allocatable :: y(:,:)
    real(real64),    allocatable :: t(:,:)
end type recon_fixture_plane

! Rule T uses ten times the seed-1 residual floor, capped at 1e-4. A zero tolerance requests reporting only.
! Compare the reported residual with the true one to a tenth of the tolerance.
real(real64), parameter :: RECON_PCG_RTOL_T = 0._real64

! the insertion probe's planes of one case: the box, the disc's pixels (h, k) in the kernel's order, per plane the
! rotation, the weight and the data of every disc pixel (c with the conjugate of the mate where k > 0, q), and the
! oracle's arrays of the same data (c, q on the half k <= 0, (n + 1, n + 1)); the pixels given no data near a tie
type :: probe_case
    character(len=40)            :: name = ''
    integer                      :: n    = 0
    integer                      :: npix = 0
    integer                      :: ntie = 0
    real(real32),    allocatable :: hk(:,:)
    real(real32),    allocatable :: rot(:,:,:)
    real(real32),    allocatable :: omega(:)
    complex(real32), allocatable :: c(:,:)
    real(real32),    allocatable :: q(:,:)
    complex(real64), allocatable :: oc(:,:,:)
    real(real64),    allocatable :: oq(:,:,:)
end type probe_case

! The Cartesian graph is the reference and CPU path. The fused evaluation requires a GPU.
type :: cartft_eval_forms
    integer :: graph = 1
    integer :: fused = 2
end type cartft_eval_forms
type(cartft_eval_forms), parameter :: CARTFT_FORMS             = cartft_eval_forms()
! the pixel table of a batch is padded with pixels of zero weight to a multiple of this; the partials per sum an
! evaluation may be split into divide it
integer,                 parameter :: CARTFT_PIX_QUANTUM       = 128
! Use the smallest number of graph partials within 1.5 times the best error on the middle fixture.
integer,                 parameter :: CARTFT_TILE_DEFAULT      = 32
integer,                 parameter :: CARTFT_PARTIALS_GRID(4)  = [1, 8, 32, 128]
integer,                 parameter :: CARTFT_PARTIALS          = 32
! SIMPLE's block of the host's single-precision pose sums (simple_cartft_calc): pixels whose float32 partials are
! added in double at once
integer,                 parameter :: CART_POSE_BLOCK          = 64
! Assign one threadgroup per entry and round the active count up to the launch quantum to reuse kernel
! objects. With one partial a thread adds all SIMD sums, with zero each SIMD group writes its own.
integer,                 parameter :: CARTFT_FUSED_TG          = 256
integer,                 parameter :: CARTFT_FUSED_QUANTUM     = 32
integer,                 parameter :: CARTFT_PARTIALS_FUSED    = 1
logical,                 parameter :: CARTFT_FUSED_COMPENSATED = .true.
integer,                 parameter :: CARTFT_FUSED_TG_GRID(3)  = [128, 256, 512]
integer,                 parameter :: CARTFT_FUSED_QUANTA(3)   = [32, 64, 128]
! Take seed-1 maxima across both objectives and devices, including the host. Apply POLAR_ROW_FACTOR to seeds 2
! and 3. The middle fixture combines the local prediction error with the other measures.
real(real64),            parameter :: CARTFT_PRED_ERR          = 4.681636174e-06_real64
real(real64),            parameter :: CARTFT_PRED_GLOBAL_ERR   = 4.540504890e-07_real64
real(real64),            parameter :: CARTFT_OBJ_ERR           = 2.718100659e-07_real64
real(real64),            parameter :: CARTFT_GRAD_ERR          = 1.264699382e-07_real64
real(real64),            parameter :: CARTFT_MAT_ERR           = 1.004509048e-06_real64
real(real64),            parameter :: CARTFT_SCALE_ERR         = 8.670418551e-07_real64
real(real64),            parameter :: CARTFT_N64_ERR           = 8.797353025e-06_real64
real(real64),            parameter :: CARTFT_N64_GLOBAL_ERR    = 7.884616913e-07_real64
! Scale local prediction error by the gather of |f| over 27 taps, using only pixels above this fraction of
! peak |f| to avoid amplifying transform noise. The global check includes the full disk.
real(real64),            parameter :: CARTFT_PRED_CUT          = 1.e-2_real64
! the bench's accuracy (box 160, shells 2 to 62, both objectives): the prediction's local measure folded with the
! terms' measures, and its global measure; frozen on seed 1 over both devices, seeds 2 and 3 judged at
! POLAR_ROW_FACTOR times each
real(real64),            parameter :: CARTFT_BENCH_ERR         = 2.378467586e-05_real64
real(real64),            parameter :: CARTFT_BENCH_GLOBAL_ERR  = 1.777179487e-06_real64
! Noise power scales with in-band model power per pixel. Starts are displaced in degrees and pixels. Each
! batch has 50 particles per thread.
integer,                 parameter :: CARTFT_BENCH_POOL        = 1500
real(real64),            parameter :: CARTFT_BENCH_NOISE       = 10._real64
real(real64),            parameter :: CARTFT_BENCH_START_DEG   = 3._real64
real(real64),            parameter :: CARTFT_BENCH_START_PX    = 2._real64
integer,                 parameter :: CARTFT_BENCH_NBATCH      = 20
real(real64),            parameter :: CARTFT_BUDGET_B          = 8.e9_real64
integer,                 parameter :: CARTFT_SWEEP_TILES(7)    = [16, 32, 64, 128, 256, 512, 1500]
! the ceilings a frozen tolerance may not pass: the small fixtures, the middle and the bench sizes
real(real64),            parameter :: CARTFT_CEIL_SMALL        = 1.e-5_real64
real(real64),            parameter :: CARTFT_CEIL_SIZES        = 1.e-4_real64

! a batch of pose evaluations or transactions: per entry the particle slot, the state, the half, the rotation
! (3, 3, n) and the shift (2, n) in pixels of the box; what a transaction returns: its status, the seed's and the
! final objective, the passes it cost, and the residual's power by shell (band, n) at the returned pose
type :: cartft_pose_batch
    integer,      allocatable :: iptcl(:)
    integer,      allocatable :: state(:)
    logical,      allocatable :: iseven(:)
    real(real64), allocatable :: rotmat(:,:,:)
    real(real64), allocatable :: shift(:,:)
    integer,      allocatable :: status(:)
    real(real64), allocatable :: objective0(:)
    real(real64), allocatable :: objective(:)
    integer,      allocatable :: passes(:)
    real(real64), allocatable :: shell_residual(:,:)
end type cartft_pose_batch

! the normal terms of a batch of pose evaluations: per entry the objective, the gradient (5, n), the scaled
! Gauss-Newton matrix (5, 5, n) and its curvature scale; the residual's power by shell (kfrom:kto, n) when asked
type :: cartft_pose_terms
    real(real64), allocatable :: objective(:)
    real(real64), allocatable :: gradient(:,:)
    real(real64), allocatable :: hessian(:,:,:)
    real(real64), allocatable :: scale(:)
    real(real64), allocatable :: shell_residual(:,:)
end type cartft_pose_terms

! what the calculator's glue hands its device state for one evaluation: per entry the slot and the reference
! (1-based), the rows rows(8, n) (the padded rotation's two rows, then the shift), the objective, and whether the
! residual's power by shell is asked instead of the sums
type :: cartft_eval_entries
    integer,      allocatable :: slot(:)
    integer,      allocatable :: ref(:)
    real(real32), allocatable :: rows(:,:)
    logical                   :: euclid = .true.
    logical                   :: shells = .false.
end type cartft_eval_entries

! the largest errors of one run of the Cartesian calculator against the pose oracle, by measure: the prediction's
! local and global measures, the objective, the gradient, the matrix and the scale
type :: cartft_term_errors
    real(real64) :: pred  = 0._real64
    real(real64) :: predg = 0._real64
    real(real64) :: obj   = 0._real64
    real(real64) :: grad  = 0._real64
    real(real64) :: mat   = 0._real64
    real(real64) :: scale = 0._real64
end type cartft_term_errors

! Round entry count up to the quantum. The tap index is the one below the cube centre. Partials are per entry
! and sum, either one or one per SIMD group.
type :: cartft_fused_launch
    integer :: npix        = 0
    integer :: e           = 0
    integer :: off         = 0
    integer :: box         = 0
    integer :: tg          = 256
    integer :: nsg         = 8
    integer :: nsum        = 23
    logical :: euclid      = .true.
    integer :: partials    = 1
    logical :: compensated = .true.
    integer :: n           = 0
    integer :: nq          = 0
end type cartft_fused_launch

! The first evaluation pose is planted. Noise variances are per shell and half. Recovery records include each
! trapped start and its final angular error in radians.
type :: cartft_fixture
    integer                      :: box        = 0
    integer                      :: kfromto(2) = 0
    integer                      :: objfun     = OBJFUN_EUCLID
    integer                      :: nptcls     = 0
    integer                      :: npose      = 0
    integer                      :: seed       = 0
    real(real32),    allocatable :: vol(:,:,:)
    real(real32),    allocatable :: ctf(:,:)
    real(real32),    allocatable :: sigma2(:,:)
    integer,         allocatable :: half(:)
    real(real64),    allocatable :: mult(:)
    real(real64),    allocatable :: rot0(:,:,:)
    real(real64),    allocatable :: shift0(:,:)
    complex(real32), allocatable :: obs(:,:,:)
    real(real64),    allocatable :: rot(:,:,:,:)
    real(real64),    allocatable :: shift(:,:,:)
    integer                      :: ntrapped = 0
    real(real64),    allocatable :: trapped_err(:)
end type cartft_fixture

! SIMPLE's outcomes of its Levenberg-Marquardt engine (simple_lm_solver), restated: an objective-reducing point
! accepted; finite, no reduction (start kept); the observability test vetoed the solve; every proposal capped or
! infeasible (start kept); non-finite terms with no accepted step; the iteration cap without a decision
integer,      parameter :: LM_ACCEPTED                      = 1
integer,      parameter :: LM_NO_IMPROVEMENT                = 2
integer,      parameter :: LM_NO_RELIABLE_UPDATE            = 3
integer,      parameter :: LM_BOUND_REJECTED                = 4
integer,      parameter :: LM_INVALID_NUMERICS              = 5
integer,      parameter :: LM_ITERATION_LIMIT               = 6
! what the resumable solve asks of its caller after an advance: nothing (the solve has ended), the terms at the
! proposed trial point, or the terms at the current point again (after an accept that changed it)
integer,      parameter :: LM_REQUEST_NONE                  = 0
integer,      parameter :: LM_REQUEST_TRIAL                 = 1
integer,      parameter :: LM_REQUEST_CURRENT               = 2
! SIMPLE's per-particle outcomes of a Cartesian pose transaction (simple_cartft_pose_opt): the transaction's own
! two, and the engine's under the engine's values (a status holds whichever the engine returned; three are named)
integer,      parameter :: CARTFT_NOT_ATTEMPTED             = 0
integer,      parameter :: CARTFT_INVALID_PREPARATION       = -1
integer,      parameter :: CARTFT_ACCEPTED                  = LM_ACCEPTED
integer,      parameter :: CARTFT_NO_IMPROVEMENT            = LM_NO_IMPROVEMENT
integer,      parameter :: CARTFT_INVALID_NUMERICS          = LM_INVALID_NUMERICS
! Rotation error is 2 asin(|R - R_true|_F / (2 sqrt 2)) radians and shift error is in pixels. Compare
! noise-free solves with the planted pose and noisy solves with the oracle from the same start.
real(real64), parameter :: CARTFT_POSE_FLOOR_FACTOR         = 4._real64
real(real64), parameter :: CARTFT_REC_ROT                   = 1.526873134e-07_real64
real(real64), parameter :: CARTFT_REC_SHIFT                 = 2.637782925e-07_real64
real(real64), parameter :: CARTFT_NOISY_ROT                 = 1.259594049e-07_real64
real(real64), parameter :: CARTFT_NOISY_SHIFT               = 2.673065556e-07_real64
real(real64), parameter :: CARTFT_CEIL_REC                  = 1.e-5_real64
! Cancellation in one minus a near-unit correlation gives a variable float32 floor. Use a fixed ceiling for
! noise-free recovery and test finer agreement with noise.
real(real64), parameter :: CARTFT_CEIL_REC_CC               = 1.e-3_real64
! SIMPLE's default policy of a pose transaction (simple_cartft_pose_opt): iterations, radians per proposal (the
! rotation's scale and cap) and native pixels per proposal; the bounds the testers give it: trs in pixels and the
! rotation bound in degrees (SIMPLE's default athres_cont)
integer,      parameter :: CARTFT_DEFAULT_MAXITS            = 40
real(real64), parameter :: CARTFT_DEFAULT_ROTATION_SCALE    = 0.1_real64
real(real64), parameter :: CARTFT_DEFAULT_SHIFT_STEP_NATIVE = 1._real64
real(real32), parameter :: CARTFT_TRS                       = 5._real32
real(real32), parameter :: CARTFT_ROTATION_BOUND            = 10._real32
! a noise-free recovery start is kept when the reference solve (SIMPLE's rules and guard fed the oracle's double
! terms) ends this close to the planted pose (radians and pixels); else it is drawn again, at most this often
real(real64), parameter :: CARTFT_START_TOL                 = 1.e-6_real64
integer,      parameter :: CARTFT_START_MAX_DRAWS           = 50
real(real64), parameter :: CARTFT_CEIL_NOISY                = 1.e-3_real64
! the resumable solve fed the oracle's terms against the oracle's own solve: final poses within this (radians and
! pixels; both are double precision, guessed)
real(real64), parameter :: CARTFT_SOLVE_TOL                 = 1.e-10_real64
! SIMPLE's stops of both continuous pose solves (simple_defs_cartft), relative to |f|: the predicted and the accepted
! reduction; float32 objectives move the acceptance ratio by less than a tenth of its threshold above it. The
! engine's defaults stay for its other clients
real(real64), parameter :: CARTFT_LM_RELATIVE_TOL           = 3.e-5_real64

! SIMPLE's options of the engine: maxits, the stops, and per coordinate the scale of the damped system and whether
! the solve may move it
type :: lm_options
    integer                   :: maxits         = 40
    real(real64)              :: predicted_tol  = 1.e-6_real64
    real(real64)              :: accepted_tol   = 1.e-6_real64
    real(real64)              :: stationary_tol = 1.e-8_real64
    real(real64), allocatable :: scale(:)
    logical,      allocatable :: active(:)
end type lm_options

! SIMPLE's outcome of the engine: the status (LM_*), whether a stopping test ended the solve, the counters and the
! objective at the returned current point
type :: lm_outcome
    integer      :: status      = LM_ITERATION_LIMIT
    logical      :: converged   = .false.
    integer      :: niter       = 0
    integer      :: nevals      = 0
    integer      :: nattempted  = 0
    integer      :: ntrials     = 0
    integer      :: naccepted   = 0
    integer      :: nbound_hits = 0
    real(real64) :: f           = 0._real64
end type lm_outcome

! ---- the reconstruction's records (the PCG toy's planes, orientations and point group) ----

! Store only k <= 0 on the native lattice, zero outside the Nyquist shell. The padded limits are twice the
! native ones.
type :: fplane_type
    complex(real32), allocatable :: cmplx_plane(:,:)
    real(real32),    allocatable :: ctfsq_plane(:,:)
    integer                      :: frlims(3, 2) = 0
    integer                      :: nyq          = 0
end type fplane_type

! a particle's orientation, for what the toy reads of SIMPLE's ori: the rotation matrix (get_mat), the state
! (get_state), the half (get_eo: 0 even, 1 odd) and the weight the insertion takes
type :: ori
    real(real32) :: rmat(3, 3) = 0._real32
    integer      :: state      = 1
    integer      :: eo         = 0
    real(real32) :: w          = 1._real32
end type ori

! a point group, for what the toy reads of SIMPLE's sym: the number of operators and their matrices as
! get_sym_rmat returns them (the first the identity)
type :: sym
    integer                   :: nsym = 1
    real(real32), allocatable :: rmats(:,:,:)
end type sym

! the insertion probe's seed, the default of the insertion fixture's seeded planes
integer, parameter :: INSERT_PROBE_SEED = 17

! ---- the host transform (FFTW in single precision, mlxf_test_fftw) and the workflow benchmark ----

! the refusal of a host transform in a build without FFTW, and the install it names
character(len=*), parameter :: FFTW_MISSING    = 'built without FFTW (brew install fftw, or set FFTW_ROOT and reconfigure)'
! the largest error of a host transform against its direct sum in double, relative to the largest value
real(real64),     parameter :: FFTW_DIRECT_TOL = 1.e-5_real64

! a batch of howmany inverse real transforms of length n: row j's bins k = 0..n/2 at in(1 + (j-1)*idist + k*istride),
! its samples i = 0..n-1 at out(1 + (j-1)*odist + i*ostride); a distance of 0 means the contiguous one (n/2+1, n)
type :: fftw_rows_spec
    integer :: n       = 0
    integer :: howmany = 1
    integer :: istride = 1
    integer :: idist   = 0
    integer :: ostride = 1
    integer :: odist   = 0
end type fftw_rows_spec

! the line that opens a benchmark record (SIMPLE's reports' header)
character(len=*), parameter :: BENCH_HEADER = '*** BENCHMARK RECORD ***'

! Work counts particles except for batches in pose, half maps in PCG, directions in reprojection and blocks in
! the null workflow. References are per half. A zero rtile keeps the workflow default.
type :: workflow_size
    character(len=16) :: workflow = ''
    character(len=8)  :: size     = ''
    integer           :: box      = 0
    integer           :: nwork    = 0
    integer           :: batch    = 0
    integer           :: nrefs    = 0
    integer           :: pftsz    = 0
    integer           :: kfrom    = 0
    integer           :: kto      = 0
    integer           :: rtile    = 0
end type workflow_size

! the pose workflow: the particles per batch of one thread (SIMPLE's BATCHTHRSZ), the batches a part refines in a
! pass at size=small (at size=bench the Cartesian benchmark's), and the seed of its volume and particles
integer, parameter :: WORKFLOW_POSE_BATCHTHRSZ   = 50
integer, parameter :: WORKFLOW_POSE_NBATCH_SMALL = 20
integer, parameter :: WORKFLOW_POSE_SEED         = 4000
! the null workflow's block: this many steps of a chaotic map in double precision, one block per iteration of the
! team's loop
integer, parameter :: WORKFLOW_NULL_STEPS        = 400000
! the GPU's block of particles at size=small (one half's, at most this many; at size=bench a whole half, the polar
! table benchmark's block): the device's peak memory grows with it, which size=small keeps under 2 GiB a part
integer, parameter :: WORKFLOW_MATCH_OUTER       = 128
! At 2D sizes the reference tile spans the whole class bank. Bound peak device memory per part by limiting
! each half's outer block.
integer, parameter :: WORKFLOW_MATCH2D_NWORK     = 20000
integer, parameter :: WORKFLOW_MATCH2D_BT        = 64
integer, parameter :: WORKFLOW_MATCH2D_OUTER     = 1024

! the forms of a row of match's table (form= of the benchmark): every class by the block fill (dense), the same
! with a keyed prefix of each particle's classes kept (prefix), the prefix's pairs alone (pairs), every class
! reduced to the best pair (greedy) or to the first improvement on the previous class (shc)
character(len=*), parameter :: WORKFLOW_MATCH_FORMS(5) = [character(len=6) :: 'dense', 'prefix', 'pairs', 'greedy', &
                                                          'shc']

! the pcg workflow: the half maps reconstructed in a pass at size=small (twelve states' halves, so that a pass with
! the GPU is not under a fifth of a second; at size=bench one state's two), the seed of its accumulators (the
! fixture of parity h is seeded by this plus h) and the support's radius over the box
integer,      parameter :: WORKFLOW_PCG_NHALF_SMALL = 24
integer,      parameter :: WORKFLOW_PCG_SEED        = 5000
real(real32), parameter :: WORKFLOW_PCG_MSKRAD_FRAC = 0.35_real32

! Shift candidates use grid rotations around the planted one. Each particle has one joint solve and a view
! solve per drawn reference. Recycle the fixture's particles across the pass.
integer, parameter :: WORKFLOW_SOLVE_CANDIDATES = 10
integer, parameter :: WORKFLOW_SOLVE_TOPK       = 3
integer, parameter :: WORKFLOW_SOLVE_SEED       = 6
! the particles and the solves a call of the batch entry takes at each size (shift, joint, view), and the particles of
! a pass
integer, parameter :: WORKFLOW_SOLVE_BATCH(3)   = [64, 640, 200]
integer, parameter :: WORKFLOW_SOLVE_NSMALL(3)  = [5000, 20000, 1000]
integer, parameter :: WORKFLOW_SOLVE_NBENCH(3)  = [12000, 12000, 800]

! Labels for 2D matching combine box, low-pass limit (l first, h last) and class count.
type(workflow_size), parameter :: WORKFLOW_SIZES(30) = [&
    &workflow_size(workflow='null', size='small', box=64, nwork=15000, batch=100), &
    &workflow_size(workflow='null', size='bench', box=160, nwork=60000, batch=100), &
    &workflow_size(workflow='match', size='small', box=64, nwork=18000, batch=WORKFLOW_MATCH_OUTER, nrefs=1000, &
    &pftsz=72, kfrom=2, kto=25), &
    &workflow_size(workflow='match', size='bench', box=160, nwork=6000, nrefs=2500, pftsz=182, kfrom=2, kto=62), &
    &workflow_size(workflow='reproject', size='small', box=64, nwork=2000, nrefs=2000, pftsz=72, kfrom=2, kto=25), &
    &workflow_size(workflow='reproject', size='bench', box=160, nwork=2500, nrefs=2500, pftsz=182, kfrom=2, kto=62), &
    &workflow_size(workflow='pose', size='small', box=64, nwork=WORKFLOW_POSE_NBATCH_SMALL, &
    &batch=WORKFLOW_POSE_BATCHTHRSZ, kfrom=2, kto=25), &
    &workflow_size(workflow='pose', size='bench', box=160, nwork=CARTFT_BENCH_NBATCH, batch=WORKFLOW_POSE_BATCHTHRSZ, &
    &kfrom=2, kto=62), &
    &workflow_size(workflow='pcg', size='small', box=64, nwork=WORKFLOW_PCG_NHALF_SMALL), &
    &workflow_size(workflow='pcg', size='bench', box=160, nwork=2), &
    &workflow_size(workflow='shift', size='small', box=64, nwork=WORKFLOW_SOLVE_NSMALL(1), batch=WORKFLOW_SOLVE_BATCH(1), &
    &nrefs=64, pftsz=72, kfrom=2, kto=25), &
    &workflow_size(workflow='shift', size='bench', box=160, nwork=WORKFLOW_SOLVE_NBENCH(1), batch=WORKFLOW_SOLVE_BATCH(1), &
    &nrefs=1000, pftsz=182, kfrom=2, kto=62), &
    &workflow_size(workflow='joint', size='small', box=64, nwork=WORKFLOW_SOLVE_NSMALL(2), batch=WORKFLOW_SOLVE_BATCH(2), &
    &nrefs=64, pftsz=72, kfrom=2, kto=25), &
    &workflow_size(workflow='joint', size='bench', box=160, nwork=WORKFLOW_SOLVE_NBENCH(2), batch=WORKFLOW_SOLVE_BATCH(2), &
    &nrefs=1000, pftsz=182, kfrom=2, kto=62), &
    &workflow_size(workflow='view', size='small', box=64, nwork=WORKFLOW_SOLVE_NSMALL(3), batch=WORKFLOW_SOLVE_BATCH(3), &
    &nrefs=64, pftsz=72, kfrom=2, kto=25), &
    &workflow_size(workflow='view', size='bench', box=160, nwork=WORKFLOW_SOLVE_NBENCH(3), batch=WORKFLOW_SOLVE_BATCH(3), &
    &nrefs=1000, pftsz=182, kfrom=2, kto=62), &
    &workflow_size(workflow='match', size='88l100', box=88, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=100, pftsz=128, kfrom=2, kto=13, rtile=100), &
    &workflow_size(workflow='match', size='88l200', box=88, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=200, pftsz=128, kfrom=2, kto=13, rtile=200), &
    &workflow_size(workflow='match', size='88l500', box=88, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=500, pftsz=128, kfrom=2, kto=13, rtile=500), &
    &workflow_size(workflow='match', size='88h100', box=88, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=100, pftsz=128, kfrom=2, kto=29, rtile=100), &
    &workflow_size(workflow='match', size='88h200', box=88, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=200, pftsz=128, kfrom=2, kto=29, rtile=200), &
    &workflow_size(workflow='match', size='88h500', box=88, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=500, pftsz=128, kfrom=2, kto=29, rtile=500), &
    &workflow_size(workflow='match', size='128l100', box=128, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=100, pftsz=192, kfrom=2, kto=17, rtile=100), &
    &workflow_size(workflow='match', size='128l200', box=128, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=200, pftsz=192, kfrom=2, kto=17, rtile=200), &
    &workflow_size(workflow='match', size='128l500', box=128, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=500, pftsz=192, kfrom=2, kto=17, rtile=500), &
    &workflow_size(workflow='match', size='128h100', box=128, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=100, pftsz=192, kfrom=2, kto=43, rtile=100), &
    &workflow_size(workflow='match', size='128h200', box=128, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=200, pftsz=192, kfrom=2, kto=43, rtile=200), &
    &workflow_size(workflow='match', size='128h500', box=128, nwork=WORKFLOW_MATCH2D_NWORK, &
    &batch=WORKFLOW_MATCH2D_OUTER, nrefs=500, pftsz=192, kfrom=2, kto=43, rtile=500), &
    &workflow_size(workflow='hybrid', size='small', box=64, nwork=256, batch=WORKFLOW_POSE_BATCHTHRSZ, nrefs=1000, &
    &pftsz=72, kfrom=2, kto=25), &
    &workflow_size(workflow='hybrid', size='bench', box=160, nwork=6000, batch=WORKFLOW_POSE_BATCHTHRSZ, nrefs=2500, &
    &pftsz=182, kfrom=2, kto=62)]

! the match workflow's data: the seed of its references and weights (particle g's ring is seeded by this plus g),
! its distinct reference rings per half (references reuse them in turn), the CPU route's and the GPU's tile plan
integer,      parameter :: WORKFLOW_MATCH_SEED         = 2000
integer,      parameter :: WORKFLOW_MATCH_POOL         = 64
integer,      parameter :: WORKFLOW_MATCH_BT           = 64
integer,      parameter :: WORKFLOW_MATCH_RT           = 250
! Reference cost of the CPU dense table in thread-seconds per pair.
real(real64), parameter :: WORKFLOW_REF_MATCH          = 1.5e-5_real64
! The disk radius in pixels is three prior widths in angstroms divided by the sampling distance. The
! per-particle width in pixels stays below a third of the window so every particle searches it.
integer,      parameter :: WORKFLOW_MATCH_PROJS_NS     = 119
real(real32), parameter :: WORKFLOW_MATCH_TRS          = 4.3548_real32
real(real32), parameter :: WORKFLOW_MATCH_SHIFT_SIGMA  = 10._real32
real(real32), parameter :: WORKFLOW_MATCH_SMPD         = real(30._real64 / 14.5161_real64, real32)
real(real32), parameter :: WORKFLOW_MATCH_SHSIG        = 1._real32
integer,      parameter :: WORKFLOW_MATCH_REFINE_NWORK = 480
! the match workflow's disk case (screen=disk: a first centring, every particle on the disk under the map's prior, its
! shift drawn from that prior): its particles in all, and the grids whose screen refine=map_rows makes by the rows of
! shifted particles (the others keep SIMPLE's maps on the host)
integer,      parameter :: WORKFLOW_MATCH_DISK_NWORK   = 96
logical,      parameter :: WORKFLOW_MATCH_ROWS_WINDOW  = .true.
logical,      parameter :: WORKFLOW_MATCH_ROWS_DISK    = .true.
! the grids whose searches refine=joint_rows makes by the patch of shifted references on the device (the others
! keep the host's searches): the window, where the searches are most of a pass; on the disk they are a third of it
! and the patch gains too little
logical,      parameter :: WORKFLOW_MATCH_CELLS_WINDOW = .true.
logical,      parameter :: WORKFLOW_MATCH_CELLS_DISK   = .false.
! bench_polar_table suite=scans: the references and particles of its small bank (the case's geometry; a scan's cost
! does not depend on the bank), the shift of the shifted scans (pixels), and the scans of each kind a thread makes
integer,      parameter :: SCANS_NREFS                 = 64
integer,      parameter :: SCANS_NPTCLS                = 64
real(real32), parameter :: SCANS_SHIFT(2)              = [1.5_real32, -0.7_real32]
integer,      parameter :: SCANS_PER_THREAD            = 2000

! the reproject workflow's volumes: the seed of the blobs (half h's noise is seeded by this plus h)
integer,      parameter :: WORKFLOW_REPROJECT_SEED = 3000
! the reference cost of the polar gather on the CPU route, in thread-seconds per sample at the bench case: three
! times 12 thread-nanoseconds (derived)
real(real64), parameter :: WORKFLOW_REF_REPROJECT  = 3.6e-8_real64

! The shift solve fixes the rotation. Joint adds fractional rotation. View adds two tilts bounded by
! 2 sqrt(4 pi / nspace). Only the oracle also solves with in-plane rotation inside the frame.
type :: polar_cont_solve_kinds
    integer :: shift   = 1
    integer :: joint   = 2
    integer :: view    = 3
    integer :: inframe = 4
end type polar_cont_solve_kinds
type(polar_cont_solve_kinds), parameter :: POLAR_CONT_SOLVES = polar_cont_solve_kinds()

integer,      parameter :: POLAR_CONT_MAXITS = 60
real(real64), parameter :: POLAR_CONT_FACTR  = 1.e7_real64
real(real64), parameter :: POLAR_CONT_PGTOL  = 1.e-5_real64
! the alternating shift search's cap of solve and scan rounds (simple_pftc_shsrch_grad: max_evals)
integer,      parameter :: SHSRCH_MAX_EVALS  = 5
integer,      parameter :: POLAR_CONT_NSPACE = 1000

real(real64), parameter :: POLAR_CONT_TILT_BOUND = 2._real64 * sqrt(4._real64 * acos(-1._real64) / &
                                                   real(POLAR_CONT_NSPACE, real64))

real(real64), parameter :: POLAR_CONT_TRS           = real(CARTFT_TRS, real64)
real(real64), parameter :: POLAR_CONT_SOLVE_TOL     = 1.e-10_real64
integer,      parameter :: POLAR_CONT_SEED_BASE     = 9101
! the evaluation points a particle of a fixture is judged at
integer,      parameter :: POLAR_CONT_NPOINT        = 3
! Tiles count entries per launch for shift, joint and view. Joint has no fused form. Changing the tile must
! preserve the result bits.
integer,      parameter :: POLAR_CONT_TILE_GRAPH(3) = [64, 32, 16]
integer,      parameter :: POLAR_CONT_TILE_FUSED(3) = [256, 32, 64]
! the ceilings a frozen measure may not pass (the small fixture, the middle and bench ones), and the measures of the
! host's sections against the oracle frozen on seed 1 (the section, its tilt derivatives; the largest absolute error
! over the fixture's samples over the largest magnitude), judged on seeds 2 and 3 at POLAR_ROW_FACTOR times them
real(real64), parameter :: POLAR_CONT_CEIL_SMALL    = 1.e-5_real64
real(real64), parameter :: POLAR_CONT_CEIL_SIZES    = 1.e-4_real64
real(real64), parameter :: POLAR_CONT_SECT_ERR(2)   = [4.63e-7_real64, 4.04e-7_real64]

! the measures of the host's evaluations against the oracle frozen on seed 1: per solve (POLAR_CONT_SOLVES: shift,
! joint, view) the objective, the gradient and the matrix
real(real64), parameter :: POLAR_CONT_TERM_ERR(3, 3) = reshape([5.01e-8_real64, 1.09e-7_real64, 4.07e-8_real64, &
    1.85e-7_real64, 1.52e-7_real64, 5.78e-8_real64, 1.91e-7_real64, 3.13e-7_real64, 2.63e-7_real64], [3, 3])

! Multiply frozen seed-1 bounds by the same factor for graph and fused evaluations on seeds 2 and 3.
real(real64), parameter :: POLAR_CONT_DEV_FACTOR = 4._real64

! the measures of the device route's sections and evaluations against the oracle (the same measures), frozen on
! seed 1 from the largest of the devices: the GPU and the CPU device of Apple silicon and of x86-64, where MLX's
! sums add one element at a time and not in lanes (zero until frozen)
real(real64), parameter :: POLAR_CONT_DEV_SECT_ERR(2) = [4.95e-7_real64, 5.69e-7_real64]

real(real64), parameter :: POLAR_CONT_DEV_TERM_ERR(3, 3) = reshape([3.83e-7_real64, 1.77e-7_real64, 3.31e-7_real64, &
    1.58e-7_real64, 2.09e-7_real64, 2.58e-7_real64, 2.09e-7_real64, 3.60e-7_real64, 4.14e-7_real64], [3, 3])

! the same on the middle fixture (zero until frozen)
real(real64), parameter :: POLAR_CONT_DEV_N64_SECT_ERR(2) = [2.22e-6_real64, 2.10e-6_real64]

real(real64), parameter :: POLAR_CONT_DEV_N64_TERM_ERR(3, 3) = reshape([9.52e-7_real64, 1.18e-6_real64, 1.60e-6_real64, &
    4.26e-7_real64, 2.69e-7_real64, 1.78e-6_real64, 1.40e-6_real64, 6.65e-7_real64, 1.32e-6_real64], [3, 3])

! Compare the objective at the solution with the oracle minimum on every seed. Report positions in pixels,
! rotation cells and radians. On flat minima, rounding can move the final position without changing the
! objective.
real(real64), parameter :: POLAR_CONT_REC_CEIL(3) = [1.e-3_real64, 1.e-3_real64, 1.e-4_real64]
real(real64), parameter :: POLAR_CONT_REC_OBJ_TOL = 1.e-6_real64
! the oracle's reference solve a route's recovery is judged against: from the planted pose, stops tight enough that
! its own distance from the minimum is negligible beside the ceilings (pgtol 0)
real(real64), parameter :: POLAR_CONT_REF_FACTR   = 10._real64
integer,      parameter :: POLAR_CONT_REF_MAXITS  = 200

real(real64), parameter :: POLAR_CONT_REC_ERR(3, 3) = reshape([1.40e-7_real64, 0._real64, 0._real64, &
    8.87e-6_real64, 3.72e-6_real64, 0._real64, 1.57e-5_real64, 9.45e-6_real64, 1.02e-5_real64], [3, 3])

! the middle fixture's measures frozen on seed 1 (POLAR_CONT_CEIL_SIZES their ceiling): the sections, the terms per
! solve, the recovery per solve
real(real64), parameter :: POLAR_CONT_N64_SECT_ERR(2) = [2.37e-6_real64, 2.06e-6_real64]

real(real64), parameter :: POLAR_CONT_N64_TERM_ERR(3, 3) = reshape([1.39e-7_real64, 2.43e-7_real64, 7.32e-8_real64, &
    4.72e-7_real64, 2.39e-7_real64, 7.03e-8_real64, 1.45e-6_real64, 6.55e-7_real64, 2.06e-7_real64], [3, 3])

real(real64), parameter :: POLAR_CONT_N64_REC_ERR(3, 3) = reshape([1.86e-7_real64, 0._real64, 0._real64, &
    2.22e-4_real64, 1.91e-4_real64, 0._real64, 4.08e-4_real64, 6.15e-5_real64, 1.60e-5_real64], [3, 3])

! Each bank ring is a zero-tilt section. Pose coordinates are shifts x and y, rotation index and two tilts.
! Round to single once from double.
type :: polar_cont_fixture
    integer                      :: box        = 0
    integer                      :: pftsz      = 0
    integer                      :: kfromto(2) = 0
    integer                      :: seed       = 0
    integer                      :: solve      = 0
    integer                      :: nrefs      = 0
    integer                      :: nptcls     = 0
    real(real32),    allocatable :: vol(:,:,:)
    real(real64),    allocatable :: rref(:,:,:)
    complex(real32), allocatable :: rings(:,:,:)
    real(real32),    allocatable :: sigma2(:,:)
    integer,         allocatable :: iref(:)
    integer,         allocatable :: half(:)
    real(real64),    allocatable :: planted(:,:)
    complex(real32), allocatable :: ptcls(:,:,:)
    real(real32),    allocatable :: ctf(:,:,:)
end type polar_cont_fixture

! one evaluation of the polar continuous solve: the objective, the gradient and the matrix (the solve's first n of 5)
type :: polar_cont_terms
    real(real64) :: f       = 0._real64
    real(real64) :: g(5)    = 0._real64
    real(real64) :: c(5, 5) = 0._real64
end type polar_cont_terms

! a bounded solve of the oracle of the polar continuous solve: the solve (POLAR_CONT_SOLVES), the grid rotation of the
! shift solve, the box of the variables (shift x, shift y, rotation index, tilt x, tilt y; the solve's first ones are
! read), SIMPLE's maxits, factr and pgtol
type :: oracle_polar_cont_spec
    integer      :: mode     = 3
    integer      :: irot     = 1
    real(real64) :: lower(5) = 0._real64
    real(real64) :: upper(5) = 0._real64
    integer      :: maxits   = POLAR_CONT_MAXITS
    real(real64) :: factr    = POLAR_CONT_FACTR
    real(real64) :: pgtol    = POLAR_CONT_PGTOL
end type oracle_polar_cont_spec

! what a solve of that oracle did: the objective at the start and at the returned point, the iterations, accepted
! steps and evaluations (the start's included), and whether a stopping test ended it
type :: oracle_polar_cont_outcome
    real(real64) :: f0        = 0._real64
    real(real64) :: f         = 0._real64
    integer      :: niter     = 0
    integer      :: naccepted = 0
    integer      :: nevals    = 0
    logical      :: converged = .false.
end type oracle_polar_cont_outcome

! Centre the box on the cell in reference pixels and extend by one map step, clipped to the search bounds and
! optional disk. Refine the best grid rotations and check against a finer scan.
integer, parameter :: ORACLE_CELL_GRID    = 64
integer, parameter :: ORACLE_CELL_NREFINE = 3
integer, parameter :: ORACLE_CELL_FINER   = 4

type :: oracle_polar_cell_spec
    real(real64) :: cell(2)    = 0._real64
    real(real64) :: step       = 0._real64
    real(real64) :: lims(2, 2) = 0._real64
    real(real64) :: disk       = 0._real64
    integer      :: ngrid      = ORACLE_CELL_GRID
end type oracle_polar_cell_spec

! the oracle's answer for a search's cell: the least Euclidean loss over every rotation and every shift of the box,
! its rotation and shift (the reference's axes), the grid's nodes scored, and the least loss over every rotation at
! the origin with its rotation (the stored shift the refinement must beat)
type :: oracle_polar_cell_result
    real(real64) :: loss        = huge(1._real64)
    real(real64) :: shift(2)    = 0._real64
    integer      :: irot        = 0
    integer      :: nodes       = 0
    real(real64) :: loss_origin = huge(1._real64)
    integer      :: irot_origin = 0
end type oracle_polar_cell_result

! Stage at most POLARFT_STAGE_N projected references at once. Judge loss differences in units of draw log
! probability so the threshold accounts for temperature.
integer,      parameter :: JUDGED_SEED       = 7000
integer,      parameter :: JUDGED_NSEEDS     = 3
integer,      parameter :: JUDGED_NSEARCH    = 2000
integer,      parameter :: JUDGED_NEIGH_REFS = 10
integer,      parameter :: JUDGED_REF_CHUNK  = 50
real(real64), parameter :: JUDGED_LOGP_TOL   = 0.01_real64
real(real64), parameter :: JUDGED_PERCENTILE = 0.99_real64
! the judged set's cases: the dense table's screens, and the neighbourhood's window maps
integer,      parameter :: JUDGED_DENSE      = 1
integer,      parameter :: JUDGED_NEIGH      = 2

! the bars a form's four quantities must meet on the noisy set, frozen from the control on the three seeds (S1, S3,
! S4 as shares of the searches, S2 in pixels; by case): the seeds' mean plus twice their largest difference, never
! below the mean plus one search
real(real64), parameter :: JUDGED_BARS(4, 2) = reshape([8.06500e-1_real64, 6.26480e-1_real64, 8.73167e-1_real64, &
                                                        4.66667e-3_real64, 5.62167e-1_real64, 4.63458e-1_real64, &
                                                        6.47500e-1_real64, 3.66667e-3_real64], [4, 2])

! the forms the judged set runs on every search, in this order: the control, the origin from the row, the patch
! (CELL_FORMS)
integer, parameter :: JUDGED_NFORMS = 3

! the screen's judged fills: the particles of a seed (a screen form is judged on JUDGED_NSEEDS of them pooled), the
! two grids (the window as the bench has it; the disk at a first centring, every particle under the map's prior
! with its shift drawn from it), and the offset of the disk's draws from the fixture's seed
integer, parameter :: JUDGED_SCREEN_NPTCLS = 96
integer, parameter :: JUDGED_SCREEN_WINDOW = 1
integer, parameter :: JUDGED_SCREEN_DISK   = 2
integer, parameter :: JUDGED_SCREEN_DRAWS  = 500

! Compare both screens on identical rows after completing the pass. Count loss changes only for pairs refined
! by both. Compare log posterior mass per particle and widths in pixels where both are available.
type :: judged_screen_counts
    integer        :: nptcls     = 0
    integer        :: npairs     = 0
    integer        :: worse      = 0
    integer        :: better     = 0
    integer        :: lower      = 0
    integer        :: higher     = 0
    integer        :: same_pool  = 0
    integer(int64) :: nmaps(2)   = 0_int64
    integer(int64) :: nsrch(2)   = 0_int64
    integer        :: nwidths    = 0
    real(real64)   :: width_diff = 0._real64
    real(real64)   :: width_maps = 0._real64
end type judged_screen_counts

! The input cell uses reference axes, while answers use particle axes. A search is valid only if every form
! and the oracle returned a result.
type :: judged_search
    integer      :: icase                  = 0
    integer      :: pid                    = 0
    integer      :: iref                   = 0
    integer      :: irot_cell              = 0
    real(real32) :: cell(2)                = 0._real32
    real(real32) :: step                   = 0._real32
    real(real64) :: temp                   = 0._real64
    real(real32) :: stored                 = 0._real32
    real(real32) :: origin_best            = -1._real32
    integer      :: irot_s(JUDGED_NFORMS)  = 0
    real(real32) :: score_s(JUDGED_NFORMS) = 0._real32
    real(real64) :: u_s(2, JUDGED_NFORMS)  = 0._real64
    real(real64) :: d_s(JUDGED_NFORMS)     = 0._real64
    logical      :: l_s(JUDGED_NFORMS)     = .false.
    logical      :: upd_s(JUDGED_NFORMS)   = .false.
    integer      :: irot_o                 = 0
    real(real64) :: d_o                    = 0._real64
    real(real64) :: u_o(2)                 = 0._real64
    real(real64) :: d_origin               = 0._real64
    logical      :: l_o                    = .false.
    logical      :: upd_o                  = .false.
    logical      :: valid                  = .false.
end type judged_search

! the judged set's cost by form: the thread-seconds and the scans (all, the solver's)
type :: judged_profile
    real(real64)   :: secs(JUDGED_NFORMS)     = 0._real64
    integer(int64) :: scans(2, JUDGED_NFORMS) = 0_int64
end type judged_profile

! S1 counts excessive log-probability losses, S2 gives the shift-error percentile in pixels and its next
! neighbour, S3 counts rotation differences and S4 counts refinement or update disagreements.
type :: judged_measures
    integer      :: n       = 0
    integer      :: s1      = 0
    real(real64) :: s2      = 0._real64
    real(real64) :: s2_next = 0._real64
    integer      :: s3      = 0
    integer      :: s4      = 0
    real(real64) :: s1_max  = 0._real64
end type judged_measures

! Seeds are in the optimizer's frame. For shift solves, zero rotation means no improvement. Return the seed
! when unimproved and include its evaluation in the count.
type :: polar_cont_solve_batch
    integer,      allocatable :: iptcl(:)
    integer,      allocatable :: iref(:)
    real(real64), allocatable :: rref(:,:,:)
    integer,      allocatable :: irot(:)
    real(real32), allocatable :: xy(:,:)
    logical                   :: sh_rot = .false.
    integer,      allocatable :: irot_out(:)
    real(real32), allocatable :: cxy(:,:)
    real(real64), allocatable :: rotind_frac(:)
    logical,      allocatable :: valid(:)
    logical,      allocatable :: improved(:)
    real(real64), allocatable :: initial_cost(:)
    real(real64), allocatable :: xsol(:,:)
    integer,      allocatable :: nevals(:)
    integer,      allocatable :: niter(:)
    integer,      allocatable :: naccepted(:)
end type polar_cont_solve_batch

! Borrow host calculator arrays only for the call. Reference rings use (sample, shell, reference, parity),
! power memos (2 nk, pftsz+1, reference, parity) and particle terms (nk, pftsz+1, particle).
type :: polar_cont_resident
    integer                              :: pftsz              = 0
    integer                              :: nk                 = 0
    integer                              :: ldim(2)            = 0
    complex(real32), pointer, contiguous :: refs(:,:,:,:)      => null()
    complex(real32), pointer, contiguous :: ptcl(:,:,:)        => null()
    real(real32),    pointer, contiguous :: ctf(:,:,:)         => null()
    complex(real32), pointer, contiguous :: ft_pc(:,:,:)       => null()
    complex(real32), pointer, contiguous :: ft_c2(:,:,:)       => null()
    complex(real32), pointer, contiguous :: wterms(:,:,:)      => null()
    complex(real32), pointer, contiguous :: ref_terms(:,:,:,:) => null()
    real(real64),    pointer, contiguous :: argtransf(:,:)     => null()
    real(real32),    pointer, contiguous :: wk(:,:)            => null()
end type polar_cont_resident

! Each trial has two shifts, a rotation index and two tilts. Device inputs use a zero-based rotation and a
! reference slot spanning both halves. Forcing refusal of the fused source exercises the fallback.
type :: polar_cont_round
    integer                      :: solve     = 0
    logical                      :: want_curv = .true.
    logical                      :: keep_sect = .false.
    logical                      :: fused     = .false.
    logical                      :: refuse    = .false.
    logical                      :: used      = .false.
    integer,         allocatable :: iptcl(:)
    integer,         allocatable :: iref(:)
    integer,         allocatable :: irot(:)
    real(real64),    allocatable :: x(:,:)
    real(real64),    allocatable :: rref(:,:,:)
    integer(int32),  allocatable :: ient(:,:)
    real(real32),    allocatable :: rval(:,:)
    integer(int32),  allocatable :: rp(:,:)
    real(real32),    allocatable :: sg(:,:)
    real(real32),    allocatable :: rows(:,:)
    complex(real32), allocatable :: coeffs(:,:,:)
    real(real32),    allocatable :: sums(:,:)
    real(real64),    allocatable :: f(:)
    real(real64),    allocatable :: g(:,:)
    real(real64),    allocatable :: c(:,:,:)
    complex(real32), allocatable :: sect(:,:,:)
    complex(real32), allocatable :: dsect(:,:,:,:)
end type polar_cont_round

! Bound each planted shift coordinate in pixels. Image noise power is relative to the mean signal power in the
! band. Initial map noise is relative to the phantom peak.
integer,      parameter :: HYBRID_SEED         = 6000
real(real64), parameter :: HYBRID_PLANT_SHIFT  = 3._real64
real(real64), parameter :: HYBRID_NOISE_SHARE  = 1._real64
real(real64), parameter :: HYBRID_MAP_NOISE    = 0.05_real64
integer,      parameter :: HYBRID_NBLOBS       = 12
real(real64), parameter :: HYBRID_BLOB_RADIUS  = 0.3_real64
real(real64), parameter :: HYBRID_BLOB_SIG(2)  = [0.04_real64, 0.08_real64]
real(real64), parameter :: HYBRID_BLOB_SIG_MIN = 1._real64
integer,      parameter :: HYBRID_PCG_ITERS(2) = [2, 5]

! Allow 10 % above small-case errors for the interpolated polar section and the map residual inside the
! support after least-squares amplitude fitting. A separate scale check catches missing normalization.
real(real64), parameter :: HYBRID_POLAR_ERR    = 0.31_real64
real(real64), parameter :: HYBRID_MAP_RESID    = 0.21_real64
real(real64), parameter :: HYBRID_SCALE_SPREAD = 0.10_real64

! what the chain's fixture makes: the box, the particles (half of them even), the references a half, the polar
! section's half ring and band, the seed, whether the particles carry noise, a CTF and a shift, and the share of the
! particles made (first and last identifier; 0 for all): every particle's draws are made, the share's particles kept
type :: hybrid_fixture_spec
    integer :: box        = 0
    integer :: nptcls     = 0
    integer :: nrefs      = 0
    integer :: pftsz      = 0
    integer :: kfromto(2) = 0
    integer :: seed       = HYBRID_SEED
    logical :: l_noise    = .true.
    logical :: l_ctf      = .true.
    logical :: l_shift    = .true.
    integer :: share(2)   = 0
end type hybrid_fixture_spec

! the connection tests' tiny case: box 8, 64 particles, 32 references a half
type(hybrid_fixture_spec), parameter :: HYBRID_TINY = hybrid_fixture_spec(box=8, nptcls=64, nrefs=32, pftsz=8, &
                                                                          kfromto=[2, 3])

! Particle IDs survive partitioning. Half 1 is even, half 2 odd. Both forms use the same image transform, with
! zero Nyquist lines and separate noise variances per shell and half.
type :: hybrid_fixture
    type(hybrid_fixture_spec)    :: spec
    real(real32),    allocatable :: phantom(:,:,:)
    real(real32),    allocatable :: maps(:,:,:,:)
    real(real32),    allocatable :: rref(:,:,:)
    integer,         allocatable :: id(:)
    integer,         allocatable :: half(:)
    real(real64),    allocatable :: rot(:,:,:)
    real(real64),    allocatable :: shift(:,:)
    complex(real32), allocatable :: cart(:,:,:)
    real(real32),    allocatable :: ctf(:,:,:)
    complex(real32), allocatable :: pft(:,:,:)
    real(real32),    allocatable :: pctf(:,:,:)
    real(real32),    allocatable :: sigma2(:,:)
    real(real32),    allocatable :: psigma2(:,:)
end type hybrid_fixture

! Insertion stays on the host on both routes. The plain reference uses the same backend with
! particle-by-particle insertion and one pose per thread.
type :: hybrid_cycle_spec
    logical           :: l_gpu     = .false.
    logical           :: l_measure = .false.
    logical           :: l_plain   = .false.
    integer           :: nthr      = 1
    integer           :: pcg_iters = 2
    integer           :: batch     = WORKFLOW_POSE_BATCHTHRSZ
    integer           :: proj_form = PROJ_FORMS%graph
    integer           :: proj_tile = PROJ_TILE_DEFAULT
    integer           :: match_nb  = PFTC_BLOCK_NB
    integer           :: pose_form = CARTFT_FORMS%graph
    character(len=10) :: refine    = 'none'
end type hybrid_cycle_spec

! Keep fixture order across stages. Record the pose used for each insertion, including the shift actually
! applied to the plane and the half that received it.
type :: hybrid_poses
    integer,      allocatable :: iref(:)
    integer,      allocatable :: irot(:)
    real(real64), allocatable :: rstart(:,:,:)
    real(real64), allocatable :: sstart(:,:)
    real(real64), allocatable :: rot(:,:,:)
    real(real64), allocatable :: shift(:,:)
    integer,      allocatable :: status(:)
    real(real32), allocatable :: rins(:,:,:)
    real(real64), allocatable :: sins(:,:)
    integer,      allocatable :: ihalf(:)
end type hybrid_poses

end module mlxf_test_defs
