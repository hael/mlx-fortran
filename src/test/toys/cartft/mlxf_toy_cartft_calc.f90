!@descr: the toy Cartesian calculator (test only): a miniature of SIMPLE's cartft_calc, its references, particle slots and normal terms
! The type and its procedures carry SIMPLE's names (scripts/toy_mirror.txt lists each as mirrored or as an addition).
! The host stages the prepared references (embedded, weighted by the envelope ratio in double precision, rounded
! once) and each slot's whitened observation and transfer on the full disk, as SIMPLE's fill_ptcl does; it adds the
! device's float32 partials in double precision and runs SIMPLE's finalisers. All MLX state is the component ws,
! seen here as class(device_work); the glue submodule mlxf_toy_cartft_calc_mlx holds what needs the device. The host
! backend transforms a reference with FFTW, expands it here and evaluates one particle at one pose in SIMPLE's loop.
module mlxf_toy_cartft_calc
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan
use mlxf_test_defs,       only: KBWINSZ, KBALPHA, OSMPL_PAD_FAC, OBJFUN_CC, OBJFUN_EUCLID, CARTFT_PIX_QUANTUM, &
                                CART_POSE_BLOCK, parameters, cartft_pose_batch, cartft_pose_terms, cartft_eval_entries
use mlxf_test_fftw,       only: fftw_plan, fftw_status_text
use mlxf_toy_device_work, only: device_work
implicit none

public :: cartft_calc
private

real(real64), parameter :: PI                  = acos(-1._real64)
real(real64), parameter :: NUMERIC_FLOOR       = epsilon(1._real64)**2
! the range of the regression slope of data on model that scales the Gauss-Newton matrices
real(real64), parameter :: CURVATURE_SCALE_MIN = 0.05_real64
real(real64), parameter :: CURVATURE_SCALE_MAX = 20._real64
! I0's power series stops when a term no longer changes the sum, at most after this many terms
integer,      parameter :: MAXTERM             = 500
! the sums of one entry (the Euclidean objective's; the correlation's terms as its finaliser reads them), the most
! of them
integer,      parameter :: NSUM_EUCLID         = 23
integer,      parameter :: NSUM_CC             = 29
integer,      parameter :: NSUM_MAX            = 29

! why the host refuses an entry, by its code
character(len=*), parameter :: HOST_REFUSALS(4) = [character(len=72) :: &
    &'cartft_calc: refused: no calculator (new)', &
    &'cartft_calc: refused: an entry''s reference is not set (set_ref)', &
    &'cartft_calc: refused: an entry''s particle slot is out of range', &
    &'cartft_calc: refused: an entry''s particle slot is not valid']

! SIMPLE's members under SIMPLE's names, for the members the toy has: the counts, the box and padded box, the
! padding factor, the reference weight, the shell of each pixel, the spectra; per slot its whitened observation
! and transfer on the full disk, power, band, pixels, half, objective, validity and staleness. The toy's own:
! which references are set (ref_set), the slots changed since the batch's upload (fresh), the band and objective
! of the uploaded batch, l_mlx (the backend taken at new), msg (the last refusal) and ws (the device state); the
! host backend's: nthr (the threads of its transform), plan_fwd (the padded cube's forward transform) and cmat_exp,
! the expanded references (-L:L on each dimension, L = boxpd/2 + 1, then the reference)
type :: cartft_calc
    private
    integer                                 :: nstates       = 0
    integer                                 :: nptcls        = 0
    integer                                 :: box           = 0
    integer                                 :: boxpd         = 0
    integer                                 :: padf          = OSMPL_PAD_FAC
    integer                                 :: batch_kfromto(2) = 0
    integer                                 :: batch_objfun  = 0
    logical                                 :: uploaded      = .false.
    logical                                 :: l_mlx         = .false.
    logical                                 :: exists        = .false.
    integer                                 :: nthr          = 1
    type(fftw_plan),    allocatable         :: plan_fwd
    complex(real32),    allocatable         :: cmat_exp(:,:,:,:)
    real(real64),       allocatable         :: ref_weight(:)
    integer,            allocatable         :: shells(:,:)
    logical,            allocatable         :: ref_set(:,:)
    real(real32),       allocatable         :: sigma2(:,:)
    real(real32),       allocatable         :: rsqrt_sigma2(:,:)
    logical,            allocatable         :: sigma2_ok(:,:)
    complex(real32),    allocatable         :: observed(:,:,:)
    real(real32),       allocatable         :: transfer(:,:,:)
    real(real64),       allocatable         :: power(:)
    integer,            allocatable         :: kfromto(:,:)
    integer,            allocatable         :: npix(:)
    integer,            allocatable         :: half(:)
    integer,            allocatable         :: objfun(:)
    logical,            allocatable         :: valid(:)
    logical,            allocatable         :: stale(:)
    logical,            allocatable         :: fresh(:)
    character(len=:),   allocatable         :: msg
    class(device_work), allocatable, public :: ws
  contains
    procedure          :: new
    procedure          :: kill
    procedure          :: set_ref
    procedure          :: ref_exists
    procedure          :: get_box
    procedure          :: gather_ref
    procedure          :: set_sigma2
    procedure          :: set_ptcl_cc
    procedure          :: set_ptcl_euclid
    generic            :: set_ptcl => set_ptcl_cc, set_ptcl_euclid
    procedure          :: ptcl_is_valid
    procedure          :: get_ptcl_npix
    procedure          :: get_ptcl_power
    procedure          :: new_ptcls
    procedure          :: predict
    procedure          :: pose_normal_terms
    procedure          :: shift_normal_terms
    procedure          :: pose_normal_terms_batch
    procedure          :: set_eval_form
    procedure          :: set_eval_tile
    procedure          :: set_eval_kernel
    procedure          :: eval_kernels
    procedure          :: eval_form
    procedure          :: eval_counts
    procedure          :: eval_seconds
    procedure          :: message
    final              :: cartft_calc_final
end type cartft_calc

! the finalised terms of one evaluation: objective, gradient, scaled matrix and its curvature scale
type :: normal_terms
    real(real64) :: objective  = 0._real64
    real(real64) :: gradient(5) = 0._real64
    real(real64) :: hessian(5, 5) = 0._real64
    real(real64) :: scale      = 1._real64
end type normal_terms

! one pixel of the host's loop in single precision: the model, the observation and their difference, the rotation
! Jacobians' real and imaginary parts, the shift's frequencies and |f|**2, |M|**2, Re(conj(X) M), Im(conj(X) M),
! |M - X|**2 and the matrix's 15 distinct products
type :: pixel_terms
    complex(real32) :: model = (0._real32, 0._real32)
    complex(real32) :: x     = (0._real32, 0._real32)
    complex(real32) :: res   = (0._real32, 0._real32)
    real(real32)    :: jr(3) = 0._real32
    real(real32)    :: ji(3) = 0._real32
    real(real32)    :: fh    = 0._real32
    real(real32)    :: fk    = 0._real32
    real(real32)    :: fw    = 0._real32
    real(real32)    :: m2    = 0._real32
    real(real32)    :: xmr   = 0._real32
    real(real32)    :: q     = 0._real32
    real(real32)    :: r2    = 0._real32
    real(real32)    :: hes(15) = 0._real32
end type pixel_terms

! MLX: the glue procedures, private to the class; their bodies are in the glue submodule mlxf_toy_cartft_calc_mlx,
! which alone imports the workspace, and which a build without MLX compiles as stubs that refuse
interface
    ! the device state of a new calculator with 2 nstates reference slots
    module subroutine new_mlx( self, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(out)   :: status
    end subroutine new_mlx

    ! reference iref from its padded weighted real cube, transformed and expanded on the device
    module subroutine set_ref_mlx( self, iref, rpad, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iref
        real(real32),       intent(in)    :: rpad(:,:,:)
        integer,            intent(out)   :: status
    end subroutine set_ref_mlx

    ! the batch's packed slots and pixel table uploaded
    module subroutine upload_mlx( self, observed, transfer, table, status )
        class(cartft_calc), intent(inout) :: self
        complex(real32),    intent(in)    :: observed(:,:)
        real(real32),       intent(in)    :: transfer(:,:), table(:,:)
        integer,            intent(out)   :: status
    end subroutine upload_mlx

    ! the partials of the entries' sums (or of the residual's power by shell)
    module subroutine evaluate_mlx( self, ent, partials, status )
        class(cartft_calc),        intent(inout) :: self
        type(cartft_eval_entries), intent(in)    :: ent
        real(real32), allocatable, intent(out)   :: partials(:,:,:)
        integer,                   intent(out)   :: status
    end subroutine evaluate_mlx

    ! the unweighted prediction on the pixels hk
    module subroutine predict_mlx( self, ent, hk, values, status )
        class(cartft_calc),           intent(inout) :: self
        type(cartft_eval_entries),    intent(in)    :: ent
        real(real32),                 intent(in)    :: hk(:,:)
        complex(real32), allocatable, intent(out)   :: values(:)
        integer,                      intent(out)   :: status
    end subroutine predict_mlx

    module subroutine set_eval_tile_mlx( self, tile, blocks )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tile, blocks
    end subroutine set_eval_tile_mlx

    module subroutine set_eval_form_mlx( self, form, refuse )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: form
        logical, optional,  intent(in)    :: refuse
    end subroutine set_eval_form_mlx

    module subroutine set_eval_kernel_mlx( self, tg, quantum, partials, compensated )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tg, quantum, partials
        logical,            intent(in)    :: compensated
    end subroutine set_eval_kernel_mlx

    pure module function eval_form_mlx( self ) result(form)
        class(cartft_calc), intent(in) :: self
        integer :: form
    end function eval_form_mlx

    pure module function eval_kernels_mlx( self ) result(k)
        class(cartft_calc), intent(in) :: self
        real(real64) :: k(2)
    end function eval_kernels_mlx

    pure module function eval_counts_mlx( self ) result(c)
        class(cartft_calc), intent(in) :: self
        integer(int64) :: c(2)
    end function eval_counts_mlx

    pure module function eval_seconds_mlx( self ) result(t)
        class(cartft_calc), intent(in) :: self
        real(real64) :: t(3)
    end function eval_seconds_mlx
end interface

contains

    ! LIFECYCLE

    ! nstates even/odd reference slots and nptcls particle slots for an even box, on the backend params%l_mlx names
    ! (the MLX one when params is absent); a refusal (message) leaves no calculator. The host backend plans its
    ! forward transform here, for params%nthr threads, by measurement where params%l_fftw_measure asks, and is
    ! refused where the build has no FFTW
    subroutine new( self, nstates, box, nptcls, params )
        class(cartft_calc),         intent(inout) :: self
        integer,                    intent(in)    :: nstates, box, nptcls
        type(parameters), optional, intent(in)    :: params
        character(len=:), allocatable :: refusal
        integer                       :: h, k, b2, st, l
        logical                       :: l_measure
        call self%kill()
        if( nstates < 1 .or. nptcls < 1 .or. box < 2 .or. mod(box, 2) /= 0 )then
            self%msg = 'cartft_calc%new: refused: at least one state and one slot, and an even box'
            return
        endif
        self%l_mlx = .true.
        l_measure  = .false.
        if( present(params) )then
            self%l_mlx = params%l_mlx
            self%nthr  = params%nthr
            l_measure  = params%l_fftw_measure
        endif
        self%nstates = nstates
        self%box     = box
        self%boxpd   = self%padf * box
        if( self%l_mlx )then
            call new_mlx(self, st)
        else
            st = 1
            if( self%nthr < 1 )then
                self%msg = 'cartft_calc%new: refused: the host backend''s team has at least one thread'
            else
                allocate(self%plan_fwd)
                call self%plan_fwd%new_r2c_3d([self%boxpd, self%boxpd, self%boxpd], self%nthr, refusal, &
                    &measure=l_measure)
                if( len(refusal) > 0 )then
                    deallocate(self%plan_fwd)
                    self%msg = 'cartft_calc%new: refused: '//refusal
                else
                    st = 0
                    l  = self%boxpd / 2 + 1
                    allocate(self%cmat_exp(-l:l, -l:l, -l:l, 2 * nstates))
                endif
            endif
        endif
        if( st /= 0 )then
            self%l_mlx   = .false.
            self%nthr    = 1
            self%nstates = 0
            self%box     = 0
            self%boxpd   = 0
            return
        endif
        self%ref_weight = ref_envelope(self%boxpd)
        b2 = box / 2
        allocate(self%shells(-b2:b2, -b2:b2), source=-1)
        do k = -b2, b2
            do h = -b2, b2
                if( h * h + k * k <= b2**2 ) self%shells(h, k) = nint(sqrt(real(h * h + k * k, real64)))
            end do
        end do
        allocate(self%ref_set(2, nstates), source=.false.)
        self%exists = .true.
        call self%new_ptcls(nptcls)
    end subroutine new

    ! idempotent teardown: the device state, killed before it is deallocated, the host backend's plan and
    ! references, and every host array
    subroutine kill( self )
        class(cartft_calc), intent(inout) :: self
        if( allocated(self%ws) )then
            call self%ws%kill()
            deallocate(self%ws)
        endif
        if( allocated(self%plan_fwd) )then
            call self%plan_fwd%kill()
            deallocate(self%plan_fwd)
        endif
        if( allocated(self%cmat_exp) ) deallocate(self%cmat_exp)
        self%nthr = 1
        if( allocated(self%ref_weight) ) deallocate(self%ref_weight)
        if( allocated(self%shells) ) deallocate(self%shells)
        if( allocated(self%ref_set) ) deallocate(self%ref_set)
        if( allocated(self%sigma2) ) deallocate(self%sigma2, self%rsqrt_sigma2, self%sigma2_ok)
        call free_slots(self)
        self%nstates       = 0
        self%nptcls        = 0
        self%box           = 0
        self%boxpd         = 0
        self%batch_kfromto = 0
        self%batch_objfun  = 0
        self%uploaded      = .false.
        self%l_mlx         = .false.
        self%exists        = .false.
        self%msg           = ''
    end subroutine kill

    subroutine free_slots( self )
        class(cartft_calc), intent(inout) :: self
        if( allocated(self%observed) ) deallocate(self%observed, self%transfer, self%power, self%kfromto, self%npix, &
            &self%half, self%objfun, self%valid, self%stale, self%fresh)
    end subroutine free_slots

    subroutine cartft_calc_final( self )
        type(cartft_calc), intent(inout) :: self
        call self%kill()
    end subroutine cartft_calc_final

    ! REFERENCES

    ! the reference of one state and half from a real cube volume (box, box, box): embedded at the centre of the
    ! padded box with its origin at voxel 1, weighted by ref_weight along each axis in double precision, rounded
    ! once, then transformed and expanded on the device, or by FFTW and on the host
    subroutine set_ref( self, state, iseven, volume )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: state
        logical,            intent(in)    :: iseven
        real(real32),       intent(in)    :: volume(:,:,:)
        real(real32), allocatable :: rpad(:,:,:)
        integer                   :: i, j, k, n, m, off, st
        self%msg = ''
        if( .not. self%exists )then
            self%msg = 'cartft_calc%set_ref: refused: no calculator (new)'
            return
        endif
        if( state < 1 .or. state > self%nstates .or. any(shape(volume) /= self%box) )then
            self%msg = 'cartft_calc%set_ref: refused: the state is out of range or the volume is not box**3'
            return
        endif
        n   = self%box
        m   = self%boxpd
        off = (m - n) / 2
        allocate(rpad(m, m, m), source=0._real32)
        do k = 1, n
            do j = 1, n
                do i = 1, n
                    rpad(1 + modulo(i - 1 - n / 2, m), 1 + modulo(j - 1 - n / 2, m), 1 + modulo(k - 1 - n / 2, m)) = &
                        &real(real(volume(i, j, k), real64) * self%ref_weight(i + off) * self%ref_weight(j + off) * &
                        &self%ref_weight(k + off), real32)
                end do
            end do
        end do
        if( self%l_mlx )then
            call set_ref_mlx(self, ref_index(state, iseven), rpad, st)
        else
            call set_ref_host(self, ref_index(state, iseven), rpad, st)
        endif
        if( st == 0 ) self%ref_set(merge(1, 2, iseven), state) = .true.
    end subroutine set_ref

    ! the host's reference iref from the padded weighted cube: FFTW's forward transform over box**3, then every
    ! voxel of the expanded cube under the team by addresses of period boxpd, the conjugate of the Friedel mate
    ! where the first index is negative, so that a tap needs no wrap and no conjugate
    subroutine set_ref_host( self, iref, rpad, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iref
        real(real32),       intent(in)    :: rpad(:,:,:)
        integer,            intent(out)   :: status
        complex(real32), allocatable :: cmat(:,:,:)
        integer,         allocatable :: cych(:), cyck(:), cyckn(:)
        real(real32)                 :: scale
        integer                      :: h, k, m, l, n
        n = self%boxpd
        l = n / 2 + 1
        allocate(cmat(n / 2 + 1, n, n))
        call self%plan_fwd%r2c_3d(rpad, cmat, status)
        if( status /= 0 )then
            self%msg = 'cartft_calc%set_ref: '//fftw_status_text(status)
            return
        endif
        scale = 1._real32 / real(self%box**3, real32)
        allocate(cych(-l:l), cyck(-l:l), cyckn(-l:l))
        do h = -l, l
            cych(h)  = modulo(h + n / 2, n) - n / 2
            cyck(h)  = 1 + modulo(cych(h), n)
            cyckn(h) = 1 + modulo(-cych(h), n)
        end do
        !$omp parallel do collapse(3) schedule(static) default(shared) private(h, k, m) proc_bind(close)
        do m = -l, l
            do k = -l, l
                do h = -l, l
                    if( cych(h) >= 0 )then
                        self%cmat_exp(h, k, m, iref) = cmat(1 + cych(h), cyck(k), cyck(m)) * scale
                    else
                        self%cmat_exp(h, k, m, iref) = conjg(cmat(1 - cych(h), cyckn(k), cyckn(m)) * scale)
                    endif
                end do
            end do
        end do
        !$omp end parallel do
    end subroutine set_ref_host

    pure logical function ref_exists( self, state, iseven )
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: state
        logical,            intent(in) :: iseven
        ref_exists = .false.
        if( .not. self%exists ) return
        if( state < 1 .or. state > self%nstates ) return
        ref_exists = self%ref_set(merge(1, 2, iseven), state)
    end function ref_exists

    ! the box of particles and references
    pure integer function get_box( self )
        class(cartft_calc), intent(in) :: self
        get_box = self%box
    end function get_box

    ! the B-spline gather of one reference at one point q of the native (unpadded) Fourier lattice: the value and
    ! its gradient per native lattice unit (the gather at padf q, its slopes times padf); the point query of the
    ! continuous view refinement on polar sections. The host backend's references only: NaN without one, or for a
    ! point outside the expanded table. Writes nothing, so a team may query concurrently
    subroutine gather_ref( self, state, iseven, q, val, grad )
        class(cartft_calc), intent(in)  :: self
        integer,            intent(in)  :: state
        logical,            intent(in)  :: iseven
        real(real32),       intent(in)  :: q(3)
        complex(real32),    intent(out) :: val, grad(3)
        real(real32) :: loc(3), nan
        integer      :: l
        nan  = ieee_value(nan, ieee_quiet_nan)
        val  = cmplx(nan, nan, real32)
        grad = val
        if( .not. self%ref_exists(state, iseven) .or. .not. allocated(self%cmat_exp) ) return
        loc = real(self%padf, real32) * q
        l   = self%boxpd / 2 + 1
        if( any(abs(nint(loc)) > l - 1) ) return
        call gather(self, ref_index(state, iseven), loc, val, grad)
        grad = real(self%padf, real32) * grad
    end subroutine gather_ref

    ! PARTICLES

    ! the two spectra of the Euclidean objective (shell kfrom.., half), with their inverse square roots and the
    ! shells where they are usable; a Euclidean slot whitened by the previous spectra is stale until set again
    subroutine set_sigma2( self, kfrom, sigma2 )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: kfrom
        real(real32),       intent(in)    :: sigma2(kfrom:,:)
        integer :: k, h, kto
        self%msg = ''
        if( size(sigma2, 2) /= 2 )then
            self%msg = 'cartft_calc%set_sigma2: refused: one spectrum per even/odd half'
            return
        endif
        if( allocated(self%objfun) )then
            where( self%objfun == OBJFUN_EUCLID )
                self%valid = .false.
                self%stale = .true.
                self%fresh = .true.
                self%npix  = 0
            end where
        endif
        kto = ubound(sigma2, 1)
        if( allocated(self%sigma2) ) deallocate(self%sigma2, self%rsqrt_sigma2, self%sigma2_ok)
        allocate(self%sigma2(kfrom:kto, 2), source=sigma2)
        allocate(self%rsqrt_sigma2(kfrom:kto, 2), source=0._real32)
        allocate(self%sigma2_ok(kfrom:kto, 2))
        do h = 1, 2
            do k = kfrom, kto
                self%sigma2_ok(k, h) = sigma2(k, h) > 0._real32 .and. sigma2(k, h) < huge(1._real32)
                if( self%sigma2_ok(k, h) ) self%rsqrt_sigma2(k, h) = 1._real32 / sqrt(sigma2(k, h))
            end do
        end do
    end subroutine set_sigma2

    ! slot iptcl for the correlation: the observation and abs(ctf), unweighted, over kfromto within the disk.
    ! Writes only its slot and calls no library procedure, so a team may fill the slots of a batch
    subroutine set_ptcl_cc( self, iptcl, observed, ctf, kfromto )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iptcl
        complex(real32),    intent(in)    :: observed(-self%box/2:self%box/2, -self%box/2:self%box/2)
        real(real32),       intent(in)    :: ctf(-self%box/2:self%box/2, -self%box/2:self%box/2)
        integer,            intent(in)    :: kfromto(2)
        if( .not. slot_in_range(self, iptcl, 'set_ptcl') ) return
        self%objfun(iptcl)     = OBJFUN_CC
        self%half(iptcl)       = 0
        self%kfromto(:, iptcl) = [max(0, kfromto(1)), min(kfromto(2), self%box / 2)]
        call fill_ptcl(self, iptcl, observed, ctf)
    end subroutine set_ptcl_cc

    ! slot iptcl for the Euclidean objective with the spectrum of its half: the observation and abs(ctf) divided by
    ! sqrt(sigma2) of the pixel's shell, over kfromto within the spectra and the disk
    subroutine set_ptcl_euclid( self, iptcl, observed, ctf, half, kfromto )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iptcl
        complex(real32),    intent(in)    :: observed(-self%box/2:self%box/2, -self%box/2:self%box/2)
        real(real32),       intent(in)    :: ctf(-self%box/2:self%box/2, -self%box/2:self%box/2)
        integer,            intent(in)    :: half
        integer,            intent(in)    :: kfromto(2)
        if( .not. slot_in_range(self, iptcl, 'set_ptcl') ) return
        if( .not. allocated(self%sigma2) .or. half < 1 .or. half > 2 )then
            self%msg = 'cartft_calc%set_ptcl: refused: a Euclidean slot needs its spectra (set_sigma2) and a half'
            return
        endif
        self%objfun(iptcl)     = OBJFUN_EUCLID
        self%half(iptcl)       = half
        self%kfromto(:, iptcl) = [max(lbound(self%sigma2, 1), kfromto(1)), min(kfromto(2), ubound(self%sigma2, 1), &
                                 &self%box / 2)]
        call fill_ptcl(self, iptcl, observed, ctf)
    end subroutine set_ptcl_euclid

    ! SIMPLE's fill_ptcl for the slot's objective, half and band: the whitened observation and transfer on the
    ! pixels of the band, the pixel count, and the power the kernels see (the half plane twice, the centre once)
    subroutine fill_ptcl( self, iptcl, observed, ctf )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iptcl
        complex(real32),    intent(in)    :: observed(-self%box/2:, -self%box/2:)
        real(real32),       intent(in)    :: ctf(-self%box/2:, -self%box/2:)
        real(real32) :: weight
        real(real64) :: half_power, dc_power
        integer      :: h, k, b2, shell, lo, hi
        b2 = self%box / 2
        lo = self%kfromto(1, iptcl)
        hi = self%kfromto(2, iptcl)
        self%valid(iptcl) = .false.
        self%stale(iptcl) = .false.
        self%fresh(iptcl) = .true.
        self%power(iptcl) = 0._real64
        self%npix(iptcl)  = 0
        self%observed(:, :, iptcl) = (0._real32, 0._real32)
        self%transfer(:, :, iptcl) = 0._real32
        if( hi < lo ) return
        if( self%objfun(iptcl) == OBJFUN_EUCLID )then
            if( .not. all(self%sigma2_ok(lo:hi, self%half(iptcl))) ) return
        endif
        half_power = 0._real64
        dc_power   = 0._real64
        do k = -b2, b2
            do h = -b2, b2
                shell = self%shells(h, k)
                if( shell < lo .or. shell > hi ) cycle
                weight = 1._real32
                if( self%objfun(iptcl) == OBJFUN_EUCLID ) weight = self%rsqrt_sigma2(shell, self%half(iptcl))
                self%transfer(h, k, iptcl) = abs(ctf(h, k)) * weight
                self%observed(h, k, iptcl) = observed(h, k) * weight
                self%npix(iptcl) = self%npix(iptcl) + 1
                if( h == 0 .and. k == 0 )then
                    dc_power = abs(cmplx(self%observed(h, k, iptcl), kind=real64))**2
                else if( h > 0 .or. (h == 0 .and. k > 0) )then
                    half_power = half_power + abs(cmplx(self%observed(h, k, iptcl), kind=real64))**2
                endif
            end do
        end do
        self%power(iptcl) = 2._real64 * half_power + dc_power
        self%valid(iptcl) = self%power(iptcl) > NUMERIC_FLOOR
    end subroutine fill_ptcl

    logical function slot_in_range( self, iptcl, proc )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: iptcl
        character(len=*),   intent(in)    :: proc
        slot_in_range = .false.
        if( .not. self%exists )then
            self%msg = 'cartft_calc%'//proc//': refused: no calculator (new)'
        else if( iptcl < 1 .or. iptcl > self%nptcls )then
            self%msg = 'cartft_calc%'//proc//': refused: the particle slot is out of range'
        else
            slot_in_range = .true.
        endif
    end function slot_in_range

    ! whether slot iptcl holds a valid preparation (false for a slot new spectra made stale)
    pure logical function ptcl_is_valid( self, iptcl )
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: iptcl
        ptcl_is_valid = .false.
        if( .not. self%exists ) return
        if( iptcl < 1 .or. iptcl > self%nptcls ) return
        ptcl_is_valid = self%valid(iptcl)
    end function ptcl_is_valid

    ! pixels of slot iptcl's shells in the full disk (0 when unprepared)
    pure integer function get_ptcl_npix( self, iptcl )
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: iptcl
        get_ptcl_npix = 0
        if( .not. self%exists ) return
        if( iptcl < 1 .or. iptcl > self%nptcls ) return
        get_ptcl_npix = self%npix(iptcl)
    end function get_ptcl_npix

    ! the normalising power of a valid slot, whitened for the Euclidean objective; NaN for an invalid slot
    real(real64) function get_ptcl_power( self, iptcl )
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: iptcl
        get_ptcl_power = ieee_value(1._real64, ieee_quiet_nan)
        if( self%ptcl_is_valid(iptcl) ) get_ptcl_power = self%power(iptcl)
    end function get_ptcl_power

    ! nptcls empty particle slots, the slots of one batch, keeping the references
    subroutine new_ptcls( self, nptcls )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: nptcls
        integer :: b2
        self%msg = ''
        if( .not. self%exists .or. nptcls < 1 )then
            self%msg = 'cartft_calc%new_ptcls: refused: no calculator (new), or no slot'
            return
        endif
        call free_slots(self)
        b2 = self%box / 2
        self%nptcls = nptcls
        allocate(self%observed(-b2:b2, -b2:b2, nptcls), source=(0._real32, 0._real32))
        allocate(self%transfer(-b2:b2, -b2:b2, nptcls), source=0._real32)
        allocate(self%power(nptcls), source=0._real64)
        allocate(self%kfromto(2, nptcls), source=0)
        allocate(self%npix(nptcls), self%half(nptcls), self%objfun(nptcls), source=0)
        allocate(self%valid(nptcls), self%stale(nptcls), self%fresh(nptcls), source=.false.)
        self%uploaded      = .false.
        self%batch_kfromto = 0
        self%batch_objfun  = 0
    end subroutine new_ptcls

    ! the batch's band and objective from its first valid slot, every other slot that differs refused, the pixel
    ! table in SIMPLE's loop order (k outer, h from 0 or 1; the centre after when the band starts at shell 0; pixels
    ! of zero weight to a multiple of the quantum) and the slots packed on it, uploaded; once after slots changed
    subroutine ensure_upload( self, status )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(out)   :: status
        complex(real32), allocatable :: obs(:,:)
        real(real32),    allocatable :: tr(:,:), table(:,:)
        character(len=16)            :: buf
        integer                      :: i, h, k, n, np, kfrom, kto, first
        status = 0
        if( self%uploaded .and. .not. any(self%fresh) ) return
        status = 1
        first  = 0
        do i = 1, self%nptcls
            if( self%valid(i) )then
                first = i
                exit
            endif
        end do
        if( first == 0 )then
            self%msg = 'cartft_calc: refused: the batch has no valid particle slot'
            return
        endif
        self%batch_kfromto = self%kfromto(:, first)
        self%batch_objfun  = self%objfun(first)
        do i = first + 1, self%nptcls
            if( .not. self%valid(i) ) cycle
            if( any(self%kfromto(:, i) /= self%batch_kfromto) .or. self%objfun(i) /= self%batch_objfun )then
                self%valid(i) = .false.
                write(buf, '(i0)') i
                self%msg = 'cartft_calc: slot '//trim(buf)//' refused: its band or objective differs from the batch''s'
            endif
        end do
        kfrom = self%batch_kfromto(1)
        kto   = self%batch_kfromto(2)
        n     = 0
        do k = -kto, kto
            do h = merge(0, 1, k > 0), kto
                if( self%shells(h, k) >= kfrom .and. self%shells(h, k) <= kto ) n = n + 1
            end do
        end do
        if( kfrom == 0 ) n = n + 1
        np = CARTFT_PIX_QUANTUM * ((n + CARTFT_PIX_QUANTUM - 1) / CARTFT_PIX_QUANTUM)
        allocate(table(4, np), source=0._real32)
        n = 0
        do k = -kto, kto
            do h = merge(0, 1, k > 0), kto
                if( self%shells(h, k) < kfrom .or. self%shells(h, k) > kto ) cycle
                n = n + 1
                table(:, n) = real([h, k, 2, self%shells(h, k) - kfrom + 1], real32)
            end do
        end do
        if( kfrom == 0 )then
            n = n + 1
            table(:, n) = [0._real32, 0._real32, 1._real32, 1._real32]
        endif
        allocate(obs(np, self%nptcls), tr(np, self%nptcls))
        do i = 1, self%nptcls
            do k = 1, np
                obs(k, i) = self%observed(nint(table(1, k)), nint(table(2, k)), i)
                tr(k, i)  = self%transfer(nint(table(1, k)), nint(table(2, k)), i)
            end do
        end do
        call upload_mlx(self, obs, tr, table, status)
        if( status /= 0 ) return
        self%fresh    = .false.
        self%uploaded = .true.
    end subroutine ensure_upload

    ! EVALUATION

    ! the unweighted full-disk prediction S(shift) G(rotmat) V of one reference on the pixels of shells 0 .. box/2,
    ! zero outside; before CTF and whitening. Zero on a refusal (message)
    subroutine predict( self, state, iseven, rotmat, shift, prediction )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: state
        logical,            intent(in)    :: iseven
        real(real64),       intent(in)    :: rotmat(3, 3), shift(2)
        complex(real32),    intent(out)   :: prediction(-self%box/2:self%box/2, -self%box/2:self%box/2)
        type(cartft_eval_entries)    :: ent
        complex(real32), allocatable :: values(:)
        real(real32),    allocatable :: hk(:,:)
        integer                      :: h, k, n, b2, st
        prediction = (0._real32, 0._real32)
        self%msg   = ''
        if( .not. self%ref_exists(state, iseven) )then
            self%msg = 'cartft_calc%predict: refused: the reference is not set (set_ref)'
            return
        endif
        b2 = self%box / 2
        n  = count(self%shells >= 0)
        allocate(hk(2, n))
        n = 0
        do k = -b2, b2
            do h = -b2, b2
                if( self%shells(h, k) < 0 ) cycle
                n = n + 1
                hk(:, n) = real([h, k], real32)
            end do
        end do
        if( .not. self%l_mlx )then
            call predict_host(self, ref_index(state, iseven), rotmat, shift, prediction)
            return
        endif
        call entries_of(self, [ref_index(state, iseven)], single_batch(state, iseven, 1, rotmat, shift), ent)
        call predict_mlx(self, ent, hk, values, st)
        if( st /= 0 ) return
        do n = 1, size(values)
            prediction(nint(hk(1, n)), nint(hk(2, n))) = values(n)
        end do
    end subroutine predict

    ! the host's prediction of reference iref on the disk: the shift's phase times the gathered value
    subroutine predict_host( self, iref, rotmat, shift, prediction )
        class(cartft_calc), intent(in)    :: self
        integer,            intent(in)    :: iref
        real(real64),       intent(in)    :: rotmat(3, 3), shift(2)
        complex(real32),    intent(inout) :: prediction(-self%box/2:, -self%box/2:)
        complex(real32) :: eh(-self%box/2:self%box/2), ek(-self%box/2:self%box/2), val, dval(3)
        real(real64)    :: row1(3), row2(3)
        real(real32)    :: loc(3)
        integer         :: h, k, b2
        b2 = self%box / 2
        call shift_phase_tables(self, shift, eh, ek)
        row1 = real(self%padf, real64) * rotmat(1, :)
        row2 = real(self%padf, real64) * rotmat(2, :)
        !$omp parallel do schedule(static) default(shared) private(h, k, loc, val, dval) proc_bind(close)
        do k = -b2, b2
            do h = -b2, b2
                if( self%shells(h, k) < 0 ) cycle
                loc = real(real(h, real64) * row1 + real(k, real64) * row2, real32)
                call gather(self, iref, loc, val, dval)
                prediction(h, k) = eh(h) * ek(k) * val
            end do
        end do
        !$omp end parallel do
    end subroutine predict_host

    ! the objective, five-vector gradient and 5 x 5 scaled Gauss-Newton matrix (rotations 1:3, shifts 4:5) of one
    ! pose; with shell_residual (one element per shell of the slot's band, from its first) the whitened |r|**2 per
    ! shell of a Euclidean slot, zero for the correlation. NaN on a refusal (message). On the host backend it is the
    ! evaluation of one particle by the calling thread: it writes nothing of the calculator unless it refuses or a
    ! message is left to clear, so a team may evaluate the particles of a batch whose seeds were evaluated
    subroutine pose_normal_terms( self, state, iseven, iptcl, rotmat, shift, objective, gradient, hessian, shell_residual )
        class(cartft_calc),     intent(inout) :: self
        integer,                intent(in)    :: state, iptcl
        logical,                intent(in)    :: iseven
        real(real64),           intent(in)    :: rotmat(3, 3), shift(2)
        real(real64),           intent(out)   :: objective, gradient(5), hessian(5, 5)
        real(real64), optional, intent(out)   :: shell_residual(:)
        type(cartft_pose_batch) :: batch
        type(cartft_pose_terms) :: terms
        type(normal_terms)      :: nt
        real(real64)            :: s(NSUM_MAX + self%box / 2 + 1)
        integer                 :: n, code, ids(2)
        if( .not. self%l_mlx )then
            ids  = [2 * (state - 1) + merge(1, 2, iseven), iptcl]
            code = host_refusal(self, state, iseven, iptcl)
            if( code /= 0 )then
                call nan_terms(nt)
                self%msg = trim(HOST_REFUSALS(code))
            else
                if( allocated(self%msg) )then
                    if( len(self%msg) > 0 ) self%msg = ''
                endif
                call host_sums(self, ids, rotmat, shift, s)
                call finalize_host_terms(self, iptcl, s, nt)
            endif
            objective = nt%objective
            gradient  = nt%gradient
            hessian   = nt%hessian
            if( present(shell_residual) )then
                shell_residual = 0._real64
                if( code == 0 )then
                    if( self%objfun(iptcl) == OBJFUN_EUCLID )then
                        n = min(size(shell_residual), self%kfromto(2, iptcl) - self%kfromto(1, iptcl) + 1)
                        shell_residual(1:n) = s(NSUM_MAX + 1:NSUM_MAX + n)
                    endif
                endif
            endif
            return
        endif
        batch = single_batch(state, iseven, iptcl, rotmat, shift)
        call self%pose_normal_terms_batch(batch, terms, shells=present(shell_residual))
        objective = terms%objective(1)
        gradient  = terms%gradient(:, 1)
        hessian   = terms%hessian(:, :, 1)
        if( present(shell_residual) )then
            shell_residual = 0._real64
            if( allocated(terms%shell_residual) )then
                n = min(size(shell_residual), size(terms%shell_residual, 1))
                shell_residual(1:n) = terms%shell_residual(1:n, 1)
            endif
        endif
    end subroutine pose_normal_terms

    ! the objective, the shift's two-vector gradient and its 2 x 2 block at a fixed rotation, from the pose
    ! evaluation's sums
    subroutine shift_normal_terms( self, state, iseven, iptcl, rotmat, shift, objective, gradient, hessian )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: state, iptcl
        logical,            intent(in)    :: iseven
        real(real64),       intent(in)    :: rotmat(3, 3), shift(2)
        real(real64),       intent(out)   :: objective, gradient(2), hessian(2, 2)
        type(cartft_pose_batch) :: batch
        type(cartft_pose_terms) :: terms
        batch = single_batch(state, iseven, iptcl, rotmat, shift)
        call self%pose_normal_terms_batch(batch, terms)
        objective = terms%objective(1)
        gradient  = terms%gradient(4:5, 1)
        hessian   = terms%hessian(4:5, 4:5, 1)
    end subroutine shift_normal_terms

    ! the normal terms of every entry of a batch in one evaluation: per entry the slot, state, half, rotation and
    ! shift; with shells the residual's power by shell too (a second launch). NaN everywhere on a refusal (message).
    ! On the host backend one entry per iteration of the team's loop, each slot on its own band and objective
    subroutine pose_normal_terms_batch( self, batch, terms, shells )
        class(cartft_calc),      intent(inout) :: self
        type(cartft_pose_batch), intent(in)    :: batch
        type(cartft_pose_terms), intent(out)   :: terms
        logical, optional,       intent(in)    :: shells
        type(cartft_eval_entries) :: ent
        type(normal_terms)        :: nt
        real(real32), allocatable :: partials(:,:,:)
        real(real64), allocatable :: s(:)
        real(real64)              :: nan
        integer,      allocatable :: refs(:)
        integer                   :: n, i, st, nb, code
        n   = size(batch%iptcl)
        nan = ieee_value(1._real64, ieee_quiet_nan)
        allocate(terms%objective(n), terms%gradient(5, n), terms%hessian(5, 5, n), terms%scale(n))
        terms%objective = nan
        terms%gradient  = nan
        terms%hessian   = nan
        terms%scale     = nan
        self%msg        = ''
        if( .not. self%exists )then
            self%msg = 'cartft_calc: refused: no calculator (new)'
            return
        endif
        if( .not. self%l_mlx )then
            do i = 1, n
                code = host_refusal(self, batch%state(i), batch%iseven(i), batch%iptcl(i))
                if( code /= 0 )then
                    self%msg = trim(HOST_REFUSALS(code))
                    return
                endif
            end do
            call host_terms_batch(self, batch, terms, shells)
            return
        endif
        allocate(refs(n))
        do i = 1, n
            if( .not. self%ref_exists(batch%state(i), batch%iseven(i)) )then
                self%msg = 'cartft_calc: refused: an entry''s reference is not set (set_ref)'
                return
            endif
            if( batch%iptcl(i) < 1 .or. batch%iptcl(i) > self%nptcls )then
                self%msg = 'cartft_calc: refused: an entry''s particle slot is out of range'
                return
            endif
            refs(i) = ref_index(batch%state(i), batch%iseven(i))
        end do
        call ensure_upload(self, st)
        if( st /= 0 ) return
        do i = 1, n
            if( .not. self%valid(batch%iptcl(i)) )then
                self%msg = 'cartft_calc: refused: an entry''s particle slot is not valid'
                return
            endif
        end do
        call entries_of(self, refs, batch, ent)
        call evaluate_mlx(self, ent, partials, st)
        if( st /= 0 ) return
        do i = 1, n
            s = sum(real(partials(:, :, i), real64), dim=2)
            if( ent%euclid )then
                call finalize_euclid_normal_terms(self%power(batch%iptcl(i)), s, nt)
            else
                call finalize_cc_residual_terms(self%power(batch%iptcl(i)), cc_device_layout(self%power(batch%iptcl(i)), &
                    &s), nt)
            endif
            terms%objective(i)     = nt%objective
            terms%gradient(:, i)   = nt%gradient
            terms%hessian(:, :, i) = nt%hessian
            terms%scale(i)         = nt%scale
        end do
        if( .not. present(shells) ) return
        if( .not. shells ) return
        nb = self%batch_kfromto(2) - self%batch_kfromto(1) + 1
        allocate(terms%shell_residual(nb, n), source=0._real64)
        if( .not. ent%euclid ) return
        ent%shells = .true.
        call evaluate_mlx(self, ent, partials, st)
        if( st /= 0 ) return
        do i = 1, n
            terms%shell_residual(1:min(nb, size(partials, 1)), i) = real(partials(1:min(nb, size(partials, 1)), 1, i), &
                &real64)
        end do
    end subroutine pose_normal_terms_batch

    ! THE HOST EVALUATION

    ! why the host refuses an entry (an index of HOST_REFUSALS), or 0
    pure integer function host_refusal( self, state, iseven, iptcl ) result(code)
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: state, iptcl
        logical,            intent(in) :: iseven
        code = 0
        if( .not. self%exists )then
            code = 1
        else if( .not. self%ref_exists(state, iseven) )then
            code = 2
        else if( iptcl < 1 .or. iptcl > self%nptcls )then
            code = 3
        else if( .not. self%valid(iptcl) )then
            code = 4
        endif
    end function host_refusal

    ! the entries of a batch whose entries were not refused, one per iteration of the team's loop: the sums into a
    ! column each, then SIMPLE's finaliser of the slot's objective; with shells the residual's power by shell
    subroutine host_terms_batch( self, batch, terms, shells )
        class(cartft_calc),      intent(in)    :: self
        type(cartft_pose_batch), intent(in)    :: batch
        type(cartft_pose_terms), intent(inout) :: terms
        logical, optional,       intent(in)    :: shells
        type(normal_terms)        :: nt
        real(real64), allocatable :: s(:,:)
        integer                   :: n, i, nb, ip
        logical                   :: l_shells
        n = size(batch%iptcl)
        allocate(s(NSUM_MAX + self%box / 2 + 1, n))
        !$omp parallel do schedule(static) default(shared) private(i, nt) proc_bind(close)
        do i = 1, n
            call host_sums(self, [2 * (batch%state(i) - 1) + merge(1, 2, batch%iseven(i)), batch%iptcl(i)], &
                &batch%rotmat(:, :, i), batch%shift(:, i), s(:, i))
            call finalize_host_terms(self, batch%iptcl(i), s(:, i), nt)
            terms%objective(i)     = nt%objective
            terms%gradient(:, i)   = nt%gradient
            terms%hessian(:, :, i) = nt%hessian
            terms%scale(i)         = nt%scale
        end do
        !$omp end parallel do
        l_shells = .false.
        if( present(shells) ) l_shells = shells
        if( .not. l_shells ) return
        nb = 0
        do i = 1, n
            nb = max(nb, self%kfromto(2, batch%iptcl(i)) - self%kfromto(1, batch%iptcl(i)) + 1)
        end do
        allocate(terms%shell_residual(nb, n), source=0._real64)
        do i = 1, n
            ip = batch%iptcl(i)
            if( self%objfun(ip) /= OBJFUN_EUCLID ) cycle
            nb = self%kfromto(2, ip) - self%kfromto(1, ip) + 1
            terms%shell_residual(1:nb, i) = s(NSUM_MAX + 1:NSUM_MAX + nb, i)
        end do
    end subroutine host_terms_batch

    ! SIMPLE's finaliser of slot iptcl's objective on the sums s
    subroutine finalize_host_terms( self, iptcl, s, nt )
        class(cartft_calc), intent(in)  :: self
        integer,            intent(in)  :: iptcl
        real(real64),       intent(in)  :: s(:)
        type(normal_terms), intent(out) :: nt
        if( self%objfun(iptcl) == OBJFUN_EUCLID )then
            call finalize_euclid_normal_terms(self%power(iptcl), s(1:NSUM_EUCLID), nt)
        else
            call finalize_cc_residual_terms(self%power(iptcl), s(1:NSUM_CC), nt)
        endif
    end subroutine finalize_host_terms

    ! the shift's phases exp(2 pi i h shift(1) / box) and exp(2 pi i k shift(2) / box) of every index of the disk,
    ! computed in double precision and rounded once
    subroutine shift_phase_tables( self, shift, eh, ek )
        class(cartft_calc), intent(in)  :: self
        real(real64),       intent(in)  :: shift(2)
        complex(real32),    intent(out) :: eh(-self%box/2:), ek(-self%box/2:)
        real(real64) :: arg
        integer      :: i
        do i = -self%box / 2, self%box / 2
            arg   = 2._real64 * PI * real(i, real64) * shift(1) / real(self%box, real64)
            eh(i) = cmplx(cos(arg), sin(arg), kind=real32)
            arg   = 2._real64 * PI * real(i, real64) * shift(2) / real(self%box, real64)
            ek(i) = cmplx(cos(arg), sin(arg), kind=real32)
        end do
    end subroutine shift_phase_tables

    ! the value val and the three derivatives dval of reference iref at the padded coordinates loc: per axis the
    ! nearest point and the quadratic B-spline's weights and slopes at the offset from it, 27 taps of the
    ! expanded cube
    pure subroutine gather( self, iref, loc, val, dval )
        class(cartft_calc), intent(in)  :: self
        integer,            intent(in)  :: iref
        real(real32),       intent(in)  :: loc(3)
        complex(real32),    intent(out) :: val, dval(3)
        complex(real32) :: g, gx, gsx, gxy, gsxy, gxsy
        real(real32)    :: t, w(-1:1, 3), sl(-1:1, 3)
        integer         :: m(3), a, i, j, k
        do a = 1, 3
            m(a)      = nint(loc(a))
            t         = loc(a) - real(m(a), real32)
            w(-1, a)  = 0.5_real32 * (t - 0.5_real32)**2
            w(0, a)   = 0.75_real32 - t * t
            w(1, a)   = 0.5_real32 * (t + 0.5_real32)**2
            sl(-1, a) = t - 0.5_real32
            sl(0, a)  = -2._real32 * t
            sl(1, a)  = t + 0.5_real32
        end do
        val  = (0._real32, 0._real32)
        dval = (0._real32, 0._real32)
        do k = -1, 1
            gxy  = (0._real32, 0._real32)
            gsxy = (0._real32, 0._real32)
            gxsy = (0._real32, 0._real32)
            do j = -1, 1
                gx  = (0._real32, 0._real32)
                gsx = (0._real32, 0._real32)
                do i = -1, 1
                    g   = self%cmat_exp(m(1) + i, m(2) + j, m(3) + k, iref)
                    gx  = gx + w(i, 1) * g
                    gsx = gsx + sl(i, 1) * g
                end do
                gxy  = gxy + w(j, 2) * gx
                gsxy = gsxy + w(j, 2) * gsx
                gxsy = gxsy + sl(j, 2) * gx
            end do
            val     = val + w(k, 3) * gxy
            dval(1) = dval(1) + w(k, 3) * gsxy
            dval(2) = dval(2) + w(k, 3) * gxsy
            dval(3) = dval(3) + sl(k, 3) * gxy
        end do
    end subroutine gather

    ! the sums of one entry (ids: the reference and the slot) at one pose, in SIMPLE's loop over the half plane of the
    ! slot's band (k outer), each pixel standing for its Friedel mate as well, the centre pixel apart when the band
    ! starts at shell 0. The Euclidean objective: the 23 products of every pixel added in float32 per block of
    ! CART_POSE_BLOCK pixels, each block added in double, the centre's residual in double; and from s(NSUM_MAX + 1)
    ! the residual's power by shell. The correlation: SIMPLE's residual form (cc_sums)
    subroutine host_sums( self, ids, rotmat, shift, s )
        class(cartft_calc), intent(in)  :: self
        integer,            intent(in)  :: ids(2)
        real(real64),       intent(in)  :: rotmat(3, 3), shift(2)
        real(real64),       intent(out) :: s(:)
        complex(real32)   :: ph(2 * self%box + 2)
        real(real64)      :: rows(3, 2), dc
        real(real32)      :: qs(NSUM_EUCLID), s32(NSUM_EUCLID), correction(NSUM_EUCLID), next(NSUM_EUCLID)
        type(pixel_terms) :: px
        integer           :: ip, h, k, kfrom, kto, shell, nblk, nh
        nh    = self%box / 2 + 1
        ip    = ids(2)
        kfrom = self%kfromto(1, ip)
        kto   = self%kfromto(2, ip)
        s     = 0._real64
        ! the shift's phases of h, then of k, each over -box/2 .. box/2
        call shift_phase_tables(self, shift, ph(1:self%box + 1), ph(self%box + 2:))
        ! the padded rotation rows: pixel (h, k) samples h rows(:, 1) + k rows(:, 2)
        rows(:, 1) = real(self%padf, real64) * rotmat(1, :)
        rows(:, 2) = real(self%padf, real64) * rotmat(2, :)
        if( self%objfun(ip) /= OBJFUN_EUCLID )then
            call cc_sums(self, ids, rows, ph, s)
            return
        endif
        s32        = 0._real32
        correction = 0._real32
        nblk       = 0
        do k = -kto, kto
            do h = merge(0, 1, k > 0), kto
                shell = self%shells(h, k)
                if( shell < kfrom .or. shell > kto ) cycle
                px = pixel_of(self, ids, [h, k], rows, ph(nh + h) * ph(3 * nh - 1 + k))
                qs(1) = px%r2
                qs(2:4) = px%jr * real(px%res) + px%ji * aimag(px%res)
                qs(5) = px%fh * px%q
                qs(6) = px%fk * px%q
                qs(7:21) = px%hes
                qs(22) = px%fw * px%m2
                qs(23) = px%fw * px%xmr
                ! Retain each block's lost low bits in float32; reassociation would erase the correction.
                qs         = qs - correction
                next       = s32 + qs
                correction = (next - s32) - qs
                s32        = next
                nblk = nblk + 1
                s(NSUM_MAX + shell - kfrom + 1) = s(NSUM_MAX + shell - kfrom + 1) + 2._real64 * real(px%r2, real64)
                if( nblk == CART_POSE_BLOCK )then
                    s(1:NSUM_EUCLID) = s(1:NSUM_EUCLID) + 2._real64 * real(s32, real64)
                    s32        = 0._real32
                    correction = 0._real32
                    nblk       = 0
                endif
            end do
        end do
        s(1:NSUM_EUCLID) = s(1:NSUM_EUCLID) + 2._real64 * real(s32, real64)
        if( kfrom == 0 )then
            ! the centre pixel in double precision: its residual only (no Jacobian, no frequency)
            dc              = dc_residual_power(self, ids)
            s(1)            = s(1) + dc
            s(NSUM_MAX + 1) = s(NSUM_MAX + 1) + dc
        endif
    end subroutine host_sums

    ! one pixel (h, k) = hk of an entry at the padded rotation rows and the pixel's shift phase ph: the model M = ph
    ! transfer V, the rotation Jacobians ph transfer (dV x loc), the observation, the shift's frequencies and the
    ! products the sums read, all in single precision
    function pixel_of( self, ids, hk, rows, ph ) result(px)
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: ids(2), hk(2)
        real(real64),       intent(in) :: rows(3, 2)
        complex(real32),    intent(in) :: ph
        type(pixel_terms) :: px
        complex(real32)   :: val, dval(3), wp, jac(3)
        real(real32)      :: loc(3), fs, u(3)
        integer           :: a, b, i
        fs  = real(2._real64 * PI / real(self%box, real64), real32)
        loc = real(real(hk(1), real64) * rows(:, 1) + real(hk(2), real64) * rows(:, 2), real32)
        call gather(self, ids(1), loc, val, dval)
        wp       = ph * self%transfer(hk(1), hk(2), ids(2))
        px%model = wp * val
        px%x     = self%observed(hk(1), hk(2), ids(2))
        ! the Jacobian of rotation component a: phase transfer (dV x loc)_a
        jac(1) = wp * (dval(2) * loc(3) - dval(3) * loc(2))
        jac(2) = wp * (dval(3) * loc(1) - dval(1) * loc(3))
        jac(3) = wp * (dval(1) * loc(2) - dval(2) * loc(1))
        px%jr  = real(jac)
        px%ji  = aimag(jac)
        px%fh  = real(hk(1), real32) * fs
        px%fk  = real(hk(2), real32) * fs
        px%fw  = px%fh * px%fh + px%fk * px%fk
        px%m2  = real(px%model)**2 + aimag(px%model)**2
        px%xmr = real(px%x) * real(px%model) + aimag(px%x) * aimag(px%model)
        px%q   = real(px%x) * aimag(px%model) - aimag(px%x) * real(px%model)
        px%res = px%model - px%x
        px%r2  = real(px%res)**2 + aimag(px%res)**2
        do a = 1, 3
            u(a) = px%jr(a) * aimag(px%model) - px%ji(a) * real(px%model)
        end do
        ! the 15 distinct entries of the matrix: its upper triangle row by row
        i = 0
        do a = 1, 3
            do b = a, 3
                i = i + 1
                px%hes(i) = px%jr(a) * px%jr(b) + px%ji(a) * px%ji(b)
            end do
            px%hes(i + 1) = -px%fh * u(a)
            px%hes(i + 2) = -px%fk * u(a)
            i = i + 2
        end do
        px%hes(13) = px%fh * px%fh * px%m2
        px%hes(14) = px%fh * px%fk * px%m2
        px%hes(15) = px%fk * px%fk * px%m2
    end function pixel_of

    ! the centre pixel's model in double precision from its single-precision value: transfer(0, 0) V(0)
    complex(real64) function dc_model( self, ids ) result(m)
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: ids(2)
        complex(real32) :: val, dval(3)
        call gather(self, ids(1), [0._real32, 0._real32, 0._real32], val, dval)
        m = real(self%transfer(0, 0, ids(2)), real64) * cmplx(val, kind=real64)
    end function dc_model

    ! the centre pixel's |M - X|**2 in double precision
    real(real64) function dc_residual_power( self, ids ) result(r2)
        class(cartft_calc), intent(in) :: self
        integer,            intent(in) :: ids(2)
        complex(real64) :: r
        r  = dc_model(self, ids) - cmplx(self%observed(0, 0, ids(2)), kind=real64)
        r2 = real(conjg(r) * r, real64)
    end function dc_residual_power

    ! SIMPLE's correlation in residual form, 1 - cc = |m - x|**2 / 2 for the unit-norm model m = M / |M| and
    ! observation x = X / |X|: the model's power first (float32 per block of CART_POSE_BLOCK pixels, added in double,
    ! the centre's in double), its reciprocal and the observation's rounded once to float32, then the 27 sums of the
    ! residual r = m - x per block, corrected in double for the rounded scales; into s the corrected terms (cc_layout)
    subroutine cc_sums( self, ids, rows, ph, s )
        class(cartft_calc), intent(in)    :: self
        integer,            intent(in)    :: ids(2)
        real(real64),       intent(in)    :: rows(3, 2)
        complex(real32),    intent(in)    :: ph(:)
        real(real64),       intent(inout) :: s(:)
        type(pixel_terms) :: px
        complex(real64)   :: dcm, dcr
        real(real64)      :: power, pm, mnorm, alpha, beta, c(27)
        real(real32)      :: p32, qs(27), s32(27), ms, os, nr, ni, rr, ri, qr
        integer           :: ip, h, k, kfrom, kto, shell, nblk, nh
        ip    = ids(2)
        kfrom = self%kfromto(1, ip)
        kto   = self%kfromto(2, ip)
        nh    = self%box / 2 + 1
        power = self%power(ip)
        ! the model's power: the half plane twice and the centre once
        pm   = 0._real64
        p32  = 0._real32
        nblk = 0
        do k = -kto, kto
            do h = merge(0, 1, k > 0), kto
                shell = self%shells(h, k)
                if( shell < kfrom .or. shell > kto ) cycle
                px   = pixel_of(self, ids, [h, k], rows, ph(nh + h) * ph(3 * nh - 1 + k))
                p32  = p32 + px%m2
                nblk = nblk + 1
                if( nblk == CART_POSE_BLOCK )then
                    pm   = pm + real(p32, real64)
                    p32  = 0._real32
                    nblk = 0
                endif
            end do
        end do
        pm  = 2._real64 * (pm + real(p32, real64))
        dcm = (0._real64, 0._real64)
        if( kfrom == 0 ) dcm = dc_model(self, ids)
        pm = pm + real(conjg(dcm) * dcm, real64)
        if( pm <= NUMERIC_FLOOR .or. power <= NUMERIC_FLOOR )then
            s(1:NSUM_CC) = ieee_value(1._real64, ieee_quiet_nan)
            return
        endif
        mnorm = sqrt(pm)
        ms    = real(1._real64 / mnorm, real32)
        os    = real(1._real64 / sqrt(power), real32)
        c     = 0._real64
        s32   = 0._real32
        nblk  = 0
        do k = -kto, kto
            do h = merge(0, 1, k > 0), kto
                shell = self%shells(h, k)
                if( shell < kfrom .or. shell > kto ) cycle
                px = pixel_of(self, ids, [h, k], rows, ph(nh + h) * ph(3 * nh - 1 + k))
                ! the unit-norm model and the residual against the unit-norm observation; Im(conj(r) M)
                nr = ms * real(px%model)
                ni = ms * aimag(px%model)
                rr = nr - os * real(px%x)
                ri = ni - os * aimag(px%x)
                qr = rr * aimag(px%model) - ri * real(px%model)
                qs(1)     = rr * rr + ri * ri
                qs(2:4)   = px%jr * rr + px%ji * ri
                qs(5)     = -px%fh * qr
                qs(6)     = -px%fk * qr
                qs(7:9)   = px%jr * nr + px%ji * ni
                qs(10:24) = px%hes
                qs(25)    = px%fw * px%m2
                qs(26)    = px%fw * px%xmr
                qs(27)    = rr * nr + ri * ni
                s32  = s32 + qs
                nblk = nblk + 1
                if( nblk == CART_POSE_BLOCK )then
                    c    = c + real(s32, real64)
                    s32  = 0._real32
                    nblk = 0
                endif
            end do
        end do
        c = c + real(s32, real64)
        ! the pass normalized by the float32 scales: r_s = alpha m - beta x = beta r + (alpha - beta) m, so
        ! r = (r_s - (alpha - beta) m) / beta (the half plane's |m|**2 is (P - |M_dc|**2) / 2 / P)
        alpha     = real(ms, real64) * mnorm
        beta      = real(os, real64) * sqrt(power)
        c(7:9)    = c(7:9) / alpha
        c(2:4)    = (c(2:4) - (alpha - beta) * c(7:9)) / beta
        c(5:6)    = c(5:6) / beta
        c(1)      = (c(1) - 2._real64 * (alpha - beta) * c(27) / alpha + (alpha - beta)**2 * 0.5_real64 * &
            &(pm - real(conjg(dcm) * dcm, real64)) / pm) / beta**2
        ! each half-plane pixel stands for its Friedel mate as well; the centre has no Jacobian
        c = 2._real64 * c
        if( kfrom == 0 )then
            dcr  = dcm / mnorm - cmplx(self%observed(0, 0, ip), kind=real64) / sqrt(power)
            c(1) = c(1) + real(conjg(dcr) * dcr, real64)
        endif
        s(1:NSUM_CC) = cc_layout(c, pm)
    end subroutine cc_sums

    ! the correlation's terms as the finaliser reads them: the residual's power, the gradient sums, the model's
    ! gradient (its shift components zero), the matrix's upper triangle, the frequency-weighted power and cross term,
    ! the model's power; c holds the residual sums in cc_sums' order after the correction
    pure function cc_layout( c, pm ) result(s)
        real(real64), intent(in) :: c(27), pm
        real(real64) :: s(NSUM_CC)
        s(1)     = c(1)
        s(2:6)   = c(2:6)
        s(7:9)   = c(7:9)
        s(10:11) = 0._real64
        s(12:26) = c(10:24)
        s(27)    = c(25)
        s(28)    = c(26)
        s(29)    = pm
    end function cc_layout

    ! the device's correlation sums r (29: the 27 residual sums over every pixel with its multiplicity, the model's
    ! power, the model's scale as one partial) corrected in double as cc_sums corrects its own, for the observation's
    ! scale real(1 / sqrt(power)) the device was given; the centre is one of the pixels, so the model's |m|**2 is 1
    pure function cc_device_layout( power, r ) result(s)
        real(real64), intent(in) :: power, r(:)
        real(real64) :: s(NSUM_CC), c(27), alpha, beta, pm
        pm = r(28)
        if( pm <= NUMERIC_FLOOR .or. power <= NUMERIC_FLOOR )then
            s = ieee_value(1._real64, ieee_quiet_nan)
            return
        endif
        alpha  = r(29) * sqrt(pm)
        beta   = real(real(1._real64 / sqrt(power), real32), real64) * sqrt(power)
        c      = r(1:27)
        c(7:9) = c(7:9) / alpha
        c(2:4) = (c(2:4) - (alpha - beta) * c(7:9)) / beta
        c(5:6) = c(5:6) / beta
        c(1)   = (c(1) - 2._real64 * (alpha - beta) * c(27) / alpha + (alpha - beta)**2) / beta**2
        s      = cc_layout(c, pm)
    end function cc_device_layout

    ! the device's entries: per entry the slot, the reference and the rows (2 R(1, :), 2 R(2, :), shift) computed in
    ! double precision and rounded once, and the observation's scale real(1 / sqrt(power)) of the correlation
    subroutine entries_of( self, refs, batch, ent )
        class(cartft_calc),        intent(in)  :: self
        integer,                   intent(in)  :: refs(:)
        type(cartft_pose_batch),   intent(in)  :: batch
        type(cartft_eval_entries), intent(out) :: ent
        integer :: i
        ent%slot = batch%iptcl
        ent%ref  = refs
        allocate(ent%rows(9, size(refs)))
        do i = 1, size(refs)
            ent%rows(1:3, i) = real(real(self%padf, real64) * batch%rotmat(1, :, i), real32)
            ent%rows(4:6, i) = real(real(self%padf, real64) * batch%rotmat(2, :, i), real32)
            ent%rows(7:8, i) = real(batch%shift(:, i), real32)
            ent%rows(9, i)   = 0._real32
            if( .not. allocated(self%power) ) cycle
            if( batch%iptcl(i) < 1 .or. batch%iptcl(i) > size(self%power) ) cycle
            if( self%power(batch%iptcl(i)) > 0._real64 ) ent%rows(9, i) = real(1._real64 / &
                &sqrt(self%power(batch%iptcl(i))), real32)
        end do
        ent%euclid = self%batch_objfun /= OBJFUN_CC
    end subroutine entries_of

    ! the graph form's entries per tile and partials per sum of an entry
    subroutine set_eval_tile( self, tile, blocks )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tile, blocks
        self%msg = ''
        if( self%l_mlx )then
            call set_eval_tile_mlx(self, tile, blocks)
        else
            self%msg = 'cartft_calc%set_eval_tile: refused: no calculator (new)'
        endif
    end subroutine set_eval_tile

    ! the evaluation's form (CARTFT_FORMS): the graph, the default, or the fused kernel (GPU only); with refuse its
    ! kernels are built from specs without a source, which MLX refuses, so that the graph evaluates (the fallback's test)
    subroutine set_eval_form( self, form, refuse )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: form
        logical, optional,  intent(in)    :: refuse
        self%msg = ''
        if( self%l_mlx )then
            call set_eval_form_mlx(self, form, refuse=refuse)
        else
            self%msg = 'cartft_calc%set_eval_form: refused: no calculator (new)'
        endif
    end subroutine set_eval_form

    ! the fused kernel's launch: threads per threadgroup, the entry quantum, the partials per sum (1, or 0 for one per
    ! SIMD group) and the compensation of each thread's partial
    subroutine set_eval_kernel( self, tg, quantum, partials, compensated )
        class(cartft_calc), intent(inout) :: self
        integer,            intent(in)    :: tg, quantum, partials
        logical,            intent(in)    :: compensated
        self%msg = ''
        if( self%l_mlx )then
            call set_eval_kernel_mlx(self, tg, quantum, partials, compensated)
        else
            self%msg = 'cartft_calc%set_eval_kernel: refused: no calculator (new)'
        endif
    end subroutine set_eval_kernel

    ! the selected route, including a graph fallback after a refused kernel; zero without a device workspace
    pure function eval_form( self ) result(form)
        class(cartft_calc), intent(in) :: self
        integer :: form
        form = 0
        if( self%l_mlx ) form = eval_form_mlx(self)
    end function eval_form

    ! the fused kernels successfully evaluated since new and the seconds of their first evaluations
    pure function eval_kernels( self ) result(k)
        class(cartft_calc), intent(in) :: self
        real(real64) :: k(2)
        k = 0._real64
        if( self%l_mlx ) k = eval_kernels_mlx(self)
    end function eval_kernels

    ! the entries evaluated and the launches made since new
    pure function eval_counts( self ) result(c)
        class(cartft_calc), intent(in) :: self
        integer(int64) :: c(2)
        c = 0_int64
        if( self%l_mlx ) c = eval_counts_mlx(self)
    end function eval_counts

    ! the seconds since new of the device's uploads of batches, its evaluations and the copies of the partials
    pure function eval_seconds( self ) result(t)
        class(cartft_calc), intent(in) :: self
        real(real64) :: t(3)
        t = 0._real64
        if( self%l_mlx ) t = eval_seconds_mlx(self)
    end function eval_seconds

    ! the reason the last call was refused, or an empty string
    pure function message( self ) result(msg)
        class(cartft_calc), intent(in) :: self
        character(len=:), allocatable :: msg
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
    end function message

    ! HELPERS

    ! a batch of one entry
    function single_batch( state, iseven, iptcl, rotmat, shift ) result(batch)
        integer,      intent(in) :: state, iptcl
        logical,      intent(in) :: iseven
        real(real64), intent(in) :: rotmat(3, 3), shift(2)
        type(cartft_pose_batch) :: batch
        batch%iptcl  = [iptcl]
        batch%state  = [state]
        batch%iseven = [iseven]
        batch%rotmat = reshape(rotmat, [3, 3, 1])
        batch%shift  = reshape(shift, [2, 1])
    end function single_batch

    pure integer function ref_index( state, iseven )
        integer, intent(in) :: state
        logical, intent(in) :: iseven
        ref_index = 2 * (state - 1) + merge(1, 2, iseven)
    end function ref_index

    ! SIMPLE's finaliser of the Euclidean sums s (the residual's power, five gradient sums, the matrix's upper
    ! triangle row by row, the frequency-weighted model power and cross term): L = |r|**2 / power, its gradient and
    ! matrix, the matrix scaled by the clamped slope; NaN when the power vanishes
    subroutine finalize_euclid_normal_terms( power, s, nt )
        real(real64),       intent(in)  :: power, s(:)
        type(normal_terms), intent(out) :: nt
        if( power <= NUMERIC_FLOOR )then
            call nan_terms(nt)
            return
        endif
        nt%objective = s(1) / power
        nt%gradient  = 2._real64 * s(2:6) / power
        nt%hessian   = 2._real64 * upper_matrix(s(7:21)) / power
        nt%scale     = 1._real64
        if( s(22) > NUMERIC_FLOOR ) nt%scale = curvature_scale(s(23) / s(22))
        nt%hessian = nt%scale * nt%hessian
    end subroutine finalize_euclid_normal_terms

    ! SIMPLE's finaliser of the correlation in residual form on its terms s (cc_layout): 1 - cc = |r|**2 / 2, its
    ! gradient Re<r, J> / |M| - (1 - cc) Re<m, J> / |M| and the tangential Gauss-Newton block of the unit-norm model,
    ! scaled by the clamped slope; NaN when a power vanishes
    subroutine finalize_cc_residual_terms( power, s, nt )
        real(real64),       intent(in)  :: power, s(:)
        type(normal_terms), intent(out) :: nt
        real(real64) :: mg(5), h(5, 5)
        integer      :: a, b
        if( .not. (power > NUMERIC_FLOOR .and. s(29) > NUMERIC_FLOOR) )then
            call nan_terms(nt)
            return
        endif
        mg           = s(7:11)
        h            = upper_matrix(s(12:26))
        nt%objective = 0.5_real64 * s(1)
        nt%gradient  = (s(2:6) - nt%objective * mg) / sqrt(s(29))
        do b = 1, 5
            do a = 1, 5
                nt%hessian(a, b) = (h(a, b) - mg(a) * mg(b)) / s(29)
            end do
        end do
        nt%scale = 1._real64
        if( s(27) > NUMERIC_FLOOR ) nt%scale = curvature_scale(s(28) / s(27) * sqrt(s(29) / power))
        nt%hessian = nt%scale * nt%hessian
    end subroutine finalize_cc_residual_terms

    subroutine nan_terms( nt )
        type(normal_terms), intent(out) :: nt
        nt%objective = ieee_value(1._real64, ieee_quiet_nan)
        nt%gradient  = nt%objective
        nt%hessian   = nt%objective
        nt%scale     = nt%objective
    end subroutine nan_terms

    ! the symmetric 5 x 5 matrix of its upper triangle u(15), row by row
    pure function upper_matrix( u ) result(h)
        real(real64), intent(in) :: u(15)
        real(real64) :: h(5, 5)
        integer      :: a, b, i
        i = 0
        do a = 1, 5
            do b = a, 5
                i = i + 1
                h(a, b) = u(i)
                h(b, a) = u(i)
            end do
        end do
    end function upper_matrix

    ! the expected curvature of a noisy objective is the Gauss-Newton matrix times the regression slope of data on
    ! model, clamped
    pure real(real64) function curvature_scale( slope )
        real(real64), intent(in) :: slope
        curvature_scale = min(CURVATURE_SCALE_MAX, max(CURVATURE_SCALE_MIN, slope))
    end function curvature_scale

    ! the reference weight of a padded axis of n: the Kaiser-Bessel stencil's response over the quadratic
    ! B-spline's, sum over q = -1, 0, 1 of w_q cos(2 pi q (x - c) / n) over its sum, divided by
    ! 3/4 + cos(2 pi (x - c) / n) / 4, c = n/2 + 1; w_q the window's values I0(beta sqrt(1 - (2 q / W)**2))
    pure function ref_envelope( n ) result(rho)
        integer, intent(in) :: n
        real(real64) :: rho(n), w(-1:1), beta, wd, kb, x
        integer      :: i, q
        wd   = 2._real64 * real(KBWINSZ, real64)
        beta = PI * sqrt((wd / real(KBALPHA, real64))**2 * (real(KBALPHA, real64) - 0.5_real64)**2 - 0.8_real64)
        do q = -1, 1
            w(q) = i0_series(beta * sqrt(1._real64 - (2._real64 * real(q, real64) / wd)**2))
        end do
        w = w / sum(w)
        do i = 1, n
            x  = 2._real64 * PI * real(i - n / 2 - 1, real64) / real(n, real64)
            kb = 0._real64
            do q = -1, 1
                kb = kb + w(q) * cos(real(q, real64) * x)
            end do
            rho(i) = kb / (0.75_real64 + 0.25_real64 * cos(x))
        end do
    end function ref_envelope

    ! I0 by its power series, summed until a term no longer changes the sum
    pure function i0_series( x ) result(s)
        real(real64), intent(in) :: x
        real(real64) :: s, term
        integer      :: k
        s    = 1._real64
        term = 1._real64
        do k = 1, MAXTERM
            term = term * (x / 2._real64)**2 / real(k, real64)**2
            s    = s + term
            if( term < epsilon(s) * s ) exit
        end do
    end function i0_series

end module mlxf_toy_cartft_calc
