!@descr: the toy reconstructor (test only): a miniature of SIMPLE's PCG reconstruction from the raw accumulators to the map
! The type, its procedures and their dummy arguments carry SIMPLE's names; scripts/toy_mirror.txt lists each as
! mirrored or as an addition. SIMPLE's reconstructor extends pcg_lattice; the toy has the one type, with the
! lattice's members it reads public as in SIMPLE. Both backends keep SIMPLE's host work: the envelopes, the soft
! window and its mask, the density's shell statistics, the window at the start and at the exit. On the MLX backend
! all device state is the component ws (class(device_work); this module imports no MLX name) and the glue submodule
! mlxf_toy_reconstructor_mlx holds what needs the device; the operator's five procedures then send a host
! volume to the device and bring the result back. On the host backend the spectra, the right-hand side and the
! operator are SIMPLE's, on host arrays with FFTW's transforms of the padded lattice, solved by the host engine; the
! host backend also accumulates prepared planes (submodule mlxf_toy_reconstructor_accum).
module mlxf_toy_reconstructor
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_is_finite
use mlxf_test_defs,       only: KBWINSZ, KBALPHA, OSMPL_PAD_FAC, PCG_XTOL, PCG_RESID_REPLACE, PCG_RHO_FLOOR_FRAC, &
                                PCG_FFT_MEASURE_MIN_BOXPD, PCG_RHO_SAMPLED_FRAC, PCG_SUPPORT_DIV_MIN, &
                                PCG_ENVELOPE_FLOOR, PCG_STOP_INDEFINITE, pcg_solver_options, parameters, fplane_type, &
                                ori, sym
use mlxf_test_fftw,       only: fftw_plan, fftw_status_text
use mlxf_toy_device_work, only: device_work
use mlxf_toy_pcg_solver,  only: pcg_solver_outcome, pcg_host_operator => pcg_operator, pcg_host_solve => pcg_solve
implicit none

public :: reconstructor
private

real(real64),     parameter :: PI                       = acos(-1._real64)
! the soft window's edge beyond the mask radius (SIMPLE's mask3D_soft), in pixels
real(real64),     parameter :: SOFT_EDGE                = 6._real64
! the density statistics: the native shells of the ridge's scale; the statistics of the shell sums (SIMPLE's
! DSUM_SCALE and DSUM_FLOOR)
integer,          parameter :: DATA_SCALE_NATIVE_SHELLS = 6
integer,          parameter :: DSUM_SCALE               = 1
integer,          parameter :: DSUM_FLOOR               = 3
! the stages timed: the density's statistics, the finalisation's graph and wait, the engine, the map's copy
integer,          parameter :: NSTAGES                  = 4
! the parts of end_accum a profile pass times (set_profile): the two traversals of the density's statistics (the
! ridge's scale, the shells' floors), the elementwise work on the host, the host's transforms, the device's graphs
! made on the host, and the waits for the density (with the right-hand side's graph before it), the right-hand
! side, the preconditioner and the kernel (each evaluated apart under the profile only)
integer,          parameter :: NPARTS                   = 9

character(len=*), parameter :: PART_NAMES(NPARTS) = [character(len=12) :: 'stats_ridge', 'stats_floors', &
    &'elementwise', 'transforms', 'graphs', 'wait_density', 'wait_rhs', 'wait_precond', 'wait_kernel']

integer,          parameter :: P_RIDGE  = 1
integer,          parameter :: P_FLOORS = 2
integer,          parameter :: P_ELEM   = 3
integer,          parameter :: P_FFT    = 4
integer,          parameter :: P_GRAPH  = 5
integer,          parameter :: P_WDENS  = 6
integer,          parameter :: P_WRHS   = 7
integer,          parameter :: P_WPRE   = 8
integer,          parameter :: P_WKER   = 9

! what the host backend answers when asked for the operator on device vectors
character(len=*), parameter :: NO_DEVICE_OPERATOR = 'refused: the host backend has no operator on device '// &
    &'vectors; its operator is the five host procedures'

! the shell sums of the density for one statistic, shells 0 .. nsh: per shell the sum in double and the count, and
! whether a value was invalid (negative or not finite; the scale's statistic only)
type :: shell_sums
    real(real64), allocatable :: s(:)
    integer,      allocatable :: c(:)
    logical                   :: l_invalid = .false.
end type shell_sums

! the open accumulators of begin_accum on the padded lattice's half hlims (h from -(wdim - 1), the mate row at
! lims3(1, 2) and the sink row above it): the right-hand side's numerator B and the density D (SIMPLE's b_work and
! acc_work before the fold)
type :: raw_accum
    complex(real32), allocatable :: b(:,:,:)
    real(real32),    allocatable :: d(:,:,:)
end type raw_accum

! SIMPLE's members under SIMPLE's names, for the members the toy has. The lattice's (public, as pcg_lattice's are
! in SIMPLE): the native and padded boxes, the padding factor and offset, the native Nyquist radius, padsc =
! padf**3, the window's half-width in taps, the deposition envelope of the padded lattice (offset from voxel 1),
! the hard support, the soft window, and the accumulation's geometry: the window's width in taps, the plane's disc
! bounds and squared radius, the accumulators' bounds, the period's wrap range, the squared radius below which a
! window cannot wrap, the wrap table, the half accumulators' rows and the row each wrapped tap lands in (hrow: the
! mate row for the wrapped Nyquist mate, the sink row for a row nothing reads). The reconstructor's: the ridge,
! absolute or relative to the data scale, the envelope and its guarded reciprocal on the native box, the state
! flags. The toy's own: msg, the reason of the last refusal; nwaits, the host's waits; stage_s, the stages'
! seconds; l_prof, part_s and t_part, the profile of end_accum's parts and its clock; l_mlx, the backend taken at
! new; ws, the device state. The host backend's, under SIMPLE's names where it has them: nthr, the threads of its
! transforms; plan_fwd and plan_bwd, the padded lattice's transforms; rwork and cwork, the padded work cube and its
! half spectrum (SIMPLE's work image); b_work and acc_work, the raw accumulators until end_accum; Khat and precond,
! the kernel's and the preconditioner's spectra; b_rhs, the right-hand side; nptcls, rotmats and wts, the particles
! of prep_particles; nsym and symmats, the point group of set_sym; acc, the open accumulators of begin_accum
type :: reconstructor
    private
    integer,                           public              :: box     = 0
    integer,                           public              :: boxpd   = 0
    integer,                           public              :: padf    = OSMPL_PAD_FAC
    integer,                           public              :: pad_off = 0
    integer,                           public              :: Rnat    = 0
    real(real32),                      public              :: padsc   = 1._real32
    integer,                           public              :: iwinsz  = 0
    real(real64),                      allocatable, public :: dep1d(:)
    real(real32),                      allocatable, public :: mask(:,:,:)
    real(real32),                      allocatable, public :: window(:,:,:)
    logical,                           public              :: l_mask  = .false.
    integer,                           public              :: wdim    = 0
    integer,                           public              :: lims2(2, 2) = 0
    integer,                           public              :: sqlp    = 0
    integer,                           public              :: lims3(3, 2) = 0
    integer,                           public              :: wlims(2) = 0
    integer,                           public              :: sq_rim  = 0
    integer,                           allocatable, public :: wrap(:)
    integer,                           public              :: hlims(2) = 0
    integer,                           allocatable, public :: hrow(:)
    real(real32)                                           :: lambda     = 0._real32
    real(real32)                                           :: lambda_rel = 0._real32
    real(real32)                                           :: data_scale = 0._real32
    logical                                                :: l_lambda_relative = .false.
    real(real32),                      allocatable         :: env(:,:,:)
    real(real32),                      allocatable         :: invenv(:,:,:)
    logical                                                :: l_accum   = .false.
    logical                                                :: l_rhs     = .false.
    logical                                                :: l_precond = .false.
    logical                                                :: l_kernel  = .false.
    logical                                                :: exists    = .false.
    logical                                                :: l_mlx     = .false.
    integer                                                :: nwaits    = 0
    real(real64)                                           :: stage_s(NSTAGES) = 0._real64
    logical                                                :: l_prof    = .false.
    real(real64)                                           :: part_s(NPARTS) = 0._real64
    real(real64)                                           :: t_part    = 0._real64
    character(len=:),                  allocatable         :: msg
    class(device_work),                allocatable         :: ws
    integer                                                :: nthr      = 1
    type(fftw_plan),                   allocatable         :: plan_fwd
    type(fftw_plan),                   allocatable         :: plan_bwd
    real(real32),                      allocatable         :: rwork(:,:,:)
    complex(real32),                   allocatable         :: cwork(:,:,:)
    complex(real32),                   allocatable         :: b_work(:,:,:)
    real(real32),                      allocatable         :: acc_work(:,:,:)
    real(real32),                      allocatable         :: Khat(:,:,:)
    real(real32),                      allocatable         :: precond(:,:,:)
    real(real32),                      allocatable         :: b_rhs(:,:,:)
    integer                                                :: nptcls    = 0
    integer                                                :: nsym      = 1
    real(real32),                      allocatable         :: rotmats(:,:,:)
    real(real32),                      allocatable         :: symmats(:,:,:)
    real(real32),                      allocatable         :: wts(:)
    type(raw_accum)                                        :: acc
  contains
    procedure          :: new
    procedure          :: kill
    procedure          :: set_window_sphere
    procedure          :: mask_mul
    procedure          :: set_lambda_relative
    procedure          :: set_raw_accum
    procedure          :: prep_particles
    procedure          :: set_sym
    procedure          :: begin_accum
    procedure          :: accumulate_batch
    procedure          :: accumulate_walk
    procedure          :: get_raw_accum
    procedure          :: end_accum
    procedure          :: apply_normal
    procedure          :: apply_normal_kernel
    procedure          :: apply_precond
    procedure          :: dot_real_volume
    procedure          :: solve_accum
    procedure          :: get_effective_lambda
    procedure          :: get_solve_support
    procedure          :: copy_spectra
    procedure          :: copy_volumes
    procedure          :: message
    procedure          :: stage_seconds
    procedure          :: host_waits
    procedure          :: set_profile
    procedure          :: profile_seconds
    procedure          :: get_pcg_operator
    procedure, private :: build_env
    procedure, private :: update_lambda_from_density
    procedure, private :: finalize_density_accum
    procedure, private :: finalize_khat
    procedure, private :: calibrate_kernel
    procedure, private :: window_mul
    procedure, private :: window_div
    procedure, private, nopass :: solve_stopped
    final              :: reconstructor_final
end type reconstructor

! the rank-1 view of a reconstruction operator on the host backend for the host engine (SIMPLE's private adapter)
type, extends(pcg_host_operator) :: reconstructor_host_adapter
    class(reconstructor), pointer :: client => null()
  contains
    procedure :: size    => host_vector_size
    procedure :: apply   => host_vector_apply
    procedure :: precond => host_vector_precond
    procedure :: dot     => host_vector_dot
end type reconstructor_host_adapter

! MLX: the glue procedures, private to the class. A host procedure's whole knowledge of the device is a guarded
! call of its <name>_mlx; the bodies are in the glue submodule mlxf_toy_reconstructor_mlx, which alone imports
! the workspace and the device engine, and which a build without MLX compiles as stubs that refuse with "built
! without MLX"
interface
    ! the device state of a new reconstructor: the envelopes and the ridge
    module subroutine new_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
    end subroutine new_mlx

    ! the hard support as the reconstructor holds it, uploaded or cleared
    module subroutine set_window_sphere_mlx( self )
        class(reconstructor), intent(inout) :: self
    end subroutine set_window_sphere_mlx

    ! the raw accumulators handed to the device
    module subroutine set_raw_accum_mlx( self, b, d )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(in)    :: b(:,:,:)
        real(real32),         intent(in)    :: d(:,:,:)
    end subroutine set_raw_accum_mlx

    ! the right-hand side from the numerator (folded, deapodised, masked), and a view of the raw density for the
    ! host's statistics
    module subroutine end_accum_mlx( self, rho, status )
        class(reconstructor), intent(inout)          :: self
        real(real32),         pointer, intent(inout) :: rho(:,:,:)
        integer,              intent(out)            :: status
    end subroutine end_accum_mlx

    ! the finalisation's one wait
    module subroutine end_accum_wait_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
    end subroutine end_accum_wait_mlx

    ! under the profile only: evaluates the right-hand side (which = 1) or the preconditioner (which = 2) apart
    module subroutine profile_eval_mlx( self, which, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: which
        integer,              intent(out)   :: status
    end subroutine profile_eval_mlx

    ! the ridge as the device applies it
    module subroutine update_lambda_from_density_mlx( self )
        class(reconstructor), intent(inout) :: self
    end subroutine update_lambda_from_density_mlx

    ! the preconditioner's spectrum from the host's shell thresholds and floors, indexed 0 .. rho_lim
    module subroutine finalize_density_accum_mlx( self, shthr, shfloor, rho_lim )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: shthr(0:), shfloor(0:)
        integer,              intent(in)    :: rho_lim
    end subroutine finalize_density_accum_mlx

    ! the kernel's spectrum inside shell khat_lim
    module subroutine finalize_khat_mlx( self, khat_lim )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: khat_lim
    end subroutine finalize_khat_mlx

    module subroutine calibrate_kernel_mlx( self )
        class(reconstructor), intent(inout) :: self
    end subroutine calibrate_kernel_mlx

    ! the five procedures of the operator: the host volume sent to the device, the device form applied, the result
    ! brought back; a volume of size zero when the device form refuses
    module subroutine mask_mul_mlx( self, v )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(inout) :: v(self%box, self%box, self%box)
    end subroutine mask_mul_mlx

    module function apply_normal_mlx( self, p ) result(hp)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: p(self%box, self%box, self%box)
        real(real32), allocatable :: hp(:,:,:)
    end function apply_normal_mlx

    module function apply_normal_kernel_mlx( self, p ) result(hp)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: p(self%box, self%box, self%box)
        real(real32), allocatable :: hp(:,:,:)
    end function apply_normal_kernel_mlx

    module function apply_precond_mlx( self, r ) result(z)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: r(self%box, self%box, self%box)
        real(real32), allocatable :: z(:,:,:)
    end function apply_precond_mlx

    module function dot_real_volume_mlx( self, a, b ) result(d)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: a(self%box, self%box, self%box), b(self%box, self%box, self%box)
        real(real64) :: d
    end function dot_real_volume_mlx

    ! the engine's solve from the start in x against the right-hand side on the device, the waits and the seconds
    ! counted; the solution is copied into x unless the solve is given up (solve_stopped), which leaves x as it came
    module subroutine solve_accum_mlx( self, x, options, l_outcome, result )
        class(reconstructor),     target, intent(inout) :: self
        real(real32),             intent(inout)         :: x(:,:,:)
        type(pcg_solver_options), intent(in)            :: options
        logical,                  intent(in)            :: l_outcome
        type(pcg_solver_outcome), intent(out)           :: result
    end subroutine solve_accum_mlx

    module subroutine copy_spectra_mlx( self, khat, pre )
        class(reconstructor), intent(in)    :: self
        real(real32),         intent(inout) :: khat(:,:,:), pre(:,:,:)
    end subroutine copy_spectra_mlx

    module subroutine copy_volumes_mlx( self, b_rhs )
        class(reconstructor), intent(in)    :: self
        real(real32),         intent(inout) :: b_rhs(:,:,:)
    end subroutine copy_volumes_mlx

    ! the adapter the engine solves through, bound to self
    module subroutine get_pcg_operator_mlx( self, op )
        class(reconstructor), target, intent(inout)    :: self
        class(device_work),   allocatable, intent(out) :: op
    end subroutine get_pcg_operator_mlx
end interface

! the accumulation on the host backend, SIMPLE's under its names: the bodies are in the submodule
! mlxf_toy_reconstructor_accum, a host file like this one
interface
    ! the padded lattice's accumulation geometry and the identity point group, made at new
    module subroutine new_lattice( self )
        class(reconstructor), intent(inout) :: self
    end subroutine new_lattice

    ! the particles of the accumulation: their rotations and weights (one when absent), particle i at orientations(i)
    module subroutine prep_particles( self, orientations, weights )
        class(reconstructor), intent(inout)        :: self
        type(ori),            intent(in)           :: orientations(:)
        real(real32),         optional, intent(in) :: weights(:)
    end subroutine prep_particles

    ! the point group's operators, each plane deposited at its rotation times each (the first the identity)
    module subroutine set_sym( self, pgrpsyms )
        class(reconstructor), intent(inout) :: self
        type(sym),            intent(in)    :: pgrpsyms
    end subroutine set_sym

    ! the open accumulators zeroed, after prep_particles; on the host backend only
    module subroutine begin_accum( self )
        class(reconstructor), intent(inout) :: self
    end subroutine begin_accum

    ! the prepared planes y_batch(1:nb) of particles ifrom .. ifrom + nb - 1 accumulated by the batch walk;
    ! ranges_used and index_used report the walk's first chunk
    module subroutine accumulate_batch( self, y_batch, nb, ifrom, ranges_used, index_used )
        class(reconstructor), intent(inout)         :: self
        type(fplane_type),    intent(in)            :: y_batch(:)
        integer,              intent(in)            :: nb, ifrom
        integer,              optional, intent(out) :: ranges_used, index_used
    end subroutine accumulate_batch

    ! the batch walk: per chunk of the batch the prepared values, the ranges (the rule's, or idx_force and
    ! bounds_force) and their walk; nranges sets the rule's range count, chunk_max the particles of a chunk
    module subroutine accumulate_walk( self, y_batch, nb, ifrom, nranges, idx_force, bounds_force, chunk_max, nr_used, &
        &idx_used )
        class(reconstructor), intent(inout)         :: self
        type(fplane_type),    intent(in)            :: y_batch(:)
        integer,              intent(in)            :: nb, ifrom
        integer,              optional, intent(in)  :: nranges, idx_force, bounds_force(:), chunk_max
        integer,              optional, intent(out) :: nr_used, idx_used
    end subroutine accumulate_walk

    ! a copy of the open accumulators on the full range (the bounds lims3): the half's rows from hlims(1) and the mate
    ! at lims3(1, 1), zero elsewhere; for the tests; empty when none is open
    module subroutine get_raw_accum( self, b, d )
        class(reconstructor), intent(inout)            :: self
        complex(real32),      allocatable, intent(out) :: b(:,:,:)
        real(real32),         allocatable, intent(out) :: d(:,:,:)
    end subroutine get_raw_accum

    ! the open accumulators folded into the raw ones end_accum takes: their rows h = 0 .. lims3(1, 2) (the last the
    ! mate), packed as set_raw_accum's
    module subroutine fold_open_accum( self )
        class(reconstructor), intent(inout) :: self
    end subroutine fold_open_accum
end interface

contains

    ! a solve of the native box (even) on the padded lattice, with the absolute ridge lambda (default zero), on the
    ! backend params%l_mlx names (the MLX one when params is absent); a refusal (message) leaves no reconstructor.
    ! The host backend plans its transforms here, for params%nthr threads, by measurement where params%l_fftw_measure
    ! asks and SIMPLE's rule (rec_fft_measured) takes the padded box, and is refused where the build has no FFTW
    subroutine new( self, box, lambda, params )
        class(reconstructor), intent(inout)        :: self
        integer,              intent(in)           :: box
        real(real32),         optional, intent(in) :: lambda
        type(parameters),     optional, intent(in) :: params
        integer :: st
        logical :: l_measure
        call self%kill()
        if( box < 2 .or. modulo(box, 2) /= 0 )then
            self%msg = 'reconstructor%new: refused: the box is even and at least 2'
            return
        endif
        self%l_mlx = .true.
        l_measure  = .false.
        if( present(params) )then
            self%l_mlx = params%l_mlx
            self%nthr  = params%nthr
            l_measure  = params%l_fftw_measure
        endif
        self%box     = box
        self%padf    = OSMPL_PAD_FAC
        self%boxpd   = self%padf * box
        self%pad_off = (self%boxpd - box) / 2
        self%Rnat    = box / 2
        self%padsc   = real(self%padf, real32)**3
        self%iwinsz  = ceiling(KBWINSZ - 0.5_real32)
        if( present(lambda) ) self%lambda = lambda
        call self%build_env()
        call new_lattice(self)
        l_measure = l_measure .and. rec_fft_measured(self%boxpd)
        if( self%l_mlx )then
            call new_mlx(self, st)
        else
            call new_host(self, l_measure, st)
        endif
        if( st /= 0 )then
            call self%kill()
            return
        endif
        self%exists = .true.
    end subroutine new

    ! the host backend's state: the two transforms of the padded lattice for the team's threads (planned by
    ! measurement when l_measure) and the work cube with its half spectrum; status non-zero on a refusal (message)
    subroutine new_host( self, l_measure, status )
        class(reconstructor), intent(inout) :: self
        logical,              intent(in)    :: l_measure
        integer,              intent(out)   :: status
        character(len=:), allocatable :: refusal
        integer                       :: m
        status = 1
        if( self%nthr < 1 )then
            self%msg = 'reconstructor%new: refused: the host backend''s team has at least one thread'
            return
        endif
        m = self%boxpd
        allocate(self%plan_fwd, self%plan_bwd)
        call self%plan_fwd%new_r2c_3d([m, m, m], self%nthr, refusal, measure=l_measure)
        if( len(refusal) == 0 ) call self%plan_bwd%new_c2r_3d([m, m, m], self%nthr, refusal, measure=l_measure)
        if( len(refusal) > 0 )then
            self%msg = 'reconstructor%new: refused: '//refusal
            return
        endif
        allocate(self%rwork(m, m, m), self%cwork(m / 2 + 1, m, m))
        status = 0
    end subroutine new_host

    ! releases the device state, killed before it is deallocated, the host backend's plans and arrays, and the
    ! host members; idempotent
    subroutine kill( self )
        class(reconstructor), intent(inout) :: self
        if( allocated(self%ws) )then
            call self%ws%kill()
            deallocate(self%ws)
        endif
        if( allocated(self%plan_fwd) )then
            call self%plan_fwd%kill()
            deallocate(self%plan_fwd)
        endif
        if( allocated(self%plan_bwd) )then
            call self%plan_bwd%kill()
            deallocate(self%plan_bwd)
        endif
        if( allocated(self%rwork) ) deallocate(self%rwork)
        if( allocated(self%cwork) ) deallocate(self%cwork)
        if( allocated(self%b_work) ) deallocate(self%b_work)
        if( allocated(self%acc_work) ) deallocate(self%acc_work)
        if( allocated(self%Khat) ) deallocate(self%Khat)
        if( allocated(self%precond) ) deallocate(self%precond)
        if( allocated(self%b_rhs) ) deallocate(self%b_rhs)
        if( allocated(self%wrap) ) deallocate(self%wrap)
        if( allocated(self%hrow) ) deallocate(self%hrow)
        if( allocated(self%rotmats) ) deallocate(self%rotmats)
        if( allocated(self%symmats) ) deallocate(self%symmats)
        if( allocated(self%wts) ) deallocate(self%wts)
        if( allocated(self%acc%b) ) deallocate(self%acc%b)
        if( allocated(self%acc%d) ) deallocate(self%acc%d)
        self%nptcls = 0
        self%nsym   = 1
        self%wdim   = 0
        self%lims2  = 0
        self%sqlp   = 0
        self%lims3  = 0
        self%wlims  = 0
        self%sq_rim = 0
        self%hlims  = 0
        self%nthr = 1
        if( allocated(self%dep1d) ) deallocate(self%dep1d)
        if( allocated(self%mask) ) deallocate(self%mask)
        if( allocated(self%window) ) deallocate(self%window)
        if( allocated(self%env) ) deallocate(self%env)
        if( allocated(self%invenv) ) deallocate(self%invenv)
        self%l_mask            = .false.
        self%l_lambda_relative = .false.
        self%l_accum           = .false.
        self%l_rhs             = .false.
        self%l_precond         = .false.
        self%l_kernel          = .false.
        self%exists            = .false.
        self%l_mlx             = .false.
        self%nwaits            = 0
        self%stage_s           = 0._real64
        self%lambda            = 0._real32
        self%lambda_rel        = 0._real32
        self%data_scale        = 0._real32
        self%box               = 0
        self%boxpd             = 0
        self%pad_off           = 0
        self%Rnat              = 0
        self%padsc             = 1._real32
        self%iwinsz            = 0
    end subroutine kill

    subroutine reconstructor_final( self )
        type(reconstructor), intent(inout) :: self
        call self%kill()
    end subroutine reconstructor_final

    ! the deposition envelope of the padded lattice, w0 + 2 w1 cos(2 pi d / boxpd) with the normalised weights of
    ! the window's centre taps, at the offset d from voxel 1; the native envelope as its product about voxel
    ! box/2 + 1 (unity there) and its reciprocal, zero where the envelope is below the floor. The device takes both
    ! when its state is made
    subroutine build_env( self )
        class(reconstructor), intent(inout) :: self
        real(real64) :: k0, k1, w0, w1, e(self%box), env(self%box, self%box, self%box)
        integer      :: i, j, k, n
        n  = self%box
        k0 = kb_window(0._real64)
        k1 = kb_window(1._real64)
        w0 = k0 / (k0 + 2._real64 * k1)
        w1 = k1 / (k0 + 2._real64 * k1)
        allocate(self%dep1d(self%boxpd))
        do i = 1, self%boxpd
            self%dep1d(i) = w0 + 2._real64 * w1 * cos(2._real64 * PI * real(i - 1, real64) / real(self%boxpd, real64))
        end do
        do i = 1, n
            e(i) = w0 + 2._real64 * w1 * cos(2._real64 * PI * real(i - 1 - n / 2, real64) / real(self%boxpd, real64))
        end do
        do k = 1, n
            do j = 1, n
                do i = 1, n
                    env(i, j, k) = e(i) * e(j) * e(k)
                end do
            end do
        end do
        self%env    = real(env, real32)
        allocate(self%invenv(n, n, n), source=0._real32)
        where( .not. (abs(env) < PCG_ENVELOPE_FLOOR) ) self%invenv = real(1._real64 / env, real32)
    end subroutine build_env

    ! the spherical support: SIMPLE's soft mask of radius mskrad (pixels) about voxel box/2 + 1 (one inside
    ! maxrad - width, a raised cosine to zero at maxrad = (min(nint(2 (mskrad + 6)), box) / 2), width = 2 (maxrad -
    ! mskrad)), and the hard mask window > 0; mskrad <= 0 clears the support
    subroutine set_window_sphere( self, mskrad )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: mskrad
        real(real64) :: win(self%box, self%box, self%box), maxrad, width, r0, r
        integer      :: i1, i2, i3, n
        if( allocated(self%mask) ) deallocate(self%mask)
        if( allocated(self%window) ) deallocate(self%window)
        self%l_mask = .false.
        if( self%l_mlx ) call set_window_sphere_mlx(self)
        if( .not. (mskrad > 0._real32) ) return
        n      = self%box
        maxrad = real(min(nint(2._real64 * (real(mskrad, real64) + SOFT_EDGE)), n) / 2, real64)
        width  = 2._real64 * (maxrad - real(mskrad, real64))
        r0     = maxrad - width
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n
                    r = sqrt(real((i1 - 1 - n / 2)**2 + (i2 - 1 - n / 2)**2 + (i3 - 1 - n / 2)**2, real64))
                    if( r >= maxrad )then
                        win(i1, i2, i3) = 0._real64
                    else if( r > r0 )then
                        win(i1, i2, i3) = (cos(PI * (r - r0) / width) + 1._real64) / 2._real64
                    else
                        win(i1, i2, i3) = 1._real64
                    endif
                end do
            end do
        end do
        self%window = real(win, real32)
        self%mask   = merge(1._real32, 0._real32, self%window > 0._real32)
        self%l_mask = .true.
        if( self%l_mlx ) call set_window_sphere_mlx(self)
    end subroutine set_window_sphere

    ! v = P v (identity without a support)
    subroutine mask_mul( self, v )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(inout) :: v(self%box, self%box, self%box)
        if( self%l_mlx )then
            call mask_mul_mlx(self, v)
        else
            if( .not. self%l_mask ) return
            v = v * self%mask
        endif
    end subroutine mask_mul

    ! the ridge as a multiple of the data scale, derived when the density is finalised
    subroutine set_lambda_relative( self, lambda_rel )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: lambda_rel
        if( .not. ieee_is_finite(lambda_rel) .or. lambda_rel < 0._real32 )then
            self%msg = 'reconstructor%set_lambda_relative: refused: lambda_rel is finite and non-negative'
            return
        endif
        self%lambda_rel        = lambda_rel
        self%data_scale        = 0._real32
        self%lambda            = 0._real32
        self%l_lambda_relative = .true.
    end subroutine set_lambda_relative

    ! the parts' raw accumulators summed, as the master holds them: the packed numerator b and density d, each
    ! (box + 1, boxpd, boxpd) with h = 0 .. boxpd/2 first; handed to the device with no host copy kept, or copied
    ! by the host backend, which holds them until end_accum
    subroutine set_raw_accum( self, b, d )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(in)    :: b(:,:,:)
        real(real32),         intent(in)    :: d(:,:,:)
        integer :: shp(3)
        shp = [self%box + 1, self%boxpd, self%boxpd]
        if( .not. self%exists .or. any(shape(b) /= shp) .or. any(shape(d) /= shp) )then
            self%msg = 'reconstructor%set_raw_accum: refused: the accumulators are (box + 1, boxpd, boxpd)'
            return
        endif
        if( allocated(self%acc%b) ) deallocate(self%acc%b)
        if( allocated(self%acc%d) ) deallocate(self%acc%d)
        if( self%l_mlx )then
            call set_raw_accum_mlx(self, b, d)
        else
            self%b_work   = b
            self%acc_work = d
        endif
        self%l_accum   = .true.
        self%l_rhs     = .false.
        self%l_precond = .false.
        self%l_kernel  = .false.
    end subroutine set_raw_accum

    ! closes the accumulation: the open accumulators of begin_accum folded first; the right-hand side from the
    ! numerator, the preconditioner and the kernel from the density, one wait at the end; l_kernel = .false. (the
    ! matrix-free operator) is refused
    subroutine end_accum( self, l_kernel )
        class(reconstructor), intent(inout) :: self
        logical,              intent(in)    :: l_kernel
        real(real32), pointer     :: rho(:,:,:)
        real(real32), allocatable :: dwork(:,:,:), z(:,:,:)
        real(real64)              :: t0
        integer                   :: status
        if( .not. self%l_accum )then
            self%msg = 'reconstructor%end_accum: refused: neither set_raw_accum nor begin_accum has been called'
            return
        endif
        if( .not. l_kernel )then
            self%msg = 'reconstructor%end_accum: refused: the toy has the kernel operator only'
            return
        endif
        if( allocated(self%acc%b) ) call fold_open_accum(self)
        t0 = clock_s()
        if( self%l_prof ) self%t_part = t0
        if( self%l_mlx )then
            nullify(rho)
            status = 1
            call end_accum_mlx(self, rho, status)
            if( status /= 0 ) return
            call tick(self, P_WDENS)
            if( self%l_prof )then
                call profile_wait(self, 1, P_WRHS, status)
                if( status /= 0 ) return
            endif
            call self%finalize_density_accum(rho, l_kernel)
            nullify(rho)
        else
            ! the right-hand side first; the density leaves the reconstructor while its statistics are taken, and
            ! comes back when they refuse it
            call fold_and_ifft(self, z)
            call deapod_mul(self, z)
            call self%mask_mul(z)
            call tick(self, P_ELEM)
            call move_alloc(z, self%b_rhs)
            call move_alloc(self%acc_work, dwork)
            call self%finalize_density_accum(dwork, l_kernel)
            if( .not. self%l_precond ) call move_alloc(dwork, self%acc_work)
        endif
        if( .not. self%l_precond ) return
        call self%finalize_khat()
        call tick(self, merge(P_GRAPH, P_ELEM, self%l_mlx))
        self%stage_s(1) = self%stage_s(1) + clock_s() - t0
        if( self%l_mlx )then
            t0 = clock_s()
            if( self%l_prof ) self%t_part = t0
            status = 1
            call end_accum_wait_mlx(self, status)
            self%nwaits = self%nwaits + 1
            call tick(self, P_WKER)
            self%stage_s(2) = self%stage_s(2) + clock_s() - t0
            if( status /= 0 )then
                self%msg = 'reconstructor%end_accum: the finalisation failed to evaluate'
                return
            endif
        else
            if( allocated(self%b_work) ) deallocate(self%b_work)
        endif
        self%l_rhs   = .true.
        self%l_accum = .false.
    end subroutine end_accum

    ! the ridge's scale from the raw density (h >= 0 half): the mean over the stored voxels with |q| <= padf Rnat
    ! and ceiling(|q| / padf) within the first native shells (more when they are empty) times padsc**2; a negative
    ! or non-finite density is refused
    subroutine update_lambda_from_density( self, rho_accum )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: rho_accum(:,:,:)
        type(shell_sums) :: ss
        real(real64)     :: dsum
        integer          :: base_shell, scale_shell, nscale
        call density_shell_sums(self, rho_accum, DSUM_SCALE, self%Rnat, ss)
        if( ss%l_invalid )then
            self%msg = 'reconstructor%end_accum: refused: invalid value in the raw density'
            return
        endif
        base_shell  = min(DATA_SCALE_NATIVE_SHELLS, self%Rnat)
        scale_shell = base_shell
        dsum        = sum(ss%s(0:scale_shell))
        nscale      = sum(ss%c(0:scale_shell))
        do while( .not. (dsum > 0._real64) .and. scale_shell < self%Rnat )
            scale_shell = scale_shell + 1
            dsum        = dsum + ss%s(scale_shell)
            nscale      = nscale + ss%c(scale_shell)
        end do
        if( nscale < 1 .or. .not. (dsum > 0._real64) )then
            self%msg = 'reconstructor%end_accum: refused: the data scale of an empty density'
            return
        endif
        self%data_scale = real(dsum / real(nscale, real64) * real(self%padsc, real64)**2, real32)
        if( self%l_lambda_relative )then
            self%lambda = real(real(self%lambda_rel, real64) * dsum / real(nscale, real64) * &
                               real(self%padsc, real64)**2, real32)
        endif
        if( self%l_mlx ) call update_lambda_from_density_mlx(self)
    end subroutine update_lambda_from_density

    ! the density's shell statistics on the host (pass 1: the mean of each shell's positive densities, in double)
    ! and the preconditioner's spectrum from them (pass 2), on the device or, with the kernel's density, on the host
    subroutine finalize_density_accum( self, rho_accum, l_kernel )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: rho_accum(:,:,:)
        logical,              intent(in)    :: l_kernel
        type(shell_sums)          :: ss
        real(real32), allocatable :: shfloor(:), shthr(:)
        integer                   :: sh, rho_lim, status
        self%msg = ''
        call self%update_lambda_from_density(rho_accum)
        if( len(self%msg) > 0 ) return
        call tick(self, P_RIDGE)
        rho_lim = self%padf * self%Rnat
        allocate(shfloor(0:rho_lim), shthr(0:rho_lim))
        shfloor = 0._real32
        shthr   = 0._real32
        call density_shell_sums(self, rho_accum, DSUM_FLOOR, rho_lim, ss)
        do sh = 0, rho_lim
            if( ss%c(sh) > 0 )then
                shfloor(sh) = real(real(PCG_RHO_FLOOR_FRAC, real64) * ss%s(sh) / real(ss%c(sh), real64), real32)
                shthr(sh)   = real(real(PCG_RHO_SAMPLED_FRAC, real64) * ss%s(sh) / real(ss%c(sh), real64), real32)
            endif
        end do
        call tick(self, P_FLOORS)
        if( self%l_mlx )then
            call finalize_density_accum_mlx(self, shthr, shfloor, rho_lim)
            call tick(self, P_GRAPH)
            if( self%l_prof )then
                call profile_wait(self, 2, P_WPRE, status)
                if( status /= 0 ) return
            endif
        else
            call finalize_density_accum_host(self, rho_accum, shthr, shfloor, l_kernel)
            call tick(self, P_ELEM)
        endif
        self%l_precond = .true.
        self%l_kernel  = l_kernel
    end subroutine finalize_density_accum

    ! the shell sums of the packed density (h >= 0 half, (box + 1, boxpd, boxpd)) for one statistic, shells 0 .. nsh,
    ! in one order at every team: each layer of the third index summed by one thread (layer_shell_sums), the layers
    ! then added in ascending signed index. The counts are integers and need no order
    subroutine density_shell_sums( self, rho_accum, which, nsh, ss )
        class(reconstructor), intent(in)  :: self
        real(real32),         intent(in)  :: rho_accum(:,:,:)
        integer,              intent(in)  :: which, nsh
        type(shell_sums),     intent(out) :: ss
        type(shell_sums), allocatable :: layers(:)
        integer                       :: m
        allocate(layers(-self%boxpd / 2:self%boxpd / 2 - 1))
        call layer_shell_sums(self, rho_accum, which, nsh, layers)
        allocate(ss%s(0:nsh), source=0._real64)
        allocate(ss%c(0:nsh), source=0)
        ss%l_invalid = any(layers(:)%l_invalid)
        do m = lbound(layers, 1), ubound(layers, 1)
            ss%s = ss%s + layers(m)%s
            ss%c = ss%c + layers(m)%c
        end do
    end subroutine density_shell_sums

    ! per layer m of the third index (signed) its shell sums of the density in double and counts, the layer summed by
    ! one thread in the order k, h (k signed ascending, h = 0 .. box) whatever the team; the scale's statistic flags
    ! a non-finite or negative value
    subroutine layer_shell_sums( self, rho_accum, which, nsh, layers )
        class(reconstructor), intent(in)    :: self
        real(real32),         intent(in)    :: rho_accum(:,:,:)
        integer,              intent(in)    :: which, nsh
        type(shell_sums),     intent(inout) :: layers(-self%boxpd / 2:)
        real(real32) :: rval
        integer      :: h, k, m, rsq, rsq_lim, sh, n, pk, pm
        n       = self%boxpd
        rsq_lim = (self%padf * self%Rnat)**2
        do m = lbound(layers, 1), ubound(layers, 1)
            allocate(layers(m)%s(0:nsh), layers(m)%c(0:nsh))
        end do
        !$omp parallel do default(shared) private(h, k, m, rsq, sh, rval, pk, pm) schedule(dynamic, 1) proc_bind(close)
        do m = -n / 2, n / 2 - 1
            pm                  = 1 + modulo(m, n)
            layers(m)%s         = 0._real64
            layers(m)%c         = 0
            layers(m)%l_invalid = .false.
            do k = -n / 2, n / 2 - 1
                pk = 1 + modulo(k, n)
                do h = 0, self%box
                    rsq  = h * h + k * k + m * m
                    rval = rho_accum(h + 1, pk, pm)
                    if( which == DSUM_SCALE )then
                        if( rsq > rsq_lim ) cycle
                        sh = min(ceiling(sqrt(real(rsq, real64)) / real(self%padf, real64)), nsh)
                        if( .not. ieee_is_finite(rval) .or. rval < 0._real32 )then
                            layers(m)%l_invalid = .true.
                            cycle
                        endif
                    else
                        sh = nint(sqrt(real(rsq, real64)))
                        if( sh > nsh .or. .not. (rval > 0._real32) ) cycle
                    endif
                    layers(m)%s(sh) = layers(m)%s(sh) + real(rval, real64)
                    layers(m)%c(sh) = layers(m)%c(sh) + 1
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine layer_shell_sums

    ! the kernel spectrum: the density inside padf Rnat + ceiling(sqrt(3) (iwinsz + 1/2)), the deposition envelope
    ! divided out of its inverse transform, transformed back, calibrated
    subroutine finalize_khat( self )
        class(reconstructor), intent(inout) :: self
        integer :: khat_lim
        khat_lim = kernel_shell_limit(self)
        if( self%l_mlx )then
            call finalize_khat_mlx(self, khat_lim)
        else
            call finalize_khat_host(self)
        endif
        call self%calibrate_kernel()
    end subroutine finalize_khat

    ! the analytic scale of the kernel, padsc**2
    subroutine calibrate_kernel( self )
        class(reconstructor), intent(inout) :: self
        if( self%l_mlx )then
            call calibrate_kernel_mlx(self)
        else
            self%Khat = self%Khat * self%padsc**2
        endif
    end subroutine calibrate_kernel

    ! the operator the solver sees, P H P with a support and H otherwise; of size zero on a refusal (message)
    function apply_normal( self, p ) result(hp)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: p(self%box, self%box, self%box)
        real(real32), allocatable :: hp(:,:,:), pm(:,:,:)
        if( self%l_mlx )then
            hp = apply_normal_mlx(self, p)
        else
            if( self%l_mask )then
                allocate(pm(self%box, self%box, self%box), source=p)
                call self%mask_mul(pm)
                hp = self%apply_normal_kernel(pm)
            else
                hp = self%apply_normal_kernel(p)
            endif
            if( size(hp) > 0 ) call self%mask_mul(hp)
        endif
    end function apply_normal

    ! H p = C^T F^-1 diag(Khat) F C p + lambda p; of size zero before end_accum and on a refusal (message). The
    ! host backend embeds p in the padded cube, multiplies its transform by the kernel's spectrum and crops
    function apply_normal_kernel( self, p ) result(hp)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: p(self%box, self%box, self%box)
        real(real32), allocatable :: hp(:,:,:)
        integer                   :: cdim(3), i, j, k
        if( self%l_mlx )then
            hp = apply_normal_kernel_mlx(self, p)
            return
        endif
        if( .not. self%l_kernel )then
            self%msg = 'reconstructor%apply_normal_kernel: refused: no kernel has been built'
            allocate(hp(0, 0, 0))
            return
        endif
        call embed_fft(self, p)
        cdim = shape(self%cwork)
        !$omp parallel do collapse(3) default(shared) private(i, j, k) schedule(static) proc_bind(close)
        do k = 1, cdim(3)
            do j = 1, cdim(2)
                do i = 1, cdim(1)
                    self%cwork(i, j, k) = self%cwork(i, j, k) * self%Khat(i, j, k)
                end do
            end do
        end do
        !$omp end parallel do
        allocate(hp(self%box, self%box, self%box))
        call ifft_crop(self, hp)
        hp = hp + self%lambda * p
    end function apply_normal_kernel

    ! z = P E C^T F^-1 diag(pi) F C E r; P r without a preconditioner; of size zero on a refusal (message)
    function apply_precond( self, r ) result(z)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: r(self%box, self%box, self%box)
        real(real32), allocatable :: z(:,:,:), rw(:,:,:)
        integer                   :: cdim(3), i, j, k
        if( self%l_mlx )then
            z = apply_precond_mlx(self, r)
            return
        endif
        if( .not. self%l_precond )then
            allocate(z(self%box, self%box, self%box), source=r)
            call self%mask_mul(z)
            return
        endif
        allocate(rw(self%box, self%box, self%box), source=r)
        rw = rw * self%env
        call embed_fft(self, rw)
        deallocate(rw)
        cdim = shape(self%cwork)
        !$omp parallel do collapse(3) default(shared) private(i, j, k) schedule(static) proc_bind(close)
        do k = 1, cdim(3)
            do j = 1, cdim(2)
                do i = 1, cdim(1)
                    self%cwork(i, j, k) = self%cwork(i, j, k) * self%precond(i, j, k)
                end do
            end do
        end do
        !$omp end parallel do
        allocate(z(self%box, self%box, self%box))
        call ifft_crop(self, z)
        z = z * self%env
        call self%mask_mul(z)
    end function apply_precond

    ! a . b in double from float32 sums of the (box, box) lines of the first dimension, added in double in line
    ! order: on the MLX backend the device's line sums (zero on a refusal, message); on the host backend SIMPLE's,
    ! each line summed in index order by one thread of the team
    function dot_real_volume( self, a, b ) result(d)
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: a(self%box, self%box, self%box), b(self%box, self%box, self%box)
        real(real64)              :: d
        real(real32), allocatable :: part(:,:)
        real(real32)              :: s
        integer                   :: i, j, k, n
        d = 0._real64
        if( self%l_mlx )then
            d = dot_real_volume_mlx(self, a, b)
            return
        endif
        n = self%box
        allocate(part(n, n))
        !$omp parallel do collapse(2) default(shared) private(i, j, k, s) schedule(static) proc_bind(close)
        do k = 1, n
            do j = 1, n
                s = 0._real32
                do i = 1, n
                    s = s + a(i, j, k) * b(i, j, k)
                end do
                part(j, k) = s
            end do
        end do
        !$omp end parallel do
        do k = 1, n
            do j = 1, n
                d = d + real(part(j, k), real64)
            end do
        end do
    end function dot_real_volume

    ! ---- the host backend's transforms and spectra ----------------------------------------------------------------

    ! SIMPLE's rule for the padded lattice's transforms: by measurement only from PCG_FFT_MEASURE_MIN_BOXPD up and for a
    ! size with a prime factor above 5, where the estimate picks poor plans
    pure logical function rec_fft_measured( boxpd )
        integer, intent(in) :: boxpd
        integer, parameter :: SMALL_PRIMES(3) = [2, 3, 5]
        integer            :: n, ip
        rec_fft_measured = .false.
        if( boxpd < PCG_FFT_MEASURE_MIN_BOXPD ) return
        n = boxpd
        do ip = 1, size(SMALL_PRIMES)
            do while( mod(n, SMALL_PRIMES(ip)) == 0 )
                n = n / SMALL_PRIMES(ip)
            end do
        end do
        rec_fft_measured = n > 1
    end function rec_fft_measured

    ! the last shell of the density the kernel keeps: the data's reach padf Rnat plus the window's
    pure integer function kernel_shell_limit( self ) result(khat_lim)
        class(reconstructor), intent(in) :: self
        khat_lim = self%padf * self%Rnat + ceiling(sqrt(3._real64) * (real(self%iwinsz, real64) + 0.5_real64))
    end function kernel_shell_limit

    ! records a transform that did not run (arrays unlike the plan's)
    subroutine note_fftw( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: status
        if( status /= 0 ) self%msg = 'reconstructor: '//fftw_status_text(status)
    end subroutine note_fftw

    ! loads the native volume v centre-padded into the work cube (zero outside) and transforms it into cwork
    subroutine embed_fft( self, v )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: v(self%box, self%box, self%box)
        integer :: j, k, o, box, boxpd, status
        o     = self%pad_off
        box   = self%box
        boxpd = self%boxpd
        !$omp parallel do collapse(2) default(shared) private(j, k) schedule(static) proc_bind(close)
        do k = 1, boxpd
            do j = 1, boxpd
                if( k > o .and. k <= o + box .and. j > o .and. j <= o + box )then
                    self%rwork(1:o, j, k)             = 0._real32
                    self%rwork(o+1:o+box, j, k)       = v(:, j - o, k - o)
                    self%rwork(o+box+1:boxpd, j, k)   = 0._real32
                else
                    self%rwork(:, j, k) = 0._real32
                endif
            end do
        end do
        !$omp end parallel do
        call self%plan_fwd%r2c_3d(self%rwork, self%cwork, status)
        call note_fftw(self, status)
    end subroutine embed_fft

    ! inverse transforms cwork, scaled by the lattice's size, and crops the centre of the work cube to the native v
    subroutine ifft_crop( self, v )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(out)   :: v(self%box, self%box, self%box)
        real(real32) :: scale
        integer      :: j, k, o, box, status
        call self%plan_bwd%c2r_3d(self%cwork, self%rwork, status)
        call note_fftw(self, status)
        o     = self%pad_off
        box   = self%box
        scale = 1._real32 / real(self%boxpd, real32)**3
        !$omp parallel do collapse(2) default(shared) private(j, k) schedule(static) proc_bind(close)
        do k = 1, box
            do j = 1, box
                v(:, j, k) = scale * self%rwork(o+1:o+box, o+j, o+k)
            end do
        end do
        !$omp end parallel do
    end subroutine ifft_crop

    ! the right-hand side before its envelope and support: the unscaled inverse transform of the raw numerator
    ! (kept) and the native cube about its origin, which the transform leaves at voxel 1 of the periodic lattice
    subroutine fold_and_ifft( self, z )
        class(reconstructor), intent(inout)            :: self
        real(real32),         allocatable, intent(out) :: z(:,:,:)
        integer :: cdim(3), h, j, k, pj, pk, box, boxpd, hb, status
        box   = self%box
        boxpd = self%boxpd
        hb    = box / 2
        cdim  = shape(self%cwork)
        !$omp parallel do collapse(2) default(shared) private(h, j, k) schedule(static) proc_bind(close)
        do k = 1, cdim(3)
            do j = 1, cdim(2)
                do h = 1, cdim(1)
                    self%cwork(h, j, k) = self%b_work(h, j, k)
                end do
            end do
        end do
        !$omp end parallel do
        call tick(self, P_ELEM)
        call self%plan_bwd%c2r_3d(self%cwork, self%rwork, status)
        call note_fftw(self, status)
        call tick(self, P_FFT)
        allocate(z(box, box, box))
        !$omp parallel do collapse(2) default(shared) private(j, k, pj, pk) schedule(static) proc_bind(close)
        do k = 1, box
            do j = 1, box
                pk = modulo(k - 1 - hb, boxpd) + 1
                pj = modulo(j - 1 - hb, boxpd) + 1
                z(1:hb, j, k)     = self%rwork(boxpd-hb+1:boxpd, pj, pk)
                z(hb+1:box, j, k) = self%rwork(1:hb, pj, pk)
            end do
        end do
        !$omp end parallel do
    end subroutine fold_and_ifft

    ! v = E^-1 v, the reciprocal envelope
    pure subroutine deapod_mul( self, v )
        class(reconstructor), intent(in)    :: self
        real(real32),         intent(inout) :: v(self%box, self%box, self%box)
        v = v * self%invenv
    end subroutine deapod_mul

    ! pass 2 on the host: the preconditioner's guarded reciprocal on the shells the data reach (zero below a
    ! shell's threshold and beyond them), and the raw density the kernel keeps, inside its shell limit
    subroutine finalize_density_accum_host( self, rho_accum, shthr, shfloor, l_kernel )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: rho_accum(:,:,:), shthr(0:), shfloor(0:)
        logical,              intent(in)    :: l_kernel
        integer      :: cdim(3), h, k, m, sh, rho_lim, khat_lim, work_lim
        real(real32) :: denom, rval
        cdim     = shape(self%cwork)
        rho_lim  = self%padf * self%Rnat
        khat_lim = kernel_shell_limit(self)
        work_lim = rho_lim
        if( l_kernel ) work_lim = max(work_lim, khat_lim)
        if( allocated(self%precond) ) deallocate(self%precond)
        allocate(self%precond(cdim(1), cdim(2), cdim(3)), source=0._real32)
        if( l_kernel )then
            if( allocated(self%Khat) ) deallocate(self%Khat)
            allocate(self%Khat(cdim(1), cdim(2), cdim(3)), source=0._real32)
        endif
        !$omp parallel do collapse(2) default(shared) private(h, k, m, sh, denom, rval) schedule(static) &
        !$omp proc_bind(close)
        do m = 1, cdim(3)
            do k = 1, cdim(2)
                do h = 1, cdim(1)
                    sh = nint(sqrt(real((h - 1)**2 + signed_index(k, self%boxpd)**2 + signed_index(m, self%boxpd)**2, &
                                        real64)))
                    if( sh > work_lim ) cycle
                    if( l_kernel .and. sh <= khat_lim ) self%Khat(h, k, m) = rho_accum(h, k, m)
                    if( sh <= rho_lim )then
                        rval  = max(rho_accum(h, k, m), 0._real32)
                        denom = 0._real32
                        if( rval >= shthr(sh) ) denom = rval + shfloor(sh)
                        if( denom > 0._real32 ) self%precond(h, k, m) = 1._real32 / denom
                    endif
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine finalize_density_accum_host

    ! the kernel spectrum before its scale, on the host: the kept density's inverse transform with the deposition
    ! envelope divided out, transformed again; the real part
    subroutine finalize_khat_host( self )
        class(reconstructor), intent(inout) :: self
        real(real32) :: dep(self%boxpd), scale
        integer      :: cdim(3), i, j, k, status
        cdim  = shape(self%cwork)
        dep   = real(self%dep1d, real32)
        scale = 1._real32 / real(self%boxpd, real32)**3
        !$omp parallel do collapse(3) default(shared) private(i, j, k) schedule(static) proc_bind(close)
        do k = 1, cdim(3)
            do j = 1, cdim(2)
                do i = 1, cdim(1)
                    self%cwork(i, j, k) = cmplx(self%Khat(i, j, k), 0._real32, real32)
                end do
            end do
        end do
        !$omp end parallel do
        call tick(self, P_ELEM)
        call self%plan_bwd%c2r_3d(self%cwork, self%rwork, status)
        call note_fftw(self, status)
        call tick(self, P_FFT)
        !$omp parallel do default(shared) private(k) schedule(static) proc_bind(close)
        do k = 1, self%boxpd
            call divide_deposition_plane(self%rwork, dep, k)
        end do
        !$omp end parallel do
        call tick(self, P_ELEM)
        call self%plan_fwd%r2c_3d(self%rwork, self%cwork, status)
        call note_fftw(self, status)
        call tick(self, P_FFT)
        !$omp parallel do collapse(3) default(shared) private(i, j, k) schedule(static) proc_bind(close)
        do k = 1, cdim(3)
            do j = 1, cdim(2)
                do i = 1, cdim(1)
                    self%Khat(i, j, k) = scale * real(self%cwork(i, j, k))
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine finalize_khat_host

    ! divides the deposition envelope dep(i) dep(j) dep(k) out of plane k of a real-space kernel on the padded
    ! lattice, zero where the envelope vanishes; serial, the caller threads over the planes
    pure subroutine divide_deposition_plane( r, dep, k )
        real(real32), intent(inout) :: r(:,:,:)
        real(real32), intent(in)    :: dep(:)
        integer,      intent(in)    :: k
        real(real32) :: depval
        integer      :: i, j
        do j = 1, size(dep)
            do i = 1, size(dep)
                depval = dep(i) * dep(j) * dep(k)
                if( abs(depval) > real(PCG_ENVELOPE_FLOOR, real32) )then
                    r(i, j, k) = r(i, j, k) / depval
                else
                    r(i, j, k) = 0._real32
                endif
            end do
        end do
    end subroutine divide_deposition_plane

    ! the host engine's solve from the start in x against the host backend's right-hand side, the seconds counted
    subroutine solve_accum_host( self, x, options, result )
        class(reconstructor),     target, intent(inout) :: self
        real(real32),             target, intent(inout) :: x(self%box, self%box, self%box)
        type(pcg_solver_options), intent(in)            :: options
        type(pcg_solver_outcome), intent(out)           :: result
        type(reconstructor_host_adapter)  :: op
        real(real32), contiguous, pointer :: x_flat(:), b_flat(:)
        real(real64)                      :: t0
        t0 = clock_s()
        op%client => self
        x_flat(1:self%box**3) => x
        b_flat(1:self%box**3) => self%b_rhs
        call pcg_host_solve(op, b_flat, x_flat, options, result)
        self%stage_s(3) = self%stage_s(3) + clock_s() - t0
    end subroutine solve_accum_host

    integer function host_vector_size( self ) result(n)
        class(reconstructor_host_adapter), intent(in) :: self
        n = 0
        if( associated(self%client) ) n = self%client%box**3
    end function host_vector_size

    ! y = H x by the client's apply_normal; zero where the client refuses, which the engine ends as indefinite
    subroutine host_vector_apply( self, x, y )
        class(reconstructor_host_adapter), intent(inout)                   :: self
        real(real32),                      contiguous, target, intent(in)  :: x(:)
        real(real32),                      contiguous, target, intent(out) :: y(:)
        real(real32), pointer     :: x3(:,:,:), y3(:,:,:)
        real(real32), allocatable :: hp(:,:,:)
        x3(1:self%client%box, 1:self%client%box, 1:self%client%box) => x
        y3(1:self%client%box, 1:self%client%box, 1:self%client%box) => y
        hp = self%client%apply_normal(x3)
        if( size(hp) == size(y) )then
            y3 = hp
        else
            y = 0._real32
        endif
    end subroutine host_vector_apply

    subroutine host_vector_precond( self, r, z )
        class(reconstructor_host_adapter), intent(inout)                   :: self
        real(real32),                      contiguous, target, intent(in)  :: r(:)
        real(real32),                      contiguous, target, intent(out) :: z(:)
        real(real32), pointer :: r3(:,:,:), z3(:,:,:)
        r3(1:self%client%box, 1:self%client%box, 1:self%client%box) => r
        z3(1:self%client%box, 1:self%client%box, 1:self%client%box) => z
        z3 = self%client%apply_precond(r3)
    end subroutine host_vector_precond

    real(real64) function host_vector_dot( self, a, b ) result(value)
        class(reconstructor_host_adapter), intent(in)                     :: self
        real(real32),                      contiguous, target, intent(in) :: a(:), b(:)
        real(real32), pointer :: a3(:,:,:), b3(:,:,:)
        a3(1:self%client%box, 1:self%client%box, 1:self%client%box) => a
        b3(1:self%client%box, 1:self%client%box, 1:self%client%box) => b
        value = self%client%dot_real_volume(a3, b3)
    end function host_vector_dot

    ! x = window u, the shipped map
    pure subroutine window_mul( self, v )
        class(reconstructor), intent(in)    :: self
        real(real32),         intent(inout) :: v(self%box, self%box, self%box)
        if( .not. self%l_mask ) return
        v = v * self%window
    end subroutine window_mul

    ! a shipped map as a start: u = x / window where the window is at least PCG_SUPPORT_DIV_MIN, zero elsewhere
    pure subroutine window_div( self, v )
        class(reconstructor), intent(in)    :: self
        real(real32),         intent(inout) :: v(self%box, self%box, self%box)
        if( .not. self%l_mask ) return
        where( self%window >= PCG_SUPPORT_DIV_MIN )
            v = v / self%window
        elsewhere
            v = 0._real32
        end where
    end subroutine window_div

    ! solves against the right-hand side of end_accum from x (a shipped map, zero for a cold start), returning the
    ! shipped map in x; maxits 50 and rtol 1e-4 by default (rtol <= 0: exactly maxits); start_max_rel_resid: a
    ! non-zero start worse than it is replaced by zero. A refusal leaves x as it came (message)
    subroutine solve_accum( self, x, maxits, rtol, rel_res_hist, niters, outcome, start_max_rel_resid )
        class(reconstructor),     target, intent(inout)              :: self
        real(real32),             intent(inout)                      :: x(:,:,:)
        integer,                  optional, intent(in)               :: maxits
        real(real32),             optional, intent(in)               :: rtol
        real(real32),             allocatable, optional, intent(out) :: rel_res_hist(:)
        integer,                  optional, intent(out)              :: niters
        type(pcg_solver_outcome), optional, intent(out)              :: outcome
        real(real32),             optional, intent(in)               :: start_max_rel_resid
        type(pcg_solver_options)  :: options
        type(pcg_solver_outcome)  :: result
        real(real32), allocatable :: x0(:,:,:)
        real(real64)              :: t0
        if( .not. self%l_rhs )then
            self%msg = 'reconstructor%solve_accum: refused: end_accum has not been called'
            return
        endif
        if( any(shape(x) /= self%box) )then
            self%msg = 'reconstructor%solve_accum: refused: x is (box, box, box)'
            return
        endif
        options%maxits = 50
        if( present(maxits) ) options%maxits = maxits
        options%rtol = 1.e-4_real32
        if( present(rtol) ) options%rtol = rtol
        options%xtol             = PCG_XTOL
        options%residual_replace = PCG_RESID_REPLACE
        if( present(start_max_rel_resid) ) options%start_max_rel_residual = start_max_rel_resid
        x0 = x
        call self%window_div(x)
        if( self%l_mlx )then
            call solve_accum_mlx(self, x, options, present(outcome), result)
        else
            call solve_accum_host(self, x, options, result)
        endif
        if( self%solve_stopped(result, present(outcome)) )then
            self%msg = 'reconstructor%solve_accum: the solve stopped: '//trim(result%stop_reason)
            x = x0
        else
            t0 = clock_s()
            call self%window_mul(x)
            self%stage_s(4) = self%stage_s(4) + clock_s() - t0
        endif
        if( present(niters) ) niters = result%iteration_count
        if( present(rel_res_hist) )then
            if( allocated(result%rel_residual_history) ) rel_res_hist = result%rel_residual_history
        endif
        if( present(outcome) ) outcome = result
    end subroutine solve_accum

    ! SIMPLE's absolute ridge, as the operator applies it
    pure real(real32) function get_effective_lambda( self )
        class(reconstructor), intent(in) :: self
        get_effective_lambda = self%lambda
    end function get_effective_lambda

    ! the hard support (ones without one)
    subroutine get_solve_support( self, supp )
        class(reconstructor), intent(in)               :: self
        real(real32),         allocatable, intent(out) :: supp(:,:,:)
        if( self%l_mask )then
            supp = self%mask
        else
            allocate(supp(self%box, self%box, self%box), source=1._real32)
        endif
    end subroutine get_solve_support

    ! host copies of the kernel's and the preconditioner's spectra, (box + 1, boxpd, boxpd), after end_accum
    subroutine copy_spectra( self, khat, pre )
        class(reconstructor), intent(in)  :: self
        real(real32),         intent(out) :: khat(:,:,:), pre(:,:,:)
        khat = 0._real32
        pre  = 0._real32
        if( self%l_mlx )then
            call copy_spectra_mlx(self, khat, pre)
        else
            if( allocated(self%Khat) ) khat = self%Khat
            if( allocated(self%precond) ) pre = self%precond
        endif
    end subroutine copy_spectra

    ! host copies of the right-hand side (after end_accum), the envelope and its reciprocal, (box, box, box)
    subroutine copy_volumes( self, b_rhs, env, invenv )
        class(reconstructor), intent(in)  :: self
        real(real32),         intent(out) :: b_rhs(:,:,:), env(:,:,:), invenv(:,:,:)
        b_rhs = 0._real32
        if( self%l_mlx )then
            call copy_volumes_mlx(self, b_rhs)
        else
            if( allocated(self%b_rhs) ) b_rhs = self%b_rhs
        endif
        env    = self%env
        invenv = self%invenv
    end subroutine copy_volumes

    ! the reason of the last refusal ('' when there was none)
    function message( self ) result(msg)
        class(reconstructor), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

    ! the seconds since new of: the density's statistics with the finalisation's graph (the whole finalisation
    ! on the host backend), its wait, the engine (with its waits), the map's copy and window
    function stage_seconds( self ) result(s)
        class(reconstructor), intent(in) :: self
        real(real64) :: s(NSTAGES)
        s = self%stage_s
    end function stage_seconds

    ! the host's waits for the device since new: one per finalisation, the engine's, one per map copied
    integer function host_waits( self )
        class(reconstructor), intent(in) :: self
        host_waits = self%nwaits
    end function host_waits

    ! the profile of end_accum's parts on (its seconds zeroed) or off; off, end_accum runs as it does without it
    subroutine set_profile( self, l_on )
        class(reconstructor), intent(inout) :: self
        logical,              intent(in)    :: l_on
        self%l_prof = l_on
        self%part_s = 0._real64
    end subroutine set_profile

    ! the parts' names and their seconds since set_profile
    subroutine profile_seconds( self, names, s )
        class(reconstructor), intent(in)               :: self
        character(len=:),     allocatable, intent(out) :: names(:)
        real(real64),         allocatable, intent(out) :: s(:)
        allocate(character(len=len(PART_NAMES)) :: names(NPARTS))
        names = PART_NAMES
        s = self%part_s
    end subroutine profile_seconds

    ! under the profile: the seconds since the part clock's last reading added to part ip, the clock read again
    subroutine tick( self, ip )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: ip
        real(real64) :: t
        if( .not. self%l_prof ) return
        t              = clock_s()
        self%part_s(ip) = self%part_s(ip) + t - self%t_part
        self%t_part    = t
    end subroutine tick

    ! under the profile: the graph which (1 the right-hand side, 2 the preconditioner) evaluated apart, its wait
    ! charged to part ip; status non-zero on a failure, whose reason is the glue's refusal or a failed evaluation
    subroutine profile_wait( self, which, ip, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: which, ip
        integer,              intent(out)   :: status
        character(len=:), allocatable :: before
        before = self%message()
        status = 1
        call profile_eval_mlx(self, which, status)
        if( status /= 0 .and. self%message() == before ) self%msg = 'reconstructor%end_accum: a profiled '// &
            &'part failed to evaluate'
        call tick(self, ip)
    end subroutine profile_wait

    ! the operator the engine solves with, as the opaque device state, for a caller that works on device vectors
    ! (a tester, a benchmark): the glue's adapter, bound to this reconstructor, which must outlive it. The holder
    ! calls kill on it before it deallocates. Not allocated on a refusal (message), as on the host backend, whose
    ! operator is the five host procedures
    subroutine get_pcg_operator( self, op )
        class(reconstructor), target, intent(inout)    :: self
        class(device_work),   allocatable, intent(out) :: op
        if( self%l_mlx )then
            call get_pcg_operator_mlx(self, op)
        else
            self%msg = 'reconstructor%get_pcg_operator: '//NO_DEVICE_OPERATOR
        endif
    end subroutine get_pcg_operator

    ! whether a solve is given up, x left as it came: the engine did not run or refused, or it stopped on an
    ! indefinite product that the caller did not ask to see (l_outcome: the caller takes the outcome)
    logical function solve_stopped( result, l_outcome )
        type(pcg_solver_outcome), intent(in) :: result
        logical,                  intent(in) :: l_outcome
        solve_stopped = refused(result)
        if( trim(result%stop_reason) == PCG_STOP_INDEFINITE .and. .not. l_outcome ) solve_stopped = .true.
    end function solve_stopped

    ! whether the engine did not run, or refused the solve before iterating
    logical function refused( outcome )
        type(pcg_solver_outcome), intent(in) :: outcome
        select case( trim(outcome%stop_reason) )
            case( 'not_started', 'size_differs', 'options_invalid', 'zero_rhs', 'nonpositive_rz' )
                refused = .true.
            case default
                refused = .false.
        end select
    end function refused

    ! the signed index -m/2 .. m/2 - 1 at position i of a lattice of m
    pure integer function signed_index( i, m ) result(g)
        integer, intent(in) :: i, m
        g = i - 1
        if( g >= m / 2 ) g = g - m
    end function signed_index

    ! SIMPLE's Kaiser-Bessel window at d, I0(beta sqrt(1 - (d / KBWINSZ)**2)) with beta of the window's width
    ! 2 KBWINSZ and oversampling KBALPHA; I0 by its power series to double-precision convergence
    pure real(real64) function kb_window( d ) result(k)
        real(real64), intent(in) :: d
        real(real64) :: beta, wid, x, term
        integer      :: j
        wid  = 2._real64 * real(KBWINSZ, real64)
        beta = PI * sqrt((wid / real(KBALPHA, real64))**2 * (real(KBALPHA, real64) - 0.5_real64)**2 - 0.8_real64)
        x    = beta * sqrt(max(0._real64, 1._real64 - (d / real(KBWINSZ, real64))**2))
        k    = 1._real64
        term = 1._real64
        do j = 1, 200
            term = term * (x / 2._real64)**2 / real(j, real64)**2
            k    = k + term
            if( term < epsilon(1._real64) * k ) exit
        end do
    end function kb_window

    real(real64) function clock_s()
        integer(int64) :: c, rate
        call system_clock(c, rate)
        clock_s = real(c, real64) / real(rate, real64)
    end function clock_s

end module mlxf_toy_reconstructor
