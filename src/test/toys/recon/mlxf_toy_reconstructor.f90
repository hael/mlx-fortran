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
                                REC_SLAB_THICK, REC_SLAB_MIN_THR, parameters, fplane_type, ori, sym
use mlxf_toy_device_work, only: device_work
implicit none

public :: reconstructor
private

real(real64),     parameter :: PI         = acos(-1._real64)
! the padding factor of the prepared planes' limits, and the window's polynomial terms
integer,          parameter :: PADF       = 2
integer,          parameter :: NCOEF      = 15
! the slabs' line cut: a sample reaches a layer within 1.5 voxels of its last coordinate, taken with a margin; a
! line whose last coordinate moves less than SLAB_FLAT per k is not cut
real(real64),     parameter :: SLAB_REACH = 1.75_real64
real(real64),     parameter :: SLAB_FLAT  = 1.e-3_real64
! the driver's stages timed: object construction, packing on the host, upload and submission, the insertion's
! evaluation (the host's waits), compression, the copy out
integer,          parameter :: NSTAGES    = 6
! what a procedure answers before new_accumulator
character(len=*), parameter :: NOT_MADE   = 'refused: no accumulators (new_accumulator first)'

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
    procedure, private :: insert_host_slabs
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
        real(real32), allocatable :: rows(:,:,:)
        type(ori)                 :: os(1)
        type(fplane_type)         :: fpls(1)
        os(1) = o
        if( present(w) ) os(1)%w = w
        if( .not. present(w) ) os(1)%w = 1._real32
        fpls(1) = fpl
        if( self%l_mlx )then
            call self%insert_planes_batch(se, os, fpls)
            return
        endif
        if( .not. self%check_batch(se, os, fpls, rows) ) return
        call self%insert_host(rows, os(1)%w, fpls(1))
        self%nbatches = self%nbatches + 1
    end subroutine insert_plane_oversamp

    ! the planes fpls(i) at orientations os(i) with their weights os(i)%w, and their symmetry copies under se, added
    ! in order: what update_state_half_rec's loop inserts, as one batch on the device (one submission); on the host
    ! by slabs with the team across the batch, or plane by plane when the team is under REC_SLAB_MIN_THR threads
    subroutine insert_planes_batch( self, se, os, fpls )
        class(reconstructor), intent(inout) :: self
        type(sym),            intent(in)    :: se
        type(ori),            intent(in)    :: os(:)
        type(fplane_type),    intent(in)    :: fpls(:)
        complex(real32), allocatable :: cpl(:,:,:)
        real(real32),    allocatable :: qpl(:,:,:), rows(:,:,:), wts(:)
        real(real64)                 :: t0
        integer                      :: nb, ns, i, s, j
        t0 = clock_s()
        if( .not. self%check_batch(se, os, fpls, rows) ) return
        nb = size(os)
        ns = se%nsym
        if( .not. self%l_mlx )then
            if( self%nthr >= REC_SLAB_MIN_THR .and. nb > 0 )then
                call self%insert_host_slabs(rows, os, fpls)
            else
                do i = 1, nb
                    call self%insert_host(rows(:, :, 1 + ns * (i - 1):ns * i), os(i)%w, fpls(i))
                end do
            endif
            self%nbatches = self%nbatches + 1
            return
        endif
        allocate(cpl(2 * self%nyq + 1, self%nyq + 1, nb), qpl(2 * self%nyq + 1, self%nyq + 1, nb), wts(nb * ns))
        do i = 1, nb
            cpl(:, :, i) = fpls(i)%cmplx_plane(-self%nyq:self%nyq, -self%nyq:0)
            qpl(:, :, i) = fpls(i)%ctfsq_plane(-self%nyq:self%nyq, -self%nyq:0)
            do s = 1, ns
                j      = s + ns * (i - 1)
                wts(j) = os(i)%w
            end do
        end do
        self%stage_s(2) = self%stage_s(2) + (clock_s() - t0)
        t0 = clock_s()
        call wait_exp_mlx(self)
        self%stage_s(4) = self%stage_s(4) + (clock_s() - t0)
        t0 = clock_s()
        call insert_planes_batch_mlx(self, cpl, qpl, rows, wts)
        self%stage_s(3) = self%stage_s(3) + (clock_s() - t0)
        self%nbatches = self%nbatches + 1
    end subroutine insert_planes_batch

    ! the batch's refusals (no accumulators, a plane of another box or without its halves, a point group without
    ! its matrices, rows that are not a rotation's) and its copies' rows (2, 3, nplanes nsym): of the particle's
    ! matrix times each operator, in double precision rounded once
    logical function check_batch( self, se, os, fpls, rows )
        class(reconstructor),      intent(inout) :: self
        type(sym),                 intent(in)    :: se
        type(ori),                 intent(in)    :: os(:)
        type(fplane_type),         intent(in)    :: fpls(:)
        real(real32), allocatable, intent(out)   :: rows(:,:,:)
        real(real32) :: rc(3, 3), r1(3), r2(3)
        integer      :: i, s, j, ns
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
        allocate(rows(2, 3, size(os) * ns))
        do i = 1, size(os)
            if( fpls(i)%nyq /= self%nyq .or. .not. allocated(fpls(i)%cmplx_plane) .or. &
                &.not. allocated(fpls(i)%ctfsq_plane) )then
                self%msg = 'reconstructor%insert_plane_oversamp: refused: a plane of another box'
                return
            endif
            if( lbound(fpls(i)%cmplx_plane, 1) > -self%nyq .or. ubound(fpls(i)%cmplx_plane, 1) < self%nyq .or. &
                &lbound(fpls(i)%cmplx_plane, 2) > -self%nyq .or. ubound(fpls(i)%cmplx_plane, 2) < 0 )then
                self%msg = 'reconstructor%insert_plane_oversamp: refused: a plane of another box'
                return
            endif
            do s = 1, ns
                j  = s + ns * (i - 1)
                rc = real(matmul(real(os(i)%rmat, real64), real(se%rmats(:, :, s), real64)), real32)
                r1 = rc(1, :)
                r2 = rc(2, :)
                if( abs(dot_product(r1, r1) - 1._real32) > REC_ROT_TOL .or. abs(dot_product(r2, r2) - 1._real32) > REC_ROT_TOL &
                    &.or. abs(dot_product(r1, r2)) > REC_ROT_TOL )then
                    self%msg = 'reconstructor%insert_plane_oversamp: refused: rows that are not a rotation''s'
                    return
                endif
                rows(1, :, j) = r1
                rows(2, :, j) = r2
            end do
        end do
        check_batch = .true.
    end function check_batch

    ! SIMPLE's insertion of one plane's copies on the host in single precision: per copy, the colours of the h
    ! lines (lines of one colour too far apart to share a voxel) under the team, then k ascending; a pixel's three
    ! taps per axis at nint(loc) - 1 .. + 1, weights normalised by the reciprocal of their sum
    subroutine insert_host( self, rows, w, fpl )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: rows(:,:,:), w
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
        do isym = 1, size(rows, 3)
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
                            loc(a) = ieee_fma(real(k, real32), rows(2, a, isym), real(h, real32) * rows(1, a, isym))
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

    ! a batch's copies on the host with the team across the batch: the expanded lattice is cut along its last index
    ! into slabs, and a slab's one owner walks the batch in insert_host's order (plane, copy, colour of h, h, k) and
    ! adds only the voxels of its slab, so that every voxel receives its additions in the order of one thread
    subroutine insert_host_slabs( self, rows, os, fpls )
        class(reconstructor), intent(inout) :: self
        real(real32),         intent(in)    :: rows(:,:,:)
        type(ori),            intent(in)    :: os(:)
        type(fplane_type),    intent(in)    :: fpls(:)
        complex(real32) :: comp
        real(real32)    :: source_scale, dens_w, ctfval, loc(3), wt(3, 3), ww, rs, wyz, re, im
        integer         :: fpllims(2, 2), ns, nslabs, isl, zs(2), kr(2), i, isym, l, h, k, kmax, a, j, ix, iy, iz
        integer         :: stride, nyq_disk, t0(3), hx, ky, mz
        ns       = size(rows, 3) / size(os)
        stride   = ceiling(sqrt(3._real32) * real(self%wdim, real32))
        nyq_disk = self%nyq * (self%nyq + 1)
        nslabs   = (self%ldim_exp(3, 2) - self%ldim_exp(3, 1) + REC_SLAB_THICK) / REC_SLAB_THICK
        !$omp parallel do default(shared) private(isl, zs, kr, i, fpllims, source_scale, dens_w, isym, l, h, k, kmax, &
        !$omp& comp, ctfval, loc, a, t0, wt, rs, j, ix, iy, iz, ww, wyz, re, im, hx, ky, mz) schedule(dynamic, 1) &
        !$omp& num_threads(self%nthr) proc_bind(close)
        do isl = 1, nslabs
            zs(1) = self%ldim_exp(3, 1) + (isl - 1) * REC_SLAB_THICK
            zs(2) = min(self%ldim_exp(3, 2), zs(1) + REC_SLAB_THICK - 1)
            do i = 1, size(os)
                fpllims(1, :) = [ceil_div(fpls(i)%frlims(1, 1), PADF), floor_div(fpls(i)%frlims(1, 2), PADF)]
                fpllims(2, :) = [ceil_div(fpls(i)%frlims(2, 1), PADF), floor_div(fpls(i)%frlims(2, 2), PADF)]
                source_scale  = real(PADF * PADF, real32) * os(i)%w
                dens_w        = os(i)%w
                do isym = 1 + ns * (i - 1), ns * i
                    do l = 0, stride - 1
                        do h = fpllims(1, 1) + l, fpllims(1, 2), stride
                            if( h * h > nyq_disk ) cycle
                            kmax  = int(sqrt(real(nyq_disk - h * h, real32)))
                            kr(1) = max(fpllims(2, 1), -kmax)
                            kr(2) = min(fpllims(2, 2), kmax)
                            call slab_k_range(rows(:, 3, isym), h, self%nyq, zs, kr)
                            do k = kr(1), kr(2)
                                ! the sample's last coordinate first: its three taps must reach the slab
                                loc(3) = ieee_fma(real(k, real32), rows(2, 3, isym), real(h, real32) * rows(1, 3, isym))
                                t0(3)  = nint(loc(3)) - 1
                                if( t0(3) > zs(2) .or. t0(3) + 2 < zs(1) ) cycle
                                if( k <= 0 )then
                                    comp   = fpls(i)%cmplx_plane(h, k)
                                    ctfval = fpls(i)%ctfsq_plane(h, k)
                                else
                                    comp   = conjg(fpls(i)%cmplx_plane(-h, -k))
                                    ctfval = fpls(i)%ctfsq_plane(-h, -k)
                                endif
                                if( abs(real(comp)) + abs(aimag(comp)) <= REC_DATA_TINY .and. ctfval <= REC_DATA_TINY ) cycle
                                comp   = comp * source_scale
                                ctfval = ctfval * dens_w
                                do a = 1, 2
                                    loc(a) = ieee_fma(real(k, real32), rows(2, a, isym), real(h, real32) * rows(1, a, isym))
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
                                    if( mz < zs(1) .or. mz > zs(2) ) cycle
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
                    end do
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine insert_host_slabs

    ! the k of the line h whose taps can reach the layers zs(1) .. zs(2), cut out of kr (empty as kr(1) > kr(2)): a
    ! superset with a margin, since the last coordinate h rz(1) + k rz(2) is linear in k; the caller tests each sample
    pure subroutine slab_k_range( rz, h, nyq, zs, kr )
        real(real32), intent(in)    :: rz(2)
        integer,      intent(in)    :: h, nyq, zs(2)
        integer,      intent(inout) :: kr(2)
        real(real64) :: base, slope, zmin, zmax, k1, k2, span
        base  = real(h, real64) * real(rz(1), real64)
        slope = real(rz(2), real64)
        zmin  = real(zs(1), real64) - SLAB_REACH
        zmax  = real(zs(2), real64) + SLAB_REACH
        span  = real(nyq + 1, real64) * abs(slope)
        if( base + span < zmin .or. base - span > zmax )then
            kr(2) = kr(1) - 1
            return
        endif
        if( abs(slope) < SLAB_FLAT ) return
        k1    = (zmin - base) / slope
        k2    = (zmax - base) / slope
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
