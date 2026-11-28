!@descr: the toy reconstructor's device state (test only): the expanded grids of one half, the maps of the disc and the stored half, the packed result
! Every MLX handle of the toy gridding reconstructor lives here. The expanded grids are flat in the Fortran order of
! (NH, NK, NK) = (n/2 + 6, n + 5, n + 5), voxel (h, k, m) at 1 + (h + 3) + NH ((k + HK) + NK (m + HK)) with
! HK = n/2 + 2; the numerator complex64, the density float32. A batch of prepared planes comes as SIMPLE packs
! them, the halves k <= 0 (2 nyq + 1, nyq + 1, nplanes), with the copies' rotation rows (2, 3, ncopies) and weights.
! The forms of the insertion are submodules; the host waits once per batch, before the next batch is submitted.
module mlxf_toy_reconstructor_workspace
use, intrinsic :: iso_fortran_env, only: int32, real32
use mlxf,                 only: mlx_array, mlx_custom_kernel, mlx_custom_kernel_spec, mlx_from, mlx_to, mlx_eval, &
                                mlx_async_eval, mlx_zeros, reshape, MLX_DTYPES
use mlxf_test_defs,       only: REC_FORMS
use mlxf_toy_device_work, only: device_work
implicit none

public :: reconstructor_workspace, pull_spec, prepass_spec, pull_kernels_build
private

! the expanded grids' halo: h from -HALO_LOW, k and m to n/2 + HALO; the window's polynomial terms
integer, parameter :: HALO_LOW = 3
integer, parameter :: HALO     = 2
integer, parameter :: NCOEF    = 15

! the device state of one half: n the box, nyq its Nyquist index, (nh, nk, nk) the expanded grids and hk their
! offset of k and m, nvox their voxels, npix the disc's pixels, coef the window's coefficients; num and dens the
! expanded grids; per disc pixel (oracle order: k from -nyq to nyq - 1, then h) its h and k, its 1-based position
! in a packed half and whether it reads the conjugate of its mate; the stored half's map into the grids, its
! conjugation mask and the correction's shell mask; cmat and rho the packed half after compress; pending: a
! batch submitted and not waited for; nwaits the waits; msg the last refusal; form the insertion's form, tile the
! pull's threadgroup, pull_kern its kernel object (made once per box and tile), coefd the window on the device,
! nkernels the kernel objects made; kform the form the pull's object was made for, pre_kern the stencil pre-pass's
! object and pre_cap the plane copies its outputs hold room for; refuse_kernels the fallback's test (the kernels
! built from specs without a source, which MLX refuses)
type, extends(device_work) :: reconstructor_workspace
    integer                       :: n        = 0
    integer                       :: nyq      = 0
    integer                       :: nh       = 0
    integer                       :: nk       = 0
    integer                       :: hk       = 0
    integer                       :: nvox     = 0
    integer                       :: npix     = 0
    real(real32)                  :: coef(0:NCOEF+1) = 0._real32
    integer                       :: form     = REC_FORMS%graph
    integer                       :: tile(3)  = 8
    integer                       :: nkernels = 0
    integer                       :: kform    = -1
    integer                       :: pre_cap  = 0
    logical                       :: refuse_kernels = .false.
    type(mlx_custom_kernel)       :: pull_kern
    type(mlx_custom_kernel)       :: pre_kern
    type(mlx_array)               :: coefd
    type(mlx_array)               :: num
    type(mlx_array)               :: dens
    type(mlx_array)               :: pix_h
    type(mlx_array)               :: pix_k
    type(mlx_array)               :: pix_src
    type(mlx_array)               :: pix_conj
    type(mlx_array)               :: cmap
    type(mlx_array)               :: cconj
    type(mlx_array)               :: shell
    type(mlx_array)               :: cmat
    type(mlx_array)               :: rho
    logical                       :: pending  = .false.
    logical                       :: l_packed = .false.
    integer                       :: nwaits   = 0
    character(len=:), allocatable :: msg
  contains
    procedure :: new
    procedure :: kill
    procedure :: reset
    procedure :: wait
    procedure :: copy_exp
    procedure :: copy_packed
    procedure :: message
    procedure :: insert_graph
    procedure :: set_form
    procedure :: insert_pull
    procedure :: insert_null
    procedure :: compress
    procedure :: correct
    final     :: reconstructor_workspace_final
end type reconstructor_workspace

interface
    ! the graph form: a batch's copies added to the grids by library operations in tiles of REC_GRAPH_TILE copies
    ! (coordinates, bases, weights, the 27 terms of each pixel) through scatter-add; submitted, not waited for
    module subroutine insert_graph( self, cpl, qpl, rows, wts )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(in)    :: cpl(:,:,:)
        real(real32),                   intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
    end subroutine insert_graph

    ! the pull: the stencil pre-pass of the batch, then one launch over the grids' voxels, each voxel reading its
    ! stored value and adding the batch's terms in SIMPLE's order (copy, colour of h, k); the grids read and written
    ! anew; submitted
    module subroutine insert_pull( self, cpl, qpl, rows, wts )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(in)    :: cpl(:,:,:)
        real(real32),                   intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
    end subroutine insert_pull

    ! the null insertion: the batch uploaded and evaluated, the grids unchanged
    module subroutine insert_null( self, cpl, qpl, rows, wts )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(in)    :: cpl(:,:,:)
        real(real32),                   intent(in)    :: qpl(:,:,:), rows(:,:,:), wts(:)
    end subroutine insert_null

    ! the form of the insertion (REC_FORMS) and the pull's threadgroup; the pull's kernel object made here. Where MLX
    ! refuses it the graph form inserts; with refuse its spec holds no source (the fallback's test)
    module subroutine set_form( self, form, tile, refuse )
        class(reconstructor_workspace), intent(inout) :: self
        integer,                        intent(in)    :: form, tile(3)
        logical,              optional, intent(in)    :: refuse
    end subroutine set_form

    ! the pull's kernel for a box n and a threadgroup tile: one thread per voxel of the expanded grids
    module function pull_spec( n, tile ) result(spec)
        integer, intent(in) :: n, tile(3)
        type(mlx_custom_kernel_spec) :: spec
    end function pull_spec

    ! the stencil pre-pass's kernel for a box n and batches of up to cap plane copies
    module function prepass_spec( n, cap ) result(spec)
        integer, intent(in) :: n, cap
        type(mlx_custom_kernel_spec) :: spec
    end function prepass_spec

    ! whether the pull's and the pre-pass's kernels are built on this MLX (it has the sources of MLX's backend)
    module logical function pull_kernels_build()
    end function pull_kernels_build

    ! the stored half from the grids: the map, the conjugation of h = 0 at the mate, SIMPLE's floors
    module subroutine compress( self )
        class(reconstructor_workspace), intent(inout) :: self
    end subroutine compress

    ! the stored half's density correction: zero beyond the Nyquist shell and under the density's floor
    module subroutine correct( self )
        class(reconstructor_workspace), intent(inout) :: self
    end subroutine correct
end interface

contains

    ! the state of a box n (even) with the window's coefficients: zero grids and the maps, made on the host
    subroutine new( self, n, coef )
        class(reconstructor_workspace), intent(inout) :: self
        integer,                        intent(in)    :: n
        real(real32),                   intent(in)    :: coef(0:NCOEF+1)
        real(real32),    allocatable :: ph(:), pk(:)
        integer(int32),  allocatable :: src(:), cm(:,:,:), cj(:), conj3(:,:,:), sh(:,:,:)
        integer                      :: h, k, s, i1, i2, i3, kk, mm, nyq, g(3)
        call self%kill()
        self%n    = n
        nyq       = n / 2
        self%nyq  = nyq
        self%nh   = n / 2 + HALO_LOW + HALO + 1
        self%nk   = n + 2 * HALO + 1
        self%hk   = n / 2 + HALO
        self%nvox = self%nh * self%nk * self%nk
        self%coef = coef
        allocate(ph((n + 1)**2), pk((n + 1)**2), src((n + 1)**2), cj((n + 1)**2))
        s = 0
        do k = -nyq, nyq - 1
            do h = -nyq, nyq
                if( h * h + k * k > nyq * (nyq + 1) ) cycle
                s     = s + 1
                ph(s) = real(h, real32)
                pk(s) = real(k, real32)
                cj(s) = merge(1_int32, 0_int32, k > 0)
                if( k <= 0 )then
                    src(s) = int(1 + (h + nyq) + (2 * nyq + 1) * (k + nyq), int32)
                else
                    src(s) = int(1 + (-h + nyq) + (2 * nyq + 1) * (-k + nyq), int32)
                endif
            end do
        end do
        self%npix     = s
        self%pix_h    = mlx_from(ph(1:s))
        self%pix_k    = mlx_from(pk(1:s))
        self%pix_src  = mlx_from(src(1:s))
        self%pix_conj = mlx_from(cj(1:s)) > 0
        allocate(cm(n / 2 + 1, n, n), conj3(n / 2 + 1, n, n), sh(n / 2 + 1, n, n))
        do i3 = 1, n
            do i2 = 1, n
                do i1 = 1, n / 2 + 1
                    h  = i1 - 1
                    kk = signed_index(i2, n)
                    mm = signed_index(i3, n)
                    g  = [h, kk, mm]
                    sh(i1, i2, i3) = merge(1_int32, 0_int32, nint(sqrt(real(dot_product(g, g), real32))) <= nyq)
                    conj3(i1, i2, i3) = merge(1_int32, 0_int32, h == 0)
                    if( h == 0 )then
                        kk = wrap_index(-kk, n)
                        mm = wrap_index(-mm, n)
                    endif
                    cm(i1, i2, i3) = int(1 + (h + HALO_LOW) + self%nh * ((kk + self%hk) + self%nk * (mm + self%hk)), &
                        &int32)
                end do
            end do
        end do
        self%cmap  = mlx_from(cm)
        self%cconj = mlx_from(conj3) > 0
        self%shell = mlx_from(sh) > 0
        call self%reset()
    end subroutine new

    ! releases every handle; idempotent
    subroutine kill( self )
        class(reconstructor_workspace), intent(inout) :: self
        call self%num%kill()
        call self%dens%kill()
        call self%pix_h%kill()
        call self%pix_k%kill()
        call self%pix_src%kill()
        call self%pix_conj%kill()
        call self%cmap%kill()
        call self%cconj%kill()
        call self%shell%kill()
        call self%cmat%kill()
        call self%rho%kill()
        call self%pull_kern%kill()
        call self%pre_kern%kill()
        call self%coefd%kill()
        self%kform    = -1
        self%pre_cap  = 0
        self%form     = REC_FORMS%graph
        self%nkernels = 0
        self%pending  = .false.
        self%l_packed = .false.
        self%nwaits   = 0
        self%n        = 0
        self%nvox     = 0
        self%npix     = 0
    end subroutine kill

    subroutine reconstructor_workspace_final( self )
        type(reconstructor_workspace), intent(inout) :: self
        call self%kill()
    end subroutine reconstructor_workspace_final

    ! the grids zeroed, the packed half released
    subroutine reset( self )
        class(reconstructor_workspace), intent(inout) :: self
        self%num  = mlx_zeros([self%nvox], dtype=MLX_DTYPES%complex64)
        self%dens = mlx_zeros([self%nvox], dtype=MLX_DTYPES%float32)
        call self%cmat%kill()
        call self%rho%kill()
        self%pending  = .false.
        self%l_packed = .false.
    end subroutine reset

    ! the host's wait for the batch in flight, if any
    subroutine wait( self )
        class(reconstructor_workspace), intent(inout) :: self
        integer :: st
        if( .not. self%pending ) return
        call mlx_eval([self%num, self%dens], status=st)
        self%pending = .false.
        self%nwaits  = self%nwaits + 1
        if( st /= 0 ) self%msg = 'reconstructor: refused: the insertion did not evaluate'
    end subroutine wait

    ! the expanded grids copied to the host arrays (nh, nk, nk)
    subroutine copy_exp( self, cmat_exp, rho_exp, status )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(inout) :: cmat_exp(:,:,:)
        real(real32),                   intent(inout) :: rho_exp(:,:,:)
        integer,                        intent(out)   :: status
        call self%wait()
        call mlx_to(cmat_exp, reshape(self%num, [self%nh, self%nk, self%nk]), status=status)
        if( status == 0 ) call mlx_to(rho_exp, reshape(self%dens, [self%nh, self%nk, self%nk]), status=status)
        self%nwaits = self%nwaits + 1
        if( status /= 0 ) self%msg = 'reconstructor: refused: the grids could not be copied'
    end subroutine copy_exp

    ! the packed half copied to the host arrays (n/2 + 1, n, n)
    subroutine copy_packed( self, cmat, rho, status )
        class(reconstructor_workspace), intent(inout) :: self
        complex(real32),                intent(inout) :: cmat(:,:,:)
        real(real32),                   intent(inout) :: rho(:,:,:)
        integer,                        intent(out)   :: status
        status = 1
        if( .not. self%l_packed )then
            self%msg = 'reconstructor: refused: nothing compressed'
            return
        endif
        call mlx_to(cmat, self%cmat, status=status)
        if( status == 0 ) call mlx_to(rho, self%rho, status=status)
        self%nwaits = self%nwaits + 1
        if( status /= 0 ) self%msg = 'reconstructor: refused: the stored half could not be copied'
    end subroutine copy_packed

    function message( self ) result(msg)
        class(reconstructor_workspace), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

    pure integer function signed_index( i, n )
        integer, intent(in) :: i, n
        signed_index = i - 1
        if( signed_index >= n / 2 ) signed_index = signed_index - n
    end function signed_index

    ! a signed index taken into -n/2 .. n/2 - 1
    pure integer function wrap_index( k, n )
        integer, intent(in) :: k, n
        wrap_index = modulo(k + n / 2, n) - n / 2
    end function wrap_index

end module mlxf_toy_reconstructor_workspace
