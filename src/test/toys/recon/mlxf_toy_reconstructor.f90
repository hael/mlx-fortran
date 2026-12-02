!@descr: the toy reconstructor (test only): a miniature of SIMPLE's gridding insertion of prepared planes into the expanded accumulators
! The type, its procedures and their dummy arguments carry SIMPLE's names; scripts/toy_mirror.txt lists each as
! mirrored or as an addition. The expanded accumulators span h = -3 .. n/2 + 2 and k, m = -(n/2 + 2) .. n/2 + 2 on
! the native lattice; a pixel deposits 4 w c and w q through three window taps per axis, as SIMPLE's
! insert_plane_oversamp does. The host route is SIMPLE's loop in single precision under OpenMP (the colours of the h
! lines), with every a b + c pinned to one rounding; a batch is inserted by slabs of the lattice, one owner each, to
! the same bits. All MLX state is the component ws, made in new_accumulator and released in kill; this module
! imports no MLX name, and the glue submodule mlxf_toy_reconstructor_mlx holds what needs the device.
module mlxf_toy_reconstructor
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_fma
use mlxf_test_defs,       only: KBWINSZ, KBALPHA, REC_DATA_TINY, REC_RHO_FLOOR, REC_ROT_TOL, REC_PULL_TILE, &
                                REC_SLABS_PER_THR, REC_SLAB_MAX_LOAD, REC_SLAB_MIN_THR, parameters, fplane_type, ori, &
                                sym, slab_layout
use mlxf_toy_device_work, only: device_work
implicit none

public :: reconstructor
private

real(real64),     parameter :: PI          = acos(-1._real64)
! the padding factor of the prepared planes' limits, and the window's polynomial terms
integer,          parameter :: PADF        = 2
integer,          parameter :: NCOEF       = 15
! the slabs' line cut, SIMPLE's: a window reaches a slab when the sample's coordinate along the axis lies within
! its taps' reach of it, SLAB_MARGIN added; a line whose coordinate moves less than SLAB_FLAT per k is not cut
real(real64),     parameter :: SLAB_MARGIN = 0.75_real64
real(real64),     parameter :: SLAB_FLAT   = 1.e-3_real64
! the driver's stages timed: object construction, packing on the host, upload and submission, the insertion's
! evaluation (the host's waits), compression, the copy out
integer,          parameter :: NSTAGES     = 6
! what a procedure answers before new_accumulator
character(len=*), parameter :: NOT_MADE    = 'refused: no accumulators (new_accumulator first)'

! SIMPLE's members under SIMPLE's names, for the members the toy has: the box, the Nyquist index, the window's
! width in taps, the Friedel limits and the expanded bounds, the expanded accumulators (public, as SIMPLE's, on the
! host route), the packed numerator and density of the stored half (the image's cmat and rho). The toy's own:
! coef, the window's coefficients; nthr, the host team; l_* the state flags; nbatches and nwaits, the batches
! inserted and the host's waits; stage_s, the seconds of the driver's stages; msg, the reason of the last refusal; l_mlx, the backend taken at
! new_accumulator; ws, the device state
type :: reconstructor
    private
    integer,                         public :: box  = 0
    integer,                         public :: nyq  = 0
    integer,                         public :: wdim = 0
    integer,                         public :: lims(3, 2)     = 0
    integer,                         public :: ldim_exp(3, 2) = 0
    complex(real32),    allocatable, public :: cmat_exp(:,:,:)
    real(real32),       allocatable, public :: rho_exp(:,:,:)
    complex(real32),    allocatable         :: cmat(:,:,:)
    real(real32),       allocatable         :: rho(:,:,:)
    real(real32)                            :: coef(0:NCOEF+1) = 0._real32
    integer                                 :: nthr        = 1
    logical                                 :: exists      = .false.
    logical                                 :: l_exp       = .false.
    logical                                 :: l_compressed = .false.
    logical                                 :: l_mlx       = .false.
    integer                                 :: nbatches    = 0
    integer                                 :: nwaits      = 0
    integer                                 :: nkernels    = 0
    real(real64)                            :: stage_s(NSTAGES) = 0._real64
    character(len=:),   allocatable         :: msg
    class(device_work), allocatable         :: ws
  contains
    procedure          :: new_accumulator
    procedure          :: reset_exp
    procedure          :: insert_plane_oversamp
    procedure          :: insert_planes_batch
    procedure          :: insert_planes_slabs
    procedure          :: compress_exp
    procedure          :: sampl_dens_correct
    procedure          :: dealloc_exp
    procedure          :: kill
    procedure          :: get_cmat_rho
    procedure          :: get_exp
    procedure          :: message
    procedure          :: host_waits
    procedure          :: set_insert_form
    procedure          :: stage_seconds
    procedure          :: kernels_made
    procedure, private :: check_batch
    procedure, private :: insert_host
    procedure, private :: check_planes
    procedure, private :: slab_rule
    final              :: reconstructor_final
end type reconstructor

! MLX: the glue procedures, private to the class. A host procedure's whole knowledge of the device is a guarded
! call of its <name>_mlx; the bodies are in the glue submodule mlxf_toy_reconstructor_mlx, which alone imports
! the workspace, and which a build without MLX compiles as stubs that refuse with "built without MLX"
interface
    ! the device state of new accumulators of the box: the zero grids, the window, the maps of the disc's pixels
    module subroutine new_accumulator_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
    end subroutine new_accumulator_mlx

    module subroutine reset_exp_mlx( self )
        class(reconstructor), intent(inout) :: self
    end subroutine reset_exp_mlx

    ! a batch of prepared planes added to the grids: the planes' halves k <= 0 (2 nyq + 1, nyq + 1, nplanes), the
    ! copies' rotation rows (2, 3, ncopies) in the order plane, then copy, and the copies' weights; submitted, the
    ! previous batch waited for first
    module subroutine insert_planes_batch_mlx( self, cpl, qpl, rows, wts )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(in)    :: cpl(:,:,:)
        real(real32),         intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
    end subroutine insert_planes_batch_mlx

    ! the host's wait for the batch in flight
    module subroutine wait_exp_mlx( self )
        class(reconstructor), intent(inout) :: self
    end subroutine wait_exp_mlx

    ! the device's form of the insertion (REC_FORMS)
    module subroutine set_insert_form_mlx( self, form, tile, refuse )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: form, tile(3)
        logical, optional,    intent(in)    :: refuse
    end subroutine set_insert_form_mlx

    module subroutine compress_exp_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
    end subroutine compress_exp_mlx

    module subroutine sampl_dens_correct_mlx( self, status )
        class(reconstructor), intent(inout) :: self
        integer,              intent(out)   :: status
    end subroutine sampl_dens_correct_mlx

    ! the packed half copied to the host (one wait)
    module subroutine get_cmat_rho_mlx( self, cmat, rho, status )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(inout) :: cmat(:,:,:)
        real(real32),         intent(inout) :: rho(:,:,:)
        integer,              intent(out)   :: status
    end subroutine get_cmat_rho_mlx

    ! the expanded accumulators copied to the host (one wait)
    module subroutine get_exp_mlx( self, cmat_exp, rho_exp, status )
        class(reconstructor), intent(inout) :: self
        complex(real32),      intent(inout) :: cmat_exp(:,:,:)
        real(real32),         intent(inout) :: rho_exp(:,:,:)
        integer,              intent(out)   :: status
    end subroutine get_exp_mlx
end interface

contains

    ! accumulators of the box params%box (even, at least 4) on the backend params%l_mlx names, expanded when expand;
    ! a refusal (message) leaves no accumulators
    subroutine new_accumulator( self, params, expand )
        class(reconstructor), intent(inout) :: self
        type(parameters),     intent(in)    :: params
        logical,              intent(in)    :: expand
        character(len=:), allocatable :: refusal
        real(real64)                  :: t0
        integer                       :: st, dim
        call self%kill()
        if( params%box < 4 .or. modulo(params%box, 2) /= 0 )then
            self%msg = 'reconstructor%new_accumulator: refused: the box is even and at least 4'
            return
        endif
        self%box  = params%box
        self%nyq  = params%box / 2
        self%nthr = max(1, params%nthr)
        self%wdim = ceiling(2._real32 * KBWINSZ)
        self%lims = 0
        self%lims(1, :) = [0, self%nyq]
        self%lims(2, :) = [-self%nyq, self%nyq - 1]
        self%lims(3, :) = [-self%nyq, self%nyq - 1]
        dim = maxval(abs(self%lims)) + ceiling(KBWINSZ)
        self%ldim_exp(1, :) = [self%lims(1, 1) - self%wdim, dim]
        self%ldim_exp(2, :) = [-dim, dim]
        self%ldim_exp(3, :) = [-dim, dim]
        self%coef  = window_coefficients()
        self%l_mlx = params%l_mlx
        t0         = clock_s()
        if( self%l_mlx )then
            call new_accumulator_mlx(self, st)
            if( st /= 0 )then
                refusal = self%message()
                call self%kill()
                self%msg = refusal
                return
            endif
        endif
        self%exists = .true.
        if( expand ) call self%reset_exp()
        self%stage_s(1) = self%stage_s(1) + (clock_s() - t0)
    end subroutine new_accumulator

    ! the expanded accumulators zeroed (allocated when absent)
    subroutine reset_exp( self )
        class(reconstructor), intent(inout) :: self
        if( .not. self%exists )then
            self%msg = 'reconstructor%reset_exp: '//NOT_MADE
            return
        endif
        if( self%l_mlx )then
            call reset_exp_mlx(self)
        else
            if( .not. allocated(self%cmat_exp) ) allocate(self%cmat_exp(self%ldim_exp(1, 1):self%ldim_exp(1, 2), &
                &self%ldim_exp(2, 1):self%ldim_exp(2, 2), self%ldim_exp(3, 1):self%ldim_exp(3, 2)), &
                &self%rho_exp(self%ldim_exp(1, 1):self%ldim_exp(1, 2), self%ldim_exp(2, 1):self%ldim_exp(2, 2), &
                &self%ldim_exp(3, 1):self%ldim_exp(3, 2)))
            self%cmat_exp = (0._real32, 0._real32)
            self%rho_exp  = 0._real32
        endif
        self%l_exp        = .true.
        self%l_compressed = .false.
    end subroutine reset_exp

    ! one prepared plane fpl inserted at orientation o and its symmetry copies under se, with the weight w (one
    ! when absent); on the host SIMPLE's loop with its colours, on the device a batch of one plane
    subroutine insert_plane_oversamp( self, se, o, fpl, w )
        class(reconstructor),   intent(inout) :: self
        type(sym),              intent(in)    :: se
        type(ori),              intent(in)    :: o
        type(fplane_type),      intent(in)    :: fpl
        real(real32), optional, intent(in)    :: w
        real(real32), allocatable :: rmats(:,:,:,:)
        type(ori)                 :: os(1)
        type(fplane_type)         :: fpls(1)
        real(real32)              :: ws(1)
        os(1)   = o
        fpls(1) = fpl
        ws(1)   = 1._real32
        if( present(w) ) ws(1) = w
        if( self%l_mlx )then
            call self%insert_planes_batch(se, os, fpls, ws)
            return
        endif
        if( .not. self%check_batch(se, os, fpls, rmats) ) return
        call self%insert_host(rmats(:, :, :, 1), ws(1), fpls(1))
        self%nbatches = self%nbatches + 1
    end subroutine insert_plane_oversamp

    ! the planes fpls(i) at orientations os(i) with the weights ws(i), and their symmetry copies under se, added in
    ! order: update_state_half_rec's batch, on the device one submission, on the host by the slabs of slab_rule with
    ! the team across the batch, or plane by plane; nslabs and axis report the slabs taken (0: plane by plane)
    subroutine insert_planes_batch( self, se, os, fpls, ws, nslabs, axis )
        class(reconstructor), intent(inout) :: self
        type(sym),            intent(in)    :: se
        type(ori),            intent(in)    :: os(:)
        type(fplane_type),    intent(in)    :: fpls(:)
        real(real32),         intent(in)    :: ws(:)
        integer, optional,    intent(out)   :: nslabs, axis
        type(slab_layout)            :: lay
        complex(real32), allocatable :: cpl(:,:,:)
        real(real32),    allocatable :: qpl(:,:,:), rmats(:,:,:,:), wts(:)
        real(real64)                 :: t0
        integer                      :: nb, ns, i, s, j
        if( present(nslabs) ) nslabs = 0
        if( present(axis) ) axis = 0
        t0 = clock_s()
        if( size(ws) /= size(os) )then
            self%msg = 'reconstructor%insert_planes_batch: refused: the orientations and the weights do not agree in '// &
                &'number'
            return
        endif
        if( .not. self%check_batch(se, os, fpls, rmats) ) return
        nb = size(os)
        ns = se%nsym
        if( .not. self%l_mlx )then
            if( self%nthr >= REC_SLAB_MIN_THR .and. nb > 0 ) lay = self%slab_rule(rmats)
            if( lay%axis > 0 )then
                call self%insert_planes_slabs(rmats, fpls, ws, lay)
                if( present(nslabs) ) nslabs = size(lay%slab_lo) - 1
                if( present(axis) ) axis = lay%axis
            else
                do i = 1, nb
                    call self%insert_host(rmats(:, :, :, i), ws(i), fpls(i))
                end do
                self%nbatches = self%nbatches + 1
            endif
            return
        endif
        allocate(cpl(2 * self%nyq + 1, self%nyq + 1, nb), qpl(2 * self%nyq + 1, self%nyq + 1, nb), wts(nb * ns))
        do i = 1, nb
            cpl(:, :, i) = fpls(i)%cmplx_plane(-self%nyq:self%nyq, -self%nyq:0)
            qpl(:, :, i) = fpls(i)%ctfsq_plane(-self%nyq:self%nyq, -self%nyq:0)
            do s = 1, ns
                j      = s + ns * (i - 1)
                wts(j) = ws(i)
            end do
        end do
        self%stage_s(2) = self%stage_s(2) + (clock_s() - t0)
        t0 = clock_s()
        call wait_exp_mlx(self)
        self%stage_s(4) = self%stage_s(4) + (clock_s() - t0)
        t0 = clock_s()
        call insert_planes_batch_mlx(self, cpl, qpl, reshape(rmats(1:2, :, :, :), [2, 3, ns * nb]), wts)
        self%stage_s(3) = self%stage_s(3) + (clock_s() - t0)
        self%nbatches = self%nbatches + 1
    end subroutine insert_planes_batch

    ! SIMPLE's slab rule for the rotations rmats(:,:,isym,irec) at the team self%nthr: min(n/3, REC_SLABS_PER_THR
    ! nthr) slabs of equal thickness along the index (2 or 3) whose heaviest slab holds the smaller estimated share
    ! of a plane, the third on a tie; no slab (axis 0) where that share times the team exceeds REC_SLAB_MAX_LOAD
    function slab_rule( self, rmats ) result(lay)
        class(reconstructor), intent(in) :: self
        real(real32),         intent(in) :: rmats(:,:,:,:)
        type(slab_layout) :: lay
        real(real64)      :: fload(2), t, den
        integer           :: n, nsl, ax, irec, isym, a, i
        ! the second and third index have the same layers; a slab is never thinner than the window
        n   = self%ldim_exp(2, 2) - self%ldim_exp(2, 1) + 1
        nsl = 1
        if( self%nthr > 1 ) nsl = max(1, min(n / 3, REC_SLABS_PER_THR * self%nthr))
        ax  = 3
        if( nsl > 1 )then
            ! a plane's share in the heaviest slab: min(1, 2 t / (pi R s)), s the sine of the angle between the
            ! plane's normal (the third row) and the axis
            t     = real(n, real64) / real(nsl, real64)
            fload = 0._real64
            do irec = 1, size(rmats, 4)
                do isym = 1, size(rmats, 3)
                    do a = 2, 3
                        den = PI * real(self%nyq, real64) * sqrt(max(0._real64, 1._real64 - &
                            &real(rmats(3, a, isym, irec), real64)**2))
                        if( den <= 2._real64 * t )then
                            fload(a - 1) = fload(a - 1) + 1._real64
                        else
                            fload(a - 1) = fload(a - 1) + 2._real64 * t / den
                        endif
                    end do
                end do
            end do
            if( fload(1) < fload(2) ) ax = 2
            if( fload(ax - 1) / real(size(rmats, 3) * size(rmats, 4), real64) * real(self%nthr, real64) > &
                &REC_SLAB_MAX_LOAD ) return
        endif
        lay%axis = ax
        allocate(lay%slab_lo(nsl + 1))
        do i = 1, nsl + 1
            lay%slab_lo(i) = self%ldim_exp(ax, 1) + ((i - 1) * n) / nsl
        end do
    end function slab_rule

    ! the batch's refusals (no accumulators, a point group without its matrices, a plane of another box or without
    ! its halves, rows that are not a rotation's) and its copies' rotations rmats(3, 3, nsym, nplanes): the
    ! particle's matrix times each operator, in double precision rounded once
    logical function check_batch( self, se, os, fpls, rmats )
        class(reconstructor),      intent(inout) :: self
        type(sym),                 intent(in)    :: se
        type(ori),                 intent(in)    :: os(:)
        type(fplane_type),         intent(in)    :: fpls(:)
        real(real32), allocatable, intent(out)   :: rmats(:,:,:,:)
        integer :: i, s, ns
        check_batch = .false.
        if( .not. (self%exists .and. self%l_exp) )then
            self%msg = 'reconstructor%insert_plane_oversamp: '//NOT_MADE
            return
        endif
        ns = se%nsym
        if( ns < 1 .or. .not. allocated(se%rmats) )then
            self%msg = 'reconstructor%insert_plane_oversamp: refused: the point group has no operators'
            return
        endif
        if( size(se%rmats, 3) < ns .or. size(os) /= size(fpls) )then
            self%msg = 'reconstructor%insert_plane_oversamp: refused: the operators, orientations and planes do not '// &
                &'agree in number'
            return
        endif
        allocate(rmats(3, 3, ns, size(os)))
        do i = 1, size(os)
            do s = 1, ns
                rmats(:, :, s, i) = real(matmul(real(os(i)%rmat, real64), real(se%rmats(:, :, s), real64)), real32)
            end do
        end do
        check_batch = self%check_planes('reconstructor%insert_plane_oversamp: ', rmats, fpls)
    end function check_batch

    ! the records' refusals, with the caller's name proc: a plane of another box or without its halves, a copy's
    ! first two rows (the plane's axes) that are not a rotation's
    logical function check_planes( self, proc, rmats, fpls )
        class(reconstructor), intent(inout) :: self
        character(len=*),     intent(in)    :: proc
        real(real32),         intent(in)    :: rmats(:,:,:,:)
        type(fplane_type),    intent(in)    :: fpls(:)
        real(real32) :: r1(3), r2(3)
        integer      :: i, s
        check_planes = .false.
        do i = 1, size(fpls)
            if( fpls(i)%nyq /= self%nyq .or. .not. allocated(fpls(i)%cmplx_plane) .or. &
                &.not. allocated(fpls(i)%ctfsq_plane) )then
                self%msg = proc//'refused: a plane of another box'
                return
            endif
            if( lbound(fpls(i)%cmplx_plane, 1) > -self%nyq .or. ubound(fpls(i)%cmplx_plane, 1) < self%nyq .or. &
                &lbound(fpls(i)%cmplx_plane, 2) > -self%nyq .or. ubound(fpls(i)%cmplx_plane, 2) < 0 )then
                self%msg = proc//'refused: a plane of another box'
                return
            endif
            do s = 1, size(rmats, 3)
                r1 = rmats(1, :, s, i)
                r2 = rmats(2, :, s, i)
                if( abs(dot_product(r1, r1) - 1._real32) > REC_ROT_TOL .or. abs(dot_product(r2, r2) - 1._real32) > REC_ROT_TOL &
                    &.or. abs(dot_product(r1, r2)) > REC_ROT_TOL )then
                    self%msg = proc//'refused: rows that are not a rotation''s'
                    return
                endif
            end do
        end do
        check_planes = .true.
    end function check_planes

    ! SIMPLE's insertion of one plane's copies on the host in single precision: per copy, the colours of the h
    ! lines (lines of one colour too far apart to share a voxel) under the team, then k ascending; a pixel's three
    ! taps per axis at nint(loc) - 1 .. + 1, weights normalised by the reciprocal of their sum; copy isym's
    ! rotation is rmats(:, :, isym), whose first two rows span the plane
    subroutine insert_host( self, rmats, w, fpl )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: rmats(:,:,:), w
        type(fplane_type),    intent(in)    :: fpl
        complex(real32) :: comp
        real(real32)    :: source_scale, dens_w, ctfval, loc(3), wt(3, 3), ww, rs, wyz, re, im
        integer         :: fpllims(2, 2), isym, l, h, k, kmax, a, j, ix, iy, iz, stride, nyq_disk, t0(3), hx, ky, mz
        fpllims(1, :) = [ceil_div(fpl%frlims(1, 1), PADF), floor_div(fpl%frlims(1, 2), PADF)]
        fpllims(2, :) = [ceil_div(fpl%frlims(2, 1), PADF), floor_div(fpl%frlims(2, 2), PADF)]
        source_scale  = real(PADF * PADF, real32) * w
        dens_w        = w
        stride        = ceiling(sqrt(3._real32) * real(self%wdim, real32))
        nyq_disk      = self%nyq * (self%nyq + 1)
        !$omp parallel default(shared) private(isym, l, h, k, kmax, comp, ctfval, loc, a, t0, wt, rs, j, ix, iy, iz, &
        !$omp& ww, wyz, re, im, hx, ky, mz) num_threads(self%nthr) proc_bind(close)
        do isym = 1, size(rmats, 3)
            do l = 0, stride - 1
                !$omp do schedule(static, 1)
                do h = fpllims(1, 1) + l, fpllims(1, 2), stride
                    if( h * h > nyq_disk ) cycle
                    kmax = int(sqrt(real(nyq_disk - h * h, real32)))
                    do k = max(fpllims(2, 1), -kmax), min(fpllims(2, 2), kmax)
                        if( k <= 0 )then
                            comp   = fpl%cmplx_plane(h, k)
                            ctfval = fpl%ctfsq_plane(h, k)
                        else
                            comp   = conjg(fpl%cmplx_plane(-h, -k))
                            ctfval = fpl%ctfsq_plane(-h, -k)
                        endif
                        if( abs(real(comp)) + abs(aimag(comp)) <= REC_DATA_TINY .and. ctfval <= REC_DATA_TINY ) cycle
                        comp   = comp * source_scale
                        ctfval = ctfval * dens_w
                        do a = 1, 3
                            loc(a) = ieee_fma(real(k, real32), rmats(2, a, isym), real(h, real32) * rmats(1, a, isym))
                            t0(a)  = nint(loc(a)) - 1
                        end do
                        if( t0(1) + 2 < self%lims(1, 1) ) cycle
                        do a = 1, 3
                            do j = 1, 3
                                wt(j, a) = apod(self%coef, real(t0(a) + j - 1, real32) - loc(a))
                            end do
                            rs        = 1._real32 / (wt(1, a) + wt(2, a) + wt(3, a))
                            wt(:, a)  = wt(:, a) * rs
                        end do
                        do iz = 1, 3
                            mz = t0(3) + iz - 1
                            do iy = 1, 3
                                ky  = t0(2) + iy - 1
                                wyz = wt(iy, 2) * wt(iz, 3)
                                do ix = 1, 3
                                    hx = t0(1) + ix - 1
                                    ww = wt(ix, 1) * wyz
                                    re = ieee_fma(real(comp), ww, real(self%cmat_exp(hx, ky, mz)))
                                    im = ieee_fma(aimag(comp), ww, aimag(self%cmat_exp(hx, ky, mz)))
                                    self%cmat_exp(hx, ky, mz) = cmplx(re, im, real32)
                                    self%rho_exp(hx, ky, mz)  = ieee_fma(ctfval, ww, self%rho_exp(hx, ky, mz))
                                end do
                            end do
                        end do
                    end do
                end do
                !$omp end do
            end do
        end do
        !$omp end parallel
    end subroutine insert_host

    ! SIMPLE's slab worker on the host: the records (copy isym of plane irec at rotation rmats(:,:,isym,irec), with
    ! the weight ws(irec)) added over the slabs of layout, one task each; a slab's owner walks the batch in
    ! insert_host's order (plane, copy, colour of h, h, k) and adds only its slab's voxels, as one thread would
    subroutine insert_planes_slabs( self, rmats, fpls, ws, layout )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: rmats(:,:,:,:)
        type(fplane_type),    intent(in)    :: fpls(:)
        real(real32),         intent(in)    :: ws(:)
        type(slab_layout),    intent(in)    :: layout
        character(len=*), parameter :: PROC = 'reconstructor%insert_planes_slabs: '
        complex(real32)             :: comp
        real(real32)                :: source_scale, dens_w, ctfval, loc(3), wt(3, 3), ww, rs, wyz, re, im
        real(real64)                :: c(2)
        integer                     :: fpllims(2, 2), ax, n0, n, nsl, isl, slo, shi, kr(2), irec, isym, l, h, k, kmax, a, j
        integer                     :: ix, iy, iz, stride, nyq_disk, t0(3), hx, ky, mz
        logical                     :: l_whole
        if( .not. (self%exists .and. self%l_exp) )then
            self%msg = PROC//NOT_MADE
            return
        endif
        if( self%l_mlx )then
            self%msg = PROC//'refused: the slabs are the host route''s'
            return
        endif
        ax = layout%axis
        if( ax /= 2 .and. ax /= 3 )then
            self%msg = PROC//'refused: the slab axis is the second or the third index'
            return
        endif
        nsl = -1
        if( allocated(layout%slab_lo) ) nsl = size(layout%slab_lo) - 1
        if( nsl < 1 )then
            self%msg = PROC//'refused: no slab'
            return
        endif
        n0 = self%ldim_exp(ax, 1)
        n  = self%ldim_exp(ax, 2) - n0 + 1
        if( layout%slab_lo(1) /= n0 .or. layout%slab_lo(nsl + 1) /= n0 + n )then
            self%msg = PROC//'refused: the slabs do not cover the lattice'
            return
        endif
        if( any(layout%slab_lo(2:) <= layout%slab_lo(:nsl)) )then
            self%msg = PROC//'refused: a slab without a layer'
            return
        endif
        if( size(rmats, 1) /= 3 .or. size(rmats, 2) /= 3 .or. size(rmats, 4) /= size(fpls) .or. &
            &size(ws) /= size(fpls) )then
            self%msg = PROC//'refused: the rotations, planes and weights do not agree in number'
            return
        endif
        if( .not. self%check_planes(PROC, rmats, fpls) ) return
        stride   = ceiling(sqrt(3._real32) * real(self%wdim, real32))
        nyq_disk = self%nyq * (self%nyq + 1)
        l_whole  = nsl == 1
        !$omp parallel do default(shared) private(isl, slo, shi, c, kr, irec, fpllims, source_scale, dens_w, isym, l, &
        !$omp& h, k, kmax, comp, ctfval, loc, a, t0, wt, rs, j, ix, iy, iz, ww, wyz, re, im, hx, ky, mz) &
        !$omp& schedule(dynamic, 1) num_threads(self%nthr) proc_bind(close)
        do isl = 1, nsl
            slo = layout%slab_lo(isl)
            shi = layout%slab_lo(isl + 1) - 1
            ! a window of taps nint(x) - 1 .. nint(x) + 1 reaches the slab only when x lies inside c(1) .. c(2)
            c(1) = real(slo - 1, real64) - SLAB_MARGIN
            c(2) = real(shi + 1, real64) + SLAB_MARGIN
            do irec = 1, size(fpls)
                fpllims(1, :) = [ceil_div(fpls(irec)%frlims(1, 1), PADF), floor_div(fpls(irec)%frlims(1, 2), PADF)]
                fpllims(2, :) = [ceil_div(fpls(irec)%frlims(2, 1), PADF), floor_div(fpls(irec)%frlims(2, 2), PADF)]
                source_scale  = real(PADF * PADF, real32) * ws(irec)
                dens_w        = ws(irec)
                do isym = 1, size(rmats, 3)
                    do l = 0, stride - 1
                        do h = fpllims(1, 1) + l, fpllims(1, 2), stride
                            if( h * h > nyq_disk ) cycle
                            kmax  = int(sqrt(real(nyq_disk - h * h, real32)))
                            kr(1) = max(fpllims(2, 1), -kmax)
                            kr(2) = min(fpllims(2, 2), kmax)
                            if( .not. l_whole ) call slab_k_range(rmats(1, ax, isym, irec), rmats(2, ax, isym, irec), h, &
                                &c, kr)
                            do k = kr(1), kr(2)
                                ! the window along the slab axis decides membership, and the additions use it
                                loc(ax) = ieee_fma(real(k, real32), rmats(2, ax, isym, irec), &
                                    &real(h, real32) * rmats(1, ax, isym, irec))
                                t0(ax)  = nint(loc(ax)) - 1
                                if( t0(ax) > shi .or. t0(ax) + 2 < slo ) cycle
                                if( k <= 0 )then
                                    comp   = fpls(irec)%cmplx_plane(h, k)
                                    ctfval = fpls(irec)%ctfsq_plane(h, k)
                                else
                                    comp   = conjg(fpls(irec)%cmplx_plane(-h, -k))
                                    ctfval = fpls(irec)%ctfsq_plane(-h, -k)
                                endif
                                if( abs(real(comp)) + abs(aimag(comp)) <= REC_DATA_TINY .and. ctfval <= REC_DATA_TINY ) cycle
                                comp   = comp * source_scale
                                ctfval = ctfval * dens_w
                                do a = 1, 3
                                    if( a == ax ) cycle
                                    loc(a) = ieee_fma(real(k, real32), rmats(2, a, isym, irec), &
                                        &real(h, real32) * rmats(1, a, isym, irec))
                                    t0(a)  = nint(loc(a)) - 1
                                end do
                                if( t0(1) + 2 < self%lims(1, 1) ) cycle
                                do a = 1, 3
                                    do j = 1, 3
                                        wt(j, a) = apod(self%coef, real(t0(a) + j - 1, real32) - loc(a))
                                    end do
                                    rs       = 1._real32 / (wt(1, a) + wt(2, a) + wt(3, a))
                                    wt(:, a) = wt(:, a) * rs
                                end do
                                do iz = 1, 3
                                    mz = t0(3) + iz - 1
                                    if( ax == 3 .and. (mz < slo .or. mz > shi) ) cycle
                                    do iy = 1, 3
                                        ky = t0(2) + iy - 1
                                        if( ax == 2 .and. (ky < slo .or. ky > shi) ) cycle
                                        wyz = wt(iy, 2) * wt(iz, 3)
                                        do ix = 1, 3
                                            hx = t0(1) + ix - 1
                                            ww = wt(ix, 1) * wyz
                                            re = ieee_fma(real(comp), ww, real(self%cmat_exp(hx, ky, mz)))
                                            im = ieee_fma(aimag(comp), ww, aimag(self%cmat_exp(hx, ky, mz)))
                                            self%cmat_exp(hx, ky, mz) = cmplx(re, im, real32)
                                            self%rho_exp(hx, ky, mz)  = ieee_fma(ctfval, ww, self%rho_exp(hx, ky, mz))
                                        end do
                                    end do
                                end do
                            end do
                        end do
                    end do
                end do
            end do
        end do
        !$omp end parallel do
        self%nbatches = self%nbatches + 1
    end subroutine insert_planes_slabs

    ! SIMPLE's cut of the line h to the k whose windows can reach a slab: the coordinate along the slab axis,
    ! h r1 + k r2, is linear in k; a superset of those k with one more at each end (empty as kr(1) > kr(2)) for
    ! the window interval c, which the caller tests sample by sample
    pure subroutine slab_k_range( r1, r2, h, c, kr )
        real(real32), intent(in)    :: r1, r2
        integer,      intent(in)    :: h
        real(real64), intent(in)    :: c(2)
        integer,      intent(inout) :: kr(2)
        real(real64) :: base, slope, clo, chi, k1, k2
        if( kr(1) > kr(2) ) return
        base  = real(h, real64) * real(r1, real64)
        slope = real(r2, real64)
        clo   = base + min(real(kr(1), real64) * slope, real(kr(2), real64) * slope)
        chi   = base + max(real(kr(1), real64) * slope, real(kr(2), real64) * slope)
        if( chi < c(1) .or. clo > c(2) )then
            kr(2) = kr(1) - 1
            return
        endif
        if( abs(slope) < SLAB_FLAT ) return
        k1    = (c(1) - base) / slope
        k2    = (c(2) - base) / slope
        kr(1) = max(kr(1), floor(min(k1, k2)) - 1)
        kr(2) = min(kr(2), ceiling(max(k1, k2)) + 1)
    end subroutine slab_k_range

    ! the window's value at offset x: SIMPLE's polynomial in u = 1 - (2 x / W)**2, zero outside, every a b + c one
    ! rounding
    pure real(real32) function apod( c, x )
        real(real32), intent(in) :: c(0:NCOEF+1), x
        real(real32) :: q, u, p
        integer      :: j
        q = c(NCOEF) * x
        u = max(0._real32, ieee_fma(-q, q, 1._real32))
        p = c(NCOEF-1)
        do j = NCOEF - 2, 0, -1
            p = ieee_fma(p, u, c(j))
        end do
        apod = c(NCOEF+1) * p
    end function apod

    ! the stored half from the expanded accumulators: (n/2 + 1, n, n) with (h, k, m) at (1 + h, 1 + modulo(k, n),
    ! 1 + modulo(m, n)); h = 0 stored conjugated at the mate; a voxel with nothing in both accumulators stays zero,
    ! and the numerator under SIMPLE's floor is zero
    subroutine compress_exp( self )
        class(reconstructor), intent(inout) :: self
        complex(real32) :: c
        real(real32)    :: r
        real(real64)    :: t0
        integer         :: n, h, k, m, st
        if( .not. (self%exists .and. self%l_exp) )then
            self%msg = 'reconstructor%compress_exp: '//NOT_MADE
            return
        endif
        n = self%box
        if( self%l_mlx )then
            t0 = clock_s()
            call wait_exp_mlx(self)
            self%stage_s(4) = self%stage_s(4) + (clock_s() - t0)
            t0 = clock_s()
            call compress_exp_mlx(self, st)
            self%stage_s(5) = self%stage_s(5) + (clock_s() - t0)
            if( st == 0 ) self%l_compressed = .true.
            return
        endif
        if( allocated(self%cmat) ) deallocate(self%cmat)
        if( allocated(self%rho) ) deallocate(self%rho)
        allocate(self%cmat(n / 2 + 1, n, n), self%rho(n / 2 + 1, n, n))
        self%cmat = (0._real32, 0._real32)
        self%rho  = 0._real32
        do m = -n / 2, n / 2 - 1
            do k = -n / 2, n / 2 - 1
                do h = 0, n / 2
                    c = self%cmat_exp(h, k, m)
                    r = self%rho_exp(h, k, m)
                    if( abs(c) < REC_DATA_TINY .and. r <= REC_DATA_TINY ) cycle
                    if( .not. (abs(c) >= REC_DATA_TINY) ) c = (0._real32, 0._real32)
                    if( h > 0 )then
                        self%cmat(1+h, 1+modulo(k, n), 1+modulo(m, n)) = c
                        self%rho(1+h, 1+modulo(k, n), 1+modulo(m, n))  = r
                    else
                        self%cmat(1, 1+modulo(-k, n), 1+modulo(-m, n)) = conjg(c)
                        self%rho(1, 1+modulo(-k, n), 1+modulo(-m, n))  = r
                    endif
                end do
            end do
        end do
        self%l_compressed = .true.
    end subroutine compress_exp

    ! the stored half's density correction: zero beyond the Nyquist shell (nint(|(h, k, m)|) > n/2), the numerator
    ! divided by the density elsewhere, zero where the density is under its floor
    subroutine sampl_dens_correct( self )
        class(reconstructor), intent(inout) :: self
        integer :: n, i1, i2, i3, g(3), st
        if( .not. self%l_compressed )then
            self%msg = 'reconstructor%sampl_dens_correct: refused: nothing compressed (compress_exp first)'
            return
        endif
        if( self%l_mlx )then
            call sampl_dens_correct_mlx(self, st)
            return
        endif
        n = self%box
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n / 2 + 1
                    g = [i1 - 1, signed_index(i2, n), signed_index(i3, n)]
                    if( nint(sqrt(real(dot_product(g, g), real32))) > self%nyq )then
                        self%cmat(i1, i2, i3) = (0._real32, 0._real32)
                    else if( abs(self%rho(i1, i2, i3)) > REC_RHO_FLOOR )then
                        self%cmat(i1, i2, i3) = self%cmat(i1, i2, i3) / self%rho(i1, i2, i3)
                    else
                        self%cmat(i1, i2, i3) = (0._real32, 0._real32)
                    endif
                end do
            end do
        end do
    end subroutine sampl_dens_correct

    ! the expanded accumulators released (on the device: the grids are released by kill)
    subroutine dealloc_exp( self )
        class(reconstructor), intent(inout) :: self
        if( allocated(self%cmat_exp) ) deallocate(self%cmat_exp)
        if( allocated(self%rho_exp) ) deallocate(self%rho_exp)
        self%l_exp = .false.
    end subroutine dealloc_exp

    ! releases the device state, killed before it is deallocated, and the host members, and forgets the last refusal;
    ! idempotent
    subroutine kill( self )
        class(reconstructor), intent(inout) :: self
        if( allocated(self%ws) )then
            call self%ws%kill()
            deallocate(self%ws)
        endif
        call self%dealloc_exp()
        if( allocated(self%cmat) ) deallocate(self%cmat)
        if( allocated(self%rho) ) deallocate(self%rho)
        self%msg          = ''
        self%exists       = .false.
        self%l_compressed = .false.
        self%l_mlx        = .false.
        self%nbatches     = 0
        self%nwaits       = 0
        self%nkernels     = 0
        self%stage_s      = 0._real64
        self%box          = 0
        self%nyq          = 0
        self%wdim         = 0
        self%lims         = 0
        self%ldim_exp     = 0
    end subroutine kill

    subroutine reconstructor_final( self )
        type(reconstructor), intent(inout) :: self
        call self%kill()
    end subroutine reconstructor_final

    ! the packed numerator and density (n/2 + 1, n, n) after compress_exp (and sampl_dens_correct); on the device
    ! one copy to the host, in the place of write_raw_accum; zero-sized arrays when refused
    subroutine get_cmat_rho( self, cmat, rho )
        class(reconstructor),         intent(inout) :: self
        complex(real32), allocatable, intent(out)   :: cmat(:,:,:)
        real(real32),    allocatable, intent(out)   :: rho(:,:,:)
        real(real64) :: t0
        integer      :: n, st
        n = self%box
        if( .not. self%l_compressed )then
            self%msg = 'reconstructor%get_cmat_rho: refused: nothing compressed (compress_exp first)'
            allocate(cmat(0, 0, 0), rho(0, 0, 0))
            return
        endif
        if( .not. self%l_mlx )then
            cmat = self%cmat
            rho  = self%rho
            return
        endif
        allocate(cmat(n / 2 + 1, n, n), rho(n / 2 + 1, n, n))
        t0 = clock_s()
        call get_cmat_rho_mlx(self, cmat, rho, st)
        self%stage_s(6) = self%stage_s(6) + (clock_s() - t0)
        if( st /= 0 )then
            deallocate(cmat, rho)
            allocate(cmat(0, 0, 0), rho(0, 0, 0))
        endif
    end subroutine get_cmat_rho

    ! the expanded accumulators, flat in Fortran order of (n/2 + 6, n + 5, n + 5) (h from -3); zero-sized arrays
    ! when refused
    subroutine get_exp( self, cmat_exp, rho_exp )
        class(reconstructor),         intent(inout) :: self
        complex(real32), allocatable, intent(out)   :: cmat_exp(:,:,:)
        real(real32),    allocatable, intent(out)   :: rho_exp(:,:,:)
        integer :: d(3), st
        if( .not. (self%exists .and. self%l_exp) )then
            self%msg = 'reconstructor%get_exp: '//NOT_MADE
            allocate(cmat_exp(0, 0, 0), rho_exp(0, 0, 0))
            return
        endif
        d = self%ldim_exp(:, 2) - self%ldim_exp(:, 1) + 1
        if( .not. self%l_mlx )then
            allocate(cmat_exp(d(1), d(2), d(3)), rho_exp(d(1), d(2), d(3)))
            cmat_exp = self%cmat_exp
            rho_exp  = self%rho_exp
            return
        endif
        allocate(cmat_exp(d(1), d(2), d(3)), rho_exp(d(1), d(2), d(3)))
        call get_exp_mlx(self, cmat_exp, rho_exp, st)
        if( st /= 0 )then
            deallocate(cmat_exp, rho_exp)
            allocate(cmat_exp(0, 0, 0), rho_exp(0, 0, 0))
        endif
    end subroutine get_exp

    function message( self ) result(msg)
        class(reconstructor), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

    ! the host's waits for the device since new_accumulator: one per batch and one per copy to the host
    integer function host_waits( self )
        class(reconstructor), intent(in) :: self
        host_waits = self%nwaits
    end function host_waits

    ! the device's form of the insertion (REC_FORMS: auto, graph, pull, null) and the pull's
    ! threadgroup (REC_PULL_TILE when absent); after new_accumulator, on the MLX backend; the host route has one form.
    ! Where MLX refuses the pull's kernels the graph form inserts; with refuse they are built from specs without a
    ! source, which MLX refuses (the fallback's test)
    subroutine set_insert_form( self, form, tile, refuse )
        class(reconstructor), intent(inout) :: self
        integer,              intent(in)    :: form
        integer, optional,    intent(in)    :: tile(3)
        logical, optional,    intent(in)    :: refuse
        integer :: t(3)
        if( .not. self%exists )then
            self%msg = 'reconstructor%set_insert_form: '//NOT_MADE
            return
        endif
        t = REC_PULL_TILE
        if( present(tile) ) t = tile
        if( self%l_mlx ) call set_insert_form_mlx(self, form, t, refuse=refuse)
    end subroutine set_insert_form

    ! the seconds since new_accumulator of the driver's stages: construction, packing, upload and submission, the
    ! insertion's evaluation (the host's waits), compression, the copy out
    function stage_seconds( self ) result(s)
        class(reconstructor), intent(in) :: self
        real(real64) :: s(NSTAGES)
        s = self%stage_s
    end function stage_seconds

    ! the device's kernel objects made since new_accumulator (the pull's and its pre-pass's)
    integer function kernels_made( self )
        class(reconstructor), intent(in) :: self
        kernels_made = self%nkernels
    end function kernels_made

    real(real64) function clock_s()
        integer(int64) :: c, rate
        call system_clock(c, rate)
        clock_s = real(c, real64) / real(rate, real64)
    end function clock_s

    ! the window's coefficients in single precision: (beta**2/4)**j / (j!)**2 in double precision rounded once,
    ! j = 0 .. NCOEF - 1, then 2/W and 1/W
    function window_coefficients() result(c)
        real(real32) :: c(0:NCOEF+1)
        real(real64) :: beta, t
        real(real32) :: w
        integer      :: j
        w    = 2._real32 * KBWINSZ
        beta = PI * sqrt((real(w, real64)**2 / real(KBALPHA, real64)**2) * (real(KBALPHA, real64) - 0.5_real64)**2 - &
            &0.8_real64)
        t    = 1._real64
        do j = 0, NCOEF - 1
            c(j) = real(t, real32)
            t    = t * (beta**2 / 4._real64) / real((j + 1)**2, real64)
        end do
        c(NCOEF)   = 2._real32 / w
        c(NCOEF+1) = 1._real32 / w
    end function window_coefficients

    pure integer function signed_index( i, n )
        integer, intent(in) :: i, n
        signed_index = i - 1
        if( signed_index >= n / 2 ) signed_index = signed_index - n
    end function signed_index

    pure integer function ceil_div( a, b )
        integer, intent(in) :: a, b
        ceil_div = -floor_div(-a, b)
    end function ceil_div

    pure integer function floor_div( a, b )
        integer, intent(in) :: a, b
        floor_div = floor(real(a, real64) / real(b, real64))
    end function floor_div

end module mlxf_toy_reconstructor
