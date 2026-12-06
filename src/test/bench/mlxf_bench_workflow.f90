!@descr: the workflow benchmark: a toy's workflow run in a part's share as SIMPLE runs it, on the toy's CPU route (mode=cpu) or with the GPU (mode=gpu), timed and written as a benchmark record; mode=agree compares the two
! mlxf_test_exec test=bench_workflow suite=<workflow> mode=cpu|gpu [nparts=1] [part=1] [nthr=1] [go=<file>]
! [size=bench|small] [passes=9] [profile=parts] [plan=estimate|measure] | mode=agree [nthr=] [size=small] [plan=]. A
! part makes its data, runs a warm pass, waits for the go file, runs the timed passes, then one profile pass in which
! each stage ends evaluated (with profile=parts one more after it, which times the parts inside the stages of pcg,
! reproject and hybrid), and appends its record to BENCH/WORKFLOW_<NAME>_<MODE>_BENCH_PART<p>.txt and its row to
! ./bench_workflow.tsv (scripts/run_parts.sh reads it). mode=cpu makes no MLX array; its record's MLX peak must be 0.
! A key the mode does not read stops the program. The workflow match has twelve 2D sizes besides, size=<box><l|h>
! <classes> (88l100 ... 128h500), in both modes and under mode=agree. pcg, reproject and pose take plan=: the host
! route plans its padded cubes' transforms by FFTW's estimate (the default) or by measurement, before the passes.
! match at size=bench takes refine=none|map|map_device|map_rows|joint_rows: SIMPLE's map path after the dense fill
! (none, the default, runs none of it); map runs the maps on the host route, map_device (mode=gpu) on the device,
! map_rows (mode=gpu) screens by the device's rows of shifted particles, joint_rows (mode=gpu) searches on the device
! too, by its patches of shifted references; hybrid none or map. Under a map path match takes
! screen=window|disk: every particle on the window (the default) or, at a first centring, on the disk.
module mlxf_bench_workflow
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
!$ use omp_lib,                  only: omp_get_num_procs
use mlxf,                        only: mlx_peak_memory, mlx_reset_peak_memory, mlx_cache_memory, mlx_runtime_version
use mlxf_test_defs,              only: FFTW_MISSING, WORKFLOW_SIZES, WORKFLOW_MATCH_FORMS, HYBRID_PCG_ITERS, &
                                       WORKFLOW_MATCH_REFINE_NWORK, WORKFLOW_MATCH_DISK_NWORK, workflow_size, &
                                       parameters, cartft_pose_batch, oris, polar_cont_fixture, polar_cont_solve_batch, &
                                       hybrid_fixture
use mlxf_toy_polarft_calc,       only: polarft_calc
use mlxf_toy_projector,          only: projector
use mlxf_toy_eul_prob_tab,       only: eul_prob_tab
use mlxf_toy_cartft_calc,        only: cartft_calc
use mlxf_toy_cartft_pose_opt,    only: cartft_pose_opt
use mlxf_toy_reconstructor,      only: reconstructor
use mlxf_toy_pftc_shsrch_grad,   only: pftc_shsrch_grad
use mlxf_toy_polarft_cont_calc,  only: polarft_cont_calc
use mlxf_toy_strategy3D_matcher, only: strategy3D_batch
use mlxf_toy_hybrid_cycle,       only: hybrid_cycle
use mlxf_test_fftw,              only: fftw_available, fftw_threads_library, fftw_version_text
use mlxf_test_bench_io,          only: bench_record
use mlxf_test_utils,             only: assert_true, wait_for_go_file
implicit none
private

public :: run_bench_workflow

character(len=*), parameter :: SUITES(9) = [character(len=12) :: 'null', 'match', 'reproject', 'pose', 'pcg', 'shift', &
    &'joint', 'view', 'hybrid']

! the modes; the connected chain's (suite hybrid) are cpu, hybrid (the GPU's stages with the host's insertion) and agree
character(len=*), parameter :: MODES(4)  = [character(len=8) :: 'cpu', 'gpu', 'agree', 'hybrid']
! the planner of the host route's padded cubes (plan=): FFTW's estimate, the default, or its measurement
character(len=*), parameter :: PLANS(2)  = [character(len=8) :: 'estimate', 'measure']
! the passes after the warm one, the slowest dropped before the median, and a pass so long that three are run
integer,          parameter :: NPASS     = 9
integer,          parameter :: NDROP     = 3
real(real64),     parameter :: LONG_PASS = 60._real64
integer,          parameter :: NLONG     = 3

! one part's setting: the workflow, its mode and size, the split, the passes, the go file, and the part's share of
! the work (lo..hi of the size's nwork, every part all of it for a workflow that does not split); match's form of a
! row (form=, dense by default; l_form when the key is given) and its share of the bank kept in percent (keep=, 0
! when the form keeps every class); the planner of the host route's padded cubes (plan=, '' for a workflow without
! one) and whether it measures; match's map path (refine=: none, map with the maps on the host route, map_device
! with them on the device)
type :: workflow_cfg
    character(len=:), allocatable :: name, mode, size, go
    character(len=:), allocatable :: form
    character(len=:), allocatable :: plan
    character(len=:), allocatable :: refine
    character(len=:), allocatable :: screen
    type(workflow_size)           :: ws
    integer                       :: nparts = 1
    integer                       :: part   = 1
    integer                       :: nthr   = 1
    integer                       :: passes = NPASS
    integer                       :: lo     = 1
    integer                       :: hi     = 0
    logical                       :: l_gpu  = .false.
    logical                       :: l_agree = .false.
    logical                       :: l_parts = .false.
    logical                       :: l_form  = .false.
    integer                       :: keep    = 0
    logical                       :: l_measure = .false.
    ! the connected chain's: its PCG iterations (pcg_iters=), and the parts' phase (phase=parts: a part's share of
    ! the particles through reference preparation, matching, pose and insertion, no PCG) or the chain (phase=chain)
    integer                       :: pcg_iters = 0
    logical                       :: l_phase_parts = .false.
end type workflow_cfg

! a part's row of ./bench_workflow.tsv: the work's unit and amount, the best and the median pass, MLX's peak and cache
type :: part_row
    character(len=:), allocatable :: unit
    real(real64)                  :: work   = 0._real64
    real(real64)                  :: best   = 0._real64
    real(real64)                  :: median = 0._real64
    real(real64)                  :: peak   = 0._real64
    real(real64)                  :: cache  = 0._real64
    integer                       :: passes = 0
end type part_row

! a workflow: its data made once (prepare), then a pass as its stages in order, settle making the work done so far
! complete (the device evaluated), its output for the agreement of the modes, and its record's lines; msg holds the
! first refusal a stage met (a stage cannot return one); plan_s the seconds the host route's padded cubes took to
! plan, outside the passes
type, abstract :: workflow
    character(len=:), allocatable :: msg
    real(real64)                  :: plan_s = 0._real64

contains

    procedure(wf_prepare),    deferred :: prepare
    procedure(wf_nstages),    deferred :: nstages
    procedure(wf_stage_name), deferred :: stage_name
    procedure(wf_stage),      deferred :: stage
    procedure(wf_settle),     deferred :: settle
    procedure(wf_units),      deferred :: units
    procedure(wf_context),    deferred :: context
    procedure(wf_agree),      deferred :: agree
    procedure(wf_kill),       deferred :: kill
    procedure                          :: set_parts => workflow_parts
    procedure                          :: part_rows => workflow_part_rows
end type workflow

abstract interface
    subroutine wf_prepare( self, cfg, msg )
        import :: workflow, workflow_cfg
        class(workflow),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine wf_prepare

    pure integer function wf_nstages( self )
        import :: workflow
        class(workflow), intent(in) :: self
    end function wf_nstages

    function wf_stage_name( self, k ) result(s)
        import :: workflow
        class(workflow), intent(in) :: self
        integer,         intent(in) :: k
        character(len=:), allocatable :: s
    end function wf_stage_name

    subroutine wf_stage( self, cfg, k )
        import :: workflow, workflow_cfg
        class(workflow),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
    end subroutine wf_stage

    subroutine wf_settle( self, cfg )
        import :: workflow, workflow_cfg
        class(workflow),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine wf_settle

    ! the part's work in its unit (the rate's numerator) and the unit's name
    subroutine wf_units( self, cfg, n, unit )
        import :: workflow, workflow_cfg, real64
        class(workflow),               intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine wf_units

    subroutine wf_context( self, cfg, rec )
        import :: workflow, workflow_cfg, bench_record
        class(workflow),    intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
    end subroutine wf_context

    ! the CPU route's output (self) against the GPU route's (other): msg empty when they agree as the workflow promises
    subroutine wf_agree( self, other, msg )
        import :: workflow
        class(workflow),               intent(in)  :: self, other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine wf_agree

    subroutine wf_kill( self )
        import :: workflow
        class(workflow), intent(inout) :: self
    end subroutine wf_kill
end interface

! the dense table of a part's particles, as SIMPLE's strategy fills it: per pass the particles set and memoized
! (memoize_ptcls), the table filled (fill_tab, the posterior draws), the entries read and each particle's best
! pair taken (assign); the references (both halves, memoized once) are every part's, the particles are split.
! At a 2D size the row has a form (form, its prefix's length bound from keep=, keep): the keyed prefix's classes of each particle
! (kept, bound x particles), the pair list's entries (pdists, pirots), the classic batch (bat) and its solutions
! (os, every particle's previous class prev), and under the agreement the dense entries before a mask (ddists,
! dirots) and the device's table of the reductions (tscores, tirots). Under a map path (refine) the searches' host
! calculator (psrch: the fill's own in mode=cpu) and the maps' (pmaps), each particle's prior width and planted shift,
! and the last pass's map path: the maps' stage seconds, the searches' seconds and scans, the maps, searches and
! refined entries counted; l_map_parts when the device's map stages are timed apart
type, extends(workflow) :: wf_match
    type(parameters)                :: params
    type(polarft_calc), pointer     :: pftc => null()
    type(polarft_calc), pointer     :: psrch => null()
    type(polarft_calc), pointer     :: pmaps => null()
    type(eul_prob_tab)              :: tab
    type(strategy3D_batch)          :: bat
    type(oris)                      :: os
    character(len=:),   allocatable :: form
    integer                         :: bound = 0
    integer                         :: keep  = 0
    integer,            allocatable :: pids(:), order(:), irots(:,:), best(:)
    integer,            allocatable :: prev(:), kept(:,:), pirots(:,:), dirots(:,:), tirots(:,:)
    complex(real32),    allocatable :: x(:,:,:)
    real(real32),       allocatable :: ctf(:,:,:), dists(:,:), rows(:,:,:), temps(:)
    real(real32),       allocatable :: pdists(:,:), ddists(:,:), tscores(:,:)
    real(real64),       allocatable :: w(:,:)
    character(len=:),   allocatable :: refine
    character(len=:),   allocatable :: screen
    real(real32),       allocatable :: shsig(:), plant(:,:)
    real(real64)                    :: map_s(4)    = 0._real64
    real(real64)                    :: srch_s(3)   = 0._real64
    integer(int64)                  :: nmaps       = 0_int64
    integer(int64)                  :: nsrch       = 0_int64
    integer(int64)                  :: scans(2)    = 0_int64
    integer                         :: nrefined    = 0
    logical                         :: l_map_parts = .false.

contains

    procedure :: prepare    => match_prepare
    procedure :: nstages    => match_nstages
    procedure :: stage_name => match_stage_name
    procedure :: stage      => match_stage
    procedure :: settle     => match_settle
    procedure :: units      => match_units
    procedure :: context    => match_context
    procedure :: agree      => match_agree
    procedure :: kill       => match_kill
    procedure :: set_parts  => match_parts
    procedure :: part_rows  => match_part_rows
end type wf_match

! the reprojection of one state's two half volumes into the calculator's reference bank, as SIMPLE prepares its
! references: per half the volume padded and transformed (pad_fft), the cube expanded (expand_cmat), the bank
! projected into the calculator (vol_pad2ref_pfts_opt), then memoize_refs; every part does all of it. The GPU's
! gather form and tile; for the agreement of the modes the projected sections (angle, shell, direction, half) and,
! from the host route, every sample in double precision, its scale and whether it lies near a tie of the rounding
type, extends(workflow) :: wf_reproject
    type(parameters)                :: params
    type(polarft_calc), allocatable :: pftc
    type(projector)                 :: vol, vol_pad
    integer                         :: form = 0
    integer                         :: tile = 0
    real(real32),       allocatable :: vols(:,:,:,:), eul(:,:,:)
    complex(real32),    allocatable :: refs(:,:,:,:)
    real(real64),       allocatable :: scale(:,:,:,:)
    complex(real64),    allocatable :: yo(:,:,:,:)
    logical,            allocatable :: tie(:,:,:)

contains

    procedure :: prepare    => reproject_prepare
    procedure :: nstages    => reproject_nstages
    procedure :: stage_name => reproject_stage_name
    procedure :: stage      => reproject_stage
    procedure :: settle     => reproject_settle
    procedure :: units      => reproject_units
    procedure :: context    => reproject_context
    procedure :: agree      => reproject_agree
    procedure :: kill       => reproject_kill
    procedure :: set_parts  => reproject_parts
    procedure :: part_rows  => reproject_part_rows
end type wf_reproject

! the refinement of the poses of a part's batches against one state's two references, as SIMPLE's Cartesian
! alignment runs it: the calculator and its optimizer; the volume, the CTF and the pool of particles made once
! (per particle its half, observation, planted pose and start); the particles of a batch, the evaluation's form on
! the GPU, the last pass's transactions, accepted transactions and evaluations; for the agreement of the modes the
! batches as they returned
type, extends(workflow) :: wf_pose
    type(cartft_calc),       allocatable :: calc
    type(cartft_pose_opt)                :: opt
    real(real32),            allocatable :: vol(:,:,:), ctf(:,:)
    integer,                 allocatable :: half(:)
    complex(real32),         allocatable :: obs(:,:,:)
    real(real64),            allocatable :: rot0(:,:,:), shift0(:,:), rot(:,:,:), shift(:,:)
    type(cartft_pose_batch), allocatable :: keep(:)
    integer                              :: batch     = 0
    integer                              :: form      = 0
    integer                              :: ntrans    = 0
    integer                              :: naccepted = 0
    integer                              :: nevals    = 0

contains

    procedure :: prepare    => pose_prepare
    procedure :: nstages    => pose_nstages
    procedure :: stage_name => pose_stage_name
    procedure :: stage      => pose_stage
    procedure :: settle     => pose_settle
    procedure :: units      => pose_units
    procedure :: context    => pose_context
    procedure :: agree      => pose_agree
    procedure :: kill       => pose_kill
end type wf_pose

! the polar continuous solves of a part's particles, as SIMPLE's refinements run them: per particle ten candidate
! shift solves at the grid rotations about the planted one (shift), the committed pose's joint solve (joint) or three
! view solves on three drawn references (view); the fixture's pool of particles recycled over the part's share, the
! solves called in batches, on the host route one solve a thread to its end or on the device in lockstep rounds.
! The calculators and the search are made once; for the agreement of the modes the results of the pass (the solves'
! scores, shifts, rotations and tilts, and whether each improved) are kept
type, extends(workflow) :: wf_solve
    type(polar_cont_fixture)             :: fx
    type(polarft_calc),     allocatable  :: pftc
    type(cartft_calc),      allocatable  :: cftc
    type(polarft_cont_calc), allocatable :: cont
    type(pftc_shsrch_grad)               :: obj
    type(polar_cont_solve_batch)         :: keep
    integer                              :: solve     = 0
    integer                              :: per       = 1
    integer                              :: batch     = 0
    integer                              :: nsolves   = 0
    integer                              :: nimproved = 0
    integer                              :: nevals    = 0
    logical                              :: fused     = .false.

contains

    procedure :: prepare    => solve_prepare
    procedure :: nstages    => solve_nstages
    procedure :: stage_name => solve_stage_name
    procedure :: stage      => solve_stage
    procedure :: settle     => solve_settle
    procedure :: units      => solve_units
    procedure :: context    => solve_context
    procedure :: agree      => solve_agree
    procedure :: kill       => solve_kill
end type wf_solve

! the PCG reconstruction of one state's half maps from their raw accumulators, as SIMPLE's master assembles and
! solves them, in one process with all the threads: per half map set_raw_accum, end_accum, then the solve from
! zero at two and at five iterations (production's counts). The two reconstructors (even, odd) with their support
! and ridge are made once; b and d are the halves' accumulators; nwork the half maps of a pass; of the last half map
! of each parity, per solve, the iterations run and the last relative residual, and for the agreement of the modes
! the shipped maps (box, box, box, parity, solve), the maps of a parity made again in the pass (nrepeat) and those
! of them that were not the bits of the one before (ndiffer)
type, extends(workflow) :: wf_pcg
    type(reconstructor), allocatable :: recs(:)
    complex(real32),     allocatable :: b(:,:,:,:)
    real(real32),        allocatable :: d(:,:,:,:), x(:,:,:,:,:)
    integer      :: niters(2, 2) = 0
    real(real32) :: resid(2, 2)  = 0._real32
    integer      :: nwork        = 0
    integer      :: nrepeat      = 0
    integer      :: ndiffer      = 0

contains

    procedure :: prepare    => pcg_prepare
    procedure :: nstages    => pcg_nstages
    procedure :: stage_name => pcg_stage_name
    procedure :: stage      => pcg_stage
    procedure :: settle     => pcg_settle
    procedure :: units      => pcg_units
    procedure :: context    => pcg_context
    procedure :: agree      => pcg_agree
    procedure :: kill       => pcg_kill
    procedure :: set_parts  => pcg_parts
    procedure :: part_rows  => pcg_part_rows
end type wf_pcg

! the connected chain (mlxf_toy_hybrid_cycle) on the common fixture: two iterations a pass, the second on the first's
! maps, each of reference preparation, matching, pose, insertion and the PCG, the pass starting from the fixture's
! maps; or the parts' phase (one iteration's first four stages on the part's share). The fixture (its particles
! never copied), the chain, and for the agreement its plain composition; the last pass's iterations' seconds
type, extends(workflow) :: wf_hybrid
    type(hybrid_fixture), pointer :: fx => null()
    type(hybrid_cycle)            :: hc, hp
    real(real64)                  :: tit(2) = 0._real64
    real(real64)                  :: t0     = 0._real64
    logical                       :: l_parts = .false.

contains

    procedure :: prepare    => hybrid_prepare
    procedure :: nstages    => hybrid_nstages
    procedure :: stage_name => hybrid_stage_name
    procedure :: stage      => hybrid_stage
    procedure :: settle     => hybrid_settle
    procedure :: units      => hybrid_units
    procedure :: context    => hybrid_context
    procedure :: agree      => hybrid_agree
    procedure :: kill       => hybrid_kill
    procedure :: set_parts  => hybrid_parts
    procedure :: part_rows  => hybrid_part_rows
end type wf_hybrid

! the null workflow: a fixed amount of host arithmetic, the same in both modes (blocks of a chaotic map, one block
! per iteration of the team's loop), then the checksum of the blocks; the blocks are split among the parts
type, extends(workflow) :: wf_null
    real(real64), allocatable :: out(:)
    real(real64)              :: checksum = 0._real64

contains

    procedure :: prepare    => null_prepare
    procedure :: nstages    => null_nstages
    procedure :: stage_name => null_stage_name
    procedure :: stage      => null_stage
    procedure :: settle     => null_settle
    procedure :: units      => null_units
    procedure :: context    => null_context
    procedure :: agree      => null_agree
    procedure :: kill       => null_kill
end type wf_null

interface
    module subroutine null_prepare( self, cfg, msg )
        class(wf_null),                intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine null_prepare

    pure module integer function null_nstages( self )
        class(wf_null), intent(in) :: self
    end function null_nstages

    module function null_stage_name( self, k ) result(s)
        class(wf_null), intent(in) :: self
        integer,        intent(in) :: k
        character(len=:), allocatable :: s
    end function null_stage_name

    module subroutine null_stage( self, cfg, k )
        class(wf_null),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
    end subroutine null_stage

    module subroutine null_settle( self, cfg )
        class(wf_null),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine null_settle

    module subroutine null_units( self, cfg, n, unit )
        class(wf_null),                intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine null_units

    module subroutine null_context( self, cfg, rec )
        class(wf_null),     intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
    end subroutine null_context

    module subroutine null_agree( self, other, msg )
        class(wf_null),                intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine null_agree

    module subroutine null_kill( self )
        class(wf_null), intent(inout) :: self
    end subroutine null_kill

    module subroutine match_prepare( self, cfg, msg )
        class(wf_match),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine match_prepare

    pure module integer function match_nstages( self )
        class(wf_match), intent(in) :: self
    end function match_nstages

    module function match_stage_name( self, k ) result(s)
        class(wf_match), intent(in) :: self
        integer,         intent(in) :: k
        character(len=:), allocatable :: s
    end function match_stage_name

    module subroutine match_stage( self, cfg, k )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
    end subroutine match_stage

    module subroutine match_settle( self, cfg )
        class(wf_match),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine match_settle

    module subroutine match_units( self, cfg, n, unit )
        class(wf_match),               intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine match_units

    module subroutine match_context( self, cfg, rec )
        class(wf_match),    intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
    end subroutine match_context

    module subroutine match_agree( self, other, msg )
        class(wf_match),               intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine match_agree

    module subroutine match_kill( self )
        class(wf_match), intent(inout) :: self
    end subroutine match_kill

    ! the device's map stages timed apart under refine=map_device, and their rows
    module subroutine match_parts( self, l_on )
        class(wf_match), intent(inout) :: self
        logical,         intent(in)    :: l_on
    end subroutine match_parts

    module subroutine match_part_rows( self, ts, rec )
        class(wf_match),    intent(in)    :: self
        real(real64),       intent(in)    :: ts(:)
        type(bench_record), intent(inout) :: rec
    end subroutine match_part_rows

    module subroutine reproject_prepare( self, cfg, msg )
        class(wf_reproject),           intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine reproject_prepare

    pure module integer function reproject_nstages( self )
        class(wf_reproject), intent(in) :: self
    end function reproject_nstages

    module function reproject_stage_name( self, k ) result(s)
        class(wf_reproject), intent(in) :: self
        integer,             intent(in) :: k
        character(len=:), allocatable :: s
    end function reproject_stage_name

    module subroutine reproject_stage( self, cfg, k )
        class(wf_reproject), intent(inout) :: self
        type(workflow_cfg),  intent(in)    :: cfg
        integer,             intent(in)    :: k
    end subroutine reproject_stage

    module subroutine reproject_settle( self, cfg )
        class(wf_reproject), intent(inout) :: self
        type(workflow_cfg),  intent(in)    :: cfg
    end subroutine reproject_settle

    module subroutine reproject_units( self, cfg, n, unit )
        class(wf_reproject),           intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine reproject_units

    module subroutine reproject_context( self, cfg, rec )
        class(wf_reproject), intent(in)    :: self
        type(workflow_cfg),  intent(in)    :: cfg
        type(bench_record),  intent(inout) :: rec
    end subroutine reproject_context

    module subroutine reproject_agree( self, other, msg )
        class(wf_reproject),           intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine reproject_agree

    module subroutine reproject_kill( self )
        class(wf_reproject), intent(inout) :: self
    end subroutine reproject_kill

    ! the profile of the references' preparation in its parts on or off, and its rows
    module subroutine reproject_parts( self, l_on )
        class(wf_reproject), intent(inout) :: self
        logical,             intent(in)    :: l_on
    end subroutine reproject_parts

    module subroutine reproject_part_rows( self, ts, rec )
        class(wf_reproject), intent(in)    :: self
        real(real64),        intent(in)    :: ts(:)
        type(bench_record),  intent(inout) :: rec
    end subroutine reproject_part_rows

    ! a volume in a box of side n: seeded blobs inside a sphere plus the noise of half h inside it
    module function blob_volume( n, seed, h ) result(v)
        integer, intent(in) :: n, seed, h
        real(real32), allocatable :: v(:,:,:)
    end function blob_volume

    module subroutine pose_prepare( self, cfg, msg )
        class(wf_pose),                intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine pose_prepare

    pure module integer function pose_nstages( self )
        class(wf_pose), intent(in) :: self
    end function pose_nstages

    module function pose_stage_name( self, k ) result(s)
        class(wf_pose), intent(in) :: self
        integer,        intent(in) :: k
        character(len=:), allocatable :: s
    end function pose_stage_name

    module subroutine pose_stage( self, cfg, k )
        class(wf_pose),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
    end subroutine pose_stage

    module subroutine pose_settle( self, cfg )
        class(wf_pose),     intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine pose_settle

    module subroutine pose_units( self, cfg, n, unit )
        class(wf_pose),                intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine pose_units

    module subroutine pose_context( self, cfg, rec )
        class(wf_pose),     intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
    end subroutine pose_context

    module subroutine pose_agree( self, other, msg )
        class(wf_pose),                intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine pose_agree

    module subroutine pose_kill( self )
        class(wf_pose), intent(inout) :: self
    end subroutine pose_kill

    module subroutine solve_prepare( self, cfg, msg )
        class(wf_solve),               intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine solve_prepare

    pure module integer function solve_nstages( self )
        class(wf_solve), intent(in) :: self
    end function solve_nstages

    module function solve_stage_name( self, k ) result(s)
        class(wf_solve), intent(in) :: self
        integer,         intent(in) :: k
        character(len=:), allocatable :: s
    end function solve_stage_name

    module subroutine solve_stage( self, cfg, k )
        class(wf_solve),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
    end subroutine solve_stage

    module subroutine solve_settle( self, cfg )
        class(wf_solve),    intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine solve_settle

    module subroutine solve_units( self, cfg, n, unit )
        class(wf_solve),               intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine solve_units

    module subroutine solve_context( self, cfg, rec )
        class(wf_solve),    intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
    end subroutine solve_context

    module subroutine solve_agree( self, other, msg )
        class(wf_solve),               intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine solve_agree

    module subroutine solve_kill( self )
        class(wf_solve), intent(inout) :: self
    end subroutine solve_kill

    module subroutine pcg_prepare( self, cfg, msg )
        class(wf_pcg),                 intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine pcg_prepare

    pure module integer function pcg_nstages( self )
        class(wf_pcg), intent(in) :: self
    end function pcg_nstages

    module function pcg_stage_name( self, k ) result(s)
        class(wf_pcg), intent(in) :: self
        integer,       intent(in) :: k
        character(len=:), allocatable :: s
    end function pcg_stage_name

    module subroutine pcg_stage( self, cfg, k )
        class(wf_pcg),      intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
    end subroutine pcg_stage

    module subroutine pcg_settle( self, cfg )
        class(wf_pcg),      intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine pcg_settle

    module subroutine pcg_units( self, cfg, n, unit )
        class(wf_pcg),                 intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine pcg_units

    module subroutine pcg_context( self, cfg, rec )
        class(wf_pcg),      intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
    end subroutine pcg_context

    module subroutine pcg_agree( self, other, msg )
        class(wf_pcg),                 intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine pcg_agree

    module subroutine pcg_kill( self )
        class(wf_pcg), intent(inout) :: self
    end subroutine pcg_kill

    ! the profile of end_accum in its parts on or off, and its rows
    module subroutine pcg_parts( self, l_on )
        class(wf_pcg), intent(inout) :: self
        logical,       intent(in)    :: l_on
    end subroutine pcg_parts

    module subroutine pcg_part_rows( self, ts, rec )
        class(wf_pcg),      intent(in)    :: self
        real(real64),       intent(in)    :: ts(:)
        type(bench_record), intent(inout) :: rec
    end subroutine pcg_part_rows

    module subroutine hybrid_prepare( self, cfg, msg )
        class(wf_hybrid),              intent(inout) :: self
        type(workflow_cfg),            intent(in)    :: cfg
        character(len=:), allocatable, intent(out)   :: msg
    end subroutine hybrid_prepare

    pure module integer function hybrid_nstages( self )
        class(wf_hybrid), intent(in) :: self
    end function hybrid_nstages

    module function hybrid_stage_name( self, k ) result(s)
        class(wf_hybrid), intent(in) :: self
        integer,          intent(in) :: k
        character(len=:), allocatable :: s
    end function hybrid_stage_name

    module subroutine hybrid_stage( self, cfg, k )
        class(wf_hybrid),   intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
        integer,            intent(in)    :: k
    end subroutine hybrid_stage

    module subroutine hybrid_settle( self, cfg )
        class(wf_hybrid),   intent(inout) :: self
        type(workflow_cfg), intent(in)    :: cfg
    end subroutine hybrid_settle

    module subroutine hybrid_units( self, cfg, n, unit )
        class(wf_hybrid),              intent(in)  :: self
        type(workflow_cfg),            intent(in)  :: cfg
        real(real64),                  intent(out) :: n
        character(len=:), allocatable, intent(out) :: unit
    end subroutine hybrid_units

    module subroutine hybrid_context( self, cfg, rec )
        class(wf_hybrid),   intent(in)    :: self
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
    end subroutine hybrid_context

    module subroutine hybrid_agree( self, other, msg )
        class(wf_hybrid),              intent(in)  :: self
        class(workflow),               intent(in)  :: other
        character(len=:), allocatable, intent(out) :: msg
    end subroutine hybrid_agree

    module subroutine hybrid_kill( self )
        class(wf_hybrid), intent(inout) :: self
    end subroutine hybrid_kill

    ! the profile of the PCG's assembly and of the references' preparation in their parts on or off, and its rows
    module subroutine hybrid_parts( self, l_on )
        class(wf_hybrid), intent(inout) :: self
        logical,          intent(in)    :: l_on
    end subroutine hybrid_parts

    module subroutine hybrid_part_rows( self, ts, rec )
        class(wf_hybrid),   intent(in)    :: self
        real(real64),       intent(in)    :: ts(:)
        type(bench_record), intent(inout) :: rec
    end subroutine hybrid_part_rows
end interface

contains

    subroutine run_bench_workflow( suite, found )
        character(len=*), intent(in)  :: suite
        logical,          intent(out) :: found
        type(workflow_cfg) :: cfg
        found = any(SUITES == suite)
        if( .not. found ) return
        cfg = read_cfg(suite)
        if( cfg%mode == 'agree' )then
            call run_agree(cfg)
        else
            call run_mode(cfg)
        endif
    end subroutine run_bench_workflow

    ! a new workflow object of the suite
    subroutine make_workflow( name, wf )
        character(len=*),             intent(in)  :: name
        class(workflow), allocatable, intent(out) :: wf
        select case( name )
            case( 'null' )
                allocate(wf_null :: wf)
            case( 'match' )
                allocate(wf_match :: wf)
            case( 'reproject' )
                allocate(wf_reproject :: wf)
            case( 'pose' )
                allocate(wf_pose :: wf)
            case( 'pcg' )
                allocate(wf_pcg :: wf)
            case( 'shift', 'joint', 'view' )
                allocate(wf_solve :: wf)
            case( 'hybrid' )
                allocate(wf_hybrid :: wf)
            case default
                write(*,'(a)') 'bench_workflow: no workflow '//name
                error stop 2
        end select
    end subroutine make_workflow

    ! whether the CPU route of the workflow needs the host transform
    pure logical function needs_fftw( name )
        character(len=*), intent(in) :: name
        needs_fftw = name == 'match' .or. name == 'reproject' .or. name == 'pose' .or. name == 'pcg' .or. name == 'shift' .or. &
                     &name == 'joint' .or. name == 'view' .or. name == 'hybrid'
    end function needs_fftw

    ! whether the parts share the workflow's work out (every part of the others does all of it: the references of
    ! reproject; the batches of pose, a part's own, of particles no other part takes; the half maps of pcg, which
    ! is one process's step)
    pure logical function splits_work( name )
        character(len=*), intent(in) :: name
        splits_work = name /= 'reproject' .and. name /= 'pose' .and. name /= 'pcg'
    end function splits_work

    ! ---- the setting -------------------------------------------------------------------------------------------

    function read_cfg( suite ) result(cfg)
        character(len=*), intent(in) :: suite
        type(workflow_cfg) :: cfg
        integer            :: k
        cfg%name = trim(suite)
        cfg%mode = arg_str('mode', '')
        if( .not. any(MODES == cfg%mode) )then
            write(*,'(a)') 'bench_workflow: mode= is cpu, gpu or agree (suite=hybrid: cpu, hybrid or agree)'
            error stop 2
        endif
        if( suite == 'hybrid' .and. cfg%mode == 'gpu' )then
            write(*,'(a)') 'bench_workflow: refused: suite=hybrid''s modes are cpu, hybrid (the GPU''s stages with '// &
                &'the host''s insertion) and agree'
            error stop 2
        endif
        if( suite /= 'hybrid' .and. cfg%mode == 'hybrid' )then
            write(*,'(a)') 'bench_workflow: refused: mode=hybrid is a mode of suite=hybrid only'
            error stop 2
        endif
        if( cfg%mode == 'agree' )then
            call check_keys(' mode nthr size form keep plan pcg_iters insert ')
            cfg%size = arg_str('size', 'small')
        else
            call check_keys(' mode nparts part nthr go size passes profile form keep plan pcg_iters insert phase '// &
                &'refine screen ')
            cfg%size = arg_str('size', 'bench')
            select case( arg_str('profile', '') )
                case( '' )
                case( 'parts' )
                    cfg%l_parts = .true.
                case default
                    write(*,'(a)') 'bench_workflow: profile= is parts'
                    error stop 2
            end select
        endif
        cfg%nparts = arg_int('nparts', 1)
        cfg%part   = arg_int('part', 1)
        cfg%nthr   = arg_int('nthr', 1)
        cfg%passes = arg_int('passes', NPASS)
        cfg%go     = arg_str('go', '')
        cfg%l_gpu  = cfg%mode == 'gpu' .or. cfg%mode == 'hybrid'
        if( cfg%nparts < 1 .or. cfg%part < 1 .or. cfg%part > cfg%nparts .or. cfg%nthr < 1 .or. cfg%passes < 1 )then
            write(*,'(a)') 'bench_workflow: nparts, nthr and passes are positive and part is 1..nparts'
            error stop 2
        endif
        k = size_index(suite, cfg%size)
        if( k == 0 )then
            write(*,'(a)') 'bench_workflow: suite='//suite//' has no size '//cfg%size//' (size=bench or small; '// &
                &'match also <box><l|h><classes>, box 88 or 128, classes 100, 200 or 500)'
            error stop 2
        endif
        cfg%ws = WORKFLOW_SIZES(k)
        call read_form(cfg)
        call read_plan(cfg)
        call read_chain(cfg)
        call read_refine(cfg)
        ! the part's share of the work: contiguous, the first parts one larger where it does not divide
        cfg%lo = (cfg%part - 1) * cfg%ws%nwork / cfg%nparts + 1
        cfg%hi = cfg%part * cfg%ws%nwork / cfg%nparts
        if( .not. splits_work(suite) )then
            cfg%lo = 1
            cfg%hi = cfg%ws%nwork
        endif
    end function read_cfg

    ! match's form= and keep=: a form of WORKFLOW_MATCH_FORMS (dense by default), keep= (1..100, percent of the
    ! bank) required by prefix and pairs and refused by the others, a form other than dense at a 2D size only; a
    ! refusal stops with its reason, a benchmark's usage error
    subroutine read_form( cfg )
        type(workflow_cfg), intent(inout) :: cfg
        character(len=:), allocatable :: why
        logical                       :: l_keep, l_solve
        cfg%l_form = arg_given('form')
        l_keep     = arg_given('keep')
        cfg%form   = arg_str('form', 'dense')
        cfg%keep   = arg_int('keep', 0)
        why        = ''
        l_solve    = cfg%name == 'shift' .or. cfg%name == 'joint' .or. cfg%name == 'view'
        if( l_solve )then
            if( .not. cfg%l_form ) cfg%form = 'graph'
            if( l_keep )then
                why = 'keep= is a key of the workflow match'
            else if( cfg%form /= 'graph' .and. cfg%form /= 'fused' )then
                why = 'form= of the polar solves is graph or fused'
            else if( cfg%form == 'fused' .and. cfg%name == 'joint' )then
                why = 'form=fused is a form of the shift and view solves'
            endif
        else if( (cfg%l_form .or. l_keep) .and. cfg%name /= 'match' )then
            why = 'form= and keep= are keys of the workflow match'
        else if( .not. any(WORKFLOW_MATCH_FORMS == cfg%form) )then
            why = 'form= is dense, prefix, pairs, greedy or shc'
        else if( cfg%form /= 'dense' .and. cfg%ws%rtile == 0 )then
            why = 'form='//cfg%form//' runs at a 2D size only (size='//cfg%size//' is not one)'
        else if( (cfg%form == 'prefix' .or. cfg%form == 'pairs') .and. .not. l_keep )then
            why = 'form='//cfg%form//' needs keep= (the percent of the bank a particle keeps)'
        else if( cfg%form /= 'prefix' .and. cfg%form /= 'pairs' .and. l_keep )then
            why = 'form='//cfg%form//' keeps every class and does not read keep='
        else if( l_keep .and. (cfg%keep < 1 .or. cfg%keep > 100) )then
            why = 'keep= is a percent of the bank, 1 to 100'
        endif
        if( len(why) == 0 ) return
        write(*,'(a)') 'bench_workflow: refused: '//why
        error stop 2
    end subroutine read_form

    ! plan=: estimate (the default) or measure, read by the workflows that own a padded cube's transform and refused
    ! with its reason by the others
    subroutine read_plan( cfg )
        type(workflow_cfg), intent(inout) :: cfg
        cfg%plan = ''
        if( .not. plans_cubes(cfg%name) )then
            if( arg_given('plan') )then
                write(*,'(a)') 'bench_workflow: refused: plan= is a key of the workflows that transform a padded '// &
                    &'cube on the host (pcg, reproject, pose, hybrid): '//cfg%name//' plans no cube'
                error stop 2
            endif
            return
        endif
        cfg%plan = arg_str('plan', 'estimate')
        if( .not. any(PLANS == cfg%plan) )then
            write(*,'(a)') 'bench_workflow: refused: plan= is estimate or measure'
            error stop 2
        endif
        cfg%l_measure = cfg%plan == 'measure'
    end subroutine read_plan

    ! refine=: none (the default), map, map_device, map_rows or joint_rows; a key of match (at size=bench with form=dense, its
    ! particles then WORKFLOW_MATCH_REFINE_NWORK in all, map_device, map_rows and joint_rows with the GPU only) and of the chain
    ! (none or map). screen=: window (the default) or disk, a key of match under a map path: the disk case has
    ! WORKFLOW_MATCH_DISK_NWORK particles in all
    subroutine read_refine( cfg )
        type(workflow_cfg), intent(inout) :: cfg
        character(len=:), allocatable :: why
        why        = ''
        cfg%refine = arg_str('refine', 'none')
        if( arg_given('refine') .and. cfg%name /= 'match' .and. cfg%name /= 'hybrid' )then
            why = 'refine= is a key of the workflow match and of the chain (hybrid)'
        else if( cfg%refine /= 'none' .and. cfg%refine /= 'map' .and. cfg%refine /= 'map_device' .and. &
            &cfg%refine /= 'map_rows' .and. cfg%refine /= 'joint_rows' )then
            why = 'refine= is none, map (the maps on the host route), map_device (the maps on the device), map_rows '// &
                &'(the screen by the device''s rows of shifted particles) or joint_rows (the searches on the device too)'
        else if( cfg%refine /= 'none' .and. cfg%name == 'match' .and. (cfg%size /= 'bench' .or. cfg%form /= 'dense') )then
            why = 'refine='//cfg%refine//' of match runs at size=bench with form=dense'
        else if( cfg%refine == 'map_device' .and. .not. cfg%l_gpu )then
            why = 'refine=map_device reads the maps on the device: mode=gpu'
        else if( cfg%refine == 'map_device' .and. cfg%name == 'hybrid' )then
            why = 'refine=map_device: the chain''s device reference route makes no host memos, which the device''s '// &
                &'maps read (refine=map runs its maps on the host)'
        else if( (cfg%refine == 'map_rows' .or. cfg%refine == 'joint_rows') .and. .not. cfg%l_gpu )then
            why = 'refine='//cfg%refine//' screens on the device: mode=gpu'
        else if( (cfg%refine == 'map_rows' .or. cfg%refine == 'joint_rows') .and. cfg%name == 'hybrid' )then
            why = 'refine='//cfg%refine//' is a key of the workflow match (the chain''s maps run on the host: refine=map)'
        endif
        cfg%screen = arg_str('screen', 'window')
        if( len(why) == 0 )then
            if( cfg%screen /= 'window' .and. cfg%screen /= 'disk' )then
                why = 'screen= is window or disk'
            else if( arg_given('screen') .and. (cfg%name /= 'match' .or. cfg%refine == 'none') )then
                why = 'screen= is a key of the workflow match under a map path (refine=)'
            endif
        endif
        if( len(why) > 0 )then
            write(*,'(a)') 'bench_workflow: refused: '//why
            error stop 2
        endif
        if( cfg%refine /= 'none' .and. cfg%name == 'match' ) cfg%ws%nwork = WORKFLOW_MATCH_REFINE_NWORK
        if( cfg%refine /= 'none' .and. cfg%name == 'match' .and. cfg%screen == 'disk' ) cfg%ws%nwork = &
            &WORKFLOW_MATCH_DISK_NWORK
    end subroutine read_refine

    ! whether the workflow's host route transforms a padded cube (its owner takes the planner's choice)
    pure logical function plans_cubes( name )
        character(len=*), intent(in) :: name
        plans_cubes = name == 'pcg' .or. name == 'reproject' .or. name == 'pose' .or. name == 'hybrid'
    end function plans_cubes

    ! the connected chain's keys, refused by the other suites: pcg_iters= (HYBRID_PCG_ITERS, the first by default),
    ! insert= (cpu, the host's accumulation; gpu is refused: no pull exists for the padded lattice), phase=chain|parts
    subroutine read_chain( cfg )
        type(workflow_cfg), intent(inout) :: cfg
        character(len=:), allocatable :: why, phase
        logical                       :: l_given(3), l_iters
        why     = ''
        l_iters = arg_given('pcg_iters')
        if( cfg%name /= 'hybrid' )then
            l_given(1) = arg_given('pcg_iters')
            l_given(2) = arg_given('insert')
            l_given(3) = arg_given('phase')
            if( any(l_given) ) why = 'pcg_iters=, insert= and phase= are keys of suite=hybrid'
        else
            cfg%pcg_iters = arg_int('pcg_iters', HYBRID_PCG_ITERS(1))
            phase         = arg_str('phase', 'chain')
            if( .not. any(HYBRID_PCG_ITERS == cfg%pcg_iters) )then
                why = 'pcg_iters= is 2 or 5 (production''s counts)'
            else if( arg_str('insert', 'cpu') == 'gpu' )then
                why = 'insert=gpu: no pull exists for the padded lattice (the chain''s insertion is the PCG toy''s '// &
                    &'host accumulation)'
            else if( arg_str('insert', 'cpu') /= 'cpu' )then
                why = 'insert= is cpu'
            else if( phase /= 'chain' .and. phase /= 'parts' )then
                why = 'phase= is chain (the connected chain, one process) or parts (the parts'' phase)'
            else if( phase == 'parts' .and. cfg%mode == 'agree' )then
                why = 'phase=parts is timed only; mode=agree checks the chain'
            else if( phase == 'chain' .and. cfg%nparts > 1 )then
                why = 'the chain is one process (nparts=1); phase=parts cuts the particles into the parts'' shares'
            else if( phase == 'parts' .and. l_iters )then
                why = 'the parts'' phase runs no PCG and does not read pcg_iters='
            endif
            cfg%l_phase_parts = phase == 'parts'
        endif
        if( len(why) == 0 ) return
        write(*,'(a)') 'bench_workflow: refused: '//why
        error stop 2
    end subroutine read_chain

    pure integer function size_index( name, sname )
        character(len=*), intent(in) :: name, sname
        integer :: k
        size_index = 0
        do k = 1, size(WORKFLOW_SIZES)
            if( WORKFLOW_SIZES(k)%workflow == name .and. WORKFLOW_SIZES(k)%size == sname ) size_index = k
        end do
    end function size_index

    ! every key=value of the command line is one of keys (or test, suite); another stops the program
    subroutine check_keys( keys )
        character(len=*), intent(in) :: keys
        character(len=512) :: arg
        integer            :: i, ieq
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            ieq = index(arg, '=')
            if( ieq > 1 )then
                if( arg(1:ieq-1) == 'test' .or. arg(1:ieq-1) == 'suite' ) cycle
                if( index(keys, ' '//arg(1:ieq-1)//' ') > 0 ) cycle
            endif
            write(*,'(a)') 'bench_workflow: this mode does not read '//trim(arg)//' (its keys:'//trim(keys)//')'
            error stop 2
        end do
    end subroutine check_keys

    function arg_str( key, dflt ) result(val)
        character(len=*), intent(in) :: key, dflt
        character(len=:), allocatable :: val
        character(len=512)            :: arg
        integer                       :: i
        val = dflt
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            if( index(arg, key//'=') == 1 ) val = trim(arg(len(key)+2:))
        end do
    end function arg_str

    integer function arg_int( key, dflt )
        character(len=*), intent(in) :: key
        integer,          intent(in) :: dflt
        character(len=:), allocatable :: v
        integer                       :: ios
        arg_int = dflt
        v       = arg_str(key, '?')
        if( v == '?' ) return
        read(v, *, iostat=ios) arg_int
        if( ios /= 0 )then
            write(*,'(a)') 'bench_workflow: '//key//'= is an integer, not '//v
            error stop 2
        endif
    end function arg_int

    ! whether key= is on the command line, whatever its value
    logical function arg_given( key )
        character(len=*), intent(in) :: key
        character(len=512) :: arg
        integer            :: i
        arg_given = .false.
        do i = 1, command_argument_count()
            call get_command_argument(i, arg)
            if( index(arg, key//'=') == 1 ) arg_given = .true.
        end do
    end function arg_given

    ! ---- one mode --------------------------------------------------------------------------------------------

    ! a part of a workflow in one mode: the data, a warm pass, the go file, the timed passes, the profile pass, the
    ! record and the row
    subroutine run_mode( cfg )
        type(workflow_cfg), intent(inout) :: cfg
        class(workflow), allocatable  :: wf
        type(bench_record)            :: rec
        character(len=:), allocatable :: msg, unit
        real(real64), allocatable     :: t(:), ts(:), tk(:,:), tp(:)
        real(real64)                  :: tw, t_go, t_end, peak, cache, work, med, t1
        integer                       :: ip, k, ncores, st
        write(*,'(a)') '**** bench_workflow suite='//cfg%name//' mode='//cfg%mode//' size='//cfg%size//' ****'
        write(*,'(a,i0,a,i0,a,i0,a)') '    part ', cfg%part, ' of ', cfg%nparts, ', ', cfg%nthr, ' threads'
        ncores = 1
        !$ ncores = omp_get_num_procs()
        if( cfg%nparts * cfg%nthr > ncores ) write(*,'(a,i0,a,i0,a)') '    warning: nparts x nthr = ', &
            &cfg%nparts * cfg%nthr, ' threads on ', ncores, ' logical cores'
        if( .not. cfg%l_gpu .and. needs_fftw(cfg%name) .and. .not. fftw_available() )then
            write(*,'(a)') 'bench_workflow: refused: mode=cpu of '//cfg%name//' needs the host transform: '//FFTW_MISSING
            error stop 2
        endif
        call make_workflow(cfg%name, wf)
        wf%msg = ''
        call wf%prepare(cfg, msg)
        if( len(msg) > 0 )then
            write(*,'(a)') 'bench_workflow: refused: '//msg
            error stop 2
        endif
        ! the warm pass; a workflow whose pass is longer than LONG_PASS runs NLONG passes
        tw = clock_s()
        call one_pass(wf, cfg)
        tw = clock_s() - tw
        if( len(wf%msg) > 0 )then
            write(*,'(a)') 'bench_workflow: refused: '//wf%msg
            error stop 2
        endif
        if( tw > LONG_PASS ) cfg%passes = min(cfg%passes, NLONG)
        allocate(t(cfg%passes), ts(wf%nstages()), tk(wf%nstages(), cfg%passes))
        if( cfg%l_gpu ) call mlx_reset_peak_memory()
        if( len(cfg%go) > 0 ) call wait_for_go_file(cfg%go, cfg%part, 'bench_workflow')
        ! the timed passes; each stage's seconds are read on the way, with no wait between stages (the work of one
        ! stage may finish in the next), and the pass ends with its work complete
        t_go = clock_s()
        do ip = 1, cfg%passes
            t(ip) = clock_s()
            t1    = t(ip)
            do k = 1, wf%nstages()
                call wf%stage(cfg, k)
                if( k == wf%nstages() ) call wf%settle(cfg)
                tk(k, ip) = clock_s() - t1
                t1        = t1 + tk(k, ip)
            end do
            t(ip) = clock_s() - t(ip)
        end do
        t_end = clock_s()
        ! the profile pass: each stage ends evaluated, so that its seconds are its own
        do k = 1, wf%nstages()
            ts(k) = clock_s()
            call wf%stage(cfg, k)
            call wf%settle(cfg)
            ts(k) = clock_s() - ts(k)
        end do
        peak  = real(mlx_peak_memory(), real64)
        cache = real(mlx_cache_memory(), real64)
        call wf%units(cfg, work, unit)
        med = median_kept(t)
        call rec%new('WORKFLOW_'//upper(cfg%name)//'_'//upper(cfg%mode), cfg%part)
        call add_context(cfg, rec)
        call wf%context(cfg, rec)
        if( len(cfg%plan) > 0 .and. .not. cfg%l_gpu )then
            if( cfg%name == 'hybrid' )then
                call rec%add('construction, FFTW planning included (s)', es_str(wf%plan_s))
            else
                call rec%add('FFTW planning (s)', es_str(wf%plan_s))
            endif
        endif
        call rec%add('work', es_str(work)//' '//unit)
        call rec%add('warm pass (s)', es_str(tw))
        call rec%add('passes', itoa(cfg%passes))
        call rec%add('pass times (s)', join_es(t))
        call rec%add('median pass (s)', es_str(med))
        call rec%add('best pass (s)', es_str(minval(t)))
        call rec%add('go clock (s)', clock_str(t_go))
        call rec%add('timed end (s)', clock_str(t_end))
        call rec%add('mean pass (s)', es_str((t_end - t_go) / real(cfg%passes, real64)))
        ! stages of one name (a step of each half) are summed
        do k = 1, wf%nstages()
            if( first_of_name(wf, k) ) call rec%add('timed stage '//wf%stage_name(k)//' (s)', &
                &es_str(median_kept(named_sum(wf, k, tk))))
        end do
        do k = 1, wf%nstages()
            if( first_of_name(wf, k) ) call rec%add_stage('stage '//wf%stage_name(k), &
                &sum(named_sum(wf, k, reshape(ts, [size(ts), 1]))))
        end do
        call rec%add('profile pass (s)', es_str(sum(ts)))
        call rec%add('MLX peak (B)', es_str(peak))
        call rec%add('MLX cache (B)', es_str(cache))
        ! the parts' profile pass (profile=parts), after all of the above is read: each stage ends evaluated, the
        ! workflow times the parts inside its stages, and this pass's stages' seconds are its rows' context
        if( cfg%l_parts )then
            allocate(tp(wf%nstages()))
            call wf%set_parts(.true.)
            do k = 1, wf%nstages()
                tp(k) = clock_s()
                call wf%stage(cfg, k)
                call wf%settle(cfg)
                tp(k) = clock_s() - tp(k)
            end do
            do k = 1, wf%nstages()
                if( first_of_name(wf, k) ) call rec%add('parts pass '//wf%stage_name(k)//' (s)', &
                    &es_str(sum(named_sum(wf, k, reshape(tp, [size(tp), 1])))))
            end do
            call wf%part_rows(tp, rec)
            call wf%set_parts(.false.)
        endif
        if( len(wf%msg) > 0 )then
            call rec%add('status', 'refused: '//wf%msg)
        else if( .not. cfg%l_gpu .and. peak > 0._real64 )then
            call rec%add('status', 'refused: mode=cpu made MLX arrays')
        else
            call rec%add('status', 'ok')
        endif
        call execute_command_line('mkdir -p BENCH', exitstat=st)
        call rec%write('BENCH', st)
        call assert_true(st == 0, 'bench_workflow: the record is written to BENCH/'//rec%file_name())
        call write_row(cfg, part_row(unit=unit, work=work, best=minval(t), median=med, peak=peak, cache=cache, &
            &passes=cfg%passes))
        write(*,'(a,i0,a,es11.4,a,es11.4,a)') '    passes ', cfg%passes, ', best ', minval(t), ' s, median ', med, ' s'
        call assert_true(cfg%l_gpu .or. peak <= 0._real64, 'bench_workflow: mode=cpu makes no MLX array (MLX peak '// &
            &es_str(peak)//' B)')
        call assert_true(len(wf%msg) == 0, 'bench_workflow: every pass ran: '//wf%msg)
        call wf%kill()
    end subroutine run_mode

    ! a workflow without parts to profile: profile=parts adds its stages' seconds alone
    subroutine workflow_parts( self, l_on )
        class(workflow), intent(inout) :: self
        logical,         intent(in)    :: l_on
    end subroutine workflow_parts

    subroutine workflow_part_rows( self, ts, rec )
        class(workflow),    intent(in)    :: self
        real(real64),       intent(in)    :: ts(:)
        type(bench_record), intent(inout) :: rec
    end subroutine workflow_part_rows

    ! whether stage k is the first of its name
    logical function first_of_name( wf, k )
        class(workflow), intent(in) :: wf
        integer,         intent(in) :: k
        integer :: j
        first_of_name = .true.
        do j = 1, k - 1
            if( wf%stage_name(j) == wf%stage_name(k) ) first_of_name = .false.
        end do
    end function first_of_name

    ! per pass (a column of t), the seconds of the stages named as stage k
    function named_sum( wf, k, t ) result(s)
        class(workflow), intent(in) :: wf
        integer,         intent(in) :: k
        real(real64),    intent(in) :: t(:,:)
        real(real64) :: s(size(t, 2))
        integer      :: j
        s = 0._real64
        do j = 1, wf%nstages()
            if( wf%stage_name(j) == wf%stage_name(k) ) s = s + t(j, :)
        end do
    end function named_sum

    ! one pass: every stage in order, the last work complete at its end
    subroutine one_pass( wf, cfg )
        class(workflow),    intent(inout) :: wf
        type(workflow_cfg), intent(in)    :: cfg
        integer :: k
        do k = 1, wf%nstages()
            call wf%stage(cfg, k)
        end do
        call wf%settle(cfg)
    end subroutine one_pass

    ! the context block of every record: the setting, the versions and the machine
    subroutine add_context( cfg, rec )
        type(workflow_cfg), intent(in)    :: cfg
        type(bench_record), intent(inout) :: rec
        character(len=:), allocatable :: chip, mem
        integer                       :: ncores
        ncores = 1
        !$ ncores = omp_get_num_procs()
        call machine(chip, mem)
        call rec%add('workflow', cfg%name)
        call rec%add('mode', cfg%mode)
        call rec%add('size', cfg%size)
        call rec%add('nparts', itoa(cfg%nparts))
        call rec%add('part', itoa(cfg%part))
        call rec%add('nthr', itoa(cfg%nthr))
        call rec%add('share', itoa(cfg%lo)//' to '//itoa(cfg%hi)//' of '//itoa(cfg%ws%nwork))
        call rec%add('box', itoa(cfg%ws%box))
        if( len(cfg%plan) > 0 ) call rec%add('plan', cfg%plan)
        if( cfg%refine /= 'none' ) call rec%add('refine', cfg%refine)
        if( cfg%screen == 'disk' ) call rec%add('screen', cfg%screen)
        call rec%add('MLX', mlx_runtime_version())
        call rec%add('FFTW', fftw_version_text()//', threads '//fftw_threads_library())
        call rec%add('chip', chip)
        call rec%add('logical cores', itoa(ncores))
        call rec%add('memory (B)', mem)
    end subroutine add_context

    ! the chip and the memory in bytes, as the system reports them (macOS's sysctl, Linux's /proc); unknown otherwise
    subroutine machine( chip, mem )
        character(len=:), allocatable, intent(out) :: chip, mem
        character(len=*), parameter :: F = '.bench_workflow_machine.txt'
        character(len=256)          :: l1, l2
        integer                     :: u, ios, st
        chip = 'unknown'
        mem  = 'unknown'
        call execute_command_line('( sysctl -n machdep.cpu.brand_string hw.memsize 2>/dev/null || { grep -m1 '// &
            &'"model name" /proc/cpuinfo | sed "s/.*: //"; awk ''/MemTotal/{printf "%.0f\n", $2 * 1024}'' '// &
            &'/proc/meminfo; } ) > '//F//' 2>/dev/null', exitstat=st)
        open(newunit=u, file=F, action='read', status='old', iostat=ios)
        if( ios /= 0 ) return
        read(u, '(a)', iostat=ios) l1
        if( ios == 0 ) chip = trim(l1)
        read(u, '(a)', iostat=ios) l2
        if( ios == 0 ) mem = trim(l2)
        close(u, status='delete')
    end subroutine machine

    ! a row of ./bench_workflow.tsv for scripts/run_parts.sh: the rate (units per second over the best pass) in column
    ! 20, the units in 21, MLX's peak and cache in 26 and 27, the median pass in 30
    subroutine write_row( cfg, row )
        type(workflow_cfg), intent(in) :: cfg
        type(part_row),     intent(in) :: row
        character(len=24) :: cols(30)
        integer           :: u, p
        logical           :: l_old
        cols     = '-'
        cols(1)  = cfg%name
        cols(2)  = cfg%mode
        cols(3)  = cfg%size
        cols(4)  = row%unit
        cols(5)  = itoa(cfg%nparts)
        cols(6)  = itoa(cfg%part)
        cols(7)  = itoa(row%passes)
        cols(8)  = itoa(cfg%nthr)
        cols(10) = es_str(row%best)
        cols(20) = es_str(row%work / row%best)
        cols(21) = es_str(row%work)
        cols(26) = es_str(row%peak)
        cols(27) = es_str(row%cache)
        cols(30) = es_str(row%median)
        inquire(file='bench_workflow.tsv', exist=l_old)
        open(newunit=u, file='bench_workflow.tsv', position='append', action='write')
        if( .not. l_old )then
            write(u,'(*(a))') 'suite', achar(9), 'mode', achar(9), 'size', achar(9), 'unit', achar(9), 'nparts', &
                &achar(9), 'part', achar(9), 'passes', achar(9), 'nthr', achar(9), '-', achar(9), 'best_s', &
                &(achar(9)//'-', p = 11, 19), achar(9), 'units_per_s', achar(9), 'units', (achar(9)//'-', p = 22, 25), &
                &achar(9), 'mlx_peak_B', achar(9), 'mlx_cache_B', (achar(9)//'-', p = 28, 29), achar(9), 'median_s'
        endif
        write(u,'(*(a))') trim(cols(1)), (achar(9)//trim(cols(p)), p = 2, size(cols))
        close(u)
    end subroutine write_row

    ! ---- the agreement of the modes --------------------------------------------------------------------------

    ! the workflow at one part on the CPU route and with the GPU, one pass each, their outputs compared as the
    ! workflow promises
    subroutine run_agree( cfg )
        type(workflow_cfg), intent(in) :: cfg
        class(workflow), allocatable  :: wc, wg
        type(workflow_cfg)            :: cc, cg
        character(len=:), allocatable :: msg
        write(*,'(a)') '**** bench_workflow suite='//cfg%name//' mode=agree size='//cfg%size//' ****'
        cc         = cfg
        cc%mode    = 'cpu'
        cc%l_gpu   = .false.
        cc%l_agree = .true.
        cg         = cfg
        cg%mode    = 'gpu'
        if( cfg%name == 'hybrid' ) cg%mode = 'hybrid'
        cg%l_gpu   = .true.
        cg%l_agree = .true.
        if( needs_fftw(cfg%name) .and. .not. fftw_available() )then
            write(*,'(a)') 'bench_workflow: refused: mode=agree of '//cfg%name//' needs the host transform: '// &
                &FFTW_MISSING
            error stop 2
        endif
        call make_workflow(cfg%name, wc)
        call make_workflow(cfg%name, wg)
        wc%msg = ''
        wg%msg = ''
        call wc%prepare(cc, msg)
        call assert_true(len(msg) == 0, 'bench_workflow '//cfg%name//': the CPU route prepares: '//msg)
        if( len(msg) > 0 ) return
        call wg%prepare(cg, msg)
        call assert_true(len(msg) == 0, 'bench_workflow '//cfg%name//': the GPU route prepares: '//msg)
        if( len(msg) > 0 ) return
        call one_pass(wc, cc)
        call one_pass(wg, cg)
        call assert_true(len(wc%msg) == 0 .and. len(wg%msg) == 0, 'bench_workflow '//cfg%name//': both routes '// &
            &'run their pass: '//wc%msg//wg%msg)
        if( len(wc%msg) > 0 .or. len(wg%msg) > 0 ) return
        call wc%agree(wg, msg)
        if( len(msg) == 0 ) write(*,'(a)') '    the two modes agree'
        call assert_true(len(msg) == 0, 'bench_workflow '//cfg%name//': the two modes agree: '//msg)
        call wc%kill()
        call wg%kill()
    end subroutine run_agree

    ! ---- helpers ---------------------------------------------------------------------------------------------

    ! seconds on the monotonic clock, which every process of the machine shares
    real(real64) function clock_s()
        integer(int64) :: c, rate
        call system_clock(c, rate)
        clock_s = real(c, real64) / real(rate, real64)
    end function clock_s

    ! the median of the passes after the NDROP slowest are dropped (none dropped from fewer than NPASS passes)
    function median_kept( t ) result(m)
        real(real64), intent(in) :: t(:)
        real(real64)              :: m
        real(real64), allocatable :: s(:)
        real(real64)              :: y
        integer                   :: i, j, n
        s = t
        do i = 2, size(s)
            y = s(i)
            j = i - 1
            do
                if( j < 1 ) exit
                if( s(j) <= y ) exit
                s(j + 1) = s(j)
                j = j - 1
            end do
            s(j + 1) = y
        end do
        n = size(s)
        if( n >= NPASS ) n = n - NDROP
        if( mod(n, 2) == 1 )then
            m = s(n / 2 + 1)
        else
            m = 0.5_real64 * (s(n / 2) + s(n / 2 + 1))
        endif
    end function median_kept

    pure function upper( s ) result(u)
        character(len=*), intent(in) :: s
        character(len=len(s)) :: u
        integer               :: i
        u = s
        do i = 1, len(s)
            if( s(i:i) >= 'a' .and. s(i:i) <= 'z' ) u(i:i) = achar(iachar(s(i:i)) - 32)
        end do
    end function upper

    pure function itoa( i ) result(s)
        integer, intent(in) :: i
        character(len=:), allocatable :: s
        character(len=16)             :: b
        write(b, '(i0)') i
        s = trim(b)
    end function itoa

    pure function es_str( x ) result(s)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: s
        character(len=24)             :: b
        write(b, '(es14.6)') x
        s = trim(adjustl(b))
    end function es_str

    ! a clock reading to the microsecond
    pure function clock_str( x ) result(s)
        real(real64), intent(in) :: x
        character(len=:), allocatable :: s
        character(len=32)             :: b
        write(b, '(f0.6)') x
        s = trim(adjustl(b))
    end function clock_str

    pure function join_es( t ) result(s)
        real(real64), intent(in) :: t(:)
        character(len=:), allocatable :: s
        integer                       :: i
        s = ''
        do i = 1, size(t)
            if( i > 1 ) s = s//' '
            s = s//es_str(t(i))
        end do
    end function join_es

end module mlxf_bench_workflow
